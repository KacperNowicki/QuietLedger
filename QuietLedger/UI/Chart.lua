-- Chart: the "By day" tab. One column per day; gains go up from the zero line in green,
-- spending goes down in red. Both use the same scale, so bars can be compared.
local _, Q = ...
local UI = Q.UI
local C = UI.C

-- Day-by-day numbers are kept for this many days; older days are folded into monthly
-- totals by the tracking code, so there is nothing older to draw.
local MAX_DAYS = Q.KEEP_DAYS or 90
local SIDE, TOP, BOTTOM = 16, 44, 30   -- room around the bars: legend above, dates below
local LABEL_ROOM = 20                  -- room for the "most in a day" labels

-- Noon of the day a timestamp falls in. Stepping by 24 hours from noon always lands in
-- the next day, even on days when the clocks change.
local function Noon(stamp)
    local t = date("*t", stamp)
    return time({ year = t.year, month = t.month, day = t.day, hour = 12 })
end

-- The days to draw, oldest first, and (for "all time") how many days of day-by-day
-- history there are.
local function CollectDays(result, period)
    local today = Noon(time())
    local count, history = 1, nil
    if period == "week" then
        count = 7
    elseif period == "month" then
        count = 30
    elseif period == "all" then
        local firstNoon = Q.FirstDay()
        history = firstNoon and (math.floor((today - firstNoon) / 86400 + 0.5) + 1) or 0
        count = UI.Clamp(history, 7, MAX_DAYS)
    end
    local days = {}
    for back = count - 1, 0, -1 do
        local stamp = today - back * 86400
        local key = Q.Day(stamp)
        local row = result.days[key]
        days[#days + 1] = { stamp = stamp, key = key, i = row and row.i or 0, o = row and row.o or 0,
            wealth = Q.db.wealth[key], today = back == 0 }
    end
    return days, history
end

local function ColumnTip(day)
    local lines = { title = UI.Date("%A, %d %B", day.stamp) .. (day.today and " (today)" or "") }
    if day.i == 0 and day.o == 0 then
        lines[#lines + 1] = { text = "Nothing gained or spent." }
    else
        lines[#lines + 1] = { label = "Gained", value = Q.Money(day.i), color = day.i > 0 and C.gain or nil }
        lines[#lines + 1] = { label = "Spent", value = Q.Money(day.o), color = day.o > 0 and C.loss or nil }
        lines[#lines + 1] = { label = "Net (gained minus spent)", value = Q.Money(day.i - day.o, true), color = UI.SignColor(day.i - day.o) }
    end
    if day.wealth then
        lines[#lines + 1] = { label = day.today and "All your gold now" or "All your gold at the end of the day", value = Q.Money(day.wealth) }
    end
    return lines
end

function UI.BuildChart(parent, width, height)
    local chart = { columns = {}, labels = {} }
    local plotWidth, plotHeight = width - SIDE * 2, height - TOP - BOTTOM

    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT")
    frame:SetSize(width, height)
    frame:Hide()
    chart.frame = frame

    -- Legend
    local gainDot = UI.Dot(frame, 8)
    gainDot:SetPoint("TOPLEFT", SIDE, -16)
    gainDot:SetVertexColor(C.gain[1], C.gain[2], C.gain[3], 1)
    local gainText = UI.Text(frame, 12, "regular", 0.7)
    gainText:SetPoint("LEFT", gainDot, "RIGHT", 6, 0)
    gainText:SetText("Gained (bars going up)")
    local lossDot = UI.Dot(frame, 8)
    lossDot:SetPoint("LEFT", gainText, "RIGHT", 18, 0)
    lossDot:SetVertexColor(C.loss[1], C.loss[2], C.loss[3], 1)
    local lossText = UI.Text(frame, 12, "regular", 0.7)
    lossText:SetPoint("LEFT", lossDot, "RIGHT", 6, 0)
    lossText:SetText("Spent (bars going down)")
    chart.note = UI.Text(frame, 12, "regular", 0.45)
    chart.note:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -14)
    chart.note:SetWidth(420)
    chart.note:SetJustifyH("RIGHT")

    local plot = CreateFrame("Frame", nil, frame)
    plot:SetPoint("TOPLEFT", SIDE, -TOP)
    plot:SetSize(plotWidth, plotHeight)
    chart.plot = plot

    chart.zero = UI.Line(plot, 0.22, "ARTWORK")
    chart.zero:SetHeight(1)
    chart.topLine = UI.Line(plot, 0.07, "BORDER")
    chart.topLine:SetHeight(1)
    chart.bottomLine = UI.Line(plot, 0.07, "BORDER")
    chart.bottomLine:SetHeight(1)
    chart.topLabel = UI.Text(plot, 11, "regular", 0.5)
    chart.bottomLabel = UI.Text(plot, 11, "regular", 0.5)

    local function Column(index)
        local column = chart.columns[index]
        if column then return column end
        column = CreateFrame("Button", nil, plot)
        column.highlight = column:CreateTexture(nil, "BACKGROUND")
        column.highlight:SetAllPoints()
        column.highlight:SetColorTexture(1, 1, 1, 0.05)
        column.highlight:Hide()
        column.up = column:CreateTexture(nil, "ARTWORK")
        column.up:SetColorTexture(C.gain[1], C.gain[2], C.gain[3], 0.9)
        column.down = column:CreateTexture(nil, "ARTWORK")
        column.down:SetColorTexture(C.loss[1], C.loss[2], C.loss[3], 0.9)
        column:SetScript("OnEnter", function(self)
            if not self.day then return end
            self.highlight:Show()
            local lines = Q.Safe("tooltip", ColumnTip, self.day)
            if self.single then
                -- One day fills the whole chart: stay next to the bar, inside the window.
                UI.ShowTip(self.up:IsShown() and self.up or self.down, lines, "LEFT", "RIGHT", 8, 0)
            elseif self.leftHalf then
                UI.ShowTip(self, lines, "TOPLEFT", "TOPRIGHT", 8, -4)
            else
                UI.ShowTip(self, lines, "TOPRIGHT", "TOPLEFT", -8, -4)
            end
        end)
        column:SetScript("OnLeave", function(self)
            self.highlight:Hide()
            UI.HideTip()
        end)
        chart.columns[index] = column
        return column
    end

    local function Label(index)
        local label = chart.labels[index]
        if not label then
            label = UI.Text(frame, 11, "regular", 0.45)
            chart.labels[index] = label
        end
        label:ClearAllPoints()
        label:Show()
        return label
    end

    -- Draws the chart for a query result. Returns false when there is nothing to draw
    -- (no gold gained or spent on any of the days).
    function chart:Render(result, period)
        local days, history = CollectDays(result, period)
        local count = #days
        local gainPeak, lossPeak = 0, 0
        local best, worst
        for _, day in ipairs(days) do
            if day.i > gainPeak then gainPeak = day.i end
            if day.o > lossPeak then lossPeak = day.o end
            if day.i > 0 or day.o > 0 then
                local net = day.i - day.o
                if not best or net > best.i - best.o then best = day end
                if not worst or net < worst.i - worst.o then worst = day end
            end
        end
        self.days, self.count = days, count
        -- True when "all time" reaches further back than the chart can show.
        self.older = history ~= nil and (history > MAX_DAYS or next(result.months or {}) ~= nil)
        if gainPeak == 0 and lossPeak == 0 then
            return false
        end

        -- Share the height between gains and spending by their size, but never squeeze
        -- either side below a quarter. One scale for both, so bars compare honestly.
        local share = UI.Clamp(gainPeak / (gainPeak + lossPeak), 0.25, 0.75)
        local zeroY = math.floor(plotHeight * share + 0.5)
        local upRoom, downRoom = zeroY - LABEL_ROOM, plotHeight - zeroY - LABEL_ROOM
        local scale = math.huge
        if gainPeak > 0 then scale = math.min(scale, upRoom / gainPeak) end
        if lossPeak > 0 then scale = math.min(scale, downRoom / lossPeak) end
        self.zeroY, self.scale = zeroY, scale

        self.zero:ClearAllPoints()
        self.zero:SetPoint("TOPLEFT", plot, "TOPLEFT", 0, -zeroY)
        self.zero:SetPoint("TOPRIGHT", plot, "TOPRIGHT", 0, -zeroY)

        local function peakLine(line, label, peak, sign, text)
            line:SetShown(peak > 0)
            label:SetShown(peak > 0)
            if peak > 0 then
                local y = -zeroY + sign * math.max(2, peak * scale)
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", plot, "TOPLEFT", 0, y)
                line:SetPoint("TOPRIGHT", plot, "TOPRIGHT", 0, y)
                label:ClearAllPoints()
                if sign > 0 then
                    label:SetPoint("BOTTOMLEFT", line, "TOPLEFT", 0, 3)
                else
                    label:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, -3)
                end
                UI.SetText(label, text .. Q.Money(peak))
            end
        end
        peakLine(self.topLine, self.topLabel, gainPeak, 1, "Most gained in a day: ")
        peakLine(self.bottomLine, self.bottomLabel, lossPeak, -1, "Most spent in a day: ")

        local slot = plotWidth / count
        local barWidth = math.floor(UI.Clamp(slot * 0.62, 2, 40) + 0.5)
        for index = 1, math.max(count, #self.columns) do
            local day = days[index]
            local column = day and Column(index) or self.columns[index]
            if day then
                column.day = day
                column.leftHalf = index <= count / 2
                column.single = count == 1
                column:ClearAllPoints()
                column:SetPoint("TOPLEFT", plot, "TOPLEFT", (index - 1) * slot, 0)
                column:SetSize(slot, plotHeight)
                column.up:ClearAllPoints()
                column.up:SetPoint("BOTTOM", column, "TOP", 0, -zeroY + 1)
                column.up:SetSize(barWidth, math.max(2, day.i * scale))
                column.up:SetShown(day.i > 0)
                column.down:ClearAllPoints()
                column.down:SetPoint("TOP", column, "TOP", 0, -zeroY - 1)
                column.down:SetSize(barWidth, math.max(2, day.o * scale))
                column.down:SetShown(day.o > 0)
                column:Show()
            elseif column then
                column.day = nil
                column.highlight:Hide()
                column:Hide()
            end
        end

        -- Dates under the bars: every day for a week, otherwise the ends and a few between.
        local marks = {}
        if count <= 7 then
            for index = 1, count do marks[#marks + 1] = index end
        else
            local step = count <= 31 and 7 or 15
            marks[1] = 1
            for index = count - step, 1 + math.ceil(step / 2), -step do
                table.insert(marks, 2, index)
            end
            marks[#marks + 1] = count
        end
        for position, index in ipairs(marks) do
            local label = Label(position)
            local column, day = self.columns[index], days[index]
            if index == 1 and count > 7 then
                label:SetPoint("TOPLEFT", column, "BOTTOMLEFT", 0, -8)
            elseif index == count and count > 7 then
                label:SetPoint("TOPRIGHT", column, "BOTTOMRIGHT", 0, -8)
            else
                label:SetPoint("TOP", column, "BOTTOM", 0, -8)
            end
            UI.SetText(label, day.today and "Today" or UI.Date(count <= 7 and "%a %d" or "%d %b", day.stamp))
            label:SetTextColor(1, 1, 1, day.today and 0.8 or 0.45)
        end
        for position = #marks + 1, #self.labels do
            self.labels[position]:Hide()
        end

        if self.older then
            self.note:SetText(("The last %d days. Older days still count in the totals above."):format(count))
        else
            self.note:SetText("")
        end

        -- A one-line summary for the bottom of the window.
        local parts = {}
        local function describe(prefix, day)
            parts[#parts + 1] = ("%s: %s  %s"):format(prefix, day.today and "today" or UI.Date("%a %d %b", day.stamp), Q.ColorMoney(day.i - day.o))
        end
        if best and best.i - best.o > 0 then describe("Best day", best) end
        if worst and worst.i - worst.o < 0 then describe("Worst day", worst) end
        self.summary = #parts > 0 and (table.concat(parts, "     ") .. "     Point at a day for details.") or "Point at a day for details."
        return true
    end

    return chart
end
