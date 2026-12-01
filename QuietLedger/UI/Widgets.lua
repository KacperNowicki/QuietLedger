-- Widgets: tooltip, buttons, toggle, slider, menu, dropdown, segmented control, confirm
-- dialog and scrollbar. Everything is parented under the Quiet Ledger window so it scales
-- with it. Adapted from Chat Tabs Organizer's widgets.
local _, Q = ...
local UI = Q.UI
local C = UI.C

-- Changes the size or weight of text made by UI.Text.
function UI.Restyle(fontString, size, weight)
    -- A font object brings its own alignment, so put ours back.
    local justify = fontString:GetJustifyH()
    fontString.qlFont = UI.Font(size, weight)
    fontString.qlSize = size
    fontString.qlShown = fontString.qlFont
    fontString:SetFontObject(fontString.qlFont)
    fontString:SetJustifyH(justify)
end

---------------------------------------------------------------------------
-- Tooltip. Content is a plain string, or a list of lines with an optional title:
--   { title = "Auction sales", { text = "wrapped text" }, { label = "Gained", value = "12g" },
--     { hint = "Click to see more." } }
---------------------------------------------------------------------------

local tip
local TIP_WIDTH, TIP_PAD = 280, 10

local function EnsureTip()
    if tip then
        return tip
    end
    tip = CreateFrame("Frame", nil, UI.root or UIParent)
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    tip:Hide()
    tip.border = UI.Shape(tip, "BACKGROUND", 0, 0, 4)
    tip.border:SetColor(C.border)
    tip.fill = UI.Shape(tip, "BACKGROUND", 1, 1, 3)
    tip.fill:SetColor(0.047, 0.051, 0.07, 0.97)
    tip.lefts, tip.rights = {}, {}
    UI.tipFrame = tip
    return tip
end

local function TipText(pool, index)
    local text = pool[index]
    if not text then
        text = UI.Text(tip, 12, "regular", 0.7)
        pool[index] = text
    end
    text:ClearAllPoints()
    text:Show()
    return text
end

local function ShowTipNow(owner, content, point, relativePoint, x, y)
    if type(content) == "string" then
        content = content ~= "" and { { text = content } } or nil
    end
    if type(content) ~= "table" then
        return
    end
    local lines = {}
    if content.title then
        lines[1] = { title = content.title }
    end
    for _, line in ipairs(content) do
        lines[#lines + 1] = line
    end
    if #lines == 0 then
        return
    end

    local frame = EnsureTip()
    frame:SetParent(UI.root or UIParent)
    frame:SetFrameStrata("TOOLTIP")

    -- First pass: set the text and find the width the tooltip needs.
    local width = 0
    for index, line in ipairs(lines) do
        local left, right = TipText(frame.lefts, index), TipText(frame.rights, index)
        left:SetWordWrap(true)
        if line.label then
            UI.Restyle(left, 12, "regular")
            left:SetTextColor(1, 1, 1, 0.55)
            left:SetWordWrap(false)
            left:SetWidth(TIP_WIDTH * 0.55)
            UI.SetText(left, line.label)
            UI.Restyle(right, 12, "semibold")
            local color = line.color
            if color then
                right:SetTextColor(color[1], color[2], color[3], 1)
            else
                right:SetTextColor(1, 1, 1, 0.92)
            end
            right:SetJustifyH("RIGHT")
            UI.SetText(right, line.value)
            width = math.max(width, left:GetStringWidth() + 20 + right:GetStringWidth())
        else
            right:Hide()
            if line.title then
                UI.Restyle(left, 13, "semibold")
                left:SetTextColor(1, 1, 1, 0.95)
            elseif line.hint then
                UI.Restyle(left, 11, "regular")
                left:SetTextColor(C.accentText[1], C.accentText[2], C.accentText[3], 0.9)
            else
                UI.Restyle(left, 12, "regular")
                left:SetTextColor(1, 1, 1, 0.7)
            end
            left:SetWidth(TIP_WIDTH)
            UI.SetText(left, line.title or line.hint or line.text)
            width = math.max(width, left:GetStringWidth())
        end
    end
    for index = #lines + 1, #frame.lefts do
        frame.lefts[index]:Hide()
        frame.rights[index]:Hide()
    end
    width = math.min(TIP_WIDTH, math.ceil(width + 2))

    -- Second pass: stack the lines.
    local offset = TIP_PAD - 2
    for index, line in ipairs(lines) do
        local left, right = frame.lefts[index], frame.rights[index]
        if index > 1 and (line.hint or lines[index - 1].title) then
            offset = offset + 4
        end
        left:SetPoint("TOPLEFT", frame, "TOPLEFT", TIP_PAD, -offset)
        if line.label then
            right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -TIP_PAD, -offset)
            offset = offset + 17
        else
            left:SetWidth(width)
            offset = offset + left:GetStringHeight() + 3
        end
    end

    frame:SetSize(width + TIP_PAD * 2, offset + TIP_PAD - 4)
    frame:ClearAllPoints()
    frame:SetPoint(point or "BOTTOM", owner, relativePoint or "TOP", x or 0, y or 6)
    frame:Show()
end

function UI.ShowTip(owner, content, point, relativePoint, x, y)
    Q.Safe("tooltip", ShowTipNow, owner, content, point, relativePoint, x, y)
end

function UI.HideTip()
    if tip then
        tip:Hide()
    end
end

-- content may be a string, a list of lines, or a function returning either.
function UI.AttachTip(frame, content)
    frame.tipContent = content
    frame:HookScript("OnEnter", function(self)
        local value = self.tipContent
        if type(value) == "function" then
            value = Q.Safe("tooltip", value, self)
        end
        UI.ShowTip(self, value)
    end)
    frame:HookScript("OnLeave", UI.HideTip)
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

local VARIANTS = {
    secondary = {
        rest = { "btn", "btnBorder", 0.8 }, hover = { "btnHover", "btnBorderHover", 1 }, press = { "btnPress", "btnBorderHover", 1 },
    },
    primary = {
        rest = { "accent", "accent", 1 }, hover = { "accentHover", "accentHover", 1 }, press = { "accent", "accent", 1 },
    },
    danger = {
        rest = { "panel", "dangerBorder", "dangerText" }, hover = { "dangerHover", "danger", "dangerText" }, press = { "dangerHover", "danger", "dangerText" },
    },
}

local function PaintButton(button, state)
    local spec = VARIANTS[button.variant][state]
    button.fill:SetColor(C[spec[1]])
    button.border:SetColor(C[spec[2]])
    local textColor = spec[3]
    local r, g, b, a = 1, 1, 1, textColor
    if type(textColor) ~= "number" then
        local color = C[textColor]
        r, g, b, a = color[1], color[2], color[3], 1
    end
    button.label:SetTextColor(r, g, b, a)
    if button.icon then
        button.icon:SetVertexColor(r, g, b, a)
    end
end

function UI.Button(parent, text, variant, width, height)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width or 110, height or 30)
    button.variant = variant or "secondary"
    button.labelX = 0
    button.border = UI.Shape(button, "BACKGROUND", 1, 0, 6)
    button.fill = UI.Shape(button, "BACKGROUND", 2, 1, 5)
    button.label = UI.Text(button, (height or 30) <= 24 and 12 or 13, "semibold")
    button.label:SetPoint("CENTER")
    button.label:SetText(text)
    PaintButton(button, "rest")

    button:SetScript("OnEnter", function(self) PaintButton(self, "hover") end)
    button:SetScript("OnLeave", function(self) PaintButton(self, "rest") end)
    button:SetScript("OnMouseDown", function(self)
        PaintButton(self, "press")
        self.label:SetPoint("CENTER", self.labelX, -1)
    end)
    button:SetScript("OnMouseUp", function(self)
        PaintButton(self, self:IsMouseOver() and "hover" or "rest")
        self.label:SetPoint("CENTER", self.labelX, 0)
    end)
    button:SetScript("OnDisable", function(self) self:SetAlpha(0.35) end)
    button:SetScript("OnEnable", function(self) self:SetAlpha(1) end)

    function button:SetLabel(value)
        self.label:SetText(value)
    end

    function button:SetVariant(value)
        self.variant = value
        PaintButton(self, "rest")
    end

    -- Puts a small icon before the label.
    function button:SetIcon(name)
        self.icon = self.icon or UI.Icon(self, name, 12, 0.8)
        self.icon:ClearAllPoints()
        self.icon:SetPoint("LEFT", self, "LEFT", 8, 0)
        self.labelX = 7
        self.label:SetPoint("CENTER", self.labelX, 0)
        PaintButton(self, "rest")
    end
    return button
end

function UI.IconButton(parent, iconName, size, iconSize)
    local button = CreateFrame("Button", nil, parent)
    size = size or 28
    button:SetSize(size, size)
    button.hover = UI.Shape(button, "BACKGROUND", 1, 0, 6)
    button.hover:SetColor(1, 1, 1, 0.08)
    button.hover:SetShown(false)
    button.icon = UI.Icon(button, iconName, iconSize or 14, 0.6)
    button.icon:SetPoint("CENTER")
    button:SetScript("OnEnter", function(self)
        self.hover:SetShown(true)
        self.icon:SetVertexColor(1, 1, 1, 1)
    end)
    button:SetScript("OnLeave", function(self)
        self.hover:SetShown(false)
        self.icon:SetVertexColor(1, 1, 1, 0.6)
    end)
    return button
end

---------------------------------------------------------------------------
-- Switch (an on/off toggle)
---------------------------------------------------------------------------

function UI.Switch(parent, onChange)
    local toggle = CreateFrame("Button", nil, parent)
    toggle:SetSize(36, 20)
    toggle.track = UI.Shape(toggle, "BACKGROUND", 1, 0, 10)
    toggle.knob = toggle:CreateTexture(nil, "ARTWORK")
    toggle.knob:SetTexture(UI.TEX.circle)
    toggle.knob:SetSize(16, 16)
    toggle.value = false

    local function place(x)
        toggle.knob:ClearAllPoints()
        toggle.knob:SetPoint("LEFT", toggle, "LEFT", x, 0)
    end

    local function paint(hover)
        if toggle.value then
            toggle.track:SetColor(hover and C.accentHover or C.toggleOn)
            toggle.knob:SetVertexColor(1, 1, 1, 1)
        else
            toggle.track:SetColor(hover and C.toggleOffHover or C.toggleOff)
            toggle.knob:SetVertexColor(1, 1, 1, 0.55)
        end
    end

    function toggle:SetValue(value, animate)
        value = value and true or false
        local from = self.value and 18 or 2
        self.value = value
        paint(self:IsMouseOver())
        if animate then
            UI.Tween(self, 0.12, from, value and 18 or 2, place)
        else
            UI.Tween(self, 0, from, value and 18 or 2, place)
        end
    end

    toggle:SetScript("OnClick", function(self)
        self:SetValue(not self.value, true)
        if onChange then
            Q.Safe("toggle", onChange, self.value)
        end
    end)
    toggle:SetScript("OnEnter", function() paint(true) end)
    toggle:SetScript("OnLeave", function() paint(false) end)
    toggle:SetValue(false)
    return toggle
end

---------------------------------------------------------------------------
-- Slider with its value shown beside it
---------------------------------------------------------------------------

function UI.Slider(parent, width, minValue, maxValue, step, format, onChange)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width + 46, 24)

    local slider = CreateFrame("Slider", nil, holder)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(width, 20)
    slider:SetPoint("LEFT")
    slider:SetMinMaxValues(minValue, maxValue)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    slider:EnableMouse(true)
    slider:EnableMouseWheel(true)

    local track = CreateFrame("Frame", nil, slider)
    track:SetHeight(4)
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    UI.Shape(track, "BACKGROUND", 1, 0, 2):SetColor(C.trackOff)

    local fill = CreateFrame("Frame", nil, slider)
    fill:SetSize(4, 4)
    fill:SetPoint("LEFT", 0, 0)
    UI.Shape(fill, "BACKGROUND", 2, 0, 2):SetColor(C.trackOn)

    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetTexture(UI.TEX.circle)
    thumb:SetSize(14, 14)
    slider:SetThumbTexture(thumb)

    local label = UI.Text(holder, 12, "regular", 0.8)
    label:SetPoint("LEFT", slider, "RIGHT", 8, 0)
    label:SetWidth(38)
    label:SetJustifyH("RIGHT")

    local function show(value)
        local ratio = (value - minValue) / (maxValue - minValue)
        fill:SetWidth(math.max(4, width * ratio))
        label:SetText(format(value))
    end

    slider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value / step + 0.5) * step
        show(value)
        if not holder.silent and onChange then
            Q.Safe("slider", onChange, value)
        end
    end)
    slider:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue(self:GetValue() + delta * step)
    end)

    function holder:SetValue(value)
        self.silent = true
        slider:SetValue(value)
        show(value)
        self.silent = false
    end

    holder.slider = slider
    holder.label = label
    return holder
end

---------------------------------------------------------------------------
-- Scrollbar for a list that only draws the rows in view. onScroll(offset) is called
-- with the index of the first row to show (0 = top); onWheel(delta) with the mouse wheel.
---------------------------------------------------------------------------

function UI.ScrollBar(parent, height, onScroll, onWheel)
    local track = CreateFrame("Button", nil, parent)
    track:SetSize(12, height)
    track:SetFrameLevel(parent:GetFrameLevel() + 10)
    local trackLine = track:CreateTexture(nil, "BACKGROUND")
    trackLine:SetColorTexture(1, 1, 1, 0.05)
    trackLine:SetWidth(4)
    trackLine:SetPoint("TOP", 0, -2)
    trackLine:SetPoint("BOTTOM", 0, 2)

    local thumb = CreateFrame("Button", nil, track)
    thumb:SetSize(12, 32)
    thumb:SetPoint("TOP", track, "TOP", 0, 0)
    thumb:SetFrameLevel(track:GetFrameLevel() + 1)
    local thumbLine = thumb:CreateTexture(nil, "ARTWORK")
    thumbLine:SetWidth(4)
    thumbLine:SetPoint("TOP")
    thumbLine:SetPoint("BOTTOM")
    thumbLine:SetColorTexture(1, 1, 1, 0.22)

    local thumbHeight, thumbTop = 32, 0
    local offset, visible, total = 0, 1, 0
    local dragging

    local function paintThumb()
        if dragging then
            thumbLine:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.9)
        elseif thumb:IsMouseOver() then
            thumbLine:SetColorTexture(1, 1, 1, 0.45)
        else
            thumbLine:SetColorTexture(1, 1, 1, 0.22)
        end
    end

    -- Tells the bar what the list shows: first row index, rows in view, rows in all.
    function track:Update(newOffset, newVisible, newTotal)
        offset, visible, total = newOffset, newVisible, newTotal
        if total <= visible then
            self:Hide()
            return
        end
        self:Show()
        thumbHeight = math.max(24, height * visible / total)
        thumbTop = (height - thumbHeight) * offset / (total - visible)
        thumb:SetHeight(thumbHeight)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -thumbTop)
    end

    -- Changes how tall the bar is.
    function track:SetLength(newHeight)
        height = newHeight
        self:SetHeight(newHeight)
    end

    -- Scrolls so the thumb's top sits at y (0 = top of the track).
    local function scrollToThumb(y)
        local travel = height - thumbHeight
        if travel <= 0 or total <= visible then
            return
        end
        local wanted = math.floor(UI.Clamp(y / travel, 0, 1) * (total - visible) + 0.5)
        if wanted ~= offset then
            Q.Safe("scroll", onScroll, wanted)
        end
    end

    local function cursorY()
        local _, y = GetCursorPosition()
        return y / track:GetEffectiveScale()
    end

    local function stopDrag()
        dragging = nil
        thumb:SetScript("OnUpdate", nil)
        paintThumb()
    end

    thumb:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then
            return
        end
        dragging = { startY = cursorY(), startTop = thumbTop }
        paintThumb()
        self:SetScript("OnUpdate", function()
            if not dragging or not IsMouseButtonDown("LeftButton") then
                stopDrag()
                return
            end
            scrollToThumb(dragging.startTop + (dragging.startY - cursorY()))
        end)
    end)
    thumb:SetScript("OnMouseUp", stopDrag)
    thumb:SetScript("OnHide", stopDrag)
    thumb:SetScript("OnEnter", paintThumb)
    thumb:SetScript("OnLeave", paintThumb)

    -- Clicking the track centers the thumb on the click.
    track:SetScript("OnMouseDown", function(self)
        local top = self:GetTop()
        if top then
            scrollToThumb(top - cursorY() - thumbHeight / 2)
        end
    end)
    -- The wheel over the bar scrolls the list like anywhere else on it.
    local function wheel(_, delta)
        Q.Safe("scroll", onWheel, delta)
    end
    track:EnableMouseWheel(true)
    track:SetScript("OnMouseWheel", wheel)
    thumb:EnableMouseWheel(true)
    thumb:SetScript("OnMouseWheel", wheel)

    track:Hide()
    track.thumb = thumb
    return track
end

---------------------------------------------------------------------------
-- Escape handling: one Esc closes only the top layer (menu, then dialog, then window).
---------------------------------------------------------------------------

local escapeStack = {}
local ESCAPE_NAMES = { QuietLedgerWindow = true, QuietLedgerMenu = true, QuietLedgerDialog = true }

local function SyncSpecialFrames()
    if type(UISpecialFrames) ~= "table" then
        return
    end
    for index = #UISpecialFrames, 1, -1 do
        if ESCAPE_NAMES[UISpecialFrames[index]] then
            table.remove(UISpecialFrames, index)
        end
    end
    local top = escapeStack[#escapeStack]
    if top then
        table.insert(UISpecialFrames, top)
    end
end

function UI.PopEscape(name)
    for index = #escapeStack, 1, -1 do
        if escapeStack[index] == name then
            table.remove(escapeStack, index)
        end
    end
    SyncSpecialFrames()
end

function UI.PushEscape(name)
    UI.PopEscape(name)
    escapeStack[#escapeStack + 1] = name
    SyncSpecialFrames()
end

---------------------------------------------------------------------------
-- Menu: a list to pick from. Long lists scroll with the mouse wheel or the bar.
-- items: { text, note, checked, func }
---------------------------------------------------------------------------

local menu
local MENU_ITEM_HEIGHT, MENU_MAX_ROWS = 26, 12

local function RenderMenu()
    local items = menu.items
    local shown = math.min(#items, MENU_MAX_ROWS)
    menu.offset = UI.Clamp(menu.offset, 0, #items - shown)
    local scrolls = #items > shown
    for index, row in ipairs(menu.rows) do
        local item = index <= shown and items[index + menu.offset] or nil
        row.item = item
        if item then
            row.check:SetShown(item.checked and true or false)
            row.note:ClearAllPoints()
            row.note:SetPoint("RIGHT", row, "RIGHT", scrolls and -22 or -12, 0)
            UI.SetText(row.note, item.note or "")
            UI.SetText(row.label, item.text or "")
            row.label:SetTextColor(1, 1, 1, item.checked and 1 or 0.85)
            row:Show()
        else
            row.highlight:Hide()
            row:Hide()
        end
    end
    menu.bar:Update(menu.offset, shown, #items)
end

local function EnsureMenu()
    if menu then
        return menu
    end
    menu = CreateFrame("Frame", "QuietLedgerMenu", UI.root or UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetToplevel(true)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    menu:Hide()
    menu.border = UI.Shape(menu, "BACKGROUND", 0, 0, 6)
    menu.border:SetColor(C.menuBorder)
    menu.fill = UI.Shape(menu, "BACKGROUND", 1, 1, 5)
    menu.fill:SetColor(C.menu)
    menu.items, menu.offset, menu.rows = {}, 0, {}
    menu.measure = UI.Text(menu, 13, "regular", 0)

    for index = 1, MENU_MAX_ROWS do
        local row = CreateFrame("Button", nil, menu)
        row:SetHeight(MENU_ITEM_HEIGHT)
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -4 - (index - 1) * MENU_ITEM_HEIGHT)
        row:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -4 - (index - 1) * MENU_ITEM_HEIGHT)
        row.highlight = row:CreateTexture(nil, "BACKGROUND", nil, 2)
        row.highlight:SetAllPoints()
        row.highlight:SetColorTexture(1, 1, 1, 0.08)
        row.highlight:Hide()
        row.check = UI.Icon(row, "check", 12, 1)
        row.check:SetPoint("LEFT", 10, 0)
        row.note = UI.Text(row, 11, "regular", 0.45)
        row.note:SetPoint("RIGHT", -12, 0)
        row.label = UI.Text(row, 13, "regular", 0.85)
        row.label:SetPoint("LEFT", 30, 0)
        row.label:SetPoint("RIGHT", row.note, "LEFT", -10, 0)
        row:SetScript("OnEnter", function(self) self.highlight:Show() end)
        row:SetScript("OnLeave", function(self) self.highlight:Hide() end)
        row:SetScript("OnClick", function(self)
            local item = self.item
            menu:Hide()
            if item and item.func then
                Q.Safe("menu", item.func)
            end
        end)
        row:Hide()
        menu.rows[index] = row
    end

    local function wheel(delta)
        menu.offset = menu.offset - delta * 3
        Q.Safe("menu", RenderMenu)
    end
    menu.bar = UI.ScrollBar(menu, MENU_MAX_ROWS * MENU_ITEM_HEIGHT, function(offset)
        menu.offset = offset
        RenderMenu()
    end, wheel)
    menu.bar:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -3, -4)
    menu:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
    for _, row in ipairs(menu.rows) do
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
    end
    -- Closes on any click outside. Guarded in case a client lacks the event.
    pcall(menu.RegisterEvent, menu, "GLOBAL_MOUSE_DOWN")
    menu:SetScript("OnEvent", function(self)
        if self:IsShown() and not self:IsMouseOver() and not (self.anchor and self.anchor:IsMouseOver()) then
            self:Hide()
        end
    end)
    menu:SetScript("OnHide", function(self)
        if self.onClose then
            local onClose = self.onClose
            self.onClose = nil
            onClose()
        end
        UI.PopEscape("QuietLedgerMenu")
    end)
    return menu
end

local function ShowMenuNow(anchor, items, minWidth, onClose)
    EnsureMenu()
    menu:Hide()
    menu:SetParent(UI.root or UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu.anchor = anchor
    menu.onClose = onClose
    menu.items = items

    local width = minWidth or 180
    menu.offset = 0
    for index, item in ipairs(items) do
        UI.SetText(menu.measure, item.text or "")
        local needed = menu.measure:GetStringWidth() + 30 + 14
        if item.note then
            UI.SetText(menu.measure, item.note)
            needed = needed + menu.measure:GetStringWidth() * 11 / 13 + 14
        end
        width = math.max(width, needed)
        if item.checked then
            -- Open with the current choice in view.
            menu.offset = index - math.ceil(MENU_MAX_ROWS / 2)
        end
    end
    menu.measure:SetText("")

    local shown = math.min(#items, MENU_MAX_ROWS)
    menu:SetSize(math.min(math.ceil(width) + (#items > shown and 12 or 0), 360), shown * MENU_ITEM_HEIGHT + 8)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    RenderMenu()
    menu:Show()
    UI.PushEscape("QuietLedgerMenu")
end

-- Opens the menu under `anchor`.
function UI.ShowMenu(anchor, items, minWidth, onClose)
    Q.Safe("menu", ShowMenuNow, anchor, items, minWidth, onClose)
end

function UI.HideMenu()
    if menu then
        menu:Hide()
    end
end

---------------------------------------------------------------------------
-- Dropdown button
---------------------------------------------------------------------------

function UI.Dropdown(parent, width, getText, getItems)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 28)
    button.border = UI.Shape(button, "BACKGROUND", 1, 0, 4)
    button.fill = UI.Shape(button, "BACKGROUND", 2, 1, 3)
    button.fill:SetColor(C.raised)
    button.label = UI.Text(button, 13, "regular", 0.8)
    button.label:SetPoint("LEFT", 10, 0)
    button.label:SetPoint("RIGHT", -26, 0)
    button.chevron = UI.Icon(button, "chevron-down", 12, 0.6)
    button.chevron:SetPoint("RIGHT", -9, 0)

    local function paint()
        if button.open then
            button.border:SetColor(C.accent)
        elseif button:IsMouseOver() then
            button.border:SetColor(C.borderStrong)
        else
            button.border:SetColor(C.btnBorder)
        end
    end

    function button:Refresh()
        UI.SetText(self.label, getText())
        paint()
    end

    button:SetScript("OnEnter", paint)
    button:SetScript("OnLeave", paint)
    button:SetScript("OnClick", function(self)
        if menu and menu:IsShown() and menu.anchor == self then
            menu:Hide()
            return
        end
        local items = Q.Safe("menu", getItems)
        if not items then
            return
        end
        self.open = true
        self.chevron:SetRotation(math.pi)
        paint()
        UI.ShowMenu(self, items, width, function()
            button.open = false
            button.chevron:SetRotation(0)
            paint()
        end)
    end)
    paint()
    return button
end

---------------------------------------------------------------------------
-- Segmented control
---------------------------------------------------------------------------

function UI.Segmented(parent, options, onChange)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(28)
    holder.border = UI.Shape(holder, "BACKGROUND", 1, 0, 6)
    holder.border:SetColor(C.inputBorder)
    holder.fill = UI.Shape(holder, "BACKGROUND", 2, 1, 5)
    holder.fill:SetColor(C.input)
    holder.buttons = {}
    local x = 2
    for index, option in ipairs(options) do
        local button = CreateFrame("Button", nil, holder)
        button.value = option.value
        button.bg = UI.Shape(button, "BACKGROUND", 3, 0, 4)
        button.bg:SetColor(C.segSelected)
        button.label = UI.Text(button, 12, "semibold", 0.65)
        button.label:SetPoint("CENTER")
        button.label:SetText(option.text)
        local width = math.ceil(button.label:GetStringWidth()) + 24
        button:SetSize(width, 24)
        button:SetPoint("LEFT", holder, "LEFT", x, 0)
        x = x + width
        button:SetScript("OnClick", function(self)
            if holder.value ~= self.value then
                holder:SetValue(self.value)
                if onChange then
                    Q.Safe("segment", onChange, self.value)
                end
            end
        end)
        button:SetScript("OnEnter", function(self)
            if holder.value ~= self.value then
                self.label:SetTextColor(1, 1, 1, 1)
            end
        end)
        button:SetScript("OnLeave", function(self)
            if holder.value ~= self.value then
                self.label:SetTextColor(1, 1, 1, 0.65)
            end
        end)
        holder.buttons[index] = button
    end
    holder:SetWidth(x + 2)

    function holder:SetValue(value)
        self.value = value
        for _, button in ipairs(self.buttons) do
            local selected = button.value == value
            button.bg:SetShown(selected)
            button.label:SetTextColor(1, 1, 1, selected and 1 or 0.65)
        end
    end
    return holder
end

---------------------------------------------------------------------------
-- Confirm dialog (modal inside the window)
---------------------------------------------------------------------------

local dialog

local function EnsureDialog()
    if dialog then
        return dialog
    end
    dialog = CreateFrame("Frame", "QuietLedgerDialog", UI.root)
    dialog:SetAllPoints(UI.root)
    dialog:SetFrameStrata("DIALOG")
    dialog:EnableMouse(true)
    dialog:EnableMouseWheel(true)
    dialog:SetScript("OnMouseWheel", function() end)
    dialog:Hide()
    local dim = dialog:CreateTexture(nil, "BACKGROUND")
    dim:SetAllPoints()
    dim:SetColorTexture(0, 0, 0, 0.55)

    local box = CreateFrame("Frame", nil, dialog)
    box:SetPoint("CENTER")
    box:EnableMouse(true)
    box.border = UI.Shape(box, "BACKGROUND", 1, 0, 8)
    box.border:SetColor(UI.Blend({ 1, 1, 1, 1 }, 0.10, C.panel))
    box.fill = UI.Shape(box, "BACKGROUND", 2, 1, 7)
    box.fill:SetColor(C.panel)
    dialog.box = box

    box.title = UI.Text(box, 15, "semibold", 0.95)
    box.title:SetPoint("TOPLEFT", 20, -20)
    box.body = UI.Text(box, 13, "regular", 0.7)
    box.body:SetWordWrap(true)
    box.body:SetPoint("TOPLEFT", box.title, "BOTTOMLEFT", 0, -8)

    box.cancel = UI.Button(box, "Cancel", "secondary", 100, 30)
    box.action = UI.Button(box, "OK", "primary", 100, 30)
    box.action:SetPoint("BOTTOMRIGHT", -20, 20)
    box.cancel:SetPoint("RIGHT", box.action, "LEFT", -8, 0)
    box.cancel:SetScript("OnClick", function() dialog:Hide() end)

    -- A click on the dimmed area closes the dialog.
    dialog:SetScript("OnMouseDown", function(self)
        if not self.box:IsMouseOver() then
            self:Hide()
        end
    end)
    dialog:SetScript("OnHide", function()
        UI.PopEscape("QuietLedgerDialog")
    end)
    return dialog
end

-- Asks a yes/no question. onAccept runs when the action button is clicked.
function UI.Confirm(title, body, action, danger, onAccept)
    EnsureDialog()
    UI.HideMenu()
    UI.HideTip()
    local box = dialog.box
    local width = 400
    box:SetWidth(width)
    UI.SetText(box.title, title)
    box.title:SetWidth(width - 40)
    box.body:SetWidth(width - 40)
    UI.SetText(box.body, body)

    box.action:SetVariant(danger and "danger" or "primary")
    box.action:SetLabel(action or "OK")
    box.action:SetScript("OnClick", function()
        dialog:Hide()
        if onAccept then
            Q.Safe("dialog", onAccept)
        end
    end)

    box:SetHeight(20 + 22 + box.body:GetStringHeight() + 8 + 20 + 30 + 20)
    dialog:SetFrameStrata("DIALOG")
    dialog:Show()
    UI.PushEscape("QuietLedgerDialog")
end

function UI.HideDialog()
    if dialog then
        dialog:Hide()
    end
end
