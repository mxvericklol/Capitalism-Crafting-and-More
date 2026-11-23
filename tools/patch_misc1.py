"""One-off patch: tooltip setting, Crates tab renamed to Favor."""
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def edit(path, pairs):
    p = os.path.join(ROOT, path)
    s = open(p, encoding="utf8").read()
    for a, b in pairs:
        assert a in s, (path, a)
        s = s.replace(a, b, 1)
    open(p, "w", encoding="utf8", newline="\n").write(s)


edit("Capitalism/Capitalism.toc", [("Queue.lua\n", "Queue.lua\nTooltip.lua\n")])
edit("Capitalism/Core.lua", [("    lockPos = false,          -- lock the window position\n",
                              "    lockPos = false,          -- lock the window position\n    tooltipPrice = true,      -- show the Auction House price in item tooltips\n")])
edit("Capitalism/Settings.lua", [('''    { key = "lockPos",     label = "Lock the window position",''', '''    { key = "tooltipPrice", label = "Show the Auction House price in item tooltips",
      desc = "Adds a \\"Capitalism! - price\\" line to item tooltips, from your scan, Auctionator or the snapshot.",
      default = true },
    { key = "lockPos",     label = "Lock the window position",''')])
edit("Capitalism/UI.lua", [('{ name = "Crates", subs', '{ name = "Favor", subs')])
print("ok")
