--[[
Offline checks for UnmakerRules. The game does not load this file.
Run: lua5.1 rules_test.lua
]]

local folder = arg[0]:match("^(.*)/") or "."
local R = dofile(folder .. "/UnmakerRules.lua")

local failed = 0

--- Records one check: prints "ok  <name>", or "FAIL  <name>" and counts the failure.
-- @param name what the check proves
-- @param ok true when it passed
local function Check(name, ok)
    if ok then
        io.write("ok  " .. name .. "\n")
        return
    end
    failed = failed + 1
    io.write("FAIL  " .. name .. "\n")
end

--- A bag item as Unmaker.lua reads it, with fields overridden by `fields`.
-- Defaults to an unbound Uncommon chest piece in bag 0, slot 1.
-- @param fields table of fields to change
-- @return the item table
local function Item(fields)
    local item = {
        bag = 0, slot = 1, itemID = 100, link = "|Hitem:100|h[Green Vest]|h", name = "Green Vest",
        quality = 2, classID = 4, equipLoc = "INVTYPE_CHEST", cosmetic = false, bound = false,
        level = 20, icon = 1,
    }
    for key, value in pairs(fields or {}) do
        item[key] = value
    end
    return item
end

-- Saved data
do
    local db = R.EnsureDB(nil)
    Check("missing saved data gets every default", db.version == R.DB_VERSION and db.settings.keepEpics == true
        and db.settings.keepSoulbound == true and db.settings.hideSetItems == true
        and db.settings.openOnLoot == false and db.settings.openOnBags == false and next(db.kept) == nil)
    db = R.EnsureDB({ settings = { keepEpics = false, openOnLoot = "yes" }, kept = "broken" })
    Check("a saved choice is kept and a damaged value goes back to its default",
        db.settings.keepEpics == false and db.settings.openOnLoot == false and type(db.kept) == "table")
    Check("EnsureDB keeps a dragged button spot and drops a damaged one",
        R.EnsureDB({ buttonSpot = { x = 1, y = 2 } }).buttonSpot.y == 2
        and R.EnsureDB({ buttonSpot = { x = "a", y = 2 } }).buttonSpot == nil
        and R.EnsureDB({ buttonSpot = 5 }).buttonSpot == nil)
    db = R.EnsureDB({ kept = { [100] = true, bad = true, [200] = "no" } })
    Check("only item IDs marked true stay on the keep list", db.kept[100] == true and db.kept.bad == nil
        and db.kept[200] == nil)
end

-- Saved window position, kept per character
do
    local charDB = R.EnsureCharDB(nil)
    Check("missing character data gets a table with no position", type(charDB) == "table"
        and charDB.version == R.CHAR_DB_VERSION and charDB.position == nil)
    Check("the account data holds no position", R.EnsureDB(nil).position == nil)
    Check("compact view: kept when true, dropped otherwise", R.EnsureCharDB({ compact = true }).compact == true
        and R.EnsureCharDB({ compact = "yes" }).compact == nil and R.EnsureCharDB({}).compact == nil)
    charDB = R.EnsureCharDB({ position = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 120.5, y = -80 } })
    Check("a good saved position is kept", charDB.position ~= nil and charDB.position.point == "TOPLEFT"
        and charDB.position.relativePoint == "TOPLEFT" and charDB.position.x == 120.5
        and charDB.position.y == -80)
    for why, broken in pairs({
        ["not a table"] = "TOPLEFT",
        ["unknown point"] = { point = "UPWARDS", relativePoint = "TOPLEFT", x = 1, y = 1 },
        ["relative point not a name"] = { point = "TOPLEFT", relativePoint = 3, x = 1, y = 1 },
        ["x not a number"] = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = "1", y = 1 },
        ["x not a number (NaN)"] = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 0 / 0, y = 1 },
        ["y infinite"] = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 1, y = 1 / 0 },
    }) do
        Check("a damaged saved position is dropped: " .. why, R.EnsureCharDB({ position = broken }).position == nil)
    end
    local spot = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 120.5, y = -80 }
    -- Left compact with the full window moved but the compact view not: the full spot stays the
    -- full spot on every load (a one-time move once took it, on every login).
    charDB = R.EnsureCharDB({ compact = true, position = spot })
    Check("left compact, compact never moved: the full spot stays", charDB.position ~= nil
        and charDB.position.x == 120.5 and charDB.compactPosition == nil)
    charDB = R.EnsureCharDB(charDB)
    Check("left compact: the full spot is still there on the next load", charDB.position ~= nil
        and charDB.position.x == 120.5 and charDB.compactPosition == nil)
    charDB = R.EnsureCharDB({ position = spot })
    Check("left full: it stays the full spot", charDB.position ~= nil and charDB.compactPosition == nil)
    charDB = R.EnsureCharDB({ compact = true, position = spot,
        compactPosition = { point = "CENTER", relativePoint = "CENTER", x = 1, y = 2 } })
    Check("with both spots saved, neither moves", charDB.position.x == 120.5 and charDB.compactPosition.x == 1)
    Check("a damaged compact spot is dropped", R.EnsureCharDB({ compactPosition = "TOPLEFT" }).compactPosition == nil)
    local position = R.Position("BOTTOMRIGHT", "BOTTOMRIGHT", -10, 20)
    Check("a dropped window's anchor becomes a position", position ~= nil and position.point == "BOTTOMRIGHT"
        and position.relativePoint == "BOTTOMRIGHT" and position.x == -10 and position.y == 20)
    Check("an anchor the game didn't give in full is not saved", R.Position("CENTER", nil, 0, 0) == nil
        and R.Position(nil, nil, nil, nil) == nil)
end

-- What can be disenchanted
do
    Check("Uncommon armor can be disenchanted", R.CanDisenchant(Item()))
    Check("Rare weapons can be disenchanted", R.CanDisenchant(Item({ quality = 3, classID = 2,
        equipLoc = "INVTYPE_WEAPON" })))
    Check("Epic profession gear can be disenchanted", R.CanDisenchant(Item({ quality = 4, classID = 19,
        equipLoc = "" })))
    local ok, why = R.CanDisenchant(Item({ quality = 1 }))
    Check("Common items can't", not ok and why == "quality")
    ok, why = R.CanDisenchant(Item({ quality = 5 }))
    Check("Legendary items can't", not ok and why == "quality")
    ok, why = R.CanDisenchant(Item({ classID = 0, equipLoc = "" }))
    Check("potions and other consumables can't", not ok and why == "class")
    ok, why = R.CanDisenchant(Item({ equipLoc = "INVTYPE_BODY" }))
    Check("shirts can't", not ok and why == "slot")
    ok, why = R.CanDisenchant(Item({ equipLoc = "INVTYPE_TABARD" }))
    Check("tabards can't", not ok and why == "slot")
    ok, why = R.CanDisenchant(Item({ cosmetic = true }))
    Check("cosmetic items can't", not ok and why == "cosmetic")
    local unknown = Item()
    unknown.quality = nil -- a nil field can't be passed through Item(), so clear it here
    ok, why = R.CanDisenchant(unknown)
    Check("an item with no data yet is left out", not ok and why == "unknown")
end

-- Which items start checked
do
    local db = R.EnsureDB(nil)
    Check("an Uncommon item starts checked", R.StartsChecked(Item(), db))
    local checked, why = R.StartsChecked(Item({ quality = 4 }), db)
    Check("an Epic starts unchecked while Keep epics is on", not checked and why == "epic")
    checked, why = R.StartsChecked(Item({ bound = true }), db)
    Check("soulbound gear starts unchecked while Keep soulbound is on", not checked and why == "soulbound")
    db.kept[100] = true
    checked, why = R.StartsChecked(Item(), db)
    Check("an item you unchecked before starts unchecked", not checked and why == "kept")
    db = R.EnsureDB({ settings = { keepEpics = false, keepSoulbound = false } })
    Check("with both settings off, Epic soulbound gear starts checked",
        R.StartsChecked(Item({ quality = 4, bound = true }), db))
end

-- Building the list
do
    local db = R.EnsureDB(nil)
    local session = R.NewSession()
    local items = {
        Item({ bag = 0, slot = 1, itemID = 1, name = "Zeta Boots", quality = 2 }),
        Item({ bag = 0, slot = 2, itemID = 2, name = "Alpha Ring", quality = 3, equipLoc = "INVTYPE_FINGER" }),
        Item({ bag = 1, slot = 1, itemID = 3, name = "Potion", quality = 1, classID = 0, equipLoc = "" }),
        Item({ bag = 1, slot = 2, itemID = 4, name = "Set Helm", quality = 2, equipLoc = "INVTYPE_HEAD" }),
        Item({ bag = 1, slot = 3, itemID = 5, name = "Big Axe", quality = 4, classID = 2, equipLoc = "INVTYPE_2HWEAPON" }),
    }
    local rows = R.BuildRows(items, db, session, { [4] = true })
    Check("the list holds only items that can be disenchanted, without set items", #rows == 3)
    Check("rows are sorted by quality, best first, then by name", rows[1].name == "Big Axe"
        and rows[2].name == "Alpha Ring" and rows[3].name == "Zeta Boots")
    Check("each row knows whether it is checked", rows[1].checked == false and rows[2].checked == true
        and rows[3].checked == true)
    db.settings.hideSetItems = false
    rows = R.BuildRows(items, db, session, { [4] = true })
    Check("set items show when Hide set items is off", #rows == 4)

    Check("a new session holds only this session's choices", next(R.NewSession().choice) == nil
        and R.NewSession().refused == nil)
end

-- Checking and unchecking
do
    local db = R.EnsureDB(nil)
    local session = R.NewSession()
    R.SetChecked(db, session, Item({ itemID = 7 }), false)
    Check("unchecking puts the item on the saved keep list", db.kept[7] == true)
    Check("and it shows unchecked", not R.IsChecked(Item({ itemID = 7 }), db, session))
    R.SetChecked(db, session, Item({ itemID = 7 }), true)
    Check("checking it again takes it off the keep list", db.kept[7] == nil
        and R.IsChecked(Item({ itemID = 7 }), db, session))
    R.SetChecked(db, session, Item({ itemID = 8, quality = 4 }), true)
    Check("checking an Epic lasts this session only", R.IsChecked(Item({ itemID = 8, quality = 4 }), db, session)
        and not R.IsChecked(Item({ itemID = 8, quality = 4 }), db, R.NewSession()))
end

-- The next item and counts
do
    local rows = {
        { name = "A", checked = false },
        { name = "B", checked = true },
        { name = "C", checked = true },
    }
    Check("the next item is the first checked row", R.NextRow(rows).name == "B")
    Check("the count is the number of checked rows", R.CountChecked(rows) == 2)
    Check("no checked rows means no next item", R.NextRow({ { checked = false } }) == nil
        and R.CountChecked({}) == 0)
end

-- The item must still be the same before a cast
do
    local row = { itemID = 100, link = "|Hitem:100|h[Green Vest]|h" }
    Check("the same item in the slot matches", R.SameItem(row, { itemID = 100,
        hyperlink = "|Hitem:100|h[Green Vest]|h" }))
    Check("a different item in the slot doesn't", not R.SameItem(row, { itemID = 101,
        hyperlink = "|Hitem:101|h[Other]|h" }))
    Check("the same item ID with other stats doesn't", not R.SameItem(row, { itemID = 100,
        hyperlink = "|Hitem:100::::::5|h[Green Vest of the Bear]|h" }))
    Check("an empty slot doesn't", not R.SameItem(row, nil))
end

-- Settings
do
    local db = R.EnsureDB(nil)
    Check("a known setting changes", R.SetSetting(db, "openOnBags", true) and db.settings.openOnBags == true)
    Check("an unknown setting is refused", not R.SetSetting(db, "castFaster", true) and db.settings.castFaster == nil)
    Check("a setting only takes true or false", not R.SetSetting(db, "keepEpics", "no")
        and db.settings.keepEpics == true)
    Check("settings are listed in a fixed order for the Settings tab", #R.SETTINGS == 8
        and R.SETTINGS[1].key == "keepEpics" and R.SETTINGS[6].key == "bagButton"
        and R.SETTINGS[7].key == "bagButtonWithBags" and R.SETTINGS[8].key == "tooltipResults")
    Check("the button shows only with the bags by default", R.EnsureDB(nil).settings.bagButtonWithBags == true)
    Check("the bag button shows by default", R.EnsureDB(nil).settings.bagButton == true)
    Check("disenchant results show on tooltips by default", R.EnsureDB(nil).settings.tooltipResults == true)
end

-- Items tab filters and sorting
do
    local labels = {}
    for index, choice in ipairs(R.QUALITY_CHOICES) do
        labels[index] = choice.label .. "=" .. tostring(choice.max)
    end
    Check("quality choices: any, then a quality and down",
        table.concat(labels, ",") == "Any quality=nil,Rare & down=3,Uncommon & down=2")
    Check("an item level box reads whole numbers only", R.ParseLevel(" 25 ") == 25 and R.ParseLevel("") == nil
        and R.ParseLevel("2x") == nil and R.ParseLevel(nil) == nil and R.ParseLevel("0") == nil)

    local function Row(name, quality, level, vendor)
        return { name = name, quality = quality, level = level, vendor = vendor }
    end
    local rows = { Row("Purple Axe", 4, 30, 500), Row("Blue Ring", 3, 20, nil), Row("Green Vest", 2, 10, 120),
        Row("Green Hat", 2, nil, 80) }
    local function Names(list)
        local names = {}
        for index, row in ipairs(list) do
            names[index] = row.name
        end
        return table.concat(names, ",")
    end
    Check("no view keeps every row in its order", Names(R.ViewRows(rows, {})) == "Purple Axe,Blue Ring,Green Vest,Green Hat")
    Check("a quality and down", Names(R.ViewRows(rows, { maxQuality = 3 })) == "Blue Ring,Green Vest,Green Hat")
    Check("an item level range; an unknown level doesn't pass it",
        Names(R.ViewRows(rows, { minLevel = 15, maxLevel = 30 })) == "Purple Axe,Blue Ring")
    Check("sort by name, A to Z", Names(R.ViewRows(rows, { sortKey = "name", ascending = true }))
        == "Blue Ring,Green Hat,Green Vest,Purple Axe")
    Check("sort by item level, highest first, unknown last",
        Names(R.ViewRows(rows, { sortKey = "ilvl", ascending = false })) == "Purple Axe,Blue Ring,Green Vest,Green Hat")
    Check("sort by vendor price, highest first, unknown last; reversed keeps unknown last",
        Names(R.ViewRows(rows, { sortKey = "vendor", ascending = false })) == "Purple Axe,Green Vest,Green Hat,Blue Ring"
        and Names(R.ViewRows(rows, { sortKey = "vendor", ascending = true })) == "Green Hat,Green Vest,Purple Axe,Blue Ring")
    Check("the rows given are left as they were", Names(rows) == "Purple Axe,Blue Ring,Green Vest,Green Hat")
    Check("a view is active once a quality or level is set", not R.ViewFiltered({})
        and not R.ViewFiltered({ sortKey = "name" }) and R.ViewFiltered({ maxQuality = 2 }) and R.ViewFiltered({ minLevel = 1 }))
end

-- The Kept tab: what was unchecked, its saved look, and forgetting it
do
    local db = R.EnsureDB(nil)
    local session = R.NewSession()
    local vest = Item({ itemID = 100, name = "Green Vest", quality = 2, level = 20, icon = 7 })
    R.SetChecked(db, session, vest, false)
    Check("unchecking keeps the item and saves how it looks", db.kept[100] == true and db.keptInfo[100].name == "Green Vest"
        and db.keptInfo[100].quality == 2 and db.keptInfo[100].level == 20 and db.keptInfo[100].icon == 7
        and db.keptInfo[100].link == vest.link)
    R.SetChecked(db, session, vest, true)
    Check("checking it again forgets both", db.kept[100] == nil and db.keptInfo[100] == nil)

    R.SetChecked(db, session, vest, false)
    R.SetChecked(db, session, Item({ itemID = 200, name = "Amber Ring", link = "|Hitem:200|h[Amber Ring]|h" }), false)
    db.kept[300] = true -- kept before looks were saved
    db.kept[400] = true -- and the game hasn't loaded it yet
    local lookups = {}
    local function Lookup(itemID)
        lookups[#lookups + 1] = itemID
        if itemID == 300 then
            return "Old Cloak", "|Hitem:300|h[Old Cloak]|h", 3, 25, 9
        end
    end
    local rows = R.KeptRows(db, { [200] = true }, Lookup)
    Check("the Kept tab lists every kept item, A to Z, unknown ones last", #rows == 4 and rows[1].name == "Amber Ring"
        and rows[2].name == "Green Vest" and rows[3].name == "Old Cloak" and rows[4].itemID == 400)
    Check("it says which are in the bags now", rows[1].inBags == true and rows[2].inBags == false)
    Check("an item kept before looks were saved asks the game", rows[3].quality == 3 and rows[3].level == 25
        and rows[3].icon == 9 and rows[3].link == "|Hitem:300|h[Old Cloak]|h" and not rows[3].pending)
    Check("only the items without saved looks are asked about", #lookups == 2)
    Check("one the game hasn't loaded shows its number until it has", rows[4].name == "Item 400" and rows[4].pending)
    Check("nothing kept, no rows", #R.KeptRows(R.EnsureDB(nil), {}, Lookup) == 0)

    -- Gear a setting keeps (Keep soulbound, Keep epics) shows too, with why, from the bags.
    local bagRows = {
        Item({ itemID = 500, name = "Quest Sword", link = "|Hitem:500|h[Quest Sword]|h", bound = true }),
        Item({ itemID = 600, name = "Big Axe", link = "|Hitem:600|h[Big Axe]|h", quality = 4 }),
        Item({ itemID = 200, name = "Amber Ring", link = "|Hitem:200|h[Amber Ring]|h", bound = true }),
        Item({ itemID = 700, name = "Plain Gloves", link = "|Hitem:700|h[Plain Gloves]|h" }),
    }
    for _, item in ipairs(bagRows) do
        item.checked = R.IsChecked(item, db, session)
    end
    bagRows[5] = Item({ itemID = 800, name = "Chosen Epic", quality = 4 })
    bagRows[5].checked = true -- checked by hand this session
    rows = R.KeptRows(db, { [200] = true, [500] = true, [600] = true }, Lookup, bagRows)
    local byID = {}
    for _, row in ipairs(rows) do
        byID[row.itemID] = row
    end
    Check("gear a setting keeps is listed with its reason", byID[500] and byID[500].keptBy == "soulbound"
        and byID[500].inBags and byID[500].link == "|Hitem:500|h[Quest Sword]|h"
        and byID[600] and byID[600].keptBy == "epic")
    Check("an item on the Kept list shows once, as the player's", byID[200].keptBy == nil and #rows == 6)
    Check("checked gear and gear no setting keeps are left out", byID[700] == nil and byID[800] == nil)

    session.choice[100] = false
    R.Forget(db, session, 100)
    Check("Forget takes an item off the keep list and drops this session's choice", db.kept[100] == nil
        and db.keptInfo[100] == nil and session.choice[100] == nil and R.IsChecked(vest, db, session))
    Check("so it starts checked again, unless a setting keeps it", not R.IsChecked(Item({ itemID = 100, quality = 4 }), db, session))

    db = R.EnsureDB({ kept = { [100] = true }, keptInfo = { [100] = { name = "Vest" }, [200] = { name = "Gone" },
        [300] = "broken", bad = { name = "x" } } })
    Check("saved looks stay only for kept items", db.keptInfo[100].name == "Vest" and db.keptInfo[200] == nil
        and db.keptInfo.bad == nil)
    db = R.EnsureDB({ kept = { [100] = true }, keptInfo = { [100] = { name = 5 } } })
    Check("a damaged look is dropped", db.keptInfo[100] == nil)
    Check("damaged saved looks become an empty list", type(R.EnsureDB({ keptInfo = "broken" }).keptInfo) == "table")
end

do
    -- Two coins at most: from 1 gold up the copper is left out, rounded to the nearest silver.
    Check("two coins: under 1 gold stays exact", R.TwoCoins(9999) == 9999 and R.TwoCoins(57) == 57)
    Check("two coins: 1 gold and up rounds to the silver", R.TwoCoins(12345) == 12300 and R.TwoCoins(10050) == 10100)
    Check("two coins: no price stays no price", R.TwoCoins(nil) == nil)
end

if failed > 0 then
    io.write(string.format("%d failed\n", failed))
    os.exit(1)
end
io.write("all passed\n")
