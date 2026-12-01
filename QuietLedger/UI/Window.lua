-- Window: the Quiet Ledger window - header, period and character pickers, the summary
-- cards, the tabs, and the code that fills them in. Nothing here is created until the
-- window is opened for the first time.
local _, Q = ...
local UI = Q.UI
local C = UI.C
local Views = UI.Views
local state = UI.state

local WIDTH, HEIGHT = 920, 704
-- One window unit is one screen pixel on a 1080-pixel-tall screen at 100%.
local BASE_SCALE = 768 / 1080
local PAD = 20
local CONTENT = WIDTH - PAD * 2
local ROWS = 12
local CARD_H = 84

local TABS = {
    { key = "sources", text = "By source" },
    { key = "items", text = "By item" },
    { key = "chars", text = "By character" },
    { key = "days", text = "By day" },
    { key = "log", text = "Recent changes" },
}
UI.TABS = TABS

state.version = 0   -- goes up whenever the saved numbers change

local window

local function settings() return Q.db.settings end

---------------------------------------------------------------------------
-- Scale and position
---------------------------------------------------------------------------

-- The window is drawn at the same size whatever the game's UI scale is, and is shrunk
-- when needed so it always fits on the screen.
local function ComputeScale(userScale)
    local physW, physH = 1920, 1080
    if GetPhysicalScreenSize then
        physW, physH = GetPhysicalScreenSize()
    end
    local aspect = (physH and physH > 0) and (physW / physH) or (16 / 9)
    local effective = BASE_SCALE * userScale
    local fits = math.min(0.94 * 768 / HEIGHT, 0.94 * 768 * aspect / WIDTH)
    effective = math.min(effective, fits)
    return effective / UIParent:GetEffectiveScale()
end

local function SavePosition()
    local left, top = window:GetLeft(), window:GetTop()
    if not left or not top then return end
    local scale = window:GetEffectiveScale()
    settings().position = { left = left * scale, top = top * scale }
end

local function RestorePosition()
    local position = settings().position
    local scale = window:GetEffectiveScale()
    window:ClearAllPoints()
    if type(position) == "table" and type(position.left) == "number" and type(position.top) == "number" then
        -- Keep the whole window on screen even if the screen got smaller since last time.
        local parentScale = UIParent:GetEffectiveScale()
        local screenW, screenH = UIParent:GetWidth() * parentScale, UIParent:GetHeight() * parentScale
        local width, height = WIDTH * scale, HEIGHT * scale
        local left = UI.Clamp(position.left, 0, math.max(0, screenW - width))
        local top = UI.Clamp(position.top, math.min(height, screenH), screenH)
        window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
    else
        window:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
end

function UI.ApplyScale(keepPosition)
    local left, top = window:GetLeft(), window:GetTop()
    local oldScale = window:GetEffectiveScale()
    window:SetScale(ComputeScale(settings().scale or 1))
    if keepPosition and left and top then
        settings().position = { left = left * oldScale, top = top * oldScale }
    end
    RestorePosition()
    if keepPosition then SavePosition() end
end

---------------------------------------------------------------------------
-- Footer: a hint about the current tab, or a short message for a few seconds
---------------------------------------------------------------------------

local statusToken = 0

local function ShowHint()
    if window then window.hint:SetTextColor(1, 1, 1, 0.45); UI.SetText(window.hint, state.hint or "") end
end

function UI.Status(text)
    if not window then return end
    window.hint:SetTextColor(1, 1, 1, 0.85)
    UI.SetText(window.hint, text)
    statusToken = statusToken + 1
    local token = statusToken
    C_Timer.After(5, function()
        if token == statusToken then ShowHint() end
    end)
end

local function SetHint(text)
    state.hint = text
    statusToken = statusToken + 1
    ShowHint()
end

---------------------------------------------------------------------------
-- Summary cards
---------------------------------------------------------------------------

-- The biggest single source of income (or spending), for the line under the number.
local function TopSource(summary, income)
    if not summary.cats then return "" end
    local total = income and summary.gained or summary.spent
    local bestID, best = nil, 0
    for id, cat in pairs(summary.cats) do
        local info = Q.CAT[id]
        local value = income and cat.i or cat.o
        if info and not info.internal and (value > best or (value == best and bestID and info.order < Q.CAT[bestID].order)) then
            bestID, best = id, value
        end
    end
    if not bestID or best <= 0 then return "" end
    local name = string.lower(Q.CAT[bestID].name)
    return (best * 2 >= total and "mostly " or "biggest: ") .. name
end

local function UnknownGold()
    local count = 0
    for _, char in pairs(Q.db.chars) do
        if not char.gold then count = count + 1 end
    end
    return count
end

local function Duration(seconds)
    local minutes = math.floor(seconds / 60)
    if minutes < 60 then return minutes .. " min" end
    return ("%d h %d min"):format(math.floor(minutes / 60), minutes % 60)
end

-- Shows an amount in a card: in `color` when there is something, dimmed when it is zero.
local function CardAmount(card, text, color, dim)
    if dim then
        card.value:SetTextColor(1, 1, 1, 0.5)
    else
        card.value:SetTextColor(color[1], color[2], color[3], 1)
    end
    UI.SetText(card.value, text)
end

local function RefreshCards(summary)
    local s = settings()
    local cards = window.cards

    CardAmount(cards.gained, Q.Money(summary.gained), C.gain, summary.gained <= 0)
    cards.gained.note:SetText(TopSource(summary, true))
    CardAmount(cards.spent, Q.Money(summary.spent), C.loss, summary.spent <= 0)
    cards.spent.note:SetText(TopSource(summary, false))
    CardAmount(cards.net, Q.ColorMoney(summary.net), UI.SignColor(summary.net), false)
    if summary.gained + summary.spent == 0 then
        cards.net.note:SetText("")
    elseif summary.net > 0 then
        cards.net.note:SetText("you came out ahead")
    elseif summary.net < 0 then
        cards.net.note:SetText("you came out behind")
    else
        cards.net.note:SetText("you broke even")
    end

    local gold = cards.gold
    if s.char == "all" then
        local unknown = UnknownGold()
        UI.SetText(gold.value, Q.Money(Q.TotalGold("all")))
        gold.value:SetTextColor(1, 1, 1, 0.95)
        if unknown > 0 then
            gold.note:SetText(unknown == 1 and "1 character not counted yet" or (unknown .. " characters not counted yet"))
        else
            gold.note:SetText("including Warband bank")
        end
    else
        local char = Q.db.chars[s.char]
        if char and char.gold then
            UI.SetText(gold.value, Q.Money(char.gold))
            gold.value:SetTextColor(1, 1, 1, 0.95)
            UI.SetText(gold.note, "this character only")
        else
            gold.value:SetText("Unknown")
            gold.value:SetTextColor(1, 1, 1, 0.5)
            gold.note:SetText("log in on this character once")
        end
    end

    local session = Q.session
    local net = session.i - session.o
    local seconds = math.max(0, time() - session.start)
    CardAmount(cards.session, Q.ColorMoney(net), UI.SignColor(net), false)
    if seconds < 600 then
        cards.session.note:SetText("since you logged in")
    else
        UI.SetText(cards.session.note, Q.Money(net / (seconds / 3600), true) .. " per hour")
    end
end

local function CardTips()
    local cards = window.cards
    local function period() return UI.PERIOD_WORDS[settings().period] or "" end
    UI.AttachTip(cards.gained, function()
        return { title = "Gained", { text = "All the gold you received " .. period() .. ": sales, loot, quest rewards and so on." },
            { text = "Gold moved between your own characters is not counted." } }
    end)
    UI.AttachTip(cards.spent, function()
        return { title = "Spent", { text = "All the gold you paid " .. period() .. ": purchases, repairs, fees and so on." },
            { text = "Gold moved between your own characters is not counted." } }
    end)
    UI.AttachTip(cards.net, function()
        return { title = "Net", { text = "Gained minus spent. Green means you ended up with more gold, red means less." } }
    end)
    UI.AttachTip(cards.gold, function()
        local s = settings()
        if s.char ~= "all" then
            return { title = "Gold now", { text = "What this character had the last time you played it." } }
        end
        local lines = { title = "Gold now", { text = "The gold of every character, as of the last time you played each one, plus your Warband bank." } }
        local warband = Q.db.warband and Q.db.warband.gold or 0
        lines[#lines + 1] = { label = "Characters", value = Q.Money(Q.TotalGold("all") - warband) }
        lines[#lines + 1] = { label = "Warband bank", value = Q.Money(warband) }
        local unknown = UnknownGold()
        if unknown > 0 then
            lines[#lines + 1] = { text = (unknown == 1 and "1 character is" or (unknown .. " characters are"))
                .. " not counted yet. Log in on them once and their gold is added." }
        end
        return lines
    end)
    UI.AttachTip(cards.session, function()
        local session = Q.session
        local seconds = math.max(0, time() - session.start)
        local lines = { title = "This session", { text = "Since you logged in or reloaded the interface, on this character." } }
        lines[#lines + 1] = { label = "Gained", value = Q.Money(session.i), color = session.i > 0 and C.gain or nil }
        lines[#lines + 1] = { label = "Spent", value = Q.Money(session.o), color = session.o > 0 and C.loss or nil }
        lines[#lines + 1] = { label = "Playing for", value = Duration(seconds) }
        if seconds >= 600 then
            lines[#lines + 1] = { label = "Net per hour", value = Q.Money((session.i - session.o) / (seconds / 3600), true) }
        end
        return lines
    end)
end

---------------------------------------------------------------------------
-- Filling in the window
---------------------------------------------------------------------------

local function UpdateCount()
    local text = ""
    if state.tab == "days" and window.chart.frame:IsShown() then
        local chart = window.chart
        if chart.older then
            text = ("last %d days"):format(chart.count)
        else
            text = chart.count == 1 and "1 day" or (chart.count .. " days")
        end
    else
        local tbl = window.table
        local view = tbl.view
        local count = view and #view.rows or 0
        if count > 0 and view.total then
            -- A list with a row that is not one of the things counted (the Warband bank).
            text = view.total .. " " .. (view.total == 1 and view.noun[1] or view.noun[2])
        elseif count > tbl.capacity then
            text = ("%d-%d of %d"):format(tbl.offset + 1, math.min(count, tbl.offset + tbl.capacity), count)
        elseif count > 0 then
            text = count .. " " .. (count == 1 and view.noun[1] or view.noun[2])
        end
    end
    window.count:SetText(text)
end

local function PaintTabs(animate)
    local strip = window.strip
    state.paintedTab = state.tab
    for _, button in ipairs(strip.buttons) do
        local selected = button.key == state.tab
        button.label:SetTextColor(1, 1, 1, selected and 1 or 0.55)
        if selected then
            local targetX = button.x + 6
            strip.underline:SetWidth(button.width - 12)
            local fromX = strip.underlineX or targetX
            strip.underlineX = targetX
            UI.Tween(strip, animate and 0.18 or 0, fromX, targetX, function(x)
                strip.underline:ClearAllPoints()
                strip.underline:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", x, 0)
            end)
        end
    end
end

-- How a list is sorted: the player's last choice for it, if that column is in the list
-- right now, otherwise the list's own order.
local function SortFor(view)
    local chosen = state.sort[view.key]
    if chosen then
        for _, column in ipairs(view.columns) do
            if column.sort == chosen.by then return chosen end
        end
    end
    return view.defaultSort
end

-- Shows the current tab from a query result. No new query is made here.
local function ShowTab(result, keepOffset)
    local s = settings()
    local tab = state.tab
    local tbl, chart = window.table, window.chart
    local view

    if tab == "days" then
        if chart:Render(result, s.period) then
            tbl.frame:Hide()
            chart.frame:Show()
            SetHint(chart.summary)
            UpdateCount()
            return
        end
        if chart.older then
            -- Nothing in the days that can be drawn, but there is older history.
            view = Views.nothing("gold gained or spent")
            view.empty = { title = ("Nothing gained or spent in the last %d days"):format(chart.count),
                body = "Older days are kept as monthly totals. They still count in the numbers above and in the other tabs." }
        else
            view = Views.nothing("gold gained or spent")
        end
    elseif tab == "items" then
        view = Views.items(result)
    elseif tab == "chars" then
        view = Views.chars(result)
    elseif tab == "log" then
        view = Views.log()
    elseif state.drill then
        view = Views.drill(result, state.drill)
    else
        view = Views.sources(result)
    end

    chart.frame:Hide()
    tbl.frame:Show()
    tbl:SetView(view, SortFor(view), keepOffset)
    SetHint(view.hint or "")
end

local function ScheduleMidnight()
    local today = Q.Day()
    if state.midnightFor == today then return end
    state.midnightFor = today
    -- "Today" becomes "yesterday" at midnight: redraw then, if the window is open.
    local midnight = date("*t", time())
    midnight.day, midnight.hour, midnight.min, midnight.sec, midnight.isdst = midnight.day + 1, 0, 0, 2, nil
    local seconds = math.max(1, time(midnight) - time())
    C_Timer.After(seconds, function()
        state.midnightFor = nil
        state.version = state.version + 1
        if window and window:IsShown() then UI:Refresh(true) end
    end)
end

-- Reads the saved numbers once and redraws everything.
local function RefreshNow(keepOffset)
    if not window or not window:IsShown() then return end
    local s = settings()
    if s.char ~= "all" and not Q.db.chars[s.char] then s.char = "all" end
    window.period:SetValue(s.period)
    window.char:Refresh()

    -- The "By character" tab lists every character, so it needs everyone's numbers even
    -- when one character is picked. Everything else uses the picked character's.
    local wanted = state.tab == "chars" and "all" or s.char
    local result = Q.Query(s.period, wanted)
    state.result = result

    local summary = result
    if wanted == s.char then
        state.summary = { period = s.period, char = s.char, version = state.version, result = result }
    else
        local kept = state.summary
        if kept and kept.period == s.period and kept.char == s.char and kept.version == state.version then
            summary = kept.result
        else
            local flow = result.chars[s.char] or { i = 0, o = 0 }
            summary = { gained = flow.i, spent = flow.o, net = flow.i - flow.o }
        end
    end
    RefreshCards(summary)
    if state.paintedTab ~= state.tab then PaintTabs(false) end
    ShowTab(result, keepOffset)
    ScheduleMidnight()
end

-- Window errors go to the diagnostic log instead of breaking gold tracking.
function UI:Refresh(keepOffset)
    Q.Safe("window", RefreshNow, keepOffset)
end

-- Called after every recorded gold change. Free while the window is closed; while it is
-- open, changes are gathered and drawn at most once a second.
function UI:Changed()
    state.version = state.version + 1
    if not window or state.refreshQueued or not window:IsShown() then return end
    state.refreshQueued = true
    C_Timer.After(1, function()
        state.refreshQueued = nil
        UI:Refresh(true)
    end)
end

function UI.SetPeriod(period)
    if not UI.PERIOD_NAME[period] then return end
    settings().period = period
    UI:Refresh()
end

function UI.SetChar(key)
    if key ~= "all" and not Q.db.chars[key] then key = "all" end
    settings().char = key
    -- "By character" lists everyone whoever is picked, so it stays where it was scrolled to.
    UI:Refresh(state.tab == "chars")
end

function UI.SetTab(tab)
    state.tab, state.drill = tab, nil
    settings().tab = tab
    UI.HideTip()
    Q.Safe("window", PaintTabs, true)
    UI:Refresh()
end

-- Opens the list of what is behind one source (nil goes back to all sources).
function UI.Drill(id)
    state.drill = id
    if state.tab == "sources" and state.result and window and window:IsShown() then
        UI.HideTip()
        Q.Safe("window", ShowTab, state.result, false)
    end
end

-- Sorts the list in view by one of its columns; a second click reverses it.
function UI.SortBy(column)
    local view = window and window.table.view
    if not view or not column or not column.sort then return end
    local current = SortFor(view)
    if current and current.by == column.sort then
        state.sort[view.key] = { by = column.sort, desc = not current.desc }
    else
        state.sort[view.key] = { by = column.sort, desc = not column.asc }
    end
    window.table:SetView(view, state.sort[view.key], false)
end

---------------------------------------------------------------------------
-- Forgetting a character
---------------------------------------------------------------------------

function UI.Forget(key)
    local char = Q.db.chars[key]
    if not char or key == Q.me then return end
    Q.db.chars[key] = nil
    if settings().char == key then settings().char = "all" end
    Q.SetWealth()
    state.version = state.version + 1
    UI:Refresh(true)
    UI.Status((char.name or key) .. " was forgotten.")
end

function UI.AskForget(key)
    local char = Q.db.chars[key]
    if not char then return end
    if key == Q.me then
        UI.Status("You are playing this character right now, so it can't be forgotten.")
        return
    end
    local name = char.name or key
    UI.Confirm("Forget " .. name .. "?",
        "Use this for a character you deleted or moved to another account. Its gold stops counting in your total. "
        .. "What it gained and spent in the past still counts in your totals.\n\nIf you play it again, it comes back by itself.",
        "Forget", true, function() UI.Forget(key) end)
end

---------------------------------------------------------------------------
-- Character picker
---------------------------------------------------------------------------

local function CharItems()
    local s = settings()
    local chars = Q.db.chars
    local keys = {}
    for key in pairs(chars) do keys[#keys + 1] = key end
    -- Richest first; characters with unknown gold last.
    table.sort(keys, function(a, b)
        local ga, gb = chars[a].gold or -1, chars[b].gold or -1
        if ga ~= gb then return ga > gb end
        return a < b
    end)
    local items = { {
        text = "All characters", note = Q.Money(Q.TotalGold("all")), checked = s.char == "all",
        func = function() UI.SetChar("all") end,
    } }
    for _, key in ipairs(keys) do
        local char = chars[key]
        items[#items + 1] = {
            text = UI.CharLabel(key), note = char.gold and Q.Money(char.gold) or "gold not known yet",
            checked = s.char == key, func = function() UI.SetChar(key) end,
        }
    end
    return items
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

local function BuildHeader(frame)
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(72)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() frame:StartMoving() end)
    header:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        Q.Safe("window", SavePosition)
    end)
    frame.header = header

    local fill = UI.Shape(header, "BACKGROUND", 1, 1, 7, true)
    fill:SetColor(C.headerTop)
    local gradient = header:CreateTexture(nil, "BACKGROUND", nil, 2)
    gradient:SetPoint("TOPLEFT", 1, -8)
    gradient:SetPoint("BOTTOMRIGHT", -1, 0)
    gradient:SetColorTexture(1, 1, 1, 1)
    if gradient.SetGradient and CreateColor then
        gradient:SetGradient("VERTICAL", CreateColor(C.headerBottom[1], C.headerBottom[2], C.headerBottom[3], 1), CreateColor(C.headerTop[1], C.headerTop[2], C.headerTop[3], 1))
    else
        gradient:SetVertexColor(C.headerBottom[1], C.headerBottom[2], C.headerBottom[3], 1)
    end

    local glowClip = CreateFrame("Frame", nil, header)
    glowClip:SetPoint("TOPLEFT", 8, -1)
    glowClip:SetPoint("BOTTOMRIGHT", -8, 0)
    glowClip:SetClipsChildren(true)
    local glow = glowClip:CreateTexture(nil, "BACKGROUND", nil, 3)
    glow:SetTexture(UI.TEX.glow)
    glow:SetSize(560, 220)
    glow:SetPoint("CENTER", glowClip, "TOPLEFT", 180, 0)
    glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.16)

    local divider = UI.Line(header, 0.06)
    divider:SetHeight(1)
    divider:SetPoint("BOTTOMLEFT", 1, 0)
    divider:SetPoint("BOTTOMRIGHT", -1, 0)

    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(UI.LOGO)
    logo:SetSize(36, 36)
    logo:SetPoint("LEFT", 20, 0)

    local title = UI.Text(header, 19, "title", 0.95)
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 12, 1)
    title:SetText("Quiet Ledger")
    local subtitle = UI.Text(header, 12, "regular", 0.55)
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetText("Where your gold comes from and where it goes.")

    local close = UI.IconButton(header, "close", 28, 14)
    close:SetPoint("RIGHT", -16, 0)
    close:SetScript("OnClick", function() frame:Hide() end)
    UI.AttachTip(close, "Close")
    frame.close = close

    local line = UI.Line(header, 0.08)
    line:SetSize(1, 20)
    line:SetPoint("RIGHT", close, "LEFT", -14, 0)

    -- Rescaling the window moves the slider under the cursor, so the new scale is
    -- applied only once the mouse button is released.
    local function applyScale()
        local wanted = settings().scale
        if frame.appliedScale ~= wanted then
            frame.appliedScale = wanted
            UI.ApplyScale(true)
        end
    end
    frame.scaleSlider = UI.Slider(header, 96, 75, 150, 5, function(value)
        return string.format("%d%%", value)
    end, function(value)
        settings().scale = value / 100
        -- The mouse wheel applies right away.
        if not IsMouseButtonDown("LeftButton") then
            applyScale()
        end
    end)
    frame.scaleSlider:SetPoint("RIGHT", line, "LEFT", -14, 0)
    frame.scaleSlider.slider:HookScript("OnMouseUp", function() Q.Safe("window", applyScale) end)
    local scaleLabel = UI.Text(header, 12, "regular", 0.55)
    scaleLabel:SetPoint("RIGHT", frame.scaleSlider, "LEFT", -8, 0)
    scaleLabel:SetText("Window Scale")

    -- Keep the title block clear of the controls on the right.
    title:SetPoint("RIGHT", scaleLabel, "LEFT", -20, 0)
    subtitle:SetPoint("RIGHT", scaleLabel, "LEFT", -20, 0)
end

local function BuildFilters(frame)
    frame.period = UI.Segmented(frame, UI.PERIODS, function(value) UI.SetPeriod(value) end)
    frame.period:SetPoint("TOPLEFT", PAD, -88)

    frame.char = UI.Dropdown(frame, 300, function()
        return UI.CODE.quiet .. "Character|r  " .. UI.CharLabel(settings().char)
    end, CharItems)
    frame.char:SetPoint("TOPRIGHT", -PAD, -88)
end

local function BigCard(parent, x, width, label, dotColor)
    local card = CreateFrame("Frame", nil, parent)
    card:SetSize(width, CARD_H)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
    card:EnableMouse(true)
    UI.Panel(card)
    local labelX = 16
    if dotColor then
        local dot = UI.Dot(card, 8)
        dot:SetPoint("TOPLEFT", 16, -16)
        dot:SetVertexColor(dotColor[1], dotColor[2], dotColor[3], 1)
        labelX = 31
    end
    card.label = UI.Text(card, 11, "semibold", 0.5)
    card.label:SetPoint("TOPLEFT", labelX, -14)
    card.label:SetText(string.upper(label))
    card.value = UI.Text(card, 22, "semibold", 0.95)
    card.value:SetPoint("TOPLEFT", 16, -33)
    card.value:SetWidth(width - 32)
    card.note = UI.Text(card, 12, "regular", 0.5)
    card.note:SetPoint("BOTTOMLEFT", 16, 11)
    card.note:SetWidth(width - 32)
    return card
end

local function SmallCard(parent, y, width, label)
    local card = CreateFrame("Frame", nil, parent)
    card:SetSize(width, CARD_H / 2)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
    card:EnableMouse(true)
    card.label = UI.Text(card, 11, "semibold", 0.5)
    card.label:SetPoint("TOPLEFT", 14, -8)
    card.label:SetText(string.upper(label))
    card.value = UI.Text(card, 14, "semibold", 0.95)
    card.value:SetPoint("TOPRIGHT", -14, -6)
    card.value:SetWidth(width - 112)
    card.value:SetJustifyH("RIGHT")
    card.note = UI.Text(card, 11, "regular", 0.45)
    card.note:SetPoint("TOPLEFT", 14, -24)
    card.note:SetWidth(width - 28)
    return card
end

local function BuildCards(frame)
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetPoint("TOPLEFT", PAD, -130)
    holder:SetSize(CONTENT, CARD_H)

    -- Gained - Spent = Net, then the two smaller numbers.
    local big, gap, side = 206, 22, 208
    local cards = {}
    cards.gained = BigCard(holder, 0, big, "Gained", C.gain)
    cards.spent = BigCard(holder, big + gap, big, "Spent", C.loss)
    cards.net = BigCard(holder, (big + gap) * 2, big, "Net")
    local minus = UI.Text(holder, 18, "regular", 0.3)
    minus:SetPoint("CENTER", holder, "TOPLEFT", big + gap / 2, -CARD_H / 2)
    minus:SetText("\226\136\146")
    local equals = UI.Text(holder, 18, "regular", 0.3)
    equals:SetPoint("CENTER", holder, "TOPLEFT", big * 2 + gap * 1.5, -CARD_H / 2)
    equals:SetText("=")

    local stack = CreateFrame("Frame", nil, holder)
    stack:SetPoint("TOPRIGHT")
    stack:SetSize(side, CARD_H)
    UI.Panel(stack)
    local split = UI.Line(stack, 0.06)
    split:SetHeight(1)
    split:SetPoint("LEFT", 1, 0)
    split:SetPoint("RIGHT", -1, 0)
    cards.gold = SmallCard(stack, 0, side, "Gold now")
    cards.session = SmallCard(stack, CARD_H / 2, side, "This session")
    frame.cards = cards
end

local function BuildPanel(frame)
    local tableHeight = UI.HEAD_H + ROWS * UI.ROW_H
    local panel = CreateFrame("Frame", nil, frame)
    panel:SetPoint("TOPLEFT", PAD, -228)
    panel:SetSize(CONTENT, tableHeight + 38)
    UI.Panel(panel)
    frame.panel = panel

    local strip = CreateFrame("Frame", nil, panel)
    strip:SetPoint("TOPLEFT", 1, -1)
    strip:SetPoint("TOPRIGHT", -1, -1)
    strip:SetHeight(36)
    local line = UI.Line(strip, 0.06)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    strip.underline = strip:CreateTexture(nil, "OVERLAY")
    strip.underline:SetHeight(2)
    strip.underline:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    strip.buttons = {}
    local x = 10
    for index, info in ipairs(TABS) do
        local button = CreateFrame("Button", nil, strip)
        button.key = info.key
        button.label = UI.Text(button, 13, "semibold", 0.55)
        button.label:SetPoint("CENTER")
        button.label:SetText(info.text)
        button.width = math.ceil(button.label:GetStringWidth()) + 24
        button.x = x
        button:SetSize(button.width, 36)
        button:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", x, 0)
        x = x + button.width + 2
        button:SetScript("OnClick", function(self)
            if state.tab ~= self.key then UI.SetTab(self.key) end
        end)
        button:SetScript("OnEnter", function(self)
            if state.tab ~= self.key then self.label:SetTextColor(1, 1, 1, 0.86) end
        end)
        button:SetScript("OnLeave", function(self)
            self.label:SetTextColor(1, 1, 1, state.tab == self.key and 1 or 0.55)
        end)
        strip.buttons[index] = button
    end
    frame.strip = strip

    frame.count = UI.Text(strip, 12, "regular", 0.45)
    frame.count:SetPoint("RIGHT", strip, "RIGHT", -14, 0)
    frame.count:SetJustifyH("RIGHT")

    local content = CreateFrame("Frame", nil, panel)
    content:SetPoint("TOPLEFT", 1, -37)
    content:SetSize(CONTENT - 2, tableHeight)
    frame.table = UI.BuildTable(content, CONTENT - 2, ROWS)
    frame.table.onSort = UI.SortBy
    frame.table.onBack = function() UI.Drill(nil) end
    frame.table.onRender = UpdateCount
    frame.chart = UI.BuildChart(content, CONTENT - 2, tableHeight)
end

local function BuildFooter(frame)
    local footer = CreateFrame("Frame", nil, frame)
    footer:SetPoint("BOTTOMLEFT")
    footer:SetPoint("BOTTOMRIGHT")
    footer:SetHeight(44)
    local line = UI.Line(footer, 0.06)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 1, 0)
    line:SetPoint("TOPRIGHT", -1, 0)
    frame.hint = UI.Text(footer, 12, "regular", 0.45)
    frame.hint:SetPoint("LEFT", PAD, 0)
    frame.hint:SetPoint("RIGHT", -PAD, 0)
end

local function Build()
    local frame = CreateFrame("Frame", "QuietLedgerWindow", UIParent)
    frame:Hide()
    UI.root = frame
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    -- Catch the mouse wheel over the whole window, so it doesn't zoom the camera behind it.
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function() end)

    local shadow = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    shadow:SetTexture(UI.TEX.shadow)
    shadow:SetPoint("TOPLEFT", -24, 24)
    shadow:SetPoint("BOTTOMRIGHT", 24, -24)
    shadow:SetVertexColor(0, 0, 0, 0.6)
    if shadow.SetTextureSliceMargins then
        shadow:SetTextureSliceMargins(24, 24, 24, 24)
        if Enum and Enum.UITextureSliceMode then
            shadow:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        end
    end

    UI.Shape(frame, "BACKGROUND", -2, 0, 8):SetColor(1, 1, 1, 0.08)
    UI.Shape(frame, "BACKGROUND", -1, 1, 7):SetColor(C.window)

    BuildHeader(frame)
    BuildFilters(frame)
    BuildCards(frame)
    BuildPanel(frame)
    BuildFooter(frame)

    frame:SetScript("OnShow", function()
        Q.Safe("window", function()
            frame.appliedScale = settings().scale
            frame.scaleSlider:SetValue(math.floor((settings().scale or 1) * 100 + 0.5))
            UI.ApplyScale(false)
            UI.PushEscape("QuietLedgerWindow")
        end)
        UI:Refresh()
    end)
    frame:SetScript("OnHide", function()
        UI.HideMenu()
        UI.HideTip()
        UI.HideDialog()
        UI.PopEscape("QuietLedgerWindow")
    end)
    frame:RegisterEvent("UI_SCALE_CHANGED")
    frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
    frame:SetScript("OnEvent", function(self)
        if self:IsShown() then
            Q.Safe("window", UI.ApplyScale, true)
        end
    end)

    window = frame
    UI.window = frame
    CardTips()
end

function UI:Toggle()
    if not Q.db then return end
    Q.Safe("open window", function()
        if not window then
            if state.buildFailed then
                Q.Print("the window could not be opened. Type /ql errors to see why.")
                return
            end
            state.buildFailed = true
            Build()
            state.buildFailed = nil
        end
        if window:IsShown() then window:Hide() else window:Show() end
    end)
end

function UI:IsOpen()
    return window ~= nil and window:IsShown()
end

-- Puts the window back in the middle of the screen at its normal size.
function UI.ResetWindow()
    local s = settings()
    s.position, s.scale = nil, 1
    if window then
        window.appliedScale = 1
        window.scaleSlider:SetValue(100)
        UI.ApplyScale(false)
    end
end
