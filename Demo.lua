local ADDON, ns = ...

-- A tiny hand-written sample so the windows can be exercised without ForeverDB.
-- Toggle with /archivum demo. It follows the ForeverDB layout the adapter in
-- Data.lua reads, and deliberately mixes the shapes the adapter accepts:
-- named records and plain-array records, creature keys ("c3143") and numeric
-- quest keys. None of this is real Forever data.
ns.DemoData = {
  meta = { buildDate = "demo" },

  -- item: name, quality, reqLevel, itemLevel, class, subclass
  item = {
    [6948] = { "Hearthstone", 1, 0, 0, 15, 0 },
    [2589] = { "Linen Cloth", 1, 0, 0, 7, 5 },
    [2592] = { "Wool Cloth", 1, 0, 0, 7, 5 },
    [118]  = { name = "Minor Healing Potion", quality = 1, reqLevel = 3, class = 0, subclass = 1 },
    [117]  = { name = "Tough Jerky", quality = 1, reqLevel = 1, class = 0, subclass = 5 },
    [159]  = { name = "Refreshing Spring Water", quality = 1, reqLevel = 1, class = 0, subclass = 5 },
    [2092] = { name = "Worn Dagger", quality = 1, reqLevel = 1, class = 2, subclass = 15 },
    [2105] = { "Worn Linen Cap", 1, 1, 3, 4, 1, 1 },
    [2106] = { "Worn Linen Pants", 1, 1, 3, 4, 1, 7 },
    [2107] = { "Apprentice Robe", 2, 5, 8, 4, 1, 20 },
    [2108] = { "Training Sword", 1, 1, 3, 2, 7, 13 },
    [3001] = { "Recipe: Minor Healing Potion", 1, 5, 5, 9, 6, 0, "Interface\\Icons\\INV_Misc_Note_01", -1, 171, 1 },
    [3002] = { "Recipe: Elixir of Defense", 1, 10, 10, 9, 6, 0, "Interface\\Icons\\INV_Misc_Note_01", -1, 171, 80 },
    [3003] = { "Pattern: Embossed Leather Boots", 1, 5, 5, 9, 1, 0, "Interface\\Icons\\INV_Misc_Note_01", -1, 165, 1 },
    [2070] = { name = "Darnassian Bleu", quality = 1, reqLevel = 1, class = 0, subclass = 5 },
  },

  -- quest: title, level, minLevel
  quest = {
    [4641] = { title = "Your Place In The World", level = 1, minLevel = 1 },
    [788]  = { "Cutting Teeth", 1, 1 },
    [789]  = { "Sting of the Scorpid", 2, 1 },
    [790]  = { "Vile Familiars", 3, 1 },
    [791]  = { title = "Burning Blade Medallion", level = 5, minLevel = 4 },
  },
  -- qx positions: 3 preQuestSingle, 7 nextInChain, 11 zoneOrSort
  qx = {
    [4641] = { [7] = 788, [11] = 14 },
    [788]  = { [3] = 4641, [7] = 789, [11] = 14 },
    [789]  = { [3] = 788, [8] = { { 3145, "Kobold Vermin" } }, [10] = { { 2589, "Linen Cloth" } }, [11] = 14 },
    [790]  = { [1] = 178, [2] = 128 + 256, [11] = 14 },
    [791]  = { [11] = 14 },
  },
  -- qg is keyed by creature, qe by quest: both directions get exercised.
  qg = { ["c3143"] = { 4641, 788, 789, 790, 791 } },
  qe = { [4641] = { 3143 }, [788] = { 3143 }, [789] = { 3143 }, [790] = { 3143 }, [791] = { 3143 } },
  qrw = { [789] = { 150, 90, { 2092, 118 }, { { 159, 2 } } } },

  npc = {
    [3143] = { name = "Orgnil Soulscar", sub = "Demo NPC", minLv = 5, maxLv = 5, rank = 0 },
    [3144] = { "Dire Mottled Boar", "", 1, 2, 0 },
    [3145] = { "Kobold Vermin", "", 1, 1, 0 },
    [3146] = { "Demo Innkeeper", "Innkeeper", 5, 5, 0 },
  },

  -- nfac: factions an NPC is friendly to; ind: areas an NPC is found in.
  -- spw: world spawns { continent, x, y }; spf.Zones: bounding box per zone.
  spw = { ["c3143"] = { { 1, -600, -4186 } }, ["c3144"] = { { 1, 100, -4000 }, { 1, 200, -4100 } },
          ["c3145"] = { { 0, -9500, -100 } }, ["c3146"] = { { 0, -9450, -80 } } },
  spf = { ProfessionTrainers = { [3143] = 171, [3146] = 171, [3145] = 165 }, Zones = {
    [1411] = { low = 1, high = 10, minX = -1717, maxX = 1808, minY = -7250, maxY = -1962, map = 1 },
    [1429] = { low = 1, high = 10, minX = -10254, maxX = -7940, minY = -1935, maxY = 1535, map = 0 },
  } },
  umap = { [1411] = { "Durotar" }, [1429] = { "Elwynn Forest" } },
  -- sla: recipe spell -> { { skillLine, _, orange, yellow } }; spf.ProfessionTrainers: npc -> skillLine.
  sla = { [3101] = { { 171, 1, 1, 25 } }, [3102] = { { 171, 1, 80, 100 } }, [3103] = { { 165, 1, 1, 20 } } },
  nfac = { ["c3143"] = "H", ["c3144"] = "", ["c3145"] = "", ["c3146"] = "A" },

  drop = { [2592] = { "c3144", 3000, "c3145", 2500 }, [2589] = { "c3145", 4000 } },
  vend = { [159] = { "c3143" }, [117] = { "c3143" } },
}
