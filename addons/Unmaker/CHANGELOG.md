# Changelog

All notable changes to Unmaker. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html). While the version starts with 0, anything may still change.

## [Unreleased]

## [0.5.0] - 2026-12-06

### Added

- An icon in the game's AddOn List (the same one as on CurseForge), instead of a red question mark. Restart the game once after updating (a new file).
- The **Unmaker** button is its own button now, not part of Blizzard's bag window: drag it anywhere (it starts at the bottom right of the screen, above any bag window, and right-click puts it back there), and it also works with a bag addon such as Bagnon. A new Settings box, "Only while my bags are open" (on by default), keeps it on screen when turned off.
- **What it gives.** A **Gives** column on the Items tab shows each item's likely materials, with an icon and its chance, and item tooltips everywhere (bags, links, the auction house) say what an item disenchants into, in two short lines: icons with their chances. Your own results take over once you've disenchanted 5 of that kind of item; until then the numbers come from warcraft.wiki.gg's tables, with Forever's own differences for blues below item level 20 and green weapons from 21 to 30. Turn the tooltip lines off in Settings.
- **Set key** and an **action bar** icon for **Disenchant next**, on the Settings tab: click Set key and press a key (a key that already does something asks first; click "Use X?" to take it), or drag the icon onto an action bar. It's still one press per item. The key is the same one the game's Key Bindings menu shows.
- A **compact view**: the condense button in the title bar shrinks the window to the next item, the count and the Disenchant next button. The expand button brings the full window back, and each character remembers which it used. Each view keeps its own spot: move the compact view over your bags and the full window wherever you like, and each switch puts the window back where that view was left (the full window starts in the middle of the screen). Restart the game once after updating (a new file).
- **Scroll bars** on the Items, History and Kept lists when they hold more than fits. Drag one, click its arrows, or keep using the mouse wheel.
- `/um`, a short way to type `/unmaker`.
- A **Kept** tab: every item you've unchecked so Unmaker keeps it, whether it's in your bags or not. **Forget** puts one back, checked again unless a setting keeps it. Items you kept before this update show once the game has loaded them. Gear in your bags that a setting keeps (Keep epics, Keep soulbound gear) is listed there too, marked Epic or Soulbound; turn the setting off to disenchant it.
- **History length** on the Settings tab: keep 500, 1,000, 5,000 or 10,000 disenchants in the History tab. A shorter one drops the oldest right away. The Stats totals count every disenchant either way.

### Changed

- "Open with my bags" is now "Open and close with my bags": Unmaker opens whenever your bags open, whatever they hold, and closes whenever the game closes your bags (you, a vendor or the mailbox), however you opened it. "Open when I loot" is a separate setting with its own rule.
- Characters show with their full Forever name, first name and surname ("Mira Stone"), in the History tab and the Stats character list, so two characters with the same first name are counted apart. Your older disenchants move to the full name the next time each character logs in.
- The History tab's **Got** column shows each material's count and icon, so a disenchant that gave two or three materials shows them all. Hover an icon for that material's name and tooltip, or the row for the full list.
- The window is narrower (520 wide instead of 600), so it fits beside your bags. The Vendor column leaves out the copper from 1 gold up ("12g 34s").
- Unmaker's files now share their code privately instead of through game-wide names, like HouseLedger. Nothing looks or works differently.

### Fixed

- "Open when I loot" no longer opens for gear you keep (unchecked, on the Kept list, or kept by a setting), or for gear you just took off, such as a weapon swapped for a fishing pole.
- Since the game update of November 20, the game can give a blank realm name: disenchants then had no realm, and that character's own totals in the Stats tab skipped them. Unmaker now uses the realm the game last named, and fills in those disenchants and their character's totals the next time that character logs in.

## [0.4.1] - 2026-11-15

### Changed

- A new one-line description in the game's AddOns list.

## [0.4.0] - 2026-11-14

### Added

- Items tab filters: a quality dropdown ("Rare & down", "Uncommon & down") and an item level range. The count line says how many items the filters hide.
- A **Vendor** column with what a vendor pays for each item, and sortable column headings: click Item, ilvl or Vendor to sort, again to reverse. **Disenchant next** takes the first checked item in the list as you see it.
- A 14-day chart on the Stats tab: how many items you unmade each day, today in gold. It follows the character dropdown.
- History shows **Who** unmade each item, and a character dropdown shows just one character's disenchants. Click a heading again to reverse its sort.

### Changed

- The Stats tab picks a character from a dropdown instead of the < and > arrows, so any character is one click away.
- The window is a little wider, so History dates and item names fit. History dates read month-day then time ("11-14 11:13"); a row's tooltip adds the year.

## [0.3.0] - 2026-11-13

### Added

- A Settings box to hide the **Unmaker** button above your bags. `/unmaker` still opens the window.

## [0.2.0] - 2026-11-13

### Added

- Stats for each character. Use the arrows at the top of the Stats tab to switch between all characters together and each character, from any character. Stats from before this version are counted per character from the History list (your last 500 disenchants); older ones count only in "All characters".

### Changed

- The window remembers where you dragged it, after a reload or logging out. Each character keeps its own spot. It used to open in the middle of the screen each time.

## [0.1.1] - 2026-11-13

### Fixed

- "Open when I loot" and "Open with my bags" no longer open the window on a character without Enchanting. Settings are shared by every character, so they used to open it on alts too. `/unmaker` and the bag button still open it there.

## [0.1.0] - 2026-11-12

First release.

### Added

- A window that lists the gear in your bags you can disenchant: Uncommon, Rare and Epic armor and weapons.
- Checkboxes: an item you uncheck is kept and stays unchecked next time.
- **Disenchant next** disenchants the next checked item, one click per item, and can be bound to a key.
- **Disenchant selected** disenchants the row you clicked, if it is checked.
- A Settings tab: keep epics, keep soulbound gear, hide equipment-set items, open when you loot gear to disenchant, and open with your bags.
- `/unmaker` and an Unmaker button above your bags open the window.
- "Unmade" counts at the top of the window: this session and lifetime.
- A Stats tab: counts by session, day, lifetime and quality, your most-unmade item, best item, busiest day, and lifetime materials.
- A History tab: the last 500 disenchants with the materials each gave, newest first, sortable by item, item level or time.
