--[[
Price history for one auction house.

Pure data. No frames, no queries, and no seller names. The scan
code hands in item id, stack size, and buyout. This file keeps the
lowest price per item, one summary per calendar day for the last
14, 30 or 60 days (low, high, scan count, rounded average and spread), each item's
last 30 scans, and works out
the stats the tooltip and window show: average, range and standard
deviation over the last 1, 3, 7 and 14 days.

Every number here is the cheapest asking price a scan saw, not a
sale price.
]]

-- The game hands each addon file its name and the addon's own table; the window code reads this
-- module as ns.Price. Offline (lua5.1 and dofile) there is no table, and dofile returns the
-- module instead (the return at the end).
local _, ns = ...
local PriceLedger = {}
if type(ns) == "table" then
    ns.Price = PriceLedger
end

-- Version 4 (0.5.0) saves each day's average and spread, rounded, where version 3 saved exact
-- sums: see DaySummary.
PriceLedger.DB_VERSION = 4
-- Significant digits a day's average and spread keep. Rounded values repeat across items and
-- days, so the saved file stays far under Lua's 262,143-constant limit (exact sums were nearly
-- all different and could pass it on a busy house); Stats moves by a fraction of a percent.
PriceLedger.AVERAGE_DIGITS = 4
PriceLedger.SPREAD_DIGITS = 2

-- The Settings tab, in display order: saved key, label and default. Saved per account in
-- HouseLedgerDB.settings; an optional table, so no version change.
PriceLedger.SETTINGS = {
    { key = "tooltipPrices", label = "Show prices on item tooltips", default = true },
    { key = "tooltipDetails", label = "Show the day lines on tooltips without holding Shift", default = false },
    { key = "priceCheckButton", label = "Show a Price Check button (drag it anywhere)", default = true },
    { key = "priceCheckWithBags", label = "Only while my bags are open (turn off for a bag addon like Bagnon)",
        default = true },
    -- Off: Buy buys at once, as one click (PlaceBid needs only that click).
    { key = "confirmItemBuys", label = "Confirm before buying gear and other single items", default = true },
    -- Off: Buy asks the house's price and buys at it when it hasn't gone up; a rise still asks.
    { key = "confirmStackBuys", label = "Confirm before buying stackables (a rise always asks)",
        default = true },
    -- Off: Post posts on its click; a price warning still asks for a second click.
    { key = "confirmPosts", label = "Confirm before posting (a price warning always asks)", default = true },
}
PriceLedger.SCAN_INTERVAL = 15 * 60

-- Days of summaries kept per item, today included. Set from the saved history length by EnsureDB
-- and SetHistoryDays; 14 until then.
PriceLedger.DAYS_KEPT = 14
-- History lengths the Settings tab offers, in days; the first is the default. 60 became possible
-- with version 4's rounded days (bench: 20,000 items x 60 days is 15% of the saved file's constant
-- limit) and costs memory: about 70 MB on a 6,600-item house against 24 MB at 14 days.
PriceLedger.HISTORY_CHOICES = { 14, 30, 60 }
-- The chart shows at least this many days, so a new item's few bars aren't stretched wide.
PriceLedger.CHART_MIN_DAYS = 7
-- A price chart draws at most this many day bars (the Buy chart is 170 px wide); a longer
-- history shows 2 days per bar. The house overview shows the last this many days.
PriceLedger.CHART_MAX_BARS = 30
-- How many scans each item keeps for the scan chart, as long as they're inside the history length.
PriceLedger.SCANS_KEPT = 30
-- The price chart's views: one bar per day, or one per scan. The first is the default.
PriceLedger.CHART_VIEWS = { "days", "scans" }
-- The house overview estimates the next day only from this many days of scans.
PriceLedger.OVERVIEW_MIN_DAYS = 5
-- A price chart draws its line, normal range and projection for the next day or scan from this many
-- bars. Fewer can't hold one odd listing back: of 4 bars' 6 slope pairs, 3 include it.
PriceLedger.CHART_FIT_MIN_POINTS = 5
-- Turns the median distance from the line into a standard deviation, for prices that scatter
-- the usual way; unlike a standard deviation, one odd listing can't stretch it.
PriceLedger.ROBUST_SPREAD_SCALE = 1.4826
-- Stats windows, in days back from the latest scan's day, that day included.
PriceLedger.WINDOWS = { 1, 3, 7, 14 }
-- With at least this much history kept (Settings: 30 or 60 days), a 30-day window follows them.
PriceLedger.LONG_WINDOW = 30
-- Trend and deal compare the latest price with the average of the
-- earlier scans in this window. The latest scan is left out.
PriceLedger.BASELINE_DAYS = 7
PriceLedger.TREND_MIN_SCANS = 2
-- A change smaller than this is "flat", so one scan's noise shows no arrow.
PriceLedger.TREND_THRESHOLD = 0.10
-- A deal is at least DEAL_DROP under the average and also more than
-- DEAL_SIGMAS standard deviations under it, so a noisy item needs a
-- bigger drop. Needs DEAL_MIN_SCANS earlier scans.
PriceLedger.DEAL_MIN_SCANS = 4
PriceLedger.DEAL_DROP = 0.25
PriceLedger.DEAL_SIGMAS = 2

local SECONDS_PER_DAY = 24 * 60 * 60

--- Whether a value is an item quality the game knows: a whole number from 0 (Poor) to 8.
-- A scan reports -1 for an item it hasn't loaded, and the game's quality color function
-- rejects that.
-- @param quality the value to check
-- @return true for a real quality
function PriceLedger.IsQuality(quality)
    return type(quality) == "number" and quality >= 0 and quality <= 8 and quality == math.floor(quality)
end

-- The quality filter's choices, in menu order: any, or one quality and up.
PriceLedger.QUALITY_CHOICES = {
    { label = "Any quality" },
    { label = "Common & up", min = 1 },
    { label = "Uncommon & up", min = 2 },
    { label = "Rare & up", min = 3 },
    { label = "Epic & up", min = 4 },
}

--- Reads an item level box: a whole number from 1 up, or nil when empty or not a number.
-- @param text the box's text
-- @return the level, or nil
function PriceLedger.ParseLevel(text)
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

--- Whether a filter limits quality or item level (a name alone doesn't count).
-- @param filter { text, minQuality, minLevel, maxLevel }, each optional
-- @return true when a quality or level limit is set
function PriceLedger.FilterActive(filter)
    return filter.minQuality ~= nil or filter.minLevel ~= nil or filter.maxLevel ~= nil
end

--- Whether an item passes a filter. Pure: the caller looks the item up.
-- An item whose quality or level isn't known doesn't pass a limit on it; an item level of 0
-- (not gear) counts as unknown.
-- @param item { name, quality, level }, each optional
-- @param filter { text, minQuality, minLevel, maxLevel }, each optional; text matches any part
--   of the name, ignoring case
-- @return true when it passes
function PriceLedger.PassesFilter(item, filter)
    if type(filter.text) == "string" and filter.text ~= "" then
        if type(item.name) ~= "string" or not item.name:lower():find(filter.text:lower(), 1, true) then
            return false
        end
    end
    if filter.minQuality and not (PriceLedger.IsQuality(item.quality) and item.quality >= filter.minQuality) then
        return false
    end
    if filter.minLevel or filter.maxLevel then
        local level = item.level
        if type(level) ~= "number" or level <= 0 then
            return false
        end
        if (filter.minLevel and level < filter.minLevel) or (filter.maxLevel and level > filter.maxLevel) then
            return false
        end
    end
    return true
end

--- Formats a time with the game's date function, or Lua's offline.
-- @param format a date format string, such as "%Y%m%d"
-- @param seconds a time() value
-- @return the formatted text, or nil when neither date function exists
local function FormatTime(format, seconds)
    if type(date) == "function" then
        return date(format, seconds)
    end
    if os and type(os.date) == "function" then
        return os.date(format, seconds)
    end
    return nil
end

--- Formats when an item was last seen, as month/day and time.
-- @param seen a time() value
-- @return text like "11/09 14:05", or the number as text without a date function
local function FormatStamp(seen)
    return FormatTime("%m/%d %H:%M", seen) or tostring(seen)
end

--- The local calendar day of a time, as a number like 20261109.
-- Larger keys are later days, so keys compare like dates.
-- @param seconds a time() value
-- @return the day key
function PriceLedger.DayKey(seconds)
    return tonumber(FormatTime("%Y%m%d", seconds))
end

--- Whether a house was scanned on the local calendar day of `now`.
-- @param house a saved house, or nil
-- @param now the current time
-- @return true when its last scan was today
function PriceLedger.ScannedToday(house, now)
    return type(house) == "table" and type(house.scannedAt) == "number"
        and PriceLedger.DayKey(house.scannedAt) == PriceLedger.DayKey(now)
end

-- The realm part of a house key when the realm isn't known.
PriceLedger.UNKNOWN_REALM = "Forever"

--- True for a realm name the game really gave: a string that isn't empty.
-- @param name a value
-- @return true or false
local function IsRealmName(name)
    return type(name) == "string" and name ~= ""
end

--- A new saved-variables table with no houses.
-- @return { version, houses }
function PriceLedger.EmptyDB()
    return {
        version = PriceLedger.DB_VERSION,
        houses = {},
    }
end

-- How many recent Buy searches are kept, newest first, and shown under the search box at most.
PriceLedger.RECENT_KEPT = 15
PriceLedger.RECENT_SHOWN = 8

--- A saved recent-searches list made safe: text only, trimmed, no blanks or repeats (any case),
-- at most RECENT_KEPT.
-- @param list the saved list, or anything
-- @return a new list
function PriceLedger.CleanRecent(list)
    local clean, seen = {}, {}
    if type(list) ~= "table" then
        return clean
    end
    for _, text in ipairs(list) do
        if type(text) == "string" then
            text = text:match("^%s*(.-)%s*$")
            local lower = text:lower()
            if text ~= "" and not seen[lower] and #clean < PriceLedger.RECENT_KEPT then
                clean[#clean + 1], seen[lower] = text, true
            end
        end
    end
    return clean
end

--- A recent-searches list with one more search: newest first, an earlier copy (any case) moved up,
-- at most RECENT_KEPT. The list given is not changed.
-- @param list the current list
-- @param text what was searched
-- @return a new list
function PriceLedger.AddRecent(list, text)
    text = (text or ""):match("^%s*(.-)%s*$")
    local result = {}
    if text ~= "" then
        result[1] = text
    end
    local lower = text:lower()
    for _, old in ipairs(list or {}) do
        if old:lower() ~= lower and #result < PriceLedger.RECENT_KEPT then
            result[#result + 1] = old
        end
    end
    return result
end

--- A recent-searches list without one search (any case). The list given is not changed.
-- @param list the current list
-- @param text the search to forget
-- @return a new list
function PriceLedger.ForgetRecent(list, text)
    local result, lower = {}, (text or ""):lower()
    for _, old in ipairs(list or {}) do
        if old:lower() ~= lower then
            result[#result + 1] = old
        end
    end
    return result
end

--- The recent searches that match what's typed: those starting with it first, then those with
-- it anywhere, each newest first; all of them when nothing is typed. At most RECENT_SHOWN.
-- @param list the recent searches, newest first
-- @param typed what's in the search box
-- @return a new list
function PriceLedger.MatchRecent(list, typed)
    local wanted = (typed or ""):match("^%s*(.-)%s*$"):lower()
    local starts, contains = {}, {}
    for _, text in ipairs(list or {}) do
        local at = text:lower():find(wanted, 1, true)
        if at == 1 then
            starts[#starts + 1] = text
        elseif at then
            contains[#contains + 1] = text
        end
    end
    local result = {}
    for _, group in ipairs({ starts, contains }) do
        for _, text in ipairs(group) do
            if #result < PriceLedger.RECENT_SHOWN then
                result[#result + 1] = text
            end
        end
    end
    return result
end

--- Rounds a number to a number of significant digits: 123456 to 4 digits is 123500, and 9.16667
-- is 9.167, so a price of a few copper keeps its fraction. Going through text gives each rounded
-- value one exact number, so equal values save as one constant.
-- @param value a number of 0 or more
-- @param digits how many digits to keep
-- @return the rounded number
local function Significant(value, digits)
    return tonumber(string.format("%." .. digits .. "g", value))
end

--- A day's saved average and spread, from its scans' sum and sum of squares.
-- The average keeps AVERAGE_DIGITS significant digits (a fraction too, below 1,000 copper) and
-- stays inside the day's range; one equal to the day's low or high is kept exact. The spread
-- (the scans' standard deviation) keeps SPREAD_DIGITS. A steady day keeps its exact price and a
-- spread of 0, so most days add no new number to the saved file.
-- @param low the day's lowest price
-- @param high the day's highest price
-- @param scans how many scans
-- @param sum the scans' prices added up
-- @param squares the scans' prices squared, added up
-- @return average, spread
function PriceLedger.DaySummary(low, high, scans, sum, squares)
    local mean = sum / scans
    local average = mean
    if average ~= low and average ~= high then
        average = math.min(high, math.max(low, Significant(mean, PriceLedger.AVERAGE_DIGITS)))
    end
    local variance = squares / scans - mean * mean
    local spread = 0
    if scans > 1 and variance > 0 then
        spread = Significant(math.sqrt(variance), PriceLedger.SPREAD_DIGITS)
    end
    return average, spread
end

--- A day's scans as a sum and a sum of squares, from its saved average and spread.
-- @param day { dayKey, low, high, scans, average, spread }
-- @return sum, squares
local function DaySums(day)
    local scans, average, spread = day[4], day[5], day[6]
    return average * scans, scans * (spread * spread + average * average)
end

--- Adds one scan's unit price to a row's day list.
-- Folds into the last day when it is the same day, otherwise starts a new day.
-- @param days list of { dayKey, low, high, scans, average, spread }, oldest first;
--   changed in place
-- @param unit unit price in copper
-- @param seconds when the scan ran
local function AddToDays(days, unit, seconds)
    local key = PriceLedger.DayKey(seconds)
    local last = days[#days]
    if type(last) == "table" and last[1] == key then
        local sum, squares = DaySums(last)
        last[2] = math.min(last[2], unit)
        last[3] = math.max(last[3], unit)
        last[4] = last[4] + 1
        last[5], last[6] = PriceLedger.DaySummary(last[2], last[3], last[4], sum + unit, squares + unit * unit)
        return
    end
    days[#days + 1] = { key, unit, unit, 1, unit, 0 }
end

--- Brings one day to the current format, in place.
-- A day without an average (version 2 had low, high and count only) gets one as if half its
-- scans were at the low and half at the high: exact for one scan or a steady price, close
-- otherwise. A version 3 day saved exact sums; for 2 or more scans the sum is always above the
-- day's high (it holds the high plus at least one more price), while an average never is, so
-- the day itself says which it holds and converting twice changes nothing. One scan has no
-- spread. Older versions read the averages as sums, so going back after this isn't supported.
-- @param day a day with numeric day key, low, high and scan count
local function UpgradeDay(day)
    local low, high, scans = day[2], day[3], day[4]
    if type(day[5]) ~= "number" or type(day[6]) ~= "number" then
        day[5], day[6] = PriceLedger.DaySummary(low, high, scans, (low + high) / 2 * scans,
            (low * low + high * high) / 2 * scans)
    elseif scans > 1 and day[5] > high then
        day[5], day[6] = PriceLedger.DaySummary(low, high, scans, day[5], day[6])
    elseif scans == 1 then
        day[5], day[6] = low, 0
    end
end

--- Repairs a row's day list in place, on every load: a day that isn't a table with a numeric
-- day key, low, high and scan count is dropped, and the rest are brought to the current format
-- (UpgradeDay). A day list that isn't a table becomes empty. So one damaged day can't break
-- Stats for the tooltip or the whole Market list.
-- @param row an item row, changed in place
local function RepairDays(row)
    if type(row.days) ~= "table" then
        row.days = {}
        return
    end
    local kept = {}
    for _, day in ipairs(row.days) do
        if type(day) == "table" and type(day[1]) == "number" and type(day[2]) == "number"
            and type(day[3]) == "number" and type(day[4]) == "number" and day[4] > 0 then
            UpgradeDay(day)
            kept[#kept + 1] = day
        end
    end
    row.days = kept
end

--- Repairs a row's scan list in place, on every load: one that isn't a table is dropped, and a
-- pair without a numeric time and price is left out. A list with nothing wrong isn't copied.
-- @param row an item row, changed in place
local function RepairScans(row)
    local scans = row.scans
    if scans == nil then
        return
    end
    if type(scans) ~= "table" then
        row.scans = nil
        return
    end
    local count = #scans
    local damaged = count % 2 == 1
    for index = 1, count do
        if type(scans[index]) ~= "number" then
            damaged = true
            break
        end
    end
    if not damaged then
        return
    end
    local kept = {}
    for index = 1, count - 1, 2 do
        if type(scans[index]) == "number" and type(scans[index + 1]) == "number" then
            kept[#kept + 1] = scans[index]
            kept[#kept + 1] = scans[index + 1]
        end
    end
    row.scans = kept
end

--- Turns a version 1 row's list of price changes into day summaries.
-- Version 1 moved `seen` on every scan but listed a price
-- only when it changed, so the latest scan's day is added from the last
-- price and seen time when no change was listed that day. The days in
-- between are not known and are not made up.
-- @param row an item row with `history`; changed in place (gets `days`, loses `history`)
local function MigrateRowFromV1(row)
    local days = {}
    if type(row.history) == "table" then
        for _, point in ipairs(row.history) do
            if type(point) == "table" and type(point[1]) == "number" and type(point[2]) == "number" then
                AddToDays(days, point[1], point[2])
            end
        end
    end
    if type(row.unit) == "number" and type(row.seen) == "number" then
        local last = days[#days]
        if last == nil or last[1] ~= PriceLedger.DayKey(row.seen) then
            AddToDays(days, row.unit, row.seen)
        end
    end
    row.days = days
    row.history = nil
end

--- The saved copy of Blizzard's auction house favorites made safe: { [itemID] = true }.
-- @param value the saved value, or anything
-- @return the copy (a new table)
function PriceLedger.CleanFavorites(value)
    local favorites = {}
    for itemID, on in pairs(type(value) == "table" and value or {}) do
        if type(itemID) == "number" and on == true then
            favorites[itemID] = true
        end
    end
    return favorites
end

--- Makes the saved table usable and brings it up to DB_VERSION.
-- Rows without `days` are migrated from version 1 (a file with no version or version 1). Every load brings
-- each day to the current format (UpgradeDay: versions 2 and 3 to 4), which is safe to repeat.
-- @param db the saved HouseLedgerDB, or nil on a first load
-- @return the same table updated in place, or a new empty one if db was not a table
function PriceLedger.EnsureDB(db)
    if type(db) ~= "table" then
        db = PriceLedger.EmptyDB()
    end
    if type(db.houses) ~= "table" then
        db.houses = {}
    end
    if type(db.version) ~= "number" or db.version < 2 then
        for _, house in pairs(db.houses) do
            if type(house) == "table" and type(house.items) == "table" then
                for _, row in pairs(house.items) do
                    if type(row) == "table" and type(row.days) ~= "table" then
                        MigrateRowFromV1(row)
                    end
                end
            end
        end
    end
    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    for _, setting in ipairs(PriceLedger.SETTINGS) do
        if type(db.settings[setting.key]) ~= "boolean" then
            db.settings[setting.key] = setting.default
        end
    end
    if not PriceLedger.IsHistoryChoice(db.settings.historyDays) then
        db.settings.historyDays = nil
    end
    if db.settings.postDuration ~= 1 and db.settings.postDuration ~= 2 and db.settings.postDuration ~= 3 then
        db.settings.postDuration = nil
    end
    if not PriceLedger.POST_PRICINGS[db.settings.postPricing] then
        db.settings.postPricing = nil
    end
    db.lastPosts = PriceLedger.CleanLastPosts(db.lastPosts)
    db.recentSearches = PriceLedger.CleanRecent(db.recentSearches)
    db.ledger = PriceLedger.CleanLedger(db.ledger)
    db.auctions = PriceLedger.CleanAuctions(db.auctions)
    db.favorites = PriceLedger.CleanFavorites(db.favorites)
    -- The Price Check button's dragged spot (its centre, in UIParent's units), or none.
    local spot = db.buttonSpot
    if type(spot) ~= "table" or type(spot.x) ~= "number" or type(spot.y) ~= "number" then
        db.buttonSpot = nil
    end
    PriceLedger.DAYS_KEPT = db.settings.historyDays or PriceLedger.HISTORY_CHOICES[1]
    if db.settings.chartView ~= nil and PriceLedger.ChartView(db) ~= db.settings.chartView then
        db.settings.chartView = nil
    end
    -- Item names and qualities are optional, saved by scans from late 2026 on, and so are the
    -- house's daily totals.
    for _, house in pairs(db.houses) do
        if type(house) == "table" and house.daily ~= nil then
            if type(house.daily) ~= "table" then
                house.daily = nil
            else
                local kept = {}
                for _, day in ipairs(house.daily) do
                    if type(day) == "table" and type(day[1]) == "number" and type(day[2]) == "number"
                        and type(day[3]) == "number" and type(day[4]) == "number" then
                        kept[#kept + 1] = day
                    end
                end
                house.daily = kept
            end
        end
        if type(house) == "table" and type(house.items) == "table" then
            for _, row in pairs(house.items) do
                if type(row) == "table" then
                    RepairDays(row)
                    RepairScans(row)
                    if row.name ~= nil and type(row.name) ~= "string" then
                        row.name = nil
                    end
                    if row.quality ~= nil and not PriceLedger.IsQuality(row.quality) then
                        row.quality = nil
                    end
                end
            end
        end
    end
    if not IsRealmName(db.homeRealm) then
        db.homeRealm = nil
    end
    PriceLedger.JoinUnknownRealm(db)
    db.version = PriceLedger.DB_VERSION
    return db
end

--- The key one house is saved under.
-- @param side "Alliance", "Horde" or "Neutral"; "Unknown" when missing
-- @param realm the realm name; UNKNOWN_REALM when missing
-- @return the key, "<side>|<realm>"
function PriceLedger.HouseKey(side, realm)
    if type(side) ~= "string" or side == "" then
        side = "Unknown"
    end
    if not IsRealmName(realm) then
        realm = PriceLedger.UNKNOWN_REALM
    end
    return side .. "|" .. realm
end

--- The realm to file prices under. Since the Forever client update of 2026-11-20 the game can
-- give a blank realm name; a blank one means the last realm the game did name, so a character's
-- scans keep going into the same history. A real name is remembered as that realm.
-- @param db the saved table; its homeRealm is set from a real name
-- @param name what GetRealmName() returned
-- @return the realm name, or UNKNOWN_REALM when no name was ever seen
function PriceLedger.RealmFor(db, name)
    if IsRealmName(name) then
        db.homeRealm = name
        return name
    end
    return db.homeRealm or PriceLedger.UNKNOWN_REALM
end

--- Finds a house in the db, adding it (with an empty item list) when missing.
-- @param db the saved table, from EnsureDB
-- @param key a house key, from HouseKey
-- @return the house table
function PriceLedger.EnsureHouse(db, key)
    local house = db.houses[key]
    if type(house) ~= "table" then
        house = { items = {} }
        db.houses[key] = house
    end
    if type(house.items) ~= "table" then
        house.items = {}
    end
    return house
end

--- Folds one listing into the lowest-price table for this scan.
-- A buyout of 0 is a bid-only listing and is ignored. A cheaper unit price
-- replaces the stored one; the same unit price adds its stack to qty.
-- The item's name and quality are kept from any listing that has them: the
-- game leaves the name nil for an item it hasn't loaded yet.
-- @param best itemID -> { buyout, count, qty, units, name, quality }; changed in place. qty is how
--   many are up at the cheapest unit price, units how many are up with a buyout at any price
-- @param itemID the item's id
-- @param count stack size
-- @param buyout stack buyout in copper
-- @param name optional item name
-- @param quality optional item quality
function PriceLedger.Consider(best, itemID, count, buyout, name, quality)
    if type(itemID) ~= "number" or itemID <= 0 then
        return
    end
    if type(count) ~= "number" or count <= 0 then
        return
    end
    if type(buyout) ~= "number" or buyout <= 0 then
        return
    end

    local current = best[itemID]
    if type(name) ~= "string" or name == "" then
        name = current and current.name
    end
    if not PriceLedger.IsQuality(quality) then
        quality = current and current.quality
    end
    if current == nil then
        best[itemID] = { buyout = buyout, count = count, qty = count, units = count, name = name, quality = quality }
        return
    end
    current.name, current.quality = name, quality
    -- Every unit with a buyout counts toward the item's units, whatever its price.
    local units = (current.units or current.qty) + count

    local incoming = buyout * current.count
    local stored = current.buyout * count
    if incoming < stored then
        best[itemID] = { buyout = buyout, count = count, qty = count, units = units, name = name, quality = quality }
        return
    end
    current.units = units
    if incoming == stored then
        current.qty = current.qty + count
    end
end

--- The unit price of a stack, rounded to the nearest copper.
-- @param buyout stack buyout in copper
-- @param count stack size
-- @return copper per unit
function PriceLedger.UnitCopper(buyout, count)
    return math.floor((buyout / count) + 0.5)
end

local COPPER_PER_SILVER = 100
local COPPER_PER_GOLD = 100 * COPPER_PER_SILVER

--- Writes copper as plain gold, silver and copper text.
-- This is the way the game does it in colorblind mode. The addon draws coin
-- icons with the game's GetMoneyString; this is the fallback if that function
-- is missing. Empty denominations are left out (10005 -> "1g 5c").
-- @param copper whole copper, 0 or more
-- @return the text, for example "1g 2s 3c"; zero is "0c"
function PriceLedger.CoinText(copper)
    local gold = math.floor(copper / COPPER_PER_GOLD)
    local silver = math.floor(copper / COPPER_PER_SILVER) % 100
    local rest = copper % COPPER_PER_SILVER
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = gold .. "g"
    end
    if silver > 0 then
        parts[#parts + 1] = silver .. "s"
    end
    if rest > 0 or #parts == 0 then
        parts[#parts + 1] = rest .. "c"
    end
    return table.concat(parts, " ")
end

--- Rounds an amount of 1 gold or more to whole coins of one size, for a cell too narrow for every
-- coin (Blizzard's money text leaves out empty coins, so the text gets shorter). Under 1 gold an
-- amount stays exact: it is short already.
-- @param copper whole copper, or nil
-- @param unit the smallest coin to keep, in copper: 1 (all), 100 (silver) or 10000 (gold)
-- @return the rounded copper (nil stays nil)
function PriceLedger.RoundCoins(copper, unit)
    if type(copper) ~= "number" or copper < COPPER_PER_GOLD then
        return copper
    end
    return math.floor(copper / unit + 0.5) * unit
end

--- Removes the first `drop` values of a list, moving the rest down.
-- @param list an array; changed in place
-- @param drop how many to remove from the front
local function DropFirst(list, drop)
    if drop <= 0 then
        return
    end
    local count = #list
    for index = 1, count - drop do
        list[index] = list[index + drop]
    end
    for index = count - drop + 1, count do
        list[index] = nil
    end
end

--- Drops days before `oldest`, and the oldest days past DAYS_KEPT.
-- @param days a row's day list, oldest first; changed in place
-- @param oldest the first day key to keep
local function PruneDays(days, oldest)
    local drop = 0
    while drop < #days and (days[drop + 1][1] < oldest or #days - drop > PriceLedger.DAYS_KEPT) do
        drop = drop + 1
    end
    DropFirst(days, drop)
end

--- Drops a row's scans from days before `oldest`, and the oldest scans past SCANS_KEPT. One scan
-- saves every item with the same time, so the day key of each time is worked out once and kept
-- in `dayKeys`, not once per item.
-- @param scans a row's scan list (time, price, time, price, ...), oldest first; changed in place
-- @param oldest the first day key to keep
-- @param dayKeys time -> day key, shared by the caller across rows; filled in as needed
local function PruneScans(scans, oldest, dayKeys)
    local count = math.floor(#scans / 2)
    local drop = 0
    while drop < count do
        if count - drop <= PriceLedger.SCANS_KEPT then
            local time = scans[2 * drop + 1]
            local key = dayKeys[time]
            if key == nil then
                key = PriceLedger.DayKey(time)
                dayKeys[time] = key
            end
            if key >= oldest then
                break
            end
        end
        drop = drop + 1
    end
    DropFirst(scans, 2 * drop)
end

--- The first day key a scan at `now` keeps.
-- @param now when the scan ran
-- @return the day key DAYS_KEPT - 1 days before now
local function OldestKept(now)
    return PriceLedger.DayKey(now - (PriceLedger.DAYS_KEPT - 1) * SECONDS_PER_DAY)
end

--- Adds one listing to a scan's house totals. A bid-only listing (no buyout) isn't counted.
-- The value counts the listing's own buyout; Commit replaces it with the value at each item's
-- cheapest price, so a few listings at joke prices don't swamp it.
-- @param totals { listings, units, value }, changed in place; starts empty
-- @param count how many items the listing holds
-- @param buyout the listing's buyout in copper
function PriceLedger.AddToTotals(totals, count, buyout)
    if type(count) ~= "number" or count <= 0 or type(buyout) ~= "number" or buyout <= 0 then
        return
    end
    totals.listings = (totals.listings or 0) + 1
    totals.units = (totals.units or 0) + count
    totals.value = (totals.value or 0) + buyout
end

--- Saves a scan's house totals as its day's: { dayKey, listings, units, value }, oldest first.
-- A later scan the same day replaces the day's totals, so each day keeps its last full scan.
-- @param house the house table; its daily list is made when missing
-- @param now when the scan ran
-- @param totals from AddToTotals, or nil to save nothing
local function RecordHouseDay(house, now, totals)
    if type(house.daily) ~= "table" then
        house.daily = {}
    end
    if type(totals) ~= "table" or (totals.listings or 0) <= 0 then
        return
    end
    local key = PriceLedger.DayKey(now)
    local daily = house.daily
    local entry = { key, totals.listings, totals.units, totals.value }
    if #daily > 0 and daily[#daily][1] == key then
        daily[#daily] = entry
    else
        daily[#daily + 1] = entry
    end
end

--- Remember, with the first day to keep worked out by the caller.
-- @param house the house table
-- @param itemID the item's id
-- @param unit unit price in copper
-- @param qty how many were listed at that price
-- @param now when the scan ran
-- @param oldest the first day key to keep
-- @param dayKeys the time -> day key cache for PruneScans
-- @return the item's row
local function RememberFrom(house, itemID, unit, qty, now, oldest, dayKeys)
    local row = house.items[itemID]
    if type(row) ~= "table" then
        row = {}
        house.items[itemID] = row
    end
    if type(row.days) ~= "table" then
        row.days = {}
    end

    AddToDays(row.days, unit, now)
    PruneDays(row.days, oldest)
    if type(row.scans) ~= "table" then
        row.scans = {}
    end
    row.scans[#row.scans + 1] = now
    row.scans[#row.scans + 1] = unit
    PruneScans(row.scans, oldest, dayKeys)

    row.unit = unit
    row.qty = qty
    row.seen = now
    return row
end

--- Saves one item's price from a scan: the latest price, the day summary and the scan.
-- Days older than DAYS_KEPT are dropped, and scans past SCANS_KEPT or that old.
-- @param house the house table
-- @param itemID the item's id
-- @param unit unit price in copper
-- @param qty how many were listed at that price
-- @param now when the scan ran
-- @return the item's row
function PriceLedger.Remember(house, itemID, unit, qty, now)
    return RememberFrom(house, itemID, unit, qty, now, OldestKept(now), {})
end

--- Saves one finished scan.
-- Items missing from `best` stay in the house with their old price, seen
-- time and name, so a later mouseover can still show the last known price,
-- but their days and scans older than DAYS_KEPT are dropped like everyone else's.
-- Also sets the house's scannedAt and the db's lastHouseKey.
-- @param db the saved table
-- @param houseKey key of the house that was scanned
-- @param best the lowest-price table from Consider
-- @param now when the scan ran
-- @param totals optional; the scan's listings, units and value from AddToTotals, saved as the
--   day's house totals
-- @return how many item prices were saved
function PriceLedger.Commit(db, houseKey, best, now, totals)
    local house = PriceLedger.EnsureHouse(db, houseKey)
    house.scannedAt = now
    local oldest = OldestKept(now)
    local dayKeys = {}
    local saved = 0
    for itemID, listing in pairs(best) do
        local unit = PriceLedger.UnitCopper(listing.buyout, listing.count)
        if unit > 0 then
            local row = RememberFrom(house, itemID, unit, listing.qty, now, oldest, dayKeys)
            -- A scan that didn't get the name keeps the one saved before.
            row.name = listing.name or row.name
            row.quality = listing.quality or row.quality
            saved = saved + 1
        end
    end
    for _, row in pairs(house.items) do
        if type(row) == "table" and row.seen ~= now then
            if type(row.days) == "table" then
                PruneDays(row.days, oldest)
            end
            if type(row.scans) == "table" then
                PruneScans(row.scans, oldest, dayKeys)
            end
        end
    end
    if type(totals) == "table" then
        -- Each item's units at its cheapest unit price: what the house holds at the prices
        -- buyers would pay first, not the sum of every asking price.
        local value = 0
        for _, listing in pairs(best) do
            value = value + PriceLedger.UnitCopper(listing.buyout, listing.count) * (listing.units or listing.qty or 0)
        end
        totals.value = value
    end
    RecordHouseDay(house, now, totals)
    PruneDays(house.daily, oldest)
    db.lastHouseKey = houseKey
    return saved
end

--- One day list from two: a day both have becomes one day (lowest low, highest high, the scans
-- added up and the average and spread of all of them), oldest first. Neither list is changed.
-- @param first a row's day list
-- @param second another row's day list
-- @return a new day list
local function MergeDays(first, second)
    local byKey, merged = {}, {}
    -- Not ipairs: it would stop at a nil first list.
    local lists = { first, second }
    for which = 1, 2 do
        local list = lists[which]
        for _, day in ipairs(type(list) == "table" and list or {}) do
            local have = byKey[day[1]]
            if have then
                local haveSum, haveSquares = DaySums(have)
                local daySum, daySquares = DaySums(day)
                have[2] = math.min(have[2], day[2])
                have[3] = math.max(have[3], day[3])
                have[4] = have[4] + day[4]
                have[5], have[6] = PriceLedger.DaySummary(have[2], have[3], have[4], haveSum + daySum,
                    haveSquares + daySquares)
            else
                local copy = { day[1], day[2], day[3], day[4], day[5], day[6] }
                byKey[day[1]] = copy
                merged[#merged + 1] = copy
            end
        end
    end
    table.sort(merged, function(a, b)
        return a[1] < b[1]
    end)
    return merged
end

--- One scan list from two: each scan time once, oldest first. Neither list is changed.
-- @param first a row's scan list (time, price, ...), or nil
-- @param second another row's scan list, or nil
-- @return a new scan list, or nil when neither row has one
local function MergeScans(first, second)
    if type(first) ~= "table" and type(second) ~= "table" then
        return nil
    end
    local byTime, scans = {}, {}
    -- Not ipairs: it would stop at a nil first list.
    local lists = { first, second }
    for which = 1, 2 do
        local list = lists[which]
        if type(list) == "table" then
            for index = 1, #list - 1, 2 do
                if not byTime[list[index]] then
                    byTime[list[index]] = true
                    scans[#scans + 1] = { list[index], list[index + 1] }
                end
            end
        end
    end
    table.sort(scans, function(a, b)
        return a[1] < b[1]
    end)
    local merged = {}
    for _, scan in ipairs(scans) do
        merged[#merged + 1] = scan[1]
        merged[#merged + 1] = scan[2]
    end
    return merged
end

--- Moves one house's items and daily totals into another, for two houses that are the same
-- auction house saved under two keys. An item in both gets one day list (see MergeDays), one
-- scan list (see MergeScans) and its latest price, count and seen time from whichever saw it last; its name and quality from
-- there too, or from the other when that has none. A day in both daily lists keeps the totals
-- of the house scanned last. Then both lists are pruned to the history length.
-- @param into the house that stays; changed in place
-- @param from the house that goes; its rows are moved, not copied
-- @return into
function PriceLedger.MergeHouse(into, from)
    if type(into.items) ~= "table" then
        into.items = {}
    end
    for itemID, row in pairs(type(from.items) == "table" and from.items or {}) do
        local have = into.items[itemID]
        if type(have) ~= "table" then
            into.items[itemID] = row
        elseif type(row) == "table" then
            local newer, older = row, have
            if (have.seen or 0) >= (row.seen or 0) then
                newer, older = have, row
            end
            have.days = MergeDays(have.days, row.days)
            have.scans = MergeScans(have.scans, row.scans)
            have.unit, have.qty, have.seen = newer.unit, newer.qty, newer.seen
            have.name = newer.name or older.name
            have.quality = newer.quality or older.quality
        end
    end

    local fromLater = (from.scannedAt or 0) >= (into.scannedAt or 0)
    local dailyByKey, daily = {}, {}
    local lists = fromLater and { into.daily, from.daily } or { from.daily, into.daily }
    -- Not ipairs: it would stop at a nil first list.
    for which = 1, 2 do
        local list = lists[which]
        for _, day in ipairs(type(list) == "table" and list or {}) do
            if dailyByKey[day[1]] then
                -- The later list wins the day.
                daily[dailyByKey[day[1]]] = day
            else
                daily[#daily + 1] = day
                dailyByKey[day[1]] = #daily
            end
        end
    end
    table.sort(daily, function(a, b)
        return a[1] < b[1]
    end)
    into.daily = daily

    into.scannedAt = math.max(into.scannedAt or 0, from.scannedAt or 0)
    if into.scannedAt == 0 then
        into.scannedAt = nil
    end
    if from.replicateAt and (into.replicateAt == nil or from.replicateAt > into.replicateAt) then
        into.replicateAt = from.replicateAt
    end
    if into.scannedAt then
        local oldest = OldestKept(into.scannedAt)
        local dayKeys = {}
        for _, row in pairs(into.items) do
            if type(row) == "table" and type(row.days) == "table" then
                PruneDays(row.days, oldest)
            end
            if type(row) == "table" and type(row.scans) == "table" then
                PruneScans(row.scans, oldest, dayKeys)
            end
        end
        PruneDays(into.daily, oldest)
    end
    return into
end

-- The house keys JoinUnknownRealm joined on the last load, so the addon can say so once.
PriceLedger.joined = {}

--- Joins each house saved under the unknown realm into the same side's house on the realm the
-- game last named, so scans saved while the game gave a blank realm name aren't a separate,
-- nearly empty history. The realm comes from homeRealm, or, before that was saved, from the
-- house keys when they name just one realm. With two or more named realms and no homeRealm the
-- houses are left apart: which realm they belong to can't be told.
-- @param db the saved table; changed in place
-- @return the list of keys houses were joined into (also kept in PriceLedger.joined)
function PriceLedger.JoinUnknownRealm(db)
    PriceLedger.joined = {}
    if db.homeRealm == nil then
        local only
        for key in pairs(db.houses) do
            local realm = string.match(key, "^[^|]*|(.*)$")
            if IsRealmName(realm) and realm ~= PriceLedger.UNKNOWN_REALM then
                if only ~= nil and only ~= realm then
                    return PriceLedger.joined
                end
                only = realm
            end
        end
        if only == nil then
            return PriceLedger.joined
        end
        db.homeRealm = only
    end
    if db.homeRealm == PriceLedger.UNKNOWN_REALM then
        return PriceLedger.joined
    end
    local moves = {}
    for key, house in pairs(db.houses) do
        local side, realm = string.match(key, "^([^|]*)|(.*)$")
        if realm == PriceLedger.UNKNOWN_REALM and type(house) == "table" then
            moves[#moves + 1] = { from = key, into = side .. "|" .. db.homeRealm }
        end
    end
    table.sort(moves, function(a, b)
        return a.from < b.from
    end)
    for _, move in ipairs(moves) do
        local from = db.houses[move.from]
        local into = db.houses[move.into]
        if type(into) == "table" then
            PriceLedger.MergeHouse(into, from)
        else
            db.houses[move.into] = from
        end
        db.houses[move.from] = nil
        if db.lastHouseKey == move.from then
            db.lastHouseKey = move.into
        end
        PriceLedger.joined[#PriceLedger.joined + 1] = move.into
    end
    return PriceLedger.joined
end

--- True for a history length the Settings tab offers.
-- @param days a value
-- @return true or false
function PriceLedger.IsHistoryChoice(days)
    for _, choice in ipairs(PriceLedger.HISTORY_CHOICES) do
        if days == choice then
            return true
        end
    end
    return false
end

--- Sets how many days of prices each item keeps, and saves it. A shorter length trims every
-- item's days and scans in every house right away, each house back from its own last scan.
-- @param db the saved table
-- @param days one of HISTORY_CHOICES; anything else changes nothing
-- @return the history length now in use
function PriceLedger.SetHistoryDays(db, days)
    if not PriceLedger.IsHistoryChoice(days) or type(db) ~= "table" then
        return PriceLedger.DAYS_KEPT
    end
    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    db.settings.historyDays = days
    PriceLedger.DAYS_KEPT = days
    for _, house in pairs(type(db.houses) == "table" and db.houses or {}) do
        if type(house) == "table" and type(house.items) == "table" and type(house.scannedAt) == "number" then
            local oldest = OldestKept(house.scannedAt)
            local dayKeys = {}
            for _, row in pairs(house.items) do
                if type(row) == "table" and type(row.days) == "table" then
                    PruneDays(row.days, oldest)
                end
                if type(row) == "table" and type(row.scans) == "table" then
                    PruneScans(row.scans, oldest, dayKeys)
                end
            end
            if type(house.daily) == "table" then
                PruneDays(house.daily, oldest)
            end
        end
    end
    return days
end

--- The price chart's view, saved in settings.
-- @param db the saved table, or nil
-- @return one of CHART_VIEWS; the first when none is saved
function PriceLedger.ChartView(db)
    local saved = type(db) == "table" and type(db.settings) == "table" and db.settings.chartView
    for _, view in ipairs(PriceLedger.CHART_VIEWS) do
        if saved == view then
            return view
        end
    end
    return PriceLedger.CHART_VIEWS[1]
end

--- Sets the price chart's view, and saves it.
-- @param db the saved table
-- @param view one of CHART_VIEWS; anything else changes nothing
-- @return the view now in use
function PriceLedger.SetChartView(db, view)
    for _, choice in ipairs(PriceLedger.CHART_VIEWS) do
        if view == choice and type(db) == "table" then
            if type(db.settings) ~= "table" then
                db.settings = {}
            end
            db.settings.chartView = view
        end
    end
    return PriceLedger.ChartView(db)
end

--- Rounds to the nearest whole number, halves up.
-- @param value a number
-- @return the rounded number
local function Round(value)
    return math.floor(value + 0.5)
end

--- How many days each window holds, in the order Stats reads them: the WINDOWS, then the widest
-- (DAYS_KEPT), then the baseline (BASELINE_DAYS). Rebuilt when any of those changes.
local windowLengths = {}
--- First day key of each window, for the scan time in startsFor. A full scan saves one time for
-- every item it saw, so Market and the tooltips reuse these instead of formatting dates per item.
local windowStarts, latestKeyFor, startsFor = {}, nil, nil

--- The 30-day window's length when enough history is kept, or nil.
-- @return LONG_WINDOW or nil
local function LongWindow()
    if PriceLedger.DAYS_KEPT >= PriceLedger.LONG_WINDOW then
        return PriceLedger.LONG_WINDOW
    end
    return nil
end

--- True when windowLengths still matches the settings, compared length by length, so a window
-- changed in place counts too.
-- @param windows PriceLedger.WINDOWS
-- @return true or false
local function LengthsCurrent(windows)
    local long = LongWindow()
    local count = #windows + (long and 1 or 0)
    if #windowLengths ~= count + 2 or windowLengths[count + 1] ~= PriceLedger.DAYS_KEPT
        or windowLengths[count + 2] ~= PriceLedger.BASELINE_DAYS then
        return false
    end
    for index = 1, #windows do
        if windowLengths[index] ~= windows[index] then
            return false
        end
    end
    return long == nil or windowLengths[count] == long
end

--- The window lengths for the current settings: the WINDOWS (then the 30-day one when that much
-- history is kept), the widest (DAYS_KEPT) and the baseline.
-- @return the list of lengths; the shown windows are the first #list - 2
local function WindowLengths()
    local windows = PriceLedger.WINDOWS
    if not LengthsCurrent(windows) then
        windowLengths = {}
        for index, length in ipairs(windows) do
            windowLengths[index] = length
        end
        windowLengths[#windowLengths + 1] = LongWindow()
        windowLengths[#windowLengths + 1] = PriceLedger.DAYS_KEPT
        windowLengths[#windowLengths + 1] = PriceLedger.BASELINE_DAYS
        -- New lengths need new first days.
        startsFor = nil
    end
    return windowLengths
end

--- How many price windows the details and tooltips show: 4, or 5 with the 30-day one.
-- @return the count
function PriceLedger.WindowCount()
    return #WindowLengths() - 2
end

--- The day key of a scan time and the first day key of each window back from it.
-- @param seen the latest scan's time() value
-- @param lengths from WindowLengths
-- @return the latest day key and the list of first day keys (shared: don't change it)
local function WindowStarts(seen, lengths)
    if seen ~= startsFor then
        windowStarts = {}
        for index, length in ipairs(lengths) do
            windowStarts[index] = PriceLedger.DayKey(seen - (length - 1) * SECONDS_PER_DAY)
        end
        latestKeyFor = PriceLedger.DayKey(seen)
        startsFor = seen
    end
    return latestKeyFor, windowStarts
end

-- Running totals per window, reused by every Stats call so a pass over thousands of items makes
-- no tables for them.
local totalScans, totalDays, totalSum, totalSquares, totalLow, totalHigh = {}, {}, {}, {}, {}, {}

--- Adds up a row's days into windows first..last in one walk over the days.
-- @param days a row's day list
-- @param latestKey the last day to count
-- @param starts first day key of each window
-- @param first the first window to add up
-- @param last the last window to add up
local function AddUpWindows(days, latestKey, starts, first, last)
    for index = first, last do
        totalScans[index], totalDays[index], totalSum[index], totalSquares[index] = 0, 0, 0, 0
        totalLow[index], totalHigh[index] = nil, nil
    end
    for _, day in ipairs(days) do
        local key = day[1]
        if key <= latestKey then
            local scans, low, high = day[4], day[2], day[3]
            local sum, squares = DaySums(day)
            for index = first, last do
                if key >= starts[index] then
                    totalScans[index] = totalScans[index] + scans
                    totalDays[index] = totalDays[index] + 1
                    totalSum[index] = totalSum[index] + sum
                    totalSquares[index] = totalSquares[index] + squares
                    totalLow[index] = math.min(totalLow[index] or low, low)
                    totalHigh[index] = math.max(totalHigh[index] or high, high)
                end
            end
        end
    end
end

--- Sets earlierScans, typical and spread from the baseline window's totals.
-- The baseline leaves the latest scan out, so it is not compared with itself.
-- @param target the table to set them on
-- @param unit the latest scan's price
-- @param base the baseline window's index in the totals
local function SetBaseline(target, unit, base)
    local count = totalScans[base] - 1
    target.earlierScans = math.max(0, count)
    target.typical, target.spread = nil, nil
    if count >= PriceLedger.TREND_MIN_SCANS then
        local sum = totalSum[base] - unit
        local mean = sum / count
        local variance = (totalSquares[base] - unit * unit - count * mean * mean) / (count - 1)
        target.typical = Round(mean)
        target.spread = math.sqrt(math.max(0, variance))
    end
end

--- True when a row has what Stats needs.
-- @param row an item row
-- @return true or false
local function HasStats(row)
    return type(row) == "table" and type(row.days) == "table" and #row.days > 0
        and type(row.unit) == "number" and type(row.seen) == "number"
end

--- Stats for one item, measured back from its latest scan's day.
-- Walks the row's days once for all windows.
-- @param row an item row with unit, seen and days
-- @return nil for a row with no days (or no unit or seen), or a table:
--   unit: latest price; seen: when it was seen
--   windows: for 1, 3, 7 and 14 days, { days, scans, low, high, avg }
--   scans, days, low, high: the 14-day window
--   earlierScans: scans in the 7-day window before the latest one
--   typical: average of those earlier scans, rounded, or nil with fewer
--     than TREND_MIN_SCANS of them
--   spread: their sample standard deviation, with typical
--   trend, trendPct, deal, dealPct: PriceLedger.Judge of the latest price
function PriceLedger.Stats(row)
    if not HasStats(row) then
        return nil
    end

    local lengths = WindowLengths()
    local latestKey, starts = WindowStarts(row.seen, lengths)
    local windowCount = #lengths - 2
    AddUpWindows(row.days, latestKey, starts, 1, windowCount + 2)

    local stats = { unit = row.unit, seen = row.seen, windows = {} }
    for index = 1, windowCount do
        local scans = totalScans[index]
        stats.windows[index] = {
            days = lengths[index],
            scans = scans,
            low = totalLow[index],
            high = totalHigh[index],
            avg = scans > 0 and Round(totalSum[index] / scans) or nil,
        }
    end
    local widest = windowCount + 1
    stats.scans, stats.days = totalScans[widest], totalDays[widest]
    stats.low, stats.high = totalLow[widest], totalHigh[widest]

    SetBaseline(stats, row.unit, windowCount + 2)

    local verdict = PriceLedger.Judge(stats, row.unit)
    stats.trend = verdict.trend
    stats.trendPct = verdict.trendPct
    stats.deal = verdict.deal
    stats.dealPct = verdict.dealPct
    return stats
end

--- Judges a price against an item's saved scans.
-- The price is the latest scan's price, or a live price from a search.
-- @param stats from PriceLedger.Stats, or nil
-- @param price unit price in copper
-- @return { trend, trendPct, deal, dealPct }. trend is "up", "down",
--   "flat" or nil (too few earlier scans). deal is true or false.
function PriceLedger.Judge(stats, price)
    local verdict = { deal = false }
    if type(stats) ~= "table" or type(price) ~= "number" or stats.typical == nil then
        return verdict
    end
    verdict.trendPct = (price - stats.typical) / stats.typical
    if verdict.trendPct >= PriceLedger.TREND_THRESHOLD then
        verdict.trend = "up"
    elseif verdict.trendPct <= -PriceLedger.TREND_THRESHOLD then
        verdict.trend = "down"
    else
        verdict.trend = "flat"
    end
    if (stats.earlierScans or 0) >= PriceLedger.DEAL_MIN_SCANS then
        local farUnder = price < stats.typical - PriceLedger.DEAL_SIGMAS * (stats.spread or 0)
        local wellUnder = price <= stats.typical * (1 - PriceLedger.DEAL_DROP)
        if farUnder and wellUnder then
            verdict.deal = true
            verdict.dealPct = (stats.typical - price) / stats.typical
        end
    end
    return verdict
end

--- Sums up one item's live listings from a search.
-- Nothing is saved.
-- @param listings list of { unitPrice, quantity }; a price of 0 or less is
--   a bid-only listing and is skipped
-- @return nil when nothing has a price, or
--   { low, atLow, total, listings }: lowest unit price, how many are up
--   at that price, how many are up in all, and how many listings
function PriceLedger.LowestListing(listings)
    local summary
    for _, listing in ipairs(listings) do
        local unit, quantity = listing[1], listing[2]
        if type(unit) == "number" and unit > 0 and type(quantity) == "number" and quantity > 0 then
            summary = summary or { atLow = 0, total = 0, listings = 0 }
            summary.total = summary.total + quantity
            summary.listings = summary.listings + 1
            if summary.low == nil or unit < summary.low then
                summary.low = unit
                summary.atLow = quantity
            elseif unit == summary.low then
                summary.atLow = summary.atLow + quantity
            end
        end
    end
    return summary
end

--- The price chart's data: one slot per calendar day, oldest first, ending on the day of the
-- latest scan. It starts at the oldest saved day, so it grows with the history: at least
-- CHART_MIN_DAYS days, at most DAYS_KEPT. Past CHART_MAX_BARS days, each slot holds 2 days (the
-- lower low and the higher high), counted back from the latest day, so the oldest slot may hold
-- only one. Reads the row's saved day summaries only.
-- @param days a row's day list ({ dayKey, low, high, ... } per day)
-- @param seen when the row's latest scan was
-- @return nil without days, or { slots, top, days, perBar }: slots[i] is { dayKey, low, high },
--   dayKey the newest day in the slot, low and high nil when none of its days had a scan; top is
--   the highest price in the slots; days is how many days the chart covers; perBar is 1 or 2
function PriceLedger.ChartDays(days, seen)
    if type(days) ~= "table" or #days == 0 or type(seen) ~= "number" then
        return nil
    end
    local byKey, oldestKey = {}, nil
    for _, day in ipairs(days) do
        byKey[day[1]] = day
        oldestKey = math.min(oldestKey or day[1], day[1])
    end
    -- Day keys back from the latest scan, as far as the history goes; the chart starts at the
    -- oldest saved day, with at least CHART_MIN_DAYS slots.
    local keys = {}
    for back = 0, PriceLedger.DAYS_KEPT - 1 do
        keys[back + 1] = PriceLedger.DayKey(seen - back * SECONDS_PER_DAY)
    end
    local count = PriceLedger.CHART_MIN_DAYS
    for index = #keys, 1, -1 do
        if keys[index] >= oldestKey then
            count = math.max(count, index)
            break
        end
    end
    count = math.min(count, #keys)
    local perBar = math.ceil(count / PriceLedger.CHART_MAX_BARS)
    local chart = { slots = {}, top = 0, days = count, perBar = perBar }
    for bar = math.ceil(count / perBar) - 1, 0, -1 do
        local slot = { dayKey = keys[bar * perBar + 1] }
        for back = bar * perBar, math.min(count, (bar + 1) * perBar) - 1 do
            local day = byKey[keys[back + 1]]
            if day then
                slot.low = math.min(slot.low or day[2], day[2])
                slot.high = math.max(slot.high or day[3], day[3])
                chart.top = math.max(chart.top, day[3])
            end
        end
        chart.slots[#chart.slots + 1] = slot
    end
    return chart
end

--- An item's saved scans as chart slots: one per scan, oldest first, with at least
-- CHART_MIN_DAYS slots (empty ones first) so a new item's few bars aren't drawn full width.
-- Reads the row's scan list only.
-- @param scans a row's scan list (time, price, time, price, ...), or nil
-- @return nil without scans, or { slots, top, count }: a filled slot is { time, dayKey, low, high }
--   with low and high both the scan's price, an empty one is {}; top is the highest price and
--   count how many scans there are
function PriceLedger.ChartScans(scans)
    if type(scans) ~= "table" or #scans < 2 then
        return nil
    end
    local count = math.floor(#scans / 2)
    local chart = { slots = {}, top = 0, count = count }
    for _ = count + 1, PriceLedger.CHART_MIN_DAYS do
        chart.slots[#chart.slots + 1] = {}
    end
    for index = 1, 2 * count - 1, 2 do
        local time, price = scans[index], scans[index + 1]
        chart.slots[#chart.slots + 1] = { time = time, dayKey = PriceLedger.DayKey(time), low = price, high = price }
        chart.top = math.max(chart.top, price)
    end
    return chart
end

--- When a scan chart's scans were, for its hover tip.
-- @param chart from ChartScans, or nil
-- @return "first to last" as month/day and time, just the time for one scan, or nil
function PriceLedger.ScanSpanText(chart)
    if type(chart) ~= "table" or type(chart.slots) ~= "table" then
        return nil
    end
    local first, last
    for _, slot in ipairs(chart.slots) do
        if slot.time then
            first = first or slot.time
            last = slot.time
        end
    end
    if first == nil then
        return nil
    end
    if first == last then
        return FormatStamp(first)
    end
    return FormatStamp(first) .. " to " .. FormatStamp(last)
end

--- The middle value of a list (the mean of the two middle ones for an even count).
-- Sorts the list in place, so pass one made for the purpose.
-- @param list numbers, at least one
-- @return the median
local function Median(list)
    table.sort(list)
    local count = #list
    if count % 2 == 1 then
        return list[(count + 1) / 2]
    end
    return (list[count / 2] + list[count / 2 + 1]) / 2
end

--- A straight line through a price chart's bars, its normal range and a projection for the next slot,
-- like the house overview's, but fit so one odd listing can't tilt it: cheapest prices jump
-- whenever one seller lists low, which pulls a least-squares line a long way. The slope is the
-- median of the slopes between every two bars (the Theil-Sen line), the line goes through the
-- median of what is left, and the range is the median distance from the line, scaled to read
-- like one standard deviation. x is the slot number, so an empty day counts on the Days view and
-- the Scans view goes scan by scan. Pure: reads the slots only.
-- @param slots chart slots from ChartDays or ChartScans; a slot without `low` is skipped
-- @return nil under CHART_FIT_MIN_POINTS bars, or a table:
--   points: bars used; first: the first slot with a bar
--   slope, intercept, fit(x): the line at slot x
--   spread: the normal range on each side of the line, 0 when most bars sit on it
--   estimate: the line at the slot after the last, in whole copper, when above 0; else nil
function PriceLedger.ChartFit(slots)
    if type(slots) ~= "table" then
        return nil
    end
    local xs, ys = {}, {}
    for index, slot in ipairs(slots) do
        if type(slot.low) == "number" then
            xs[#xs + 1], ys[#ys + 1] = index, slot.low
        end
    end
    local points = #xs
    if points < PriceLedger.CHART_FIT_MIN_POINTS then
        return nil
    end
    local slopes = {}
    for i = 1, points - 1 do
        for j = i + 1, points do
            slopes[#slopes + 1] = (ys[j] - ys[i]) / (xs[j] - xs[i])
        end
    end
    local slope = Median(slopes)
    local offsets = {}
    for i = 1, points do
        offsets[i] = ys[i] - slope * xs[i]
    end
    local intercept = Median(offsets)
    local distances = {}
    for i = 1, points do
        distances[i] = math.abs(ys[i] - (intercept + slope * xs[i]))
    end
    local result = {
        points = points,
        first = xs[1],
        slope = slope,
        intercept = intercept,
        fit = function(x)
            return intercept + slope * x
        end,
        spread = PriceLedger.ROBUST_SPREAD_SCALE * Median(distances),
    }
    local estimate = Round(intercept + slope * (#slots + 1))
    if estimate > 0 then
        result.estimate = estimate
    end
    return result
end

-- A price chart's axis stops at this many times the median low (or the top of the line's normal
-- range, if higher), so one far-off day or scan doesn't flatten every other bar.
PriceLedger.CHART_CAP_MEDIAN = 3

--- Where a price chart's axis may stop: the higher of CHART_CAP_MEDIAN x the median low and the
-- top of the line's normal range, in whole copper. Bars above it are drawn cut at the top.
-- @param slots chart slots from ChartDays or ChartScans
-- @param fit from ChartFit for these slots, or nil
-- @param last the last slot drawn (the projection's, when there is one)
-- @return the cap, or nil without a fit (too few bars to tell what is far off)
function PriceLedger.ChartCap(slots, fit, last)
    if type(slots) ~= "table" or fit == nil then
        return nil
    end
    local lows = {}
    for _, slot in ipairs(slots) do
        if type(slot.low) == "number" then
            lows[#lows + 1] = slot.low
        end
    end
    return math.ceil(math.max(PriceLedger.CHART_CAP_MEDIAN * Median(lows),
        fit.fit(fit.first) + fit.spread, fit.fit(last) + fit.spread))
end

--- A whole number with commas between thousands, like 1,234,567.
-- @param number a number; rounded to whole
-- @return the text
function PriceLedger.Thousands(number)
    local text = tostring(math.floor(math.abs(number) + 0.5))
    local grouped = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    grouped = grouped:gsub("^,", "")
    return (number < 0 and "-" or "") .. grouped
end

--- The house overview: how many items each day's scans saw, with the day's totals, and a
-- straight-line fit through the days that had scans. Reads saved data only.
-- One slot per calendar day, oldest first, ending on the day of the house's last scan; it starts
-- at the oldest day with a scan, with at least CHART_MIN_DAYS slots and at most DAYS_KEPT or
-- CHART_MAX_BARS, whichever is fewer (a 60-day history shows its last 30 days here).
-- @param house a house table, or nil
-- @return nil before any scan, or a table:
--   slots[i] = { dayKey, items, listings, units, value }; items is nil on a day with no scan,
--     and the totals are nil on days saved before totals were kept
--   scanDays: days with a scan; mean, low, top: of their item counts
--   slope, intercept, fit(i): the least-squares line through (slot, items), from 2 days
--   residual: the sample standard deviation around that line, from 3 days
--   trendPct: slope as a share of the mean, per day
--   projection: the line at the next day, rounded, from OVERVIEW_MIN_DAYS days
function PriceLedger.HouseOverview(house)
    if type(house) ~= "table" or type(house.items) ~= "table" or type(house.scannedAt) ~= "number" then
        return nil
    end
    local counts = {}
    for _, row in pairs(house.items) do
        if type(row) == "table" and type(row.days) == "table" then
            for _, day in ipairs(row.days) do
                counts[day[1]] = (counts[day[1]] or 0) + 1
            end
        end
    end
    local totals = {}
    for _, entry in ipairs(type(house.daily) == "table" and house.daily or {}) do
        totals[entry[1]] = entry
    end

    local keys = {}
    for back = 0, math.min(PriceLedger.DAYS_KEPT, PriceLedger.CHART_MAX_BARS) - 1 do
        keys[back + 1] = PriceLedger.DayKey(house.scannedAt - back * SECONDS_PER_DAY)
    end
    local count = PriceLedger.CHART_MIN_DAYS
    for index = #keys, 1, -1 do
        if counts[keys[index]] then
            count = math.max(count, index)
            break
        end
    end
    count = math.min(count, #keys)

    local overview = { slots = {}, scanDays = 0 }
    local sumX, sumY, sumXX, sumXY = 0, 0, 0, 0
    for back = count - 1, 0, -1 do
        local key = keys[back + 1]
        local day = totals[key]
        local slot = { dayKey = key, items = counts[key] }
        if day then
            slot.listings, slot.units, slot.value = day[2], day[3], day[4]
        end
        overview.slots[#overview.slots + 1] = slot
        local items = slot.items
        if items then
            local x = #overview.slots
            overview.scanDays = overview.scanDays + 1
            sumX, sumY, sumXX, sumXY = sumX + x, sumY + items, sumXX + x * x, sumXY + x * items
            overview.low = math.min(overview.low or items, items)
            overview.top = math.max(overview.top or items, items)
        end
    end
    local n = overview.scanDays
    if n == 0 then
        return nil
    end
    overview.mean = sumY / n
    if n >= 2 then
        local slope = (n * sumXY - sumX * sumY) / (n * sumXX - sumX * sumX)
        local intercept = (sumY - slope * sumX) / n
        overview.slope, overview.intercept = slope, intercept
        overview.fit = function(x)
            return intercept + slope * x
        end
        overview.trendPct = overview.mean > 0 and slope / overview.mean or 0
    end
    if n >= 3 then
        local squares = 0
        for x, slot in ipairs(overview.slots) do
            if slot.items then
                local off = slot.items - overview.fit(x)
                squares = squares + off * off
            end
        end
        overview.residual = math.sqrt(squares / (n - 2))
    end
    if n >= PriceLedger.OVERVIEW_MIN_DAYS then
        overview.projection = math.max(0, Round(overview.fit(#overview.slots + 1)))
    end
    return overview
end


--- Price Check: the saved items whose name holds the text, ignoring case. Names that start with
-- the text come first, then the rest, each A to Z. Reads saved data only; an item scanned before
-- names were saved has none yet and can't be found by name.
-- @param house a house table, or nil
-- @param text what the player typed; under 2 letters finds nothing
-- @param limit optional; at most this many (default 100)
-- @return list of { itemID, name, quality }, and how many matched in all (more than the list
--   holds when the limit cut it)
function PriceLedger.FindByName(house, text, limit)
    local found = {}
    if type(house) ~= "table" or type(house.items) ~= "table" or type(text) ~= "string" then
        return found, 0
    end
    local needle = text:lower():match("^%s*(.-)%s*$")
    if #needle < 2 then
        return found, 0
    end
    for itemID, row in pairs(house.items) do
        if type(row) == "table" and type(row.name) == "string" then
            local name = row.name:lower()
            local at = name:find(needle, 1, true)
            if at then
                found[#found + 1] = { itemID = itemID, name = row.name, quality = row.quality, starts = at == 1 }
            end
        end
    end
    table.sort(found, function(a, b)
        if a.starts ~= b.starts then
            return a.starts
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.itemID < b.itemID
    end)
    local total = #found
    limit = limit or 100
    for index = total, limit + 1, -1 do
        found[index] = nil
    end
    return found, total
end

--- A sorted copy of a list, by one value per item: a column click in the window. Items with no
-- value go last either way, and equal values keep their order, so sorting is stable.
-- @param list the items; left as it is
-- @param valueOf function(item) -> a number or a string, or nil when unknown
-- @param ascending true for low to high (A to Z), false for high to low
-- @return a new list
function PriceLedger.SortList(list, valueOf, ascending)
    local keyed = {}
    for index, item in ipairs(list) do
        keyed[index] = { item = item, value = valueOf(item), index = index }
    end
    table.sort(keyed, function(a, b)
        if a.value == nil or b.value == nil then
            if (a.value == nil) ~= (b.value == nil) then
                return b.value == nil
            end
            return a.index < b.index
        end
        if a.value ~= b.value then
            if ascending then
                return a.value < b.value
            end
            return a.value > b.value
        end
        return a.index < b.index
    end)
    local sorted = {}
    for index, entry in ipairs(keyed) do
        sorted[index] = entry.item
    end
    return sorted
end

--- Sorts market entries by how far the price moved, then by name and item id.
-- @param list entries from PriceLedger.Market, sorted in place
-- @param biggestRiseFirst true for the highest trendPct first, false for the lowest
local function SortByMove(list, biggestRiseFirst)
    table.sort(list, function(a, b)
        if a.trendPct ~= b.trendPct then
            if biggestRiseFirst then
                return a.trendPct > b.trendPct
            end
            return a.trendPct < b.trendPct
        end
        if (a.name or "") ~= (b.name or "") then
            return (a.name or "") < (b.name or "")
        end
        return a.itemID < b.itemID
    end)
end

--- Judges a saved row's last price against its own baseline window, as Stats does, adding up
-- only that one window.
-- @param row a saved item row with stats (HasStats)
-- @param baseline a reused table; holds the baseline (typical, ...) afterwards
-- @param base the baseline window's index
-- @return the verdict (PriceLedger.Judge)
local function JudgeSaved(row, baseline, base)
    local latestKey, starts = WindowStarts(row.seen, WindowLengths())
    AddUpWindows(row.days, latestKey, starts, base, base)
    SetBaseline(baseline, row.unit, base)
    return PriceLedger.Judge(baseline, row.unit)
end

--- The Market tab's three lists, from the items the house's last scan saw.
-- Reads saved data only. Items missing from the last scan are left out.
-- @param house a house table, or nil
-- @return { scannedAt, deals, drops, rises }; each list holds entries
--   { itemID, name, quality, unit, qty, typical, trendPct, deal }. Deals are
--   the deals, most under the typical price first; drops are every item
--   trending down (deals included), biggest drop first; rises are items
--   trending up, biggest rise first.
function PriceLedger.Market(house)
    local market = { deals = {}, drops = {}, rises = {} }
    if type(house) ~= "table" or type(house.items) ~= "table" then
        return market
    end
    market.scannedAt = house.scannedAt
    -- Only the baseline window matters here, so this adds up that one window and judges the
    -- price, the same way Stats does, without building the other windows.
    local base = #WindowLengths()
    local baseline = {}
    for itemID, row in pairs(house.items) do
        if HasStats(row) and row.seen == house.scannedAt then
            local verdict = JudgeSaved(row, baseline, base)
            local listed = verdict.deal or verdict.trend == "down" or verdict.trend == "up"
            if listed then
                local entry = {
                    itemID = itemID, name = row.name, quality = row.quality, unit = row.unit,
                    qty = row.qty, typical = baseline.typical, trendPct = verdict.trendPct, deal = verdict.deal,
                }
                if entry.deal then
                    market.deals[#market.deals + 1] = entry
                end
                if verdict.trend == "down" then
                    market.drops[#market.drops + 1] = entry
                elseif verdict.trend == "up" then
                    market.rises[#market.rises + 1] = entry
                end
            end
        end
    end
    SortByMove(market.deals, false)
    SortByMove(market.drops, false)
    SortByMove(market.rises, true)
    return market
end

--- The Market tab's Favorites view: every starred item this house has saved, by name, from
-- saved scans only. An item missing from the last scan still shows, with its last price (seen
-- says when); one the house never saved has nothing to show and is left out.
-- @param house a saved house, or nil
-- @param favorites the saved copy of Blizzard's stars, { [itemID] = true }
-- @return list of entries { itemID, name, quality, unit, qty, seen, typical, trendPct, deal }
function PriceLedger.FavoriteEntries(house, favorites)
    local entries = {}
    if type(house) ~= "table" or type(house.items) ~= "table" or type(favorites) ~= "table" then
        return entries
    end
    local base = #WindowLengths()
    local baseline = {}
    for itemID in pairs(favorites) do
        local row = house.items[itemID]
        if type(row) == "table" and type(row.unit) == "number" then
            local entry = { itemID = itemID, name = row.name, quality = row.quality, unit = row.unit, qty = row.qty,
                seen = row.seen }
            if HasStats(row) then
                local verdict = JudgeSaved(row, baseline, base)
                entry.typical, entry.trendPct, entry.deal = baseline.typical, verdict.trendPct, verdict.deal
            end
            entries[#entries + 1] = entry
        end
    end
    table.sort(entries, function(a, b)
        local nameA, nameB = a.name or "", b.name or ""
        if nameA ~= nameB then
            return nameA < nameB
        end
        return a.itemID < b.itemID
    end)
    return entries
end

--- A house key as people read it: its side, "Horde|Realm" becomes "Horde", and a goblin
-- house (saved as "Neutral") is "Goblin". The realm is left out: the player knows it, and it
-- would show in every screenshot of the window.
-- @param key a house key
-- @return the label; "" for a non-string, the key itself when it has no "|"
function PriceLedger.HouseLabel(key)
    if type(key) ~= "string" then
        return ""
    end
    local side = string.match(key, "^([^|]*)|") or key
    if side == "Neutral" then
        return "Goblin"
    end
    return side
end

--- The Scan button's text: "Scan" when a scan is allowed, otherwise the wait, like
-- "Scan (12m)" (minutes rounded up) or "Scan (45s)" under a minute.
-- @param wait seconds until the next scan is allowed
-- @return the text
function PriceLedger.ScanButtonText(wait)
    if type(wait) ~= "number" or wait <= 0 then
        return "Scan"
    end
    wait = math.ceil(wait)
    if wait >= 60 then
        return string.format("Scan (%dm)", math.ceil(wait / 60))
    end
    return string.format("Scan (%ds)", wait)
end

--- Seconds left before the next full scan is allowed.
-- @param replicateAt when the last full-scan request went out, or nil
-- @param now the current time()
-- @return seconds to wait, 0 when a scan is allowed now
function PriceLedger.SecondsUntil(replicateAt, now)
    if type(replicateAt) ~= "number" or type(now) ~= "number" then
        return 0
    end
    local left = PriceLedger.SCAN_INTERVAL - (now - replicateAt)
    if left < 0 then
        return 0
    end
    return left
end

--- An item's saved price at one house.
-- Only that house is read: tooltips show the player's own faction's prices, and the window
-- the house that is open, never another side's.
-- @param db the saved table
-- @param itemID the item's id
-- @param homeKey the house to read
-- @return nil when that house has no price for it, or { unit, qty, seen, scannedAt, stats, days,
--   scans }
function PriceLedger.Lookup(db, itemID, homeKey)
    if type(db) ~= "table" or type(db.houses) ~= "table" then
        return nil
    end
    if type(itemID) ~= "number" then
        return nil
    end

    --- The house and the item's priced row for a house key, or nil.
    local function RowFrom(key)
        if type(key) ~= "string" then
            return nil
        end
        local house = db.houses[key]
        if type(house) ~= "table" or type(house.items) ~= "table" then
            return nil
        end
        local row = house.items[itemID]
        if type(row) ~= "table" or type(row.unit) ~= "number" or row.unit <= 0 then
            return nil
        end
        return house, row
    end

    local house, row = RowFrom(homeKey)
    if row then
        return {
            unit = row.unit,
            qty = row.qty,
            seen = row.seen,
            scannedAt = house.scannedAt,
            stats = PriceLedger.Stats(row),
            days = row.days,
            scans = row.scans,
        }
    end
    return nil
end

-- Game icons, checked in the Forever client. |A...|a is the game's atlas
-- markup: name, height, width, x and y offset, then an optional tint.
local ARROW_UP = "NPE_ArrowUp"
local ARROW_DOWN = "NPE_ArrowDown"
local RED = { 255, 32, 32, "ff2020" }
local GREEN = { 32, 255, 32, "20ff20" }
PriceLedger.DEAL_ICON = "|A:Bonus-Objective-Star:16:16:0:0|a"
-- On a tooltip's price line when a vendor pays more than the house would after its cut (orange).
PriceLedger.VENDOR_MARK = "|cffff8000vendor pays more|r"

--- The Sell tab's advice in plain words, from the lowest listing's verdict. It says what the
-- numbers on the tab mean; it never suggests or sets a price.
-- @param verdict PriceLedger.Judge of the lowest listing, or nil
-- @param listed false when no one else is selling the item
-- @return the advice line
function PriceLedger.SellAdvice(verdict, listed)
    if listed == false then
        return "No one else is selling it right now, so you set the price."
    end
    if type(verdict) ~= "table" or verdict.trend == nil then
        return "Not enough saved prices for advice yet."
    end
    if verdict.deal then
        return PriceLedger.DEAL_ICON .. " The lowest is far under its 7-day average. Waiting may sell for more."
    elseif verdict.trend == "up" then
        return "Prices are high today. A good time to sell."
    elseif verdict.trend == "down" then
        return "Prices are low today. Waiting may sell for more."
    end
    return "Prices are about normal today."
end

--- Arrow and percent for a trend, colored for who is looking.
-- @param stats from PriceLedger.Stats, or a table with trend and trendPct
-- @param view "buyer" (up is red, down is green) or "seller" (the reverse)
-- @return markup like an arrow then "+12%", or "" for flat or no trend
function PriceLedger.TrendText(stats, view)
    if type(stats) ~= "table" or (stats.trend ~= "up" and stats.trend ~= "down") then
        return ""
    end
    local rising = stats.trend == "up"
    local good = (view == "seller") == rising
    local color = good and GREEN or RED
    local percent = math.floor(math.abs(stats.trendPct) * 100 + 0.5)
    if not rising then
        -- A price can't fall 100% without being free: 99.9% rounds to -100%, so show -99%.
        percent = math.min(percent, 99)
    end
    return string.format("|A:%s:14:14:0:0:%d:%d:%d|a|cff%s%s%d%%|r",
        rising and ARROW_UP or ARROW_DOWN, color[1], color[2], color[3],
        color[4], rising and "+" or "-", percent)
end

--- Grey "steady +3%" for a price within the trend threshold of its 7-day average.
-- This way a quiet price does not look like missing data.
-- @param verdict from PriceLedger.Judge
-- @return the markup, or "" when the trend is up, down or not known yet
function PriceLedger.SteadyText(verdict)
    if type(verdict) ~= "table" or verdict.trend ~= "flat" or type(verdict.trendPct) ~= "number" then
        return ""
    end
    local percent = math.floor(math.abs(verdict.trendPct) * 100 + 0.5)
    if percent == 0 then
        return "|cff9d9d9dsteady|r"
    end
    return string.format("|cff9d9d9dsteady %s%d%%|r", verdict.trendPct < 0 and "-" or "+", percent)
end

-- Buying (Purchase.lua). Pure helpers: nothing here sends anything or calls the game.

-- Like Blizzard's buy window: a quote over 5% above the listings' price is refused.
PriceLedger.QUOTE_RISE_LIMIT = 1.05

--- The house's listings of one item, ready to buy from: the player's own items and bid-only
-- or empty listings left out, cheapest first (equal prices keep the house's order), each with
-- how many are up to and including it.
-- @param listings list of { unit = copper per unit, quantity, own = how many are the player's
--   (a number; true means all) }, plus any other fields, which are copied
-- @return a new list of new tables, each with quantity less own and upTo added; and how many
--   of the player's own items were left out
function PriceLedger.BuyRows(listings)
    local rows, ownCount = {}, 0
    for index, listing in ipairs(listings) do
        local quantity = type(listing.quantity) == "number" and listing.quantity or 0
        local own = listing.own == true and quantity or math.min(quantity, tonumber(listing.own) or 0)
        ownCount = ownCount + own
        if type(listing.unit) == "number" and listing.unit > 0 and quantity - own > 0 then
            local row = {}
            for key, value in pairs(listing) do
                row[key] = value
            end
            row.quantity, row.order = quantity - own, index
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b)
        if a.unit ~= b.unit then
            return a.unit < b.unit
        end
        return a.order < b.order
    end)
    local upTo = 0
    for _, row in ipairs(rows) do
        upTo = upTo + row.quantity
        row.upTo, row.order = upTo, nil
    end
    return rows, ownCount
end

--- What buying a number of an item costs, cheapest listings first, as the house fills it.
-- @param rows from PriceLedger.BuyRows
-- @param quantity how many to buy
-- @return { total, count, top }: copper in all, how many that buys (less than asked when fewer
--   are up), and the highest unit price paid (nil when nothing)
function PriceLedger.FillCost(rows, quantity)
    local cost = { total = 0, count = 0 }
    for _, row in ipairs(rows) do
        local left = quantity - cost.count
        if left <= 0 then
            break
        end
        local take = math.min(left, row.quantity)
        cost.total = cost.total + take * row.unit
        cost.count = cost.count + take
        cost.top = row.unit
    end
    return cost
end

--- How a price to pay compares with the item's 7-day average, in words.
-- @param stats from PriceLedger.Stats, or nil
-- @param unit the copper per unit to pay
-- @return text like "42% above the 7-day average" and its tone ("high", "low" or "usual"), or
--   nil without saved prices
function PriceLedger.BuyWarning(stats, unit)
    local verdict = PriceLedger.Judge(stats, unit)
    if verdict.trendPct == nil then
        return nil, nil
    end
    local percent = math.floor(math.abs(verdict.trendPct) * 100 + 0.5)
    if verdict.trend == "up" then
        return percent .. "% above the 7-day average", "high"
    elseif verdict.trend == "down" then
        return percent .. "% below the 7-day average", "low"
    end
    return "about the 7-day average", "usual"
end

--- The buy warning in color: red above, green below, grey about the average.
-- @param stats from PriceLedger.Stats, or nil
-- @param unit the copper per unit to pay
-- @return the markup, or "" without saved prices
function PriceLedger.BuyWarningText(stats, unit)
    local text, tone = PriceLedger.BuyWarning(stats, unit)
    if text == nil then
        return ""
    end
    local color = tone == "high" and RED[4] or tone == "low" and GREEN[4] or "9d9d9d"
    return "|cff" .. color .. text .. "|r"
end

--- Checks the house's quote for a commodity buy against what the listings showed.
-- @param estimate copper the listings said, from FillCost
-- @param quote copper the house quoted for the same number
-- @return "ok", "rose" (more, needs another look) or "too high" (over QUOTE_RISE_LIMIT); and
--   the rise in copper (0 or more)
function PriceLedger.QuoteCheck(estimate, quote)
    local rise = math.max(0, quote - estimate)
    if quote > estimate * PriceLedger.QUOTE_RISE_LIMIT then
        return "too high", rise
    elseif rise > 0 then
        return "rose", rise
    end
    return "ok", 0
end

local TIME_LEFT = { [0] = "< 30m", [1] = "30m-2h", [2] = "2-12h", [3] = "12-48h" }

--- A listing's time left as short text.
-- @param band an Enum.AuctionHouseTimeLeftBand value (0 short to 3 very long)
-- @return text like "2-12h", or "" for anything else
function PriceLedger.TimeLeftText(band)
    return TIME_LEFT[band] or ""
end

--- A count and a word, with an "s" unless the count is 1.
-- @param count a number
-- @param word the singular word
-- @return text like "1 scan" or "3 scans"
local function Plural(count, word)
    if count == 1 then
        return count .. " " .. word
    end
    return PriceLedger.Thousands(count) .. " " .. word .. "s"
end

--- A price range like "95s - 1g 40s", or one price when the low and high match.
-- @param stats a table with low and high
-- @param coinText function(copper) -> money text
-- @return the range text
function PriceLedger.RangeText(stats, coinText)
    local range = coinText(stats.low)
    if stats.high ~= stats.low then
        range = range .. " - " .. coinText(stats.high)
    end
    return range
end

--- How many scans over how many days, like "9 scans over 6 days".
-- @param stats a table with scans and days
-- @return the text
function PriceLedger.CountText(stats)
    return Plural(stats.scans, "scan") .. " over " .. Plural(stats.days, "day")
end

--- How many are up in how many listings, like "7 in 2 listings".
-- @param summary from PriceLedger.LowestListing
-- @return the text
function PriceLedger.ListingText(summary)
    return PriceLedger.Thousands(summary.total) .. " in " .. Plural(summary.listings, "listing")
end

local RangeText = PriceLedger.RangeText

--- One window as a { left, right } line.
-- Left is like "3 days, 3 scans"; right is like "avg 105c (100c - 115c)",
-- or just the price when low and high match.
-- @param window one entry of the Stats windows list
-- @param coinText function(copper) -> money text
-- @return { left, right }
-- From this many copper (1 gold) up, the day lines leave out the copper: it is a rounding error
-- at that size, so a line never shows more than two coins and reads easier.
PriceLedger.LINE_COPPER_BELOW = COPPER_PER_GOLD

--- A coin writer for the day lines: amounts of LINE_COPPER_BELOW and up rounded to the silver.
-- @param coinText function(copper) -> money text
-- @return function(copper) -> money text
local function LineCoins(coinText)
    return function(copper)
        if type(copper) == "number" and copper >= PriceLedger.LINE_COPPER_BELOW then
            copper = math.floor(copper / COPPER_PER_SILVER + 0.5) * COPPER_PER_SILVER
        end
        return coinText(copper)
    end
end

local function WindowLine(window, coinText)
    coinText = LineCoins(coinText)
    local right = coinText(window.avg)
    if window.low ~= window.high then
        right = "avg " .. right .. " (" .. RangeText(window, coinText) .. ")"
    end
    return { left = Plural(window.days, "day") .. ", " .. Plural(window.scans, "scan"), right = right }
end

--- The saved stats for the Buy details block and the Sell tab.
-- One line per window (1, 3, 7 and 14 days, always all four so each keeps its
-- place), then the std dev of the earlier scans. A window with no scans beyond
-- the one before it says so in grey instead of repeating the same numbers.
-- @param stats from PriceLedger.Stats
-- @param coinText function(copper) -> money text
-- @return a list of { left, right }, or nil without stats
function PriceLedger.WindowLines(stats, coinText)
    if type(stats) ~= "table" or type(stats.windows) ~= "table" or type(coinText) ~= "function" then
        return nil
    end
    local lines = {}
    local previous
    for _, window in ipairs(stats.windows) do
        local line = WindowLine(window, coinText)
        if previous and window.scans == previous.scans then
            line.right = "|cff9d9d9dsame as " .. Plural(previous.days, "day") .. "|r"
        end
        lines[#lines + 1] = line
        previous = window
    end
    local spread
    if stats.spread ~= nil and Round(stats.spread) < 1 then
        -- The earlier scans all had the same price.
        spread = "none"
    elseif stats.spread ~= nil then
        spread = LineCoins(coinText)(Round(stats.spread))
    else
        spread = "after " .. Plural(PriceLedger.TREND_MIN_SCANS - (stats.earlierScans or 0), "more scan")
    end
    lines[#lines + 1] = { left = "Std dev, earlier scans", right = spread }
    return lines
end

--- What the house would pay for one after its cut, when a vendor pays more, or nil.
-- @param info from PriceLedger.Lookup, with vendor (copper each) and cut (nil: 5% is assumed)
-- @return copper after the cut, or nil
local function VendorPaysMore(info)
    if type(info.vendor) ~= "number" or info.vendor <= 0 then
        return nil
    end
    local afterCut = PriceLedger.AfterCut(info.unit, info.cut or 0.05)
    if afterCut < info.vendor then
        return afterCut
    end
    return nil
end

--- Tooltip lines for one item.
-- @param info from PriceLedger.Lookup; optional vendor (what a vendor pays for one) and cut (the
--   house's cut) mark an item a vendor pays more for
-- @param coinText function(copper) -> money text
-- @param showDetails true adds the 1/3/7/14-day rows, std dev and deal
-- @return nil, or a list of { left, right }. A line with a right side
--   is a two-column line.
function PriceLedger.TooltipLines(info, coinText, showDetails)
    if type(info) ~= "table" or type(info.unit) ~= "number" then
        return nil
    end
    if type(coinText) ~= "function" then
        return nil
    end

    local stats = info.stats
    local text = "HouseLedger  " .. coinText(info.unit)
    local trend = PriceLedger.TrendText(stats, "buyer")
    if trend ~= "" then
        text = text .. "  " .. trend
    end
    if type(stats) == "table" and stats.deal then
        text = text .. "  " .. PriceLedger.DEAL_ICON
    end
    local stale = type(info.scannedAt) == "number"
        and type(info.seen) == "number"
        and info.seen < info.scannedAt
    if stale then
        text = text .. "  last seen " .. FormatStamp(info.seen)
    end
    local afterCut = VendorPaysMore(info)
    if afterCut then
        text = text .. "  " .. PriceLedger.VENDOR_MARK
    end

    local lines = { { left = text } }
    -- The amounts behind the mark, with the other detail lines (last).
    local vendorLine = afterCut and { left = "Vendor pays more",
        right = coinText(info.vendor) .. " (here " .. coinText(afterCut) .. " after the cut)" }
    if not showDetails or type(stats) ~= "table" then
        if showDetails and vendorLine then
            lines[#lines + 1] = vendorLine
        end
        return lines
    end

    -- One row per window; a window with no scans beyond the last row's
    -- would only repeat it.
    local shown = 0
    for _, window in ipairs(stats.windows) do
        if window.scans > shown then
            shown = window.scans
            lines[#lines + 1] = WindowLine(window, coinText)
        end
    end
    if stats.spread and Round(stats.spread) >= 1 then
        lines[#lines + 1] = { left = "Std dev, earlier scans", right = LineCoins(coinText)(Round(stats.spread)) }
    end
    if stats.typical == nil then
        local needed = PriceLedger.TREND_MIN_SCANS - stats.earlierScans
        lines[#lines + 1] = { left = "Trend after " .. Plural(needed, "more scan") }
    end
    if stats.deal then
        lines[#lines + 1] = {
            left = PriceLedger.DEAL_ICON .. " Good deal",
            right = Round(stats.dealPct * 100) .. "% under the " .. PriceLedger.BASELINE_DAYS .. "-day average",
        }
    end
    if vendorLine then
        lines[#lines + 1] = vendorLine
    end
    return lines
end

--- The overview's text: a title, then five lines of { left, right } for the details block.
-- @param overview from HouseOverview
-- @param coinText formats copper as money
-- @return the title and the lines
function PriceLedger.OverviewLines(overview, coinText)
    local latest = overview.slots[#overview.slots]
    local lastItems
    for index = #overview.slots, 1, -1 do
        if overview.slots[index].items then
            lastItems = overview.slots[index].items
            break
        end
    end
    local title = "House overview, " .. Plural(overview.scanDays, "day") .. " of scans"
    local listed = PriceLedger.Thousands(lastItems or 0) .. " at the last scan"
    if overview.scanDays >= 2 then
        listed = listed .. " (avg " .. PriceLedger.Thousands(overview.mean) .. ")"
    end
    local lines = { { left = "Items listed", right = listed } }
    if overview.trendPct == nil then
        lines[2] = { left = "Trend", right = "after 2 days of scans" }
    elseif math.abs(overview.trendPct) < 0.005 then
        lines[2] = { left = "Trend", right = "steady" }
    else
        lines[2] = { left = "Trend", right = string.format("%+.1f%% a day", overview.trendPct * 100) }
    end
    if overview.projection then
        lines[3] = { left = "Next day, projected",
            right = PriceLedger.Thousands(overview.projection) .. (overview.projection == 1 and " item" or " items") }
    else
        lines[3] = { left = "Next day, projected", right = "after " .. PriceLedger.OVERVIEW_MIN_DAYS .. " days of scans" }
    end
    if latest.listings then
        lines[4] = { left = "Listings / units",
            right = PriceLedger.Thousands(latest.listings) .. " / " .. PriceLedger.Thousands(latest.units) }
        lines[5] = { left = "Value at lowest prices", right = coinText(latest.value) }
    else
        lines[4] = { left = "Listings / units", right = "from your next scan" }
        lines[5] = { left = "Value at lowest prices", right = "from your next scan" }
    end
    return title, lines
end

-- ---------------------------------------------------------------------
-- History: what this account's characters bought and sold (the History tab)
-- ---------------------------------------------------------------------

-- Entries kept, oldest dropped first. Each costs a few saved constants (its time, amounts).
PriceLedger.LEDGER_KEPT = 2000
--- How many times the history's entries changed since load (AddEntry): a cache of anything worked
-- out from them (History's profits) is stale when this moved. The count and the newest entry
-- aren't enough: at LEDGER_KEPT each new entry pushes the oldest out, and a mail's estimated time
-- can put it mid-list.
PriceLedger.ledgerChanges = 0
-- Entry kinds and their words in the window.
PriceLedger.LEDGER_KINDS = { bought = "Bought", sold = "Sold", expired = "Expired", cancelled = "Cancelled" }
-- How long auction house mail lasts (seconds), as on Blizzard's other realms; not confirmed on Forever.
-- A mail's time is estimated from it: the expiry less this, so a sale shows about when it happened.
PriceLedger.MAIL_LIFE = 30 * 86400
-- Two looks at one mail give an expiry this close (seconds): the game counts its days left as it goes.
PriceLedger.MAIL_SAME_EXPIRY = 300
-- A mail seen once is remembered this long past its expiry, so it is never counted twice.
PriceLedger.MAIL_SEEN_GRACE = 86400

--- Splits the number off the end of a name from a mail subject: "Small Spider Leg (59)" -> the
-- name and 59. The goblin house's subjects end in one; it isn't the auction's count (two mails of
-- 20 and 19 both said 59), so it is only dropped from the name.
-- @param name the name as the subject gave it
-- @return the plain name, and the number or nil
local function SplitSubjectNumber(name)
    local base, number = name:match("^(.-) %((%d+)%)$")
    if base and base ~= "" then
        return base, tonumber(number)
    end
    return name, nil
end

--- Mends returned-auction rows saved with the subject's number: names saved with it lose it,
-- and rows a wrong fix (99ebdc8) gave that number as their count get their own count back from
-- the read mail behind them (same who and kind, its expiry 30 days after the row's estimated
-- time, and that number in its name). The read mails lose the number too, so a later read of
-- one still matches. Only expired and cancelled rows come from a subject; sales are untouched.
-- @param entries the history's entries, changed in place
-- @param seen the read mails, changed in place
local function MendReturnedRows(entries, seen)
    for _, entry in ipairs(entries) do
        if entry.kind == "expired" or entry.kind == "cancelled" then
            local name, number = SplitSubjectNumber(entry.name)
            if number then
                entry.name = name
            else
                for _, mail in ipairs(seen) do
                    local mailName, mailNumber = SplitSubjectNumber(type(mail.name) == "string" and mail.name or "")
                    if mailNumber == entry.count and mailName == entry.name and mail.who == entry.who
                        and mail.kind == entry.kind and mail.expires - PriceLedger.MAIL_LIFE == entry.time
                        and type(mail.count) == "number" then
                        entry.count = mail.count
                        break
                    end
                end
            end
        end
    end
    for _, mail in ipairs(seen) do
        if (mail.kind == "expired" or mail.kind == "cancelled") and type(mail.name) == "string" then
            mail.name = SplitSubjectNumber(mail.name)
        end
    end
end

--- A saved history made safe: { entries = { ... }, seen = { ... } } with only well-formed
-- entries, oldest first, at most LEDGER_KEPT.
-- @param ledger the saved value, or anything
-- @return the history, repaired in place when it was a table
function PriceLedger.CleanLedger(ledger)
    if type(ledger) ~= "table" then
        ledger = {}
    end
    local entries = {}
    for _, entry in ipairs(type(ledger.entries) == "table" and ledger.entries or {}) do
        if type(entry) == "table" and type(entry.time) == "number" and PriceLedger.LEDGER_KINDS[entry.kind]
            and type(entry.name) == "string" and type(entry.count) == "number" and entry.count > 0 then
            entries[#entries + 1] = entry
        end
    end
    while #entries > PriceLedger.LEDGER_KEPT do
        table.remove(entries, 1)
    end
    local seen = {}
    for _, mail in ipairs(type(ledger.seen) == "table" and ledger.seen or {}) do
        if type(mail) == "table" and type(mail.expires) == "number" then
            seen[#seen + 1] = mail
        end
    end
    MendReturnedRows(entries, seen)
    -- Totals of the entries the list has dropped (past LEDGER_KEPT), for lifetime; kept when well
    -- formed. The "lifetime" field of the first version stored profits under the rule of its day, which
    -- went stale when the rule changed; it is dropped (the list's own entries count instead).
    local dropped = {}
    for who, sums in pairs(type(ledger.dropped) == "table" and ledger.dropped or {}) do
        if type(who) == "string" and type(sums) == "table" and type(sums.soldCount) == "number"
            and type(sums.soldCopper) == "number" and type(sums.boughtCount) == "number"
            and type(sums.boughtCopper) == "number" and type(sums.profit) == "number" then
            dropped[who] = sums
        end
    end
    -- Mail entries saved before times were estimated (first version of the tab) get theirs from
    -- the mail they came from, while it is still remembered. Once only: they are marked.
    for _, entry in ipairs(entries) do
        if entry.source == "mail" and not entry.estimated then
            for _, mail in ipairs(seen) do
                if mail.who == entry.who and mail.kind == entry.kind and mail.name == entry.name
                    and mail.count == entry.count and mail.bid == entry.bid then
                    entry.time, entry.estimated = math.min(entry.time, mail.expires - PriceLedger.MAIL_LIFE), true
                    break
                end
            end
        end
    end
    -- Time order, equal times kept as they were (table.sort alone isn't stable).
    local place = {}
    for index, entry in ipairs(entries) do
        place[entry] = index
    end
    table.sort(entries, function(a, b)
        if a.time ~= b.time then
            return a.time < b.time
        end
        return place[a] < place[b]
    end)
    local droppedStock = {}
    for who, items in pairs(type(ledger.droppedStock) == "table" and ledger.droppedStock or {}) do
        for name, stock in pairs(type(items) == "table" and items or {}) do
            if type(who) == "string" and type(name) == "string" and type(stock) == "table"
                and type(stock.count) == "number" and stock.count > 0 and type(stock.copper) == "number" then
                droppedStock[who] = droppedStock[who] or {}
                droppedStock[who][name] = stock
            end
        end
    end
    ledger.entries, ledger.seen, ledger.dropped, ledger.lifetime = entries, seen, dropped, nil
    ledger.droppedStock = droppedStock
    return ledger
end

--- Sums for a list of entries: sold (count, proceeds after the cut), bought (count, copper), profit.
-- @param sums the sums so far; changed in place
-- @param entry an entry
-- @param profits from LedgerProfits
local function AddToSums(sums, entry, profits)
    if entry.kind == "bought" then
        sums.boughtCount, sums.boughtCopper = sums.boughtCount + entry.count, sums.boughtCopper + (entry.bid or 0)
    elseif entry.kind == "sold" then
        sums.soldCount = sums.soldCount + entry.count
        sums.soldCopper = sums.soldCopper + PriceLedger.SaleProceeds(entry)
        sums.profit = sums.profit + (profits[entry] or 0)
    end
end

--- One entry's effect on an item's auction house stock, by one rule for the rows and lifetime: a
-- buy adds to the stock and its cost; a sale takes from the stock first, at its average cost, and
-- whatever the stock can't cover came from elsewhere (looted, farmed, made) and cost nothing.
-- @param stock { count, copper } for one item; changed in place
-- @param entry a bought or sold entry of that item
-- @return for a sale: its cost in copper and how many of it the stock covered
local function StockStep(stock, entry)
    if entry.kind == "bought" then
        stock.count, stock.copper = stock.count + entry.count, stock.copper + (entry.bid or 0)
        return 0, 0
    end
    local covered = math.min(entry.count, stock.count)
    if covered == 0 then
        return 0, 0
    end
    local cost = stock.copper / stock.count * covered
    stock.count, stock.copper = stock.count - covered, stock.copper - cost
    return cost, covered
end

--- Adds one entry, dropping the oldest past LEDGER_KEPT; what a dropped entry adds up to (its profit
-- by the rule of the moment, from what the list still holds) goes to ledger.dropped, for lifetime.
-- @param ledger the history; changed in place
-- @param entry the entry
local function AddEntry(ledger, entry)
    local entries = ledger.entries
    -- Kept in time order: a mail's estimated time can be earlier than entries already there.
    local at = #entries + 1
    while at > 1 and entries[at - 1].time > entry.time do
        at = at - 1
    end
    table.insert(entries, at, entry)
    PriceLedger.ledgerChanges = PriceLedger.ledgerChanges + 1
    while #entries > PriceLedger.LEDGER_KEPT do
        local oldest = entries[1]
        if oldest.kind == "bought" or oldest.kind == "sold" then
            ledger.dropped = ledger.dropped or {}
            local who = oldest.who or "?"
            local sums = ledger.dropped[who] or { soldCount = 0, soldCopper = 0, boughtCount = 0, boughtCopper = 0,
                profit = 0 }
            ledger.dropped[who] = sums
            -- Its effect on the bought stock is kept too (droppedStock), so a later sale still has its
            -- cost after the buy left the list, and its profit is what it was in the list.
            ledger.droppedStock = ledger.droppedStock or {}
            local mine = ledger.droppedStock[who] or {}
            ledger.droppedStock[who] = mine
            local stock = mine[oldest.name] or { count = 0, copper = 0 }
            local cost = 0
            if oldest.kind == "sold" then
                cost = StockStep(stock, oldest)
            elseif oldest.bid then
                StockStep(stock, oldest)
            end
            mine[oldest.name] = stock.count > 0 and stock or nil
            local profit = oldest.kind == "sold" and math.floor(PriceLedger.SaleProceeds(oldest) - cost + 0.5) or 0
            AddToSums(sums, oldest, { [oldest] = profit })
        end
        table.remove(entries, 1)
    end
end

--- True when two records name the same item: by item ID when both have one, else by name.
-- @param a a record with itemID and/or name
-- @param b another
-- @return true when they match
local function SameItem(a, b)
    if a.itemID and b.itemID then
        return a.itemID == b.itemID
    end
    return a.name == b.name
end

--- Records a buy HouseLedger made, at once. Its mail later is matched to it, not counted again.
-- @param ledger the history; changed in place
-- @param buy { time, who, realm, itemID, name (plain), count, bid (copper paid in all) }
-- @return the new entry
function PriceLedger.RecordBuy(ledger, buy)
    local entry = { time = buy.time, who = buy.who, realm = buy.realm, kind = "bought", itemID = buy.itemID,
        name = buy.name, count = buy.count, bid = buy.bid, source = "hl", open = buy.count }
    AddEntry(ledger, entry)
    return entry
end

--- True when a mail is one already counted: same character, kind, item, count and money, and an
-- expiry within MAIL_SAME_EXPIRY.
-- @param seen a remembered mail
-- @param mail the mail now
-- @param who the character
-- @return true when they are the same mail
local function SameMail(seen, mail, who)
    return seen.who == who and seen.kind == mail.kind and seen.name == mail.name and seen.count == mail.count
        and seen.bid == mail.bid and math.abs(seen.expires - mail.expires) <= PriceLedger.MAIL_SAME_EXPIRY
end

--- The bought mails in one look that belong to buys HouseLedger recorded. A buy's mail comes the
-- moment it's bought, so only a mail that came within MAIL_SAME_EXPIRY of the buy can be its own:
-- an older buy whose mail was never seen can't take a later one. First the mails that are a whole
-- buy (same count and money), so a buy of the same item in Blizzard's window, listed before ours,
-- isn't taken for it; then the parts of a buy split over several mails, never more than is open.
-- Parts only from a complete look: with the buy's own mail missing, a smaller buy of the same item
-- would take its place.
-- @param entries the history's entries; `open` changed in place
-- @param mails the new mails of this look
-- @param who the character
-- @param complete false when the look may be missing mail
-- @return set of the mails that were matched
local function MatchBuys(entries, mails, who, complete)
    local matched = {}
    local function Match(whole)
        for _, mail in ipairs(mails) do
            local came = mail.expires - PriceLedger.MAIL_LIFE
            for _, entry in ipairs(mail.kind == "bought" and not matched[mail] and entries or {}) do
                local open = entry.open or 0
                if entry.source == "hl" and entry.who == who and open > 0 and SameItem(entry, mail)
                    and math.abs(came - entry.time) <= PriceLedger.MAIL_SAME_EXPIRY
                    and (whole and open == entry.count and mail.count == entry.count and mail.bid == entry.bid
                        or not whole and mail.count <= open) then
                    entry.open, matched[mail] = open - mail.count, true
                    break
                end
            end
        end
    end
    Match(true)
    if complete then
        Match(false)
    end
    return matched
end

--- Whether a bought mail may be part of a HouseLedger buy still waiting for its mail.
-- @param entries the history's entries
-- @param mail a bought mail
-- @param who the character
-- @return true or false
local function MaybeOpenBuy(entries, mail, who)
    local came = mail.expires - PriceLedger.MAIL_LIFE
    for _, entry in ipairs(entries) do
        if entry.source == "hl" and entry.who == who and (entry.open or 0) > 0 and SameItem(entry, mail)
            and math.abs(came - entry.time) <= PriceLedger.MAIL_SAME_EXPIRY then
            return true
        end
    end
    return false
end

--- Records the auction house mail in one look at a character's mailbox. Each mail counts once,
-- however often the mailbox is looked at: identical mails in one look count apart. A bought mail
-- for a buy HouseLedger already recorded is matched to it (MatchBuys) instead of added.
-- Remembered mails are forgotten a day past their expiry. On an incomplete look (complete =
-- false: not every mail loaded, or one's invoice not in yet), a bought mail that may be part of
-- an open HouseLedger buy is left for a complete look: not matched in part, added or remembered.
-- @param ledger the history; changed in place
-- @param mails list of { kind, name, itemID?, count, bid, deposit?, cut?, expires }
-- @param now the time
-- @param who the character's name
-- @param realm the realm
-- @param complete false when the look may be missing mail (nil counts as complete)
-- @return how many entries were added
function PriceLedger.RecordMail(ledger, mails, now, who, realm, complete)
    complete = complete ~= false
    local used, added, fresh = {}, 0, {}
    -- First the mails whose expiry is as remembered.
    for _, mail in ipairs(mails) do
        local known = false
        for index, old in ipairs(ledger.seen) do
            if not used[index] and SameMail(old, mail, who) then
                used[index], known = true, true
                break
            end
        end
        if not known then
            fresh[#fresh + 1] = mail
        end
    end
    -- Then the rest. A mail read or emptied may come back with fewer days left, so an earlier
    -- expiry than one remembered, with everything else the same, is that mail. A new mail always
    -- expires later than the ones before it, so it is never taken for an old one.
    local new = {}
    for _, mail in ipairs(fresh) do
        local known = false
        for index, old in ipairs(ledger.seen) do
            if not used[index] and old.who == who and old.kind == mail.kind and old.name == mail.name
                and old.count == mail.count and old.bid == mail.bid and mail.expires < old.expires then
                used[index], known, old.expires = true, true, mail.expires
                break
            end
        end
        if not known then
            new[#new + 1] = mail
        end
    end
    -- New mails are remembered only now, so one left for a complete look is read again then.
    local matched = MatchBuys(ledger.entries, new, who, complete)
    for _, mail in ipairs(new) do
        local wait = not matched[mail] and not complete and mail.kind == "bought"
            and MaybeOpenBuy(ledger.entries, mail, who)
        if not wait then
            ledger.seen[#ledger.seen + 1] = { who = who, kind = mail.kind, name = mail.name, count = mail.count,
                bid = mail.bid, expires = mail.expires }
        end
        if not wait and not matched[mail] then
            -- About when the mail came: its expiry less a mail's life, never later than now.
            AddEntry(ledger, { time = math.min(now, mail.expires - PriceLedger.MAIL_LIFE), who = who,
                realm = realm, kind = mail.kind, itemID = mail.itemID, name = mail.name, count = mail.count,
                bid = mail.bid, deposit = mail.deposit, cut = mail.cut, source = "mail", estimated = true })
            added = added + 1
        end
    end
    local kept = {}
    for _, old in ipairs(ledger.seen) do
        if old.expires + PriceLedger.MAIL_SEEN_GRACE >= now then
            kept[#kept + 1] = old
        end
    end
    ledger.seen = kept
    return added
end

--- The item in an auction mail's subject, from the game's subject format ("Auction expired: %s"),
-- or nil when the subject isn't one of those or the format is unknown. A number after the name
-- ("Small Spider Leg (59)", from the goblin house) is dropped: it isn't the count.
-- @param format the game's format string, or nil
-- @param subject the mail's subject
-- @return the item name, or nil
function PriceLedger.SubjectItem(format, subject)
    if type(format) ~= "string" or type(subject) ~= "string" or not format:find("%s", 1, true) then
        return nil
    end
    local pattern = "^" .. format:gsub("([%^%$%(%)%.%[%]%*%+%-%?%%])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
    local name = subject:match(pattern)
    if name == nil then
        return nil
    end
    return (SplitSubjectNumber(name))
end

--- What a sale brought in: the buyer's money less the house's cut (the deposit only comes back).
-- @param entry a sold entry
-- @return copper
function PriceLedger.SaleProceeds(entry)
    return (entry.bid or 0) - (entry.cut or 0)
end

--- The profit of each sale: its proceeds (after the house's cut) less its cost (StockStep: the
-- average the same character paid on the auction house, for as many as its bought stock still
-- holds). A sale with nothing bought left to cover it (looted, farmed or made) counts in full.
-- @param entries the history's entries, oldest first
-- @param start optional bought stock left by entries the list dropped (ledger.droppedStock):
--   { [who] = { [name] = { count, copper } } }; read, never changed
-- @return table entry -> copper (rounded) for every sold entry, and table entry -> true for the
--   sales that had a recorded buy (flips)
function PriceLedger.LedgerProfits(entries, start)
    -- By name: a sale's mail names the item but gives no item ID.
    local paid, profits, flips = {}, {}, {}
    for _, entry in ipairs(entries) do
        -- Only items bought on the auction house have a stock to track, one per character: what one
        -- bought isn't another's cost.
        local who = entry.who or "?"
        local stock = paid[who] and paid[who][entry.name]
        local left = stock == nil and start and start[who] and start[who][entry.name]
        if left then
            -- A copy of what the dropped entries left, so the saved stock stays as it is.
            stock = { count = left.count, copper = left.copper }
            paid[who] = paid[who] or {}
            paid[who][entry.name] = stock
        end
        if entry.kind == "bought" and entry.bid then
            paid[who] = paid[who] or {}
            stock = stock or { count = 0, copper = 0 }
            paid[who][entry.name] = stock
            StockStep(stock, entry)
        elseif entry.kind == "sold" then
            local cost, covered = 0, 0
            if stock then
                cost, covered = StockStep(stock, entry)
            end
            flips[entry] = covered > 0 or nil
            profits[entry] = math.floor(PriceLedger.SaleProceeds(entry) - cost + 0.5)
        end
    end
    return profits, flips
end

-- The History stats' periods: the same windows as the Buy tab's day lines.
PriceLedger.LEDGER_PERIODS = { { label = "Today", days = 1 }, { label = "3 days", days = 3 },
    { label = "7 days", days = 7 }, { label = "14 days", days = 14 } }

--- The History stats for today, 3, 7 and 14 days: calendar days ending today, from the entries.
-- @param entries the history's entries
-- @param profits from LedgerProfits
-- @param now the current time
-- @param who a character's name, or nil for all
-- @return list of { label, days, soldCount, soldCopper, boughtCount, boughtCopper, profit }
function PriceLedger.LedgerPeriods(entries, profits, now, who)
    local periods = {}
    for index, period in ipairs(PriceLedger.LEDGER_PERIODS) do
        periods[index] = { label = period.label, days = period.days, soldCount = 0, soldCopper = 0, boughtCount = 0,
            boughtCopper = 0, profit = 0, from = PriceLedger.DayKey(now - (period.days - 1) * SECONDS_PER_DAY) }
    end
    for _, entry in ipairs(entries) do
        if who == nil or entry.who == who then
            local day = PriceLedger.DayKey(entry.time)
            for _, period in ipairs(periods) do
                if day >= period.from then
                    AddToSums(period, entry, profits)
                end
            end
        end
    end
    return periods
end

--- Lifetime totals: the list's entries by today's profit rule, plus what the entries it has dropped
-- added up to. One character's, or every character's. Never under the periods, which count the
-- same entries.
-- @param ledger the history
-- @param profits from LedgerProfits for its entries
-- @param who a character's name, or nil for all
-- @return { soldCount, soldCopper, boughtCount, boughtCopper, profit }
function PriceLedger.LedgerLifetime(ledger, profits, who)
    local total = { soldCount = 0, soldCopper = 0, boughtCount = 0, boughtCopper = 0, profit = 0 }
    for name, sums in pairs(ledger.dropped or {}) do
        if who == nil or name == who then
            for key in pairs(total) do
                total[key] = total[key] + sums[key]
            end
        end
    end
    for _, entry in ipairs(ledger.entries) do
        if who == nil or entry.who == who then
            AddToSums(total, entry, profits)
        end
    end
    return total
end

--- Profit per calendar day for the last 14 days, for the History chart.
-- @param entries the history's entries
-- @param profits from LedgerProfits
-- @param now the current time
-- @param who a character's name, or nil for all
-- @return { days = { 14 numbers, today last }, keys = { their day keys } }
function PriceLedger.LedgerChartDays(entries, profits, now, who)
    local chart, slot = { days = {}, keys = {} }, {}
    for back = 13, 0, -1 do
        local key = PriceLedger.DayKey(now - back * SECONDS_PER_DAY)
        chart.days[#chart.days + 1], chart.keys[#chart.keys + 1] = 0, key
        slot[key] = #chart.days
    end
    for _, entry in ipairs(entries) do
        local index = entry.kind == "sold" and (who == nil or entry.who == who) and slot[PriceLedger.DayKey(entry.time)]
        if index then
            chart.days[index] = chart.days[index] + (profits[entry] or 0)
        end
    end
    return chart
end

--- The entries the History tab shows: one character's (or all), one kind (or all), newest first.
-- @param entries the history's entries, oldest first
-- @param who a character's name, or nil for all
-- @param kind "bought", "sold", "returned" (expired and cancelled) or nil for all
-- @return a new list
function PriceLedger.LedgerView(entries, who, kind)
    local view = {}
    for index = #entries, 1, -1 do
        local entry = entries[index]
        local kindOK = kind == nil or entry.kind == kind
            or (kind == "returned" and (entry.kind == "expired" or entry.kind == "cancelled"))
        if kindOK and (who == nil or entry.who == who) then
            view[#view + 1] = entry
        end
    end
    return view
end

--- When an entry happened, as the History tab shows it: month-day and time.
-- @param seconds a time() value
-- @return text like "11-23 07:25"
function PriceLedger.WhenText(seconds)
    return FormatTime("%m-%d %H:%M", seconds) or ""
end

--- The characters in the history, A to Z.
-- @param entries the history's entries
-- @return list of names
function PriceLedger.LedgerCharacters(entries)
    local names, seen = {}, {}
    for _, entry in ipairs(entries) do
        if type(entry.who) == "string" and not seen[entry.who] then
            seen[entry.who] = true
            names[#names + 1] = entry.who
        end
    end
    table.sort(names)
    return names
end

-- ---------------------------------------------------------------------
-- Posting: the price Post starts from, its warnings, and the house's cut
-- ---------------------------------------------------------------------

-- Ways Post fills in the price, in the dropdown's order; the first is the default.
PriceLedger.POST_PRICING_ORDER = { "best", "fast", "last" }
PriceLedger.POST_PRICINGS = { best = "Best price", fast = "Sell fast", last = "My last price" }
-- The house's cut of a sale, by side. Measured from sale mail at the Horde house (2026-11-23):
-- 5%, rounded down; the Alliance house is taken to be the same (not measured). The goblin
-- house's cut isn't known yet, so it has none here.
PriceLedger.HOUSE_CUT = { Alliance = 0.05, Horde = 0.05 }
-- Best price passes over at most this many cheap listings that look like bait.
PriceLedger.POST_SKIP_MAX = 3

--- The house's cut for a house key ("Horde|Realm"), or nil when it isn't known.
-- @param houseKey the house
-- @return the share, such as 0.05, or nil
function PriceLedger.HouseCut(houseKey)
    local side = type(houseKey) == "string" and houseKey:match("^([^|]+)") or nil
    return side and PriceLedger.HOUSE_CUT[side] or nil
end

--- What a sale brings in after the house's cut (rounded down, as the house takes it).
-- @param total the sale in copper
-- @param cut the share, such as 0.05
-- @return copper
function PriceLedger.AfterCut(total, cut)
    return total - math.floor(total * (cut or 0))
end

--- Saved last post prices made safe: lastPosts[houseKey][itemID] = { price, time }.
-- @param lastPosts the saved value, or anything
-- @return the table, repaired
function PriceLedger.CleanLastPosts(lastPosts)
    local clean = {}
    if type(lastPosts) ~= "table" then
        return clean
    end
    for houseKey, items in pairs(lastPosts) do
        if type(houseKey) == "string" and type(items) == "table" then
            local kept = {}
            for itemID, post in pairs(items) do
                if type(itemID) == "number" and type(post) == "table" and type(post[1]) == "number" and post[1] > 0
                    and type(post[2]) == "number" then
                    kept[itemID] = post
                end
            end
            if next(kept) then
                clean[houseKey] = kept
            end
        end
    end
    return clean
end

--- Remembers the price an item was posted at, for My last price.
-- @param db the saved table
-- @param houseKey the house
-- @param itemID the item
-- @param price copper each
-- @param time when
function PriceLedger.RememberPost(db, houseKey, itemID, price, time)
    db.lastPosts[houseKey] = db.lastPosts[houseKey] or {}
    db.lastPosts[houseKey][itemID] = { price, time }
end

--- True when the cheapest listing looks like bait rather than the price: a deal by the saved
-- prices, a thin listing far under a much bigger one (and, with saved prices, under 90% of the
-- 7-day typical: a thin listing at the usual price is the price, and the wall above it is the
-- odd one), or (with no saved prices) under half the next one.
-- @param tier the listing { price, quantity }
-- @param nextTier the next one up
-- @param stats the item's saved stats, or nil
-- @return true when it should be passed over
local function LooksLikeBait(tier, nextTier, stats)
    if stats and PriceLedger.Judge(stats, tier.price).deal then
        return true
    end
    local usual = stats and stats.typical
    if tier.quantity * 5 < nextTier.quantity and tier.price < nextTier.price * 0.9
        and (not usual or tier.price < usual * 0.9) then
        return true
    end
    return not (stats and stats.typical) and tier.price < nextTier.price * 0.5
end

--- The price Post fills in, and a line saying why. Stackables match the listing they start from;
-- other items go 1 copper under it. The player's own listings are never the price to beat.
-- @param pricing "best", "fast" or "last"
-- @param tiers listings cheapest first: { price, quantity, own }
-- @param stats the item's saved stats, or nil
-- @param last { price, time } from My last price, or nil
-- @param stackable true for a stackable item
-- @param coins optional writer for the prices in the reason, like the window's coin icons;
--   plain "1g 2s 3c" text (PriceLedger.CoinText) when nil
-- @return copper each or nil (the player types one), and the reason
function PriceLedger.PostPrice(pricing, tiers, stats, last, stackable, coins)
    coins = coins or PriceLedger.CoinText
    if pricing == "last" then
        if last then
            return last[1], "Your last price, from " .. (PriceLedger.WhenText(last[2]) or "before") .. "."
        end
        local price, reason = PriceLedger.PostPrice("best", tiers, stats, nil, stackable, coins)
        return price, "No last price yet. " .. reason
    end
    local others = {}
    for _, tier in ipairs(tiers) do
        if not tier.own then
            others[#others + 1] = tier
        end
    end
    if #others == 0 then
        if stats and stats.typical then
            return stats.typical, "Nobody else is selling this. This is your 7-day typical price."
        end
        return nil, "Nobody else is selling this, and there are no saved prices. Type a price."
    end
    local index, skipped = 1, nil
    if pricing == "best" then
        while index <= PriceLedger.POST_SKIP_MAX and others[index + 1]
            and LooksLikeBait(others[index], others[index + 1], stats) do
            skipped = skipped or others[index]
            index = index + 1
        end
    end
    local chosen = others[index]
    local reason
    if stackable then
        reason = string.format("Matching %s listed at %s.", PriceLedger.Thousands(chosen.quantity), coins(chosen.price))
    else
        reason = string.format("1c under the cheapest at %s (any item level).", coins(chosen.price))
    end
    if skipped then
        reason = string.format("Skipping the cheapest (%s): it looks far too cheap. ", coins(skipped.price)) .. reason
    end
    return stackable and chosen.price or math.max(1, chosen.price - 1), reason
end

--- What's risky about a post price; each warning makes Post ask for a second click.
-- @param price copper each
-- @param stats the item's saved stats, or nil
-- @param cheapestOther the cheapest listing that isn't the player's, or nil
-- @param vendor what a vendor pays for one, or nil
-- @param cut the house's cut (nil: 5% is assumed for the vendor check)
-- @return list of warning texts (empty when none)
function PriceLedger.PostWarnings(price, stats, cheapestOther, vendor, cut)
    local warnings, coins = {}, PriceLedger.CoinText
    local typical = stats and stats.typical
    if typical and price < typical * 0.5 then
        warnings[#warnings + 1] = "under half the usual price (" .. coins(typical) .. ")"
    elseif typical and price > typical * 3 then
        warnings[#warnings + 1] = "over 3 times the usual price (" .. coins(typical) .. ")"
    end
    if cheapestOther and price < cheapestOther * 0.5 then
        warnings[#warnings + 1] = "under half the cheapest listing (" .. coins(cheapestOther) .. ")"
    end
    -- Says the after-cut amount: a price just over the vendor's reads as a mistake otherwise.
    local afterCut = PriceLedger.AfterCut(price, cut or 0.05)
    if vendor and vendor > 0 and afterCut < vendor then
        warnings[#warnings + 1] = "under what a vendor pays (" .. coins(vendor) .. ") once the cut is taken (you get "
            .. coins(afterCut) .. ")"
    end
    return warnings
end

-- ---------------------------------------------------------------------
-- The Auctions tab: the player's own auctions. Read from the game's owned-auction list, saved per
-- house and character (so every character's show, away from the house too), and compared with
-- the last scan. The other player's name in a bid is never kept.
-- ---------------------------------------------------------------------

-- A stackable's owned-auction buyout is read as the price of one while it's up (as its listings
-- show it). Checked in game 2026-11-27: 20 Light Leather posted at 37c read 37 while up and 740
-- once sold; 20 Linen Cloth at 21c read 420 sold (OwnedPrice takes a sold one as the whole sale).
PriceLedger.OWNED_BUYOUT_EACH = true
-- Under this many seconds left, the tab marks an auction as ending soon.
PriceLedger.OWNED_SOON = 2 * 60 * 60

--- The game's owned auctions as saved entries: item, how many, the buyout as the game gave it
-- (nil for bid only) and whether it's a stackable, whether it sold, and when it ends. The price
-- each and in all are worked out when shown (OwnedPrice), so OWNED_BUYOUT_EACH also fixes saved
-- lists.
-- @param owned the list from C_AuctionHouse.GetOwnedAuctions
-- @param now the current time
-- @param describe function(info) returning whether it's a stackable, and its name and quality
--   from the game's item data (a stackable's auction has no item link)
-- @param soldStatus the game's status number for a sold auction (Enum.AuctionStatus.Sold)
-- @return the entries
function PriceLedger.OwnedEntries(owned, now, describe, soldStatus)
    local entries = {}
    for _, info in ipairs(type(owned) == "table" and owned or {}) do
        local itemID = type(info.itemKey) == "table" and info.itemKey.itemID
        local quantity = info.quantity or 1
        if type(itemID) == "number" and quantity > 0 then
            local buyout = info.buyoutAmount
            local sold = info.status == soldStatus
            local commodity, name, quality = describe(info)
            -- A sold gear auction's link can carry an empty name: then the game's item data names it.
            local linkName = type(info.itemLink) == "string" and info.itemLink:match("%[(.-)%]")
            entries[#entries + 1] = {
                itemID = itemID,
                link = info.itemLink,
                name = linkName ~= nil and linkName ~= "" and linkName or name,
                quality = quality,
                quantity = quantity,
                buyout = type(buyout) == "number" and buyout > 0 and buyout or nil,
                commodity = commodity or nil,
                sold = sold or nil,
                endsAt = not sold and type(info.timeLeftSeconds) == "number" and now + info.timeLeftSeconds or nil,
            }
        end
    end
    return entries
end

--- A saved auction's price each and in all, from the buyout the game gave. An open stackable's is
-- the price of one; a sold one's is what it sold for in all (in game: 20 Linen Cloth sold at 21c
-- each read 420, while open ones read their price each).
-- @param entry a saved entry
-- @return unit and total copper, or nil for a bid-only auction
function PriceLedger.OwnedPrice(entry)
    if type(entry.buyout) ~= "number" then
        return nil
    end
    if entry.commodity and PriceLedger.OWNED_BUYOUT_EACH and not entry.sold then
        return entry.buyout, entry.buyout * entry.quantity
    end
    return Round(entry.buyout / entry.quantity), entry.buyout
end

--- Saves one character's auctions at a house, replacing what was saved for it.
-- @param db the saved data
-- @param houseKey the house
-- @param who the character's name
-- @param entries from OwnedEntries
-- @param now when they were read
function PriceLedger.SaveOwned(db, houseKey, who, entries, now)
    db.auctions = type(db.auctions) == "table" and db.auctions or {}
    db.auctions[houseKey] = type(db.auctions[houseKey]) == "table" and db.auctions[houseKey] or {}
    db.auctions[houseKey][who] = { time = now, list = entries }
end

--- True when a remembered or inbox sale mail is for this sold auction: same item name, count and
-- money (a sold auction's buyout is the whole sale, as is the mail's).
-- @param mail { name, count, bid }
-- @param entry a saved auction entry
-- @return true when they match
local function SaleOf(mail, entry)
    return mail.name == entry.name and mail.count == entry.quantity and mail.bid == entry.buyout
end

--- Drops the Sold rows whose money has been taken from the mail. The game keeps a sold auction
-- on its list until its mail is taken, but the list saved here is only read at the auction
-- house, so it would say the gold is still waiting. A sale mail remembered (ledger.seen) that
-- isn't in the mailbox now was taken: one Sold row like it goes. The mail is marked `collected`
-- at that look whether or not a row was there, so it never takes a later row: a later sale of
-- the same stack at the same price has its own mail. A row whose mail is still there, or hasn't
-- come yet, stays. Only this character's auctions on this realm. Call it only with the whole
-- mailbox read: a mail missing from a part read isn't taken.
-- @param db the saved data; changed in place
-- @param inbox the mails in the mailbox now, from History's read: { kind, name, count, bid }
-- @param who the character's name
-- @param realm the realm
-- @return how many rows were dropped
function PriceLedger.ForgetCollected(db, inbox, who, realm)
    if type(db.ledger) ~= "table" or type(db.ledger.seen) ~= "table" then
        return 0
    end
    -- The remembered sale mails that have left the mailbox.
    local claimed, taken = {}, {}
    for _, old in ipairs(db.ledger.seen) do
        if old.who == who and old.kind == "sold" and not old.collected then
            local still = false
            for index, mail in ipairs(inbox) do
                if not claimed[index] and mail.kind == "sold" and mail.name == old.name and mail.count == old.count
                    and mail.bid == old.bid then
                    claimed[index], still = true, true
                    break
                end
            end
            if not still then
                taken[#taken + 1] = old
            end
        end
    end
    local dropped, used = 0, {}
    if #taken == 0 then
        return 0
    end
    for houseKey, characters in pairs(type(db.auctions) == "table" and db.auctions or {}) do
        local saved = characters[who]
        if saved and houseKey:match("^[^|]*|(.*)$") == realm then
            local kept = {}
            for _, entry in ipairs(saved.list) do
                local gone = false
                if entry.sold then
                    for index, old in ipairs(taken) do
                        if not used[index] and SaleOf(old, entry) then
                            used[index], gone = true, true
                            break
                        end
                    end
                end
                if gone then
                    dropped = dropped + 1
                else
                    kept[#kept + 1] = entry
                end
            end
            saved.list = kept
        end
    end
    for _, old in ipairs(taken) do
        old.collected = true
    end
    return dropped
end

--- The characters with saved auctions at a house, A to Z.
-- @param db the saved data
-- @param houseKey the house
-- @return the names
function PriceLedger.OwnedCharacters(db, houseKey)
    local names = {}
    for who in pairs(type(db.auctions) == "table" and db.auctions[houseKey] or {}) do
        names[#names + 1] = who
    end
    table.sort(names)
    return names
end

--- The rows the tab shows: one character's saved auctions, or every character's, each with who
-- and the seconds left. Soonest to end first; sold ones last. An open auction past its end isn't
-- on the house any more (it sold or came back in the mail), so it's left out until the house's
-- next answer replaces the saved list; the saved row itself is kept as it was.
-- @param db the saved data
-- @param houseKey the house
-- @param who a character's name, or nil for all
-- @param now the current time
-- @return the rows (new tables; the saved entries are not changed)
function PriceLedger.OwnedView(db, houseKey, who, now)
    local rows = {}
    for name, saved in pairs(type(db.auctions) == "table" and db.auctions[houseKey] or {}) do
        if who == nil or who == name then
            for _, entry in ipairs(saved.list) do
                if entry.sold or entry.endsAt == nil or entry.endsAt > now then
                    local row = { who = name, seenAt = saved.time }
                    for key, value in pairs(entry) do
                        row[key] = value
                    end
                    row.unit, row.total = PriceLedger.OwnedPrice(entry)
                    row.left = entry.endsAt and entry.endsAt - now or nil
                    rows[#rows + 1] = row
                end
            end
        end
    end
    --- Sort key: open auctions by time left, then sold.
    local function Rank(row)
        if row.sold then
            return 2, 0
        end
        return 1, row.left or math.huge
    end
    table.sort(rows, function(a, b)
        local ra, la = Rank(a)
        local rb, lb = Rank(b)
        if ra ~= rb then
            return ra < rb
        elseif la ~= lb then
            return la < lb
        end
        return (a.name or "") < (b.name or "")
    end)
    return rows
end

--- How an open auction compares: with the cheapest price at the last scan (which may be this very
-- auction) and with the 7-day typical price.
-- @param row a row from OwnedView
-- @param saved the item's saved row at the house (its `unit` is the last scan's cheapest), or nil
-- @param stats the item's saved stats, or nil
-- @return nil for a sold auction; else { unknown } when the scan never saw it, or { cheapest,
--   undercut = copper under this price, vsTypical = fraction above (+) or under (-) the typical }
function PriceLedger.OwnedVerdict(row, saved, stats)
    if row.sold or row.unit == nil then
        return nil
    end
    if type(saved) ~= "table" or type(saved.unit) ~= "number" then
        return { unknown = true }
    end
    local verdict = {}
    if saved.unit < row.unit then
        verdict.undercut = row.unit - saved.unit
    else
        verdict.cheapest = true
    end
    if type(stats) == "table" and type(stats.typical) == "number" and stats.typical > 0 then
        verdict.vsTypical = row.unit / stats.typical - 1
    end
    return verdict
end

--- The totals line: open auctions and their value (after the house's cut when it is known), and
-- sold ones with the gold waiting in the mail. The house cuts each auction on its own, rounded
-- down (seen in game: a 39s 99c sale mailed 38s), so the cut is taken per row, not on the sum.
-- @param rows from OwnedView
-- @param cut the house's cut (0.05), or nil when not known
-- @return { active, value, afterCut, sold, soldGold }
function PriceLedger.OwnedTotals(rows, cut)
    local totals = { active = 0, value = 0, sold = 0, soldGold = 0, afterCut = cut and 0 or nil }
    for _, row in ipairs(rows) do
        local total = row.total or 0 -- a bid-only auction counts, with no buyout to add
        local kept = cut and PriceLedger.AfterCut(total, cut) or total
        if row.sold then
            totals.sold, totals.soldGold = totals.sold + 1, totals.soldGold + kept
        else
            totals.active, totals.value = totals.active + 1, totals.value + total
            totals.afterCut = cut and totals.afterCut + kept or nil
        end
    end
    return totals
end

--- Keeps only well-formed saved auctions: { [houseKey] = { [who] = { time, list = entries } } }.
-- @param value the saved value, or anything
-- @return a clean table
function PriceLedger.CleanAuctions(value)
    local clean = {}
    for houseKey, characters in pairs(type(value) == "table" and value or {}) do
        for who, saved in pairs(type(characters) == "table" and characters or {}) do
            if type(houseKey) == "string" and type(who) == "string" and type(saved) == "table"
                and type(saved.time) == "number" and type(saved.list) == "table" then
                local list = {}
                for _, entry in ipairs(saved.list) do
                    if type(entry) == "table" and type(entry.itemID) == "number" and type(entry.quantity) == "number"
                        and entry.quantity > 0 and (entry.buyout == nil or type(entry.buyout) == "number")
                        and (entry.endsAt == nil or type(entry.endsAt) == "number") then
                        list[#list + 1] = entry
                    end
                end
                clean[houseKey] = clean[houseKey] or {}
                clean[houseKey][who] = { time = saved.time, list = list }
            end
        end
    end
    return clean
end

return PriceLedger
