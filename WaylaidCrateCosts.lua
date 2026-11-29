local ADDON_NAME, ns = ...
local ADDON_TITLE = "Waylaid Crate Costs"

-- Waylaid Crate Costs: hover a Waylaid Crate and the tooltip shows the cheapest way to fill it,
-- using the auction house prices Auctionator has already scanned.
--
-- How crates work (see Data.lua): each typed crate is filled with ONE of its bundles, a single
-- material at a fixed amount. The cheapest route is the bundle that costs least to finish after
-- what you already own: max(0, amount - owned) x Auctionator's last seen minimum buyout.
--
-- Client notes (Forever, 12.x engine): nothing here needs combat. Tooltip data and item counts
-- are read through pcall and checked for secret values anyway, and by default the extra lines
-- are skipped in combat.

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\media\\"
local CRATE_ICON = "Interface\\Icons\\INV_Crate_04"

local ACCENT = { 1.00, 0.49, 0.04 }
local DANGER = { 0.85, 0.25, 0.25 }
local GOOD = { 0.32, 0.86, 0.42 }
local PANEL_BG = { 0.06, 0.06, 0.07, 0.97 }
local PANEL_BORDER = { 0, 0, 0, 1 }
local HEADER_BG = { 0.10, 0.10, 0.12, 1 }
local WIDGET_BG = { 0.13, 0.13, 0.15, 1 }
local WIDGET_BORDER = { 0.30, 0.30, 0.32, 1 }
local ROW_BG = { 0.09, 0.09, 0.10, 1 }
local TEXT_MAIN = { 0.92, 0.92, 0.92 }
local TEXT_DIM = { 0.58, 0.58, 0.62 }

local C_ACCENT, C_DIM, C_GOOD, C_WARN, C_WHITE = "|cffff7d0a", "|cff94949e", "|cff52dc6b", "|cffff9933", "|cffebebeb"

-------------------------------------------------------------------------------
-- Saved variables (WaylaidCrateCostsDB, account-wide)
-------------------------------------------------------------------------------
local DEFAULTS = {
    tooltip = true,          -- add the cost section to crate tooltips
    showInCombat = false,
    alternatives = 2,        -- other bundles listed under the cheapest one (Shift shows all)
    staleDays = 2,           -- prices older than this many days get an age warning
    supplyWarning = true,    -- "only 8 seen" when fewer were listed than you need
    sealedInfo = true,       -- turn-in line on sealed crates
    genericHint = false,     -- cheapest bundle per crate type on the unopened crate
    countBank = true,
    countWarband = true,
    showMinimap = true,
    minimapAngle = 200,
}
local BOOLEANS = { "tooltip", "showInCombat", "supplyWarning", "sealedInfo", "genericHint", "countBank",
    "countWarband", "showMinimap" }
local LIMITS = { alternatives = { 0, 5 }, staleDays = { 1, 7 } }
local DUMP_LINES, DUMP_ITEMS = 40, 10

local db

local function IsNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function SanitizePosition(p)
    if type(p) ~= "table" or type(p[1]) ~= "string" or not IsNumber(p[3]) or not IsNumber(p[4]) then
        return nil
    end
    return { p[1], type(p[2]) == "string" and p[2] or p[1], p[3], p[4] }
end

local function CleanStrings(t, maxCount)
    local out = {}
    if type(t) == "table" then
        for _, s in ipairs(t) do
            if type(s) == "string" and #out < maxCount then out[#out + 1] = s:sub(1, 200) end
        end
    end
    return out
end

local function SanitizeDB(d)
    for _, key in ipairs(BOOLEANS) do
        if type(d[key]) ~= "boolean" then d[key] = DEFAULTS[key] end
    end
    for key, r in pairs(LIMITS) do
        d[key] = IsNumber(d[key]) and math.floor(math.max(r[1], math.min(r[2], d[key])) + 0.5) or DEFAULTS[key]
    end
    d.minimapAngle = IsNumber(d.minimapAngle) and (d.minimapAngle % 360) or DEFAULTS.minimapAngle
    d.windowPosition = SanitizePosition(d.windowPosition)
    d.optionsPosition = SanitizePosition(d.optionsPosition)
    if type(d.hinted) ~= "boolean" then d.hinted = nil end
    -- What /wcc status and /wcc dump found, kept so it can be read from the WTF file afterwards.
    local facts = {}
    if type(d.facts) == "table" then
        for k, v in pairs(d.facts) do
            local t = type(v)
            if type(k) == "string" and (t == "string" or t == "boolean" or (t == "number" and IsNumber(v))) then
                facts[k] = (t == "string") and v:sub(1, 200) or v
            end
        end
    end
    d.facts = facts
    local dump, n = {}, 0
    if type(d.dump) == "table" then
        for id, lines in pairs(d.dump) do
            if type(id) == "number" and n < DUMP_ITEMS then
                dump[id] = CleanStrings(lines, DUMP_LINES)
                n = n + 1
            end
        end
    end
    d.dump = dump
end

local function LoadSaved()
    if type(WaylaidCrateCostsDB) ~= "table" then WaylaidCrateCostsDB = {} end
    db = WaylaidCrateCostsDB
    SanitizeDB(db)
end

-------------------------------------------------------------------------------
-- Chat and errors
-------------------------------------------------------------------------------
local function Print(msg)
    print(C_ACCENT .. ADDON_TITLE .. "|r: " .. msg)
end

local reportedErrors = 0
local function ReportError(err)
    if reportedErrors >= 3 then return end
    reportedErrors = reportedErrors + 1
    Print("error (please report it): " .. tostring(err))
end

local function Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then ReportError(err) end
    return ok
end

local function Fact(key, value)
    if db then db.facts[key] = value end
end

-------------------------------------------------------------------------------
-- Reading the client safely
-------------------------------------------------------------------------------
local function IsSecret(v)
    if issecretvalue then
        local ok, s = pcall(issecretvalue, v)
        if ok and s == true then return true end
    end
    if issecrettable then
        local ok, s = pcall(issecrettable, v)
        if ok and s == true then return true end
    end
    return false
end

-- t[key] as a plain value, or nil when t is secret, the read raises, or the value is secret.
local function Field(t, key)
    if type(t) ~= "table" or IsSecret(t) then return nil end
    local ok, v = pcall(function() return t[key] end)
    if not ok or IsSecret(v) then return nil end
    return v
end

local function InCombat()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, v = pcall(InCombatLockdown)
    return ok and not IsSecret(v) and v and true or false
end

local function ShiftDown()
    if type(IsShiftKeyDown) ~= "function" then return false end
    local ok, v = pcall(IsShiftKeyDown)
    return ok and not IsSecret(v) and v and true or false
end

local function Now()
    if type(time) == "function" then
        local ok, t = pcall(time)
        if ok and IsNumber(t) then return t end
    end
    return nil
end

local function PlayerFaction()
    if type(UnitFactionGroup) ~= "function" then return nil end
    local ok, f = pcall(UnitFactionGroup, "player")
    if ok and type(f) == "string" and not IsSecret(f) then return f end
    return nil
end

local function PlayerLevel()
    if type(UnitLevel) ~= "function" then return 1 end
    local ok, l = pcall(UnitLevel, "player")
    return (ok and IsNumber(l)) and l or 1
end

local function ItemName(id, fallback)
    local fn = C_Item and C_Item.GetItemNameByID
    if type(fn) == "function" then
        local ok, n = pcall(fn, id)
        if ok and type(n) == "string" and n ~= "" and not IsSecret(n) then return n end
    end
    if type(GetItemInfo) == "function" then
        local ok, n = pcall(GetItemInfo, id)
        if ok and type(n) == "string" and n ~= "" and not IsSecret(n) then return n end
    end
    return fallback or ("item " .. tostring(id))
end

local function ItemIcon(id)
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if type(fn) == "function" then
        local ok, icon = pcall(fn, id)
        if ok and icon ~= nil and not IsSecret(icon) then return icon end
    end
    return CRATE_ICON
end

local function RequestItem(id)
    local fn = C_Item and C_Item.RequestLoadItemDataByID
    if type(fn) == "function" then pcall(fn, id) end
end

local function RawCount(id, bank, warband)
    local fn = C_Item and C_Item.GetItemCount
    if type(fn) == "function" then
        -- (itemID, includeBank, includeUses, includeReagentBank, includeAccountBank); extra args are ignored on older clients
        local ok, n = pcall(fn, id, bank, false, bank, warband)
        if ok and IsNumber(n) and not IsSecret(n) then return n end
        ok, n = pcall(fn, id, bank)
        if ok and IsNumber(n) and not IsSecret(n) then return n end
    end
    if type(GetItemCount) == "function" then
        local ok, n = pcall(GetItemCount, id, bank)
        if ok and IsNumber(n) and not IsSecret(n) then return n end
    end
    return 0
end

local function Owned(id)
    return RawCount(id, db.countBank, db.countBank and db.countWarband)
end

-------------------------------------------------------------------------------
-- Auctionator prices (public API v1; callerID is just our addon name)
-------------------------------------------------------------------------------
local function AuctionatorAPI()
    local a = rawget(_G, "Auctionator")
    local api = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" then return api end
    return nil
end

local function PriceOf(id)
    local api = AuctionatorAPI()
    if not api then return nil end
    local ok, p = pcall(api.GetAuctionPriceByItemID, ADDON_NAME, id)
    if ok and IsNumber(p) and p > 0 then return p end
    return nil
end

-- Days since Auctionator last saw it on the AH; nil when never seen or older than 21 days.
local function AgeOf(id)
    local api = AuctionatorAPI()
    if not api or type(api.GetAuctionAgeByItemID) ~= "function" then return nil end
    local ok, a = pcall(api.GetAuctionAgeByItemID, ADDON_NAME, id)
    if ok and IsNumber(a) then return a end
    return nil
end

-- Most listed on the latest scan day. Not in the public API, so optional and guarded.
local function SupplyOf(id)
    local a = rawget(_G, "Auctionator")
    local dbase = type(a) == "table" and a.Database
    if type(dbase) ~= "table" or type(dbase.GetPriceHistory) ~= "function" then return nil end
    local ok, h = pcall(dbase.GetPriceHistory, dbase, tostring(id))
    if ok and type(h) == "table" and type(h[1]) == "table" and IsNumber(h[1].available) then
        return h[1].available
    end
    return nil
end

-- Seconds since Auctionator's last full scan, when it recorded one.
local function LastScanAge()
    local sv = rawget(_G, "AUCTIONATOR_SAVEDVARS")
    local t = type(sv) == "table" and sv.TimeOfLastBrowseScan
    local now = Now()
    if IsNumber(t) and t > 0 and now then return math.max(0, now - t) end
    return nil
end

-------------------------------------------------------------------------------
-- Formatting
-------------------------------------------------------------------------------
local function Money(copper)
    copper = math.floor((copper or 0) + 0.5)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = "|cffffd700" .. g .. "g|r" end
    if s > 0 then parts[#parts + 1] = "|cffc7c7cf" .. s .. "s|r" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = "|cffeda55f" .. c .. "c|r" end
    return table.concat(parts, " ")
end

local function Ago(seconds)
    if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. " h ago" end
    return math.floor(seconds / 86400) .. " d ago"
end

local function CrateLabel(crate) return crate[1] .. " " .. crate[2] end

-------------------------------------------------------------------------------
-- Costing a crate
-------------------------------------------------------------------------------
-- The bundles of one crate, cheapest to finish first. `stock` (optional) is itemID -> count
-- still available, used when several crates share what you own.
local function Evaluate(crateID, stock)
    local crate = ns.CRATES[crateID]
    if not crate then return nil end
    local list = {}
    for _, b in ipairs(crate[4]) do
        local id, qty = b[1], b[2]
        local have
        if stock then
            if stock[id] == nil then stock[id] = Owned(id) end
            have = stock[id]
        else
            have = Owned(id)
        end
        local need = math.max(0, qty - have)
        local unit = PriceOf(id)
        local cost = (need == 0) and 0 or (unit and unit * need or nil)
        list[#list + 1] = {
            id = id, qty = qty, name = ItemName(id, b[3]), have = math.min(have, qty), need = need,
            unit = unit, cost = cost, age = unit and AgeOf(id) or nil,
        }
    end
    table.sort(list, function(a, b)
        if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
        if a.cost and b.cost and a.cost ~= b.cost then return a.cost < b.cost end
        if a.need ~= b.need then return a.need < b.need end
        return a.name < b.name
    end)
    return list
end

local function AgeNote(o)
    if not o.unit or o.need == 0 then return "" end
    if o.age == nil then return " " .. C_WARN .. "(old)|r" end
    if o.age >= db.staleDays then return " " .. C_WARN .. "(" .. o.age .. "d)|r" end
    return ""
end

local function SupplyNote(o)
    if not db.supplyWarning or not o.unit or o.need == 0 then return "" end
    local s = SupplyOf(o.id)
    if s and s < o.need then return " " .. C_WARN .. "(only " .. s .. " seen)|r" end
    return ""
end

local function CostText(o)
    if o.need == 0 then return C_GOOD .. "ready|r" end
    if o.cost then return Money(o.cost) .. AgeNote(o) end
    return C_DIM .. "no price|r"
end

-- Typed crates in bags (and bank, when counted), in rank order.
local RANK_ORDER = {}
for i, r in ipairs(ns.RANKS) do RANK_ORDER[r.name] = i end

local SORTED_CRATES = {}
for id in pairs(ns.CRATES) do SORTED_CRATES[#SORTED_CRATES + 1] = id end
table.sort(SORTED_CRATES, function(a, b)
    local ca, cb = ns.CRATES[a], ns.CRATES[b]
    local ra, rb = RANK_ORDER[ca[1]] or 99, RANK_ORDER[cb[1]] or 99
    if ra ~= rb then return ra < rb end
    if ca[3] ~= cb[3] then return ca[3] < cb[3] end
    return a < b
end)

-- One row per crate you carry, with its cheapest bundle. Materials you own are shared out
-- so two crates never count the same stack twice.
local function PlanCrates()
    local rows, stock = {}, {}
    local total, unpriced = 0, 0
    for _, crateID in ipairs(SORTED_CRATES) do
        local n = Owned(crateID)
        for i = 1, math.min(n, 50) do
            local list = Evaluate(crateID, stock)
            local best = list and list[1]
            if best then
                stock[best.id] = math.max(0, (stock[best.id] or 0) - best.qty)
                if best.cost then total = total + best.cost else unpriced = unpriced + 1 end
                rows[#rows + 1] = { crateID = crateID, best = best, list = list, index = i }
            end
        end
    end
    local sealed, sealedFavor, sealedUnknown = 0, 0, 0
    for id, s in pairs(ns.SEALED) do
        local n = Owned(id)
        if n > 0 then
            sealed = sealed + n
            if s[4] then sealedFavor = sealedFavor + s[4] * n else sealedUnknown = sealedUnknown + n end
        end
    end
    return {
        rows = rows, total = total, unpriced = unpriced,
        sealed = sealed, sealedFavor = sealedFavor, sealedUnknown = sealedUnknown,
        generic = Owned(ns.GENERIC),
    }
end

local function TurnInText()
    local t = ns.TURNIN[PlayerFaction() or ""]
    if not t then return nil end
    return string.format("%s, %s (%.1f, %.1f)", t.npc, t.zone, t.x, t.y)
end

-- The rank whose crates drop at the player's level.
local function RankForLevel()
    local level, rank = PlayerLevel(), ns.RANKS[1].name
    for _, r in ipairs(ns.RANKS) do
        if level >= r.level then rank = r.name end
    end
    return rank
end

-------------------------------------------------------------------------------
-- Tooltip
-------------------------------------------------------------------------------
local hookMode = "none"
-- The tooltip that last showed a crate section, and that crate (redrawn when Shift changes).
local crateTooltip, crateTooltipItem

local function AddHeader(tt)
    tt:AddLine(" ")
    local age = AuctionatorAPI() and LastScanAge()
    tt:AddDoubleLine(ADDON_TITLE, age and ("scan " .. Ago(age)) or "",
        ACCENT[1], ACCENT[2], ACCENT[3], TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
end

local function AddCostLines(tt, crateID)
    local shift = ShiftDown()
    local list = Evaluate(crateID) or {}
    AddHeader(tt)
    local api = AuctionatorAPI()
    local priced = false
    for _, o in ipairs(list) do
        if o.cost and o.need > 0 then priced = true end
    end
    if not api then
        tt:AddLine("Auctionator isn't loaded: no prices.", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], true)
    elseif not priced and list[1] and list[1].need > 0 then
        tt:AddLine("No prices for these yet: run a full scan in Auctionator.", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], true)
    end
    local shown = shift and #list or math.min(#list, 1 + db.alternatives)
    for i = 1, shown do
        local o = list[i]
        local left = o.qty .. " " .. o.name
        if i == 1 and o.need == 0 then
            left = "Ready: " .. left
        elseif i == 1 and o.cost then
            left = "Cheapest: " .. left
        else
            left = "   " .. left
        end
        if o.have > 0 and o.need > 0 then left = left .. C_DIM .. "  (have " .. o.have .. ")|r" end
        if shift and o.unit and o.need > 0 then left = left .. "  " .. Money(o.unit) .. C_DIM .. " each|r" end
        local right = CostText(o)
        if i == 1 or shift then right = right .. SupplyNote(o) end
        local lc = (i == 1 and (o.cost or o.need == 0)) and ACCENT or TEXT_MAIN
        tt:AddDoubleLine(left, right, lc[1], lc[2], lc[3], 1, 1, 1)
    end
    if not shift and #list > shown then
        tt:AddLine("Hold Shift for all " .. #list .. " bundles", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
    end
end

local function AddGenericLines(tt)
    AddHeader(tt)
    tt:AddLine("Read a Shipping Label to find out which crate this becomes.", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], true)
    if not db.genericHint then return end
    local rank = RankForLevel()
    for _, crateID in ipairs(SORTED_CRATES) do
        local crate = ns.CRATES[crateID]
        if crate[1] == rank then
            local best = (Evaluate(crateID) or {})[1]
            if best then
                tt:AddDoubleLine("   " .. crate[2] .. ": " .. best.qty .. " " .. best.name, CostText(best),
                    TEXT_MAIN[1], TEXT_MAIN[2], TEXT_MAIN[3], 1, 1, 1)
            end
        end
    end
end

local QUALITY_WORD = { "white", "green", "blue" }

local function AddSealedLines(tt, s)
    AddHeader(tt)
    local where = TurnInText()
    tt:AddLine("Sealed: turn in to " .. (where or "the Inventory Intake at your Faction Camp") .. ".",
        TEXT_MAIN[1], TEXT_MAIN[2], TEXT_MAIN[3], true)
    if s[4] then
        tt:AddLine("Worth " .. s[4] .. " Merchant's Favor (" .. (QUALITY_WORD[s[2]] or "?") .. ").", GOOD[1], GOOD[2], GOOD[3])
    end
end

-- Adds our section for a crate item; returns true when something was added.
local function AddCrateLines(tt, id)
    if not db or not db.tooltip then return false end
    if InCombat() and not db.showInCombat then return false end
    if ns.CRATES[id] then
        AddCostLines(tt, id)
    elseif id == ns.GENERIC then
        AddGenericLines(tt)
    elseif ns.SEALED[id] and db.sealedInfo then
        AddSealedLines(tt, ns.SEALED[id])
    else
        return false
    end
    if not db.facts.tooltipSeen then Fact("tooltipSeen", id) end
    return true
end

local function IsOurTooltip(tt)
    if tt ~= GameTooltip and tt ~= ItemRefTooltip then return false end
    if tt.IsForbidden then
        local ok, f = pcall(tt.IsForbidden, tt)
        if ok and f then return false end
    end
    return true
end

local function ForgetCrateTooltip()
    crateTooltip, crateTooltipItem = nil, nil
end

local function OnItemTooltip(tt, id)
    if type(id) ~= "number" or IsSecret(id) or not IsOurTooltip(tt) then return end
    if AddCrateLines(tt, id) then
        crateTooltip, crateTooltipItem = tt, id
        if tt.IsShown and tt:IsShown() then tt:Show() end -- resize to fit the new lines
    elseif tt == crateTooltip then
        ForgetCrateTooltip()
    end
end

local function LinkItemID(link)
    if type(link) ~= "string" or IsSecret(link) then return nil end
    return tonumber(link:match("item:(%d+)"))
end

-- The item a tooltip shows right now, or nil (a unit, a spell, nothing, or a secret value).
local function TooltipItemID(tt)
    if type(tt.GetItem) ~= "function" then return nil end
    local ok, _, link = pcall(tt.GetItem, tt)
    if not ok then return nil end
    return LinkItemID(link)
end

local function HookTooltips()
    local tdp = rawget(_G, "TooltipDataProcessor")
    local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function" and itemType ~= nil then
        local ok = pcall(tdp.AddTooltipPostCall, itemType, function(tt, data)
            local okRun, err = pcall(OnItemTooltip, tt, Field(data, "id"))
            if not okRun then ReportError(err) end
        end)
        if ok then
            hookMode = "TooltipDataProcessor"
        end
    end
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tt and tt.HookScript then
            pcall(tt.HookScript, tt, "OnHide", function(self)
                if self == crateTooltip then ForgetCrateTooltip() end
            end)
        end
    end
    if hookMode ~= "none" then return end
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tt and tt.HookScript then
            pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self)
                local okRun, err = pcall(function()
                    local _, link = self:GetItem()
                    OnItemTooltip(self, LinkItemID(link))
                end)
                if not okRun then ReportError(err) end
            end)
            hookMode = "OnTooltipSetItem"
        end
    end
end

-- Shift pressed or released over a crate: redraw so the full list appears or goes away.
-- Only while the tooltip still shows that same crate, and never in combat: re-processing any
-- other tooltip (a unit, for example) from addon code taints it, and Blizzard's own reads of
-- secret values in it then fail.
local function RefreshCrateTooltip()
    local tt, id = crateTooltip, crateTooltipItem
    if not tt then return end
    if InCombat() or not tt.IsShown or not tt:IsShown() or TooltipItemID(tt) ~= id then
        ForgetCrateTooltip()
        return
    end
    if type(tt.RefreshData) == "function" then pcall(tt.RefreshData, tt) end
end

-- Every line of an item's tooltip as plain text (for /wcc dump).
local function TooltipLines(id)
    local lines = {}
    local info = C_TooltipInfo and C_TooltipInfo.GetItemByID
    if type(info) == "function" then
        local ok, data = pcall(info, id)
        local rows = ok and Field(data, "lines")
        if type(rows) == "table" then
            for _, row in ipairs(rows) do
                local l, r = Field(row, "leftText"), Field(row, "rightText")
                local text = (type(l) == "string" and l or "") .. ((type(r) == "string" and r ~= "") and ("  ||  " .. r) or "")
                if text ~= "" then lines[#lines + 1] = text end
            end
            return lines, "C_TooltipInfo"
        end
    end
    -- Fallback: a hidden tooltip we read back line by line.
    local name = "WaylaidCrateCostsScanTooltip"
    local scan = _G[name] or CreateFrame("GameTooltip", name, nil, "GameTooltipTemplate")
    scan:SetOwner(WorldFrame, "ANCHOR_NONE")
    scan:ClearLines()
    if not pcall(scan.SetItemByID, scan, id) then return lines, "none" end
    local n = (scan.NumLines and scan:NumLines()) or 0
    for i = 1, n do
        local l, r = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
        local lt = l and l:GetText()
        local rt = r and r:IsShown() and r:GetText()
        local text = (type(lt) == "string" and lt or "") .. ((type(rt) == "string" and rt ~= "") and ("  ||  " .. rt) or "")
        if text ~= "" then lines[#lines + 1] = text end
    end
    scan:Hide()
    return lines, "scan tooltip"
end

-------------------------------------------------------------------------------
-- UI helpers (the house style, shared with Healer Alert and Role Lock)
-------------------------------------------------------------------------------
local function SetTexColor(tex, c, a)
    tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
end

local function AddBackdrop(frame, bgColor, borderColor)
    local border = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    border:SetAllPoints(frame)
    SetTexColor(border, borderColor)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    SetTexColor(bg, bgColor)
    return bg, border
end

local function CreateText(parent, size, color, justify, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, flags or "")
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function ShowTooltip(owner, text)
    if not text then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function CreateFlatButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.bgTex, b.borderTex = AddBackdrop(b, WIDGET_BG, PANEL_BORDER)
    b.label = CreateText(b, 11, TEXT_MAIN, "CENTER")
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.label:SetText(text)
    b.hoverColor = ACCENT
    b.restColor = PANEL_BORDER
    b:SetScript("OnEnter", function(self)
        if self:IsEnabled() then SetTexColor(self.borderTex, self.hoverColor) end
        ShowTooltip(self, self.tooltip)
    end)
    b:SetScript("OnLeave", function(self)
        SetTexColor(self.borderTex, self.restColor)
        GameTooltip:Hide()
    end)
    b:SetScript("OnMouseDown", function(self)
        if self:IsEnabled() then self.label:SetPoint("CENTER", self, "CENTER", 1, -1) end
    end)
    b:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER", self, "CENTER", 0, 0) end)
    return b
end

local function CreateSectionHeader(parent, text, y)
    local fs = CreateText(parent, 10, ACCENT)
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, y)
    fs:SetText(string.upper(text))
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
    line:SetColorTexture(1, 1, 1, 0.08)
    return fs
end

local function CreateCheckbox(parent, label, getter, setter, tooltip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(120, 18)
    local box = CreateFrame("Frame", nil, b)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", b, "LEFT", 0, 0)
    local _, border = AddBackdrop(box, WIDGET_BG, WIDGET_BORDER)
    local mark = box:CreateTexture(nil, "ARTWORK")
    mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
    SetTexColor(mark, ACCENT)
    local text = CreateText(b, 11, TEXT_MAIN)
    text:SetPoint("LEFT", box, "RIGHT", 8, 0)
    text:SetText(label)
    b.label = text
    b:SetWidth(14 + 8 + math.ceil(text:GetStringWidth()) + 4)

    function b:Refresh() mark:SetShown(getter() and true or false) end
    b:SetScript("OnClick", function(self)
        setter(not getter())
        self:Refresh()
    end)
    b:SetScript("OnEnter", function(self)
        SetTexColor(border, ACCENT)
        ShowTooltip(self, tooltip)
    end)
    b:SetScript("OnLeave", function()
        SetTexColor(border, WIDGET_BORDER)
        GameTooltip:Hide()
    end)
    b:Refresh()
    return b
end

local function CreateSlider(parent, label, minV, maxV, step, formatter, getter, setter, tooltip)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(190, 34)
    holder:EnableMouse(true)
    holder:SetScript("OnEnter", function(self) ShowTooltip(self, tooltip) end)
    holder:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local title = CreateText(holder, 11, TEXT_DIM)
    title:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    title:SetText(label)
    local valueText = CreateText(holder, 11, TEXT_MAIN, "RIGHT")
    valueText:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, 0)

    local s = CreateFrame("Slider", nil, holder)
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(14)
    s:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
    s:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
    s:SetHitRectInsets(0, 0, -4, -4)

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetHeight(4)
    track:SetPoint("LEFT", s, "LEFT", 0, 0)
    track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    track:SetColorTexture(0.20, 0.20, 0.22, 1)

    s:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
    local thumb = s:GetThumbTexture()
    thumb:SetSize(8, 14)
    thumb:SetVertexColor(0.95, 0.95, 0.95, 1)
    thumb:SetDrawLayer("OVERLAY")

    local fill = s:CreateTexture(nil, "ARTWORK")
    fill:SetHeight(4)
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)
    fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)
    SetTexColor(fill, ACCENT)

    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end

    local function Snap(v)
        return math.floor((v - minV) / step + 0.5) * step + minV
    end

    s:SetScript("OnValueChanged", function(_, v)
        if not IsNumber(v) then return end
        v = Snap(v)
        valueText:SetText(formatter(v))
        if v ~= getter() then setter(v) end
    end)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue(math.min(maxV, math.max(minV, self:GetValue() + delta * step)))
    end)
    holder.slider = s

    function holder:Refresh()
        s:SetValue(getter())
        valueText:SetText(formatter(getter()))
    end
    holder:Refresh()
    return holder
end

-- Positions are stored as { point, relativePoint, x, y } against UIParent.
local function ApplyFramePosition(frame, key, point, x, y)
    frame:ClearAllPoints()
    local p = db[key]
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint(point, UIParent, point, x, y)
    end
end

local function SaveFramePosition(frame, key)
    local x, y = frame:GetLeft(), frame:GetTop()
    if not x or not y then return end
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    db[key] = { "TOPLEFT", "BOTTOMLEFT", x * scale, y * scale }
end

-- A dark window with a title bar that drags it; Esc closes it.
local function CreateWindow(name, w, h, positionKey, defaultX, defaultY, subtitleText)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(w, h)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    f:EnableMouse(true)
    f:Hide()
    AddBackdrop(f, PANEL_BG, PANEL_BORDER)
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    ApplyFramePosition(f, positionKey, "CENTER", defaultX, defaultY)

    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    bar:SetHeight(32)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        SaveFramePosition(f, positionKey)
        ApplyFramePosition(f, positionKey, "CENTER", defaultX, defaultY)
    end)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints(bar)
    SetTexColor(barBg, HEADER_BG)
    local line = bar:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    SetTexColor(line, ACCENT, 0.8)

    local logo = bar:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(MEDIA .. "icon")
    logo:SetSize(20, 20)
    logo:SetPoint("LEFT", bar, "LEFT", 8, 0)
    local title = CreateText(bar, 14, ACCENT)
    title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
    title:SetText(ADDON_TITLE)
    if subtitleText then
        local sub = CreateText(bar, 11, TEXT_DIM)
        sub:SetPoint("LEFT", title, "RIGHT", 6, -1)
        sub:SetText(subtitleText)
    end

    local close = CreateFlatButton(bar, "X", 20, 20)
    close:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
    close.hoverColor = DANGER
    close:SetScript("OnClick", function() f:Hide() end)
    f.closeButton = close
    return f
end

local function GetVersion()
    local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not fn then return nil end
    local ok, v = pcall(fn, ADDON_NAME, "Version")
    return ok and type(v) == "string" and v or nil
end

-------------------------------------------------------------------------------
-- Shopping list (Auctionator)
-------------------------------------------------------------------------------
local SHOPPING_LIST_NAME = "Waylaid Crates"

local function ShoppingNeeds(plan)
    local needs, order = {}, {}
    for _, row in ipairs(plan.rows) do
        local b = row.best
        if b.need > 0 then
            if not needs[b.id] then
                needs[b.id] = { id = b.id, name = b.name, need = 0 }
                order[#order + 1] = needs[b.id]
            end
            needs[b.id].need = needs[b.id].need + b.need
        end
    end
    return order
end

local function MakeShoppingList()
    local api = AuctionatorAPI()
    if not api or type(api.CreateShoppingList) ~= "function" or type(api.ConvertToSearchString) ~= "function" then
        Print("making a shopping list needs Auctionator.")
        return false
    end
    local plan = PlanCrates()
    if #plan.rows == 0 then
        Print("no Waylaid Crates in your bags, so nothing to buy.")
        return false
    end
    local needs = ShoppingNeeds(plan)
    if #needs == 0 then
        Print("you already have a full bundle for every crate. Nothing to buy.")
        return false
    end
    local strings, parts = {}, {}
    for _, n in ipairs(needs) do
        local ok, s = pcall(api.ConvertToSearchString, ADDON_NAME, { searchString = n.name, isExact = true, quantity = n.need })
        if ok and type(s) == "string" then
            strings[#strings + 1] = s
            parts[#parts + 1] = n.need .. " " .. n.name
        end
    end
    local ok, err = pcall(api.CreateShoppingList, ADDON_NAME, SHOPPING_LIST_NAME, strings)
    if not ok then
        Print("Auctionator refused the shopping list: " .. tostring(err))
        return false
    end
    Print("made the Auctionator shopping list \"" .. SHOPPING_LIST_NAME .. "\": " .. table.concat(parts, ", ") ..
        ". At the auction house, open Auctionator's Shopping tab.")
    return true
end

-------------------------------------------------------------------------------
-- Crates window
-------------------------------------------------------------------------------
local MAX_ROWS = 10
local ROW_H = 36
local crateWindow, options
local RefreshOptions, UpdateMinimapButton, OpenOptions

local function SummaryLines(plan)
    local lines = {}
    if #plan.rows > 0 then
        local text = "To buy for " .. #plan.rows .. (#plan.rows == 1 and " crate: " or " crates: ") .. Money(plan.total)
        if plan.unpriced > 0 then text = text .. C_DIM .. "  (+" .. plan.unpriced .. " without a price)|r" end
        lines[#lines + 1] = text
    end
    if plan.sealed > 0 then
        local text = C_GOOD .. plan.sealed .. " sealed " .. (plan.sealed == 1 and "crate" or "crates") .. "|r ready"
        if plan.sealedFavor > 0 then
            text = text .. ": " .. plan.sealedFavor .. (plan.sealedUnknown > 0 and "+" or "") .. " Favor"
        end
        local where = TurnInText()
        if where then text = text .. C_DIM .. " at " .. where .. "|r" end
        lines[#lines + 1] = text
    end
    if plan.generic > 0 then
        lines[#lines + 1] = C_DIM .. plan.generic .. " unopened Waylaid " .. (plan.generic == 1 and "Crate" or "Crates") ..
            ": read a Shipping Label to find out the type.|r"
    end
    return lines
end

local function CreateCrateWindow()
    local version = GetVersion()
    local f = CreateWindow("WaylaidCrateCostsWindow", 440, 200, "windowPosition", -260, 60,
        "Crates" .. (version and ("   v" .. version) or ""))

    f.empty = CreateText(f, 12, TEXT_DIM, "CENTER")
    f.empty:SetPoint("TOP", f, "TOP", 0, -58)
    f.empty:SetWidth(400)
    f.empty:SetText("No Waylaid Crates in your bags.\n\nHover a crate any time to see its cheapest bundle.")

    f.rows = {}
    for i = 1, MAX_ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(ROW_H - 2)
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -42 - (i - 1) * ROW_H)
        r:SetPoint("RIGHT", f, "RIGHT", -12, 0)
        local _, border = AddBackdrop(r, ROW_BG, PANEL_BORDER)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(26, 26)
        r.icon:SetPoint("LEFT", r, "LEFT", 5, 0)
        r.title = CreateText(r, 12, TEXT_MAIN)
        r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
        r.sub = CreateText(r, 10, TEXT_DIM)
        r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 0)
        r.cost = CreateText(r, 12, TEXT_MAIN, "RIGHT")
        r.cost:SetPoint("RIGHT", r, "RIGHT", -8, 0)
        r:SetScript("OnEnter", function(self)
            SetTexColor(border, ACCENT)
            if self.crateID then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                if not pcall(GameTooltip.SetItemByID, GameTooltip, self.crateID) then GameTooltip:Hide() end
            end
        end)
        r:SetScript("OnLeave", function()
            SetTexColor(border, PANEL_BORDER)
            GameTooltip:Hide()
        end)
        r:Hide()
        f.rows[i] = r
    end

    f.more = CreateText(f, 10, TEXT_DIM)
    f.summary = CreateText(f, 11, TEXT_MAIN)
    f.summary:SetWidth(410)
    f.summary:SetSpacing(3)

    local shop = CreateFlatButton(f, "Shopping list", 110, 22)
    shop:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
    shop.tooltip = "Make an Auctionator shopping list called \"" .. SHOPPING_LIST_NAME ..
        "\" with the cheapest bundle for each crate, minus what you already have.\nIt replaces the list from last time."
    shop:SetScript("OnClick", function() Safe(MakeShoppingList) end)
    f.shopButton = shop
    local refresh = CreateFlatButton(f, "Refresh", 80, 22)
    refresh:SetPoint("LEFT", shop, "RIGHT", 8, 0)
    refresh.tooltip = "Recount your crates and materials and reread the prices."
    refresh:SetScript("OnClick", function() f:Refresh() end)
    local opts = CreateFlatButton(f, "Options", 80, 22)
    opts:SetPoint("LEFT", refresh, "RIGHT", 8, 0)
    opts.tooltip = "Tooltip, counting and minimap options."
    opts:SetScript("OnClick", function() OpenOptions() end)
    f.scan = CreateText(f, 10, TEXT_DIM, "RIGHT")
    f.scan:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 18)

    function f:Refresh()
        local plan = PlanCrates()
        local shown = math.min(#plan.rows, MAX_ROWS)
        for i = 1, MAX_ROWS do
            local r, row = self.rows[i], plan.rows[i]
            if i <= shown then
                local crate, b = ns.CRATES[row.crateID], row.best
                RequestItem(row.crateID)
                r.crateID = row.crateID
                r.icon:SetTexture(ItemIcon(row.crateID))
                r.title:SetText(CrateLabel(crate))
                local sub = b.qty .. " " .. b.name
                if b.need > 0 and b.have > 0 then sub = sub .. "  (need " .. b.need .. ")" end
                r.sub:SetText(sub)
                r.cost:SetText(CostText(b) .. SupplyNote(b))
                r:Show()
            else
                r.crateID = nil
                r:Hide()
            end
        end
        local y = -42 - shown * ROW_H
        self.empty:SetShown(shown == 0)
        if shown == 0 then y = y - 70 end
        self.more:ClearAllPoints()
        if #plan.rows > shown then
            self.more:SetPoint("TOPLEFT", self, "TOPLEFT", 14, y - 2)
            self.more:SetText("+" .. (#plan.rows - shown) .. " more crates (counted in the total)")
            self.more:Show()
            y = y - 16
        else
            self.more:Hide()
        end
        local lines = SummaryLines(plan)
        self.summary:ClearAllPoints()
        self.summary:SetPoint("TOPLEFT", self, "TOPLEFT", 14, y - 8)
        self.summary:SetText(table.concat(lines, "\n"))
        local summaryH = #lines > 0 and (#lines * 16 + 8) or 0
        self:SetHeight(-y + summaryH + 52)
        local api = AuctionatorAPI()
        local age = api and LastScanAge()
        self.scan:SetText(not api and "Auctionator not loaded" or (age and ("scan " .. Ago(age)) or ""))
        self.shopButton:SetEnabled(api ~= nil and #plan.rows > 0)
        self.shopButton.label:SetTextColor(unpack(self.shopButton:IsEnabled() and TEXT_MAIN or TEXT_DIM))
    end
    f:SetScript("OnShow", function(self) Safe(self.Refresh, self) end)
    return f
end

local function ToggleWindow()
    if not crateWindow then crateWindow = CreateCrateWindow() end
    crateWindow:SetShown(not crateWindow:IsShown())
end

local function RefreshWindow()
    if crateWindow and crateWindow:IsShown() then Safe(crateWindow.Refresh, crateWindow) end
end

-------------------------------------------------------------------------------
-- Options window and Settings page
-------------------------------------------------------------------------------
local function CreateOptions()
    local version = GetVersion()
    local f = CreateWindow("WaylaidCrateCostsOptions", 440, 384, "optionsPosition", 240, 60,
        "Options" .. (version and ("   v" .. version) or ""))
    local controls = {}
    local function Track(c) controls[#controls + 1] = c; return c end
    local function DbCheck(label, key, x, y, tooltip, after)
        local cb = CreateCheckbox(f, label, function() return db[key] end, function(v)
            db[key] = v
            if after then after() end
            RefreshOptions()
            RefreshWindow()
        end, tooltip)
        cb:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        return Track(cb)
    end

    CreateSectionHeader(f, "Tooltip", -46)
    DbCheck("Show costs on crate tooltips", "tooltip", 16, -64,
        "Add the cheapest bundle and its cost when you hover a Waylaid Crate.")
    DbCheck("Show in combat", "showInCombat", 240, -64,
        "Off: the extra lines are left out while you're in combat.")
    DbCheck("Warn when supply is thin", "supplyWarning", 16, -86,
        "Auctionator's price is the cheapest single listing. When its last scan saw fewer than you need,\nthe cost gets \"(only 8 seen)\": buying them all may cost more.")
    DbCheck("Turn-in on sealed crates", "sealedInfo", 240, -86,
        "On a sealed crate, say where to turn it in and how much Favor it's worth (where known).")
    DbCheck("Suggestions on unopened crates", "genericHint", 16, -108,
        "On an unopened Waylaid Crate, list the cheapest bundle for each crate type of your level.")
    local alt = CreateSlider(f, "Other bundles shown", 0, 5, 1, function(v) return tostring(v) end,
        function() return db.alternatives end, function(v) db.alternatives = v end,
        "How many bundles to list under the cheapest one.\nHold Shift on a crate to see them all, with unit prices.")
    alt:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -136)
    Track(alt)
    local stale = CreateSlider(f, "Price counts as old after", 1, 7, 1,
        function(v) return v .. (v == 1 and " day" or " days") end,
        function() return db.staleDays end, function(v) db.staleDays = v; RefreshWindow() end,
        "Costs based on a price Auctionator last saw this many days ago or more get an orange age, like (3d).")
    stale:SetPoint("TOPLEFT", f, "TOPLEFT", 234, -136)
    Track(stale)

    CreateSectionHeader(f, "What you already have", -190)
    DbCheck("Count my bank", "countBank", 16, -208,
        "Subtract materials in your bank as well as your bags.")
    DbCheck("Count the warband bank", "countWarband", 240, -208,
        "Also subtract materials in the account-wide bank, when this client has one.\nOnly used with \"Count my bank\".")
    local note = CreateText(f, 10, TEXT_DIM)
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -232)
    note:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    note:SetText("Materials in your mailbox or on other characters aren't counted.")

    CreateSectionHeader(f, "General", -258)
    DbCheck("Minimap button", "showMinimap", 16, -276,
        "Show the Waylaid Crate Costs button on the minimap.\nYou can also type /wcc minimap.",
        function() UpdateMinimapButton() end)

    local win = CreateFlatButton(f, "Crates window", 110, 22)
    win:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -306)
    win.tooltip = "Every crate in your bags with its cheapest bundle and the total (/wcc)."
    win:SetScript("OnClick", function()
        if not crateWindow then crateWindow = CreateCrateWindow() end
        crateWindow:Show()
    end)
    local status = CreateFlatButton(f, "Status", 80, 22)
    status:SetPoint("LEFT", win, "RIGHT", 8, 0)
    status.tooltip = "Print what the addon can see on this client, in chat (/wcc status)."
    status:SetScript("OnClick", function() SlashCmdList.WAYLAIDCRATECOSTS("status") end)
    local reset = CreateFlatButton(f, "Reset positions", 110, 22)
    reset:SetPoint("LEFT", status, "RIGHT", 8, 0)
    reset.tooltip = "Put both windows back in their starting places."
    reset:SetScript("OnClick", function() SlashCmdList.WAYLAIDCRATECOSTS("reset") end)

    f.footer = CreateText(f, 10, TEXT_DIM)
    f.footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 12)
    f.footer:SetText("/wcc help for commands   ·   prices come from Auctionator's scans")

    function f:Refresh()
        for _, c in ipairs(controls) do c:Refresh() end
    end
    f:SetScript("OnShow", function(self) self:Refresh() end)
    return f
end

RefreshOptions = function()
    if options and options:IsShown() then options:Refresh() end
end

local function ToggleOptions()
    if not options then options = CreateOptions() end
    options:SetShown(not options:IsShown())
end

OpenOptions = function()
    if not options then options = CreateOptions() end
    options:Show()
end

local function RegisterSettingsPage()
    local panel = CreateFrame("Frame")
    panel.name = ADDON_TITLE
    local title = CreateText(panel, 16, ACCENT)
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText(ADDON_TITLE)
    local desc = CreateText(panel, 12, TEXT_MAIN)
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    desc:SetText("Hover a Waylaid Crate to see the cheapest bundle to fill it,\n" ..
        "using the auction house prices Auctionator has scanned, minus what you already have.\n\n" ..
        "All settings are in the Waylaid Crate Costs window. You can also type /wcc.")
    local function CloseSettings()
        if not InCombat() and HideUIPanel then
            if SettingsPanel and SettingsPanel:IsShown() then
                pcall(HideUIPanel, SettingsPanel)
            elseif InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
                pcall(HideUIPanel, InterfaceOptionsFrame)
            end
        end
    end
    local open = CreateFlatButton(panel, "Open Options", 120, 24)
    open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
    open:SetScript("OnClick", function() CloseSettings(); OpenOptions() end)
    local win = CreateFlatButton(panel, "Crates window", 120, 24)
    win:SetPoint("LEFT", open, "RIGHT", 8, 0)
    win:SetScript("OnClick", function()
        CloseSettings()
        if not crateWindow then crateWindow = CreateCrateWindow() end
        crateWindow:Show()
    end)
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, ADDON_TITLE))
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

-------------------------------------------------------------------------------
-- Minimap button (Keyring and other collectors pick up *MinimapButton with .icon)
-------------------------------------------------------------------------------
local minimapButton

local function PositionMinimapButton()
    local angle = math.rad(db.minimapAngle)
    local radius = (Minimap:GetWidth() or 140) / 2 + 10
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function CreateMinimapButton()
    if not Minimap or minimapButton then return end
    local b = CreateFrame("Button", "WaylaidCrateCostsMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MEDIA .. "icon")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -6)
    b.icon = icon -- button collectors (Keyring, MBB...) read .icon
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)

    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then ToggleOptions() else ToggleWindow() end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            if mx and cx then
                db.minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
                PositionMinimapButton()
            end
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ADDON_TITLE, ACCENT[1], ACCENT[2], ACCENT[3])
        local ok, plan = pcall(PlanCrates)
        if ok then
            local lines = SummaryLines(plan)
            if #lines == 0 then lines[1] = C_DIM .. "No Waylaid Crates in your bags.|r" end
            for _, l in ipairs(lines) do GameTooltip:AddLine(l, 1, 1, 1, true) end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: crates window", 1, 1, 1)
        GameTooltip:AddLine("Right-click: options", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this button", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    minimapButton = b
end

UpdateMinimapButton = function()
    if not minimapButton then return end
    if db.showMinimap then
        PositionMinimapButton()
        minimapButton:Show()
    else
        minimapButton:Hide()
    end
end

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------
local initialized = false

local function Mark(v)
    if v == true then return C_GOOD .. "yes|r" end
    if v == false then return "|cffdf4040no|r" end
    return C_DIM .. tostring(v) .. "|r"
end

local SAMPLE_ITEMS = { { 2447, "Peacebloom" }, { 2840, "Copper Bar" } }

local function PrintStatus()
    local build = GetBuildInfo and select(1, GetBuildInfo()) or "?"
    Print("status (client " .. tostring(build) .. ", addon " .. tostring(GetVersion() or "?") .. ")")
    local api = AuctionatorAPI()
    Fact("auctionator", api ~= nil)
    print("  Auctionator API: " .. Mark(api ~= nil) ..
        (api and ("   shopping lists: " .. Mark(type(api.CreateShoppingList) == "function")) or ""))
    for _, s in ipairs(SAMPLE_ITEMS) do
        local p, a = PriceOf(s[1]), AgeOf(s[1])
        local supply = SupplyOf(s[1])
        local text = p and (Money(p) .. "   age: " .. (a and (a .. " d") or "over 21 d") ..
            (supply and ("   seen: " .. supply) or "")) or "no price"
        print("  " .. s[2] .. " (" .. s[1] .. "): " .. text)
        Fact("price" .. s[1], p and (tostring(p) .. " age " .. tostring(a)) or "none")
    end
    local age = LastScanAge()
    print("  Last full scan: " .. (age and Ago(age) or C_DIM .. "not recorded|r"))
    print("  Tooltip hook: " .. Mark(hookMode) .. "   crate tooltip seen: " .. Mark(db.facts.tooltipSeen or "not yet"))
    Fact("hook", hookMode)
    local bags, bank = RawCount(2447, false, false), RawCount(2447, true, false)
    local warband = RawCount(2447, true, true)
    print("  Peacebloom count: bags " .. bags .. ", with bank " .. bank .. ", with warband bank " .. warband ..
        C_DIM .. "   (check: does the bank number stay right away from the bank?)|r")
    Fact("count2447", bags .. "/" .. bank .. "/" .. warband)
    local hasInfo = C_TooltipInfo and type(C_TooltipInfo.GetItemByID) == "function"
    print("  C_TooltipInfo: " .. Mark(hasInfo and true or false) .. "   secret-value checks: " ..
        Mark(type(issecretvalue) == "function") .. "   in combat: " .. Mark(InCombat()))
    Fact("tooltipInfo", hasInfo and true or false)
    local faction = PlayerFaction()
    print("  Faction: " .. tostring(faction) .. "   turn-in: " .. tostring(TurnInText() or "unknown"))
    local plan = PlanCrates()
    print("  Carrying: " .. #plan.rows .. " typed, " .. plan.sealed .. " sealed, " .. plan.generic .. " unopened crates")
end

local function FirstCrateInBags()
    for _, id in ipairs(SORTED_CRATES) do
        if Owned(id) > 0 then return id end
    end
    if Owned(ns.GENERIC) > 0 then return ns.GENERIC end
    for id in pairs(ns.SEALED) do
        if Owned(id) > 0 then return id end
    end
    return nil
end

local function Dump(arg)
    local id = tonumber(arg) or FirstCrateInBags()
    if not id then
        Print("no crate in your bags. Type /wcc dump <itemID>, for example /wcc dump " .. ns.GENERIC .. ".")
        return
    end
    RequestItem(id)
    local lines, source = TooltipLines(id)
    Print("tooltip of item " .. id .. " (" .. source .. "), " .. #lines .. " lines:")
    if #lines == 0 then print("  nothing yet: the game may still be loading the item. Try again in a moment.") end
    local saved = {}
    for i, l in ipairs(lines) do
        print("  " .. i .. ". " .. l)
        if i <= DUMP_LINES then saved[#saved + 1] = l:sub(1, 200) end
    end
    local spellFn = C_Item and C_Item.GetItemSpell
    if type(spellFn) == "function" then
        local ok, name, spellID = pcall(spellFn, id)
        if ok and name and not IsSecret(name) then
            print("  Use spell: " .. tostring(name) .. " (" .. tostring(spellID) .. ")")
            saved[#saved + 1] = "Use spell: " .. tostring(name) .. " (" .. tostring(spellID) .. ")"
        end
    end
    if #saved > 0 then
        local n = 0
        for k in pairs(db.dump) do if k ~= id then n = n + 1 end end
        if n >= DUMP_ITEMS then db.dump = {} end
        db.dump[id] = saved
        print(C_DIM .. "  Saved for the developer in WaylaidCrateCostsDB (written at /reload or logout).|r")
    end
end

local function PrintList()
    local plan = PlanCrates()
    if #plan.rows == 0 and plan.sealed == 0 and plan.generic == 0 then
        Print("no Waylaid Crates in your bags.")
        return
    end
    Print("crates in your bags:")
    for _, row in ipairs(plan.rows) do
        local b = row.best
        print("  " .. CrateLabel(ns.CRATES[row.crateID]) .. ": " .. b.qty .. " " .. b.name ..
            (b.need > 0 and b.have > 0 and (" (need " .. b.need .. ")") or "") .. "  " .. CostText(b))
    end
    for _, l in ipairs(SummaryLines(plan)) do print("  " .. l) end
end

local function PrintHelp()
    Print("commands:")
    print("  /wcc - open or close the crates window")
    print("  /wcc options - open the options window")
    print("  /wcc list - print the cheapest bundle for each crate in your bags")
    print("  /wcc shop - make an Auctionator shopping list for those bundles")
    print("  /wcc status - what the addon can see on this client")
    print("  /wcc dump [itemID] - print every tooltip line of a crate (for the developer)")
    print("  /wcc minimap - show or hide the minimap button")
    print("  /wcc reset - reset window positions")
    print("  Hover a crate and hold Shift to see every bundle with unit prices.")
end

SLASH_WAYLAIDCRATECOSTS1 = "/wcc"
SLASH_WAYLAIDCRATECOSTS2 = "/waylaidcratecosts"
SlashCmdList.WAYLAIDCRATECOSTS = function(msg)
    if not initialized then
        Print("still loading, try again in a moment.")
        return
    end
    local line = string.lower((msg or ""):match("^%s*(.-)%s*$"))
    local cmd, arg = line:match("^(%S*)%s*(.-)$")
    if cmd == "" then
        ToggleWindow()
    elseif cmd == "options" or cmd == "config" or cmd == "settings" then
        OpenOptions()
    elseif cmd == "list" then
        PrintList()
    elseif cmd == "shop" then
        MakeShoppingList()
    elseif cmd == "status" then
        PrintStatus()
    elseif cmd == "dump" then
        Dump(arg)
    elseif cmd == "minimap" then
        db.showMinimap = not db.showMinimap
        UpdateMinimapButton()
        RefreshOptions()
        Print(db.showMinimap and "minimap button shown." or "minimap button hidden. Type /wcc minimap to bring it back.")
    elseif cmd == "reset" then
        db.windowPosition, db.optionsPosition = nil, nil
        if crateWindow then ApplyFramePosition(crateWindow, "windowPosition", "CENTER", -260, 60) end
        if options then ApplyFramePosition(options, "optionsPosition", "CENTER", 240, 60) end
        Print("window positions reset.")
    else
        PrintHelp()
    end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local refreshPending = false

local function TryRegister(event)
    return (pcall(eventFrame.RegisterEvent, eventFrame, event))
end

local function Initialize()
    LoadSaved()
    HookTooltips()
    for _, e in ipairs({ "BAG_UPDATE_DELAYED", "MODIFIER_STATE_CHANGED", "PLAYER_ENTERING_WORLD",
        "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "AUCTION_HOUSE_CLOSED" }) do
        TryRegister(e)
    end
    Safe(RegisterSettingsPage)
    Safe(CreateMinimapButton)
    Safe(UpdateMinimapButton)
    initialized = true
end

local function QueueWindowRefresh()
    if refreshPending or not (crateWindow and crateWindow:IsShown()) then return end
    refreshPending = true
    C_Timer.After(0.3, function()
        refreshPending = false
        RefreshWindow()
    end)
end

local handlers = {
    BAG_UPDATE_DELAYED = QueueWindowRefresh,
    BANKFRAME_OPENED = QueueWindowRefresh,
    BANKFRAME_CLOSED = QueueWindowRefresh,
    AUCTION_HOUSE_CLOSED = QueueWindowRefresh, -- a scan just finished: new prices
    MODIFIER_STATE_CHANGED = function(key)
        if type(key) == "string" and not IsSecret(key) and key:find("SHIFT") then RefreshCrateTooltip() end
    end,
    PLAYER_ENTERING_WORLD = function()
        if not db.hinted then
            db.hinted = true
            C_Timer.After(5, function()
                Print("ready. Hover a Waylaid Crate to see its cheapest bundle; /wcc opens the crates window.")
            end)
        end
    end,
}

eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        local ok, err = pcall(Initialize)
        if not ok then Print("failed to load: " .. tostring(err)) end
        return
    end
    if not initialized then return end
    local handler = handlers[event]
    if handler then Safe(handler, ...) end
end)

-- For the feature tests (not used by the addon itself).
ns.Evaluate, ns.PlanCrates, ns.Money, ns.AddCrateLines = Evaluate, PlanCrates, Money, AddCrateLines
