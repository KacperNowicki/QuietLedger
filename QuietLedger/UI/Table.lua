-- Table: the list in the main panel. It draws only the rows in view, so a list of
-- thousands costs the same as a list of twelve.
--
-- A view (built in Views.lua) looks like this:
--   key        name of the list, used to remember how it is sorted
--   columns    { { title, w = width (first column takes what is left), align = "RIGHT",
--                  sort = key in row.sort, bar = "gain" / "loss" / "plain", tip = text } }
--   rows       { { cells = { text per column }, colors = { color per column }, sort = { values },
--                  order = unique number (ties keep this order), pin = "top" / "bottom",
--                  bars = { [column] = amount }, dot = color, chevron = bool, selected = bool,
--                  quiet = bool, tip = function returning tooltip lines } }
--   onClick    function(row, button)
--   crumb      { back = "All sources", name = ..., dot = color, note = ... } when showing
--              what is behind one row of another list
--   empty      { title, body, action = { text, func } } shown when there are no rows
local _, Q = ...
local UI = Q.UI
local C = UI.C

local ROW_H, HEAD_H, MAX_COLS = 30, 28, 7
local PAD, GUTTER = 12, 14
UI.ROW_H, UI.HEAD_H = ROW_H, HEAD_H

local BAR_COLORS = { gain = C.gain, loss = C.loss, plain = { 1, 1, 1 } }
local PIN = { top = 1, bottom = 3 }

-- Sorts rows by row.sort[key]. Pinned rows stay at their end, rows with nothing to sort
-- by go last, and ties keep the order the list was built in.
function UI.SortRows(rows, key, desc)
    table.sort(rows, function(a, b)
        local pa, pb = PIN[a.pin] or 2, PIN[b.pin] or 2
        if pa ~= pb then return pa < pb end
        if pa == 2 and key then
            local x, y = a.sort[key], b.sort[key]
            if x ~= y then
                if x == nil then return false end
                if y == nil then return true end
                local tx, ty = type(x), type(y)
                if tx ~= ty then return tx == "number" end
                if tx == "string" then
                    local lx, ly = string.lower(x), string.lower(y)
                    if lx ~= ly then x, y = lx, ly end
                end
                if desc then return x > y end
                return x < y
            end
        end
        return a.order < b.order
    end)
end

local function BuildHead(tbl, index)
    local cell = CreateFrame("Button", nil, tbl.head)
    cell:SetHeight(HEAD_H)
    cell.label = UI.Text(cell, 11, "semibold", 0.41)
    cell.arrow = UI.Icon(cell, "chevron-down", 10, 0.9)
    cell.arrow:Hide()

    local function paint(self)
        local hover = self:IsMouseOver() and self.column and self.column.sort
        self.label:SetTextColor(1, 1, 1, (self.sorted and 0.92) or (hover and 0.75) or 0.41)
    end
    cell.Paint = paint
    cell:SetScript("OnEnter", function(self)
        paint(self)
        local column = self.column
        if column and (column.tip or column.sort) then
            local lines = {}
            if column.tip then lines[#lines + 1] = { text = column.tip } end
            if column.sort then lines[#lines + 1] = { hint = "Click to sort. Click again to reverse." } end
            UI.ShowTip(self, lines)
        end
    end)
    cell:SetScript("OnLeave", function(self)
        paint(self)
        UI.HideTip()
    end)
    cell:SetScript("OnClick", function(self)
        if self.column and self.column.sort and tbl.onSort then
            Q.Safe("sort", tbl.onSort, self.column)
        end
    end)
    return cell
end

local function BuildRow(tbl, index)
    local row = CreateFrame("Button", nil, tbl.body)
    row:SetSize(tbl.width - GUTTER, ROW_H)
    row:SetPoint("TOPLEFT", tbl.body, "TOPLEFT", 0, -(index - 1) * ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:EnableMouseWheel(true)

    row.selected = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(C.rowSelected[1], C.rowSelected[2], C.rowSelected[3], 1)
    row.selected:Hide()
    row.selectedMark = row:CreateTexture(nil, "BACKGROUND", nil, 3)
    row.selectedMark:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    row.selectedMark:SetPoint("TOPLEFT", 0, -4)
    row.selectedMark:SetPoint("BOTTOMLEFT", 0, 4)
    row.selectedMark:SetWidth(2)
    row.selectedMark:Hide()
    row.highlight = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 1, 1, 0.05)
    row.highlight:Hide()
    row.line = UI.Line(row, 0.04, "BORDER")
    row.line:SetHeight(1)
    row.line:SetPoint("BOTTOMLEFT", PAD, 0)
    row.line:SetPoint("BOTTOMRIGHT", -PAD, 0)

    row.dot = UI.Dot(row, 8)
    row.dot:SetPoint("LEFT", PAD, 0)
    row.dot:Hide()
    row.chevron = UI.Icon(row, "chevron-right", 12, 0.35)
    row.chevron:Hide()
    row.cells, row.bars = {}, {}
    for column = 1, MAX_COLS do
        row.cells[column] = UI.Text(row, 13, "regular", 0.92)
        local bar = row:CreateTexture(nil, "ARTWORK")
        bar:SetHeight(2)
        bar:Hide()
        row.bars[column] = bar
    end

    row:SetScript("OnEnter", function(self)
        local data = self.data
        if not data then return end
        self.highlight:Show()
        if data.chevron then self.chevron:SetVertexColor(1, 1, 1, 0.9) end
        if data.tip then
            UI.ShowTip(self, Q.Safe("tooltip", data.tip, data), "TOPLEFT", "TOPRIGHT", GUTTER + 26, 0)
        end
    end)
    row:SetScript("OnLeave", function(self)
        self.highlight:Hide()
        self.chevron:SetVertexColor(1, 1, 1, 0.35)
        UI.HideTip()
    end)
    row:SetScript("OnClick", function(self, button)
        local view = tbl.view
        if self.data and view and view.onClick then
            Q.Safe("click", view.onClick, self.data, button)
        end
    end)
    row:SetScript("OnMouseWheel", function(_, delta) tbl:Wheel(delta) end)
    row:Hide()
    return row
end

-- parent: the frame to fill from its top left; width: full width; capacity: rows that fit.
function UI.BuildTable(parent, width, capacity)
    local tbl = { width = width, capacity = capacity, maxRows = capacity, offset = 0, heads = {}, rows = {}, xs = {}, ws = {} }

    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT")
    frame:SetSize(width, HEAD_H + capacity * ROW_H)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) tbl:Wheel(delta) end)
    tbl.frame = frame

    -- "Back" bar, shown when the list is the detail behind a row of another list.
    local crumb = CreateFrame("Frame", nil, frame)
    crumb:SetPoint("TOPLEFT")
    crumb:SetSize(width, ROW_H)
    crumb.line = UI.Line(crumb, 0.06)
    crumb.line:SetHeight(1)
    crumb.line:SetPoint("BOTTOMLEFT")
    crumb.line:SetPoint("BOTTOMRIGHT")
    crumb.back = UI.Button(crumb, "Back", "secondary", 120, 22)
    crumb.back:SetIcon("chevron-left")
    crumb.back:SetPoint("LEFT", 8, 0)
    crumb.back:SetScript("OnClick", function()
        if tbl.onBack then Q.Safe("back", tbl.onBack) end
    end)
    crumb.dot = UI.Dot(crumb, 8)
    crumb.dot:SetPoint("LEFT", crumb.back, "RIGHT", 14, 0)
    crumb.name = UI.Text(crumb, 13, "semibold", 0.95)
    crumb.name:SetPoint("LEFT", crumb.dot, "RIGHT", 8, 0)
    crumb.note = UI.Text(crumb, 12, "regular", 0.45)
    crumb.note:SetPoint("LEFT", crumb.name, "RIGHT", 14, 0)
    crumb.note:SetPoint("RIGHT", crumb, "RIGHT", -PAD, 0)
    crumb:Hide()
    tbl.crumb = crumb

    local head = CreateFrame("Frame", nil, frame)
    head:SetSize(width, HEAD_H)
    head.line = UI.Line(head, 0.06)
    head.line:SetHeight(1)
    head.line:SetPoint("BOTTOMLEFT")
    head.line:SetPoint("BOTTOMRIGHT")
    tbl.head = head

    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
    body:SetSize(width, capacity * ROW_H)
    tbl.body = body

    for index = 1, MAX_COLS do
        tbl.heads[index] = BuildHead(tbl, index)
    end
    for index = 1, capacity do
        tbl.rows[index] = BuildRow(tbl, index)
    end

    tbl.bar = UI.ScrollBar(body, capacity * ROW_H, function(offset)
        tbl.offset = offset
        tbl:Render()
    end, function(delta) tbl:Wheel(delta) end)   -- both already run inside Q.Safe
    tbl.bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", -1, 0)

    -- Shown instead of the rows when there is nothing to list.
    local empty = CreateFrame("Frame", nil, frame)
    empty:SetPoint("TOPLEFT", head, "TOPLEFT", 0, 0)
    empty:SetSize(width, HEAD_H + capacity * ROW_H)
    empty.title = UI.Text(empty, 15, "semibold", 0.8)
    empty.title:SetPoint("TOP", empty, "TOP", 0, -110)
    empty.title:SetWidth(width - 120)
    empty.title:SetJustifyH("CENTER")
    empty.body = UI.Text(empty, 12, "regular", 0.5)
    empty.body:SetPoint("TOP", empty.title, "BOTTOM", 0, -8)
    empty.body:SetWidth(width - 240)
    empty.body:SetJustifyH("CENTER")
    empty.body:SetWordWrap(true)
    empty.action = UI.Button(empty, "", "secondary", 150, 28)
    empty.action:SetPoint("TOP", empty.body, "BOTTOM", 0, -16)
    empty.action:SetScript("OnClick", function(self)
        if self.func then Q.Safe("click", self.func) end
    end)
    empty:Hide()
    tbl.empty = empty

    -- The mouse wheel moves three rows at a time.
    function tbl:Wheel(delta)
        local view = self.view
        if not view then return end
        local wanted = UI.Clamp(self.offset - delta * 3, 0, math.max(0, #view.rows - self.capacity))
        if wanted ~= self.offset then
            self.offset = wanted
            Q.Safe("scroll", self.Render, self)
        end
    end

    -- Shows a view. sort = { by = a column's sort key, desc = bool }, or nil for the order
    -- the view was built in. The scroll position is kept when keepOffset is true.
    function tbl:SetView(view, sort, keepOffset)
        self.view = view
        self.sortColumn = nil
        for _, column in ipairs(view.columns) do
            if sort and column.sort == sort.by then self.sortColumn = column end
        end
        self.sortDesc = sort and sort.desc and true or false
        if not keepOffset then self.offset = 0 end
        UI.SortRows(view.rows, self.sortColumn and self.sortColumn.sort, self.sortDesc)
        self:Layout()
        self:Render()
    end

    function tbl:Layout()
        local view = self.view
        local columns = view.columns
        local hasCrumb = view.crumb ~= nil
        local isEmpty = #view.rows == 0

        crumb:SetShown(hasCrumb)
        if hasCrumb then
            local info = view.crumb
            crumb.back:SetLabel(info.back)
            crumb.back:SetWidth(math.ceil(crumb.back.label:GetStringWidth()) + 40)
            crumb.dot:SetShown(info.dot ~= nil)
            if info.dot then crumb.dot:SetVertexColor(info.dot[1], info.dot[2], info.dot[3], 1) end
            UI.SetText(crumb.name, info.name)
            UI.SetText(crumb.note, info.note or "")
        end
        self.capacity = self.maxRows - (hasCrumb and 1 or 0)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, hasCrumb and -ROW_H or 0)
        body:SetHeight(self.capacity * ROW_H)
        self.bar:SetLength(self.capacity * ROW_H)

        empty:SetShown(isEmpty)
        head:SetShown(not isEmpty)
        body:SetShown(not isEmpty)
        if isEmpty then
            local info = view.empty or {}
            UI.SetText(empty.title, info.title or "Nothing here yet")
            UI.SetText(empty.body, info.body or "")
            empty.action:SetShown(info.action ~= nil)
            if info.action then
                empty.action:SetLabel(info.action.text)
                empty.action.func = info.action.func
            end
            empty:SetHeight(HEAD_H + self.capacity * ROW_H)
            return
        end

        -- Column positions: the first column takes whatever the others leave.
        local xs, ws = self.xs, self.ws
        local fixed = 0
        for index = 2, #columns do fixed = fixed + columns[index].w end
        local x = 0
        for index = 1, #columns do
            xs[index] = x
            ws[index] = index == 1 and (self.width - GUTTER - fixed) or columns[index].w
            x = x + ws[index]
        end

        for index, cell in ipairs(self.heads) do
            local column = columns[index]
            cell.column = column
            if column then
                local right = column.align == "RIGHT"
                cell:ClearAllPoints()
                cell:SetPoint("TOPLEFT", head, "TOPLEFT", xs[index], 0)
                cell:SetWidth(ws[index])
                cell:EnableMouse((column.sort or column.tip) and true or false)
                cell.sorted = column == self.sortColumn
                cell.label:SetText(string.upper(column.title))
                cell.label:ClearAllPoints()
                cell.arrow:ClearAllPoints()
                if right then
                    cell.label:SetPoint("RIGHT", cell, "RIGHT", -PAD, 0)
                    cell.arrow:SetPoint("RIGHT", cell.label, "LEFT", -4, 0)
                else
                    cell.label:SetPoint("LEFT", cell, "LEFT", PAD, 0)
                    cell.arrow:SetPoint("LEFT", cell.label, "RIGHT", 4, 0)
                end
                cell.arrow:SetShown(cell.sorted)
                -- The arrow points down for largest-first, up for smallest-first.
                cell.arrow:SetRotation((cell.sorted and not self.sortDesc) and math.pi or 0)
                cell.Paint(cell)
                cell:Show()
            else
                cell:Hide()
            end
        end

        local nameInset = view.dots and 16 or 0
        local nameTrim = view.chevrons and 18 or 0
        for _, row in ipairs(self.rows) do
            for index, cell in ipairs(row.cells) do
                local column = columns[index]
                local bar = row.bars[index]
                bar:Hide()
                if column then
                    local first = index == 1
                    cell:ClearAllPoints()
                    cell:SetPoint("LEFT", row, "LEFT", xs[index] + PAD + (first and nameInset or 0), 0)
                    cell:SetWidth(ws[index] - PAD * 2 - (first and (nameInset + nameTrim) or 0))
                    cell:SetJustifyH(column.align or "LEFT")
                    cell:Show()
                    if column.bar then
                        local color = BAR_COLORS[column.bar]
                        bar:ClearAllPoints()
                        bar:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", xs[index] + ws[index] - PAD, 5)
                        bar:SetColorTexture(color[1], color[2], color[3], column.bar == "plain" and 0.3 or 0.75)
                    end
                else
                    cell:Hide()
                end
            end
            row.chevron:ClearAllPoints()
            row.chevron:SetPoint("RIGHT", row, "LEFT", ws[1] - PAD, 0)
        end

        -- Bars in one group share a scale, so their lengths can be compared.
        local peaks = {}
        for _, data in ipairs(view.rows) do
            if data.bars then
                for index, value in pairs(data.bars) do
                    local group = columns[index].barGroup or index
                    if value > (peaks[group] or 0) then peaks[group] = value end
                end
            end
        end
        self.peaks = peaks
    end

    function tbl:Render()
        local view = self.view
        local columns = view.columns
        local count = #view.rows
        self.offset = UI.Clamp(self.offset, 0, math.max(0, count - self.capacity))
        local hovered

        for index, row in ipairs(self.rows) do
            local data = index <= self.capacity and view.rows[index + self.offset] or nil
            row.data = data
            if data then
                local quiet = data.quiet
                for column = 1, #columns do
                    local cell = row.cells[column]
                    local color = data.colors and data.colors[column]
                    if color then
                        cell:SetTextColor(color[1], color[2], color[3], color[4] or 1)
                    else
                        cell:SetTextColor(1, 1, 1, quiet and 0.5 or (column == 1 and 0.92 or 0.8))
                    end
                    UI.SetText(cell, data.cells[column])

                    local bar = row.bars[column]
                    local spec = columns[column]
                    local value = spec.bar and data.bars and data.bars[column]
                    local peak = value and self.peaks[spec.barGroup or column]
                    if value and value > 0 and peak and peak > 0 then
                        bar:SetWidth(math.max(2, (self.ws[column] - PAD * 2) * value / peak))
                        bar:Show()
                    else
                        bar:Hide()
                    end
                end
                row.dot:SetShown(data.dot ~= nil)
                if data.dot then row.dot:SetVertexColor(data.dot[1], data.dot[2], data.dot[3], quiet and 0.5 or 1) end
                row.chevron:SetShown(data.chevron and true or false)
                row.selected:SetShown(data.selected and true or false)
                row.selectedMark:SetShown(data.selected and true or false)
                row:Show()
                if row:IsMouseOver() then hovered = row end
            else
                row.highlight:Hide()
                row:Hide()
            end
        end
        self.bar:Update(self.offset, self.capacity, count)

        -- The row under the mouse now shows something else: bring its tooltip up to date.
        if hovered and hovered.highlight:IsShown() then
            hovered:GetScript("OnEnter")(hovered)
        end
        if self.onRender then self.onRender() end
    end

    return tbl
end
