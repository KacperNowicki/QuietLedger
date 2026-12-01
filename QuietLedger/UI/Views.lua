-- Views: turn the saved numbers into the lists shown in the window.
-- Each function returns a view for UI.BuildTable (see Table.lua for the format).
local _, Q = ...
local UI = Q.UI
local C = UI.C

local Views = {}
UI.Views = Views

UI.PERIODS = {
    { value = "today", text = "Today" },
    { value = "week", text = "Last 7 days" },
    { value = "month", text = "Last 30 days" },
    { value = "all", text = "All time" },
}
UI.PERIOD_NAME = { today = "Today", week = "Last 7 days", month = "Last 30 days", all = "All time" }
local NOTHING = {
    today = "Nothing recorded today",
    week = "Nothing recorded in the last 7 days",
    month = "Nothing recorded in the last 30 days",
    all = "Nothing recorded yet",
}
local PERIOD_WORDS = { today = "today", week = "in the last 7 days", month = "in the last 30 days", all = "so far" }
UI.PERIOD_WORDS = PERIOD_WORDS

local QUIET, FAINT = { 1, 1, 1, 0.5 }, { 1, 1, 1, 0.25 }
local GAIN_SOFT = { C.gain[1], C.gain[2], C.gain[3], 1 }

local function settings() return Q.db.settings end

---------------------------------------------------------------------------
-- Shared helpers
---------------------------------------------------------------------------

local dotColors = {}
local function SourceColor(info)
    local color = dotColors[info.id]
    if not color then
        color = UI.Hex(info.color or "a0a0a0")
        dotColors[info.id] = color
    end
    return color
end

local function SignColor(value)
    if value > 0 then return C.gain end
    if value < 0 then return C.loss end
    return C.zero
end
UI.SignColor = SignColor

-- An amount for a "Gained" or "Spent" cell: a faint dash when there is nothing.
local function Amount(row, column, value)
    if value and value > 0 then
        row.cells[column] = Q.Money(value)
    else
        row.cells[column] = "-"
        row.colors[column] = FAINT
    end
end

-- Gained minus spent, green or red.
local function Net(row, column, value)
    row.cells[column] = Q.ColorMoney(value)
    row.colors[column] = SignColor(value)
end

local function Count(row, column, value)
    if value and value > 0 then
        row.cells[column] = tostring(value)
    else
        row.cells[column] = ""
    end
end

-- The character's name in its class color.
function UI.CharName(key)
    local char = Q.db.chars[key]
    if not char then return key end
    local name = char.name or key
    local color = char.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[char.class]
    if color and type(color.colorStr) == "string" then
        return "|c" .. color.colorStr .. name .. "|r"
    end
    return name
end

-- "Name  Realm", or "All characters".
function UI.CharLabel(key)
    if key == "all" then return "All characters" end
    local char = Q.db.chars[key]
    if not char then return key end
    return UI.CharName(key) .. "  " .. UI.CODE.quiet .. (char.realm or "") .. "|r"
end

-- What to show when a list has no rows.
local function Empty(view, subject)
    local s = settings()
    local period = s.period
    local info = { title = NOTHING[period] or NOTHING.all }
    if subject then
        info.title = ("No %s %s"):format(subject, PERIOD_WORDS[period] or "")
    end
    if next(Q.db.days) == nil then
        info.title = "Nothing recorded yet"
        info.body = "Quiet Ledger starts counting when you install it. Loot, sell or buy something and it shows up here."
    elseif s.char ~= "all" then
        info.body = "You are looking at one character only."
        info.action = { text = "Show all characters", func = function() UI.SetChar("all") end }
    elseif period ~= "all" then
        info.body = "Pick a longer period to see more."
        info.action = { text = "Show all time", func = function() UI.SetPeriod("all") end }
    end
    view.empty = info
    view.hint = ""
    return view
end

local function Each(count, total)
    if count and count > 0 then
        return ("%s  (%s each)"):format(Q.Money(total), Q.Money(total / count))
    end
    return Q.Money(total)
end

---------------------------------------------------------------------------
-- By source: one row per kind of income or cost
---------------------------------------------------------------------------

local function SourceTip(row)
    local info, cat = row.info, row.cat
    local lines = { title = info.name }
    if info.note then lines[#lines + 1] = { text = info.note } end
    lines[#lines + 1] = { label = info.internal and "Moved in" or "Gained", value = Q.Money(cat.i), color = (not info.internal and cat.i > 0) and C.gain or nil }
    lines[#lines + 1] = { label = info.internal and "Moved out" or "Spent", value = Q.Money(cat.o), color = (not info.internal and cat.o > 0) and C.loss or nil }
    if not info.internal then
        lines[#lines + 1] = { label = "Net (gained minus spent)", value = Q.Money(cat.i - cat.o, true), color = SignColor(cat.i - cat.o) }
    end
    lines[#lines + 1] = { label = "Times", value = tostring(cat.n) }
    if row.chevron then lines[#lines + 1] = { hint = "Click to see what is behind it." } end
    return lines
end

function Views.sources(result)
    local view = {
        key = "sources", dots = true, chevrons = true, rows = {}, noun = { "source", "sources" },
        defaultSort = { by = "net", desc = true },
        hint = "Click a source to see the items, quests or players behind it.",
        columns = {
            { title = "Source", sort = "name", asc = true },
            { title = "Times", w = 80, align = "RIGHT", sort = "n", tip = "How many separate gold changes were recorded." },
            { title = "Gained", w = 140, align = "RIGHT", sort = "i", bar = "gain", barGroup = "flow" },
            { title = "Spent", w = 140, align = "RIGHT", sort = "o", bar = "loss", barGroup = "flow" },
            { title = "Net", w = 140, align = "RIGHT", sort = "net", tip = "Gained minus spent." },
        },
    }
    local ids = {}
    for id in pairs(result.cats) do ids[#ids + 1] = id end
    table.sort(ids)
    for index, id in ipairs(ids) do
        local cat = result.cats[id]
        local info = Q.CAT[id] or Q.CAT.unknown
        local row = { id = id, info = info, cat = cat, cells = {}, colors = {}, tip = SourceTip,
            order = Q.CAT[id] and info.order or (1000 + index), dot = SourceColor(info),
            chevron = next(cat.w) ~= nil }
        if info.internal then
            row.pin, row.quiet = "bottom", true
            row.sort = {}
            row.cells[1] = info.name .. "  " .. UI.CODE.faint .. "not counted|r"
            row.cells[2] = tostring(cat.n)
            row.cells[3] = cat.i > 0 and Q.Money(cat.i) or "-"
            row.cells[4] = cat.o > 0 and Q.Money(cat.o) or "-"
            row.cells[5] = ""
        else
            row.sort = { name = info.name, n = cat.n, i = cat.i, o = cat.o, net = cat.i - cat.o }
            row.bars = { [3] = cat.i, [4] = cat.o }
            row.cells[1] = info.name
            row.cells[2] = tostring(cat.n)
            row.colors[2] = QUIET
            Amount(row, 3, cat.i)
            Amount(row, 4, cat.o)
            Net(row, 5, cat.i - cat.o)
        end
        view.rows[#view.rows + 1] = row
    end
    view.onClick = function(row, button)
        if button == "LeftButton" and row.chevron then UI.Drill(row.id) end
    end
    if #view.rows == 0 then return Empty(view) end
    return view
end

---------------------------------------------------------------------------
-- What is behind one source: its items, quests or players
---------------------------------------------------------------------------

local function DetailTip(row)
    local s = row.sort
    local lines = { title = row.name }
    if row.rest then
        lines[#lines + 1] = { text = "Gold changes in this source that came without an item or a name." }
    end
    if (s.qi or 0) > 0 then
        lines[#lines + 1] = { label = "Sold " .. s.qi, value = Each(s.qi, row.i), color = C.gain }
    elseif row.i > 0 then
        lines[#lines + 1] = { label = row.internal and "Moved in" or "Gained", value = Q.Money(row.i), color = not row.internal and C.gain or nil }
    end
    if (s.qo or 0) > 0 then
        lines[#lines + 1] = { label = "Bought " .. s.qo, value = Each(s.qo, row.o), color = C.loss }
    elseif row.o > 0 then
        lines[#lines + 1] = { label = row.internal and "Moved out" or "Spent", value = Q.Money(row.o), color = not row.internal and C.loss or nil }
    end
    if row.i > 0 and row.o > 0 and not row.internal then
        lines[#lines + 1] = { label = "Net (gained minus spent)", value = Q.Money(row.i - row.o, true), color = SignColor(row.i - row.o) }
    end
    return lines
end

function Views.drill(result, id)
    local info = Q.CAT[id] or Q.CAT.unknown
    local cat = result.cats[id]
    local view = {
        key = "drill", rows = {}, noun = { "name", "names" },
        hint = info.internal and "Gold moved between your own characters is listed here but never counted as gained or spent."
            or "What made up this source.",
        crumb = { back = "All sources", name = info.name, dot = SourceColor(info), note = info.note },
    }

    local names = {}
    local sumIn, sumOut, anySold, anyBought = 0, 0, false, false
    if cat then
        for name, what in pairs(cat.w) do
            names[#names + 1] = name
            sumIn, sumOut = sumIn + what.i, sumOut + what.o
            if (what.qi or 0) > 0 then anySold = true end
            if (what.qo or 0) > 0 then anyBought = true end
        end
    end
    table.sort(names)
    -- Gold in this source that came with no item or name attached.
    local restIn = cat and math.max(0, cat.i - sumIn) or 0
    local restOut = cat and math.max(0, cat.o - sumOut) or 0

    -- Only the columns that have something in them: a source that only earns shows no
    -- "Spent", and "Net" appears only when there are both gains and costs to compare.
    local hasIn, hasOut = sumIn + restIn > 0, sumOut + restOut > 0
    local columns = { { title = "Name", sort = "name", asc = true } }
    local sold, gained, bought, spent, net
    local function column(spec)
        columns[#columns + 1] = spec
        return #columns
    end
    if anySold then sold = column({ title = "Sold", w = 80, align = "RIGHT", sort = "qi", tip = "How many you sold." }) end
    if hasIn or not hasOut then
        gained = column({ title = info.internal and "Moved in" or "Gained", w = 140, align = "RIGHT", sort = "i", bar = "gain", barGroup = "flow" })
    end
    if anyBought then bought = column({ title = "Bought", w = 80, align = "RIGHT", sort = "qo", tip = "How many you bought." }) end
    if hasOut then
        spent = column({ title = info.internal and "Moved out" or "Spent", w = 140, align = "RIGHT", sort = "o", bar = "loss", barGroup = "flow" })
    end
    if hasIn and hasOut and not info.internal then
        net = column({ title = "Net", w = 140, align = "RIGHT", sort = "net", tip = "Gained minus spent." })
    end
    view.columns = columns
    view.defaultSort = { by = net and "net" or (gained and "i" or "o"), desc = true }

    local function add(name, i, o, qi, qo, order)
        local row = { name = name, i = i, o = o, order = order, cells = { name }, colors = {}, tip = DetailTip, internal = info.internal,
            sort = { name = name, i = i, o = o, qi = qi, qo = qo, net = i - o } }
        if sold then Count(row, sold, qi); row.colors[sold] = QUIET end
        if bought then Count(row, bought, qo); row.colors[bought] = QUIET end
        if gained then Amount(row, gained, i) end
        if spent then Amount(row, spent, o) end
        if net then Net(row, net, i - o) end
        if not info.internal then
            row.bars = {}
            if gained then row.bars[gained] = i end
            if spent then row.bars[spent] = o end
        end
        view.rows[#view.rows + 1] = row
        return row
    end

    for index, name in ipairs(names) do
        local what = cat.w[name]
        add(name, what.i, what.o, what.qi or 0, what.qo or 0, index)
    end
    if restIn > 0 or restOut > 0 then
        local row = add("Everything else", restIn, restOut, 0, 0, #names + 1)
        row.pin, row.quiet, row.rest, row.sort = "bottom", true, true, {}
    end

    if #view.rows == 0 then
        Empty(view)
        view.empty.title = ("Nothing recorded for %s %s"):format(info.name, PERIOD_WORDS[settings().period] or "")
    end
    return view
end

---------------------------------------------------------------------------
-- By item: everything bought and sold, auction house and vendors together
---------------------------------------------------------------------------

local ITEM_SOURCES = { ahsale = true, ahbuy = true, ahfee = true, vendor = true }
local NOT_ITEMS = { Refunds = true, ["Cancel fees"] = true }

local function ItemTip(row)
    local s = row.sort
    local lines = { title = row.name }
    if s.qi > 0 or s.i > 0 then
        lines[#lines + 1] = { label = s.qi > 0 and ("Sold " .. s.qi) or "Sold", value = Each(s.qi, s.i), color = C.gain }
    end
    if s.qo > 0 or s.o > 0 then
        lines[#lines + 1] = { label = s.qo > 0 and ("Bought " .. s.qo) or "Bought", value = Each(s.qo, s.o), color = C.loss }
    end
    if s.fee > 0 then
        lines[#lines + 1] = { label = "Auction fees paid", value = Q.Money(s.fee), color = C.loss }
    elseif s.fee < 0 then
        lines[#lines + 1] = { label = "Auction deposits returned", value = Q.Money(-s.fee), color = C.gain }
    end
    lines[#lines + 1] = { label = "Net (gained minus spent and fees)", value = Q.Money(s.net, true), color = SignColor(s.net) }
    lines[#lines + 1] = { text = "Sales are counted after the auction house cut. Items that come in several quality ranks are added together under one name." }
    return lines
end

function Views.items(result)
    local view = {
        key = "items", rows = {}, noun = { "item", "items" },
        defaultSort = { by = "net", desc = true },
        hint = "Everything you bought and sold at the auction house and at vendors.",
        columns = {
            { title = "Item", sort = "name", asc = true },
            { title = "Sold", w = 64, align = "RIGHT", sort = "qi", tip = "How many you sold." },
            { title = "Gained", w = 120, align = "RIGHT", sort = "i", bar = "gain", barGroup = "flow" },
            { title = "Bought", w = 70, align = "RIGHT", sort = "qo", tip = "How many you bought." },
            { title = "Spent", w = 120, align = "RIGHT", sort = "o", bar = "loss", barGroup = "flow" },
            { title = "Auction fees", w = 110, align = "RIGHT", sort = "fee", tip = "Auction deposits and cancel fees you paid for this item, minus deposits you got back. Green with a plus means you got back more than you paid in this period." },
            { title = "Net", w = 120, align = "RIGHT", sort = "net", tip = "Gained minus spent and fees." },
        },
    }
    local items, names = {}, {}
    for id, cat in pairs(result.cats) do
        if ITEM_SOURCES[id] then
            for name, what in pairs(cat.w) do
                if not NOT_ITEMS[name] then
                    local item = items[name]
                    if not item then
                        item = { i = 0, o = 0, qi = 0, qo = 0, fee = 0 }
                        items[name] = item
                        names[#names + 1] = name
                    end
                    if id == "ahfee" then
                        item.fee = item.fee + what.o - what.i
                    else
                        item.i, item.o = item.i + what.i, item.o + what.o
                        item.qi, item.qo = item.qi + (what.qi or 0), item.qo + (what.qo or 0)
                    end
                end
            end
        end
    end
    table.sort(names)
    for index, name in ipairs(names) do
        local item = items[name]
        local net = item.i - item.o - item.fee
        local row = { name = name, order = index, cells = { name }, colors = {}, tip = ItemTip,
            bars = { [3] = item.i, [5] = item.o },
            sort = { name = name, i = item.i, o = item.o, qi = item.qi, qo = item.qo, fee = item.fee, net = net } }
        Count(row, 2, item.qi); row.colors[2] = QUIET
        Amount(row, 3, item.i)
        Count(row, 4, item.qo); row.colors[4] = QUIET
        Amount(row, 5, item.o)
        if item.fee > 0 then
            row.cells[6] = Q.Money(item.fee)
        elseif item.fee < 0 then
            row.cells[6], row.colors[6] = Q.Money(-item.fee, true), C.gain
        else
            row.cells[6], row.colors[6] = "-", FAINT
        end
        Net(row, 7, net)
        view.rows[index] = row
    end
    if #view.rows == 0 then return Empty(view, "items bought or sold") end
    return view
end

---------------------------------------------------------------------------
-- By character
---------------------------------------------------------------------------

local function CharTip(row)
    if row.warband then
        local seen = Q.db.warband and Q.db.warband.seen
        return { title = "Warband bank", { text = "Gold in the bank your characters share. It counts in your total." },
            seen and { label = "Last checked", value = Q.Ago(seen) } or nil }
    end
    local char = Q.db.chars[row.key]
    if not char then return nil end
    local s = row.sort
    local lines = { title = (char.name or row.key) .. (char.realm and (" - " .. char.realm) or "") }
    if char.gold then
        lines[#lines + 1] = { label = "Gold now", value = Q.Money(char.gold) }
    else
        lines[#lines + 1] = { text = "Quiet Ledger has not seen this character's gold yet. Log in on it once and the amount shows up." }
    end
    local period = " (" .. string.lower(UI.PERIOD_NAME[settings().period] or "") .. ")"
    lines[#lines + 1] = { label = "Gained" .. period, value = Q.Money(s.i), color = s.i > 0 and C.gain or nil }
    lines[#lines + 1] = { label = "Spent" .. period, value = Q.Money(s.o), color = s.o > 0 and C.loss or nil }
    lines[#lines + 1] = { hint = row.selected and "Click to show all characters again." or "Click to show only this character." }
    if row.key ~= Q.me then
        lines[#lines + 1] = { hint = "Right-click to forget a character you deleted." }
    end
    return lines
end

function Views.chars(result)
    local view = {
        key = "chars", rows = {}, noun = { "character", "characters" },
        defaultSort = { by = "gold", desc = true },
        hint = "Click a character to show only that character. Right-click to forget one you deleted.",
        columns = {
            { title = "Character", sort = "name", asc = true },
            { title = "Gold now", w = 150, align = "RIGHT", sort = "gold", bar = "plain", tip = "What the character had when you last played it." },
            { title = "Gained", w = 120, align = "RIGHT", sort = "i", bar = "gain", barGroup = "flow" },
            { title = "Spent", w = 120, align = "RIGHT", sort = "o", bar = "loss", barGroup = "flow" },
            { title = "Net", w = 120, align = "RIGHT", sort = "net", tip = "Gained minus spent." },
            { title = "Last played", w = 110, align = "RIGHT", sort = "seen" },
        },
    }
    local warband = Q.db.warband or {}
    view.rows[1] = { warband = true, pin = "top", order = 0, sort = {}, tip = CharTip, colors = { [6] = QUIET },
        bars = { [2] = warband.gold or 0 },
        cells = { "Warband bank", Q.Money(warband.gold or 0), "", "", "", "" } }

    local keys = {}
    for key in pairs(Q.db.chars) do keys[#keys + 1] = key end
    table.sort(keys)
    local selected = settings().char
    for index, key in ipairs(keys) do
        local char = Q.db.chars[key]
        local flow = result.chars[key] or { i = 0, o = 0 }
        local me = key == Q.me
        local row = { key = key, order = index, tip = CharTip, selected = key == selected, colors = {},
            cells = { UI.CharLabel(key) },
            bars = { [2] = char.gold or 0, [3] = flow.i, [4] = flow.o },
            sort = { name = char.name or key, gold = char.gold, i = flow.i, o = flow.o, net = flow.i - flow.o,
                seen = me and (time() + 1) or char.seen } }
        if char.gold then
            row.cells[2] = Q.Money(char.gold)
        else
            row.cells[2], row.colors[2] = "not known yet", QUIET
        end
        Amount(row, 3, flow.i)
        Amount(row, 4, flow.o)
        if flow.i > 0 or flow.o > 0 then
            Net(row, 5, flow.i - flow.o)
        else
            row.cells[5], row.colors[5] = "-", FAINT
        end
        if me then
            row.cells[6], row.colors[6] = "playing now", GAIN_SOFT
        else
            row.cells[6], row.colors[6] = char.seen and Q.Ago(char.seen) or "-", QUIET
        end
        view.rows[#view.rows + 1] = row
    end
    view.total = #keys
    view.onClick = function(row, button)
        if not row.key or not Q.db.chars[row.key] then return end
        if button == "RightButton" then
            UI.AskForget(row.key)
        elseif button == "LeftButton" then
            UI.SetChar(settings().char == row.key and "all" or row.key)
        end
    end
    return view
end

---------------------------------------------------------------------------
-- Recent changes: the last few thousand single gold changes
---------------------------------------------------------------------------

local function LogTip(row)
    local entry = row.entry
    local info = Q.CAT[entry.k] or Q.CAT.unknown
    local lines = { title = entry.w or info.name }
    lines[#lines + 1] = { label = "When", value = UI.Date("%A %d %B, %H:%M", entry.t) }
    lines[#lines + 1] = { label = "Character", value = UI.CharName(entry.c) }
    lines[#lines + 1] = { label = "Source", value = info.name }
    if entry.q and entry.q > 0 then lines[#lines + 1] = { label = "How many", value = tostring(entry.q) } end
    if info.internal then
        lines[#lines + 1] = { label = entry.a >= 0 and "Moved in" or "Moved out", value = Q.Money(math.abs(entry.a)) }
    else
        lines[#lines + 1] = { label = entry.a >= 0 and "Gained" or "Spent", value = Q.Money(math.abs(entry.a)), color = SignColor(entry.a) }
    end
    if info.internal then lines[#lines + 1] = { text = "Moved between your own characters, so not counted as gained or spent." } end
    return lines
end

function Views.log()
    local s = settings()
    local view = {
        key = "log", rows = {}, noun = { "change", "changes" },
        defaultSort = { by = "t", desc = true },
        hint = ("Every single gold change, newest first. The last %d are kept; your totals are kept forever."):format(Q.LOG_LIMIT),
        columns = {
            { title = "When", sort = "t" },
            { title = "Character", w = 150, sort = "char", asc = true },
            { title = "Source", w = 190, sort = "source", asc = true },
            { title = "What", w = 240, sort = "what", asc = true },
            { title = "Amount", w = 130, align = "RIGHT", sort = "a" },
        },
    }
    local entries = Q.RecentLog(s.period, s.char, Q.LOG_LIMIT)
    local today, yesterday = Q.Day(), Q.Day(time() - 86400)
    local recent = time() - 2 * 86400   -- nothing older than this can be today or yesterday
    local names, plain = {}, {}
    for index, entry in ipairs(entries) do
        local info = Q.CAT[entry.k] or Q.CAT.unknown
        local key = entry.c or "?"
        if not names[key] then
            local char = Q.db.chars[key]
            names[key] = UI.CharName(key)
            plain[key] = char and char.name or key
        end
        local day, when = entry.t >= recent and Q.Day(entry.t) or nil, nil
        if day == today then
            when = date("Today %H:%M", entry.t)
        elseif day == yesterday then
            when = date("Yesterday %H:%M", entry.t)
        else
            when = UI.Date("%d %b %H:%M", entry.t)
        end
        local what = entry.w or "-"
        if entry.q and entry.q > 1 then what = what .. "  " .. UI.CODE.quiet .. "x" .. entry.q .. "|r" end
        view.rows[index] = { entry = entry, order = index, tip = LogTip,
            -- Gold moved between your own characters is not gained or spent: no green or red.
            cells = { when, names[key], info.name, what, info.internal and Q.Money(entry.a, true) or Q.ColorMoney(entry.a) },
            colors = { nil, nil, nil, entry.w == nil and FAINT or nil, info.internal and QUIET or SignColor(entry.a) },
            sort = { t = entry.t, char = plain[key], source = info.name, what = entry.w, a = entry.a } }
    end
    if #view.rows == 0 then return Empty(view, "gold changes") end
    return view
end

-- An empty list with just a message, for when the chart has nothing to draw.
function Views.nothing(subject)
    return Empty({ key = "nothing", columns = {}, rows = {} }, subject)
end
