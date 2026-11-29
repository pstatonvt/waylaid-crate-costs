local _, ns = ...

-- Waylaid Crates (Merchant's Favor) on the Forever client, game version 1.60.1.
-- Each typed crate is filled with ONE of its bundles: a single material at a fixed amount.
-- Item IDs and amounts come from the client tables (also listed by Forever Leveling Guide,
-- checked 2026-11-29). New ranks or crates are a one-line addition here.

-- Rank order and the level from which each rank is the usual drop (Apprentice crates drop
-- from mobs about 10-20, Journeyman 13-28, Expert 30-40, Artisan from the mid 40s).
ns.RANKS = {
    { name = "Apprentice", level = 10 },
    { name = "Journeyman", level = 20 },
    { name = "Expert", level = 30 },
    { name = "Artisan", level = 45 },
}

-- [crate item ID] = { rank, kind, group (1 = gathering, 2 = crafting), { { item ID, amount, English name }, ... } }
ns.CRATES = {
    [248682] = { "Apprentice", "Herbs", 1, { { 2447, 20, "Peacebloom" }, { 765, 20, "Silverleaf" }, { 2449, 10, "Earthroot" }, { 785, 10, "Mageroyal" }, { 2450, 10, "Briarthorn" } } },
    [248683] = { "Apprentice", "Ore", 1, { { 2770, 20, "Copper Ore" }, { 2771, 20, "Tin Ore" } } },
    [248684] = { "Apprentice", "Textiles", 1, { { 2589, 40, "Linen Cloth" }, { 2318, 20, "Light Leather" } } },
    [248685] = { "Apprentice", "Curiosities", 1, { { 10940, 20, "Strange Dust" }, { 10939, 4, "Greater Magic Essence" }, { 10978, 6, "Small Glimmering Shard" }, { 11084, 2, "Large Glimmering Shard" } } },
    [248686] = { "Journeyman", "Herbs", 1, { { 3820, 10, "Stranglekelp" }, { 2453, 10, "Bruiseweed" }, { 3355, 10, "Wild Steelbloom" }, { 3369, 10, "Grave Moss" }, { 3356, 10, "Kingsblood" } } },
    [248687] = { "Journeyman", "Ore", 1, { { 2775, 10, "Silver Ore" }, { 2772, 20, "Iron Ore" } } },
    [248688] = { "Journeyman", "Textiles", 1, { { 2592, 20, "Wool Cloth" }, { 4306, 40, "Silk Cloth" }, { 2319, 20, "Medium Leather" } } },
    [248689] = { "Journeyman", "Curiosities", 1, { { 11083, 20, "Soul Dust" }, { 11082, 4, "Greater Astral Essence" }, { 11138, 6, "Small Glowing Shard" }, { 11139, 2, "Large Glowing Shard" } } },
    [248690] = { "Expert", "Earthly Herbs", 1, { { 3357, 20, "Liferoot" }, { 3818, 10, "Fadeleaf" }, { 3821, 10, "Goldthorn" }, { 3358, 10, "Khadgar's Whisker" } } },
    [248691] = { "Expert", "Flowering Herbs", 1, { { 3819, 10, "Wintersbite" }, { 4625, 10, "Firebloom" }, { 8831, 20, "Purple Lotus" }, { 8836, 10, "Arthas' Tears" } } },
    [248692] = { "Expert", "Ore", 1, { { 2776, 10, "Gold Ore" }, { 3858, 20, "Mithril Ore" } } },
    [248693] = { "Expert", "Textiles", 1, { { 4338, 40, "Mageweave Cloth" }, { 4234, 20, "Heavy Leather" } } },
    [248694] = { "Expert", "Curiosities", 1, { { 11137, 20, "Vision Dust" }, { 11135, 4, "Greater Mystic Essence" }, { 11177, 6, "Small Radiant Shard" }, { 11178, 2, "Large Radiant Shard" } } },
    [248695] = { "Artisan", "Earthly Herbs", 1, { { 13464, 10, "Golden Sansam" }, { 8838, 20, "Sungrass" }, { 8839, 10, "Blindweed" }, { 8845, 10, "Ghost Mushroom" }, { 8846, 10, "Gromsblood" } } },
    [248696] = { "Artisan", "Flowering Herbs", 1, { { 13463, 20, "Dreamfoil" }, { 13465, 20, "Mountain Silversage" }, { 13466, 20, "Plaguebloom" }, { 13467, 20, "Icecap" } } },
    [248697] = { "Artisan", "Ore", 1, { { 7911, 10, "Truesilver Ore" }, { 10620, 20, "Thorium Ore" }, { 11099, 20, "Dark Iron Ore" } } },
    [248698] = { "Artisan", "Textiles", 1, { { 14047, 40, "Runecloth" }, { 4304, 20, "Thick Leather" }, { 8170, 20, "Rugged Leather" } } },
    [248699] = { "Artisan", "Curiosities", 1, { { 11176, 20, "Dream Dust" }, { 11175, 4, "Greater Nether Essence" }, { 14343, 6, "Small Brilliant Shard" }, { 14344, 2, "Large Brilliant Shard" } } },
    [248702] = { "Apprentice", "Fabrics", 2, { { 4231, 2, "Cured Light Hide" }, { 2996, 20, "Bolt of Linen Cloth" } } },
    [248703] = { "Apprentice", "Ingots", 2, { { 2840, 20, "Copper Bar" }, { 3576, 20, "Tin Bar" }, { 2841, 10, "Bronze Bar" } } },
    [248704] = { "Apprentice", "Parts", 2, { { 4359, 16, "Handful of Copper Bolts" }, { 4361, 16, "Copper Tube" }, { 4363, 4, "Copper Modulator" } } },
    [248705] = { "Journeyman", "Fabrics", 2, { { 2997, 6, "Bolt of Woolen Cloth" }, { 4305, 10, "Bolt of Silk Cloth" }, { 4233, 2, "Cured Medium Hide" } } },
    [248706] = { "Journeyman", "Ingots", 2, { { 2842, 10, "Silver Bar" }, { 3575, 20, "Iron Bar" } } },
    [248707] = { "Journeyman", "Parts", 2, { { 4371, 8, "Bronze Tube" }, { 4375, 7, "Whirring Bronze Gizmo" }, { 4382, 4, "Bronze Framework" }, { 10558, 45, "Gold Power Core" } } },
    [248708] = { "Expert", "Fabrics", 2, { { 4339, 8, "Bolt of Mageweave" }, { 4236, 2, "Cured Heavy Hide" } } },
    [248709] = { "Expert", "Ingots", 2, { { 3860, 20, "Mithril Bar" }, { 3859, 15, "Steel Bar" }, { 3577, 10, "Gold Bar" } } },
    [248710] = { "Expert", "Parts", 2, { { 4387, 8, "Iron Strut" }, { 10559, 5, "Mithril Tube" }, { 10560, 12, "Unstable Trigger" }, { 10561, 5, "Mithril Casing" } } },
    [248711] = { "Artisan", "Fabrics", 2, { { 14048, 8, "Bolt of Runecloth" }, { 8172, 2, "Cured Thick Hide" } } },
    [248712] = { "Artisan", "Ingots", 2, { { 11371, 2, "Dark Iron Bar" }, { 6037, 10, "Truesilver Bar" }, { 12359, 20, "Thorium Bar" } } },
    [248713] = { "Artisan", "Parts", 2, { { 15994, 5, "Thorium Widget" }, { 18631, 5, "Truesilver Transformer" }, { 16000, 2, "Thorium Tube" } } },
}

-- The unopened Waylaid Crate: its type is unknown until you read a Shipping Label.
ns.GENERIC = 248549
ns.LABELS = { [280179] = "Alliance", [280180] = "Horde" }

-- Sealed (filled) crates: [item ID] = { rank, quality (1 white, 2 green, 3 blue), turn-in quest, Favor or nil when unconfirmed }
ns.SEALED = {
    [248765] = { "Apprentice", 1, 91899, 5 },
    [248766] = { "Journeyman", 1, 91900, 10 },
    [248767] = { "Expert", 1, 91901, nil },
    [248768] = { "Artisan", 1, nil, nil },
    [248769] = { "Elite", 1, nil, nil },
    [248770] = { "Apprentice", 2, 91904, 10 },
    [248771] = { "Journeyman", 2, 91905, 20 },
    [248772] = { "Expert", 2, 91906, nil },
    [248773] = { "Artisan", 2, nil, nil },
    [248774] = { "Elite", 2, nil, nil },
    [248775] = { "Apprentice", 3, nil, nil },
    [248776] = { "Journeyman", 3, nil, nil },
}

-- Where sealed crates are turned in (Inventory Intake), by faction.
ns.TURNIN = {
    Horde = { npc = "Dokimi", zone = "The Barrens", x = 50.0, y = 29.2 },
    Alliance = { npc = "Marcy Baker", zone = "Redridge Mountains", x = 9.4, y = 71.0 },
}

ns.FAVOR_CURRENCY = 3402
