--[[
The History tab: what this account's characters bought and sold, and the auctions that came back.

Two sources, both read-only:
- HouseLedger's own buys, recorded the moment the house says they went through (Purchase.lua).
- The auction house mail in a character's mailbox ("Auction won", "Auction successful", and
  expired or cancelled auctions), read while the player has the mailbox open. Reading takes,
  deletes, returns and opens nothing, and the other player's name is never read or saved.

The records and their sums are pure (PriceLedger: RecordBuy, RecordMail, LedgerView,
LedgerProfits, LedgerPeriods, LedgerLifetime, LedgerChartDays); this file reads the game and draws the tab.
]]

local _, ns = ...
local C, ui, Price, U, Chart, History = ns.C, ns.ui, ns.Price, ns.U, ns.Chart, ns.History

-- The dark box's bottom on the Auctions and Settings tabs: down to just above two totals lines
-- and the scan line (Window.lua moves the box when a tab shows). History keeps the box above its
-- stats block, like Buy's details.
History.INSET_BOTTOM = C.STATUS_HEIGHT + 40
-- Where the headings sit, under the dropdowns.
local LIST_TOP = C.LIST_TOP + C.FILTER_HEIGHT + 4
-- The rows that fit between the headings and the box's bottom: 15.
local ROWS = math.floor((C.HOUSE_HEIGHT - C.LIST_BOTTOM - 2 - LIST_TOP - C.ROW_HEIGHT) / C.ROW_HEIGHT)
-- The stats block under the list: a heading line, then Today, 3, 7 and 14 days, and Lifetime, each
-- with Sold, Bought and Profit; the profit chart right of it from STATS_CHART_LEFT, when the
-- window is at least STATS_CHART_MIN_WIDTH wide.
local STATS_COLUMNS = { { key = "label", x = 24, width = 70, justify = "LEFT" },
    { key = "sold", x = 98, width = 88, justify = "RIGHT", label = "Sold" },
    { key = "bought", x = 190, width = 88, justify = "RIGHT", label = "Bought" },
    { key = "profit", x = 282, width = 88, justify = "RIGHT", label = "Profit" } }
local STATS_CHART_LEFT, STATS_CHART_MIN_WIDTH = C.DETAIL_CHART_LEFT, C.DETAIL_CHART_MIN_WIDTH
local CHART_DAYS = 14
local GAIN, LOSS, TODAY = { 0.35, 0.8, 0.35, 0.9 }, { 0.9, 0.3, 0.3, 0.9 }, { 1, 0.82, 0, 1 }
-- Below this window width the Who column hides (the hover still says whose).
local WHO_MIN_WIDTH = 540
local KIND_CHOICES = {
    { key = nil, label = "Everything" },
    { key = "bought", label = "Bought" },
    { key = "sold", label = "Sold" },
    { key = "returned", label = "Came back" },
}
-- Column headings and what each sorts by; nil sorts by time.
local COLUMNS = {
    { key = "when", label = "When" },
    { key = "who", label = "Who" },
    { key = "name", label = "Item" },
    { key = "count", label = "Qty" },
    { key = "amount", label = "Amount" },
    { key = "profit", label = "Profit" },
}
local EMPTY_TEXT = "Nothing recorded yet. Buys made in HouseLedger show at once. Open your mailbox to add"
    .. " sales, other buys, and auctions that came back."

local panel
local view = {}
local offset = 0
local filter = { who = nil, kind = nil }
local sort = { key = nil, ascending = false }
local profits, flips, profitsStamp = {}, {}, nil
-- Between MAIL_SHOW and MAIL_CLOSED: only then is what the game lists the mailbox as it is.
local mailboxOpen = false

--- Records a buy HouseLedger made, the moment the house says it went through.
-- @param itemID the item
-- @param name its plain name
-- @param count how many
-- @param copper what was paid in all
function History.RecordBuy(itemID, name, count, copper)
    Price.RecordBuy(HouseLedgerDB.ledger, { time = time(), who = U.CharacterName(), realm = U.RealmName(),
        itemID = itemID, name = name, count = count, bid = copper })
    History.Render()
end

--- The item ID in an item link, or nil.
-- @param link an item link, or nil
-- @return the ID, or nil
local function LinkItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

--- Reads one mail into a record, or nil when it isn't one the History tab keeps.
-- @param index the mail's place in the inbox
-- @param now the time
-- @return { kind, name, itemID, count, bid, deposit, cut, expires }, or nil
local function ReadMail(index, now)
    local _, _, _, subject, _, _, daysLeft, _, _, _, _, _, _, firstQuantity, firstLink = GetInboxHeaderInfo(index)
    if type(daysLeft) ~= "number" then
        return nil
    end
    local expires = math.floor(now + daysLeft * 86400 + 0.5)
    -- The third value is the other player's name: never read.
    local invoiceType, itemName, _, bid, _, deposit, consignment, _, _, _, count = GetInboxInvoiceInfo(index)
    if (invoiceType == "buyer" or invoiceType == "seller") and type(itemName) == "string" and type(bid) == "number" then
        count = type(count) == "number" and count > 0 and count or firstQuantity or 1
        return { kind = invoiceType == "buyer" and "bought" or "sold", name = itemName, itemID = LinkItemID(firstLink),
            count = count, bid = bid, deposit = invoiceType == "seller" and deposit or nil,
            cut = invoiceType == "seller" and consignment or nil, expires = expires }
    end
    if invoiceType ~= nil then
        return nil -- a sale whose money hasn't come yet: its own mail follows
    end
    -- Auctions that came back have no invoice; only the game's own subject says which.
    for kind, format in pairs({ expired = AUCTION_EXPIRED_MAIL_SUBJECT, cancelled = AUCTION_REMOVED_MAIL_SUBJECT }) do
        local name = Price.SubjectItem(format, subject)
        if name then
            -- The returned items are the mail's attachment. Read before it has loaded, the count
            -- isn't known (it once counted 1 for 19): the next MAIL_INBOX_UPDATE reads it again.
            if type(firstQuantity) ~= "number" or firstQuantity < 1 then
                return nil
            end
            return { kind = kind, name = name, itemID = LinkItemID(firstLink), count = firstQuantity, bid = 0,
                expires = expires }
        end
    end
    return nil
end

--- Whether a mail is a sale's or a won auction's mail whose details haven't come yet: its subject
-- is the game's own for one, but it didn't read as one.
-- @param index the mail's place in the inbox
-- @return true or false
local function NotReadYet(index)
    local subject = select(4, GetInboxHeaderInfo(index))
    for _, format in ipairs({ AUCTION_SOLD_MAIL_SUBJECT, AUCTION_WON_MAIL_SUBJECT }) do
        if type(format) == "string" and Price.SubjectItem(format, subject) ~= nil then
            return true
        end
    end
    return false
end

--- The mailbox opened (MAIL_SHOW) or closed (MAIL_CLOSED).
-- @param open true when it opened
function History.SetMailboxOpen(open)
    mailboxOpen = open
end

--- The mailbox changed (MAIL_INBOX_UPDATE): records the auction house mail in it, and drops the
-- Auctions tab's Sold rows whose mail has been taken. Reads only.
function History.ReadInbox()
    if type(GetInboxNumItems) ~= "function" or type(GetInboxInvoiceInfo) ~= "function" then
        return
    end
    -- The game loads only so many mails at once (total counts them all) and loads the rest as
    -- mail is taken, so a mail missing from what's loaded may still be there.
    local loaded, total = GetInboxNumItems()
    local whole = mailboxOpen and (type(total) ~= "number" or total <= loaded)
    local now, mails = time(), {}
    for index = 1, loaded do
        local mail = ReadMail(index, now)
        if mail then
            mails[#mails + 1] = mail
        elseif whole and NotReadYet(index) then
            whole = false
        end
    end
    local who, realm = U.CharacterName(), U.RealmName()
    -- A look that may be missing mail doesn't match part of a HouseLedger buy (RecordMail).
    if #mails > 0 and Price.RecordMail(HouseLedgerDB.ledger, mails, now, who, realm, whole) > 0 then
        History.Render()
    end
    -- Sale mails taken since the last look: their Sold rows leave the Auctions tab. Only from a
    -- whole read of an open mailbox, so a sale mail not loaded yet keeps its row.
    if whole and Price.ForgetCollected(HouseLedgerDB, mails, who, realm) > 0 then
        ns.Auctions.Render()
    end
end

--- The profit of each sale, worked out again only when the history changed (a new entry, or a
-- new list on load).
-- @return table entry -> copper
local function Profits()
    local entries = HouseLedgerDB.ledger.entries
    local stamp = tostring(entries) .. ":" .. Price.ledgerChanges
    if stamp ~= profitsStamp then
        profits, flips = Price.LedgerProfits(entries, HouseLedgerDB.ledger.droppedStock)
        profitsStamp = stamp
    end
    return profits
end

--- What an entry's Amount column shows, and its color.
-- @param entry the entry
-- @return text, r, g, b
local function AmountText(entry)
    if entry.kind == "bought" then
        return U.CopperToText(entry.bid), 1, 0.5, 0.5
    elseif entry.kind == "sold" then
        return U.CopperToText(Price.SaleProceeds(entry)), 0.4, 1, 0.4
    end
    return Price.LEDGER_KINDS[entry.kind], 0.6, 0.6, 0.6
end

--- A copper amount with its sign, for profit.
-- @param copper the amount, or nil
-- @return text, r, g, b
local function ProfitText(copper)
    if copper == nil then
        return "", 1, 1, 1
    elseif copper < 0 then
        return "-" .. U.CopperToText(-copper), 1, 0.5, 0.5
    end
    return U.CopperToText(copper), 0.4, 1, 0.4
end

--- The value an entry sorts by under a heading.
-- @param entry the entry
-- @param key the heading's key
-- @return a number or a string, or nil
local function SortValue(entry, key)
    if key == "name" then
        return entry.name:lower()
    elseif key == "count" then
        return entry.count
    elseif key == "amount" then
        return entry.kind == "bought" and -(entry.bid or 0) or entry.kind == "sold" and Price.SaleProceeds(entry) or nil
    elseif key == "profit" then
        return profits[entry]
    elseif key == "who" then
        return entry.who
    end
    return entry.time
end

--- Places the columns for the window's width: Who (second) hides on a narrow window.
-- @param row a row
-- @param showWho true to show the Who column
local function LayOut(row, showWho)
    local cells = row.cells
    for _, cell in pairs(cells) do
        cell:ClearAllPoints()
    end
    cells.who:SetShown(showWho)
    cells.when:SetPoint("LEFT", row, "LEFT", 4, 0)
    cells.when:SetWidth(70)
    -- When, then Who, then the item; the numbers from the right.
    local itemAfter = cells.when
    if showWho then
        cells.who:SetPoint("LEFT", cells.when, "RIGHT", 4, 0)
        cells.who:SetWidth(84)
        itemAfter = cells.who
    end
    local right = row
    local point = "RIGHT"
    for _, column in ipairs({ { "profit", 84 }, { "amount", 92 }, { "count", 34 } }) do
        local cell = cells[column[1]]
        cell:SetPoint("RIGHT", right, point, right == row and -4 or -6, 0)
        cell:SetWidth(column[2])
        right, point = cell, "LEFT"
    end
    cells.name:SetPoint("LEFT", itemAfter, "RIGHT", 4, 0)
    cells.name:SetPoint("RIGHT", cells.count, "LEFT", -6, 0)
end

--- One stat line: Sold (after the house's cut), Bought, and Profit in green or red.
-- @param line the line's cells
-- @param label the period's name
-- @param sums { soldCopper, boughtCopper, profit }
local function SetStatLine(line, label, sums)
    line.label:SetText(label)
    local width = STATS_COLUMNS[2].width
    -- Two coins at most from 1 gold up, like the Buy tab's day lines.
    local function Two(copper) return Price.RoundCoins(copper, 100) end
    U.FitMoney(line.sold, width, function(coins) return sums.soldCopper > 0 and coins(Two(sums.soldCopper)) or "-" end)
    U.FitMoney(line.bought, width, function(coins)
        return sums.boughtCopper > 0 and coins(Two(sums.boughtCopper)) or "-"
    end)
    local profit = sums.profit
    U.FitMoney(line.profit, width, function(coins)
        if profit == 0 then
            return "-"
        end
        return (profit < 0 and "-" or "") .. coins(Two(math.abs(profit)))
    end)
    if profit < 0 then
        line.profit:SetTextColor(1, 0.5, 0.5)
    else
        line.profit:SetTextColor(0.4, 1, 0.4)
    end
end

--- The profit chart's trend, like the price charts': a line that one odd day can't tilt (Theil-Sen,
-- PriceLedger.ChartFit), its normal range, and a projection for tomorrow. Only from
-- CHART_FIT_MIN_POINTS days with sales: fewer days say nothing about a trend.
-- @param days the profit of each day, today last
-- @return the fit (with estimate set to tomorrow's line value, losses too), or nil
local function ProfitFit(days)
    local selling = 0
    local slots = {}
    for index, value in ipairs(days) do
        slots[index] = { low = value }
        selling = selling + (value ~= 0 and 1 or 0)
    end
    if selling < Price.CHART_FIT_MIN_POINTS then
        return nil
    end
    local fit = Price.ChartFit(slots)
    if fit then
        -- A projected loss is still a projection: keep it below zero.
        fit.estimate = math.floor(fit.fit(#days + 1) + 0.5)
    end
    return fit
end

--- Draws the profit chart: one bar per day for 14 days, gains up in green and losses down in red
-- from a zero line, today in gold; with enough days of sales, the trend line, its normal range
-- and a purple projection for tomorrow, a gap after today.
-- @param days the profit of each day, today last
local function DrawChart(days)
    local chart = panel.chart
    local fit = ProfitFit(days)
    local count = CHART_DAYS + (fit and 1 or 0)
    local high, low = 0, 0
    for _, value in ipairs(days) do
        high, low = math.max(high, value), math.min(low, value)
    end
    if fit then
        for _, x in ipairs({ fit.first, count }) do
            high = math.max(high, fit.fit(x) + fit.spread)
            low = math.min(low, fit.fit(x) - fit.spread)
        end
    end
    local area = chart.barArea
    local span = math.max(1, high - low)
    --- The height in pixels of an amount on this axis (0 at the bottom of the losses).
    local function Y(value)
        return math.max(0, math.min(area, (value - low) / span * area))
    end
    local zero = math.floor(Y(0) + 0.5)
    -- One more slot, and a small gap, for the projection.
    local gap = fit and 3 or 0
    local slot = (chart.chartWidth - gap) / count
    local barWidth = math.max(2, math.floor(slot) - 2)
    --- The x of a slot's left edge.
    local function Left(index)
        return math.floor((index - 1) * slot + (index > CHART_DAYS and gap or 0)) + 1
    end
    for index = 1, #chart.bars do
        local bar = chart.bars[index]
        local value = index <= CHART_DAYS and days[index] or (index == count and fit and fit.estimate) or nil
        bar:ClearAllPoints()
        local top = value and math.floor(Y(value) + 0.5)
        if value == nil or value == 0 or top == zero then
            bar:Hide()
        else
            local color = index > CHART_DAYS and Chart.ESTIMATE_COLOR
                or index == CHART_DAYS and TODAY or (value < 0 and LOSS or GAIN)
            bar:SetColorTexture(color[1], color[2], color[3], color[4])
            bar:SetWidth(barWidth)
            bar:SetHeight(math.abs(top - zero))
            bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", Left(index), 2 + math.min(top, zero))
            bar:Show()
        end
    end
    for index, band in ipairs(chart.bands) do
        band:Hide()
        if fit and fit.spread > 0 and index <= count then
            local from = math.floor(Y(fit.fit(index) - fit.spread) + 0.5)
            local to = math.floor(Y(fit.fit(index) + fit.spread) + 0.5)
            if to > from then
                band:ClearAllPoints()
                band:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", Left(index) - 1, 2 + from)
                band:SetWidth((index < count and Left(index + 1) or Left(index) + barWidth + 2) - Left(index))
                band:SetHeight(to - from)
                band:Show()
            end
        end
    end
    if chart.line then
        chart.line:SetShown(fit ~= nil)
        if fit then
            chart.line:SetStartPoint("BOTTOMLEFT", chart, Left(1) + barWidth / 2, 2 + Y(fit.fit(1)))
            chart.line:SetEndPoint("BOTTOMLEFT", chart, Left(count) + barWidth / 2, 2 + Y(fit.fit(count)))
        end
    end
    chart.zeroLine:ClearAllPoints()
    chart.zeroLine:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", 0, 2 + zero)
    chart.zeroLine:SetPoint("RIGHT", chart, "RIGHT", 0, 0)
    chart.topText:SetText(high > 0 and U.CopperToText(Price.RoundCoins(math.ceil(high), 100)) or "")
    chart.days, chart.fit = days, fit
end

--- The stats block under the list: today, 3, 7 and 14 days from the entries, lifetime from the
-- running totals, and the 14-day profit chart, for the character the Who dropdown picked.
function History.RenderStats()
    local entries = HouseLedgerDB.ledger.entries
    local now = time()
    local periods = Price.LedgerPeriods(entries, profits, now, filter.who)
    for index, period in ipairs(periods) do
        SetStatLine(panel.statLines[index], period.label, period)
    end
    SetStatLine(panel.statLines[#periods + 1], "Lifetime", Price.LedgerLifetime(HouseLedgerDB.ledger, profits, filter.who))
    local wide = (ui.frame:GetWidth() or 0) >= STATS_CHART_MIN_WIDTH
    panel.chart:SetShown(wide)
    if wide then
        local width = (ui.frame:GetWidth() or 0) - STATS_CHART_LEFT - 16
        panel.chart:SetWidth(width)
        panel.chart.chartWidth = width
        DrawChart(Price.LedgerChartDays(entries, profits, now, filter.who).days)
    end
end

--- Draws the History tab from the saved history: filters, sort, rows and totals.
function History.Render()
    if panel == nil or not panel:IsShown() then
        return
    end
    local entries = HouseLedgerDB.ledger.entries
    Profits()
    view = Price.LedgerView(entries, filter.who, filter.kind)
    if sort.key or sort.ascending then
        view = Price.SortList(view, function(entry) return SortValue(entry, sort.key) end, sort.ascending)
    end
    offset = math.max(0, math.min(offset, #view - ROWS))
    U.SetScrollBar(panel.scrollBar, offset, ROWS, #view)
    local showWho = (ui.frame:GetWidth() or 0) >= WHO_MIN_WIDTH
    panel.headings.who:SetShown(showWho)
    LayOut(panel.header, showWho)
    for index, row in ipairs(panel.rows) do
        local entry = view[offset + index]
        row.entry = entry
        if entry then
            LayOut(row, showWho)
            local cells = row.cells
            cells.when:SetText(Price.WhenText(entry.time))
            cells.name:SetText(entry.name)
            cells.count:SetText(tostring(entry.count))
            local amount, ar, ag, ab = AmountText(entry)
            cells.amount:SetText(amount)
            cells.amount:SetTextColor(ar, ag, ab)
            local profit, r, g, b = ProfitText(profits[entry])
            cells.profit:SetText(profit)
            cells.profit:SetTextColor(r, g, b)
            cells.who:SetText(entry.who or "")
            row:Show()
        else
            row:Hide()
        end
    end
    panel.empty:SetShown(#view == 0)
    panel.empty:SetText(#entries == 0 and EMPTY_TEXT or "Nothing recorded for this choice.")
    History.RenderStats()
    for key, heading in pairs(panel.headings) do
        local label = heading.labelText
        if sort.key == key or (sort.key == nil and key == "when") then
            -- The game's arrow, as on the Buy tab and Price Check: down for newest or most first.
            label = label .. " |A:" .. (sort.ascending and "NPE_ArrowUp" or "NPE_ArrowDown") .. ":10:10|a"
        end
        heading.label:SetText(label)
    end
end

--- The hover lines for a row's entry: what happened, its money, and where it came from.
-- @param row the row
local function ShowEntryTooltip(row)
    local entry = row.entry
    if entry == nil then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if entry.itemID then
        GameTooltip:SetItemByID(entry.itemID)
    else
        GameTooltip:AddLine(entry.name, 1, 1, 1)
    end
    local each = entry.count > 1 and entry.bid and entry.bid > 0
        and (" (" .. U.CopperToText(math.floor(entry.bid / entry.count + 0.5)) .. " each)") or ""
    if entry.kind == "bought" then
        GameTooltip:AddLine(string.format("Bought %d for %s%s", entry.count, U.CopperToText(entry.bid), each), 1, 1, 1)
    elseif entry.kind == "sold" then
        GameTooltip:AddLine(string.format("Sold %d for %s%s", entry.count, U.CopperToText(entry.bid), each), 1, 1, 1)
        GameTooltip:AddLine("House cut " .. U.CopperToText(entry.cut or 0) .. "; you got "
            .. U.CopperToText(Price.SaleProceeds(entry)) .. " (and the deposit back)", 1, 1, 1)
        local profit = profits[entry]
        GameTooltip:AddLine("Profit: " .. ProfitText(profit) .. (flips[entry]
            and ", against the average you paid for it on the auction house before"
            or ". No auction house buy of it recorded, so it counts in full (looted, farmed or made)."),
            0.8, 0.8, 0.8, true)
    else
        GameTooltip:AddLine(string.format("%s: %d came back by mail", Price.LEDGER_KINDS[entry.kind], entry.count),
            1, 1, 1)
    end
    -- A mail's time is worked out from its days left, so it is about right, not exact.
    GameTooltip:AddLine(string.format("%s, %s%s", entry.who or "?", entry.estimated and "about " or "",
        Price.WhenText(entry.time)), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(entry.source == "hl" and "Bought in HouseLedger" or "From the auction house mail",
        0.6, 0.6, 0.6)
    GameTooltip:Show()
end

--- Moves the list by whole rows, through what is already shown. Sends nothing.
-- @param rowsDown rows to move; negative moves up. Clamped to the list.
local function Scroll(rowsDown)
    local moved = math.max(0, math.min(offset + rowsDown, #view - ROWS))
    if moved ~= offset then
        offset = moved
        History.Render()
    end
end

--- Makes a row: when, item, qty, amount, profit and who, with the item's tooltip on hover.
-- @param parent the panel
-- @param y the row's top
-- @param header true for the headings row
-- @return the row
local function BuildRow(parent, y, header)
    local row = CreateFrame(header and "Frame" or "Button", nil, parent)
    row:SetHeight(C.ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, y)
    row:SetPoint("RIGHT", parent, "RIGHT", -16 - C.SCROLL_GUTTER, 0)
    row.cells = {}
    for _, column in ipairs(COLUMNS) do
        local right = column.key == "count" or column.key == "amount" or column.key == "profit"
        row.cells[column.key] = U.Cell(row, header and "GameFontNormalSmall" or "GameFontHighlightSmall",
            right and "RIGHT" or "LEFT")
    end
    if not header then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:SetScript("OnEnter", ShowEntryTooltip)
        row:SetScript("OnLeave", U.HideRowTooltip)
        row.historyRow = true
    end
    return row
end

--- Makes the History tab: what to show (kind, character), sortable headings, the rows and the
-- totals. Reads saved data only; sends nothing.
function History.BuildPanel()
    panel = CreateFrame("Frame", nil, ui.frame)
    panel:SetAllPoints(ui.frame)
    panel:Hide()
    ui.frame.historyPanel, ui.historyPanel = panel, panel

    local kindDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    kindDropdown:SetWidth(150)
    kindDropdown:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, -C.LIST_TOP - 2)
    kindDropdown:SetupMenu(function(_, root)
        for _, choice in ipairs(KIND_CHOICES) do
            root:CreateRadio(choice.label, function(picked)
                return filter.kind == picked
            end, function(picked)
                filter.kind, offset = picked, 0
                History.Render()
            end, choice.key)
        end
    end)
    local whoDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    whoDropdown:SetWidth(170)
    whoDropdown:SetPoint("LEFT", kindDropdown, "RIGHT", 10, 0)
    whoDropdown:SetupMenu(function(_, root)
        local choices = { false } -- false stands for all characters
        for _, name in ipairs(Price.LedgerCharacters(HouseLedgerDB.ledger.entries)) do
            choices[#choices + 1] = name
        end
        for _, choice in ipairs(choices) do
            root:CreateRadio(choice or "All characters", function(picked)
                return (filter.who or false) == picked
            end, function(picked)
                filter.who, offset = picked or nil, 0
                History.Render()
            end, choice)
        end
    end)
    panel.kindDropdown, panel.whoDropdown = kindDropdown, whoDropdown

    local top = -LIST_TOP
    panel.header = BuildRow(panel, top, true)
    panel.headings = {}
    for _, column in ipairs(COLUMNS) do
        local cell = panel.header.cells[column.key]
        local heading = CreateFrame("Button", nil, panel.header)
        heading:SetAllPoints(cell)
        heading.label, heading.labelText = cell, column.label
        cell:SetText(column.label)
        heading:SetScript("OnClick", function()
            -- When sorts newest first by default; a heading clicked again reverses.
            local key = column.key ~= "when" and column.key or nil
            if sort.key == key then
                sort.ascending = not sort.ascending
            else
                sort.key, sort.ascending = key, key == "name" or key == "who"
            end
            offset = 0
            History.Render()
        end)
        panel.headings[column.key] = heading
    end
    panel.rows = {}
    for index = 1, ROWS do
        panel.rows[index] = BuildRow(panel, top - index * C.ROW_HEIGHT)
    end
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        Scroll(-delta * C.WHEEL_STEP)
    end)
    panel.scrollBar = U.ScrollBar(panel, Scroll)
    panel.scrollBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, top - C.ROW_HEIGHT)
    panel.scrollBar:SetHeight(ROWS * C.ROW_HEIGHT)
    panel.empty = U.Cell(panel, "GameFontHighlight", "LEFT")
    panel.empty:SetPoint("TOPLEFT", panel, "TOPLEFT", 22, top - C.ROW_HEIGHT - 8)
    panel.empty:SetPoint("RIGHT", panel, "RIGHT", -22, 0)
    panel.empty:SetWordWrap(true)

    -- The stats block, where Buy has its details: a heading line, then one line per period.
    panel.statLines = {}
    for index = 0, #Price.LEDGER_PERIODS + 1 do
        local y = C.LIST_BOTTOM - 6 - index * C.DETAIL_LINE_HEIGHT
        local line = {}
        for _, column in ipairs(STATS_COLUMNS) do
            local cell = U.Cell(panel, index == 0 and "GameFontNormal" or "GameFontHighlightSmall", column.justify)
            cell:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", column.x, y)
            cell:SetWidth(column.width)
            line[column.key] = cell
        end
        if index == 0 then
            line.label:SetText("Gold")
            for _, column in ipairs(STATS_COLUMNS) do
                if column.label then
                    line[column.key]:SetText(column.label)
                end
            end
            panel.statHeader = line
        else
            panel.statLines[index] = line
        end
    end

    -- Profit per day for 14 days, right of the stats, as tall as the block.
    local chart = CreateFrame("Frame", nil, panel)
    chart:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, C.STATUS_HEIGHT + C.DETAIL_CHART_MARGIN)
    chart:SetHeight(C.DETAIL_CHART_HEIGHT)
    local background = chart:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(chart)
    background:SetColorTexture(0, 0, 0, 0.3)
    chart.barArea = C.DETAIL_CHART_HEIGHT - 18
    chart.topText = U.Cell(chart, "GameFontHighlightSmall", "LEFT")
    chart.topText:SetPoint("TOPLEFT", chart, "TOPLEFT", 3, -2)
    chart.zeroLine = chart:CreateTexture(nil, "BORDER")
    chart.zeroLine:SetHeight(1)
    chart.zeroLine:SetColorTexture(1, 1, 1, 0.25)
    -- 14 days and the projection; the normal range behind them, the trend line over them.
    chart.bars, chart.bands = {}, {}
    local band = Chart.TREND_BAND_COLOR
    for index = 1, CHART_DAYS + 1 do
        chart.bars[index] = chart:CreateTexture(nil, "ARTWORK")
        chart.bars[index]:Hide()
        chart.bands[index] = chart:CreateTexture(nil, "BORDER")
        chart.bands[index]:SetColorTexture(band[1], band[2], band[3], band[4])
        chart.bands[index]:Hide()
    end
    if type(chart.CreateLine) == "function" then
        local color = Chart.TREND_LINE_COLOR
        chart.line = chart:CreateLine(nil, "OVERLAY")
        chart.line:SetThickness(2)
        chart.line:SetColorTexture(color[1], color[2], color[3], color[4])
        chart.line:Hide()
    end
    chart:EnableMouse(true)
    chart:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Profit per day, 14 days", 1, 1, 1)
        local today = self.days and self.days[CHART_DAYS] or 0
        GameTooltip:AddLine("Today: " .. (today < 0 and "-" or "") .. U.CopperToText(math.abs(today)), 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Green: a day's profit. Red: a loss. Gold: today. It follows the Who choice.",
            0.8, 0.8, 0.8, true)
        local fit = self.fit
        if fit then
            GameTooltip:AddLine("White line: which way your profit is going. One odd day can't tilt it.",
                0.8, 0.8, 0.8, true)
            if fit.spread > 0 then
                GameTooltip:AddLine("Shaded band: its normal range.", 0.8, 0.8, 0.8)
            end
            local color = Chart.ESTIMATE_COLOR
            GameTooltip:AddLine("Purple: a projection for tomorrow, " .. (fit.estimate < 0 and "-" or "")
                .. U.CopperToText(Price.RoundCoins(math.abs(fit.estimate), 100)) .. ".", color[1], color[2], color[3])
        else
            GameTooltip:AddLine("The trend line and projection show once " .. Price.CHART_FIT_MIN_POINTS
                .. " of the 14 days have sales.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end)
    chart:SetScript("OnLeave", U.HideRowTooltip)
    panel.chart = chart
end
