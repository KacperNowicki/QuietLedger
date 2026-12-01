-- Theme: the look of the Quiet Ledger window - colors, fonts, rounded shapes, icons, tweens.
-- Shared design with Chat Tabs Organizer (same author); nothing here is global, so the two
-- addons can be loaded side by side.
local addonName, Q = ...

local UI = { state = { tab = "sources", offset = 0, sort = {} } }
Q.UI = UI

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\"
UI.MEDIA = MEDIA
UI.LOGO = MEDIA .. "Textures\\logo"
UI.MINIMAP_LOGO = MEDIA .. "Textures\\logo-minimap"

UI.TEX = {
    circle = MEDIA .. "Textures\\circle",
    glow = MEDIA .. "Textures\\glow",
    shadow = MEDIA .. "Textures\\shadow",
}

function UI.IconPath(name)
    return MEDIA .. "Textures\\icon-" .. name
end

UI.FONT_FILES = {
    regular = MEDIA .. "Fonts\\Inter-Regular.ttf",
    semibold = MEDIA .. "Fonts\\Inter-SemiBold.ttf",
    title = MEDIA .. "Fonts\\Cinzel-Bold.ttf",
}

function UI.Clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

---------------------------------------------------------------------------
-- Colors. Fills that sit under a 1px border are opaque (pre-blended), so the
-- border shape drawn underneath doesn't show through.
---------------------------------------------------------------------------

local function Hex(hex)
    return {
        tonumber(hex:sub(1, 2), 16) / 255,
        tonumber(hex:sub(3, 4), 16) / 255,
        tonumber(hex:sub(5, 6), 16) / 255,
        1,
    }
end

-- fg at alpha over bg, as an opaque color.
local function Blend(fg, alpha, bg)
    return {
        fg[1] * alpha + bg[1] * (1 - alpha),
        fg[2] * alpha + bg[2] * (1 - alpha),
        fg[3] * alpha + bg[3] * (1 - alpha),
        1,
    }
end

UI.Hex = Hex
UI.Blend = Blend

local WHITE = { 1, 1, 1, 1 }
local C = {}
UI.C = C

do
    local accent = Hex("8A84F2")
    C.window = Hex("0E0F14")
    C.window[4] = 0.97
    C.headerTop = Hex("1A1B26")
    C.headerBottom = Hex("12131A")
    C.panel = Hex("15161E")
    C.raised = Hex("1B1C26")
    C.menu = Hex("17181F")
    C.accent = accent
    C.accentHover = Blend(WHITE, 0.18, accent)
    C.accentText = Blend(WHITE, 0.4, accent)
    C.danger = Hex("E5534B")
    C.dangerText = Hex("F28B84")

    -- Money: the same green, red and grey that Q.ColorMoney writes into its text.
    C.gain = Hex("5FD38A")
    C.loss = Hex("EF6B6B")
    C.zero = Hex("8A8A8A")

    C.input = Blend(Hex("0B0C10"), 0.55, C.panel)
    C.inputBorder = Blend(WHITE, 0.12, C.panel)
    C.border = Blend(WHITE, 0.12, C.panel)
    C.borderStrong = Blend(WHITE, 0.24, C.panel)
    C.menuBorder = Blend(WHITE, 0.12, C.menu)
    C.panelBorder = Blend(WHITE, 0.06, C.window)

    C.btn = Blend(WHITE, 0.04, C.panel)
    C.btnHover = Blend(WHITE, 0.08, C.panel)
    C.btnPress = Blend(WHITE, 0.12, C.panel)
    C.btnBorder = Blend(WHITE, 0.14, C.panel)
    C.btnBorderHover = Blend(WHITE, 0.24, C.panel)
    C.dangerBorder = Blend(C.danger, 0.55, C.panel)
    C.dangerHover = Blend(C.danger, 0.14, C.panel)
    C.toggleOff = Blend(WHITE, 0.14, C.panel)
    C.toggleOffHover = Blend(WHITE, 0.20, C.panel)
    C.toggleOn = Blend(accent, 0.85, C.panel)
    C.trackOff = Blend(WHITE, 0.14, C.panel)
    C.trackOn = Blend(accent, 0.80, C.panel)
    C.segSelected = Blend(accent, 0.85, C.input)
    C.rowSelected = Blend(accent, 0.16, C.panel)
end

-- Color codes for quieter words inside a line of text.
UI.CODE = { quiet = "|cff80818a", faint = "|cff5c5d66" }

---------------------------------------------------------------------------
-- Fonts
---------------------------------------------------------------------------

local fontObjects = {}

function UI.Font(size, weight)
    weight = weight or "regular"
    local name = "QuietLedgerFont_" .. weight .. "_" .. size
    if not fontObjects[name] then
        local object = CreateFont(name)
        object:SetFont(UI.FONT_FILES[weight] or UI.FONT_FILES.regular, size, "")
        object:SetTextColor(1, 1, 1, 0.92)
        object:SetJustifyH("LEFT")
        fontObjects[name] = object
    end
    return fontObjects[name]
end

function UI.Text(parent, size, weight, alpha, layer)
    local text = parent:CreateFontString(nil, layer or "OVERLAY")
    text.qlFont = UI.Font(size or 13, weight)
    text.qlSize = size or 13
    text.qlShown = text.qlFont
    text:SetFontObject(text.qlFont)
    text:SetTextColor(1, 1, 1, alpha or 0.92)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end

-- Names of characters, items, quests and players come from the game and can be in any
-- script. The bundled font covers Latin, Greek and Cyrillic; any text with other letters
-- (Korean, Chinese, ...) is drawn with the game's own font instead, which always matches
-- the player's language. In UTF-8 those letters start with a byte of 212 or more.
local BEYOND_BUNDLED = "[" .. string.char(212) .. "-" .. string.char(244) .. "]"

function UI.NeedsGameFont(text)
    return type(text) == "string" and string.find(text, BEYOND_BUNDLED) ~= nil
end

local function GameFont(size)
    if size <= 11 then return _G.GameFontHighlightSmall end
    if size <= 14 then return _G.GameFontHighlight end
    return _G.GameFontHighlightLarge or _G.GameFontHighlight
end

-- Sets text made by UI.Text, picking a font that can draw it. Use this for anything that
-- is not written in this addon's own code.
function UI.SetText(fontString, text)
    if text ~= nil and type(text) ~= "string" then text = tostring(text) end
    local font = fontString.qlFont
    if UI.NeedsGameFont(text) then font = GameFont(fontString.qlSize) or font end
    if fontString.qlShown ~= font then
        -- A font object brings its own color and alignment, so put ours back.
        local r, g, b, a = fontString:GetTextColor()
        local justify = fontString:GetJustifyH()
        fontString.qlShown = font
        fontString:SetFontObject(font)
        fontString:SetTextColor(r, g, b, a)
        fontString:SetJustifyH(justify)
    end
    fontString:SetText(text or "")
end

-- A date, with the day of the month written without a leading zero ("2 Nov", not "02 Nov").
function UI.Date(format, stamp)
    local day = tostring(tonumber(date("%d", stamp)))
    return date((string.gsub(format, "%%d", day)), stamp)
end

---------------------------------------------------------------------------
-- Rounded shapes: four quarter circles from one circle texture plus three
-- solid rects. Tinted with vertex colors.
---------------------------------------------------------------------------

local Shape = {}
Shape.__index = Shape

local CORNER_COORDS = {
    { 0, 0.5, 0, 0.5 },
    { 0.5, 1, 0, 0.5 },
    { 0, 0.5, 0.5, 1 },
    { 0.5, 1, 0.5, 1 },
}

function UI.Shape(owner, layer, sublevel, inset, radius, squareBottom)
    local shape = setmetatable({ owner = owner, inset = inset or 0, squareBottom = squareBottom, textures = {} }, Shape)
    shape.corners = {}
    for index = 1, 4 do
        local corner = owner:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
        corner:SetTexture(UI.TEX.circle)
        corner:SetTexCoord(unpack(CORNER_COORDS[index]))
        shape.corners[index] = corner
        shape.textures[#shape.textures + 1] = corner
    end
    shape.rects = {}
    for index = 1, 3 do
        local rect = owner:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
        rect:SetColorTexture(1, 1, 1, 1)
        shape.rects[index] = rect
        shape.textures[#shape.textures + 1] = rect
    end
    shape:SetRadius(radius or 0)
    return shape
end

function Shape:SetRadius(radius)
    local owner, inset, r = self.owner, self.inset, radius
    self.radius = r
    local tl, tr, bl, br = unpack(self.corners)
    local top, middle, bottom = unpack(self.rects)
    for _, texture in ipairs(self.textures) do
        texture:ClearAllPoints()
    end

    if r <= 0 then
        for _, corner in ipairs(self.corners) do
            corner:Hide()
        end
        top:Hide()
        bottom:Hide()
        middle:SetPoint("TOPLEFT", owner, "TOPLEFT", inset, -inset)
        middle:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -inset, inset)
        middle:Show()
        return
    end

    tl:SetSize(r, r)
    tr:SetSize(r, r)
    tl:SetPoint("TOPLEFT", owner, "TOPLEFT", inset, -inset)
    tr:SetPoint("TOPRIGHT", owner, "TOPRIGHT", -inset, -inset)
    tl:Show()
    tr:Show()
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
    top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    top:Show()
    middle:Show()

    if self.squareBottom then
        bl:Hide()
        br:Hide()
        bottom:Hide()
        middle:SetPoint("TOPLEFT", owner, "TOPLEFT", inset, -inset - r)
        middle:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -inset, inset)
    else
        bl:SetSize(r, r)
        br:SetSize(r, r)
        bl:SetPoint("BOTTOMLEFT", owner, "BOTTOMLEFT", inset, inset)
        br:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -inset, inset)
        bl:Show()
        br:Show()
        bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
        bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
        bottom:Show()
        middle:SetPoint("TOPLEFT", owner, "TOPLEFT", inset, -inset - r)
        middle:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -inset, inset + r)
    end
end

function Shape:SetColor(r, g, b, a)
    if type(r) == "table" then
        r, g, b, a = r[1], r[2], r[3], g or r[4]
    end
    for _, texture in ipairs(self.textures) do
        texture:SetVertexColor(r, g, b, a or 1)
    end
end

function Shape:SetShown(shown)
    self.shown = shown and true or false
    for _, texture in ipairs(self.textures) do
        if not shown then
            texture:Hide()
        end
    end
    if shown then
        self:SetRadius(self.radius)
    end
end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

function UI.Icon(parent, name, size, alpha, layer)
    local icon = parent:CreateTexture(nil, layer or "OVERLAY")
    icon:SetTexture(UI.IconPath(name))
    icon:SetSize(size or 14, size or 14)
    icon:SetVertexColor(1, 1, 1, alpha or 0.7)
    return icon
end

function UI.Line(parent, alpha, layer)
    local line = parent:CreateTexture(nil, layer or "ARTWORK")
    line:SetColorTexture(1, 1, 1, alpha or 0.06)
    return line
end

-- A small round dot, used to mark sources with their color.
function UI.Dot(parent, size, layer)
    local dot = parent:CreateTexture(nil, layer or "ARTWORK")
    dot:SetTexture(UI.TEX.circle)
    dot:SetSize(size or 8, size or 8)
    return dot
end

-- A panel: 1px border with a slightly raised fill, as used for cards and the main table.
function UI.Panel(frame, radius)
    radius = radius or 6
    frame.border = UI.Shape(frame, "BACKGROUND", 0, 0, radius)
    frame.border:SetColor(C.panelBorder)
    frame.fill = UI.Shape(frame, "BACKGROUND", 1, 1, radius - 1)
    frame.fill:SetColor(C.panel)
end

---------------------------------------------------------------------------
-- Tweens: one OnUpdate driver, out-cubic easing. The driver only runs while
-- something is animating.
---------------------------------------------------------------------------

local tweens = {}
local driver

local function OnTweenUpdate(self, elapsed)
    for key, tween in pairs(tweens) do
        tween.time = tween.time + elapsed
        local progress = math.min(1, tween.time / tween.duration)
        local eased = 1 - (1 - progress) ^ 3
        tween.set(tween.from + (tween.to - tween.from) * eased)
        if progress >= 1 then
            tweens[key] = nil
        end
    end
    if not next(tweens) then
        self:Hide()
    end
end

function UI.Tween(key, duration, from, to, set)
    if from == to or duration <= 0 then
        tweens[key] = nil
        set(to)
        return
    end
    if not driver then
        driver = CreateFrame("Frame")
        driver:SetScript("OnUpdate", OnTweenUpdate)
    end
    tweens[key] = { time = 0, duration = duration, from = from, to = to, set = set }
    set(from)
    driver:Show()
end
