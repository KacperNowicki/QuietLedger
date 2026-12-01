-- Quiet Ledger: where your gold comes from and where it goes.
-- Core: saved data layout, categories, formatting, and the one function that records gold.
local addonName, Q = ...
Q.SCHEMA = 10
Q.LOG_LIMIT = 3000

-- Display order matters: this is how sources are listed when amounts tie.
-- "internal" sources move gold between your own characters; they never count as gained or spent.
Q.CATEGORIES = {
    { id = "ahsale",   name = "Auction sales",      color = "ffd36b" },
    { id = "ahbuy",    name = "Auction purchases",  color = "e8a25a" },
    { id = "ahfee",    name = "Auction fees",       color = "c98a5a", note = "Deposits paid, cancel fees; returned deposits count back in." },
    { id = "vendor",   name = "Vendors",            color = "9fd19a" },
    { id = "repair",   name = "Repairs",            color = "d98c8c" },
    { id = "loot",     name = "Loot",               color = "e6d17a" },
    { id = "quest",    name = "Quests",             color = "8cc7e6" },
    { id = "orders",   name = "Crafting orders",    color = "b49ae6" },
    { id = "trade",    name = "Trades",             color = "7ad6c9" },
    { id = "mail",     name = "Mail",               color = "a8b8c8", note = "Gold mailed by or to other players, postage, COD." },
    { id = "travel",   name = "Flight paths",       color = "9ab0e6" },
    { id = "trainer",  name = "Trainers",           color = "c8b48c" },
    { id = "barber",   name = "Barber",             color = "e69ac0" },
    { id = "transmog", name = "Transmog",           color = "c09ae6" },
    { id = "guild",    name = "Guild bank",         color = "8ce6a8" },
    { id = "bmah",     name = "Black Market",       color = "a06060" },
    { id = "services", name = "Other services",     color = "a0a0a0", note = "Bank tabs, stable, void storage and similar NPCs." },
    { id = "offline",  name = "While logged out",   color = "808080", note = "Your gold changed between sessions (another PC, or the addon was off)." },
    { id = "unknown",  name = "Not identified",     color = "707070", note = "Gold changed with no recognisable cause. Should be rare." },
    { id = "transfer", name = "Between your characters", color = "6a8aa0", internal = true,
      note = "Mail, trades and Warband bank moves between your own characters. Not counted as gained or spent." },
}
Q.CAT = {}
for i, c in ipairs(Q.CATEGORIES) do c.order = i; Q.CAT[c.id] = c end

local floor, abs = math.floor, math.abs

-- Values from the game ---------------------------------------------------------
-- In some situations (mostly inside instances) the game hands addons "secret" values: they
-- can be passed around but not compared, joined or saved. These two turn anything the game
-- returned into a plain number or text, or nil when it can't be used.

local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

function Q.Number(v)
    if isSecret(v) then return nil end
    return tonumber(v)
end

function Q.Text(v)
    if isSecret(v) or type(v) ~= "string" then return nil end
    return v
end

-- A number from the saved data: 0 when it is missing or damaged.
local function num(v) return type(v) == "number" and v or 0 end

-- Characters -----------------------------------------------------------------

-- "Area 52" and "Azjol-Nerub" are written Area52 and AzjolNerub in character names.
function Q.NormalizeRealm(realm)
    return (string.gsub(realm or "", "[ %-]", ""))
end

function Q.CharKey(name, realm)
    return name .. "-" .. Q.NormalizeRealm(realm)
end

-- Returns the character key if `name` (as shown on mail or trade) is one of yours.
-- The name comes as "Name" (your own realm) or "Name-Realm", with the realm in either spelling.
function Q.FindAlt(name)
    name = Q.Text(name)
    if not name or name == "" or not Q.db then return end
    local who, realm = string.match(name, "^([^%-]+)%-(.+)$")
    local key = Q.CharKey((string.gsub(who or name, " ", "")), realm or Q.realm)
    if Q.db.chars[key] then return key end
    local lower = string.lower(key)
    for k in pairs(Q.db.chars) do if string.lower(k) == lower then return k end end
end

function Q.TotalGold(charKey)
    local db = Q.db
    if charKey and charKey ~= "all" then
        local c = db.chars[charKey]
        return type(c) == "table" and num(c.gold) or 0
    end
    local total = num(db.warband.gold)
    for _, c in pairs(db.chars) do
        if type(c) == "table" then total = total + num(c.gold) end
    end
    return total
end

-- Time -----------------------------------------------------------------------

function Q.Day(stamp) return date("%Y-%m-%d", stamp or time()) end

local PERIOD_DAYS = { today = 1, week = 7, month = 30 }

-- A moment on the first day of a period, at `hour` o'clock local time. Counted in calendar
-- days, because the days the clocks change are 23 or 25 hours long.
local function periodFirstDay(period, hour)
    local days = PERIOD_DAYS[period]
    if not days then return end
    local t = date("*t", time())
    t.day, t.hour, t.min, t.sec, t.isdst = t.day - (days - 1), hour, 0, 0, nil
    return time(t)
end

-- First day key included in a period ("today", "week", "month", "all").
function Q.PeriodStart(period)
    local noon = periodFirstDay(period, 12)
    return noon and Q.Day(noon) or "0000-00-00"
end

-- The start of that day as a time stamp (0 for "all").
function Q.PeriodStartTime(period)
    return periodFirstDay(period, 0) or 0
end

-- Formatting -----------------------------------------------------------------

local GOLD, SILVER, COPPER = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"

local function thousands(n)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    local s = tostring(n)
    local count
    repeat s, count = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2") until count == 0
    return s
end

-- 1234567 copper -> "123g 45s"; big amounts drop silver/copper so columns stay readable.
function Q.Money(copper, signed)
    copper = floor((copper or 0) + 0.5)
    local sign = ""
    if copper < 0 then sign = "-" elseif signed and copper > 0 then sign = "+" end
    copper = abs(copper)
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    local text
    if g >= 1000 then text = thousands(g) .. GOLD
    elseif g > 0 then text = g .. GOLD .. (s > 0 and (" " .. s .. SILVER) or "")
    elseif s > 0 then text = s .. SILVER .. (c > 0 and (" " .. c .. COPPER) or "")
    else text = c .. COPPER end
    return sign .. text
end

function Q.ColorMoney(copper)
    if not copper or copper == 0 then return "|cff8a8a8a" .. Q.Money(0) .. "|r" end
    return (copper > 0 and "|cff5fd38a" or "|cffef6b6b") .. Q.Money(copper, true) .. "|r"
end

function Q.Ago(stamp)
    if not stamp then return "never" end
    local d = time() - stamp
    if d < 90 then return "just now" end
    if d < 3600 then return floor(d / 60) .. " min ago" end
    if d < 86400 then return floor(d / 3600) .. " h ago" end
    return floor(d / 86400) .. " days ago"
end

function Q.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffd8b56aQuiet Ledger|r: " .. msg)
end

-- Diagnostics ----------------------------------------------------------------
-- A small, separate saved variable (QuietLedgerDebug) with anything that looked wrong, so a
-- bug report has something to go on. Kinds: "error" (Lua errors), "unknown" (gold changes
-- with no recognisable cause), "expired" (expected payments that never came), "offline"
-- (gold changed while logged out), and one "login" / "logout" line per session.
-- Capped, so it never grows big.
Q.DEBUG_LIMIT = 600

function Q.Debug(kind, msg)
    local d = QuietLedgerDebug
    if type(d) ~= "table" or type(d.entries) ~= "table" then return end
    if isSecret(msg) then msg = "(text hidden by the game)" end
    local e = d.entries
    e[#e + 1] = { t = time(), k = kind, c = Q.me, m = tostring(msg) }
    if #e > Q.DEBUG_LIMIT + 100 then
        local keep = {}
        for i = #e - Q.DEBUG_LIMIT + 1, #e do keep[#keep + 1] = e[i] end
        d.entries = keep
    end
    if type(d.counts) ~= "table" then d.counts = {} end
    d.counts[kind] = (d.counts[kind] or 0) + 1
end

function Q.InitDebug()
    local d = QuietLedgerDebug
    if type(d) ~= "table" or type(d.entries) ~= "table" then d = { entries = {}, counts = {}, since = time() } end
    if type(d.counts) ~= "table" then d.counts = {} end
    d.version = Q.VERSION
    QuietLedgerDebug = d
end

-- The version number is written in one place only: the .toc file.
Q.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")) or "unknown"

-- Saved data -----------------------------------------------------------------
--[[
QuietLedgerDB = {
  schema = 10,
  chars   = { ["Name-Realm"] = { name, realm, class, gold, seen } },
  warband = { gold, seen },
  days    = { ["2026-11-03"] = { ["Name-Realm"] = { [category] = { i = in, o = out, n = count,
                w = { [item/quest/player] = { i, o, qi, qo } } } } },
              ["2026-07-00"] = { ...the same, for all of that month's days older than KEEP_DAYS... } },
  wealth  = { ["2026-11-03"] = total copper across all characters + warband at end of day },
  log     = { { t = time, c = char, k = category, a = amount, w = what, q = qty }, ... }  -- most recent LOG_LIMIT
  settings = { period, char, tab, minimap = { angle, hide }, position, scale },
  errors  = { [where] = { msg, t = time, n = count, v = version } },   -- Lua errors caught while tracking
}
What is kept, and for how long:
 - totals per day, character and source, with the items/quests/players behind them, for the
   last KEEP_DAYS days;
 - older days folded into one record per month (Q.Compact): the same totals and names, but
   no longer day by day. All-time totals never change because of it;
 - one number per day in `wealth`, forever;
 - the last LOG_LIMIT individual gold changes.
So the file grows with the number of different things you trade in a month, not with every
day you play.
]]

function Q.NewDB()
    return {
        schema = Q.SCHEMA, chars = {}, warband = { gold = 0 }, days = {}, wealth = {}, log = {},
        settings = { period = "week", char = "all", tab = "sources", minimap = { angle = 220 } },
    }
end

-- Returns the database to use for `saved` (the saved variable as the game loaded it), plus
-- "reset" when that held something unreadable and a fresh one was started instead.
-- Data written by a later version of the addon gives nil, "newer": it must be left exactly
-- as it is, so the caller turns tracking off rather than overwrite it.
function Q.InitDB(saved)
    if type(saved) ~= "table" then return Q.NewDB() end
    if type(saved.schema) == "number" and saved.schema > Q.SCHEMA then return nil, "newer" end
    if saved.schema ~= Q.SCHEMA then return Q.NewDB(), next(saved) ~= nil and "reset" or nil end
    -- Same layout: fill in whatever is missing or damaged and keep everything else.
    local defaults = Q.NewDB()
    for k, v in pairs(defaults) do
        if type(saved[k]) ~= type(v) then saved[k] = v end
    end
    for k, v in pairs(defaults.settings) do
        if type(saved.settings[k]) ~= type(v) then saved.settings[k] = v end
    end
    if type(saved.settings.minimap.angle) ~= "number" then saved.settings.minimap.angle = defaults.settings.minimap.angle end
    if type(saved.warband.gold) ~= "number" then saved.warband.gold = 0 end
    if type(saved.errors) ~= "table" then saved.errors = nil end
    for key, c in pairs(saved.chars) do
        if type(c) ~= "table" then
            saved.chars[key] = nil
        else
            if type(c.gold) ~= "number" then c.gold = nil end
            if type(c.seen) ~= "number" then c.seen = nil end
        end
    end
    return saved
end

-- Adds one gold movement to the daily totals and the recent log.
function Q.Add(db, char, cat, amount, what, qty, stamp)
    amount = floor((Q.Number(amount) or 0) + 0.5)
    if amount == 0 then return end
    if not Q.CAT[cat] then cat = "unknown" end
    -- Only plain text and numbers may reach the saved data.
    what, qty = Q.Text(what), Q.Number(qty)
    if what == "" then what = nil end
    stamp = stamp or time()
    local day = Q.Day(stamp)
    -- Damaged saved data is replaced on the way, so a gold change is never half written.
    local d = db.days[day]; if type(d) ~= "table" then d = {}; db.days[day] = d end
    local c = d[char]; if type(c) ~= "table" then c = {}; d[char] = c end
    local e = c[cat]; if type(e) ~= "table" then e = { i = 0, o = 0, n = 0 }; c[cat] = e end
    if type(e.w) ~= "table" then e.w = nil end
    if amount > 0 then e.i, e.o = num(e.i) + amount, num(e.o) else e.i, e.o = num(e.i), num(e.o) - amount end
    e.n = num(e.n) + 1
    if what then Q.AddWhat(e, what, amount, qty) end

    local log = db.log
    local entry = { t = stamp, c = char, k = cat, a = amount, w = what, q = qty }
    log[#log + 1] = entry
    if #log > Q.LOG_LIMIT + 500 then
        local keep = {}
        for i = #log - Q.LOG_LIMIT + 1, #log do keep[#keep + 1] = log[i] end
        db.log = keep
    end
    return entry
end

function Q.AddWhat(e, what, amount, qty)
    if type(e.w) ~= "table" then e.w = {} end
    local w = e.w[what]; if type(w) ~= "table" then w = { i = 0, o = 0 }; e.w[what] = w end
    if amount > 0 then
        w.i, w.o = num(w.i) + amount, num(w.o)
        if qty then w.qi = num(w.qi) + qty end
    else
        w.i, w.o = num(w.i), num(w.o) - amount
        if qty then w.qo = num(w.qo) + qty end
    end
end

-- Attaches an item name to a log entry recorded without one (used when an
-- "Auction won" mail tells us what an earlier AH payment bought).
function Q.NameEntry(db, entry, what, qty)
    what, qty = Q.Text(what), Q.Number(qty)
    if entry.w or not what or what == "" then return end
    entry.w, entry.q = what, qty
    local day = Q.Day(entry.t)
    local d = db.days[day] or db.days[Q.MonthKey(day)]   -- its day may have been folded into the month
    local e = d and d[entry.c] and d[entry.c][entry.k]
    if e then Q.AddWhat(e, what, entry.a, qty) end
end

-- Old days ---------------------------------------------------------------------
-- Day-by-day detail is kept for KEEP_DAYS days. Older days are folded into one record per
-- month, stored in `days` under a key that looks like a day but can never be one:
-- "2026-07-00". It sorts before every real day of its month, so period checks (which
-- compare keys as text) need no special case.
Q.KEEP_DAYS = 90

-- True for the key of a real calendar day ("2026-07-14"), false for a month record.
function Q.IsDayKey(key)
    return type(key) == "string" and string.find(key, "^%d%d%d%d%-%d%d%-%d%d$") ~= nil and string.sub(key, 9) ~= "00"
end

function Q.MonthKey(dayKey) return string.sub(dayKey, 1, 7) .. "-00" end

local function isMonthKey(key)
    return type(key) == "string" and string.find(key, "^%d%d%d%d%-%d%d%-00$") ~= nil
end

-- Adds one source's record (totals and names) onto another. Written so that it cannot
-- fail half way, whatever is in the saved data.
local function mergeRecord(into, e)
    into.i, into.o, into.n = num(into.i) + num(e.i), num(into.o) + num(e.o), num(into.n) + num(e.n)
    if type(e.w) ~= "table" then return end
    if type(into.w) ~= "table" then into.w = {} end
    for name, w in pairs(e.w) do
        if type(w) == "table" then
            local x = into.w[name]
            if type(x) ~= "table" then x = { i = 0, o = 0 }; into.w[name] = x end
            x.i, x.o = num(x.i) + num(w.i), num(x.o) + num(w.o)
            if type(w.qi) == "number" then x.qi = num(x.qi) + w.qi end
            if type(w.qo) == "number" then x.qo = num(x.qo) + w.qo end
        end
    end
end

-- Folds every day older than KEEP_DAYS into its month. Returns how many days were folded.
-- Each source is moved in one step (added to the month, then removed from the day), so
-- nothing is counted twice or lost even if this stops in the middle.
function Q.Compact(db, now)
    -- Folding can't be undone, so a PC clock that runs ahead of the game's is not believed.
    if not now and GetServerTime and time() - (Q.Number(GetServerTime()) or time()) > 86400 then return 0 end
    local t = date("*t", now or time())
    t.day, t.hour, t.min, t.sec, t.isdst = t.day - Q.KEEP_DAYS, 12, 0, 0, nil
    local cutoff = Q.Day(time(t))
    local old
    for day in pairs(db.days) do
        if Q.IsDayKey(day) and day < cutoff then old = old or {}; old[#old + 1] = day end
    end
    if not old then return 0 end
    for _, day in ipairs(old) do
        local perChar, key = db.days[day], Q.MonthKey(day)
        if type(perChar) == "table" then
            local month = db.days[key]
            if type(month) ~= "table" then month = {}; db.days[key] = month end
            for char, cats in pairs(perChar) do
                if type(cats) == "table" then
                    local target = month[char]
                    if type(target) ~= "table" then target = {}; month[char] = target end
                    for cat, e in pairs(cats) do
                        if type(e) == "table" then
                            local into = target[cat]
                            if type(into) ~= "table" then into = { i = 0, o = 0, n = 0 }; target[cat] = into end
                            mergeRecord(into, e)
                        end
                        cats[cat] = nil
                    end
                end
            end
        end
        db.days[day] = nil
    end
    return #old
end

-- The earliest day there is day-by-day data for, as a time stamp (noon), or nil.
function Q.FirstDay()
    local first
    for day in pairs(Q.db.days) do
        if Q.IsDayKey(day) and (not first or day < first) then first = day end
    end
    if not first then return end
    local y, m, d = string.match(first, "^(%d+)-(%d+)-(%d+)$")
    return time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
end

function Q.SetWealth()
    if Q.db then Q.db.wealth[Q.Day()] = Q.TotalGold() end
end

-- Reports ------------------------------------------------------------------

-- Sums everything in a period. Returns totals, per-category, per-character and per-day tables.
-- `days` holds real days only. Days older than KEEP_DAYS are in `months` instead, one row
-- per month ("2026-07" = what those days of July added up to); only "all" reaches them.
function Q.Query(period, charFilter)
    local from = Q.PeriodStart(period)
    local r = { gained = 0, spent = 0, cats = {}, chars = {}, days = {}, months = {}, whats = {} }
    -- Anything in the saved data that is not what it should be is skipped, not trusted.
    for day, perChar in pairs(Q.db.days) do
        if type(day) == "string" and day >= from and type(perChar) == "table" then
            local dayRow = { i = 0, o = 0 }
            if isMonthKey(day) then r.months[string.sub(day, 1, 7)] = dayRow else r.days[day] = dayRow end
            for char, cats in pairs(perChar) do
                if (charFilter == "all" or charFilter == char) and type(cats) == "table" then
                    local charRow = r.chars[char] or { i = 0, o = 0 }; r.chars[char] = charRow
                    for cat, e in pairs(cats) do
                        if type(e) == "table" then
                            local info = Q.CAT[cat] or Q.CAT.unknown
                            local gained, spent = num(e.i), num(e.o)
                            local row = r.cats[cat]
                            if not row then row = { id = cat, i = 0, o = 0, n = 0, w = {} }; r.cats[cat] = row end
                            row.i, row.o, row.n = row.i + gained, row.o + spent, row.n + num(e.n)
                            for what, w in pairs(type(e.w) == "table" and e.w or {}) do
                                if type(w) == "table" then
                                    local x = row.w[what]
                                    if not x then x = { name = what, i = 0, o = 0, qi = 0, qo = 0 }; row.w[what] = x end
                                    x.i, x.o = x.i + num(w.i), x.o + num(w.o)
                                    x.qi, x.qo = x.qi + num(w.qi), x.qo + num(w.qo)
                                end
                            end
                            if not info.internal then
                                r.gained, r.spent = r.gained + gained, r.spent + spent
                                charRow.i, charRow.o = charRow.i + gained, charRow.o + spent
                                dayRow.i, dayRow.o = dayRow.i + gained, dayRow.o + spent
                            end
                        end
                    end
                end
            end
        end
    end
    r.net = r.gained - r.spent
    return r
end

-- Recent log entries, newest first, filtered. The whole log is looked at instead of stopping
-- at the first older entry: it is short, and it is not guaranteed to be in time order (the
-- PC clock can be set back).
function Q.RecentLog(period, charFilter, limit)
    local from, out = Q.PeriodStartTime(period), {}
    local log = Q.db.log
    for i = #log, 1, -1 do
        local e = log[i]
        if e.t >= from and (charFilter == "all" or charFilter == e.c) then
            out[#out + 1] = e
            if #out >= (limit or 1000) then break end
        end
    end
    return out
end

-- Addon compartment (the minimap addon list) --------------------------------

-- With tracking off (no usable saved data, see Q.broken in Tracker.lua) there is nothing to show.
function QuietLedger_OnAddonCompartmentClick() if Q.UI and Q.db then Q.UI:Toggle() end end
function QuietLedger_OnAddonCompartmentEnter(_, button)
    if Q.UI and Q.db then Q.UI:ShowSummaryTooltip(button or GameTooltip:GetOwner() or UIParent) end
end
function QuietLedger_OnAddonCompartmentLeave() GameTooltip:Hide() end
