--[[
The HouseLedger window beside Blizzard's auction house: the frame, its tabs, where it sits,
and following Blizzard's window through hooksecurefunc (never calling its methods).
]]

local _, ns = ...
local C, ui, state, U, Chart, Scan, Tooltip, Buy, Sell, Purchase, Post, PC, History, Auctions, Settings, Window =
    ns.C, ns.ui, ns.state, ns.U, ns.Chart, ns.Scan, ns.Tooltip, ns.Buy, ns.Sell, ns.Purchase, ns.Post, ns.PC,
    ns.History, ns.Auctions, ns.Settings, ns.Window
local Favorites = ns.Favorites
local Price = ns.Price

local SELL_TAB = 3
-- History and Settings are ours alone, like Market.
local HISTORY_TAB = 5
local SETTINGS_TAB = 6
-- The player's own auctions, right after Sell (like Blizzard's own tab order). The order pairs
-- related tabs: Buy and Market, Sell and Auctions, then History and Settings.
local AUCTIONS_TAB = 4

-- Blizzard's auction window is followed through hooksecurefunc, set once.
local houseHooked = false

-- Our tabs are secure click buttons pointed at Blizzard's tabs, set once.
local tabsLinked = false

-- Our Auctions tab presses Blizzard's (set by LinkTabs), and whether Blizzard's window showed its
-- Auctions tab just before a click on ours (read in PreClick).
local auctionsLinked, blizzardOnAuctions = false, false

--- Whether Blizzard's window shows its Auctions tab now. Reads only.
-- @return true when it does
local function BlizzardShowsAuctions()
    local house, modes = AuctionHouseFrame, AuctionHouseFrameDisplayMode
    if house == nil or modes == nil or type(house.GetDisplayMode) ~= "function" then
        return false
    end
    return house:GetDisplayMode() == modes.Auctions
end

--- Shows one of the six tabs (Buy, Market, Sell, Auctions, History or Settings).
-- @param id BUY_TAB, SELL_TAB or MARKET_TAB
local function SelectTab(id)
    if id ~= state.currentTab then
        -- Another tab leaves an item's listings and drops a price the house quoted.
        Purchase.Close()
        Post.Close()
        Buy.HideRecent()
    end
    state.currentTab = id
    -- The tab buttons are protected; in combat they are marked afterwards.
    -- The panels switch right away unless the game counts them as
    -- protected too; then OnCombatEnded switches them.
    if U.InCombat() then
        state.afterCombat = true
    else
        PanelTemplates_SetTab(ui.frame, id)
    end
    if U.Locked(ui.buyPanel) or U.Locked(ui.sellPanel) then
        return
    end
    -- One panel shows: Settings, History, Sell, or Buy (which Market shares).
    local shown = id == SETTINGS_TAB and ui.settingsPanel or id == HISTORY_TAB and ui.historyPanel
        or id == AUCTIONS_TAB and ui.auctionsPanel or id == SELL_TAB and ui.sellPanel or ui.buyPanel
    for _, panel in ipairs({ ui.buyPanel, ui.sellPanel, ui.historyPanel, ui.auctionsPanel, ui.settingsPanel }) do
        if panel ~= shown then
            panel:Hide()
        end
    end
    shown:Show()
    -- The dark box ends above the details block (on History, its stats block). Auctions and Settings
    -- have none, so it reaches down to the totals there (on Settings, that space would be empty).
    local inset = ui.frame.Inset
    if type(inset) == "table" then
        local tall = shown == ui.auctionsPanel or shown == ui.settingsPanel
        local bottom = shown == ui.buyPanel and state.buyListBottom or C.LIST_BOTTOM
        inset:SetPoint("BOTTOMRIGHT", ui.frame, "BOTTOMRIGHT", -6, tall and History.INSET_BOTTOM or bottom)
    end
    if shown == ui.historyPanel then
        History.Render()
    elseif shown == ui.auctionsPanel then
        Auctions.Render()
    elseif shown == ui.buyPanel then
        if (id == C.MARKET_TAB) ~= (ui.buyPanel.marketMode == true) then
            Buy.SetMarketMode(id == C.MARKET_TAB)
        end
    end
end

--- Lays out Buy and Market for the history kept: with the 30-day line (30 or 60 days kept) the
-- details block is one line taller and the list one row shorter, as the window's height follows
-- Blizzard's. Runs when the window is built and when the history length changes. Sell and History
-- keep their own layout.
function Window.ApplyBuyLayout()
    local lines = Price.WindowCount() + 1 -- the windows, then std dev
    local detailHeight = (lines + 1) * C.DETAIL_LINE_HEIGHT + 10
    state.buyListBottom = C.STATUS_HEIGHT + detailHeight
    state.buyChartHeight = detailHeight - 2 * C.DETAIL_CHART_MARGIN
    state.visibleRows = math.min(C.VISIBLE_ROWS, math.floor((C.HOUSE_HEIGHT - C.LIST_TOP - C.FILTER_HEIGHT
        - state.buyListBottom - C.HEADER_HEIGHT) / C.ROW_HEIGHT))
    local panel = ui.buyPanel
    if panel == nil or panel.list == nil then
        return
    end
    panel.list:SetPoint("BOTTOMRIGHT", ui.frame, "BOTTOMRIGHT", -10 - C.SCROLL_GUTTER, state.buyListBottom + 2)
    for index = state.visibleRows + 1, #ui.rows do
        ui.rows[index]:Hide()
    end
    panel.detailTitle:ClearAllPoints()
    panel.detailTitle:SetPoint("TOPLEFT", ui.frame, "BOTTOMLEFT", 16, state.buyListBottom - 6)
    panel.detailTitle:SetPoint("RIGHT", ui.frame, "RIGHT", -16, 0)
    panel.detailLines = {}
    for index, line in ipairs(panel.allDetailLines) do
        local y = state.buyListBottom - 6 - index * C.DETAIL_LINE_HEIGHT
        line.left:ClearAllPoints()
        line.left:SetPoint("TOPLEFT", ui.frame, "BOTTOMLEFT", 24, y)
        line.right:ClearAllPoints()
        line.right:SetPoint("TOPLEFT", ui.frame, "BOTTOMLEFT", C.DETAIL_VALUE_LEFT, y)
        line.right:SetPoint("RIGHT", ui.frame, "RIGHT", -16, 0)
        local used = index <= lines
        line.left:SetShown(used)
        line.right:SetShown(used)
        if used then
            panel.detailLines[index] = line
        end
    end
    local inset = ui.frame.Inset
    if type(inset) == "table" and panel:IsShown() then
        inset:SetPoint("BOTTOMRIGHT", ui.frame, "BOTTOMRIGHT", -6, state.buyListBottom)
    end
end

--- The deals line's click: Market's Deals view, from saved data (it sends nothing).
function Window.ShowDeals()
    SelectTab(C.MARKET_TAB)
    Buy.SetMarketView(1)
end

--- One of the Buy and Sell tabs under the window, like the auction house's own.
-- One tab: Blizzard's tab look, and the game's secure click button.
-- Once linked (LinkTabs), a click makes the game itself press
-- Blizzard's matching tab; addon code never calls Blizzard's window.
-- Its OnClick stays the secure one; our panel switch runs after it.
-- @param id BUY_TAB, SELL_TAB or AUCTIONS_TAB
-- @param label the tab's text
-- @return the tab button
local function BuildTab(id, label)
    local tab = CreateFrame("Button", "HouseLedgerFrameTab" .. id, ui.frame,
        "PanelTabButtonTemplate,SecureActionButtonTemplate")
    tab:SetID(id)
    tab:SetText(label)
    tab:SetAttribute("type", "click")
    -- Act on mouse release, like a normal button click.
    tab:SetAttribute("useOnKeyDown", false)
    tab:SetScript("PostClick", function()
        SelectTab(id)
    end)
    return tab
end

--- Makes the Buy, Sell, Market, History, Settings and Auctions tabs and shows the Buy tab.
-- Buy, Sell and Auctions are linked to Blizzard's matching tabs; Market, History and Settings are
-- plain tabs that press nothing there.
local function BuildTabs()
    local buyTab = BuildTab(C.BUY_TAB, "Buy")
    buyTab:SetPoint("TOPLEFT", ui.frame, "BOTTOMLEFT", 12, 2)
    local sellTab = BuildTab(SELL_TAB, "Sell")
    local auctionsTab = BuildTab(AUCTIONS_TAB, "Auctions")
    -- One click, one ask. Linked, the click opens Blizzard's Auctions tab, whose list asks the house
    -- itself as it opens; HouseLedger asks only when that list was already open (it asks nothing
    -- then) or the tab isn't linked.
    auctionsTab:SetScript("PreClick", function()
        blizzardOnAuctions = BlizzardShowsAuctions()
    end)
    auctionsTab:SetScript("PostClick", function()
        SelectTab(AUCTIONS_TAB)
        if not auctionsLinked or blizzardOnAuctions then
            Auctions.Ask()
        end
    end)
    --- One of our own tabs: plain, not linked to Blizzard's window.
    -- @param id the tab's id
    -- @param label the tab's text
    -- @return the tab button
    local function PlainTab(id, label)
        local tab = CreateFrame("Button", "HouseLedgerFrameTab" .. id, ui.frame, "PanelTabButtonTemplate")
        tab:SetID(id)
        tab:SetText(label)
        tab:SetScript("OnClick", function()
            SelectTab(id)
        end)
        return tab
    end
    local marketTab = PlainTab(C.MARKET_TAB, "Market")
    local historyTab = PlainTab(HISTORY_TAB, "History")
    local settingsTab = PlainTab(SETTINGS_TAB, "Settings")
    -- In id order: PanelTemplates marks the tab whose place in this list is the selected id.
    ui.frame.Tabs = { buyTab, marketTab, sellTab, auctionsTab, historyTab, settingsTab }
    if type(PanelTemplates_TabResize) == "function" then
        for _, tab in ipairs(ui.frame.Tabs) do
            PanelTemplates_TabResize(tab, 0)
        end
    end
    -- Also anchors each tab to the right of the one before.
    PanelTemplates_SetNumTabs(ui.frame, #ui.frame.Tabs)
    SelectTab(C.BUY_TAB)
end

--- Makes the HouseLedger window, hidden until the auction house opens.
-- Its OnUpdate times out a scan that got no answer and refreshes the idle
-- scan line once a second.
function Window.Build()
    -- Blizzard's panel template: the same frame, title bar, close button
    -- and solid background as the auction house beside it.
    ui.frame = CreateFrame("Frame", "HouseLedgerFrame", UIParent, "ButtonFrameTemplate")
    ui.frame:SetSize(C.FRAME_WIDTH_MIN, C.HOUSE_HEIGHT)
    -- Fallback spot. PlaceFrame moves it beside the auction house.
    ui.frame:SetPoint("CENTER")
    -- On a narrow screen the spot beside the house runs off the edge;
    -- the clamp slides it back on screen.
    ui.frame:SetClampedToScreen(true)
    -- Blizzard's auction house and bags are toplevel too, on the same
    -- layer, so a click on any of them brings that one to the front.
    ui.frame:SetToplevel(true)
    -- A drag lasts until the house closes. PlaceFrame sets the spot on
    -- every open, so the game's saved-position cache is not used.
    ui.frame:SetDontSavePosition(true)
    if type(ui.frame.SetTitle) == "function" then
        ui.frame:SetTitle("HouseLedger")
    end
    if type(ui.frame.SetPortraitToAsset) == "function" then
        ui.frame:SetPortraitToAsset(C.PORTRAIT_ICON)
    end
    ui.frame:SetMovable(true)
    ui.frame:EnableMouse(true)
    ui.frame:RegisterForDrag("LeftButton")
    ui.frame:SetScript("OnDragStart", function(self)
        -- The window is protected; the game blocks moving it in combat.
        if not U.InCombat() then
            self:StartMoving()
        end
    end)
    ui.frame:SetScript("OnDragStop", function(self)
        if U.InCombat() then
            -- OnCombatEnded stops the move and puts the window back.
            state.afterCombat = true
        else
            self:StopMovingOrSizing()
        end
    end)
    ui.frame:Hide()

    ui.scanButton = CreateFrame("Button", nil, ui.frame, "UIPanelButtonTemplate")
    ui.scanButton:SetSize(80, 22)
    ui.scanButton:SetPoint("TOPRIGHT", -10, -30)
    ui.scanButton:SetText("Scan")
    ui.scanButton:SetScript("OnClick", Scan.Start)

    ui.buyPanel = CreateFrame("Frame", nil, ui.frame)
    ui.buyPanel:SetAllPoints(ui.frame)
    ui.frame.buyPanel = ui.buyPanel

    local button = CreateFrame("Button", nil, ui.buyPanel, "UIPanelButtonTemplate")
    button:SetSize(90, 22)
    button:SetPoint("RIGHT", ui.scanButton, "LEFT", -8, 0)
    button:SetText("Search")
    button:SetScript("OnClick", Buy.SendSearch)
    ui.buyPanel.searchButton = button

    local clear = CreateFrame("Button", nil, ui.buyPanel, "UIPanelButtonTemplate")
    clear:SetSize(70, 22)
    clear:SetPoint("RIGHT", button, "LEFT", -6, 0)
    clear:SetText("Clear")
    clear:SetScript("OnClick", Buy.ClearSearch)

    -- Left of 70 clears the round portrait in the corner.
    local favorites = Favorites.BuildSearchButton(ui.buyPanel)
    favorites:SetPoint("LEFT", ui.frame, "TOPLEFT", 72, -41)
    ui.buyPanel.favoritesButton = favorites

    ui.searchBox = CreateFrame("EditBox", nil, ui.buyPanel, "InputBoxTemplate")
    ui.searchBox:SetHeight(20)
    -- InputBoxTemplate's left border sits 5 left of the box.
    ui.searchBox:SetPoint("LEFT", favorites, "RIGHT", 10, 0)
    ui.searchBox:SetPoint("RIGHT", clear, "LEFT", -10, 0)
    ui.searchBox:SetAutoFocus(false)
    ui.buyPanel.searchControls = { ui.searchBox, clear, button, favorites }
    -- Enter searches; the recent-searches list under the box adds its keys (Buy.BuildRecent).
    Buy.BuildRecent()

    -- The Market tab's view dropdown, in the search box's place: [Deals v] at last scan (12 min ago).
    -- The same Blizzard dropdown as the quality filter.
    local marketDropdown = CreateFrame("DropdownButton", nil, ui.buyPanel, "WowStyle1DropdownTemplate")
    marketDropdown:SetWidth(150)
    marketDropdown:SetPoint("LEFT", ui.frame, "TOPLEFT", 72, -41)
    marketDropdown:SetupMenu(function(_, root)
        for index, view in ipairs(C.MARKET_VIEWS) do
            root:CreateRadio(view.title, function(picked)
                return state.marketView == picked
            end, function(picked)
                Buy.SetMarketView(picked)
            end, index)
        end
    end)
    local marketLabel = U.Cell(ui.buyPanel, "GameFontNormal", "LEFT")
    marketLabel:SetPoint("LEFT", marketDropdown, "RIGHT", 10, 0)
    marketLabel:SetPoint("RIGHT", ui.scanButton, "LEFT", -8, 0)
    ui.buyPanel.marketDropdown, ui.buyPanel.marketLabel = marketDropdown, marketLabel
    ui.buyPanel.marketControls = { marketDropdown, marketLabel }
    for _, control in ipairs(ui.buyPanel.marketControls) do
        control:Hide()
    end

    local inset = ui.frame.Inset
    if type(inset) == "table" then
        inset:ClearAllPoints()
        inset:SetPoint("TOPLEFT", ui.frame, "TOPLEFT", 4, -C.LIST_TOP)
        inset:SetPoint("BOTTOMRIGHT", ui.frame, "BOTTOMRIGHT", -6, C.LIST_BOTTOM)
    end

    local list = CreateFrame("Frame", nil, ui.buyPanel)
    list:SetPoint("TOPLEFT", ui.frame, "TOPLEFT", 8, -C.LIST_TOP - 2 - C.FILTER_HEIGHT)
    list:SetPoint("BOTTOMRIGHT", ui.frame, "BOTTOMRIGHT", -10 - C.SCROLL_GUTTER, C.LIST_BOTTOM + 2)
    ui.buyPanel.list = list
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        Buy.Scroll(-delta * C.WHEEL_STEP)
    end)
    -- Search results, Market and an item's listings share the rows, so they share one bar.
    ui.buyPanel.scrollBar = U.ScrollBar(ui.buyPanel, function(rowsDown)
        Buy.Scroll(rowsDown)
    end)
    ui.buyPanel.scrollBar:SetPoint("TOPLEFT", list, "TOPRIGHT", 4, -C.HEADER_HEIGHT)
    ui.buyPanel.scrollBar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 4, 0)
    Buy.BuildHeader(list)
    ui.buyPanel.priceHeading = ui.header.priceText
    ui.buyPanel.headerTexts, ui.buyPanel.sortButtons = ui.header.texts, ui.header.sortButtons
    Buy.BuildFilterRow()

    -- A large message in the middle of the list while it is empty.
    local listMessage = U.Cell(ui.buyPanel, "GameFontNormalLarge", "CENTER")
    listMessage:SetPoint("LEFT", list, "LEFT", 30, 0)
    listMessage:SetPoint("RIGHT", list, "RIGHT", -30, 0)
    listMessage:SetWordWrap(true)
    listMessage:SetText(C.BUY_START)
    ui.buyPanel.listMessage = listMessage
    -- A red line under the start message until today's scan (Buy.RefreshScanReminder). Only text:
    -- the Scan button is still the one way to scan.
    local reminder = U.Cell(ui.buyPanel, "GameFontNormal", "CENTER")
    reminder:SetPoint("TOP", listMessage, "BOTTOM", 0, -14)
    reminder:SetPoint("LEFT", list, "LEFT", 30, 0)
    reminder:SetPoint("RIGHT", list, "RIGHT", -30, 0)
    reminder:SetWordWrap(true)
    reminder:SetTextColor(1, 0.25, 0.25)
    reminder:SetText(C.SCAN_REMINDER)
    reminder:Hide()
    ui.buyPanel.scanReminder = reminder
    -- Under them, what the last scan found: a click opens Market's Deals view (saved data only).
    local dealsLine = CreateFrame("Button", nil, ui.buyPanel)
    dealsLine:SetSize(400, 20)
    dealsLine:SetNormalFontObject("GameFontNormal")
    dealsLine:SetHighlightFontObject("GameFontHighlight")
    dealsLine:SetScript("OnClick", Window.ShowDeals)
    dealsLine:Hide()
    ui.buyPanel.dealsLine = dealsLine
    for index = 1, C.VISIBLE_ROWS do
        ui.rows[index] = Buy.BuildRow(list, index)
    end
    -- The price chart sits right of the details lines, as tall as the details block less an even
    -- margin above and below.
    ui.buyPanel.chart = Chart.Build(ui.buyPanel, C.CHART_WIDTH, C.DETAIL_CHART_HEIGHT)
    ui.buyPanel.chart:SetPoint("BOTTOMRIGHT", ui.frame, "BOTTOMRIGHT", -16, C.STATUS_HEIGHT + C.DETAIL_CHART_MARGIN)
    -- The house overview's chart takes the same spot while no row is picked.
    ui.buyPanel.overviewChart = Chart.BuildOverview(ui.buyPanel, C.CHART_WIDTH, C.DETAIL_CHART_HEIGHT)
    ui.buyPanel.overviewChart:SetPoint("BOTTOMRIGHT", ui.frame, "BOTTOMRIGHT", -16,
        C.STATUS_HEIGHT + C.DETAIL_CHART_MARGIN)
    Buy.LayoutColumns(C.FRAME_WIDTH_MIN)

    ui.statusText = ui.buyPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.statusText:SetPoint("BOTTOMLEFT", 14, 30)
    ui.statusText:SetPoint("RIGHT", ui.frame, "RIGHT", -14, 0)
    ui.statusText:SetJustifyH("LEFT")
    ui.statusText:SetWordWrap(false)
    ui.statusText:SetText(C.BUY_HELP)
    ui.buyPanel.statusText = ui.statusText

    -- The details block, between the list and the status lines.
    ui.buyPanel.detailTitle = U.Cell(ui.buyPanel, "GameFontNormal", "LEFT")
    ui.buyPanel.detailTitle:SetPoint("TOPLEFT", ui.frame, "BOTTOMLEFT", 16, C.LIST_BOTTOM - 6)
    ui.buyPanel.detailTitle:SetPoint("RIGHT", ui.frame, "RIGHT", -16, 0)
    -- Placed by Window.ApplyBuyLayout: five lines, or six with the 30-day one.
    ui.buyPanel.allDetailLines = {}
    for index = 1, C.DETAIL_LINES_MAX do
        local left = U.Cell(ui.buyPanel, "GameFontHighlightSmall", "LEFT")
        left:SetWidth(150)
        local right = U.Cell(ui.buyPanel, "GameFontHighlightSmall", "LEFT")
        ui.buyPanel.allDetailLines[index] = { left = left, right = right }
    end
    Window.ApplyBuyLayout()
    Buy.ClearDetails()

    Sell.BuildPanel()
    History.BuildPanel()
    Auctions.BuildPanel()
    Settings.BuildPanel()
    BuildTabs()
    Purchase.Build()

    ui.scanText = ui.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.scanText:SetPoint("BOTTOMLEFT", 14, 8)
    ui.scanText:SetPoint("RIGHT", ui.frame, "RIGHT", -14, 0)
    ui.scanText:SetJustifyH("LEFT")
    ui.scanText:SetWordWrap(false)
    ui.scanText:SetText("")

    -- A thin gold bar in the gap above the scan line, while a scan's listings are read.
    ui.scanBar = CreateFrame("StatusBar", nil, ui.frame)
    ui.scanBar:SetHeight(4)
    ui.scanBar:SetPoint("BOTTOMLEFT", ui.scanText, "TOPLEFT", 0, 3)
    ui.scanBar:SetPoint("RIGHT", ui.frame, "RIGHT", -14, 0)
    ui.scanBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    ui.scanBar:SetStatusBarColor(1, 0.82, 0)
    ui.scanBar:Hide()
    ui.frame.scanBar = ui.scanBar

    local tick = 0
    ui.frame:SetScript("OnUpdate", function(_, elapsed)
        if state.scanState == "waiting" and (U.Clock() - state.waitStarted) >= C.ANSWER_WAIT then
            -- The request may already count. Do not send another one.
            HouseLedgerDB.replicateAt = time()
            state.acceptAnswerUntil = time() + C.ANSWER_WAIT
            Scan.StopReading()
            Scan.SetStatus("No answer yet. Next scan in 15 min.", 8)
            return
        end
        tick = tick + elapsed
        if tick < 1 then
            return
        end
        tick = 0
        Purchase.Tick()
        Post.Tick()
        Scan.RefreshIdleLine()
        Scan.RefreshButton()
        if state.currentTab == C.MARKET_TAB and ui.buyPanel.marketMode then
            ui.buyPanel.marketLabel:SetText(Buy.MarketLabel())
        end
    end)

    Scan.RefreshIdleLine()
    Scan.RefreshButton()
end

--- The item Blizzard's Sell window holds now, or nil.
-- Reads only.
-- @return the item location from the commodity or item Sell frame, or nil
local function BlizzardSellItem()
    local commodities = AuctionHouseFrame.CommoditiesSellFrame
    local items = AuctionHouseFrame.ItemSellFrame
    return (commodities and commodities:GetItem()) or (items and items:GetItem())
end

-- Following Blizzard's auction window. HouseLedger never calls a method
-- on that window or changes it: addon code that switched its tab once
-- left every auction house search spinning until the game restarted.
-- hooksecurefunc runs these after Blizzard's own code has finished,
-- without touching it.

--- Blizzard's window was asked to switch tabs: show the matching tab here.
-- The mode asked for is not trusted: Blizzard swaps some, skips a switch
-- to the tab already shown, and another addon may pass its own table.
-- So the mode Blizzard's window shows now is read instead.
-- @param _ Blizzard's AuctionHouseFrame, unused
-- @param asked the AuctionHouseFrameDisplayMode Blizzard was asked for
local function FollowDisplayMode(_, asked)
    local modes = AuctionHouseFrameDisplayMode
    if ui.frame == nil or modes == nil then
        return
    end
    local mode = asked
    if type(AuctionHouseFrame.GetDisplayMode) == "function" then
        mode = AuctionHouseFrame:GetDisplayMode()
    end
    if mode == modes.ItemSell or mode == modes.CommoditiesSell or mode == modes.WoWTokenSell then
        SelectTab(SELL_TAB)
    elseif mode == modes.Auctions then
        -- Blizzard's list asks the house for the player's auctions; its answer fills this tab.
        SelectTab(AUCTIONS_TAB)
    elseif mode == modes.Buy or mode == modes.ItemBuy or mode == modes.CommoditiesBuy
        or mode == modes.WoWTokenBuy then
        SelectTab(C.BUY_TAB)
    end
end

--- Blizzard's Sell window took an item: show it on our Sell tab.
-- The item was dropped on it, or right-clicked from a bag, and Blizzard has
-- sent its own search for it. This shows the item here, and the results
-- events fill in its prices. Nothing is sent.
-- @param _ Blizzard's AuctionHouseFrame, unused
-- @param location the ItemLocation Blizzard was given
local function FollowPostItem(_, location)
    if ui.frame == nil or location == nil then
        return
    end
    -- The hook runs even when Blizzard turned the item away (its
    -- multi-sell bar was up), so check what its Sell window really holds.
    if BlizzardSellItem() ~= location then
        return
    end
    if type(location.IsValid) == "function" and not location:IsValid() then
        return
    end
    -- Blizzard turns these away without a search, so there is nothing to show.
    if not C_AuctionHouse.IsSellItemValid(location, false) then
        return
    end
    local status = C_AuctionHouse.GetItemCommodityStatus(location)
    local commodity = status == Enum.ItemCommodityStatus.Commodity
    if not commodity and status ~= Enum.ItemCommodityStatus.Item then
        return
    end
    local itemKey = C_AuctionHouse.GetItemKeyFromItem(location)
    if itemKey == nil then
        return
    end
    -- A WoW Token goes to Blizzard's token frame, which sends no item search.
    local tokens = C_WowTokenPublic
    if tokens and tokens.IsAuctionableWowToken and tokens.IsAuctionableWowToken(itemKey.itemID) then
        return
    end
    -- Read with the key Blizzard searched with: the any-variant key only
    -- when the house says equipment (AuctionHouseUtil.ConvertItemSellItemKey).
    local readKey = itemKey
    if not commodity then
        local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
        if info ~= nil and info.isEquipment == true then
            readKey = U.AnyVariantKey(itemKey)
        end
    end
    local name = C_Item.GetItemName(location) or "This item"
    Sell.StartPendingSell(readKey, name, C_Item.GetItemIcon(location), commodity, true)
    SelectTab(SELL_TAB)
    Sell.SetStatus("Reading the auction house's prices for " .. name .. "...")
    -- Blizzard's answer may already be in; if not, its results event shows it.
    if commodity then
        if (C_AuctionHouse.GetNumCommoditySearchResults(readKey.itemID) or 0) > 0 then
            Sell.OnCommodityResults(readKey.itemID)
        end
    elseif (C_AuctionHouse.GetNumItemSearchResults(readKey) or 0) > 0 then
        Sell.OnItemResults(readKey)
    end
end

--- Starts following Blizzard's auction window, once it exists.
local function HookHouse()
    if houseHooked or AuctionHouseFrame == nil or type(hooksecurefunc) ~= "function" then
        return
    end
    if type(AuctionHouseFrame.SetPostItem) ~= "function" or type(AuctionHouseFrame.SetDisplayMode) ~= "function" then
        return
    end
    hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", FollowDisplayMode)
    hooksecurefunc(AuctionHouseFrame, "SetPostItem", FollowPostItem)
    houseHooked = true
end

--- Points our tabs' secure click at Blizzard's Buy, Sell and Auctions tabs.
-- Only an attribute on our own buttons is set; the game's secure code does
-- the pressing. Waits out combat, and skips a client without the tabs.
local function LinkTabs()
    if tabsLinked or ui.frame == nil or AuctionHouseFrame == nil or U.InCombat() then
        return
    end
    local blizzardBuy = AuctionHouseFrame.BuyTab
    local blizzardSell = AuctionHouseFrame.SellTab
    if blizzardBuy == nil or blizzardSell == nil then
        return
    end
    ui.frame.Tabs[C.BUY_TAB]:SetAttribute("clickbutton", blizzardBuy)
    ui.frame.Tabs[SELL_TAB]:SetAttribute("clickbutton", blizzardSell)
    -- A client without Blizzard's Auctions tab keeps ours unlinked; its click then asks itself.
    local blizzardAuctions = AuctionHouseFrame.AuctionsTab
    if type(blizzardAuctions) == "table" then
        ui.frame.Tabs[AUCTIONS_TAB]:SetAttribute("clickbutton", blizzardAuctions)
        auctionsLinked = true
    end
    tabsLinked = true
end

--- Puts HouseLedger beside Blizzard's auction house window, not over it.
-- Blizzard loads that window on its own interaction event, so it may
-- not exist yet when AUCTION_HOUSE_SHOW reaches this addon. In that
-- case the frame keeps its current spot and tries once more next frame.
-- @param isRetry true on the one follow-up attempt, so it never loops
function Window.PlaceFrame(isRetry)
    if ui.frame == nil then
        return
    end
    if AuctionHouseFrame == nil then
        if not isRetry then
            C_Timer.After(0, function()
                Window.PlaceFrame(true)
            end)
        end
        return
    end
    HookHouse()
    if U.InCombat() then
        state.afterCombat = true
        return
    end
    LinkTabs()
    ui.frame:ClearAllPoints()
    -- Top and bottom on the house's right edge: beside it, same height.
    ui.frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", C.PIN_GAP, 0)
    ui.frame:SetPoint("BOTTOMLEFT", AuctionHouseFrame, "BOTTOMRIGHT", C.PIN_GAP, 0)
    local width = U.FrameWidth()
    ui.frame:SetWidth(width)
    Buy.LayoutColumns(width)
end

--- Combat ended: catch up on the window changes the game blocked.
function Window.OnCombatEnded()
    if ui.frame and state.scanState == "idle" then
        -- Catch up on what combat held back, if the game counted these as protected.
        Scan.RefreshButton()
        Scan.ShowProgress(nil)
    end
    if state.buildAfterCombat then
        state.buildAfterCombat = false
        Window.Build()
        Tooltip.NoteUnavailable()
        state.afterCombat = true
    end
    if ui.frame == nil or not state.afterCombat then
        return
    end
    state.afterCombat = false
    ui.frame:StopMovingOrSizing()
    if U.HouseIsOpen() then
        Window.PlaceFrame(false)
        ui.frame:Show()
        ui.frame:Raise()
        Scan.RefreshIdleLine()
        Buy.RefreshOverview()
    else
        ui.frame:Hide()
    end
    SelectTab(state.currentTab)
end
