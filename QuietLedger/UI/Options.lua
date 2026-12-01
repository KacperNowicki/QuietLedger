-- The Quiet Ledger page under Options > AddOns: a button that opens the window, and the
-- switch for the minimap button.
local _, Q = ...
local UI = Q.UI

function UI.RegisterSettingsEntry()
    if UI.settingsPanel then
        return
    end
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
        return
    end

    local panel = CreateFrame("Frame")
    UI.settingsPanel = panel

    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(UI.LOGO)
    logo:SetSize(64, 64)
    logo:SetPoint("TOP", 0, -60)

    local title = UI.Text(panel, 20, "title", 0.95)
    title:SetPoint("TOP", logo, "BOTTOM", 0, -14)
    title:SetText("Quiet Ledger")

    local note = UI.Text(panel, 12, "regular", 0.6)
    note:SetPoint("TOP", title, "BOTTOM", 0, -8)
    note:SetText("Shows where your gold comes from and where it goes. It opens in its own window.")

    local open = UI.Button(panel, "Open Quiet Ledger", "primary", 220, 32)
    open:SetPoint("TOP", note, "BOTTOM", 0, -18)
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then
            HideUIPanel(SettingsPanel)
        end
        if not UI:IsOpen() then
            UI:Toggle()
        end
    end)
    panel.open = open

    local hint = UI.Text(panel, 11, "regular", 0.45)
    hint:SetPoint("TOP", open, "BOTTOM", 0, -10)
    hint:SetText("You can also type /ql in chat.")

    local toggle = UI.Switch(panel, function(value)
        UI.SetMinimapShown(value)
    end)
    toggle:SetPoint("TOP", hint, "BOTTOM", -70, -28)
    local toggleLabel = UI.Text(panel, 12, "regular", 0.8)
    toggleLabel:SetPoint("LEFT", toggle, "RIGHT", 10, 0)
    toggleLabel:SetText("Show the minimap button")
    panel.minimap = toggle

    local version = UI.Text(panel, 11, "regular", 0.35)
    version:SetPoint("TOP", toggle, "BOTTOM", 70, -28)
    version:SetText("Version " .. tostring(Q.VERSION))

    local function sync()
        toggle:SetValue(not Q.db.settings.minimap.hide)
    end
    panel:SetScript("OnShow", function() Q.Safe("options", sync) end)
    sync()

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Quiet Ledger")
    Settings.RegisterAddOnCategory(category)
    UI.settingsCategory = category
end
