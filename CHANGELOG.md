# Changelog

## 2.4.1

- Today's Planner opens without the long freeze: it no longer loads the route data to show your saved routes.
- A Settings gear beside the "Capitalism!" name at the top of the window (Classic theme).

## 2.4.0

### New
- **Scouting** page: see who mass-produces crafts (every profession, or one) and who sells farmed drops in bulk (10 gold or more, well above the usual seller). Open a seller to see everything they post, valued at the market price.
- **Faction and Neutral Auction Houses** keep separate prices. Pick one at the top of the Economy page; an open Auction House always uses its own.
- **Find item on AH** in item right-click menus.
- **Learned recipes first**: a sort switch on the Economy crafting and vendor lists.
- Purchases waiting in your mailbox count as owned (craft queue, routes, planner).
- Recipes that need a camping station (Sewing Machine, Master Forge, ...) are planned only once you can set one up.

### Data
- No QuestieDB data ships any more: elite hunts and recipe quests were rebuilt from Wowhead.
- Recipe sources: far fewer "probably a trainer" and "various vendors"; vendors are named, with Merchant's Favor prices.

### Many improvements & fixes overall
- Clearer page sections, item stats in Economy tooltips, every item in the Database, a roomier page rail, Settings on the Home page.
- Fixed: a route that finished loading in the background could open in the wrong tab; garbled Settings text.

## 2.3.0

### Better numbers
- Prices are the average of the 5 cheapest units, so one stray cheap listing no longer drags an item's value down. The cheapest listing is still shown in the item tooltip.
- Sales per day leave out listings that were cancelled or reposted far above the market price, and are shown as "up to".
- Cooldown crafts (Mooncloth, transmutes) are suggested once per cooldown.
- Materials you know how to make are costed at their crafting price when that's at least 10% cheaper than buying them. Switch: Settings > "Make materials you can craft".
- Vendor prices are learned from every merchant you open (unlimited stock, paid in gold only, per unit), and used everywhere.
- Hover the warning mark after a price to see why it may be manipulated, with the numbers behind it: very few listed, far above what it costs to make or what a vendor pays, or far above its own usual price.
- A new check for manipulated prices: 20 or fewer listed at 3 times or more the item's usual price (its 10-day price history). The cheap ones were likely bought out and the rest relisted higher.
- A marked price is no longer swapped for the vendor price: profit lists, crafts, gathering, skinning, flips, the craft queue, your bags and the ledger keep the Auction House price and show the mark, so you decide. Flips now show the mark too.
- Routes, Best Crafts and the leveling plans leave out only a plainly manipulated price (far above the item's own usual price) and count that item at the vendor price. Few listings or a high price alone is not enough: some items are just rare and dear.

### More crafts
- Over 400 more crafts in the profit lists and Today's Picks: Enchanting (wands, oils, rods), Smelting, First Aid, and the Forever gear sets for Leatherworking, Blacksmithing and Tailoring.

### Disenchanting, cooldowns, alts
- Disenchant values for every green, blue and purple weapon and armour piece, at your prices (Classic table; shown as "about").
- **My bags** (Database > My bags, and beside the Auction House): everything you carry and its best use: disenchant, auction, vendor or keep.
- Profession cooldowns (Mooncloth, transmutes, Salt Shaker) tracked on every character, on the Home page and with `/cap cd`, with a chat line when one is ready (Settings > Cooldown alerts).
- Your other characters' bags and banks are remembered, and the item tooltip shows who holds what.
- Price history: a daily price for every material, product and gathered item for 10 days, with "cheap right now" and "dear right now" in tooltips.
- A richer item tooltip: sales per day and trend, craft cost and profit, what a pattern teaches, vendor price, disenchant value, "used in N of your recipes", alts' counts. Each part can be switched off in Settings > Item tooltips.
- WoW Forever's "Working Overtime" talent (+10% skill-up chance) is read from your character and used by the leveling plans.
- Crate Favor and writ coin values are measured from your own hand-ins and replace the estimates.

### New ways to make gold
- **Today's Planner** page: every way to make gold the addon knows (crafts, gathering and combat routes, elite hunts and dungeon runs, writs, fishing, flips, selling your bags) ranked by gold an hour, grouped as the best three routes, the best five crafts (at most what sells in a day, ten of an item and a quarter of an hour each) and the rest, plus the best mix for the time you have (30 minutes to 3 hours), each with a button that takes you there.
- **Selling assistant:** a suggested post price in the tooltip of items you carry (just under the cheapest listing, never following a stray one, never under what a vendor pays), a chat line at the Auction House when your auctions were undercut and what is worth posting, and at vendors what sells best there.
- **Flips** (Economy > Flips): AH under market (listed well under the usual price), Vendor to AH (vendor items the Auction House pays more for: a modest share of what sells, as anyone can restock them), AH to Vendor (listed under what a vendor pays), crafts from vendor materials, and limited patterns (41 patterns, plans and recipes vendors sell a few at a time that sell for much more on the Auction House).
- **Rogues:** pickpocketing is part of combat routes when you know Pick Pocket, with Junkbox and lockbox contents valued.
- **Fishing:** gold an hour for every zone's catch (`/cap fishing`), and the best zone on Today's Planner if you fish.
- **Gear suffixes:** "of the Bear" and "of the Eagle" are priced apart in tooltips and My Bags.

### Fishing leveling guide
- **Fishing, skill 1 to 300**, on the Professions page under Gathering, with the route banner and the arrow like the other gathering professions: learn it, get a pole, train at 75, 150 and 225 (the Expert book in Booty Bay, Nat Pagle's quest in Dustwallow Marsh), and where to fish at each skill.
- Leveling comes first: every catch can raise the skill wherever you fish, so the places are picked for your level and faction, with no fish getting away at your skill (a lure helps), near where you are; what the fish are worth decides between places that level you just as fast. About 1,300 catches, 4 h 45 min of fishing.

### A new look
- **Database** page: Items and Mobs, out of the Economy page, which now holds Gathering, Crafting, Flips and Recipes. Crafting and Recipes pick a profession from one menu (All by default).
- **My bags beside the Auction House** (Settings): what in your bags you should sell (on the Auction House or to a vendor), on the right of the Auction House; click an item to put it in the sell form. The "My bags" button shows or hides it.
- **Settings** in three cards: General, Auction House, and Item tooltips (a switch for each part of the tooltip: the price, sales, post price, craft cost, recipe, vendor price, disenchant value, "used in", alts' counts).
- The page rail: room for every name; Home is the way back at its top (and where `/cap` opens), Settings a button at its foot under Full Scan (or `/cap settings`).
- The Professions page shows the five gathering professions on one row (Mining, Herbalism, Skinning, Fishing, Lockpicking) and the crafting ones four to a row.
- **Modern, refreshed:** the window is see-through like Classic's (80% by default; Settings > Window background, 60% to solid, for either look), with a gold edge and a clear line between the rail and the pages. Panels, cards and buttons sit on it nearly solid with brighter edges and a faint raised bevel, buttons are edged brighter than panels, the chosen option of a choice is gold, and text has a soft shadow so it reads over whatever shows through.

### Alts
- **Alts page:** every character that has used Capitalism!, as cards like the Professions page: class and level, gold on hand, the two main professions with their skill bars, and the transmute cooldown.
- Click a character for its gold (and today's change), what its bags and bank are worth, every profession, its cooldowns, how many recipes it knows, and a snapshot of its bank and bags as they were last seen. "Forget this character" removes one you deleted or moved.
- Each card has a border in its class colour with a faint, slowly pulsing lighter shade on the border line itself, and its dark background now draws in the Classic theme too (it was white).

### Broker, controllers
- **Broker display:** Titan Panel, ChocolateBar, Bazooka and other Broker displays can show today's profit (or the live tracker), with a tooltip of your gold, the week, today's plan and cooldowns. Left-click opens the window, right-click opens Today's Planner.
- **Controller support:** with the game's gamepad mode on and a controller connected, the open window takes the pad: LB / RB change page, the D-pad moves between buttons and rows, A presses, B closes, Y opens Today's Planner. Bind "Open / close the window" to a pad button in Key Bindings to open it.

### Translations
- German, French, Spanish and Russian: every page, tooltip, button and chat message (about 870 texts). Machine-assisted: corrections from native speakers are welcome (tools/locale/<language>.txt).
- On other-language clients, zone names come from the game and the map still finds every zone, and "Target Enemy" learns each mob's name in your language the first time you see it.
- **Pick the language** in Settings (top right) or on the welcome screen: Automatic (the game's language), English, Deutsch, Français, Español or Русский. It applies after a reload, and Russian brings its own font on other clients.
- More of the window is translated: page names, column names, tiles and buttons that were still English on other-language clients.
- `/cap locale` lists texts shown in your language that have no translation yet.

### Fixes
- Database > Mobs: the kinds of mob (Beasts, Humanoids, Elites, Skinnable...) are in a "Mob type" dropdown instead of a row of buttons.
- Opening a route from Today's Planner selects and highlights that route on the Gather page (it used to open on the first one, unlit), and the route shown on the Gather page is always the highlighted one.
- A route's drops window: its note no longer runs over the last rows, and nothing behind the window shows through it.
- No more "~" in front of estimated numbers (Today's Planner, the professions' skill-up steps, costs, route notes, the Broker tooltip).
- Today's Planner: the ROUTES, CRAFTS and OTHER headings line up with the left edge of the rows under them.
- The profit tracker no longer counts equipment set changes as new loot.
- A stacked auction that sells a few at a time is booked piece by piece from its sale mail, instead of all at once.
- The scan messages no longer point to the removed "Scan Tab" button.
- Soulbound and account-bound items no longer show an Auction House price, sales or a post price in their tooltip.
- A craft whose few dozen listings are priced at over 25 times its cost is treated as a parked price, not a market price.
- A craft that hasn't sold in your scans is suggested once, not three times, and no longer ranks as a proven seller.

### Faster and smaller
- After a new scan, saved routes are re-priced instantly instead of being worked out again. They are only rebuilt when prices move enough to change which stops pay.
- The saved data is about a quarter of its old size: old route caches, the old ForeverGold data and the developer reports are dropped, and the sales history is packed (now at login too, not only at the next scan).
- Full scans read faster and smoother: as many auctions a frame as fit in a few milliseconds (a big Auction House in a handful of frames instead of 200), with no throwaway table per auction, and the prices are worked out a slice per frame at the end instead of in one long stall.
- Recipe costs are worked out once per scan and shared by every page, tooltip and list: opening the Home page went from about 1.5 MB of throwaway memory to almost none, and Best Crafts and Today's Planner take half the time.
- One read of your bags per change, shared by everything that watches them, instead of up to five.
- The Database page's Items list no longer asks the server for hundreds of item names at once (every answer is an event that every addon watching items handles, and it could freeze the game for seconds). Every priced item is listed at once with the names the addon or the game already has; the rest show as "Item #id" until their names come, asked for ten a second while the list is open.
- Today's Planner keeps its list for a quarter of an hour (or until the next scan) instead of working everything out each time it is opened or something changes around it; an old list is worked out again in the background, one part a frame, never in combat. Opening the page, picking a time, item names and price updates only redraw what is kept, and the Broker tooltip uses the same list.
- Nothing runs every frame while it has nothing to do (the route and tracker timers sleep until you start one).
- **Route data on demand:** the spawn points of every node and beast and the combat mobs (about 3 MB) moved into a second folder, `Capitalism_Routes`, loaded only the first time a route, the routes on Today's Planner, a gathering plan's map or the Mobs list needs it (about a twentieth of a second, once). Capitalism! now takes about a quarter less memory after login. Install both folders, and keep both enabled.
- The profession window no longer makes every list start over after each craft: only a newly learned recipe does.
- Old-client code (the Classic Auction House, old item, spell and menu functions) is gone: WoW Forever uses the current API everywhere.

### New
- An entry in Options > AddOns.
- Key bindings: open or close the window, and start or stop the profit tracker.
- `/cap errors` shows the error log in a box, ready to copy into a bug report. `/cap tracker` starts or stops the tracker.
- A short "what's new" note in chat after an update.
