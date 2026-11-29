# Capitalism! Crafting & More

A gold-making guide for **WoW Forever**: gathering, crafting profits, recipes worth farming, Waylaid Crates,
trainers and a shopping-list calculator. It appears beside the Auction House (or anywhere with `/cap`).

## Install

1. Copy the **`Capitalism`** folder (the one that directly contains `Capitalism.toc`) into
   `World of Warcraft\_forever_\Interface\AddOns\`, next to Auctionator. Do **not** copy the whole
   `WoWGoldAddon` project folder: the game only looks one folder deep. The result must be
   `AddOns\Capitalism\Capitalism.toc`.
2. Remove the old `AddOns\ForeverGold` folder if you have it (the addon was renamed). Your saved settings and
   prices are carried over automatically.
3. Start the game. The TOC targets Interface 16001, the number WoW Forever's own addons use.
4. Open the Auction House. The **Capitalism!** window opens beside it (the **Capitalism!** button on the AH
   toggles it, `/cap` opens it anywhere). Drag the window by its frame; `/cap reset` puts it back.

## What it shows

| Tab | Sub tabs | Contents |
|---|---|---|
| **Gathering** | Skinning, Herbalism, Mining | Skinning: mobs ranked by gold per skin (incl. the *Scarce* Pristine drops), level, zone, skill needed. Herbalism / Mining: price, skill needed, how many are listed, where the nodes are and the drop chance per node (new Forever herbs/ores included). |
| **Crafting** | Leatherworking, Engineering, Alchemy, Blacksmithing, Tailoring, Cooking | Buy the materials on the AH, sell the craft on the AH: cost, sale price after the AH cut, profit, margin and estimated sales per day (from your own scans). |
| **Vendor Flips** | All, plus one per profession | The same recipes, but the result is sold to a vendor: instant profit, no waiting on the AH. |

| **Recipes** | All, plus one per profession | Pattern / plan / recipe items worth farming and selling on the AH: price, skill, best source, estimated sold per day (from your own scans) and how many are listed. Sort by price or by /day. Right-click for the recipe location dialog, the map and the Calculator. Prices come from your scan or Auctionator. |
| **Favor** | Waylaid, Writs | Waylaid Crates for the Azeroth Commerce Authority (tier check boxes Apprentice / Journeyman / Expert / Artisan work independently; none ticked shows every tier): crate price, the cheapest of the bundles that fills it (only one bundle is needed), total cost, Merchant's Favor it gives on hand-in and the cost per Favor, cheapest first. Hover for every bundle. Expert/Artisan Favor values are estimates (marked `*`). The **Writs** sub tab (with its own Journeyman / Expert / Artisan check boxes) lists every Craftsman's Writ with its price, the cost of the item to hand in (crafted or bought, whichever is cheaper), the average coin pouch reward and the net coins, plus the hand-in NPC and zone (right-click for the map). Data: `tools/build_crates.py`, `tools/build_writs.py`. |
| **Training** | One per profession | Which trainer to visit for each rank (Apprentice, Journeyman, Expert, Artisan): skill and character level needed, training cost, the main trainers with their zone and faction, right-click to open the map. *Alliance trainers only*, *Horde trainers only* and *Show every trainer* filters. Cooking, First Aid and Fishing: the Expert book is sold by vendors and the Artisan rank is a quest (listed with its giver and what to bring). Data: `tools/build_training.py`. |
| **Calculator** | All, plus one per profession | Pick any recipe (search box and profession buttons), enter how many to craft (the **Queue** sub tab keeps several crafts and builds one combined shopping list), and get a shopping list: needed / owned / cost of what is still missing, plus totals for selling on the AH or to a vendor. **Purchase** next to a material opens it in the Auction House with the quantity set (it never buys; you press Buy). Right-click any recipe in Crafting or Vendor Flips and choose **Go to Calculator** to jump here with it selected. |
| **Settings** | General | Open automatically with the Auction House (on by default), show the Gold Guide button, the no-data scan popup, lock the window position, window size, price source, reset position. |

**Items (side tab):** the tab on the right edge of the window lists every item with a saved Auction House price (from your own scans). Pick one to see its description, price, how many are listed and, where known, sales per day, plus vendor prices. Sub tabs: All, Crafted, Recipes. Auctionator-only users can still see prices everywhere else; this list is built from your own Full Scans. Sales per day is estimated from your own Full Scans.

**Profit (side tab):** the second tab on the right edge. *Farming*: press Start and it counts the items you loot and the coin you pick up, valued at their Auction House price after the AH cut (or the vendor price if higher), with gold per hour, a latest-loot list, lifetime stats, a 14-day chart and your best earners. *Crafting*: every item you create is recorded with the cost of its materials; when you collect an "Auction successful" mail, the money is matched to the crafted item and the profit is added to the lifetime stats and charts. Sales are matched by item name and the number sold is estimated from the money received, so treat per-item profit as an estimate.

**Item tooltips:** items show a `Capitalism! - <price>` line (turn it off in Settings).

**Professions (side tab):** a leveling planner for Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, First Aid, Leatherworking, Mining (smelting) and Tailoring. It starts at your current skill and plans up to 300; *All levels* shows the best path for 1-300. For every skill point it takes the recipe with the lowest *expected* cost: the materials (minus what a vendor pays for the product) divided by the chance that the craft raises your skill. Orange recipes (100%) are preferred; yellow and green recipes are used where they are clearly cheaper or where no orange recipe exists, which is what happens at the awkward levels. The odds use the usual community model (100% orange, falling linearly from yellow to gray, about 75% while yellow and 25% while green); Blizzard does not publish the real numbers. By default only trainer recipes are used; tick *Vendor recipes* or *Drop recipes* to include patterns you have bought or already know. Each step lists the materials with Need / Have / Still to buy and Purchase buttons, there is a whole-path shopping list, and **Add step / whole path to queue** sends the plan to Calculator > Queue so you level and shop in one place. Data: `tools/build_leveling.py`.

**Right-click menus:** in Gathering, right-click a row to open the map at one of its zones. In Crafting and
Vendor Flips, right-click a craft for *Go to Calculator* or *Show Recipe Location* (who drops or sells the
pattern, level, drop chance, other sources, Auction House price, and a *Show Location* map button).
Recipe sources come from Wowhead (`tools/build_sources.py`): drops (with level and chance), vendors, quests and
trainers ("Taught by"). The addon asks the game which faction you are and lists your faction's vendors, trainers and quests first; the other faction's sources stay visible and are tagged `[Alliance]` / `[Horde]`. About 70 recipes have no entry.

Hover a row for the full breakdown (drops, reagents with prices, nodes and zones).
Click a column header to sort. Shift-click a row to link the item in chat.
Filters: search, *only my skill level*, *hide unprofitable*, *hide elites / dungeons*.

## Where prices come from

The window shows live profits from **your own Auction House scan**:

* **Full Scan** - one `C_AuctionHouse.ReplicateItems` request that reads the whole AH (the server allows
  it once every 15 minutes, and Auctionator's full scan uses the same allowance).
* **Scan Tab** - looks up only the items used by the list you are viewing, one at a time (throttled, but
  no 15-minute cooldown).
* **Auctionator (optional)** - if installed, its stored prices are used automatically; scanning with
  Auctionator updates this window too. Capitalism! works fine without it.
* **No built-in prices.** Nothing market-related ships with the addon, so nothing can be out of date: until you
  run a Full Scan (or have Auctionator) the price columns stay empty and say so.

The **Prices:** button at the bottom switches between Auto / Own scan / Auctionator.
When you open the AH with no auction data, you get a notice with a **Scan Now** button; the first Full Scan fills in every tab.

## Notes and limits

* Profit subtracts the Auction House cut; AH deposits are not included.
* Vendor prices are built in. Drop rates, node data, recipes, trainers and quests come from Wowhead (Forever)
  as of November 2026 and do not update by themselves. No Auction House prices or sales numbers are shipped.
* A few Forever zones have no public name yet and show as `Forever zone #id`.
* Skinning skill needed is computed with the classic rule (level x 5, with the usual low-level steps).

## Rebuilding the data

`tools/build_data.py` (and the other `tools/build_*.py` scripts) turn the JSON files in `tools/data/` into the
`Data_*.lua` files. They only contain static game data, no market prices.

## Sales per day

Capitalism! estimates sales per day from **your own Full Scans**; nothing is downloaded and no sales numbers ship with
the addon. Each Full Scan stores how many of every item were listed and how long they had left. Comparing two scans
(at least 30 minutes apart) gives the units that disappeared, minus the ones that simply ran out of time, divided by
the days between the scans. The figure is averaged over about two weeks of scans and shows `-` until you have done
two Full Scans a few hours apart. It is a lower bound: auctions posted after the first scan can hide some sales.

## License

Copyright (c) 2026 mxvericklol. **All rights reserved.** Capitalism! is not open source: you may download it and use it to
play, and you are welcome to open issues and pull requests, but copying, re-uploading, modifying and sharing, or reusing its
code or data in other projects needs written permission. See [LICENSE](LICENSE) for the full terms.

Some of the data was compiled from Wowhead and QuestieDB and stays under their owners' terms: see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). World of Warcraft is a trademark of Blizzard Entertainment, Inc.; this addon
is not made or endorsed by Blizzard.
