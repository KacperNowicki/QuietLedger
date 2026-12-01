-- Minimap button: click to open the window, drag to move it around the minimap. Hovering
-- it (or the Quiet Ledger line in the game's addon list by the minimap) shows a summary.
local _, Q = ...
local UI = Q.UI

local button
local atan2 = math.atan2 or math.atan

local function Settings()
    return Q.db.settings.minimap
end

local function Place()
    local angle = math.rad(Settings().angle or 220)
    local radius = (Minimap:GetWidth() / 2) + 10
    local x, y = math.cos(angle) * radius, math.sin(angle) * radius
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape == "SQUARE" then
        -- Push the button out to the square's edge.
        local limit = radius
        x = math.max(-limit, math.min(limit, x * 1.4142))
        y = math.max(-limit, math.min(limit, y * 1.4142))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function OnDragUpdate()
    local centerX, centerY = Minimap:GetCenter()
    if not centerX then return end
    local cursorX, cursorY = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cursorX, cursorY = cursorX / scale, cursorY / scale
    Settings().angle = math.deg(atan2(cursorY - centerY, cursorX - centerX)) % 360
    Place()
end

function UI.CreateMinimapButton()
    if button or not Minimap then
        return
    end

    button = CreateFrame("Button", "QuietLedgerMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(UI.MINIMAP_LOGO)
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 7, -6)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function()
        UI:Toggle()
    end)
    button:SetScript("OnMouseDown", function()
        icon:SetPoint("TOPLEFT", 8, -7)
    end)
    button:SetScript("OnMouseUp", function()
        icon:SetPoint("TOPLEFT", 7, -6)
    end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function() Q.Safe("minimap", OnDragUpdate) end)
        GameTooltip:Hide()
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        icon:SetPoint("TOPLEFT", 7, -6)
    end)
    button:SetScript("OnEnter", function(self)
        UI:ShowSummaryTooltip(self)
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    UI.RefreshMinimapButton()
end

function UI.RefreshMinimapButton()
    if not button then
        return
    end
    if Settings().hide then
        button:Hide()
    else
        Place()
        button:Show()
    end
end

function UI.SetMinimapShown(shown)
    Settings().hide = (not shown) or nil
    UI.RefreshMinimapButton()
end

-- The hover summary: today, the last 7 days, this session and all your gold.
-- Reads the saved numbers once.
local function SummaryTooltip(owner)
    if not Q.db or not owner then return end
    local week = Q.Query("week", "all")
    local today = week.days[Q.Day()] or { i = 0, o = 0 }
    local session = Q.session
    local seconds = math.max(0, time() - session.start)
    local sessionNet = session.i - session.o

    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:AddLine("Quiet Ledger")
    GameTooltip:AddDoubleLine("Today", Q.ColorMoney(today.i - today.o), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("   gained " .. Q.Money(today.i), "spent " .. Q.Money(today.o), 0.65, 0.65, 0.65, 0.65, 0.65, 0.65)
    GameTooltip:AddDoubleLine("Last 7 days", Q.ColorMoney(week.net), 1, 1, 1, 1, 1, 1)
    local rate = seconds >= 600 and ("  (" .. Q.Money(sessionNet / (seconds / 3600), true) .. " per hour)") or ""
    GameTooltip:AddDoubleLine("This session", Q.ColorMoney(sessionNet) .. rate, 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("All your gold", Q.Money(Q.TotalGold("all")), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddLine(owner == button and "Click to open. Drag to move this button." or "Click to open.", 0.65, 0.65, 0.65)
    GameTooltip:Show()
end

function UI:ShowSummaryTooltip(owner)
    Q.Safe("summary tooltip", SummaryTooltip, owner)
end
