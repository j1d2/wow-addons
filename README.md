# wow-addons

<p align="center">

[![Lua 5.1](https://img.shields.io/badge/Lua_5.1-2C2D72?style=for-the-badge&logo=lua&logoColor=white)](https://www.lua.org/manual/5.1/)
[![WoW Forever](https://img.shields.io/badge/WoW_Forever-16001-148EFF?style=for-the-badge)](RULES.md)
[![Apache 2.0](https://img.shields.io/badge/Apache_2.0-blue?style=for-the-badge)](LICENSE)
[![Coverage at least 90%](https://img.shields.io/badge/coverage-%E2%89%A590%25-brightgreen?style=for-the-badge)](docs/development.md#first-run)

</p>

Free, plain-Lua World of Warcraft addons for the Forever client (interface `16001`).

Found a bug or have an idea? [Open an issue](https://github.com/j1d2/wow-addons/issues/new/choose). Every addon here is free and its code stays public, as Blizzard's [UI Add-On Development Policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534) requires.

## Addons

| Addon | In one line | Get it |
| --- | --- | --- |
| [HouseLedger](#houseledger) | Buy, post, track your profit and spot deals at the auction house, all from your own price history. | [CurseForge](https://www.curseforge.com/wow/addons/houseledger) |
| [Unmaker](#unmaker) | Every item you can disenchant in one list, what each one gives, and one key to clear the rest. | [CurseForge](https://www.curseforge.com/wow/addons/unmaker) |

## Install

### With the CurseForge app (easiest)

Open the addon's CurseForge page, [HouseLedger](https://www.curseforge.com/wow/addons/houseledger) or [Unmaker](https://www.curseforge.com/wow/addons/unmaker), and click **Install**. Or search for it by name in the CurseForge app. The app puts it in the right folder and keeps it up to date.

### By hand

1. Download the addon's latest zip, such as `HouseLedger-0.5.1.zip`, from [Releases](https://github.com/j1d2/wow-addons/releases).
2. Unzip it to get the addon's folder, such as `HouseLedger`.
   - **Windows 11:** right-click the zip, choose **Extract All**, and open the new folder. The `HouseLedger` folder is inside it.
   - **macOS:** double-click the zip.
   - **Linux:** `unzip HouseLedger-0.5.1.zip`
3. Open the game's AddOns folder. In the Battle.net app, select World of Warcraft, click the gear next to **Play**, and choose **Show in Explorer** (Windows) or **Show in Finder** (macOS). Then open `_forever_`, `Interface`, `AddOns`. If `Interface` or `AddOns` isn't there yet, create it. The usual places:
   - **Windows 11:** `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`
   - **macOS:** `/Applications/World of Warcraft/_forever_/Interface/AddOns`
   - **Linux (Wine, Lutris and the like):** the same `World of Warcraft/_forever_/Interface/AddOns` path inside your Wine prefix's `Program Files (x86)`
   - New to WoW on Linux? [wow-battlenet-linux](https://github.com/j1d2/wow-battlenet-linux) is a guide to installing Battle.net and WoW Forever with Lutris.
4. Quit the game, then move the addon's folder into `AddOns`. The `.toc` file must sit one level down: `AddOns/HouseLedger/HouseLedger.toc`, not `AddOns/HouseLedger-0.5.1/HouseLedger/HouseLedger.toc`.
5. Start the game. On the character screen, click **AddOns** and make sure the addon is ticked.

**Updating by hand:** quit the game, delete the old addon folder, and move the new one in. Saved prices are kept, because the game stores them in its own `WTF` folder, not in the addon's folder.

---

## HouseLedger

**Your auction house, with memory.** The Buy, Sell and Market tabs all work from a price history kept on your own computer. Every Scan adds to it, and the more you scan, the sharper it gets.

### TL;DR

- **Scan** at the auction house saves today's prices. Scan as often as every 15 minutes; every scan adds to your history.
- **Hover any item:** the last price, a trend arrow and a ⭐ for a deal. Hold **Shift** for the 1, 3, 7 and 14-day averages and ranges.
- **Buy tab:** search, then compare today's price with your 7-day average. Click a row for 1, 3, 7 and 14 days. Before you click one, a house overview shows how many items are listed each day, the trend and a next-day projection.
- **Buying:** click a row, then the **Buy** button on it to see what's for sale, cheapest first. Type how many (or click a listing), click **Buy**, check the price and how it compares with your 7-day average, then click **Confirm**. Works from the Market tab's deals too. Settings can turn Confirm off for gear, stackables, or both.
- **Sell tab:** drop an item in to see the lowest price now and its history. Post it from the same tab (see **Posting** below).
- **Market tab:** the deals, biggest drops and biggest rises from your last scan, and your **Favorites**, with no searching until you click **Buy** on one. When you open the auction house, the Buy tab says how many deals your last scan found; click that line to see them.
- **Favorites:** the star at the left of a Buy or Market row is Blizzard's own auction house star, so it shows in both windows. The star button beside the search box searches all your favorites at once. Price Check marks them too.
- **Posting:** drop an item on the Sell tab's slot. HouseLedger fills in a price from what's listed now (**Best price** matches the cheapest real listing and skips one that looks far too cheap; **Sell fast** takes the cheapest; **My last price** is what you posted it for last), plus how many (everything in your bags for stackables; gear and other single items post one copy per click for now) and how long. It shows the deposit and what you get after the house's cut (5%, measured at the Horde house; the goblin house's cut isn't known yet, so it shows the price before the cut). Gear prices compare every item level of that item. **Post**, then **Confirm** (turn Confirm off in Settings); a price under half the usual, over 3 times it, under half the cheapest listing, or under what a vendor pays always asks first.
- **Auctions tab:** your own auctions: how many, the price each, time left (orange under 2 hours), and Sold (gold waiting in the mail). Each is compared with your last scan: **cheapest**, or how far under yours someone was. Hover one for your 7-day average. The totals line adds up what's listed, what you'd get after the house's cut, and sold gold. It opens together with Blizzard's Auctions tab, either way round, like Buy and Sell. Opening it reads this character's auctions, and each character's are saved, so **All characters** shows every character's auctions at that auction house together. It never cancels; use Blizzard's Auctions tab for that.
- **History tab:** what each of your characters bought and sold, and auctions that came back. Buys made in HouseLedger show at once; sales, other buys and returned auctions are added when you open your mailbox. Their time is worked out from the mail, so it's about when the sale happened. Pick a character or Bought / Sold / Came back, and click a heading to sort. Every sale shows its profit: what it sold for after the house's cut, less the average you paid on the auction house for as many as you still had from those buys (looted, farmed or made ones count in full). Under the list: your gold for today, 3, 7 and 14 days, and lifetime (sold, bought, profit, for the character the Who dropdown picks), with a 14-day profit chart (trend line, normal range and a projection for tomorrow, once 5 of the days have sales). Lifetime keeps counting after old entries leave the list. HouseLedger only reads your mail: it never takes, opens or deletes it, and never saves the other player's name.
- **Settings tab:** turn tooltip prices off, always show the day lines without Shift, turn off Confirm when buying (gear, stackables, or both; on by default), or keep 30 or 60 days of prices instead of 14.
- **Price Check:** type `/pc` anywhere, or click the **Price Check** button (bottom right of the screen; drag it anywhere), to look up a saved price by name. Shift-click an item in your bags or a chat link to look it up, scroll through every match, and click a heading to sort.
- **Never** buys, posts or scans by itself: every step is your click.

<p align="center">
  <img src="docs/screenshots/houseledger-tooltip.png" alt="An item tooltip with HouseLedger's line (the last price and its trend), then the 1, 3, 7, 14 and 30-day average and range lines and the spread of earlier scans, labelled: last price and trend; day lines with Shift, or always from Settings" width="480">
</p>

**Tooltips:**
1. **Hover any item** with a saved price: HouseLedger's line shows the last scanned price and its trend (green is cheaper than usual, red pricier, ⭐ a deal).
2. **Hold Shift** for the average and range over 1, 3, 7 and 14 days. The Settings tab can show these without Shift.
3. **Vendor pays more:** an orange note when a vendor pays more than the auction house would after its cut. Shift shows both amounts.

<p align="center">
  <img src="docs/screenshots/houseledger-buy.png" alt="HouseLedger Buy tab, labelled: Scan every 15 minutes; search with recent searches; filter by quality and item level (gear you can use, your recipes); sort by any column; pick a row, then Buy; the price chart; click a row for its prices" width="720">
</p>

**Buy tab:**
1. **Search:** type a name and click **Search**. **Clear** empties the list and the filters. Click into the box for your recent searches: type to narrow them, then click one to search it, or use the arrow keys to put one in the box and press Enter (or click Search). Right-click one to forget it.
2. **Filters:** pick a **quality** and an **ilvl** range. With a quality picked you can search with no name. **Show** picks what a search looks for: **Everything**; **Gear for me** (weapons this character can use and its best armor type, like plate for a paladin from level 40, plus rings, necks, trinkets, cloaks, and its shields and relics); **Usable gear** (every armor type too); or **My recipes** (recipes for this character's professions). Picking a quality or a Show choice searches right away; with one picked you can search with no name too.
3. **Columns:** click a heading to sort by it, and again to reverse. **Price** is the cheapest up right now, **Avg 7d** your saved 7-day average, and **Trend** a green arrow for cheaper than usual, red for pricier, grey "steady" about the same, ⭐ for a deal.
4. **Scan:** saves today's prices for the whole auction house. The button counts down the 15 minutes until you can scan again. Until you've scanned today, a red line on the empty list reminds you.
5. **Click a row** for its saved prices over 1, 3, 7 and 14 days.
6. **Its chart:** each day's lowest price, today in gold, with a faint band up to that day's highest. It starts at the first day you scanned the item and grows to 14, 30 or 60 days; past 30 days, each bar covers 2 days. Click **Scans** in its corner for one bar per scan instead (the item's last 30), or **Days** to go back. Every chart remembers your choice. From 5 bars, a white **trend line** shows which way the price is going (one odd cheap listing can't tilt it), with a shaded band for its normal range, and a purple bar on the right is a projection for the next day or scan. A bar with a white tip was too high to fit (one odd day); hover the chart for its price.

**House overview:** until you click a row, the space under the Buy list shows your whole auction house. It lists how many items your scans saw at the last scan and on average, the trend per day, a projection for the next day (after 5 days of scans), and the last scan's listings, units and value. The value counts each item's units at its cheapest price, so a few listings at joke prices don't inflate it. Its chart has one bar per day (the last scan's day in gold), a white trend line, a shaded band for the normal range around it, and a purple bar for the next-day projection. Items listed per day come from the scans you've already saved; listings, units and value start with your next scan. All of it reads saved data only.

<p align="center">
  <img src="docs/screenshots/houseledger-market.png" alt="HouseLedger Market tab, Deals view, labelled: deals, biggest drops and rises, favorites from your last scan; filter by name, quality and item level; deals starred in the Trend column; click a row for its prices and chart, then Buy" width="720">
</p>

**Market tab:** your last scan, with no searching. It reads only saved prices and sends nothing until you click **Buy** on a picked row.
1. **View:** Deals, Biggest drops, Biggest rises or Favorites, and how long ago you scanned.
2. **Filters:** name, quality and ilvl (the item's base level).
3. **Columns:** sortable like Buy. **Scanned** is the price at your last scan.
4. **Click a row** for its day lines and its chart.

<p align="center">
  <img src="docs/screenshots/houseledger-sell.png" alt="HouseLedger Sell tab with a stack dropped in, labelled: price now, what's up and your history; the price chart; plain-words advice; post from here with a price choice, how long and how many; the deposit, what you get and why this price" width="720">
</p>

**Sell tab:**
1. **Drop an item** here, or right-click it in your bags.
2. **Right now:** the lowest price up, how many are at that price, and how many in all.
3. **History:** your saved averages and ranges over 1, 3, 7 and 14 days.
4. **Trend** against your 7-day average, and the **typical** price.
5. **In plain words:** whether today's price is high, low or about normal.
6. **Its chart.** **Reset** empties the tab.

<p align="center">
  <img src="docs/screenshots/houseledger-pricecheck.png" alt="HouseLedger Price Check window, labelled: look up any item by name with /pc, no auction house needed; the last price and trend from your scans; one item's prices and chart" width="560">
</p>

**Price Check:** type `/pc` (or `/pricecheck`) anywhere, no auction house needed.
1. **Search** your saved prices by name. Click into the box for your recent searches, the same list as the Buy tab's.
2. **Results:** the last price and trend.
3. **Click a result** for its day lines and its chart.

Scroll with the mouse wheel; the line at the bottom says which matches show and how many there are. Click **Item**, **Price** or **Trend** to sort, and again to reverse. With Price Check open, shift-click an item in your bags or a chat link to look it up.

<p align="center">
  <img src="docs/screenshots/houseledger-auctions.png" alt="HouseLedger Auctions tab, character names hidden, labelled: every character's auctions or one at a time; open and sold like Blizzard's list, with price each, time left and undercut since the last scan; what's up and the gold in the mail after the house's cut" width="720">
</p>

**Auctions tab:**
1. **Who:** every character's auctions at this auction house, or one character's (names are hidden in this picture).
2. **The list:** open and sold, like Blizzard's Auctions tab: the price each, time left, and at your last scan whether yours was the cheapest or how far under it someone was.
3. **Totals:** what's up, what you'd get after the house's cut, and sold gold waiting in the mail.

<p align="center">
  <img src="docs/screenshots/houseledger-history.png" alt="HouseLedger History tab, character names hidden, labelled: filter by kind and character; every buy and sale from your mail, with profit; profit per day with a trend line and next-day guess; gold for today, 3, 7 and 14 days and lifetime" width="720">
</p>

**History tab:**
1. **Filters:** Bought, Sold or Came back, and one character or all.
2. **The list:** every buy and sale, and each sale's profit: what it sold for after the cut, less what you paid.
3. **Gold:** sold, bought and profit for today, 3, 7 and 14 days and lifetime, with a 14-day profit chart.

<p align="center">
  <img src="docs/screenshots/houseledger-settings.png" alt="HouseLedger Settings tab, labelled: prices on item tooltips, with or without Shift; the Price Check button, dragged anywhere, with your bags or always; Confirm steps for buying gear, buying stackables and posting, on by default; keep 14, 30 or 60 days of prices" width="720">
</p>

**Settings tab:**
1. **Tooltip prices** on or off.
2. **Day lines on tooltips** without holding Shift.
3. **The Price Check button** on or off, and whether it shows only while your bags are open. Drag it anywhere; right-click puts it back at the bottom right. With a bag addon such as Bagnon, turn "only while my bags are open" off.
4. **Confirm before buying**, for gear and for stackables, and **before posting**: on by default. Off, **Buy** buys at once (a stackable whose price went up still asks), and **Post** posts at once (a price warning still asks).
5. **Price history:** keep 14, 30 or 60 days. With 30 or 60, the details, Sell tab, Price Check and Shift tooltips add a 30-day line (the Buy list then shows 14 rows to make room). Longer history uses more memory and makes a bigger saved file: 60 days takes about three times as much as 14. Going back to 14 drops the older days right away.

<p align="center">
  <img src="docs/screenshots/houseledger-bags.png" alt="The Price Check button below the bag window, labelled: drag it anywhere" width="560">
</p>

<p align="center"><sub>Game art in the screenshots © Blizzard Entertainment, Inc.</sub></p>

### How to use it

1. Open the auction house. HouseLedger's window opens on the right.
2. Click **Scan** once. A deal or trend needs a few scans on different days.
3. **Buy:** type a name, then **Search**. A green arrow means cheaper than usual, and a star means a deal. **Clear** empties the list.
4. **Sell:** drop an item from your bags on the Sell tab, or right-click it in your bags. **Reset** empties the tab.

Its Buy and Sell tabs switch Blizzard's tabs too, and the reverse.

### Good to know

- Prices are the **cheapest asking price**, not what items sold for.
- "1 day" means today's scans. Prices are kept for 14 calendar days, or 30 or 60 from Settings.
- Trends start from the 3rd scan, deals from the 5th. A price within 10% of its 7-day average shows as a grey "steady".
- A deal is at least 25% under the average and well below the usual range (2 standard deviations).
- Prices are kept per auction house (Alliance, Horde and goblin) and saved per account in `HouseLedgerDB`. At a goblin auction house the window shows the goblin prices; tooltips always show your own faction's.
- In combat the window waits until combat ends before it moves or switches tabs. That's a game rule.

### What it does not do

- It buys only at the buyout price, and only when you click Buy and then Confirm (or just Buy, if you turn Confirm off in Settings). It posts only from the Sell tab's Post button, one post per click (two with Confirm, or when the price looks wrong). It does not bid or cancel; you do that in Blizzard's window.
- After a buy it doesn't search again by itself; click Back, then Buy, to see what's left. What you buy arrives in your mailbox.
- It does not scan when the auction house opens. A full scan needs your click, at most once each 15 minutes, which is the game's limit.
- Search, a row's Buy and Sell send one request per click. Scrolling, hovering and clicking a row send nothing.
- It does not save seller or buyer names, or send anything to other players.
- It only reads your auction house mail, for the History tab. It never takes, opens, returns or deletes mail.

[`RULES.md`](RULES.md) lists everything these addons may and may not do.

---

## Unmaker

**Stop digging through your bags for things to disenchant.** Unmaker lists every item you can disenchant in one window. Uncheck what you keep, then clear the rest one click at a time.

### TL;DR

- **Open it** with `/unmaker` (or the short `/um`), or the **Unmaker** button at the bottom right of the screen (drag it anywhere).
- **Every Uncommon, Rare and Epic** weapon and armor piece in your bags is listed, with its item level and vendor price. **Uncheck** what you want to keep; Unmaker remembers. Filter by quality and item level, and click a heading to sort.
- **Disenchant next** disenchants the next checked item. One click or key press per item, which is Blizzard's rule. Give it a key, or put it on an action bar, from the **Settings** tab.
- **Compact view:** the condense button in the title bar shrinks the window to the next item and its button, for a corner of your screen. It keeps its own spot, apart from the full window's.
- **Epics and soulbound gear start unchecked.** Change that on the **Settings** tab.
- **What it gives:** the **Gives** column shows each item's likely materials and their chances, and every item tooltip (bags, links, the auction house) says what it disenchants into. Once you've disenchanted 5 of a kind of item, your own results replace the guide's numbers.
- **Stats and History tabs:** how many items you've unmade (this session, today, lifetime) on each character and all of them together, the materials you got, fun facts, and a sortable list of every recent disenchant.
- **Never** disenchants without your click, and does nothing in combat.

<p align="center">
  <img src="docs/screenshots/unmaker-items.png" alt="Unmaker's Items tab, labelled: the compact view button; filter by quality and item level, sort by item, ilvl or vendor price; what each item gives, your own results once you have 5; check what to unmake, unchecked items stay kept; one click, one disenchant, or bind a key or an action bar icon" width="680">
</p>

**Items tab:**
1. **Unmade:** how many items you've disenchanted this session and in total.
2. **Filters:** pick a quality ("Rare & down", "Uncommon & down") and an item level range. The line under the list says how many items the filters hide.
3. **Headings:** click Item, ilvl or Vendor to sort, and again to reverse. **Vendor** is what a vendor would pay for the item.
4. **Checkboxes:** uncheck what you want to keep. Unmaker remembers.
5. **Disenchant next:** one click disenchants the next checked item shown in the list (filters and sorting change which one is next). Its key and action bar icon are on the **Settings** tab: **Set key** takes the next key you press (with Shift, Ctrl or Alt if you like; a key that already does something asks first, and you click "Use X?" to take it; Escape cancels; right-click clears it), and the small icon beside it goes on an action bar: drag it to a slot. It's a macro named "Unmaker" that clicks this button. The key also shows in the game's Key Bindings menu.
6. **Disenchant selected:** disenchants only the row you clicked, if it's checked.
7. **Tabs:** Items, Stats, History, Kept and Settings.

<p align="center">
  <img src="docs/screenshots/unmaker-bags.png" alt="Unmaker's compact view above the bag window and the Unmaker button below it, labelled: compact view with the next item and one button; the Unmaker button, dragged anywhere" width="520">
</p>

**Compact view and the button:**
1. **Compact view:** the condense button in the title bar shrinks the window to the next item and its button. It keeps its own spot on the screen.
2. **The Unmaker button** (bottom right of the screen) opens and closes the window. Drag it anywhere; right-click puts it back.

<p align="center">
  <img src="docs/screenshots/unmaker-stats.png" alt="Unmaker's Stats tab, labelled: all characters or one, with totals today, this session and by quality; unmade per day for 14 days; fun facts (most unmade, best item, busiest day); lifetime materials" width="680">
</p>

**Stats tab:**
1. **Counts:** lifetime, today and this session.
2. **Characters:** the dropdown picks all your characters together or one of them.
3. **Chart:** how many items you unmade each day for 14 days, today in gold. It follows the dropdown.
4. **Fun facts:** your most-unmade item, best item, busiest day and first disenchant.
5. **Materials:** everything your disenchants have given you.

<p align="center">
  <img src="docs/screenshots/unmaker-history.png" alt="Unmaker's History tab, character names hidden, labelled: every disenchant, all characters or one, sorted by any heading; what each one gave, hover an icon for its name" width="680">
</p>

**History tab:**
1. **Characters:** show every character's disenchants, or just one character's.
2. **Headings:** click one to sort, and again to reverse. Dates read month-day, then time; hover a row to see the year.
3. **Who:** the character that unmade the item (names are hidden in this picture).
4. **Got:** the materials each disenchant gave, as a count and an icon each. Hover an icon for its name, or the row for the full list.

<p align="center">
  <img src="docs/screenshots/unmaker-kept.png" alt="Unmaker's Kept tab, labelled: items you chose to keep; Forget puts one back on the list" width="680">
</p>

**Kept tab:** every item you unchecked, and whether it's in your bags. **Forget** puts one back: it starts checked again, unless a setting keeps it (like Keep epics).

<p align="center">
  <img src="docs/screenshots/unmaker-settings.png" alt="Unmaker's Settings tab, labelled: start unchecked or hide (epics, soulbound gear, equipment sets); open it for you when you loot or with your bags; the button by your bags and what an item gives on its tooltip; history length, 500 to 10,000 disenchants; a key or action bar icon for Disenchant next" width="680">
</p>

**Settings tab:**
1. **What starts unchecked or hidden:** epics, soulbound gear and items in your equipment sets.
2. **When the window opens by itself:** when you loot gear to disenchant, or with your bags (and it closes with them too). Only on characters that know Disenchant.
3. **The Unmaker button:** show or hide it, and whether it shows only while your bags are open (on by default; turn it off with a bag addon such as Bagnon). `/unmaker` or `/um` opens the window either way.
4. **History length:** keep 500, 1,000, 5,000 or 10,000 disenchants in the History tab. The Stats totals count every disenchant either way.
5. **Disenchant next:** its key and action bar icon (see the Items tab above).

<p align="center"><sub>Game art in the screenshots © Blizzard Entertainment, Inc.</sub></p>

### How to use it

1. Open the window. It needs a character that knows Disenchant (Enchanting).
2. Uncheck anything you want to keep.
3. Click **Disenchant next** once per item, and take the loot. The button waits until the loot window closes, then moves to the next item.
4. Or click a row and use **Disenchant selected** for just that item. It only works on a checked item.

### Good to know

- An item you uncheck stays unchecked next time, on every character. Checking an Epic or soulbound item only lasts until you log out.
- Before every cast, Unmaker checks the bag slot still holds that exact item. If your bags changed, nothing happens and the list updates.
- Items in a saved equipment set are hidden.
- If a disenchant fails (you moved, say), the item stays on the list and the window shows the game's reason. If the game won't disenchant an item at all, uncheck it.
- **Settings tab:** keep epics, keep soulbound gear, hide equipment-set items, open when you loot gear to disenchant, open and close with your bags, show or hide the Unmaker button (and whether only with your bags), and give **Disenchant next** a key or an action bar icon.
- With a fast-loot addon the button may stay locked a little longer. It unlocks by itself after 10 seconds.
- **Stats tab:** items unmade this session, today, lifetime and in your best session; counts by quality; your most-unmade item, best item and busiest day; and lifetime materials. Pick all your characters together or one of them from the dropdown at the top. A 14-day chart shows how many you unmade each day.
- **History tab:** your last 500 disenchants (up to 10,000 from Settings), newest first, and who unmade each. Pick a character from the dropdown to see only theirs. Click **Item**, **ilvl**, **Who** or **When** to sort, and again to reverse.
- **Gives and tooltips:** the chances come from your own results once you have 5 disenchants of that kind of item (same quality, armor or weapon, and item-level range). Until then they come from [warcraft.wiki.gg's disenchanting tables](https://warcraft.wiki.gg/wiki/Disenchanting_tables) (CC BY-SA 4.0), plus two places where Forever is different: blues below item level 20 give dust or essence like a green, one more of each (blue weapons below 16 show nothing until you've disenchanted some), and green weapons from item level 21 to 30 give Greater Magic Essence. Those two follow what other Forever players' tools report; so far Unmaker's own results have confirmed one blue. The tooltip shows each material as its icon with its chance (and how many, when more than one), and says where the numbers come from: "Guide", "Forever rule" for those two, or "From 12 of yours". Turn the tooltip lines off in **Settings**.
- **Kept tab:** every item you've unchecked, so Unmaker keeps it, in or out of your bags. Click **Forget** to put one back: it starts checked again, unless a setting keeps it (like Keep epics).
- Every character can see every character's stats and the shared history. They only count disenchants done with Unmaker's buttons.

### What it does not do

- It never disenchants more than one item per click, never clicks for you, and never casts from a timer.
- It does nothing in combat. The window waits until the fight ends to open or close.
- It doesn't sell, mail, or delete anything, and it sends nothing to other players.

---

## Development

Want to change an addon or build your own? [docs/development.md](docs/development.md) covers the tools for Linux, Windows (WSL 2) and macOS, the checks, trying an addon in game, and releases. [CONTRIBUTING.md](CONTRIBUTING.md) covers how we work.

## Trademarks and copyright

These are unofficial player addons. They are not affiliated with, endorsed by, or sponsored by Blizzard Entertainment or Microsoft.

World of Warcraft, WoW, Warcraft, Battle.net, and Blizzard are trademarks or registered trademarks of Blizzard Entertainment, Inc. in the U.S. and/or other countries. Other names are the property of their respective owners.

The code is original addon code. It does not include Blizzard's client files, interface code, or copied text from their games or website. Unmaker's disenchant chances (`addons/Unmaker/UnmakerResults.lua`) are based on [warcraft.wiki.gg's Disenchanting tables](https://warcraft.wiki.gg/wiki/Disenchanting_tables), used under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The screenshots in `docs/screenshots/` show these addons in the game. The game art in them is © Blizzard Entertainment, Inc., shown here for noncommercial use under the terms of [Blizzard's legal FAQ](https://www.blizzard.com/en-us/legal/28d5ebbf-c245-4408-8ba9-043dd5f056bf/legal-faq), and is not covered by this project's license. Naming a product or a game API here is only so a reader can find it.

## License

[Apache License 2.0](LICENSE). A pull request is a contribution under that license. The license covers this project's own code.

One exception: the disenchant table data in `addons/Unmaker/UnmakerResults.lua` (marked in the file) comes from [warcraft.wiki.gg's Disenchanting tables](https://warcraft.wiki.gg/wiki/Disenchanting_tables) and is shared under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), as that page is. It does not cover Blizzard's games, art, or trademarks. Blizzard's addon policy also applies to any shared copy: it must stay free and readable.
