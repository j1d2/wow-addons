--[[
Price Check (/pc): saved prices anywhere, with no auction house. Sends nothing.
]]

local _, ns = ...
local C, ui, state, Price, U, Chart, PC = ns.C, ns.ui, ns.state, ns.Price, ns.U, ns.Chart, ns.PC
local Favorites = ns.Favorites

-- Price Check layout: column headings under the search box, the rows, then the details and the
-- chart.
PC.WIDTH = 400
-- A details line's price ends this far from the right edge.
local DETAIL_RIGHT = 16
PC.HEADER_HEIGHT = 18
PC.ROWS = 12
PC.LIST_TOP = 64
-- How many matches Price Check lists; the status line still counts them all.
PC.MATCH_LIMIT = 100
-- The sortable headings, left to right.
PC.SORT_KEYS = { "name", "price", "trend" }

PC.HEIGHT = 500 + PC.HEADER_HEIGHT
PC.ROWS_TOP = PC.LIST_TOP + PC.HEADER_HEIGHT
PC.DETAIL_TOP = PC.ROWS_TOP + PC.ROWS * C.ROW_HEIGHT + 8

--- The value a Price Check row sorts by.
-- @param entry a match from FindByName, with its saved prices in entry.info
-- @param key "name", "price" or "trend"
-- @return the value; nil sorts last
function PC.Value(entry, key)
    if key == "name" then
        return entry.name:lower()
    end
    local info = entry.info
    if key == "price" then
        return info and info.unit
    end
    return info and info.stats and info.stats.trendPct
end

--- Writes Price Check's headings, with an arrow on the sorted one.
function PC.RefreshHeader()
    local sort = ui.priceCheck.sort
    for key, text in pairs(ui.priceCheck.headerTexts) do
        local label = C.HEADER_LABELS[key]
        if sort.key == key then
            label = label .. " |A:" .. (sort.ascending and "NPE_ArrowUp" or "NPE_ArrowDown") .. ":10:10|a"
        end
        text:SetText(label)
    end
end

--- Draws Price Check's rows from the scroll position, and the status line.
function PC.Render()
    local list = ui.priceCheck.found
    U.SetScrollBar(ui.priceCheck.scrollBar, ui.priceCheck.offset, PC.ROWS, #list)
    for index, row in ipairs(ui.priceCheck.rows) do
        local entry = list[ui.priceCheck.offset + index]
        row.entry = entry
        if entry then
            local info = entry.info
            -- Blizzard's star from the saved copy: Price Check works away from the house.
            row.nameText:SetText(Favorites.IsSaved(entry.itemID) and (Favorites.STAR_MARKUP .. " " .. entry.name)
                or entry.name)
            local r, g, b = 1, 1, 1
            if Price.IsQuality(entry.quality) and C_Item and type(C_Item.GetItemQualityColor) == "function" then
                r, g, b = C_Item.GetItemQualityColor(entry.quality)
            end
            row.nameText:SetTextColor(r, g, b)
            local icon = C_Item and type(C_Item.GetItemIconByID) == "function" and C_Item.GetItemIconByID(entry.itemID)
            row.icon:SetTexture(icon or C.QUESTION_MARK_ICON)
            row.priceText:SetText(info and U.CopperToText(info.unit) or "-")
            local stats = info and info.stats
            local mark = Price.TrendText(stats, "buyer")
            if mark == "" then
                mark = Price.SteadyText(stats)
            end
            if stats and stats.deal then
                mark = mark .. " " .. Price.DEAL_ICON
            end
            row.trendText:SetText(mark)
            U.MarkRow(row, entry.itemID == ui.priceCheck.picked)
            row:Show()
        else
            row:Hide()
        end
    end
    local text = strtrim(ui.priceCheck.searchBox:GetText() or "")
    local total = ui.priceCheck.total
    if strlenutf8(text) < C.MIN_SEARCH_LENGTH then
        ui.priceCheck.status:SetText("Type 2 letters of an item's name.")
    elseif U.PlayerHouse() == nil then
        ui.priceCheck.status:SetText("No prices saved yet. Scan once at the auction house.")
    elseif total == 0 then
        ui.priceCheck.status:SetText("No saved item matches. Names fill in from your scans.")
    elseif total <= PC.ROWS then
        ui.priceCheck.status:SetText(total == 1 and "1 item matches." or string.format("%d items match.", total))
    else
        local last = math.min(ui.priceCheck.offset + PC.ROWS, #list)
        local line = string.format("%d-%d of %d items. Scroll for more.", ui.priceCheck.offset + 1, last, total)
        if total > #list then
            line = string.format("%d-%d of %d items. Type more to narrow them.", ui.priceCheck.offset + 1, last, total)
        end
        ui.priceCheck.status:SetText(line)
    end
end

--- Fills Price Check's list from what the search box holds, from saved data only, in the
-- chosen sort, and goes back to the top.
function PC.Refresh()
    local text = strtrim(ui.priceCheck.searchBox:GetText() or "")
    local found, total = Price.FindByName(U.PlayerHouse(), text, PC.MATCH_LIMIT)
    for _, entry in ipairs(found) do
        entry.info = Price.Lookup(HouseLedgerDB, entry.itemID, U.PlayerHouseKey())
    end
    local sort = ui.priceCheck.sort
    if sort.key then
        found = Price.SortList(found, function(entry)
            return PC.Value(entry, sort.key)
        end, sort.ascending)
    end
    ui.priceCheck.found, ui.priceCheck.total, ui.priceCheck.offset = found, total, 0
    PC.Render()
end

--- Mouse wheel over Price Check: moves through the matches already found. Sends nothing.
-- @param rowsDown rows to move; negative moves up. Clamped to the list.
function PC.Scroll(rowsDown)
    local maxOffset = math.max(0, #ui.priceCheck.found - PC.ROWS)
    local offset = math.min(maxOffset, math.max(0, ui.priceCheck.offset + rowsDown))
    if offset ~= ui.priceCheck.offset then
        ui.priceCheck.offset = offset
        PC.Render()
    end
end

--- A Price Check heading click: sorts the matches by it, or reverses the sort. Sends nothing.
-- @param key "name", "price" or "trend"
function PC.Sort(key)
    local sort = ui.priceCheck.sort
    if sort.key == key then
        sort.ascending = not sort.ascending
    else
        sort.key, sort.ascending = key, C.SORT_FIRST_ASCENDING[key]
    end
    PC.RefreshHeader()
    PC.Refresh()
end

--- Follows the game's item link insert (a shift-click on a bag item or a chat link): while
-- Price Check is open and no chat box is taking the link, looks the item up by its name.
-- Runs after the game's own code (hooksecurefunc) and sends nothing.
-- @param link the link the game inserted
function PC.FollowLink(link)
    if not (ui.priceCheck and ui.priceCheck:IsShown()) or type(link) ~= "string" then
        return
    end
    if not link:find("|Hitem:", 1, true) then
        return
    end
    local chat = type(ChatFrameUtil) == "table" and type(ChatFrameUtil.GetActiveWindow) == "function"
        and ChatFrameUtil.GetActiveWindow()
    if chat and not ui.priceCheck.searchBox:HasFocus() then
        return
    end
    local name = link:match("|h%[(.-)%]|h")
    if name and name ~= "" then
        ui.priceCheck.searchBox:SetText(name)
        ui.priceCheck.searchBox:ClearFocus()
        PC.Refresh()
    end
end

--- A Price Check row click: its saved day lines and chart under the list. Saved data only.
-- @param row the clicked row
function PC.ShowDetails(row)
    local entry = row.entry
    if entry == nil then
        return
    end
    ui.priceCheck.picked = entry.itemID
    -- An item looked at is a search worth finding again, here and on the Buy tab.
    U.RememberSearch(entry.name)
    for _, shown in ipairs(ui.priceCheck.rows) do
        U.MarkRow(shown, shown.entry ~= nil and shown.entry.itemID == entry.itemID)
    end
    local info = Price.Lookup(HouseLedgerDB, entry.itemID, U.PlayerHouseKey())
    local stats = info and info.stats
    ui.priceCheck.detailTitle:SetText(stats and (entry.name .. ", " .. Price.CountText(stats)) or entry.name)
    PC.ApplyLayout()
    U.ShowWindowLines(ui.priceCheck.detailLines, stats, PC.WIDTH - C.DETAIL_VALUE_LEFT - DETAIL_RIGHT)
    Chart.Show(ui.priceCheck.chart, info)
end

--- Shows the details lines in use (the windows and std dev: five, or six with the 30-day line when
-- 30 or more days are kept) and puts the chart under the last one. There is room below for six.
function PC.ApplyLayout()
    local lines = Price.WindowCount() + 1
    ui.priceCheck.detailLines = {}
    for index, line in ipairs(ui.priceCheck.allDetailLines) do
        local used = index <= lines
        line.left:SetShown(used)
        line.right:SetShown(used)
        if used then
            ui.priceCheck.detailLines[index] = line
        end
    end
    ui.priceCheck.chart:ClearAllPoints()
    ui.priceCheck.chart:SetPoint("TOPLEFT", ui.priceCheck, "TOPLEFT", 20,
        -PC.DETAIL_TOP - (lines + 1) * C.DETAIL_LINE_HEIGHT - 4)
end

--- Opens or closes Price Check. With a name, opens it and searches for that name.
-- @param name optional item name to search for
function PC.Toggle(name)
    if name and name ~= "" then
        ui.priceCheck.searchBox:SetText(name)
        PC.Refresh()
        ui.priceCheck:Show()
        return
    end
    if ui.priceCheck:IsShown() then
        ui.priceCheck:Hide()
    else
        PC.Refresh()
        ui.priceCheck:Show()
    end
end

-- The Price Check button: one frame of HouseLedger's own on the screen, not a child of Blizzard's
-- bag windows, so it also shows with a bag addon that replaces them (Bagnon). It can be dragged
-- anywhere (HouseLedgerDB.buttonSpot); until then, or after a right-click, it sits where the
-- old one did, over the right of the open bag window. It is never anchored to the bag window: a
-- frame anchored to a protected frame becomes protected too, and could not show in combat.
local BUTTON_RIGHT_INSET = 84 -- left of Unmaker's button, which sits at the bag window's right edge

--- The bag window that is open, the combined one first, or nil.
-- @return the frame, or nil
local function OpenBagFrame()
    for _, bagFrame in ipairs({ _G.ContainerFrameCombinedBags, _G.ContainerFrame1 }) do
        if type(bagFrame) == "table" and bagFrame:IsShown() then
            return bagFrame
        end
    end
end

--- Puts the button at its saved spot, or over the right of the open bag window (its corner copied
-- in UIParent's units, never anchored to it), or near the bottom right of the screen.
local function PlaceButton()
    local button = ui.priceCheck.button
    local spot = HouseLedgerDB.buttonSpot
    button:ClearAllPoints()
    if spot then
        button:SetPoint("CENTER", UIParent, "BOTTOMLEFT", spot.x, spot.y)
        return
    end
    local bagFrame = OpenBagFrame()
    local right, top = bagFrame and bagFrame:GetRight(), bagFrame and bagFrame:GetTop()
    if right and top then
        local scale = (bagFrame:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
        button:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", right * scale - BUTTON_RIGHT_INSET, top * scale + 2)
    else
        button:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -BUTTON_RIGHT_INSET - 20, 320)
    end
end

--- Shows or hides the Price Check button, as Settings says: off, always, or only while a bag
-- window is open.
function PC.UpdateButton()
    local settings = HouseLedgerDB.settings
    local button = ui.priceCheck.button
    if settings.priceCheckButton and (not settings.priceCheckWithBags or OpenBagFrame() ~= nil) then
        PlaceButton()
        button:Show()
    else
        button:Hide()
    end
end

--- After a bag window opens or closes. Blizzard places it after showing it, so the button
-- follows a frame later.
local function OnBagsChanged()
    C_Timer.After(0, PC.UpdateButton)
end

--- The button's hover text.
-- @param button the button
local function ShowButtonTooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    GameTooltip:AddLine("Price Check")
    GameTooltip:AddLine("Click to open it. Drag to move this button; right-click puts it back over your bags.",
        1, 1, 1, true)
    GameTooltip:Show()
end

--- Makes the Price Check button, once, and follows the bag windows' showing and hiding
-- (HookScript only listens; nothing is changed on Blizzard's frames).
function PC.MakeButton()
    local button = CreateFrame("Button", "HouseLedgerPriceCheckButton", UIParent, "UIPanelButtonTemplate")
    button:SetSize(90, 20)
    button:SetText("Price Check")
    button:SetFrameStrata("MEDIUM")
    button:SetMovable(true)
    button:SetClampedToScreen(true)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            HouseLedgerDB.buttonSpot = nil
            PC.UpdateButton()
        else
            PC.Toggle()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    button:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- HouseLedger keeps the spot, so the game's layout file doesn't move it too.
        self:SetUserPlaced(false)
        local x, y = self:GetCenter()
        if x and y then
            HouseLedgerDB.buttonSpot = { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
        end
        PC.UpdateButton()
    end)
    button:SetScript("OnEnter", ShowButtonTooltip)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    button:Hide()
    ui.priceCheck.button = button
    for _, bagFrame in ipairs({ _G.ContainerFrameCombinedBags, _G.ContainerFrame1 }) do
        if type(bagFrame) == "table" and type(bagFrame.HookScript) == "function" then
            bagFrame:HookScript("OnShow", OnBagsChanged)
            bagFrame:HookScript("OnHide", OnBagsChanged)
        end
    end
    PC.UpdateButton()
end

--- Makes the Price Check window: a search box over saved item names, a list with the last price
-- and trend, and the clicked item's day lines and price chart. It works anywhere, with no
-- auction house open, and never sends anything. Escape closes it.
function PC.Build()
    ui.priceCheck = CreateFrame("Frame", "HouseLedgerPriceCheck", UIParent, "ButtonFrameTemplate")
    ui.priceCheck:SetSize(PC.WIDTH, PC.HEIGHT)
    ui.priceCheck:SetPoint("CENTER")
    ui.priceCheck:SetClampedToScreen(true)
    ui.priceCheck:SetToplevel(true)
    if type(ui.priceCheck.SetTitle) == "function" then
        ui.priceCheck:SetTitle("Price Check")
    end
    if type(ui.priceCheck.SetPortraitToAsset) == "function" then
        ui.priceCheck:SetPortraitToAsset(C.PORTRAIT_ICON)
    end
    ui.priceCheck:SetMovable(true)
    ui.priceCheck:EnableMouse(true)
    ui.priceCheck:RegisterForDrag("LeftButton")
    ui.priceCheck:SetScript("OnDragStart", function(self) self:StartMoving() end)
    ui.priceCheck:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    ui.priceCheck:Hide()
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "HouseLedgerPriceCheck")
    end

    local box = CreateFrame("EditBox", nil, ui.priceCheck, "InputBoxTemplate")
    box:SetHeight(20)
    box:SetPoint("LEFT", ui.priceCheck, "TOPLEFT", 72, -41)
    box:SetPoint("RIGHT", ui.priceCheck, "TOPRIGHT", -16, -41)
    box:SetAutoFocus(false)
    box:SetScript("OnTextChanged", function(_, userInput)
        if userInput then
            PC.Refresh()
        end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    ui.priceCheck.searchBox = box
    -- The recent searches the Buy tab uses too. Enter, or a click on one, shows its matches and
    -- remembers it; saved data only, nothing is sent.
    ui.priceCheck.recentList = U.AttachRecent(box, ui.priceCheck, function()
        PC.Refresh()
        local text = strtrim(box:GetText() or "")
        if strlenutf8(text) >= C.MIN_SEARCH_LENGTH then
            U.RememberSearch(text)
        end
    end).frame

    -- Headings over the rows' columns; each is a button that sorts the matches.
    local headerRow = CreateFrame("Frame", nil, ui.priceCheck)
    headerRow:SetHeight(PC.HEADER_HEIGHT)
    headerRow:SetPoint("TOPLEFT", ui.priceCheck, "TOPLEFT", 12, -PC.LIST_TOP)
    headerRow:SetPoint("RIGHT", ui.priceCheck, "RIGHT", -12 - C.SCROLL_GUTTER, 0)
    local trendHeading = U.Cell(headerRow, "GameFontNormalSmall", "RIGHT")
    trendHeading:SetPoint("RIGHT", headerRow, "RIGHT", -4, 0)
    trendHeading:SetWidth(70)
    local priceHeading = U.Cell(headerRow, "GameFontNormalSmall", "RIGHT")
    priceHeading:SetPoint("RIGHT", trendHeading, "LEFT", -6, 0)
    priceHeading:SetWidth(90)
    local nameHeading = U.Cell(headerRow, "GameFontNormalSmall", "LEFT")
    nameHeading:SetPoint("LEFT", headerRow, "LEFT", 4 + C.ICON_SIZE + 6, 0)
    nameHeading:SetPoint("RIGHT", priceHeading, "LEFT", -6, 0)
    ui.priceCheck.headerTexts = { name = nameHeading, price = priceHeading, trend = trendHeading }
    ui.priceCheck.sortButtons = {}
    for _, key in ipairs(PC.SORT_KEYS) do
        local text = ui.priceCheck.headerTexts[key]
        local button = CreateFrame("Button", nil, headerRow)
        button:SetPoint("TOPLEFT", text, "TOPLEFT", -2, 4)
        button:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", 2, -4)
        button:SetScript("OnClick", function()
            PC.Sort(key)
        end)
        ui.priceCheck.sortButtons[key] = button
    end
    ui.priceCheck.sort = {}
    ui.priceCheck.found, ui.priceCheck.total, ui.priceCheck.offset = {}, 0, 0
    PC.RefreshHeader()
    ui.priceCheck:EnableMouseWheel(true)
    ui.priceCheck:SetScript("OnMouseWheel", function(_, delta)
        PC.Scroll(-delta * C.WHEEL_STEP)
    end)
    ui.priceCheck.scrollBar = U.ScrollBar(ui.priceCheck, PC.Scroll)
    ui.priceCheck.scrollBar:SetPoint("TOPRIGHT", ui.priceCheck, "TOPRIGHT", -14, -PC.ROWS_TOP)
    ui.priceCheck.scrollBar:SetHeight(PC.ROWS * C.ROW_HEIGHT)
    if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.InsertLink) == "function" then
        hooksecurefunc(ChatFrameUtil, "InsertLink", PC.FollowLink)
    end

    ui.priceCheck.rows = {}
    for index = 1, PC.ROWS do
        local row = CreateFrame("Button", nil, ui.priceCheck)
        row:SetHeight(C.ROW_HEIGHT)
        row:SetPoint("TOPLEFT", ui.priceCheck, "TOPLEFT", 12, -PC.ROWS_TOP - (index - 1) * C.ROW_HEIGHT)
        row:SetPoint("RIGHT", ui.priceCheck, "RIGHT", -12 - C.SCROLL_GUTTER, 0)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        U.AddSelection(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(C.ICON_SIZE, C.ICON_SIZE)
        row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.trendText = U.Cell(row, "GameFontHighlightSmall", "RIGHT")
        row.trendText:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.trendText:SetWidth(70)
        row.priceText = U.Cell(row, "GameFontHighlightSmall", "RIGHT")
        row.priceText:SetPoint("RIGHT", row.trendText, "LEFT", -6, 0)
        row.priceText:SetWidth(90)
        row.nameText = U.Cell(row, "GameFontHighlightSmall", "LEFT")
        row.nameText:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.nameText:SetPoint("RIGHT", row.priceText, "LEFT", -6, 0)
        row:SetScript("OnClick", PC.ShowDetails)
        row:SetScript("OnEnter", function(self)
            if self.entry and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetItemByID(self.entry.itemID)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        row:Hide()
        ui.priceCheck.rows[index] = row
    end

    ui.priceCheck.detailTitle = U.Cell(ui.priceCheck, "GameFontNormal", "LEFT")
    ui.priceCheck.detailTitle:SetPoint("TOPLEFT", ui.priceCheck, "TOPLEFT", 16, -PC.DETAIL_TOP)
    ui.priceCheck.detailTitle:SetPoint("RIGHT", ui.priceCheck, "RIGHT", -16, 0)
    ui.priceCheck.allDetailLines = {}
    for index = 1, C.DETAIL_LINES_MAX do
        local y = -PC.DETAIL_TOP - index * C.DETAIL_LINE_HEIGHT
        local left = U.Cell(ui.priceCheck, "GameFontHighlightSmall", "LEFT")
        left:SetPoint("TOPLEFT", ui.priceCheck, "TOPLEFT", 24, y)
        left:SetWidth(150)
        local right = U.Cell(ui.priceCheck, "GameFontHighlightSmall", "LEFT")
        right:SetPoint("TOPLEFT", ui.priceCheck, "TOPLEFT", C.DETAIL_VALUE_LEFT, y)
        right:SetPoint("RIGHT", ui.priceCheck, "RIGHT", -DETAIL_RIGHT, 0)
        ui.priceCheck.allDetailLines[index] = { left = left, right = right }
    end
    ui.priceCheck.chart = Chart.Build(ui.priceCheck, PC.WIDTH - 40, 64)
    PC.ApplyLayout()

    ui.priceCheck.status = U.Cell(ui.priceCheck, "GameFontHighlightSmall", "LEFT")
    ui.priceCheck.status:SetPoint("BOTTOMLEFT", ui.priceCheck, "BOTTOMLEFT", 14, 8)
    ui.priceCheck.status:SetPoint("RIGHT", ui.priceCheck, "RIGHT", -14, 0)

    PC.MakeButton()
end

-- /pc and /pricecheck open Price Check; a name after it searches for that name.
SLASH_HOUSELEDGERPC1 = "/pricecheck"
SLASH_HOUSELEDGERPC2 = "/pc"

SlashCmdList.HOUSELEDGERPC = function(message)
    if ui.priceCheck then
        PC.Toggle(strtrim(message or ""))
    end
end
