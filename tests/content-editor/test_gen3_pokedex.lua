-- Pokedex lists (Gen3Pokedex, the POKEDEX tab): the lists in the editor, what
-- the export carries and how the game side picks, numbers and unlocks dexes.
-- Plain LuaJIT. From the repository root:
--   luajit tests/content-editor/test_gen3_pokedex.lua
package.path = "tools/content-editor/?.lua;" .. package.path
local Dex = require("Gen3Pokedex")
local Regions = require("Gen3Regions")
local Runtime = dofile("tools/content-editor/Gen3PokedexRuntime.lua")
local pass, fail = 0, 0
local function run(name, fn)
  local ok, err = pcall(fn)
  if ok then pass = pass + 1; print("ok    " .. name) else fail = fail + 1; print("FAIL  " .. name .. "\n      " .. tostring(err)) end
end
local function fresh()
  local data = { pokemon = {} }
  for i = 1, 251 do data.pokemon["MON" .. i] = { index = i, dex = i, name = "Mon " .. i } end
  for i = 277, 411 do data.pokemon["MON" .. i] = { index = i, dex = i - 25, name = "Mon " .. i } end
  data.pokemon.EGG = { index = 412 }
  data._gen3Read = function(path)
    if path:find("regional") then return "return { nationalToRegional = { [252] = 1, [253] = 2, [25] = 156, [1] = 203, [152] = 386 } }" end
  end
  return { data = data, project = { game = "emerald",
    pokemon = { NEWMON = { index = 440, dex = 387, name = "Newmon" }, MEGA = { index = 441, dex = 3, name = "Mega" } },
    gen3 = { pokemon = { NEWMON = { index = 440, dex = 387 } } },
    gen3Forms = { MON3 = { forms = { { species = "MEGA", name = "Mega" } } } } } }
end

run("species: one entry per National number, forms and eggs left out", function()
  local rows = Dex.species(fresh())
  assert(#rows == 387 and rows[1].id == "MON1" and rows[387].id == "NEWMON")
end)

run("a Pokemon with forms stays; its forms are left out; missing ones go back in order", function()
  local S = fresh()
  S.project.gen3Forms.MON25 = { forms = { { species = "MON25" }, { species = "PIKA_WINTER" } } }
  S.project.pokemon.PIKA_WINTER = { index = 442, dex = 25, name = "Pikachu" }
  local ids = {}
  for _, row in ipairs(Dex.species(S)) do ids[row.id] = true end
  assert(ids.MON25 and ids.MON3 and not ids.PIKA_WINTER and not ids.MEGA)
  local list = { "MON1", "MON2", "MON26", "MON300" }
  assert(Dex.addMissing(S, list) == 383)
  assert(list[1] == "MON1" and list[25] == "MON25" and list[26] == "MON26" and #list == 387)
  -- defaults made by the last version (with Pikachu missing) are made again
  local O = fresh()
  O.project.gen3Pokedex = { seeded = 2, pristine = true, enabled = false, national = { "MON1" }, dexes = {} }
  assert(Dex.seed(O) and #O.project.gen3Pokedex.national == 387)
end)

run("lists: fill, range, insert, move, remove", function()
  local S = fresh()
  local p = Dex.ensure(S.project)
  assert(Dex.used(S.project) == false and Dex.compile(S.project) == nil)
  assert(Dex.fill(S, p.national, "all") == 387 and Dex.fill(S, p.national, "all") == 0)
  local d = assert(Dex.addDex(S, "Orange"))
  assert(Dex.addRange(S, d.list, 155, 152) == 4 and d.list[1] == "MON152")
  assert(Dex.insert(d.list, "MON155", 1) and d.list[1] == "MON155" and #d.list == 4)
  assert(Dex.move(d.list, 1, 3) and d.list[3] == "MON155" and not Dex.move(d.list, 3, 3))
  assert(Dex.remove(d.list, "MON155") and #d.list == 3 and not Dex.remove(d.list, "MON155"))
  assert(Dex.addDex(S, "National").id == "dex" and Dex.addDex(S, "  ") == nil)
end)

run("a dex for each region; Hoenn in the game's own order", function()
  local S = fresh()
  Regions.add(S, "Kanto", { "EM_KANTO_" }); Regions.add(S, "Hoenn", { "EM_HOENN_" })
  local made = Dex.addForRegions(S)
  assert(#made == 2 and #made[1].list == 151 and made[1].regionId == "kanto")
  -- (the game gives every Pokemon a Hoenn-order number; the dex stops at 202)
  assert(made[2].list[1] == "MON277" and made[2].list[2] == "MON278" and made[2].list[3] == "MON25" and #made[2].list == 3)
  assert(#Dex.addForRegions(S) == 0)
end)

run("first open: the game's own dexes, out of the game until edited", function()
  local S = fresh()
  Regions.add(S, "Kanto", { "EM_KANTO_" })
  assert(Dex.seed(S) and not Dex.seed(S))
  local p = Dex.get(S.project)
  assert(#p.national == 387 and p.dexes[1].name == "Hoenn" and p.dexes[1].list[1] == "MON277")
  assert(p.dexes[2].name == "Kanto" and p.dexes[2].regionId == "kanto" and #p.dexes[2].list == 151)
  assert(p.enabled == false and Dex.used(S.project) == false and Dex.compile(S.project) == nil)
  Dex.touched(S.project)
  assert(Dex.used(S.project) and Dex.compile(S.project) ~= nil)
  -- one made by the first version and never edited is made again
  local O = fresh()
  O.project.gen3Pokedex = { seeded = true, pristine = true, enabled = false, national = { "MON1" }, dexes = { { id = "hoenn", name = "Hoenn", list = { "MON1", "MON2" } } } }
  assert(Dex.seed(O) and #O.project.gen3Pokedex.dexes[1].list == 3 and #O.project.gen3Pokedex.national == 387)
  O.project.gen3Pokedex = { seeded = true, national = { "MON1" }, dexes = {} }
  assert(not Dex.seed(O) and #O.project.gen3Pokedex.national == 1)
  local F = fresh(); F.project.game = "firered"
  assert(Dex.seed(F) and F.project.gen3Pokedex.dexes[1].name == "Kanto" and #F.project.gen3Pokedex.dexes[1].list == 151)
  local E = fresh(); Dex.ensure(E.project).national[1] = "MON1"
  assert(not Dex.seed(E) and #E.project.gen3Pokedex.dexes == 0)
end)

run("export: species numbers in order, region rules, off switch", function()
  local S = fresh()
  local region = Regions.add(S, "Orange", { "EM_ORANGE_" })
  local p = Dex.ensure(S.project)
  local d = Dex.addDex(S, "Orange", region.id)
  Dex.insert(d.list, "MON25"); Dex.insert(d.list, "NEWMON"); Dex.insert(d.list, "GONE")
  d.unlock = "visit"
  Dex.sync(S)
  local cfg = assert(Dex.compile(S.project))
  assert(table.concat(cfg.dexes[1].list, ",") == "25,440" and cfg.dexes[1].unlock == "visit" and cfg.dexes[1].prefixes[1] == "EM_ORANGE_")
  d.regionId = nil
  assert(Dex.compile(S.project).dexes[1].unlock == "always")
  p.enabled = false
  assert(Dex.compile(S.project) == nil)
end)

run("game side: unlocks, the dex opened, numbers, swapping", function()
  local seen, flags, visited, nat = {}, {}, {}, false
  local C = Runtime.core({ national = { 1, 2, 3, 152, 277 },
    dexes = { { key = "kanto", name = "Kanto", list = { 3, 2, 1 }, prefixes = { "FR_KANTO_" } },
      { key = "johto", name = "Johto", list = { 152, 1 }, unlock = "visit", prefixes = { "EM_JOHTO_" } },
      { key = "secret", name = "Secret", list = { 277 }, unlock = "flag", flag = 9 } } },
    { seen = function(sp) return seen[sp] == true end, caught = function() return false end,
      flag = function(n) return flags[n] == true end, visited = function(k) return visited[k] == true end,
      nationalGame = function() return nat end })
  assert(#C.available() == 1)
  visited.johto, flags[9], nat = true, true, true
  local a = C.available()
  assert(#a == 4 and a[4].isNational)
  assert(C.find("kanto").number[1] == 3 and C.find("johto").number[1] == 2 and C.national.number[1] == 1)
  assert(C.numberFor(C.find("kanto"), 277) == 5 and C.numberFor(C.find("kanto"), 999) == nil)
  assert(C.home("EM_JOHTO_NEW_BARK", "kanto").key == "johto" and C.home("NOWHERE", "secret").key == "secret" and C.home(nil, nil).key == "kanto")
  assert(C.step(a, a[4], 1).key == "kanto" and C.step(a, a[1], -1).isNational)
  seen[2] = true
  local shown = C.shown(C.find("kanto"))
  assert(#shown == 2 and shown[1] == 3 and shown[2] == 2)
  assert(C.listed(277) and not C.listed(600))
end)

run("rules: the games' own defaults, export of rules and rewards", function()
  local S = fresh()
  package.loaded["ItemPicker"] = { indexForId = function(_, id) return ({ POTION = 13 })[id] end }
  Regions.add(S, "Kanto", { "EM_KANTO_" })
  assert(Dex.seed(S))
  local p = Dex.get(S.project)
  local hoenn, kanto = p.dexes[1], p.dexes[2]
  assert(hoenn.rules.star == true and #hoenn.rules.skip == 2 and hoenn.rules.skip[1] == "MON410")
  assert(kanto.rules.skip[1] == "MON151" and kanto.rules.star == false)
  assert(#p.nationalRules.skip == 6 and p.nationalRules.star == false)
  assert(not Dex.defaultRules(S))
  local m = Dex.addMilestone(S, kanto.id)
  m.item = "POTION"; m.qty = 3; m.flag = 0x900
  local m2 = Dex.addMilestone(S, kanto.id)
  assert(m2.at == 20 and m2.key ~= m.key)
  Dex.addBand(S, "national").text = "Hi {PLAYER}"
  Dex.syncItems(S); Dex.sync(S); Dex.touched(S.project)
  local cfg = Dex.compile(S.project)
  local kc = cfg.dexes[2].rules
  assert(kc.skip[1] == 151 and kc.milestones[1].item == 13 and kc.milestones[1].qty == 3 and kc.milestones[1].flag == 0x900)
  assert(kc.milestones[1].key == m.key and kc.milestones[2].item == nil)
  assert(cfg.nationalRules.bands[1].text == "Hi {PLAYER}" and cfg.rateDex == "here" and cfg.rateGame == true and cfg.countsNational == true)
  local F = fresh(); F.project.game = "firered"
  Dex.seed(F)
  assert(F.project.gen3Pokedex.dexes[1].rules.star == true and F.project.gen3Pokedex.nationalRules.star == true)
end)

run("looks: default + this dex, as the game reads them", function()
  local S = fresh()
  local p = Dex.ensure(S.project)
  Dex.fill(S, p.national, "all")
  local d = Dex.addDex(S, "Orange")
  Dex.fill(S, d.list, "kanto")
  local def = Dex.look(S.project, "default")
  def.tint = "#FF0000"; def.tintAmount = 40; def.digits = 4; def.words.unseen = "?????"; def.listBall = false
  local own = Dex.look(S.project, d.id)
  own.tint = "#0000FF"; own.swaps = { { from = "#ffffff", to = "#000000" }, { from = "bad", to = "#000000" } }
  own.art.frlg_entry = "assets/pokedex/x.png"; own.art.frlg_area = "../escape.png"; own.listBall = true
  local cfg = Dex.compile(S.project)
  assert(cfg.look.tint[1] == 255 and cfg.dexes[1].look.tint[3] == 255 and #cfg.dexes[1].look.swaps == 1)
  assert(cfg.dexes[1].look.art.frlg_entry and not cfg.dexes[1].look.art.frlg_area)
  local C = Runtime.core(cfg, { seen = function() return false end, caught = function() return false end,
    flag = function() return false end, visited = function() return true end, nationalGame = function() return true end })
  local lk = C.look(C.find(d.id))
  assert(lk.tint[3] == 255 and lk.tintAmount == 40 and lk.digits == 4 and lk.words.unseen == "?????" and lk.listBall == true and lk.recolours)
  local nl = C.look(C.national)
  assert(nl.tint[1] == 255 and nl.listBall == false and #nl.swaps == 0)
  assert(C.formatNumber(lk, 7) == "0007")
  local r, g, b = C.recolour(lk, 255, 255, 255)
  assert(r == 0 and g == 0 and b == 0)          -- swapped to black, and black stays black under the tint
  r, g, b = C.recolour(nl, 128, 128, 128)
  assert(r > 128 and g < 128 and b < 128)       -- tinted towards red
  assert(Dex.hex("#3060ff")[3] == 255 and Dex.hex("3060FF") and not Dex.hex("#306"))
end)

run("try it: the preview's modules are only there while it runs", function()
  local Preview = dofile("tools/content-editor/Gen3PokedexPreview.lua")
  local mod = { x = 1, keep = "a" }
  local p = { W = { mod }, copy = { [mod] = { x = 2, own = true, keep = "a" } } }
  local seen = Preview.scoped(p, function() return mod.x, mod.own end)
  assert(seen == 2 and mod.x == 1 and mod.own == nil and p.copy[mod].own == true)
  Preview.scoped(p, function() mod.x = 3 end)
  assert(mod.x == 1 and p.copy[mod].x == 3)
  assert(Preview.scoped(p, function() error("boom") end) == nil and p.error:find("boom", 1, true) and mod.x == 1)
end)

run("try it: modules it loads, keys and where the player stands", function()
  local Preview = dofile("tools/content-editor/Gen3PokedexPreview.lua")
  local src = assert(io.open("tools/content-editor/Gen3PokedexRuntime.lua", "rb")):read("*a")
  local names = {}
  for _, n in ipairs(Preview.requires(src)) do names[n] = true end
  assert(names["src.ui.game3.pokedex"] and names["src.ui.game3.rse.pokedex"] and names["src.core.game3.dex"])
  assert(Preview.wanted("src.ui.game3.pokedex", "frlg") and not Preview.wanted("src.ui.game3.rse.pokedex", "frlg"))
  assert(Preview.wanted("src.ui.game3.rse.pokedex", "rse") and not Preview.wanted("src.ui.game3.pokedex", "rse"))
  assert(Preview.KEYS.z == "a" and Preview.KEYS.x == "b" and Preview.KEYS.q == "l" and Preview.KEYS.e == "r" and Preview.KEYS.escape == nil)
  assert(Preview.mapFor({ prefixes = { "EM_JOHTO_" }, include = {} }) == "EM_JOHTO_PREVIEW")
  assert(Preview.mapFor({ prefixes = { "X_" }, include = { "ODD_MAP" } }) == "ODD_MAP")
  assert(Preview.mapFor({ prefixes = {}, include = {} }) == nil)
end)

run("try it: the runtime hands the preview its tools and skips the script actions", function()
  local handlers = {}
  local mod = { id = "m", preview = {}, events = { on = function(_, name, fn) handlers[name] = handlers[name] or {}; table.insert(handlers[name], fn) end } }
  local saved = package.loaded["src.core.game3.dex"]
  package.loaded["src.core.game3.dex"] = { isSeen = function() return false end, isCaught = function() return false end }
  package.loaded["src.core.game3.pokemon"] = package.loaded["src.core.game3.pokemon"] or {}
  local ok, err = pcall(Runtime.install, mod, { national = { 1, 2 }, dexes = { { key = "k", name = "K", list = { 1 } } } })
  package.loaded["src.core.game3.dex"] = saved
  assert(ok, err)
  local T = mod.preview.tools
  assert(T and T.core and T.handOut and T.ratingMessage and T.diplomaDex and T.showDiploma)
  assert(#T.handOut(function() return true end) == 0)
end)

run("entry pages: settings per dex with a default, as the game reads them", function()
  local S = fresh()
  local p = Dex.ensure(S.project)
  Dex.fill(S, p.national, "all")
  local d = Dex.addDex(S, "Orange")
  Dex.fill(S, d.list, "kanto")
  local def = Dex.pages(S.project, "default")
  def.on.moves = false; def.show.types = "caught"; def.words.titleWhere = "HABITAT"
  local own = Dex.pages(S.project, d.id)
  own.show.types = "seen"; own.on.hint = false; own.show.bogus = "seen"; own.show.whereRate = "nope"
  local cfg = Dex.compile(S.project)
  assert(cfg.pages.on.moves == false and cfg.pages.show.types == "caught" and cfg.pages.words.titleWhere == "HABITAT")
  assert(cfg.dexes[1].pages.show.types == "seen" and cfg.dexes[1].pages.on.hint == false)
  assert(cfg.dexes[1].pages.show.bogus == nil and cfg.dexes[1].pages.show.whereRate == nil)
  local C = Runtime.core(cfg, { seen = function() return true end, caught = function() return false end,
    flag = function() return false end, visited = function() return true end, nationalGame = function() return true end })
  local k = C.pagesOf(C.find(d.id))
  assert(k.on.moves == false and k.show.types == "seen" and k.words.titleWhere == "HABITAT" and k.on.hint == false)
  local n = C.pagesOf(C.national)
  assert(n.show.types == "caught" and n.on.hint == true and n.show.whereRate == "caught")
end)

run("entry pages: what a page shows before and after the catch", function()
  local all = { on = { stats = true, moves = false, evolutions = true, forms = true, where = true }, show = {}, words = {} }
  for key, mode in pairs(Runtime.SHOW_DEFAULT) do all.show[key] = mode end
  local data = { name = function(sp) return "MON" .. sp end, types = function() return { 1, 1 } end, typeName = function() return "NORMAL" end,
    stats = function() return { hp = 1, atk = 2, def = 3, spa = 4, spd = 5, spe = 6 } end,
    abilities = function() return { 1, 0 } end, abilityName = function() return "STENCH" end,
    evolutions = function() return { { method = 7, param = 94, target = 2 } } end, evolvesFrom = function() return {} end,
    itemName = function() return "MOON STONE" end, forms = function() return nil end,
    where = function() return { { map = "ROUTE 3", method = "GRASS", rate = 10 } } end }
  local function flat(pages)
    local out = {}
    for _, pg in ipairs(pages) do
      out[#out + 1] = "[" .. pg.title .. "]"
      for _, line in ipairs(pg.lines) do
        for _, c in ipairs(line) do out[#out + 1] = c.text end
      end
    end
    return table.concat(out, " ")
  end
  local before = flat(Runtime.buildPages(1, all, data, { seen = true, caught = false }))
  local after = flat(Runtime.buildPages(1, all, data, { seen = true, caught = true }))
  assert(before:find("TYPE NORMAL", 1, true) and before:find("HP ???", 1, true) and before:find("MON2 ?????", 1, true)
    and before:find("ROUTE 3 GRASS ??%", 1, true) and not before:find("MOVES", 1, true), before)
  assert(after:find("HP 1", 1, true) and after:find("TOTAL 21", 1, true) and after:find("MON2 MOON STONE", 1, true)
    and after:find("ROUTE 3 GRASS 10%", 1, true), after)
end)

run("entry pages: where to find, by time of day and season", function()
  local function land(...)
    local slots = {}
    for i, sp in ipairs({ ... }) do slots[i] = { species = sp } end
    return { slots = slots }
  end
  local route = { mapGroup = 3, mapNum = 19, land = land(16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16) }
  local W = Runtime.whereIndex({ tables = { FR_ROUTE1 = route, ["3:19"] = route },
    lists = { encounters = { FR_ROUTE1 = { night = { land = land(163, 163, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16) },
      winter_night = { land = land(215, 215, 215, 16, 16, 16, 16, 16, 16, 16, 16, 16) } } } } })
  assert(#W[16] == 1 and W[16][1].map == "ROUTE 1" and W[16][1].times == nil)
  assert(W[163][1].times == "NIGHT" and W[163][1].rate == 40 and W[163][1].seasons == "SPRING SUMMER AUTUMN")
  assert(W[215][1].times == "NIGHT" and W[215][1].seasons == "WINTER" and W[215][1].rate == 50)
end)

print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
