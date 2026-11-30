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

print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
