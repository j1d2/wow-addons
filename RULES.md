# Rules for these addons

Checked against Blizzard's published rules on 2026-11-09, before this repository was created.

Sources:

- [UI Add-On Development Policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534) (Kaivax, still the posted policy)
- Blizzard End User License Agreement, license limits on bots, cheats, and hacks
- [Policy update for input broadcasting software](https://worldofwarcraft.blizzard.com/en-us/news/23558957/policy-update-for-input-broadcasting-software)
- Warcraft Wiki, Patch 1.60.1 API changes, and `C_AuctionHouse.SendBrowseQuery`

## Allowed

- Plain Lua addons that use the API the Forever client exposes. Forever is interface `16001` and the mainline API, not the Classic Era API.
- Showing auction data the server already returned.
- A search that starts from a button click (Search, or a choice picked in Buy's quality or Show dropdown), or from an item dropped on a slot (one mouse release), and only when `C_AuctionHouse.IsThrottledMessageSystemReady()` is true. One click or drop sends one search. Item searches (`SendSearchQuery`, `SendSellSearchQuery`) follow the same rule as `SendBrowseQuery`, and their results are shown, not saved.
- A full-house price scan that starts from a Scan click, calls `C_AuctionHouse.ReplicateItems` once, and then waits out the 15 minute account throttle. The listing reads are spread across frames. Seller names are not saved. Saved prices may be shown on item mouseovers.
- Lists and windows built only from saved scan data: HouseLedger's Market tab (deals, drops and rises) and its Price Check window (`/pc`, usable anywhere) read saved prices and send nothing on their tabs, view dropdown, searches, scrolling, row clicks or hovers. The one exception is the **Buy** button on Market's picked row (see buying below): its click sends one item search for that row, as on the Buy tab. Its tab is a plain button of our own and presses nothing on Blizzard's window. Item names and qualities from the scan's own listings may be saved; seller names may not.
- Buying at the buyout price, each step on its own click, as Blizzard's buy window does it (HouseLedger's `Purchase.lua`, the only file the `policy` check lets buy). A click on the picked row's **Buy** button sends one item search for its listings (the same rule as Search). For a stackable item, **Buy** asks the house's price for that many (`C_AuctionHouse.StartCommoditiesPurchase`) and **Confirm** buys at the price the house quoted (`ConfirmCommoditiesPurchase`); a quote over 5% above the listings is refused, as in Blizzard's window, and the quote is dropped (`CancelCommoditiesPurchase`) whenever the listings close. For gear, **Buy** only asks to confirm and **Confirm** buys that one listing at its buyout (`C_AuctionHouse.PlaceBid` with the buyout amount). After Confirm the buttons lock until the house answers, so a double click can't buy twice. Nothing searches again after a buy. Bids are not made; seller names are never read. Blizzard marks `StartCommoditiesPurchase` and `PlaceBid` as restricted to the player's own click, which every one of these steps is. Both Confirm steps are on by default, as in Blizzard's window, and Settings can turn each off. Gear: Buy then buys at once (`PlaceBid` on that one click). Stackables: Buy still asks the house's price first, and buys at the quote only when it is the first answer to that click, comes back no higher than the listings showed, and its unit price fits the amount asked for (the price events carry no item ID); anything else waits for Confirm, and over 5% is still refused. A double click on a listing row doesn't buy: the row's Buy button ignores a click in the first half second after the pick. The game marks only `StartCommoditiesPurchase` as needing the click; `ConfirmCommoditiesPurchase` has no restriction (AuctionHouseDocumentation, build 71037), so one click still makes one purchase. That is what the API marks, not a line in Blizzard's policy text; if Forever ever blocks the call from an event, the buy stays locked and says to check the mailbox.
- Posting from HouseLedger's Sell tab (`Post.lua`, the only file the `policy` check lets post): the item dropped on its slot, one `C_AuctionHouse.PostCommodity` (stackables) or `PostItem` (one copy, a buyout and no bid) per Post click, both restricted by the game to the player's click. A price warning or the Confirm setting (on by default) makes it a second click first; a warning click counts as the confirm. On Forever the game never asked to confirm a post in testing, even at 1 copper; if it does (`needsConfirmation`), the next click calls `ConfirmPostCommodity`/`ConfirmPostItem`. Never Blizzard's sell window, its price box or its Post button. The bag slot is checked to still hold the item on the click.
- Reading the player's own auctions for HouseLedger's Auctions tab (`Auctions.lua`): one click on the tab sends at most one `C_AuctionHouse.QueryOwnedAuctions`. Our tab is linked to Blizzard's Auctions tab (below), whose list sends its own query as it opens, so HouseLedger asks itself only when Blizzard's Auctions tab was already open (its list then asks nothing) or isn't linked, and only when `IsThrottledMessageSystemReady()` is true; the answer (`OWNED_AUCTIONS_UPDATED`, also sent when Blizzard's own Auctions tab asks) is read with `GetOwnedAuctions` while the house is open and saved per character. The `bidder` field (another player's name) is never read or saved. Nothing cancels: `CancelAuction` stays banned by the `policy` check.
- Reading the mailbox for HouseLedger's History tab while the player has it open: on `MAIL_INBOX_UPDATE`, `GetInboxHeaderInfo` and `GetInboxInvoiceInfo` for each mail. Nothing is taken, deleted, returned, sent, opened or asked for (`TakeInboxItem`, `TakeInboxMoney`, `DeleteInboxItem`, `ReturnInboxItem`, `AutoLootMailItem`, `SendMail`, `CheckInbox` and `GetInboxText`, which marks a mail read, are banned by the `policy` check). The other player's name in an invoice is never read or saved.
- Following Blizzard's auction window with `hooksecurefunc`: its tab, and the item put in its Sell window, so HouseLedger shows the results Blizzard's own search brought back. Following sends no search.
- In-game macros made in Blizzard's macro window. One press, one action. A `/castsequence` still needs a press for each step.

## Not allowed

- Copying another addon's code, name, or art. Auctionator is the feature reference only.
- CurseForge, Overwolf, or any outside program that installs or runs addon code.
- Obfuscated or encoded Lua.
- Charging for an addon, a "premium" feature, or a service required to use it. No donation nag inside the game.
- Ads inside the game.
- Bots, AutoHotkey, hardware repeaters, and software that broadcasts one key to more than one client.
- Posting, buying, bidding, or canceling without a fresh click for that action. HouseLedger buys and posts (see Allowed); it does not bid or cancel, and the `policy` check still blocks those calls.
- Another full scan inside the 15 minute throttle, a scan that starts by itself when the auction house opens, or a loop of browse queries that dumps the house in the background.
- Calling `C_AuctionHouse.SendBrowseQuery` from `/run` or `/script`. Blizzard marks that function `#noscript` because doing so breaks the auction house. This repo treats every `C_AuctionHouse` search the same way.
- Calling a method on Blizzard's auction window or changing it from addon code: switching its tab, putting an item in it, filling its search box. On Forever, `/run AuctionHouseFrame:SetDisplayMode(...)` left every auction house search spinning until the game restarted, though Blizzard's own tab button calls the same method. Blizzard's searches are `#noscript`, and Blizzard's window keeps what script code set up, so its later searches stall (players call this bricking the auction house). Changes from addon code leave taint on that window too; Auctionator resets fields after it touches it. Read it, anchor to it, or follow it with `hooksecurefunc`; `scripts/addon_checks.sh policy` flags anything else. The one way to switch its tabs: our tab is a `SecureActionButtonTemplate` with `type="click"` and `clickbutton` set to Blizzard's tab, so on the player's click the game's own secure code presses Blizzard's tab. Blizzard's Buy and Sell panels send no query when shown, so that click is still one action; its Auctions panel sends one owned-auctions query, so our Auctions tab then sends none of its own. The secure tabs make our window protected: in combat it waits (showing, hiding, moving, tab marking, and the panels if the game's `IsProtected` says they are protected too), and catches up when combat ends.
- Combat automation, secret-value math, or anything that plays the character.
- `setfenv` or `getfenv`: swapping a function's environment hides what the code really does. Also the `debug` library, which reaches into other code, and `RunMacro`, which plays the character. `scripts/addon_checks.sh policy` blocks them in addon files.

## Disenchanting (Unmaker)

- **Allowed:** one click or one key press disenchants one item. The click goes to a Blizzard `SecureActionButtonTemplate` that is set, in `PreClick`, to `type = "spell"`, `spell = 13262` (Disenchant), `target-bag` and `target-slot`. Blizzard's own code casts, and `PostClick` clears the button. A key binding to that button counts as a press.
- **Allowed:** reading the bags, listing items, and saving which items the player keeps.
- **Allowed:** setting a key or an action bar button for **Disenchant next** from Unmaker's window (`UnmakerBind.lua`), each on the player's click and never in combat. The key is the binding `Bindings.xml` declares (`CLICK UnmakerNextButton:LeftButton`), set and saved the way Blizzard's Key Bindings menu does it (`SetBinding`, `SaveBindings(GetCurrentBindingSet())`); a key that already does something needs a second press. The action bar button is one account macro, `/click UnmakerNextButton`, made once (`CreateMacro`) and put on the cursor (`PickupMacro`); a macro already named "Unmaker" is reused, never edited. Both only click the secure button, so each press is still one disenchant. Each call has its `-- reviewed:` note.
- **Not allowed:** casting or using bag items from addon code (`CastSpellByName`, `CastSpellByID`, `SpellTargetItem`, `UseContainerItem`, `PickupContainerItem`). `scripts/addon_checks.sh policy` blocks them.
- **Not allowed:** one click that disenchants more than one item, a timer or loop that clicks, or changing the button in combat. In combat the button is left empty, so a click does nothing.
- Before each cast the bag slot must still hold the row's exact item (item ID and link). If not, nothing is cast.
- Unverified on Forever: whether Enchanting skill limits what can be disenchanted. Unmaker doesn't guess. If a cast fails, Unmaker keeps the item and shows the game's reason; the player unchecks an item the game won't take.

## Allowed only with a reason

These calls send data out of the game, or change the player's own setup. An addon may use one only with a `-- reviewed: <why>` note on the same line, so the reason is read in review. `scripts/addon_checks.sh policy` flags any line that names one without the note, so keeping it in a local can't hide it.

- Chat and messages: `C_ChatInfo.SendChatMessage` (and the older `SendChatMessage`), `C_ChatInfo.SendAddonMessage`, `C_ChatInfo.SendAddonMessageLogged` (and the older `SendAddonMessage`), `C_BattleNet.SendWhisper`, `C_BattleNet.SendGameData`
- Settings: `SetCVar`, `C_CVar.SetCVar`
- Keybindings and macros: `SetBinding`, `SetBindingClick`, `SaveBindings`, `CreateMacro`, `EditMacro`, `DeleteMacro`

A message an addon sends must still come from the player's own action and carry nothing private. HouseLedger uses none of these.

Blizzard can disable any of this later. If an API starts requiring a hardware event or disappears, the addon stops calling it.
