-- Setup: the /ql chat commands, and what runs once at login: filling in window settings
-- that are missing, adding the minimap button and the Options entry.
local _, Q = ...
local UI = Q.UI
local state = UI.state

local VALID_TABS = {}
for _, tab in ipairs(UI.TABS) do VALID_TABS[tab.key] = true end

-- Settings come from the saved file, which may be from before a setting existed.
local function PrepareSettings()
    if type(Q.db.settings) ~= "table" then Q.db.settings = {} end
    local s = Q.db.settings
    if not UI.PERIOD_NAME[s.period] then s.period = "week" end
    if type(s.char) ~= "string" then s.char = "all" end
    if not VALID_TABS[s.tab] then s.tab = "sources" end
    if type(s.minimap) ~= "table" then s.minimap = { angle = 220 } end
    if type(s.minimap.angle) ~= "number" then s.minimap.angle = 220 end
    s.scale = UI.Clamp(tonumber(s.scale) or 1, 0.75, 1.5)
    state.tab = s.tab
end

local function PrintTotals(period)
    local result = Q.Query(period, "all")
    Q.Print(("%s: gained %s, spent %s, net %s."):format(UI.PERIOD_NAME[period], Q.Money(result.gained), Q.Money(result.spent), Q.ColorMoney(result.net)))
end

-- Errors caught while the addon ran. (Ones recorded by another version are dropped when
-- the addon loads: they may be fixed already and would only confuse a bug report.)
local function PrintErrors()
    local names = {}
    for where, e in pairs(Q.db.errors or {}) do
        if type(e) == "table" then names[#names + 1] = tostring(where) end
    end
    table.sort(names)
    if #names == 0 then
        Q.Print("no errors recorded.")
    else
        Q.Print(("errors recorded by version %s. Please include these lines when you report a problem:"):format(tostring(Q.VERSION)))
        for _, where in ipairs(names) do
            local e = Q.db.errors[where]
            Q.Print(("  %s (%d times, last %s): %s"):format(where, tonumber(e.n) or 1, Q.Ago(tonumber(e.t)), tostring(e.msg)))
        end
    end
end

local function PrintDebug()
    local log = QuietLedgerDebug
    if type(log) ~= "table" or type(log.entries) ~= "table" then
        Q.Print("the diagnostic log is empty.")
        return
    end
    local kinds = {}
    for kind in pairs(log.counts or {}) do kinds[#kinds + 1] = kind end
    table.sort(kinds)
    local parts = {}
    for _, kind in ipairs(kinds) do parts[#parts + 1] = kind .. " " .. log.counts[kind] end
    Q.Print(("diagnostic log (for bug reports) since %s: %s"):format(date("%d %b", log.since or time()),
        #parts > 0 and table.concat(parts, ", ") or "empty"))
    for index = math.max(1, #log.entries - 4), #log.entries do
        local e = log.entries[index]
        if type(e) ~= "table" then e = {} end
        Q.Print(("  %s %s: %s"):format(date("%d %b %H:%M", tonumber(e.t) or 0), tostring(e.k), string.match(tostring(e.m), "^[^\n]*")))
    end
end

local function PrintHelp()
    Q.Print("commands:")
    Q.Print("  /ql - open or close the window")
    Q.Print("  /ql today, /ql week, /ql month, /ql all - print your totals for that period")
    Q.Print("  /ql minimap - show or hide the minimap button")
    Q.Print("  /ql reset - put the window back in the middle of the screen")
    Q.Print("  /ql errors, /ql debug - details to include when you report a problem")
end

local function HandleCommand(msg)
    if not Q.db then
        -- Tracking is off because the saved data could not be used: say why.
        Q.Print(type(Q.broken) == "string" and Q.broken or "not ready yet. Try again in a moment.")
        return
    end
    if not state.ready then UI:Init() end
    msg = string.lower(strtrim(msg or ""))
    if msg == "" then
        UI:Toggle()
    elseif UI.PERIOD_NAME[msg] then
        PrintTotals(msg)
    elseif msg == "minimap" then
        local hide = not Q.db.settings.minimap.hide
        UI.SetMinimapShown(not hide)
        Q.Print(hide and "minimap button hidden. Type /ql minimap to show it again." or "minimap button shown.")
    elseif msg == "reset" then
        UI.ResetWindow()
        Q.Print("the window is back in the middle of the screen at its normal size.")
    elseif msg == "errors" then
        PrintErrors()
    elseif msg == "debug" then
        PrintDebug()
    elseif msg == "help" or msg == "?" then
        PrintHelp()
    else
        Q.Print(("unknown command \"%s\". Type /ql help for the list."):format(msg))
    end
end

function UI:Init()
    if state.ready then return end
    state.ready = true
    PrepareSettings()
    -- Each part on its own, so one failing does not take the others with it.
    Q.Safe("minimap button", UI.CreateMinimapButton)
    Q.Safe("options entry", UI.RegisterSettingsEntry)
end

-- Registered as the addon loads, so /ql answers even when tracking could not start.
SLASH_QUIETLEDGER1, SLASH_QUIETLEDGER2 = "/ql", "/quietledger"
SlashCmdList.QUIETLEDGER = function(msg)
    Q.Safe("command", HandleCommand, msg)
end
