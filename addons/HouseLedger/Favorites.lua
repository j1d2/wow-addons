--[[
HouseLedger favorites: Blizzard's own auction house favorites, starred from HouseLedger's rows too.

The star on a Buy or Market row is Blizzard's star: a click makes the game's SetFavoriteItem call,
as Blizzard's own star button does (AuctionHouseFavoriteButtonBaseMixin), so starring in either
window shows in both. Blizzard keeps the list on its server and lets it change only while the
auction house is open.

A saved copy (HouseLedgerDB.favorites, { [itemID] = true }) lets the Market tab's Favorites view and
Price Check know them away from the house. It follows every change through hooksecurefunc on
SetFavoriteItem (ours and Blizzard's star alike), and learns stars already there from the search
results the house sends (Blizzard searches the favorites itself each time its window opens).

This is the only file that changes Blizzard's favorites (scripts/addon_checks.sh policy).
]]
local _, ns = ...
local Favorites, U, ui, state, C = ns.Favorites, ns.U, ns.ui, ns.state, ns.C
local Buy, Purchase = ns.Buy, ns.Purchase

-- Blizzard's own star art (AuctionHouseFavoriteButtonBaseMixin).
local STAR_ON, STAR_OFF = "auctionhouse-icon-favorite", "auctionhouse-icon-favorite-off"
-- An empty star is faint, so fifteen of them don't crowd the list but can still be found.
local STAR_OFF_ALPHA = 0.3
-- The same star, inline, for text such as Price Check's names.
Favorites.STAR_MARKUP = "|A:" .. STAR_ON .. ":12:12|a"

-- SetFavoriteItem is hooked once.
local hooked = false

-- Blizzard's window searches the favorites itself each time it opens (its mixin's OnShow).
-- Those results stay out of HouseLedger's list: favorites show there after a star click, ours or
-- Blizzard's. The last search sent (SearchForFavorites or SendBrowseQuery, followed by hooks),
-- when, whether our star asked for it, and when the house last opened.
local search = { kind = nil, at = nil, ours = false, openedAt = nil }
-- A favorites search this close to the house opening (in seconds) is Blizzard's own on opening:
-- both happen in the same frame.
local OPEN_SEARCH_WINDOW = 1

--- Whether Blizzard's favorites can be read and changed now: the house is open and has loaded them.
-- @return true when they can
local function Available()
    return U.HouseIsOpen() and type(C_AuctionHouse.FavoritesAreAvailable) == "function"
        and C_AuctionHouse.FavoritesAreAvailable() == true
end

--- Whether an item is a favorite: Blizzard's answer while the house is open, else the saved copy.
-- @param itemKey the item's key, or nil
-- @return true for a favorite
function Favorites.IsFavorite(itemKey)
    if type(itemKey) ~= "table" then
        return false
    end
    if Available() then
        return C_AuctionHouse.IsFavoriteItem(itemKey) == true
    end
    return HouseLedgerDB.favorites[itemKey.itemID] == true
end

--- Whether the saved copy has an item, for places that only know its ID (Price Check).
-- @param itemID the item
-- @return true for a favorite
function Favorites.IsSaved(itemID)
    return HouseLedgerDB.favorites[itemID] == true
end

--- Keeps the saved copy in step with a change to Blizzard's favorites, from our star or its own.
-- Runs after the game's SetFavoriteItem (hooksecurefunc), with the same arguments.
-- @param itemKey the item's key
-- @param on true when it became a favorite
local function Remember(itemKey, on)
    if type(itemKey) ~= "table" or type(itemKey.itemID) ~= "number" or type(HouseLedgerDB) ~= "table" then
        return
    end
    HouseLedgerDB.favorites[itemKey.itemID] = on and true or nil
end

--- A favorites search went out (Blizzard's star, its window opening, or ours).
local function OnFavoritesSearch()
    search.kind, search.at = search.ours and "asked" or "favorites", U.Clock()
    search.ours = false
end

--- Any other search went out: its results show as usual.
local function OnBrowseSearch()
    search.kind, search.ours = "browse", false
end

--- Our star button is about to search the favorites: show what comes back.
function Favorites.MarkAsked()
    search.ours = true
end

--- The auction house opened (AUCTION_HOUSE_SHOW).
function Favorites.HouseOpened()
    search.openedAt = U.Clock()
end

--- Whether the results in are Blizzard's own favorites search on opening its window, which only
-- Blizzard's list should show. Checked when they arrive, so the order of the opening events
-- doesn't matter.
-- @return true for those results
function Favorites.IsOpeningSearch()
    return search.kind == "favorites" and search.openedAt ~= nil
        and math.abs(search.at - search.openedAt) <= OPEN_SEARCH_WINDOW
end

--- Follows Blizzard's favorites and searches from now on. Reads only: each hook runs after the
-- game's own call.
function Favorites.Hook()
    local exists = type(C_AuctionHouse.SetFavoriteItem) == "function" -- reviewed: only checks the game has it, to hook it
    if hooked or type(hooksecurefunc) ~= "function" or not exists then
        return
    end
    hooksecurefunc(C_AuctionHouse, "SetFavoriteItem", Remember)
    if type(C_AuctionHouse.SearchForFavorites) == "function" then
        hooksecurefunc(C_AuctionHouse, "SearchForFavorites", OnFavoritesSearch)
    end
    if type(C_AuctionHouse.SendBrowseQuery) == "function" then
        hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", OnBrowseSearch)
    end
    hooked = true
end

--- Adds the favorites among new search results to the saved copy. Blizzard searches the
-- favorites each time its window opens, so this fills the copy with stars set before HouseLedger
-- kept one. It only adds: a result that isn't starred may be another variant of a starred item.
-- @param results the browse results
function Favorites.Learn(results)
    if not Available() then
        return
    end
    for _, result in ipairs(results) do
        local key = result.itemKey
        if type(key) == "table" and type(key.itemID) == "number" and C_AuctionHouse.IsFavoriteItem(key) then
            HouseLedgerDB.favorites[key.itemID] = true
        end
    end
end

--- Redraws what shows a star: the Buy or Market rows (and Market's Favorites view, which lists
-- them). Runs after a star click and on AUCTION_HOUSE_FAVORITES_UPDATED. Sends nothing.
function Favorites.Refresh()
    if ui.frame == nil or not ui.frame:IsShown() or Purchase.IsOpen() then
        return
    end
    if state.currentTab == C.MARKET_TAB then
        Buy.RefreshMarket()
        Buy.RenderRows()
    elseif state.currentTab == C.BUY_TAB then
        Buy.RenderRows()
    end
end

--- A star click: stars or unstars the row's item in Blizzard's favorites, as Blizzard's star does.
-- Only while the house is open and has loaded them, and not past Blizzard's limit.
-- @param itemKey the row's item key
function Favorites.Toggle(itemKey)
    if type(itemKey) ~= "table" then
        return
    end
    if not U.HouseIsOpen() then
        Buy.SetStatus("Open the auction house to change favorites: Blizzard keeps them.")
        return
    end
    if not Available() then
        Buy.SetStatus("The auction house hasn't loaded your favorites yet. Try again in a moment.")
        return
    end
    local on = not C_AuctionHouse.IsFavoriteItem(itemKey)
    if on and C_AuctionHouse.HasMaxFavorites() then
        Buy.SetStatus(AUCTION_HOUSE_FAVORITES_MAXED_TOOLTIP or "Blizzard's favorites list is full.")
        return
    end
    C_AuctionHouse.SetFavoriteItem(itemKey, on) -- reviewed: the player's own star click, as Blizzard's star does
    Favorites.Refresh()
end

--- Draws a row's star for an item key, or hides it (no key, or a listing row).
-- @param row the list row
-- @param itemKey the row's item key, or nil
function Favorites.ShowStar(row, itemKey)
    local star = row.star
    star.itemKey = itemKey
    if itemKey == nil then
        star:Hide()
        return
    end
    local on = Favorites.IsFavorite(itemKey)
    star.texture:SetAtlas(on and STAR_ON or STAR_OFF)
    star.texture:SetAlpha(on and 1 or STAR_OFF_ALPHA)
    star:Show()
end

--- The star's hover text.
-- @param star the star button
local function ShowStarTooltip(star)
    GameTooltip:SetOwner(star, "ANCHOR_RIGHT")
    local on = Favorites.IsFavorite(star.itemKey)
    GameTooltip:AddLine(on and "Favorite" or "Make it a favorite")
    GameTooltip:AddLine("The same star as Blizzard's auction house: it shows in both windows. Click to "
        .. (on and "remove it." or "add it."), 1, 1, 1, true)
    if not on and Available() and C_AuctionHouse.HasMaxFavorites() then
        GameTooltip:AddLine(AUCTION_HOUSE_FAVORITES_MAXED_TOOLTIP or "Blizzard's favorites list is full.", 1, 0.2, 0.2,
            true)
    end
    GameTooltip:Show()
end

--- Makes a row's star button at its left edge, hidden until the row has an item.
-- @param row the list row
function Favorites.AddStar(row)
    local star = CreateFrame("Button", nil, row)
    star:SetSize(C.STAR_SIZE, C.STAR_SIZE)
    star:SetPoint("LEFT", row, "LEFT", 2, 0)
    star.texture = star:CreateTexture(nil, "ARTWORK")
    star.texture:SetAllPoints()
    star:SetScript("OnClick", function(self)
        Favorites.Toggle(self.itemKey)
    end)
    star:SetScript("OnEnter", ShowStarTooltip)
    star:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    star:Hide()
    row.star = star
end

--- Makes the favorites search button: Blizzard's star, left of the search box, as in its window.
-- @param parent the Buy panel
-- @return the button
function Favorites.BuildSearchButton(parent)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(26, 22)
    button.icon = button:CreateTexture(nil, "OVERLAY")
    button.icon:SetSize(16, 16)
    button.icon:SetPoint("CENTER")
    button.icon:SetAtlas(STAR_ON)
    button:SetScript("OnClick", Buy.SearchFavorites)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Search your favorites")
        GameTooltip:AddLine("One click sends one search for every starred item, as Blizzard's own star button "
            .. "does.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return button
end
