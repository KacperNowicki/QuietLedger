-- Tracker: watches your gold and decides what each change was.
--
-- How it works:
--  1. Every time your gold changes (PLAYER_MONEY) we take the difference.
--  2. Actions with a known price (an AH sale mail you collect, a deposit, a quest
--     reward, a vendor sale...) leave an "expectation": amount + source + item.
--     A gold change that matches expectations is booked to them.
--  3. Anything left over is booked to whatever you have open: the vendor, the AH,
--     a flight master, a loot window, and so on.
-- Nothing is scanned on a timer and bags are never read, so it costs almost nothing.
local addonName, Q = ...
local abs, floor = math.abs, math.floor

local expectations = {}   -- { a = amount, k = category, w = what, q = qty, exp = GetTime() deadline }
local queue = {}          -- gold changes waiting to be classified
local flushPending = false
local contexts = {}       -- id -> { open = bool, t = GetTime(), what = string }
local GRACE = { loot = 3, quest = 3, travel = 8, trade = 6, orderdone = 8, dungeon = 15 }

Q.session = { start = time(), i = 0, o = 0 }

-- Helpers --------------------------------------------------------------------

function Q.Error(where, err)
    Q.Debug("error", where .. ": " .. tostring(err))
    if not Q.db then return end
    local e = Q.db.errors or {}; Q.db.errors = e
    e[where] = { msg = tostring(err):match("^[^\n]*"), t = time(), n = ((e[where] and e[where].n) or 0) + 1, v = Q.VERSION }
end

local function withStack(err)
    return tostring(err) .. (debugstack and ("\n" .. debugstack(2, 6, 0)) or "")
end

local function safe(where, fn, ...)
    local args, n = { ... }, select("#", ...)
    local ok, a, b, c, d = xpcall(function() return fn(unpack(args, 1, n)) end, withStack)
    if not ok then Q.Error(where, a); return end
    return a, b, c, d
end
Q.Safe = safe

local function hook(owner, name, fn)
    if type(owner) == "string" then owner, name, fn = _G, owner, name end
    if type(owner) ~= "table" or type(owner[name]) ~= "function" then return end
    hooksecurefunc(owner, name, function(...) safe(name, fn, ...) end)
end

local function expect(amount, cat, what, qty, ttl)
    amount = floor((Q.Number(amount) or 0) + 0.5)
    if amount == 0 then return end
    local now = GetTime()
    local e = { a = amount, k = cat, w = Q.Text(what), q = Q.Number(qty), at = now, exp = now + (ttl or 30) }
    expectations[#expectations + 1] = e
    return e
end

-- An amount the game gave us, as money leaving: nil (not 0) when it can't be used.
local function minus(v)
    v = Q.Number(v)
    return v and -v
end

local function isWaiting(e)
    for _, x in ipairs(expectations) do
        if x == e then return true end
    end
end

local function itemName(idOrLink)
    idOrLink = Q.Text(idOrLink) or Q.Number(idOrLink)
    if not idOrLink or not C_Item then return end
    local name = C_Item.GetItemInfo and Q.Text((C_Item.GetItemInfo(idOrLink)))
    if not name and type(idOrLink) == "number" and C_Item.GetItemNameByID then name = Q.Text(C_Item.GetItemNameByID(idOrLink)) end
    if not name and type(idOrLink) == "string" then name = idOrLink:match("|h%[(.-)%]|h") end
    return name
end

-- Recording ------------------------------------------------------------------

local recorded = 0   -- running sum of everything booked this session (see flush)

function Q.Record(cat, amount, what, qty, stamp)
    local entry = Q.Add(Q.db, Q.me, cat, amount, what, qty, stamp)
    if not entry then return end
    recorded = recorded + entry.a
    local info = Q.CAT[entry.k]
    if not info.internal and entry.k ~= "offline" then
        if entry.a > 0 then Q.session.i = Q.session.i + entry.a else Q.session.o = Q.session.o - entry.a end
    end
    Q.SetWealth()
    Q.Changed()
    return entry
end

-- Tells the window something changed. A problem in the window must not stop the tracking.
function Q.Changed()
    if Q.UI and Q.UI.Changed then safe("window", Q.UI.Changed, Q.UI) end
end

-- Contexts: what window / NPC is open right now ------------------------------

local function setContext(id, open, what)
    what = Q.Text(what)
    local c = contexts[id] or {}
    contexts[id] = c
    c.open, c.t = open, GetTime()
    if what ~= nil or open then c.what = what end
end

-- Which context explains a gold change right now. Strongest first:
--  3: something that just happened (loot window, quest reward) - beats any open window
--  2: an open window (vendor, AH, mailbox, flight master...)
--  1: talking to an NPC (gossip) - a weak hint, used only if nothing else fits
--  0: a window closed a few seconds ago
local EVENTS = { loot = true, quest = true, orderdone = true }
local function score(id, c, now)
    local recent = (now - c.t) <= (GRACE[id] or 5)
    if EVENTS[id] and (c.open or recent) then return 3 end
    if c.open then return c.weak and 1 or 2 end
    if recent then return 0 end
end

local function currentContext()
    local now, best, bestScore, bestT = GetTime(), nil, -1, -1
    for id, c in pairs(contexts) do
        local s = score(id, c, now)
        if s and (s > bestScore or (s == bestScore and c.t > bestT)) then
            best, bestScore, bestT = id, s, c.t
        end
    end
    return best, best and contexts[best].what, bestScore
end
Q.CurrentContext = currentContext

-- "mail(open) vendor(closed 2.1s ago)" - what the addon saw, for the diagnostic log.
local function describeContexts()
    local now, parts = GetTime(), {}
    for id, c in pairs(contexts) do
        if c.open then parts[#parts + 1] = id .. "(open)"
        elseif now - c.t < 60 then parts[#parts + 1] = ("%s(closed %.1fs ago)"):format(id, now - c.t) end
    end
    return #parts > 0 and table.concat(parts, " ") or "nothing open"
end

local function describeExpectations()
    local parts = {}
    -- %.0f, not %d: the game's %d refuses amounts above 214,748 gold (2^31 copper).
    for _, e in ipairs(expectations) do parts[#parts + 1] = ("%s %.0f %s"):format(e.k, e.a, tostring(e.w)) end
    return #parts > 0 and table.concat(parts, "; ") or "none"
end

-- Simple contexts map straight to one source.
local CONTEXT_CATEGORY = {
    mail = "mail", travel = "travel", trainer = "trainer", barber = "barber", transmog = "transmog",
    guild = "guild", bmah = "bmah", orders = "orders", orderdone = "orders", services = "services", loot = "loot", quest = "quest",
    dungeon = "quest",
}

-- Classification -------------------------------------------------------------

local function repairCost()
    local cost = GetRepairAllCost and Q.Number((GetRepairAllCost())) or 0
    return cost or 0
end

local function vendorOpen() return contexts.vendor and contexts.vendor.open end

-- Q.repairCost is the repair bill as we last accounted for it. When it is higher than the
-- bill the game shows now, something was repaired since.
local settledBill   -- the bill to go by once every gold change waiting in the queue is booked

local function leftover(ctx, what, amount, stamp, change)
    if ctx == "vendor" then
        if amount < 0 then
            -- Single-item repairs: the repair bill dropped by what you paid.
            local now = vendorOpen() and repairCost() or change.repair
            local repaired = now and Q.repairCost and (Q.repairCost - now) or 0
            if repaired > 0 then
                local r = math.min(repaired, -amount)
                Q.Record("repair", -r, nil, nil, stamp)
                amount = amount + r
                -- Only this payment's share is accounted for: a second repair made a moment
                -- later is still waiting in the queue, and the rest of the drop is its.
                Q.repairCost, settledBill = Q.repairCost - r, now
            elseif now then
                Q.repairCost = now
            end
        end
        if amount > 0 and Q.junkSold and GetTime() - Q.junkSold < 10 then what = "Junk" end
        if amount ~= 0 then Q.Record("vendor", amount, what, nil, stamp) end
    elseif ctx == "auction" then
        -- Whichever you did last, buying or posting, names a payment with no exact match.
        local now = GetTime()
        local buy = Q.ahBuy and now - Q.ahBuy.at < 30 and Q.ahBuy
        local post = Q.ahPost and now - Q.ahPost.at < 30 and Q.ahPost
        if amount > 0 then
            Q.Record("ahbuy", amount, "Refunds", nil, stamp)
        elseif buy and not (post and post.at > buy.at) then
            Q.Record("ahbuy", amount, buy.what, nil, stamp)
        elseif post then
            Q.Record("ahfee", amount, post.what, nil, stamp)
        else
            -- Bought through something we don't see: its "Auction won" mail will name it.
            Q.Record("ahbuy", amount, nil, nil, stamp)
        end
    elseif ctx == "trade" then
        Q.Record(Q.FindAlt(what) and "transfer" or "trade", amount, what, nil, stamp)
    elseif ctx == "bank" then
        Q.Record("services", amount, "Bank", nil, stamp)
    else
        local cat = CONTEXT_CATEGORY[ctx] or "unknown"
        if cat == "unknown" then
            Q.Debug(cat, ("gold %+.0f, seen at the change: %s, now: %s, waiting: %s"):format(
                amount, tostring(ctx), describeContexts(), describeExpectations()))
        end
        Q.Record(cat, amount, what, nil, stamp)
    end
end

-- An expectation that times out means a payment we saw coming never showed up (failed
-- mail take, cancelled purchase) - or the matching is off. Logged either way, except for
-- the ones marked quiet: a right-click at a vendor that sold nothing is not a problem.
function Q.PruneExpectations(now)
    for i = #expectations, 1, -1 do
        local e = expectations[i]
        if e.exp < now then
            table.remove(expectations, i)
            if not e.quiet then
                Q.Debug("expired", ("expected %s %+.0f %s never arrived"):format(e.k, e.a, tostring(e.w)))
            end
        end
    end
end

-- Books one expectation. A sale mail is one payment made of two parts (sale + deposit back).
local function book(e, stamp)
    -- "Repair all" went through: nothing is left on the bill. (Done here and not at the
    -- click, because the click can fail - not enough gold - and leave the bill as it was.)
    if e.k == "repair" then Q.repairCost = 0 end
    if e.parts then
        for _, p in ipairs(e.parts) do Q.Record(p.k, p.a, p.w, p.q, stamp) end
    else
        Q.Record(e.k, e.a, e.w, e.q, stamp)
    end
end

-- Finds waiting expectations that add up to exactly `d`, preferring the oldest: gold from
-- several mails folded into one change, or a repair and a sale that cancel out partly.
-- Returns their positions in order. The step limit keeps a huge mail burst cheap.
local function exactSet(d)
    local n = #expectations
    local low, high = { [n + 1] = 0 }, { [n + 1] = 0 }   -- what positions i..n could still add up to
    for i = n, 1, -1 do
        local a = expectations[i].a
        low[i], high[i] = low[i + 1] + math.min(a, 0), high[i + 1] + math.max(a, 0)
    end
    local picked, steps = {}, 0
    local function try(i, rest)
        if rest == 0 then return true end
        if i > n or rest < low[i] or rest > high[i] or steps > 5000 then return false end
        steps = steps + 1
        picked[#picked + 1] = i
        if try(i + 1, rest - expectations[i].a) then return true end
        picked[#picked] = nil
        return try(i + 1, rest)
    end
    if try(1, d) then return picked end
end

local function classify(change)
    local now, d = GetTime(), change.d
    Q.PruneExpectations(now)
    -- One expectation that explains the whole change.
    for i, e in ipairs(expectations) do
        if e.a == d then
            table.remove(expectations, i)
            book(e, change.t)
            return
        end
    end
    -- Several expectations that explain it exactly.
    local set = exactSet(d)
    if set then
        for _, i in ipairs(set) do book(expectations[i], change.t) end
        for i = #set, 1, -1 do table.remove(expectations, set[i]) end
        return
    end
    -- Prefer what we saw when the gold moved, unless something stronger happened right
    -- after (a quest reward or loot event arriving a moment later than the gold).
    local ctx, what = change.ctx, change.what
    local nowCtx, nowWhat, nowScore = currentContext()
    if not ctx or (nowCtx and nowScore > (change.score or -1)) then ctx, what = nowCtx, nowWhat end
    -- A payment at the AH right after you confirmed a purchase is that purchase, even if
    -- the price moved since the quote or fewer were for sale than you asked for. Only the
    -- purchase you made last counts: an older one that failed must not lend its name.
    local buy = ctx == "auction" and d < 0 and Q.ahBuy
    if buy and buy.e and now - buy.at < 30 and not (Q.ahPost and Q.ahPost.at > buy.at) then
        for i, e in ipairs(expectations) do
            if e == buy.e then
                table.remove(expectations, i)
                if d > e.a then e.q = nil end   -- paid less than quoted: how many is not known
                e.a = d
                book(e, change.t)
                return
            end
        end
    end
    local rest, i, matched = d, 1, {}
    -- Paid less than the repair bill, and the bill is gone: the repair went through and a
    -- sale we had no price for came in with it. The bill is exact, so book it and treat
    -- the rest as the sale. (A bill that is still there means the repair failed, and a
    -- repair you asked for after this gold had already moved can't be what it paid for.)
    local bill = vendorOpen() and repairCost() or change.repair
    for j, e in ipairs(expectations) do
        if e.k == "repair" and d < 0 and d > e.a and bill == 0 and e.at <= (change.at or now) then
            table.remove(expectations, j)
            book(e, change.t)
            rest = d - e.a
            break
        end
    end
    -- Known payments folded into one change together with something we have no price for.
    -- Mail and AH purchases never match partly: they pay exact amounts (or are handled
    -- above), so taking one here would put its name on somebody else's gold.
    while i <= #expectations and rest ~= 0 do
        local e = expectations[i]
        if not e.mail and e.k ~= "ahbuy" and (e.a > 0) == (rest > 0) and abs(e.a) <= abs(rest) then
            matched[#matched + 1] = e
            rest = rest - e.a
            table.remove(expectations, i)
        else
            i = i + 1
        end
    end
    for _, e in ipairs(matched) do book(e, change.t) end
    if rest == 0 then return end
    leftover(ctx, what, rest, change.t, change)
end

local function flush()
    flushPending = false
    local pending = queue
    queue = {}
    for _, change in ipairs(pending) do
        -- Whatever goes wrong while working out the source, the gold itself is never
        -- dropped: the part not booked yet goes down as "Not identified".
        local before = recorded
        safe("classify", classify, change)
        local missing = change.d - (recorded - before)
        if missing ~= 0 then safe("classify (rest)", Q.Record, "unknown", missing, nil, nil, change.t) end
    end
    -- Every waiting change is booked: whatever else made the repair bill drop was not paid by you.
    if settledBill then Q.repairCost, settledBill = settledBill, nil end
end
Q.Flush = flush

-- This character's saved record. Made again if it is gone (you can remove a character in
-- the window, including the one you are playing).
local function myChar()
    local c = Q.db.chars[Q.me]
    if not c then c = {}; Q.db.chars[Q.me] = c end
    if not c.name then
        c.name, c.realm = Q.Text((UnitName("player"))), Q.Text(GetRealmName())
        c.class = Q.Text((select(2, UnitClass("player"))))
    end
    return c
end

local function saveGold(gold)
    local c = myChar()
    c.gold, c.seen = gold, time()
end

local enterWorld

local function onMoney()
    -- Not started yet (the game would not tell us your gold when you came in): try again now.
    if not Q.ready then enterWorld(); return end
    local gold = Q.Number(GetMoney())
    if not gold then return end
    local d = gold - (Q.lastMoney or gold)
    Q.lastMoney = gold
    saveGold(gold)
    if d == 0 then return end
    local ctx, what, score = currentContext()
    queue[#queue + 1] = { d = d, t = time(), at = GetTime(), ctx = ctx, what = what, score = score,
        repair = vendorOpen() and repairCost() or nil }
    -- Wait a moment: some events (quest reward, loot share) arrive just after the gold.
    if not flushPending then
        flushPending = true
        C_Timer.After(0.3, flush)
    end
end

-- Mail -----------------------------------------------------------------------

local function subjectPattern(fmt)
    if type(fmt) ~= "string" then return end
    local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "%%d+")
    return "^" .. p .. "$"
end
local AH_SUBJECTS
-- Returns the item named in an Auction House mail subject, and whether it's a sale.
local function ahSubjectItem(subject)
    if not AH_SUBJECTS then
        AH_SUBJECTS = {}
        for _, g in ipairs({ "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT",
            "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_WON_MAIL_SUBJECT" }) do
            local p = subjectPattern(_G[g])
            if p then AH_SUBJECTS[#AH_SUBJECTS + 1] = { p, g == "AUCTION_SOLD_MAIL_SUBJECT" } end
        end
    end
    for _, s in ipairs(AH_SUBJECTS) do
        local item = subject and subject:match(s[1])
        if item then return (item:gsub("%s*%(%d+%)$", "")), s[2] end
    end
end

local codPaid = {}

local function pendingMail(key)
    for _, e in ipairs(expectations) do
        if e.mail == key then return true end
    end
end

-- Called right after you click to take money and/or items from a mail.
-- The mail is still readable at that point; the gold arrives a moment later.
local function mailTaken(index, takesMoney, takesItems)
    local _, _, sender, subject, money, cod = GetInboxHeaderInfo(index)
    sender, subject = Q.Text(sender), Q.Text(subject)
    if not subject then return end
    money, cod = Q.Number(money) or 0, Q.Number(cod) or 0
    local invoiceType, invItem, _, bid, _, deposit, _, _, _, _, count = GetInboxInvoiceInfo(index)
    invoiceType, invItem = Q.Text(invoiceType), Q.Text(invItem)
    bid, deposit, count = Q.Number(bid) or 0, Q.Number(deposit) or 0, Q.Number(count)
    local alt = Q.FindAlt(sender)
    -- Forget payments that timed out, so an old click can't make this one look like a repeat.
    Q.PruneExpectations(GetTime())

    -- A second click on a mail whose gold hasn't arrived yet must not expect it twice. The
    -- inbox size is part of the key: once a mail is gone, an identical one can move into its slot.
    local key = table.concat({ GetInboxNumItems and Q.Number((GetInboxNumItems())) or 0, index, sender or "", subject, money }, "|")
    if takesMoney and money > 0 and not pendingMail(key) then
        local e
        if invoiceType == "seller" then
            -- Mail gold = sale price - AH cut + your deposit back, paid as one amount.
            local refund = math.min(deposit, money)
            e = expect(money, "ahsale", invItem, count, 120)
            if e and refund > 0 then
                e.parts = { { a = money - refund, k = "ahsale", w = invItem, q = count }, { a = refund, k = "ahfee", w = invItem } }
            end
        else
            local order = C_Mail and C_Mail.GetCraftingOrderMailInfo and safe("order mail", C_Mail.GetCraftingOrderMailInfo, index)
            local ahItem, isSale = ahSubjectItem(subject)
            if type(order) == "table" then
                e = expect(money, "orders", Q.Text(order.recipeName) or subject, nil, 120)
            elseif isSale then
                e = expect(money, "ahsale", ahItem, nil, 120)   -- invoice details weren't loaded yet
            elseif ahItem then
                e = expect(money, "ahbuy", "Refunds", nil, 120)   -- outbid or cancelled bid
            elseif alt then
                e = expect(money, "transfer", sender, nil, 120)
            else
                e = expect(money, "mail", sender, nil, 120)
            end
        end
        if e then e.mail = key end
    end

    if takesItems then
        if cod > 0 then
            local key = (sender or "") .. "|" .. subject .. "|" .. cod
            if not codPaid[key] or GetTime() - codPaid[key] > 30 then
                codPaid[key] = GetTime()
                expect(-cod, alt and "transfer" or "mail", "COD: " .. (sender or "?"), nil, 60)
            end
        end
        -- "Auction won" mails name what an earlier AH payment bought.
        if invoiceType == "buyer" and bid > 0 and invItem then
            local log, oldest, found = Q.db.log, time() - 30 * 86400, nil
            for i = #log, math.max(1, #log - 800), -1 do
                local e = log[i]
                if e.t >= oldest and e.c == Q.me and e.k == "ahbuy" and e.a == -bid and (not e.w or e.w == invItem) then
                    found = e
                    break
                end
            end
            -- No match is normal too: one purchase of many can arrive as several mails.
            if found and not found.w then
                Q.NameEntry(Q.db, found, invItem, count)
                Q.Changed()
            end
        end
    end
end

local sending   -- what the mail you sent last is expected to cost: { the gold, the postage }

local function mailSent(recipient)
    recipient = Q.Text(recipient)
    local money = Q.Number(GetSendMailMoney and GetSendMailMoney()) or 0
    local postage = Q.Number(GetSendMailPrice and GetSendMailPrice()) or 0
    local alt = Q.FindAlt(recipient)
    -- Two minutes: gold to someone you don't know waits for a confirmation window first.
    sending = {
        money > 0 and expect(-money, alt and "transfer" or "mail", recipient, nil, 120) or nil,
        postage > 0 and expect(-postage, "mail", "Postage", nil, 120) or nil,
    }
end

-- The game refused the mail (no such player, their mailbox is full...): nothing was paid, so
-- stop waiting for it. Otherwise the next mail you send would be booked under this one's name.
local function mailFailed()
    local failed = sending
    sending = nil
    if not failed then return end
    for i = #expectations, 1, -1 do
        if expectations[i] == failed[1] or expectations[i] == failed[2] then table.remove(expectations, i) end
    end
end

-- Auction House --------------------------------------------------------------

local ahResults, ahResultCount = {}, 0

local function rememberSearch(itemKey)
    local A = C_AuctionHouse
    local n = Q.Number(A.GetNumItemSearchResults(itemKey)) or 0
    if ahResultCount > 500 then ahResults, ahResultCount = {}, 0 end
    local keyInfo = A.GetItemKeyInfo and A.GetItemKeyInfo(itemKey)
    for i = 1, n do
        local r = A.GetItemSearchResultInfo(itemKey, i)
        if r and r.auctionID then
            ahResults[r.auctionID] = itemName(r.itemLink) or (keyInfo and Q.Text(keyInfo.itemName)) or itemName(itemKey.itemID)
            ahResultCount = ahResultCount + 1
        end
    end
end

local function posted(location, duration, quantity, commodity)
    local A = C_AuctionHouse
    -- Noted first: whatever goes wrong below, the gold that leaves next is a fee, not a purchase.
    local before, now = Q.ahPost, GetTime()
    local post = { at = now }
    Q.ahPost = post
    local id = C_Item.GetItemID(location)
    post.what = Q.Text(C_Item.GetItemName and C_Item.GetItemName(location)) or itemName(id)
    local deposit
    if commodity then deposit = A.CalculateCommodityDeposit(id, duration, quantity)
    else deposit = A.CalculateItemDeposit(location, duration, quantity) end
    -- A post the game asks you to confirm comes by here twice (the post, then the
    -- confirmation): that is one deposit, so keep waiting for the same one.
    local e = before and before.e
    if e and e.a == minus(deposit) and e.w == post.what and isWaiting(e) then
        e.exp = now + 30
    else
        e = expect(minus(deposit), "ahfee", post.what, nil, 30)
    end
    post.e = e
end

local function setupAuctionHooks()
    local A = C_AuctionHouse
    if not A then return end
    hook(A, "PostItem", function(loc, dur, qty) posted(loc, dur, qty, false) end)
    hook(A, "PostCommodity", function(loc, dur, qty) posted(loc, dur, qty, true) end)
    hook(A, "ConfirmPostItem", function(loc, dur, qty) posted(loc, dur, qty, false) end)
    hook(A, "ConfirmPostCommodity", function(loc, dur, qty) posted(loc, dur, qty, true) end)
    hook(A, "StartCommoditiesPurchase", function(id, qty) Q.ahQuote = { id = id, qty = qty } end)
    hook(A, "ConfirmCommoditiesPurchase", function(id, qty)
        local name = itemName(id)
        local quote = Q.ahQuote
        if quote and quote.id == id and quote.qty == qty and quote.total then
            -- One quote is one purchase: a second click on the button expects no second payment.
            if not quote.e then quote.e = expect(-quote.total, "ahbuy", name, qty, 60) end
        else
            quote = nil
        end
        Q.ahBuy = { what = name, at = GetTime(), e = quote and quote.e }
    end)
    hook(A, "PlaceBid", function(auctionID, amount)
        local name = ahResults[auctionID]
        -- A second click on the same bid before the first is paid is still one bid.
        local last = Q.ahBid
        local e = last and last.id == auctionID and last.e.a == minus(amount) and isWaiting(last.e) and last.e
        if not e then
            e = expect(minus(amount), "ahbuy", name, 1, 60)
            Q.ahBid = e and { id = auctionID, e = e }
        end
        Q.ahBuy = { what = name, at = GetTime(), e = e }
    end)
    hook(A, "CancelAuction", function(auctionID)
        local cost = A.GetCancelCost and Q.Number(A.GetCancelCost(auctionID)) or 0
        if cost > 0 then expect(-cost, "ahfee", "Cancel fees", nil, 30) end
    end)
end

-- Merchants ------------------------------------------------------------------

local function setupMerchantHooks()
    hook("BuyMerchantItem", function(index, quantity)
        local name, price, stack
        local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(index)
        if type(info) == "table" then name, price, stack = info.name, info.price, info.stackCount end
        price, stack = Q.Number(price) or 0, math.max(1, Q.Number(stack) or 1)
        quantity = Q.Number(quantity) or stack
        if price > 0 then expect(-floor(price * quantity / stack + 0.5), "vendor", name, quantity, 10) end
    end)
    hook("BuybackItem", function(index)
        local name, _, price = GetBuybackItemInfo(index)
        expect(minus(price), "vendor", name, nil, 10)
    end)
    if C_Container then
        hook(C_Container, "UseContainerItem", function(bag, slot)
            if not vendorOpen() then return end
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local link = info and Q.Text(info.hyperlink)
            if not link or info.hasNoValue then return end
            -- A second click on the same slot before the first sale is paid is the same sale.
            local where, now = tostring(bag) .. ":" .. tostring(slot), GetTime()
            for _, e in ipairs(expectations) do
                if e.slot == where and e.exp >= now then return end
            end
            local sellPrice = Q.Number((select(11, C_Item.GetItemInfo(link)))) or 0
            local count = Q.Number(info.stackCount) or 1
            if sellPrice > 0 then
                local e = expect(sellPrice * count, "vendor", Q.Text(info.itemName) or itemName(link), count, 10)
                -- Not every right-click sells (the vendor may not buy it): no need to report those.
                if e then e.slot, e.quiet = where, true end
            end
        end)
    end
    -- The "sell all junk" button sells without telling us what: at least say it was junk.
    if C_MerchantFrame then
        hook(C_MerchantFrame, "SellAllJunkItems", function() Q.junkSold = GetTime() end)
    end
    hook("RepairAllItems", function(guildBank)
        if guildBank then
            -- Guild-paid: the bill drops but your gold doesn't; reset the baseline.
            C_Timer.After(1.5, function() if vendorOpen() then Q.repairCost = repairCost() end end)
        else
            Q.PruneExpectations(GetTime())
            local cost = repairCost()
            if cost <= 0 then cost = Q.repairCost or 0 end
            -- The bill only drops once the server answers, so a second call in the
            -- meantime (double click, repair addon) is still the same repair.
            local already = false
            for _, e in ipairs(expectations) do
                if e.k == "repair" and e.a == -cost then already = true end
            end
            -- With too little gold the game refuses the repair, so there is nothing to wait for.
            local gold = Q.Number(GetMoney())
            if cost > 0 and not already and gold and gold >= cost then expect(-cost, "repair", nil, nil, 15) end
        end
    end)
end

-- Banks, guild bank, quests --------------------------------------------------

local function refreshWarband(atLogin)
    if not (C_Bank and C_Bank.FetchDepositedMoney and Enum.BankType and Enum.BankType.Account) then return end
    local gold = Q.Number(C_Bank.FetchDepositedMoney(Enum.BankType.Account))
    -- Right at login the game may not know the Warband bank yet and say 0. A balance we
    -- already know is not thrown away for that; a real 0 arrives with ACCOUNT_MONEY or
    -- when you open the bank.
    if gold == 0 and atLogin and (Q.Number(Q.db.warband.gold) or 0) > 0 then return end
    if gold then
        Q.db.warband.gold, Q.db.warband.seen = gold, time()
        Q.SetWealth(); Q.Changed()
    end
end

-- Crafting orders ------------------------------------------------------------

-- Filling an order pays its commission (minus the consortium cut) straight away.
local function setupOrderHooks()
    local O = C_CraftingOrders
    if not O then return end
    hook(O, "FulfillOrder", function(orderID)
        local order = O.GetClaimedOrder and O.GetClaimedOrder()
        if type(order) ~= "table" then order = nil end
        local name = order and itemName(order.itemID)
        if not name and order and order.spellID and C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(order.spellID) end
        setContext("orderdone", false, name)
        if order and order.orderID == orderID then
            local pay = (Q.Number(order.tipAmount) or 0) - (Q.Number(order.consortiumCut) or 0)
            if pay > 0 then expect(pay, "orders", name, 1, 30) end
        end
    end)
end

local function setupBankHooks()
    if C_Bank then
        local function isWarband(kind) return Enum.BankType and kind == Enum.BankType.Account end
        hook(C_Bank, "DepositMoney", function(kind, amount)
            if isWarband(kind) then expect(minus(amount), "transfer", "Warband bank", nil, 30) end
        end)
        hook(C_Bank, "WithdrawMoney", function(kind, amount)
            if isWarband(kind) then expect(amount, "transfer", "Warband bank", nil, 30) end
        end)
    end
    hook("DepositGuildBankMoney", function(amount) expect(minus(amount), "guild", "Deposits", nil, 30) end)
    hook("WithdrawGuildBankMoney", function(amount) expect(amount, "guild", "Withdrawals", nil, 30) end)
end

-- Events ---------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {}
local function on(event, fn)
    handlers[event] = fn
    pcall(frame.RegisterEvent, frame, event)
end

-- Old-style open/close events, still fired by the game for these windows.
local WINDOWS = {
    MERCHANT_SHOW = { "vendor", true }, MERCHANT_CLOSED = { "vendor", false },
    MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
    AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
    TAXIMAP_OPENED = { "travel", true }, TAXIMAP_CLOSED = { "travel", false },
    TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
    BARBER_SHOP_OPEN = { "barber", true }, BARBER_SHOP_CLOSE = { "barber", false },
    TRANSMOGRIFY_OPEN = { "transmog", true }, TRANSMOGRIFY_CLOSE = { "transmog", false },
    GUILDBANKFRAME_OPENED = { "guild", true }, GUILDBANKFRAME_CLOSED = { "guild", false },
    BANKFRAME_OPENED = { "bank", true }, BANKFRAME_CLOSED = { "bank", false },
    BLACK_MARKET_OPEN = { "bmah", true }, BLACK_MARKET_CLOSE = { "bmah", false },
    LOOT_READY = { "loot", true }, LOOT_OPENED = { "loot", true }, LOOT_CLOSED = { "loot", false },
    QUEST_COMPLETE = { "quest", true }, QUEST_FINISHED = { "quest", false },
    CRAFTINGORDERS_SHOW_CRAFTER = { "orders", true }, CRAFTINGORDERS_HIDE_CRAFTER = { "orders", false },
    CRAFTINGORDERS_SHOW_CUSTOMER = { "orders", true }, CRAFTINGORDERS_HIDE_CUSTOMER = { "orders", false },
}

-- The newer interaction events cover every NPC type; matched by name so new types don't break anything.
local INTERACTION = {
    Merchant = "vendor", Vendor = "vendor", MailInfo = "mail", Auctioneer = "auction", TaxiNode = "travel",
    Trainer = "trainer", Transmogrifier = "transmog", BarbersChoice = "barber", GuildBanker = "guild",
    Banker = "bank", CharacterBanker = "bank", AccountBanker = "bank", BlackMarketAuctioneer = "bmah",
    ProfessionsCraftingOrder = "orders", ProfessionsCustomerOrder = "orders", QuestGiver = "quest",
    StableMaster = "services", VoidStorageBanker = "services", Registrar = "services", PetitionVendor = "services",
    GuildTabardVendor = "services", PersonalTabardVendor = "services", ItemUpgrade = "services",
    ScrappingMachine = "services", ItemInteraction = "services", Gossip = "services", Binder = "services",
    TalentMaster = "services", SpecializationMaster = "services", AzeriteRespec = "services", TraitSystem = "services",
    ForgeMaster = "services", ProfessionRespec = "services", PetUntrainer = "services", CornerstoneInteraction = "services",
}
local interactionByValue, interactionName
local function interactionContext(kind)
    if not interactionByValue then
        interactionByValue, interactionName = {}, {}
        for name, value in pairs(Enum.PlayerInteractionType or {}) do
            interactionName[value] = name
            local id = INTERACTION[name] or ((name:find("CraftingOrder") or name:find("CustomerOrder")) and "orders")
            if id then interactionByValue[value] = id end
        end
    end
    return interactionByValue[kind], interactionName[kind]
end

local function login()
    Q.me = Q.CharKey(UnitName("player"), GetRealmName())
    Q.realm = GetRealmName()
    Q.session.start = time()
    local c = myChar()
    c.name, c.realm = UnitName("player"), GetRealmName()
    c.class = select(2, UnitClass("player"))

    setupAuctionHooks()
    setupMerchantHooks()
    setupBankHooks()
    setupOrderHooks()
    hook("TakeInboxMoney", function(i) mailTaken(i, true, false) end)
    hook("AutoLootMailItem", function(i) mailTaken(i, true, true) end)
    hook("TakeInboxItem", function(i) mailTaken(i, false, true) end)
    hook("SendMail", mailSent)
end

function enterWorld()
    if Q.ready or not Q.me then return end
    local gold = Q.Number(GetMoney())
    if not gold then return end
    local c = myChar()
    local before, seen = Q.Number(c.gold), c.seen
    -- The balance is settled first, so nothing below can leave tracking half started.
    Q.ready = true
    Q.lastMoney = gold
    saveGold(gold)
    if before and before ~= gold then
        Q.Debug("offline", ("gold changed by %+.0f since this character was last seen %s"):format(gold - before, Q.Ago(seen)))
        Q.Record("offline", gold - before)
    end
    refreshWarband(true)
    Q.SetWealth()
    local days = 0
    for _ in pairs(Q.db.days) do days = days + 1 end
    Q.Debug("login", ("v%s, %d log lines, %d days"):format(tostring(Q.VERSION), #Q.db.log, days))
end

on("PLAYER_MONEY", onMoney)
on("PLAYER_ENTERING_WORLD", enterWorld)
on("PLAYER_LOGOUT", function()
    if not Q.db then return end
    flush()
    Q.PruneExpectations(GetTime())
    -- Don't ask the game for gold here: during a real logout GetMoney() says 0. The balance
    -- is already saved at every change, so only the "last seen" time needs updating.
    if Q.ready then myChar().seen = time() end
    local s = Q.session
    Q.Debug("logout", ("session %.0f min, gained %.0f, spent %.0f"):format(floor((time() - s.start) / 60), s.i, s.o))
end)
on("MAIL_FAILED", mailFailed)
on("MAIL_SEND_SUCCESS", function() sending = nil end)
on("ACCOUNT_MONEY", function() refreshWarband() end)
on("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
    local id, name = interactionContext(kind)
    if not id then return end
    if id == "services" then
        -- Name the NPC and the service, so "Other services" can show who paid or charged you
        -- and what for: "Stable master" from StableMaster. Plain talk has no service to name.
        local npc = Q.Text((UnitName("npc")))
        local service = name ~= "Gossip" and tostring(name):gsub("(%l)(%u)", function(a, b) return a .. " " .. b:lower() end) or nil
        setContext(id, true, npc and service and (npc .. " (" .. service .. ")") or npc or service)
        contexts[id].weak = name == "Gossip"
    else
        setContext(id, true)
        -- The repair bill as it is on arrival (MERCHANT_SHOW does the same, when it fires).
        if id == "vendor" then Q.repairCost = repairCost() end
    end
end)
on("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind)
    local id = interactionContext(kind); if id then setContext(id, false) end
end)
for event, v in pairs(WINDOWS) do
    on(event, function() setContext(v[1], v[2]) end)
end
on("MERCHANT_SHOW", function() setContext("vendor", true); Q.repairCost = repairCost() end)
on("BANKFRAME_OPENED", function() setContext("bank", true); refreshWarband() end)
on("TRADE_SHOW", function()
    local name, realm = UnitName("NPC")
    name, realm = Q.Text(name), Q.Text(realm)
    if name and realm and realm ~= "" then name = name .. "-" .. realm end
    setContext("trade", true, name)
end)
on("TRADE_CLOSED", function() setContext("trade", false) end)
-- The reward window is up: its title names gold that moves before the turn-in is announced
-- (a quest that costs gold takes it first).
on("QUEST_COMPLETE", function() setContext("quest", true, GetTitleText and Q.Text(GetTitleText()) or nil) end)
on("CHAT_MSG_MONEY", function() setContext("loot", false) end)   -- "Your share of the loot is ..."
on("QUEST_TURNED_IN", function(questID, _, money)
    money = Q.Number(money) or 0
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and Q.Text(C_QuestLog.GetTitleForQuestID(questID))
    setContext("quest", false, title)
    if money > 0 then expect(money, "quest", title, nil, 15) end
end)
-- Finishing a Dungeon Finder run pays its reward with no window and no quest event. A weak
-- hint: it only names gold that nothing else explains in the next few seconds.
on("LFG_COMPLETION_REWARD", function() setContext("dungeon", false, "Dungeon Finder reward") end)
on("COMMODITY_PRICE_UPDATED", function(_, total)
    if Q.ahQuote then Q.ahQuote.total = Q.Number(total) end
end)
-- The purchase did not happen: stop waiting for its payment, and don't let it name the next one.
on("COMMODITY_PURCHASE_FAILED", function()
    local quote = Q.ahQuote
    local e = quote and quote.e
    if not e then return end
    quote.e = nil
    for i, x in ipairs(expectations) do
        if x == e then table.remove(expectations, i); break end
    end
    if Q.ahBuy and Q.ahBuy.e == e then Q.ahBuy = nil end
end)
on("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey) safe("AH search", rememberSearch, itemKey) end)

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            -- Saved data we can't use is never overwritten: Q.broken (the reason, as text)
            -- turns tracking and the window off, and QuietLedgerDB stays as the game loaded it.
            local ok, db, why = pcall(Q.InitDB, QuietLedgerDB)
            if ok and not db then
                -- Written by a newer version: its diagnostic log is left alone as well.
                Q.broken = "your saved data comes from a newer version of Quiet Ledger. Tracking is off and nothing was changed - please update the addon."
            elseif not ok then
                Q.InitDebug()
                Q.Debug("error", "could not read saved data: " .. tostring(db))
                Q.broken = "could not read your saved data, so tracking is off for now and nothing was changed. Details: " .. tostring(db)
            else
                Q.InitDebug()
                QuietLedgerDB, Q.db = db, db
                if why == "reset" then Q.notice = "the saved data was not in a format this version can read, so tracking starts from scratch." end
                -- Housekeeping, once per session. Errors recorded by another version say
                -- nothing about this one.
                for where, e in pairs(db.errors or {}) do
                    if type(e) ~= "table" or e.v ~= Q.VERSION then db.errors[where] = nil end
                end
                safe("fold old days", Q.Compact, db)
            end
        end
        return
    end
    if event == "PLAYER_LOGIN" then
        -- Said here, not at load: the chat window is not ready that early.
        if Q.broken then Q.Print("|cffff6060" .. Q.broken .. "|r") end
        if Q.notice and not Q.broken then Q.Print(Q.notice) end
    end
    if Q.broken or not Q.db then return end
    if event == "PLAYER_LOGIN" then
        safe("login", login)
        if Q.UI then safe("ui", Q.UI.Init, Q.UI) end
        return
    end
    local fn = handlers[event]
    if fn then safe(event, fn, ...) end
end)
