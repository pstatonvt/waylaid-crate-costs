"""Feature tests for Waylaid Crate Costs on the fake WoW client.

Needs lupa (pip install lupa) and the wow-addon skill harness (or set WOW_HARNESS).
Run: python tests/test_waylaidcratecosts.py
Passing means the logic works against a fake API (including a fake Auctionator);
it does not prove the real client or the real Auctionator behave the same.
"""
import os
import re
import sys

from lupa import lua51

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HARNESS = os.environ.get("WOW_HARNESS", os.path.expanduser("~/.claude/skills/wow-addon/scripts/wow_harness.lua"))
TOC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "WaylaidCrateCosts.toc")
failures = []
all_errors = []

HERBS, ORE, SEALED_GREEN_APP, GENERIC = 248682, 248683, 248770, 248549

# Fake client pieces the generic harness doesn't have: Auctionator, the tooltip data
# processor, item counts with a bank, tooltip line capture, C_TooltipInfo.
FAKES = r"""
OWN = {}            -- [itemID] = { bags, bank, warband }
PRICES = {}         -- [itemID] = copper
AGES = {}           -- [itemID] = days
SUPPLY = {}         -- [itemID] = available on the latest day
SHOPPING = nil
SHIFT = false
TT_CALLBACKS = {}
NOW = 1796000000

time = function() return NOW end
IsShiftKeyDown = function() return SHIFT end
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) TT_CALLBACKS[#TT_CALLBACKS + 1] = fn end }
C_Item.GetItemCount = function(id, bank, uses, reagent, warband)
    local o = OWN[id]
    if not o then return 0 end
    return (o[1] or 0) + (bank and (o[2] or 0) or 0) + (warband and (o[3] or 0) or 0)
end
C_TooltipInfo = { GetItemByID = function(id)
    return { lines = { { leftText = "Waylaid Crate" }, { leftText = "Requires one bundle", rightText = "x" } } }
end }

function MakeAuctionator()
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(caller, id) assert(type(caller) == "string" and caller ~= ""); return PRICES[id] end,
        GetAuctionAgeByItemID = function(caller, id) return AGES[id] end,
        ConvertToSearchString = function(caller, term) return '"' .. term.searchString .. '";;;;;;;;;;;;;;' .. tostring(term.quantity) end,
        CreateShoppingList = function(caller, name, strings) SHOPPING = { name = name, strings = strings } end,
    } }, Database = { GetPriceHistory = function(self, key)
        local n = SUPPLY[tonumber(key)]
        if n then return { { available = n } } end
        return {}
    end } }
    AUCTIONATOR_SAVEDVARS = { TimeOfLastBrowseScan = NOW - 3 * 3600 }
end
MakeAuctionator()

TT_LINES = {}
local function rec(_, l, r) TT_LINES[#TT_LINES + 1] = tostring(l or "") .. (r and ("  ||  " .. tostring(r)) or "") end
GameTooltip.AddLine = function(self, l) rec(self, l) end
GameTooltip.AddDoubleLine = function(self, l, r) rec(self, l, r) end
ShoppingTooltip1 = CreateFrame("GameTooltip", "ShoppingTooltip1", UIParent)
ShoppingTooltip1.AddLine = GameTooltip.AddLine
ShoppingTooltip1.AddDoubleLine = GameTooltip.AddDoubleLine

function Hover(id, tt)
    TT_LINES = {}
    for _, fn in ipairs(TT_CALLBACKS) do fn(tt or GameTooltip, { id = id }) end
    local out = {}
    for i, l in ipairs(TT_LINES) do out[i] = (l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    return out
end
"""


def check(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        failures.append(name)


def L(t):
    return [t[i] for i in range(1, len(t) + 1)] if t is not None else []


def strip(s):
    return re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", str(s))


def session(saved="", scenario="{ player = { faction = 'Horde', level = 15 } }", setup="", login=True):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    sc = lua.execute("return " + scenario)
    lua.eval("function(h, t, s) local f = assert(loadfile(h)); f(t, s) end")(HARNESS, TOC, sc)
    lua.execute(FAKES)
    if saved:
        lua.execute(saved)
    if setup:
        lua.execute(setup)
    g = lua.globals()
    if login:
        g.Login()
    return lua, g


def done(g):
    all_errors.extend(L(g.ERRORS))


def hover(g, item, tt=None):
    return L(g.Hover(item, tt)) if tt is not None else L(g.Hover(item))


def chat(g):
    return [strip(line) for line in L(g.Chat())]


HERB_PRICES = """
PRICES[2447] = 43; PRICES[765] = 17; PRICES[2449] = 100; PRICES[2450] = 50
AGES[2447] = 0; AGES[765] = 0; AGES[2449] = 1; AGES[2450] = 0
OWN[2449] = { 4 }
"""

# 1. Costing: cheapest bundle after what you own
lua, g = session(setup=HERB_PRICES)
ev = L(g.ADDON_NS.Evaluate(HERBS))
names = [o["name"] for o in ev]
check("bundles sorted cheapest first, unpriced last",
      names == ["Silverleaf", "Briarthorn", "Earthroot", "Peacebloom", "Mageroyal"])
check("cost = (amount - owned) x price", ev[0]["cost"] == 340 and ev[2]["cost"] == 600 and ev[2]["need"] == 6)
check("missing price gives no cost", ev[4]["cost"] is None)
check("money format", strip(g.ADDON_NS.Money(12345)) == "1g 23s 45c" and strip(g.ADDON_NS.Money(0)) == "0c")
check("tooltip hook registered with the data processor", len(L(g.TT_CALLBACKS)) == 1)

lines = hover(g, HERBS)
check("tooltip header with scan age", any(l.startswith("Waylaid Crate Costs") and "scan 3 h ago" in l for l in lines))
check("tooltip names the cheapest bundle", any(l.startswith("Cheapest: 20 Silverleaf") and "3s 40c" in l for l in lines))
check("compact tooltip: cheapest + 2 others + Shift hint",
      sum(1 for l in lines if "||" in l and not l.startswith("Waylaid")) == 3 and
      any("Hold Shift for all 5 bundles" in l for l in lines))
check("partial ownership shown", any("10 Earthroot" in l and "(have 4)" in l for l in lines))
g.SHIFT = True
lines = hover(g, HERBS)
check("Shift shows all 5 bundles with unit prices",
      sum(1 for l in lines if "||" in l and not l.startswith("Waylaid")) == 5 and any("each" in l for l in lines))
check("Shift: partial ownership shown", any("10 Earthroot" in l and "(have 4)" in l for l in lines))
check("Shift: no price shown for Mageroyal", any("Mageroyal" in l and "no price" in l for l in lines))
g.SHIFT = False
check("other items get nothing", hover(g, 2447) == [])
check("only GameTooltip / ItemRefTooltip get lines", hover(g, HERBS, g.ShoppingTooltip1) == [])
done(g)

# 2. Ready bundle, stale prices, thin supply
lua, g = session(setup=HERB_PRICES + "OWN[2447] = { 15, 5 }")
lines = hover(g, HERBS)
check("owned bundle (bags + bank) is Ready", any(l.startswith("Ready: 20 Peacebloom") and "ready" in l for l in lines))
done(g)
lua, g = session(setup=HERB_PRICES + "OWN[2447] = { 15, 5 }",
                 saved="WaylaidCrateCostsDB = { countBank = false }")
lines = hover(g, HERBS)
check("bank ignored when Count my bank is off", any(l.startswith("Cheapest: 20 Peacebloom") and "(have 15)" in l for l in lines))
done(g)
lua, g = session(setup=HERB_PRICES + "AGES[765] = 5; SUPPLY[765] = 8")
lines = hover(g, HERBS)
check("old price gets an age warning", any("Silverleaf" in l and "(5d)" in l for l in lines))
check("thin supply warning", any("Silverleaf" in l and "(only 8 seen)" in l for l in lines))
done(g)
lua, g = session(setup=HERB_PRICES + "AGES[765] = nil")
lines = hover(g, HERBS)
check("price older than 21 days marked old", any("Silverleaf" in l and "(old)" in l for l in lines))
done(g)

# 3. No Auctionator / no prices
lua, g = session(setup="Auctionator = nil; AUCTIONATOR_SAVEDVARS = nil")
lines = hover(g, HERBS)
check("no Auctionator: says so, no crash", any("Auctionator isn't loaded" in l for l in lines))
done(g)
lua, g = session()
lines = hover(g, HERBS)
check("no prices yet: asks for a scan", any("run a full scan in Auctionator" in l for l in lines))
done(g)

# 4. Combat
lua, g = session(setup=HERB_PRICES)
g.EnterCombat()
check("nothing added in combat by default", hover(g, HERBS) == [])
g.LeaveCombat()
done(g)
lua, g = session(setup=HERB_PRICES, saved="WaylaidCrateCostsDB = { showInCombat = true }")
g.EnterCombat()
check("shown in combat when enabled", len(hover(g, HERBS)) > 0)
g.LeaveCombat()
done(g)

# 5. Sealed and unopened crates
lua, g = session()
lines = hover(g, SEALED_GREEN_APP)
check("sealed crate: Horde turn-in at Dokimi", any("Dokimi" in l and "The Barrens" in l for l in lines))
check("sealed crate: Favor when known", any("Worth 10 Merchant's Favor (green)" in l for l in lines))
lines = hover(g, GENERIC)
check("unopened crate: Shipping Label hint", any("Shipping Label" in l for l in lines))
done(g)
lua, g = session(scenario="{ player = { faction = 'Alliance', level = 15 } }")
check("sealed crate: Alliance turn-in at Marcy Baker", any("Marcy Baker" in l for l in hover(g, SEALED_GREEN_APP)))
done(g)
lua, g = session(setup=HERB_PRICES, saved="WaylaidCrateCostsDB = { genericHint = true }",
                 scenario="{ player = { faction = 'Horde', level = 15 } }")
lines = hover(g, GENERIC)
check("unopened crate suggestions for your rank", any("Herbs: 20 Silverleaf" in l for l in lines) and
      not any("Earthly Herbs" in l for l in lines))
done(g)

# 6. Several crates share what you own; window and shopping list
lua, g = session(setup=HERB_PRICES + "OWN[248682] = { 2 }; OWN[2447] = { 25 }; OWN[248683] = { 1 }; OWN[248770] = { 3 }")
plan = g.ADDON_NS.PlanCrates()
rows = L(plan["rows"])
check("plan: one row per crate carried", len(rows) == 3)
herb_rows = [r for r in rows if r["crateID"] == HERBS]
check("first herb crate uses the owned Peacebloom", herb_rows[0]["best"]["name"] == "Peacebloom" and herb_rows[0]["best"]["need"] == 0)
check("second herb crate doesn't reuse it", herb_rows[1]["best"]["name"] == "Silverleaf")
check("ore crate without prices counted as unpriced", plan["unpriced"] == 1 and plan["total"] == 340)
check("sealed crates and their Favor", plan["sealed"] == 3 and plan["sealedFavor"] == 30)
g.RunSlash("/wcc")
win = g.WaylaidCrateCostsWindow
check("/wcc opens the crates window", win is not None and win.IsShown(win))
shown_rows = [r for r in L(win.rows) if r.IsShown(r)]
check("window lists 3 crates", len(shown_rows) == 3)
check("window row text", strip(shown_rows[0].title.GetText(shown_rows[0].title)) == "Apprentice Herbs")
summary = strip(win.summary.GetText(win.summary))
check("window summary: total, unpriced, sealed", "To buy for 3 crates: 3s 40c" in summary and
      "without a price" in summary and "3 sealed crates" in summary and "Dokimi" in summary)
g.RunSlash("/wcc shop")
shop = g.SHOPPING
check("shopping list made (unpriced bundles included)", shop is not None and shop["name"] == "Waylaid Crates" and len(L(shop["strings"])) == 2)
check("shopping list asks for 20 Silverleaf", any("Silverleaf" in x and x.endswith("20") for x in L(shop["strings"])))
g.RunSlash("/wcc list")
check("/wcc list prints crates", any("Apprentice Herbs: 20 Silverleaf" in l for l in chat(g)))
g.RunSlash("/wcc")
check("/wcc again closes it", not win.IsShown(win))
done(g)

lua, g = session()
g.RunSlash("/wcc")
win = g.WaylaidCrateCostsWindow
check("empty window says no crates", win.empty.IsShown(win.empty) and not any(r.IsShown(r) for r in L(win.rows)))
g.RunSlash("/wcc shop")
check("shop with no crates explains", any("nothing to buy" in l for l in chat(g)))
done(g)

# 7. Status, dump, options, junk settings, reload
lua, g = session(setup=HERB_PRICES + "OWN[248682] = { 1 }")
g.RunSlash("/wcc status")
out = chat(g)
check("status reports Auctionator and prices", any("Auctionator API: yes" in l for l in out) and
      any("Peacebloom (2447): 43c" in l for l in out))
check("status reports hook and turn-in", any("Tooltip hook: TooltipDataProcessor" in l for l in out) and
      any("Dokimi" in l for l in out))
g.RunSlash("/wcc dump")
check("dump prints the crate's tooltip lines", any("Requires one bundle" in l for l in chat(g)))
db = g.WaylaidCrateCostsDB
check("dump saved for later", db.dump[HERBS] is not None and len(L(db.dump[HERBS])) == 2)
g.RunSlash("/wcc options")
opts = g.WaylaidCrateCostsOptions
check("options window opens", opts is not None and opts.IsShown(opts))
g.RunSlash("/wcc minimap")
check("minimap toggle", db.showMinimap is False and not g.WaylaidCrateCostsMinimapButton.IsShown(g.WaylaidCrateCostsMinimapButton))
saved = g.SaveVariables()
done(g)
lua, g = session(saved=saved)
check("reload keeps settings and dump", g.WaylaidCrateCostsDB.showMinimap is False and
      g.WaylaidCrateCostsDB.dump[HERBS] is not None)
done(g)

lua, g = session(saved="""WaylaidCrateCostsDB = { tooltip = "yes", alternatives = 99, staleDays = 0/0,
    minimapAngle = "x", windowPosition = { 1, 2 }, facts = { a = {}, b = "ok" }, dump = { x = 1, [5] = { 1, "line" } } }""")
db = g.WaylaidCrateCostsDB
check("junk settings repaired", db.tooltip is True and db.alternatives == 5 and db.staleDays == 2 and
      db.minimapAngle == 200 and db.windowPosition is None and db.facts["a"] is None and db.facts["b"] == "ok" and
      db.dump["x"] is None and L(db.dump[5]) == ["line"])
done(g)

# 8. Shift redraws only the crate tooltip it belongs to (1.0.1: refreshing a unit tooltip tainted it)
REFRESH = r"""
REFRESHES = 0
TT_ITEM = nil   -- what GameTooltip:GetItem() reports: an item ID, or nil for a unit
GameTooltip.RefreshData = function() REFRESHES = REFRESHES + 1 end
GameTooltip.GetItem = function() if TT_ITEM then return "x", "|Hitem:" .. TT_ITEM .. "::|h[x]|h", TT_ITEM end end
function ShowCrate(id) TT_ITEM = id; GameTooltip:Show(); Hover(id) end
"""
lua, g = session(setup=HERB_PRICES + REFRESH)
g.ShowCrate(HERBS)
g.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check("Shift over a crate redraws it", g.REFRESHES == 1)
g.TT_ITEM = None  # the same tooltip now shows a unit (a mob), without being hidden
g.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
check("Shift over a unit tooltip doesn't touch it", g.REFRESHES == 1)
g.TT_ITEM = HERBS
g.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check("forgotten after that, until a crate is hovered again", g.REFRESHES == 1)
g.ShowCrate(HERBS)
g.TT_ITEM = 2447  # now an ordinary item
g.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check("Shift over another item doesn't touch it", g.REFRESHES == 1)
g.ShowCrate(HERBS)
g.GameTooltip.Hide(g.GameTooltip)
g.GameTooltip.Show(g.GameTooltip)
g.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check("hiding the tooltip forgets the crate", g.REFRESHES == 1)
g.ShowCrate(HERBS)
g.EnterCombat()
g.Fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check("never redraws in combat", g.REFRESHES == 1)
g.LeaveCombat()
done(g)

print()
check("no Lua errors in any session", not all_errors)
for e in all_errors:
    print("  ", e)
print()
print(("ALL PASS" if not failures else f"{len(failures)} FAILED") + f" ({len(failures)} failures)")
sys.exit(1 if failures else 0)
