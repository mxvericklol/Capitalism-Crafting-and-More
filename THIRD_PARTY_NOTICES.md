# Third-party material

Capitalism! is proprietary (see [LICENSE](LICENSE)), but some of the facts in its data files were compiled from the sources
below. That material is **not** covered by the Capitalism! license: it belongs to its owners and stays under their terms.
The copyright holder of Capitalism! claims rights only in its own selection, arrangement and processing of it, and in the
code and tools that use it.

## Wowhead

Most of the data files (`Capitalism/Data_*.lua`) were compiled from public pages of [Wowhead](https://www.wowhead.com/forever)
for WoW: Forever: item drop chances, NPC and node spawn locations, recipes and their sources, vendors, trainers, flight
points and transport, crates and writs. The scripts in `tools/` that fetch or read those pages are tools for building the
data, not copies of Wowhead content. Wowhead content is subject to Wowhead's own terms of use.
The same goes for the route data shipped beside the addon in `Capitalism_Routes` (`Data_Farm.lua`, `Data_Combat.lua`, `Data_Spawns.lua`).

## QuestieDB / Questie (optional, while you play only)

No data from QuestieDB or Questie ships with Capitalism!. When the QuestieDB addon is installed and enabled, Capitalism! can
ask it, through QuestieDB's own functions while the game runs, where an NPC stands and what a vendor sells, to fill in NPCs
its own data has no position for. Nothing from QuestieDB is copied into Capitalism!'s files or included in its downloads, and
Capitalism! works fully without it.

Versions up to 2.3.0 shipped two data files (`Data_Elites.lua`, `Data_Quests.lua`) with facts derived from QuestieDB. Both
have since been rebuilt from Wowhead's pages and from the game itself (see the sections above and below).

## The game itself

Where each dungeon's door is comes from the game while you play: the dungeon entrance pins of the world map, or the spot you
stood on before you first went in. Capitalism! ships only which zone each door is in.

## Blizzard Entertainment

World of Warcraft, Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment,
Inc. Game data (item, NPC, spell and zone names and IDs, icons referenced by path) belongs to Blizzard Entertainment.
Capitalism! is not made, endorsed or supported by Blizzard Entertainment.
