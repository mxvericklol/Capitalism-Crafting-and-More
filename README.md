# Capitalism! Crafting & More

**The gold-making addon for WoW Forever.** Most auction addons show you a price. Capitalism! tells you **what to do with it**:
- which crafts make a profit and how fast they sell;
- the cheapest way to level every profession;
- where your farming time is worth the most;
- how to get to every trainer, vendor and auctioneer.

Every number is priced from your own server's Auction House.

Open it with `/cap`, the minimap button, or automatically beside the Auction House.

**Not sure what to do with your next hour?** The **Next Hour** page ranks every way to make gold the addon knows (crafts, gathering and combat routes, elite hunts, dungeon runs, writs, fishing, flips and selling your bags) by gold an hour, and plans the best mix for the next 60 minutes.

---

## 📊 Auction House intelligence

A price on its own doesn't tell you much. Capitalism! turns your scans into **market data you can act on**.

- **One-click Full Scan** reads the entire Auction House in a single request. A live cooldown timer and progress bar sit on the button, and Auctionator prices are used automatically if you have it.
- **Prices that one stray listing can't fake.** An item's price is the average of its 5 cheapest units, not a single lucky auction. The cheapest listing is still shown beside it.
- **Sales per day, from your own scans.** Capitalism! compares each scan with the last one and counts the listings that disappeared near the market price. Listings that simply expired, and pricey ones that were cancelled or reposted, are left out. Averaged over two weeks, that gives an estimate of **how fast an item sells**, shown as an upper limit.
- **Listings and vendor value** for every item you've scanned. Browse them all in the built-in item list.
- **Price warnings ⚠** mark items whose price might not hold. Hover the mark to see why, with the numbers behind it:
  - only a few are listed;
  - the price is far above what it costs to make or what a vendor pays;
  - the price is far above the item's own usual price, so the cheap ones were likely bought out;
  - you'd bring more to market than it sells in a session.

  Lists keep the price and show the mark, so you decide. Routes and automatic picks leave out only a price that is plainly manipulated.
- **Never stale.** No market prices ship with the addon. Everything comes from **your server, right now**.
- **Prices in every tooltip**, so you know what an item is worth the moment you loot it, plus what it costs to craft, how fast it sells, whether it's cheap or dear against its last 10 days, and what it disenchants into. Each part can be switched off.

All of this feeds every other feature: profit, leveling costs, farming routes and crate costs all use the same live prices.

---

## ⚒️ Crafting for profit

- **Every recipe, priced:**
  - material cost;
  - sale price after the AH cut;
  - profit and margin;
  - how many sell per day.

  Sort by profit to see what's worth crafting today, and by sales per day to see what will actually sell.
- **Every profession that makes something to sell:** Alchemy, Blacksmithing, Cooking, Enchanting (wands, oils, rods), Engineering, First Aid, Leatherworking, Smelting and Tailoring, including Forever's new gear sets.
- **Craft or buy:** a material you know how to make (bars, bolts, cured hides) is costed at its crafting price when that's clearly cheaper than buying it. You can switch this off in Settings.
- **Vendor prices learned as you play:** every merchant you visit teaches Capitalism! what it sells, so thread, vials, dyes and flux are costed at the vendor price.
- **Cooldown crafts** such as Mooncloth and transmutes are suggested once per cooldown, never as "make 20". A **cooldown tracker** shows when each of your characters can craft them again and tells you when one is ready.
- **Disenchanting:** what every green, blue and purple item disenchants into, and an Economy page that says the best use of everything in your bags: disenchant, auction, vendor or keep.
- **Alts and banks:** what your other characters hold, right in the item tooltip.
- **Vendor flips:** recipes whose materials a vendor sells. Buy, craft and sell on the AH, with no farming needed.
- **Recipes worth farming:** what every pattern, plan and recipe sells for, how fast it sells, and exactly where to get it.
- **Craft Queue:** queue as many crafts as you like and get **one combined shopping list**:
  - what you need;
  - what's already in your bags;
  - what's still missing;
  - the total cost and expected profit.
- **One-click Purchase:** opens each missing material on the Auction House with the quantity already set; you press Buy.

## 📚 Profession leveling planner

Level any crafting profession to 300 for **the least gold possible**, priced from the current market.

- **Plans from your current skill**, or shows the full 1–300 path.
- **Picks the cheapest recipe for every skill point by expected cost:**
  - what the materials cost;
  - minus what the result sells back for;
  - divided by the real chance that the craft gives a skill-up.

  Orange recipes are preferred. Yellow and green ones are used where they're clearly cheaper, which is what gets you through the awkward levels.
- **Knows what you have.** Every step shows Need, Have and Still to buy, with Purchase buttons. There's also a shopping list for the whole path, and you can send it to the Craft Queue.
- **Guides you on screen.** A banner walks you through each step: get the tool, visit the trainer (with a GPS arrow to them), learn the recipe, buy the materials, craft.
- **Covers every profession:**
  - Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, First Aid, Leatherworking and Tailoring;
  - Mining and Herbalism, with the nodes to gather at each skill level and where they are;
  - training costs and the quests for higher ranks.
- **Price-aware cost to 300** on every profession card, so you can see which profession is cheapest to pick up.

## 💰 Farming routes, built from the market

Capitalism! doesn't use a fixed farming guide. **It generates its own routes** from your Auction House prices and ranks every one by **gold per hour**. When prices move, the best route changes with them.

Each route is built from:

| Input | Where it comes from |
|---|---|
| **Spawns** | Node and mob spawn locations from Wowhead's WoW Forever data, grouped into hotspots where they are densest |
| **Drop rates** | Every item a node or mob can drop, with its real chance and stack size |
| **Value** | The lowest listing on your Auction House after the cut, or the vendor price when a vendor pays more |
| **Time** | Travel between stops, time to gather, fight, loot and skin, and respawn timers on loops |
| **Your skill** | Only nodes and mobs you can actually gather or skin |

- **Five kinds of route:**
  - **Mining:** one efficient pass through a zone.
  - **Herbalism:** the same, for herbs.
  - **Skinning:** respawn loops around dense packs of beasts.
  - **Hybrid:** two professions on one path.
  - **Combat:** mobs valued by their entire loot table, plus the skin when your Skinning makes it worth the time.

  Elite hunts and dungeon runs are clearly marked as slower and more dangerous.
- **Drop rates for every item:** every route breaks down exactly where its gold comes from:
  - each item's drop chance per node or kill;
  - how many you'll get per hour;
  - the gold per hour each item adds, and its share of the total.
- **Target farming:** pick any item, such as Essence of Water, and the routes rebuild around only the mobs that drop it.
- **Hotspot loops:** circles on the map mark each spawn area. The run counts your loot ("Looted 4 of about 6 here") and moves on once the spot is cleared.
- **Target Enemy button:** one click targets the closest mob on your route.
- **Self-correcting:** your real runs are compared with the estimate, and future routes are adjusted.

---

## 📖 Your in-game wiki

Capitalism! carries a **WoW Forever database** inside the game, so you spend less time alt-tabbing to look things up.

- **1,600+ recipes:** every reagent, the skill needed, and what the result is worth.
- **Where every recipe comes from:** who drops it (with level and drop chance), who sells it, which quest rewards it, or who teaches it. Your faction's sources are listed first.
- **800+ mobs:** level, health, full loot table with drop chances, skins, and where they spawn.
- **Every gathering node:** what it yields, the skill needed, and every zone it appears in.
- **Every trainer and vendor:** what they teach or sell, the cost, the faction, and the exact location on the map.
- **Every scanned Auction House item:** price, listings and sales per day.

Right-click almost anything to open its source, its location on the map, or the Calculator.

## 🧭 Navigation

Capitalism! takes you there with a **GPS arrow**: to any NPC, recipe source or farm.

- **Nearest auctioneer, trainer or vendor:** one click picks the closest one of the kind you need and starts guiding you.
- **Any NPC by name or item:** search for an item to find who sells it, then navigate to them.
- **Recipe sources:** go straight to the vendor who sells a pattern or the mob that drops it.
- **Leveling steps:** the planner sends you to the right trainer or vendor at the right time.
- **Cross-continent travel:** routes use your known flight paths, boats and zeppelins, and take the quickest way.
- **Terrain that learns:** Capitalism! remembers where you can actually walk, ride and swim, so routes steer around cliffs and walls.

---

## 📦 Waylaid Crates and Craftsman's Writs

- **Your crates:** what each one still needs, how close it is to done, and the cheapest bundle to finish it, with a button to buy the missing items.
- **Every crate ranked** by cost per **Merchant's Favor**, filterable by tier.
- **Writs:** each hand-in priced at whichever is cheaper, crafting it or buying it, with the average coin reward, the **net coins**, and where to turn it in.

## 📈 Profit tracking

- **Automatic ledger:** every item you craft is recorded with what it cost. Every "Auction successful" mail is matched back to it, so you see real profit, not guesses.
- **Home dashboard:**
  - profit today, this week and lifetime;
  - the value of your unsold and listed stock;
  - a 14-day chart and your best earners;
  - gold across all your characters.
- **Live gold per hour** while you farm. Every looted item counts at its market value.
- **Manual tracker** for anything else, such as questing or your own routes. It survives /reload, logouts and disconnects, and swapping gear or equipment sets doesn't count as loot.
- **Stacked auctions that sell a few at a time** are booked piece by piece, from the sale mail.

## 🛠️ And more

- **In your language:** English, German, French, Spanish and Russian.
- **Modern and Classic windows:** pick your style the first time you open the addon and switch anytime.
- **Minimap button:** move it anywhere around the minimap.
- **Window placement:** the window opens beside the Auction House, or you can lock it in place.
- **Options > AddOns entry** and **key bindings** to open the window and to start or stop the profit tracker.
- **Routes keep up with the market:** after a new scan your saved routes are re-priced instantly instead of being worked out again.

---

## Install

1. Copy both folders, **`Capitalism`** and **`Capitalism_Routes`**, into `World of Warcraft\_forever_\Interface\AddOns\`. The game expects `AddOns\Capitalism\Capitalism.toc`.
   `Capitalism_Routes` holds the spawn points and combat data for routes. It is only loaded when a route needs it, so it costs no memory until then. Keep it enabled in the AddOns list.
2. Start the game and open the Auction House, or type `/cap`.
3. Run a **Full Scan** once to fill in every price.

Commands:
- `/cap` opens the window.
- `/cap reset` moves the window back to the center.
- `/cap setup` lets you choose the window style again.
- `/cap tracker` starts or stops the profit tracker.
- `/cap errors` opens the error log, ready to copy into a bug report.
- `/cap help` lists every command.

Game data (spawns, drop rates, recipes, trainers and NPCs) comes from Wowhead's WoW Forever pages, as of November 2026.

---

## License

Copyright (c) 2026 mxvericklol. **All rights reserved.** You may download Capitalism! and use it to play, and issues and
pull requests are welcome. Redistribution, modification, or reuse of its code or data requires written permission. See
[LICENSE](LICENSE).

Some data was compiled from Wowhead and QuestieDB and remains under their owners' terms; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). World of Warcraft is a trademark of Blizzard Entertainment, Inc. This
addon is not made or endorsed by Blizzard.
