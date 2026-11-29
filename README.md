# Capitalism! Crafting & More

**The gold-making addon for WoW Forever.** Capitalism! reads the Auction House, works out where your time is worth the most,
and walks you there: farming routes built from live prices, crafts that make a profit, and the cheapest way to level every
profession.

Open it with `/cap`, the minimap button, or automatically beside the Auction House.

---

## 💰 Farming routes, built from the market

Most farming guides are a list someone wrote years ago. **Capitalism! builds its own routes** from your current Auction House prices
and ranks them by **gold per hour**. Prices change, and the ranking changes with them.

Each route is built from these ingredients:

| Ingredient | Where it comes from |
|---|---|
| **Spawn points** | Thousands of node and mob spawn locations from Wowhead's WoW Forever data, grouped into hotspots where they are densest |
| **Drop rates** | Every item a node or mob can drop, with its real chance and stack size |
| **Item value** | Your latest Auction House scan, at the lowest listing after the AH cut, or the vendor price when a vendor pays more |
| **Time** | Walking or riding between stops, the time to gather, fight, loot and skin, and respawn timers on loops |
| **Your skill** | Only nodes and mobs you can actually gather or skin, with optional level filters |

The result is a route you can trust: **gold per hour, items per hour, and the full loot breakdown**, recalculated after every scan.

### Five kinds of route
- **Mining and Herbalism:** one efficient pass through a zone that only stops at the veins and herbs worth the walk.
- **Skinning:** a loop around a dense pack of beasts, farmed while they respawn.
- **Hybrid:** two professions on one path. The route follows your primary skill and picks up the secondary's nodes or beasts along the way, adding stops of its own only where they pay just as well.
- **Combat:** mobs farmed for their **entire loot table**: cloth, trade goods, recipes, coin and gray items, plus the skin when your Skinning makes it worth the time.
- **Elite hunts and dungeon runs:** high-value targets, clearly marked as slower and more dangerous, with fights and rest included in the time.

### Show Drops: see where every copper comes from
Every route has a **Show Drops** button that opens its full breakdown:
- each item's **drop chance** per node or per kill;
- **how many you'll get per hour**;
- **how much gold per hour** it adds, and its **share of the total**.

Hover an item to see which nodes or mobs drop it, and how often.

### Target farming
Need a specific item, such as Essence of Water, a rare pattern or Thick Leather? **Pick a target item**, and the Combat routes rebuild around only the mobs that drop it, showing how many you can expect each hour.

### Honest numbers
- **Price warnings ⚠** flag routes whose value rests on prices that may not hold: only a few listings, a price far above vendor value, or more supply than the market sells in a session. Good routes are never hidden; they're marked, and the tooltip explains why.
- **Your real runs correct the estimates.** Capitalism! compares what you actually earned with what it predicted and adjusts future routes.

---

## 🧭 The route runner

Press **Start**, and the route guides you from stop to stop.

- A **GPS arrow** and a compact HUD show the next stop, the distance, and what to gather or kill there.
- **Hotspot loops for mobs:** each spawn area is marked with a circle. The runner counts the creatures you've looted ("Looted 4 of about 6 here") and moves on only once the hotspot is cleared, never because you wandered near another stop.
- **Target Enemy button:** one click targets the closest living mob on your route, using a macro rebuilt automatically for each hotspot.
- **Tracking toggle** on hybrid routes switches between Find Minerals and Find Herbs for the next stop.
- **Travel planning:** getting to the route uses your known flight paths, boats and zeppelins, and takes the quickest way across continents.
- **Terrain that learns:** Capitalism! remembers where you can actually walk, ride and swim, so routes steer around cliffs and walls.
- **Live gold per hour** counts every item you loot at its market value while you play.

---

## ⚒️ Crafting for profit

- **Every recipe, priced:** material cost, sale price after the AH cut, profit, margin and **how many sell per day**.
- **Vendor flips:** recipes whose materials a vendor sells. Buy, craft and sell on the AH, with no farming needed.
- **Recipes worth farming:** what each pattern, plan or recipe sells for, how fast it sells, and exactly where it drops or is sold.
- **Craft Queue:** queue as many crafts as you like and get **one combined shopping list** of what you need, what's in your bags and what's still missing, with the total cost and profit.
- **One-click Purchase:** opens each missing material on the Auction House with the quantity already set; you press Buy.

## 📦 Waylaid Crates and Craftsman's Writs
- **Crates in your bags:** what each still needs, how close it is to done, and the cheapest bundle to finish it, with a button to buy the missing items.
- **Every crate ranked** by cost per **Merchant's Favor**, filterable by tier.
- **Writs:** the cost of each hand-in (crafted or bought, whichever is cheaper), the average coin reward, the **net coins**, and where to turn it in.

## 📈 Profit tracking
- **Automatic ledger:** every item you craft is recorded with what it cost, and every "Auction successful" mail is matched back to it, so you see real profit, not guesses.
- **Home dashboard:** profit today, this week and lifetime, the value of your unsold and listed stock, a 14-day chart, your best earners, and gold across all your characters.
- **Manual tracker** for anything else, such as questing or your own routes. It survives /reload, logouts and disconnects.

---

## 🛠️ Quality of life

### Profession leveling planner
- The **cheapest path to 300** for every crafting profession, from your current skill.
- Each skill point uses the recipe with the lowest *expected* cost: the materials, minus what the result sells for, divided by the real chance that the craft gives a skill-up.
- Orange recipes are preferred; yellow and green ones are used where they're clearly cheaper.
- An **on-screen banner** walks you through it: get the tool, visit the trainer, learn the recipe, buy the materials, craft. A GPS arrow points to each stop.
- Send a step, or the whole path, to the Craft Queue to shop for it all at once.

### Trainers and vendors
- The right trainer for **every rank** (Apprentice to Artisan), with the skill, level and cost needed.
- **Faction filters**, with your faction listed first.
- **Navigate** to any trainer, vendor or auctioneer with one click.

### Recipe locations
- Right-click any recipe to see **who drops it** (level and drop chance), **who sells it**, which quest rewards it, or who teaches it.
- A **map pin** marks the place.

### And more
- **Item browser:** every scanned item, with its price, listings, sales per day and vendor value.
- **Tooltips:** the Capitalism! price on every item.
- **Full Scan button:** shows its live cooldown and progress.
- **Modern and Classic windows:** pick your style the first time you open the addon, and switch anytime.

---

## 📊 Your prices, never stale data

No market prices ship with the addon, so nothing is out of date. Everything is priced from **your server, right now**.

- **Full Scan** reads the whole Auction House in one request, at most once every 15 minutes.
- **Auctionator** prices are used automatically if you have it installed.
- **Sales per day** are worked out from the listings that disappear between your scans, averaged over two weeks.

The game data (spawns, drop rates, recipes, trainers and NPCs) comes from Wowhead's WoW Forever pages, as of November 2026.

---

## Install

1. Copy the **`Capitalism`** folder into `World of Warcraft\_forever_\Interface\AddOns\`. The game expects `AddOns\Capitalism\Capitalism.toc`.
2. Start the game and open the Auction House, or type `/cap`.
3. Run a **Full Scan** once to fill in every price.

Commands:
- `/cap` opens the window.
- `/cap reset` moves the window back to the center.
- `/cap setup` lets you choose the window style again.

---

## License

Copyright (c) 2026 mxvericklol. **All rights reserved.** You may download Capitalism! and use it to play, and issues and
pull requests are welcome. Redistribution, modification, or reuse of its code or data requires written permission. See
[LICENSE](LICENSE).

Some data was compiled from Wowhead and QuestieDB and remains under their owners' terms; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). World of Warcraft is a trademark of Blizzard Entertainment, Inc. This
addon is not made or endorsed by Blizzard.
