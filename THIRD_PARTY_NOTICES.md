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

## QuestieDB / Questie

Parts of these files were derived from the QuestieDB addon's database (which was imported from
[Questie](https://github.com/Questie/Questie)), read from a local install by `tools/qdb.py`:

| File | What came from QuestieDB |
|---|---|
| `Capitalism/Data_Elites.lua` | elite spawn points and patrol paths, dungeon entrances |
| `Capitalism/Data_Quests.lua` | quest names, levels, prerequisites and starters |
| `Capitalism/Data_Sources.lua` | quest sources of some recipes |
| `Capitalism/Data_Vendors.lua` | the vendor seed list |

QuestieDB and Questie content is subject to their own licensing (GPLv3 for some parts; see their LICENSE files). Capitalism!
does not require QuestieDB, and it does not include QuestieDB's code. These data parts are planned to be replaced with data
compiled from other sources.

## Blizzard Entertainment

World of Warcraft, Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment,
Inc. Game data (item, NPC, spell and zone names and IDs, icons referenced by path) belongs to Blizzard Entertainment.
Capitalism! is not made, endorsed or supported by Blizzard Entertainment.
