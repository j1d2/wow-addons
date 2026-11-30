--[[
UnmakerRules: the pure logic behind Unmaker, with no game API calls, so it runs under plain
lua5.1 for tests. Unmaker.lua reads the bags and draws the window; this file decides which
items can be disenchanted, which start checked, and what the next one is.

Items here are plain tables that Unmaker.lua fills from the game:
  { bag, slot, itemID, link, name, quality, classID, equipLoc, cosmetic, bound, level, icon }
]]

-- The game hands each addon file its name and the addon's own table; Unmaker.lua reads this
-- module as ns.Rules. Offline (lua5.1 and dofile) there is no table, and dofile returns the
-- module instead (the return at the end).
local _, ns = ...
local R = {}
if type(ns) == "table" then
    ns.Rules = R
end

R.DB_VERSION = 1
R.CHAR_DB_VERSION = 1

-- Item qualities that disenchant: Uncommon (2), Rare (3) and Epic (4).
local MIN_QUALITY, MAX_QUALITY = 2, 4
local EPIC = 4

-- Item classes that disenchant: Weapon (2), Armor (4) and Profession gear (19).
local DISENCHANT_CLASSES = { [2] = true, [4] = true, [19] = true }

-- Equip slots that never disenchant, though they are armor: shirts and tabards.
local NEVER_SLOTS = { INVTYPE_BODY = true, INVTYPE_TABARD = true }

--- The Settings tab, in display order. Each entry has its saved key, its label and its
-- default.
R.SETTINGS = {
    { key = "keepEpics", label = "Keep epics (start unchecked)", default = true },
    { key = "keepSoulbound", label = "Keep soulbound gear (start unchecked)", default = true },
    { key = "hideSetItems", label = "Hide items in equipment sets", default = true },
    { key = "openOnLoot", label = "Open when I loot something to disenchant", default = false },
    { key = "openOnBags", label = "Open and close with my bags", default = false },
    { key = "bagButton", label = "Show the Unmaker button (drag it anywhere)", default = true },
    { key = "bagButtonWithBags", label = "Only while my bags are open (off for a bag addon like Bagnon)",
        default = true },
    { key = "tooltipResults", label = "Show what an item disenchants into on its tooltip", default = true },
}

local SETTING_DEFAULTS = {}
for _, setting in ipairs(R.SETTINGS) do
    SETTING_DEFAULTS[setting.key] = setting.default
end

-- The anchor points the game accepts for SetPoint.
local ANCHORS = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

--- Whether a value is a usable screen offset: a number that is neither NaN nor infinite.
-- @param value the value to test
-- @return true when it is
local function IsOffset(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

--- The window's saved position from the anchor the game reports after a drag, relative to
-- UIParent (the screen).
-- @param point the window's anchor point, like "TOPLEFT"
-- @param relativePoint the screen's anchor point it is placed against
-- @param x offset to the right, in UI units
-- @param y offset upward, in UI units
-- @return { point, relativePoint, x, y }, or nil when any part is missing or damaged
function R.Position(point, relativePoint, x, y)
    if ANCHORS[point] and ANCHORS[relativePoint] and IsOffset(x) and IsOffset(y) then
        return { point = point, relativePoint = relativePoint, x = x, y = y }
    end
    return nil
end

--- Make saved data usable: fill in anything missing and replace damaged values.
-- @param db the UnmakerDB table from the game, or nil on first load
-- @return the same table, repaired, or a new one
function R.EnsureDB(db)
    if type(db) ~= "table" then
        db = {}
    end
    db.version = R.DB_VERSION
    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    for key, default in pairs(SETTING_DEFAULTS) do
        if type(db.settings[key]) ~= "boolean" then
            db.settings[key] = default
        end
    end
    -- The Unmaker button's dragged spot (its centre, in UIParent's units), or none.
    local spot = db.buttonSpot
    if type(spot) ~= "table" or type(spot.x) ~= "number" or type(spot.y) ~= "number" then
        db.buttonSpot = nil
    end
    if type(db.kept) ~= "table" then
        db.kept = {}
    end
    for itemID, flag in pairs(db.kept) do
        if type(itemID) ~= "number" or flag ~= true then
            db.kept[itemID] = nil
        end
    end
    -- How each kept item looked when it was unchecked, for the Kept tab (since 0.5.0; items kept
    -- before that ask the game). A separate table, so db.kept stays plain true flags.
    if type(db.keptInfo) ~= "table" then
        db.keptInfo = {}
    end
    for itemID, info in pairs(db.keptInfo) do
        if not db.kept[itemID] or type(info) ~= "table" or type(info.name) ~= "string" then
            db.keptInfo[itemID] = nil
        end
    end
    return db
end

--- Make one character's saved data usable: the window's position, so each character keeps its
-- own spot, and whether it uses the compact view.
-- @param charDB the UnmakerCharDB table from the game, or nil on first load
-- @return the same table, repaired, or a new one
function R.EnsureCharDB(charDB)
    if type(charDB) ~= "table" then
        charDB = {}
    end
    charDB.version = R.CHAR_DB_VERSION
    charDB.compact = charDB.compact == true or nil
    -- Before the compact view had a spot of its own, one position held whichever view was in use:
    -- left compact, it is the compact spot, and the full window opens in the middle until moved.
    if charDB.compact and charDB.position and charDB.compactPosition == nil then
        charDB.compactPosition, charDB.position = charDB.position, nil
    end
    for _, key in ipairs({ "position", "compactPosition" }) do
        local position = charDB[key]
        charDB[key] = type(position) == "table"
            and R.Position(position.point, position.relativePoint, position.x, position.y) or nil
    end
    return charDB
end

--- A fresh session: choices that last until logout or /reload.
-- @return { choice = { [itemID] = checked } }
function R.NewSession()
    return { choice = {} }
end

--- Whether an item can be disenchanted at all. If the game still refuses one, Unmaker.lua
-- shows the game's reason and the player can uncheck it.
-- @param item an item table
-- @return true, or false and the reason: "unknown", "quality", "class", "slot" or "cosmetic"
function R.CanDisenchant(item)
    if type(item.quality) ~= "number" or type(item.classID) ~= "number" then
        return false, "unknown"
    end
    if item.quality < MIN_QUALITY or item.quality > MAX_QUALITY then
        return false, "quality"
    end
    if not DISENCHANT_CLASSES[item.classID] then
        return false, "class"
    end
    if NEVER_SLOTS[item.equipLoc] then
        return false, "slot"
    end
    if item.cosmetic then
        return false, "cosmetic"
    end
    return true
end

--- Whether an item starts checked, before the player changes it.
-- @param item an item table
-- @param db the saved data
-- @return true, or false and the reason: "kept", "epic" or "soulbound"
function R.StartsChecked(item, db)
    if db.kept[item.itemID] then
        return false, "kept"
    end
    if db.settings.keepEpics and item.quality == EPIC then
        return false, "epic"
    end
    if db.settings.keepSoulbound and item.bound then
        return false, "soulbound"
    end
    return true
end

--- Whether an item is checked now: this session's choice, or else where it starts.
-- @param item an item table
-- @param db the saved data
-- @param session the session table
-- @return true when the item is checked
function R.IsChecked(item, db, session)
    local choice = session.choice[item.itemID]
    if choice ~= nil then
        return choice
    end
    return (R.StartsChecked(item, db))
end

--- Check or uncheck an item. Unchecking also saves it as kept, so it starts unchecked next
-- time, with how it looks (name, link, quality, level, icon) for the Kept tab; checking takes it
-- off that list. Checking an item the settings keep (an Epic, say) lasts this session only.
-- @param db the saved data, changed in place
-- @param session the session table, changed in place
-- @param item the item table
-- @param checked true to check it
function R.SetChecked(db, session, item, checked)
    session.choice[item.itemID] = checked
    if checked then
        db.kept[item.itemID] = nil
        db.keptInfo[item.itemID] = nil
    else
        db.kept[item.itemID] = true
        db.keptInfo[item.itemID] = { name = item.name, link = item.link, quality = item.quality,
            level = item.level, icon = item.icon }
    end
end

--- Take an item off the keep list from the Kept tab, and drop this session's choice for it, so
-- it starts checked again the next time it's in the bags (unless a setting keeps it, like
-- Keep epics).
-- @param db the saved data, changed in place
-- @param session the session table, changed in place
-- @param itemID the item's ID
function R.Forget(db, session, itemID)
    db.kept[itemID] = nil
    db.keptInfo[itemID] = nil
    session.choice[itemID] = nil
end

--- The Kept tab's rows: every kept item, A to Z by name, the ones the game hasn't loaded last.
-- An item kept before looks were saved asks `lookup` (the game's item data).
-- @param db the saved data
-- @param inBags set of item IDs in the bags now, { [itemID] = true }
-- Gear in the bags that a setting keeps (Keep epics, Keep soulbound) is listed too, with keptBy
-- saying which: it isn't saved, so turning the setting off puts it back on the Items tab.
-- @param db the saved data
-- @param inBags set of item IDs in the bags now, { [itemID] = true }
-- @param lookup function(itemID) returning name, link, quality, level, icon, or nil if not loaded
-- @param bagRows optional: the Items tab's rows (from BuildRows, with `checked`)
-- @return list of { itemID, name, link, quality, level, icon, inBags, pending, keptBy }; pending is
--   true while the name is only "Item <id>"; keptBy is "epic" or "soulbound" for a setting's
function R.KeptRows(db, inBags, lookup, bagRows)
    local rows = {}
    local listed = {}
    for _, item in ipairs(bagRows or {}) do
        local _, reason = R.StartsChecked(item, db)
        if not item.checked and (reason == "epic" or reason == "soulbound") and not listed[item.itemID] then
            listed[item.itemID] = true
            rows[#rows + 1] = { itemID = item.itemID, name = item.name, link = item.link, quality = item.quality,
                level = item.level, icon = item.icon, inBags = true, keptBy = reason }
        end
    end
    for itemID in pairs(db.kept) do
        local row = { itemID = itemID, inBags = inBags[itemID] == true }
        local info = db.keptInfo[itemID]
        if info then
            row.name, row.link, row.quality, row.level, row.icon = info.name, info.link, info.quality,
                info.level, info.icon
        else
            row.name, row.link, row.quality, row.level, row.icon = lookup(itemID)
        end
        if type(row.name) ~= "string" then
            row.name, row.pending = "Item " .. itemID, true
        end
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if (a.pending == true) ~= (b.pending == true) then
            return not a.pending
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.itemID < b.itemID
    end)
    return rows
end

--- Turn the bag items into the window's rows: only items that can be disenchanted, without
-- set items when those are hidden, best quality first.
-- @param items list of item tables
-- @param db the saved data
-- @param session the session table
-- @param setItemIDs set of item IDs used by an equipment set, { [itemID] = true }
-- @return list of item tables, each with `checked` added
function R.BuildRows(items, db, session, setItemIDs)
    local rows = {}
    for _, item in ipairs(items) do
        local hidden = db.settings.hideSetItems and setItemIDs[item.itemID]
        if not hidden and R.CanDisenchant(item) then
            item.checked = R.IsChecked(item, db, session)
            rows[#rows + 1] = item
        end
    end
    table.sort(rows, function(a, b)
        if a.quality ~= b.quality then
            return a.quality > b.quality
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        if a.bag ~= b.bag then
            return a.bag < b.bag
        end
        return a.slot < b.slot
    end)
    return rows
end

-- The Items tab's quality filter, in menu order: any, or one quality and the ones below it.
R.QUALITY_CHOICES = {
    { label = "Any quality" },
    { label = "Rare & down", max = 3 },
    { label = "Uncommon & down", max = 2 },
}

--- Reads an item level box: a whole number from 1 up, or nil when empty or not a number.
-- @param text the box's text
-- @return the level, or nil
function R.ParseLevel(text)
    if type(text) ~= "string" then
        return nil
    end
    local digits = text:match("^%s*(%d+)%s*$")
    local level = digits and tonumber(digits)
    if level and level >= 1 then
        return level
    end
    return nil
end

--- Whether a view filters rows (a sort alone doesn't).
-- @param view { maxQuality, minLevel, maxLevel, sortKey, ascending }, each optional
-- @return true when a quality or level limit is set
function R.ViewFiltered(view)
    return view.maxQuality ~= nil or view.minLevel ~= nil or view.maxLevel ~= nil
end

-- What each sortable column sorts by.
local SORT_VALUES = {
    name = function(row) return type(row.name) == "string" and row.name:lower() or nil end,
    ilvl = function(row) return row.level end,
    vendor = function(row) return row.vendor end,
}

--- The rows the Items tab shows: those that pass the view's quality and item level limits,
-- sorted by its column if it has one. "Disenchant next" takes the first checked row of this
-- list, so what the player sees is what it casts on. Pure; the rows given are left as they are.
-- @param rows rows from R.BuildRows
-- @param view { maxQuality, minLevel, maxLevel, sortKey, ascending }, each optional; an item
--   whose level isn't known doesn't pass a level limit
-- @return a new list
function R.ViewRows(rows, view)
    local shown = {}
    for _, row in ipairs(rows) do
        local level = type(row.level) == "number" and row.level > 0 and row.level or nil
        local passes = not (view.maxQuality and (row.quality or 0) > view.maxQuality)
            and not ((view.minLevel or view.maxLevel) and level == nil)
            and not (view.minLevel and level and level < view.minLevel)
            and not (view.maxLevel and level and level > view.maxLevel)
        if passes then
            shown[#shown + 1] = row
        end
    end
    local valueOf = SORT_VALUES[view.sortKey]
    if valueOf == nil then
        return shown
    end
    local order = {}
    for index, row in ipairs(shown) do
        order[row] = index
    end
    table.sort(shown, function(a, b)
        local va, vb = valueOf(a), valueOf(b)
        if va == nil or vb == nil then
            if (va == nil) ~= (vb == nil) then
                return vb == nil
            end
            return order[a] < order[b]
        end
        if va ~= vb then
            if view.ascending then
                return va < vb
            end
            return va > vb
        end
        return order[a] < order[b]
    end)
    return shown
end

--- The row "Disenchant next" acts on: the first checked one.
-- @param rows the window's rows
-- @return a row, or nil when none is checked
function R.NextRow(rows)
    for _, row in ipairs(rows) do
        if row.checked then
            return row
        end
    end
    return nil
end

--- A copper amount shown with two coins at most: from 1 gold up, rounded to the nearest silver,
-- so the copper is left out (it is a rounding error at that size).
-- @param copper whole copper, or nil
-- @return the rounded copper (nil stays nil)
function R.TwoCoins(copper)
    if type(copper) ~= "number" or copper < 10000 then
        return copper
    end
    return math.floor(copper / 100 + 0.5) * 100
end

--- How many rows are checked.
-- @param rows the window's rows
-- @return the count
function R.CountChecked(rows)
    local count = 0
    for _, row in ipairs(rows) do
        if row.checked then
            count = count + 1
        end
    end
    return count
end

--- Whether a bag slot still holds the row's exact item, checked right before a cast.
-- The link must match too, so a different copy of the same item (other stats) doesn't count.
-- @param row the row about to be disenchanted
-- @param info what C_Container.GetContainerItemInfo returns for its slot now, or nil
-- @return true only when it is the same item
function R.SameItem(row, info)
    return type(info) == "table" and info.itemID == row.itemID and info.hyperlink == row.link
end

--- Change one setting.
-- @param db the saved data, changed in place
-- @param key a key from R.SETTINGS
-- @param value true or false
-- @return true if it changed, false for an unknown key or a value that isn't true or false
function R.SetSetting(db, key, value)
    if SETTING_DEFAULTS[key] == nil or type(value) ~= "boolean" then
        return false
    end
    db.settings[key] = value
    return true
end

return R
