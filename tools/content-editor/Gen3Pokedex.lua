-- The Pokedex lists of a mod (POKEDEX tab): one National list that gives
-- every Pokemon its number, and any number of regional dexes with their own
-- numbering. A Pokemon can be on several regional dexes under different
-- numbers. The player swaps between the unlocked ones in the game.
--
-- project.gen3Pokedex = {
--   enabled = false to keep the lists out of the game,
--   national = { species ids in order }, nationalName, nationalUnlock, nationalFlag,
--   dexes = { { id, name, regionId, list = { species ids }, unlock, flag } },
--   index = { [species id] = species number }  (kept for the export)
-- }
local M = {}

M.NAME_MAX = 12
M.UNLOCKS = { "always", "visit", "flag" }
M.UNLOCK_LABELS = { always = "From the start", visit = "First visit to its region", flag = "When a flag is set" }
M.NATIONAL_UNLOCKS = { "game", "always", "flag" }
M.NATIONAL_LABELS = { game = "The game's own rule", always = "From the start", flag = "When a flag is set" }

function M.get(project)
  local p = project and project.gen3Pokedex
  return type(p) == "table" and p or nil
end

function M.ensure(project)
  local p = M.get(project)
  if not p then
    p = {}
    project.gen3Pokedex = p
  end
  if type(p.national) ~= "table" then p.national = {} end
  if type(p.dexes) ~= "table" then p.dexes = {} end
  if type(p.index) ~= "table" then p.index = {} end
  p.nationalName = p.nationalName or "National"
  p.nationalUnlock = p.nationalUnlock or "game"
  if p.looksStaged ~= 1 then M.stageLooks(p) end
  return p
end

function M.find(project, id)
  local p = M.get(project)
  if not p then return nil end
  for _, d in ipairs(p.dexes or {}) do
    if d.id == id then return d end
  end
  return nil
end

--- The list a dex id names ("national" or a regional dex's id).
function M.listOf(project, id)
  local p = M.get(project)
  if not p then return nil end
  if id == "national" then return p.national end
  local d = M.find(project, id)
  return d and d.list or nil
end

-- Pokemon ---------------------------------------------------------------------

local function record(S, id)
  local own = S.project and S.project.pokemon and S.project.pokemon[id]
  if type(own) == "table" then return own end
  local base = S.data and S.data.pokemon and S.data.pokemon[id]
  return type(base) == "table" and base or nil
end

local function gameNational(index)
  local ok, Pokemon = pcall(require, "src.core.game3.pokemon")
  if ok and type(Pokemon) == "table" and type(Pokemon.national) == "function" then
    local okN, nat = pcall(Pokemon.national, index)
    if okN and tonumber(nat) then return tonumber(nat) end
  end
  return nil
end

--- Every Pokemon that can go in a dex: { id, index, nat, name }, in the game's
-- National order. Forms are left out (one entry per National number).
function M.species(S)
  local ids, seen = {}, {}
  local deleted = (S.project and S.project.deleted and S.project.deleted.pokemon) or {}
  local function add(bucket)
    for id in pairs(bucket or {}) do
      if type(id) == "string" and not seen[id] and not deleted[id] then
        seen[id] = true
        ids[#ids + 1] = id
      end
    end
  end
  add(S.data and S.data.pokemon)
  add(S.project and S.project.pokemon)
  local forms = {}
  for _, family in pairs((S.project and S.project.gen3Forms) or {}) do
    -- (the first row is the Pokemon itself: it stays)
    for i, row in ipairs(type(family) == "table" and family.forms or {}) do
      if i > 1 and row.species then forms[row.species] = true end
    end
  end
  local rows = {}
  for _, id in ipairs(ids) do
    local rec = record(S, id)
    local index = rec and tonumber(rec.index)
    if index and index > 0 and not forms[id] then
      local nat = tonumber(rec.dex)
      if not nat or nat <= 0 then nat = gameNational(index) end
      if nat and nat > 0 then
        rows[#rows + 1] = { id = id, index = index, nat = nat, name = rec.name or id }
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.nat ~= b.nat then return a.nat < b.nat end
    return a.index < b.index
  end)
  local out, last = {}, nil
  for _, row in ipairs(rows) do
    if row.nat ~= last then
      out[#out + 1] = row
      last = row.nat
    end
  end
  return out
end

--- Keep the species numbers of everything on a list (the export has only the
-- project to go on).
function M.sync(S)
  local p = M.get(S.project)
  if not p then return end
  p.index = type(p.index) == "table" and p.index or {}
  local function note(list)
    for _, id in ipairs(list or {}) do
      local rec = record(S, id)
      local index = rec and tonumber(rec.index)
      if index then p.index[id] = index end
    end
  end
  note(p.national)
  note(type(p.nationalRules) == "table" and p.nationalRules.skip or nil)
  for _, d in ipairs(p.dexes or {}) do
    note(d.list)
    note(type(d.rules) == "table" and d.rules.skip or nil)
  end
  -- (the Forms page needs the numbers of every family's Pokemon)
  for parent, family in pairs(S.project.gen3Forms or {}) do
    note({ parent })
    for _, row in ipairs(type(family) == "table" and family.forms or {}) do note({ row.species }) end
  end
end

-- Lists -----------------------------------------------------------------------

function M.position(list, id)
  for i, v in ipairs(list or {}) do
    if v == id then return i end
  end
  return nil
end

--- Put a Pokemon on a list at `pos` (the end when left out). A Pokemon already
-- on it moves there instead.
function M.insert(list, id, pos)
  if type(id) ~= "string" or id == "" then return false end
  local at = M.position(list, id)
  if at then table.remove(list, at) end
  pos = tonumber(pos)
  if not pos or pos > #list + 1 then pos = #list + 1 end
  if pos < 1 then pos = 1 end
  table.insert(list, pos, id)
  return true
end

function M.remove(list, id)
  local at = M.position(list, id)
  if not at then return false end
  table.remove(list, at)
  return true
end

function M.move(list, from, to)
  from, to = tonumber(from), tonumber(to)
  if not (from and to) or from < 1 or from > #list then return false end
  to = math.max(1, math.min(#list, to))
  if to == from then return false end
  local id = table.remove(list, from)
  table.insert(list, to, id)
  return true
end

--- Add the Pokemon whose game National number is from..to, in that order,
-- leaving out the ones already on the list. Returns how many were added.
function M.addRange(S, list, from, to)
  from, to = tonumber(from), tonumber(to)
  if not (from and to) then return 0 end
  if from > to then from, to = to, from end
  local on, added = {}, 0
  for _, id in ipairs(list) do on[id] = true end
  for _, row in ipairs(M.species(S)) do
    if row.nat >= from and row.nat <= to and not on[row.id] then
      list[#list + 1] = row.id
      on[row.id] = true
      added = added + 1
    end
  end
  return added
end

M.HOENN_SIZE = 202

--- How many Pokemon the Hoenn dex of the open game has.
function M.hoennSize(S)
  local ok, EngineDex = pcall(require, "src.core.game3.dex")
  -- (FireRed / LeafGreen answer with Kanto's 151: Hoenn's size is only asked
  -- of the games that have a Hoenn dex)
  if M.hostFamily(S.project) == "rse" and ok and type(EngineDex) == "table" and type(EngineDex.regionalMax) == "function" then
    local okN, n = pcall(EngineDex.regionalMax, S.project and S.project.game)
    n = okN and tonumber(n) or nil
    if n and n >= 100 and n < 386 then return n end
  end
  return M.HOENN_SIZE
end

-- The Hoenn dex in its own order, as National numbers (No. 1 Treecko to
-- No. 202 Deoxys): for a FireRed / LeafGreen project with no Emerald region
-- to read it from.
M.HOENN_ORDER = {
  252, 253, 254, 255, 256, 257, 258, 259, 260, 261, 262, 263, 264, 265, 266, 267, 268, 269, 270, 271,
  272, 273, 274, 275, 276, 277, 278, 279, 280, 281, 282, 283, 284, 285, 286, 287, 288, 289, 63, 64,
  65, 290, 291, 292, 293, 294, 295, 296, 297, 118, 119, 129, 130, 298, 183, 184, 74, 75, 76, 299,
  300, 301, 41, 42, 169, 72, 73, 302, 303, 304, 305, 306, 66, 67, 68, 307, 308, 309, 310, 311,
  312, 81, 82, 100, 101, 313, 314, 43, 44, 45, 182, 84, 85, 315, 316, 317, 318, 319, 320, 321,
  322, 323, 218, 219, 324, 88, 89, 109, 110, 325, 326, 27, 28, 327, 227, 328, 329, 330, 331, 332,
  333, 334, 335, 336, 337, 338, 339, 340, 341, 342, 343, 344, 345, 346, 347, 348, 174, 39, 40, 349,
  350, 351, 120, 121, 352, 353, 354, 355, 356, 357, 358, 359, 37, 38, 172, 25, 26, 54, 55, 360,
  202, 177, 178, 203, 231, 232, 127, 214, 111, 112, 361, 362, 363, 364, 365, 366, 367, 368, 369, 222,
  170, 171, 370, 116, 117, 230, 371, 372, 373, 374, 375, 376, 377, 378, 379, 380, 381, 382, 383, 384,
  385, 386,
}

local function builtInHoenn()
  local out = {}
  for num, nat in ipairs(M.HOENN_ORDER) do out[num] = { nat = nat, num = num } end
  return out
end

--- Hoenn's own order (number -> National number), from the game's cache when
-- the open game has one (Ruby / Sapphire / Emerald).
function M.hoennOrder(S)
  return M.hoennOrderRead(S) or builtInHoenn()
end

function M.hoennOrderRead(S)
  local read = S.data and S.data._gen3Read
  local rel = "data/generated/gba/pokemon/pokedex/regional.lua"
  local ok, bytes = false, nil
  if type(read) == "function" then ok, bytes = pcall(read, rel) end
  if not ok or type(bytes) ~= "string" then
    -- FireRed / LeafGreen have none: Emerald's, when its region is loaded
    ok, bytes = pcall(function()
      local link = require("Gen3Link").editor(S.project)
      return link and link.read(rel) or nil
    end)
  end
  if not ok or type(bytes) ~= "string" then return nil end
  local chunk = load(bytes, "=regional", "t", {})
  local okC, pack = pcall(chunk or function() return nil end)
  local map = okC and type(pack) == "table" and pack.nationalToRegional
  if type(map) ~= "table" then return nil end
  local order = {}
  for nat, num in pairs(map) do
    if tonumber(nat) and tonumber(num) then order[#order + 1] = { nat = tonumber(nat), num = tonumber(num) } end
  end
  if #order == 0 then return nil end
  table.sort(order, function(a, b) return a.num < b.num end)
  -- The game numbers every Pokemon in Hoenn order (the ones from elsewhere go
  -- after the real dex); the Hoenn dex itself is the first M.hoennSize(S).
  local size, out = M.hoennSize(S), {}
  for _, o in ipairs(order) do
    if o.num <= size then out[#out + 1] = o end
  end
  return #out > 0 and out or nil
end

--- Ready-made lists. Returns how many Pokemon were added.
function M.fill(S, list, what)
  if what == "kanto" then return M.addRange(S, list, 1, 151) end
  if what == "johto" then return M.addRange(S, list, 152, 251) end
  if what == "hoenn" then
    local order = M.hoennOrder(S)
    if not order then return M.addRange(S, list, 252, 386) end
    local byNat, on, added = {}, {}, 0
    for _, row in ipairs(M.species(S)) do byNat[row.nat] = row.id end
    for _, id in ipairs(list) do on[id] = true end
    for _, o in ipairs(order) do
      local id = byNat[o.nat]
      if id and not on[id] then
        list[#list + 1] = id
        on[id] = true
        added = added + 1
      end
    end
    return added
  end
  if what == "all" then return M.addRange(S, list, 1, 65535) end
  if what == "national" then
    local p = M.get(S.project)
    local on, added = {}, 0
    for _, id in ipairs(list) do on[id] = true end
    for _, id in ipairs((p and p.national) or {}) do
      if not on[id] then
        list[#list + 1] = id
        on[id] = true
        added = added + 1
      end
    end
    return added
  end
  return 0
end

--- Put the Pokemon the National list is missing in at their place in the
-- game's National order (after the last one with a lower number). Returns how
-- many went in.
function M.addMissing(S, list)
  local rows = M.species(S)
  local natOf, on = {}, {}
  for _, row in ipairs(rows) do natOf[row.id] = row.nat end
  for _, id in ipairs(list) do on[id] = true end
  local added = 0
  for _, row in ipairs(rows) do
    if not on[row.id] then
      local at = #list + 1
      for i, id in ipairs(list) do
        local n = natOf[id]
        if n and n > row.nat then at = i; break end
      end
      table.insert(list, at, row.id)
      on[row.id] = true
      added = added + 1
    end
  end
  return added
end

--- Pokemon the project has that the National list does not.
function M.missing(S)
  local p = M.get(S.project)
  local on, out = {}, {}
  for _, id in ipairs((p and p.national) or {}) do on[id] = true end
  for _, row in ipairs(M.species(S)) do
    if not on[row.id] then out[#out + 1] = row.id end
  end
  return out
end

--- Entries whose Pokemon is gone from the project.
function M.stale(S, list)
  local out = {}
  for _, id in ipairs(list or {}) do
    if not record(S, id) then out[#out + 1] = id end
  end
  return out
end

-- Dexes -----------------------------------------------------------------------

local function slug(name)
  local id = tostring(name or ""):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
  if id == "" or id == "national" then id = "dex" end
  return id
end

function M.addDex(S, name, regionId)
  local p = M.ensure(S.project)
  name = tostring(name or ""):sub(1, M.NAME_MAX)
  if not name:match("%S") then return nil end
  local base, id, n = slug(name), nil, 1
  id = base
  while M.find(S.project, id) do
    n = n + 1
    id = base .. "_" .. n
  end
  local d = { id = id, name = name, regionId = regionId, list = {}, unlock = "always" }
  p.dexes[#p.dexes + 1] = d
  return d
end

function M.removeDex(S, id)
  local p = M.get(S.project)
  if not p then return false end
  for i, d in ipairs(p.dexes) do
    if d.id == id then
      table.remove(p.dexes, i)
      return true
    end
  end
  return false
end

function M.moveDex(S, id, delta)
  local p = M.get(S.project)
  if not p then return false end
  for i, d in ipairs(p.dexes) do
    if d.id == id then
      local to = i + delta
      if to < 1 or to > #p.dexes then return false end
      p.dexes[i], p.dexes[to] = p.dexes[to], p.dexes[i]
      return true
    end
  end
  return false
end

--- A dex for every region of the mod (UI > Town Map > Regions) that has none
-- yet, filled with that region's Pokemon when it is one the games know.
-- Returns the dexes made.
function M.addForRegions(S)
  local Regions = require("Gen3Regions")
  local p = M.ensure(S.project)
  local have, made = {}, {}
  for _, d in ipairs(p.dexes) do
    if d.regionId then have[d.regionId] = true end
  end
  for _, r in ipairs(Regions.list(S.project)) do
    if not have[r.id] then
      local d = M.addDex(S, r.name, r.id)
      if d then
        local key = tostring(r.name):lower()
        if key == "kanto" or key == "johto" or key == "hoenn" then M.fill(S, d.list, key) end
        made[#made + 1] = d
      end
    end
  end
  return made
end

function M.setName(S, id, name)
  name = tostring(name or ""):sub(1, M.NAME_MAX)
  if not name:match("%S") then return false end
  local p = M.ensure(S.project)
  if id == "national" then
    if p.nationalName == name then return false end
    p.nationalName = name
    return true
  end
  local d = M.find(S.project, id)
  if not d or d.name == name then return false end
  d.name = name
  return true
end

M.SEED = 3

--- The first time the tab is opened on a project: the game's own dexes, ready
-- to edit. National = every Pokemon in the game's order; the game's regional
-- dex (Kanto on FireRed / LeafGreen, Hoenn on Ruby / Sapphire / Emerald); and
-- a dex for each region the mod has. They stay out of the game (`enabled`
-- false, `pristine`) until the first edit, so opening the tab changes nothing.
function M.seed(S)
  local p = M.ensure(S.project)
  if p.seeded == M.SEED then return false end
  if p.seeded and p.pristine then
    -- made by an earlier version and never edited (its Hoenn dex held every
    -- Pokemon): make them again
    p.national, p.dexes = {}, {}
  elseif p.seeded or #p.national > 0 or #p.dexes > 0 then
    p.seeded = M.SEED
    return false
  end
  if #M.species(S) == 0 then return false end   -- (the game's data is not in yet)
  p.seeded = M.SEED
  M.fill(S, p.national, "all")
  local game = tostring(S.project.game or ""):lower()
  local key = (game:find("fire", 1, true) or game:find("leaf", 1, true)) and "kanto" or "hoenn"
  local name = key == "kanto" and "Kanto" or "Hoenn"
  local regionId
  for _, r in ipairs(require("Gen3Regions").list(S.project)) do
    if tostring(r.name):lower() == key then regionId = r.id end
  end
  local d = M.addDex(S, name, regionId)
  if d then M.fill(S, d.list, key) end
  M.addForRegions(S)
  M.defaultRules(S)
  if p.enabled == nil then
    p.enabled = false
    p.pristine = true
  end
  M.sync(S)
  return true
end

--- The first edit of seeded lists switches them on in the game.
function M.touched(project)
  local p = M.get(project)
  if p and p.pristine then
    p.pristine = nil
    p.enabled = nil
  end
end

-- Rules and rewards ----------------------------------------------------------
--
-- On each dex (`dex.rules`, the National one's in `nationalRules`):
--   basis "caught" | "seen"      what counts towards finishing it
--   skip { species ids }          not needed to finish (they still count)
--   star                          finishing it earns a trainer card star
--   bands { {at, text} }, bandsBy "count" | "percent", completeText
--                                 the rating's own lines (none = the game's)
--   diploma                       the diploma's own words (none = the game's)
--   milestones { {key, at, unit "count" | "percent", by, item, itemIndex,
--     qty, flag, text} }          rewards on the way
-- And on the Pokedex: rateDex ("here", a dex id or "national"), rateGame
-- (the game's own professor follows these rules), countsNational.

M.SPECIALS = { rate = 0xE120, rewards = 0xE121, diploma = 0xE122, count = 0xE123 }
M.PLACEHOLDERS = "{PLAYER} the player, {DEX} the dex, {SEEN} {CAUGHT} {TOTAL} {LEFT}"

function M.rules(project, id)
  local p = M.ensure(project)
  local holder, key
  if id == "national" then holder, key = p, "nationalRules"
  else
    holder, key = M.find(project, id), "rules"
    if not holder then return nil end
  end
  if type(holder[key]) ~= "table" then holder[key] = {} end
  local r = holder[key]
  r.skip = type(r.skip) == "table" and r.skip or {}
  r.bands = type(r.bands) == "table" and r.bands or {}
  r.milestones = type(r.milestones) == "table" and r.milestones or {}
  return r
end

--- Species ids for game National numbers.
function M.idsFor(S, nats)
  local want, out = {}, {}
  for _, n in ipairs(nats) do want[n] = true end
  for _, row in ipairs(M.species(S)) do
    if want[row.nat] then out[#out + 1] = row.id end
  end
  return out
end

local function isFrlg(project)
  local game = tostring(project and project.game or ""):lower()
  return game:find("fire", 1, true) ~= nil or game:find("leaf", 1, true) ~= nil
end

--- The Pokemon each game's own "has them all" check leaves out of the
-- National dex. FireRed / LeafGreen and Emerald: Mew, Lugia, Ho-Oh, Celebi,
-- Jirachi, Deoxys. Ruby / Sapphire (pokeruby/src/pokedex.c:4100): Mew,
-- Chikorita, Celebi, Treecko, Jirachi, Deoxys - and they do want Lugia and
-- Ho-Oh.
M.NATIONAL_SKIP = { 151, 249, 250, 251, 385, 386 }
M.NATIONAL_SKIP_RS = { 151, 152, 251, 252, 385, 386 }
function M.nationalSkip(project)
  local g = tostring(project and project.game or ""):lower()
  if g == "ruby" or g == "sapphire" then return M.NATIONAL_SKIP_RS end
  return M.NATIONAL_SKIP
end

--- The games' own rules, once per project: Kanto needs 150 (not Mew), Hoenn
-- 200 (not Jirachi or Deoxys), National leaves out the ones FireRed's
-- "has them all" leaves out; the game's regional dex earns a star, and on
-- FireRed / LeafGreen the National one too.
function M.defaultRules(S)
  local p = M.ensure(S.project)
  if #M.species(S) == 0 then return false end
  if p.rulesSeeded == 1 then
    -- (made before Ruby / Sapphire had their own National rule: put right if
    -- it is still exactly the old default)
    p.rulesSeeded = 2
    local r = p.nationalRules
    local want = M.nationalSkip(S.project)
    if want ~= M.NATIONAL_SKIP and type(r) == "table" and type(r.skip) == "table" then
      local old, same = M.idsFor(S, M.NATIONAL_SKIP), true
      local have = {}
      for _, id in ipairs(r.skip) do have[id] = true end
      if #old ~= #r.skip then same = false end
      for _, id in ipairs(old) do if not have[id] then same = false end end
      if same then r.skip = M.idsFor(S, want); return true end
    end
    return false
  end
  if p.rulesSeeded then return false end
  p.rulesSeeded = 2
  local function apply(id, name)
    local holder = id == "national" and p.nationalRules or (M.find(S.project, id) or {}).rules
    if type(holder) == "table" then return end
    local r = M.rules(S.project, id)
    if not r then return end
    local key = tostring(name or ""):lower()
    if id == "national" then
      r.skip = M.idsFor(S, M.nationalSkip(S.project))
      r.star = isFrlg(S.project)
    elseif key == "kanto" then
      r.skip = M.idsFor(S, { 151 })
      r.star = isFrlg(S.project)
    elseif key == "hoenn" then
      r.skip = M.idsFor(S, { 385, 386 })
      r.star = not isFrlg(S.project)
    end
  end
  apply("national")
  for _, d in ipairs(p.dexes) do apply(d.id, d.name) end
  return true
end

local function nextKey(p)
  p.nextKey = (tonumber(p.nextKey) or 0) + 1
  return p.nextKey
end

function M.addMilestone(S, id)
  local r = M.rules(S.project, id)
  if not r then return nil end
  local last = r.milestones[#r.milestones]
  local m = { key = nextKey(M.ensure(S.project)), at = last and (tonumber(last.at) or 0) + 10 or 10,
    unit = last and last.unit or "count", qty = 1 }
  r.milestones[#r.milestones + 1] = m
  return m
end

function M.addBand(S, id)
  local r = M.rules(S.project, id)
  if not r then return nil end
  local last = r.bands[#r.bands]
  local band = { at = last and (tonumber(last.at) or 0) + 10 or 0, text = "" }
  r.bands[#r.bands + 1] = band
  return band
end

--- Keep the item numbers of rewards (the export has only the project to go on).
function M.syncItems(S)
  local p = M.get(S.project)
  if not p then return end
  local ItemPicker = require("ItemPicker")
  local function each(r)
    for _, m in ipairs(type(r) == "table" and r.milestones or {}) do
      if m.item then m.itemIndex = ItemPicker.indexForId(S, m.item) or m.itemIndex end
    end
  end
  each(p.nationalRules)
  for _, d in ipairs(p.dexes or {}) do each(d.rules) end
end

-- Looks ------------------------------------------------------------------------
--
-- `p.look` is the default for every dex; `dex.look` (`p.nationalLook`) only
-- holds what that dex changes. A look:
--   tint "#RRGGBB", tintAmount 0-100     colour the screens' art
--   swaps { {from "#RRGGBB", to} }        swap exact colours of the art (max 8)
--   art { [piece] = "assets/pokedex/..png" } the mod's own pictures
--   words { [key] = text }                own wording
--   numbers "dex" | "national", digits 3 | 4, listBall, listTypes,
--   entrySize, entryFootprint (false = hidden)

M.ART = {
  { key = "frlg_contents", label = "FR/LG contents and list page", size = "240 x 160" },
  { key = "frlg_entry", label = "FR/LG entry card", size = "240 x 160" },
  { key = "frlg_area", label = "FR/LG area and size card", size = "240 x 160" },
  { key = "rse_list_back", label = "R/S/E list page, behind the list", size = "256 x 256 (240 x 160 shows)" },
  { key = "rse_list_frame", label = "R/S/E list page, frame over the list", size = "256 x 256, see-through where the list shows" },
  { key = "rse_entry", label = "R/S/E entry page", size = "256 x 256 (240 x 160 shows)" },
}
M.WORDS = {
  { key = "listTitle", label = "List title", games = "FR/LG", hint = "POKeMON LIST" },
  { key = "contentsTitle", label = "Contents page title", games = "FR/LG", hint = "TABLE OF CONTENTS" },
  { key = "seen", label = "'Seen'", games = "FR/LG", hint = "SEEN" },
  { key = "owned", label = "'Owned'", games = "FR/LG", hint = "OWNED" },
  { key = "unseen", label = "Name of an unseen Pokemon", games = "all", hint = "-----" },
  { key = "category", label = "Category word", games = "FR/LG, Emerald", hint = "POKeMON" },
  { key = "unseenCategory", label = "Category of an unseen one", games = "Emerald", hint = "????? POKeMON" },
}
M.TOGGLES = {
  { key = "numbers", label = "Numbers shown", values = { "dex", "national" }, labels = { dex = "The dex's own", national = "National" } },
  { key = "digits", label = "Number digits", values = { 3, 4 }, labels = { [3] = "3 (001)", [4] = "4 (0001)" } },
  { key = "listBall", label = "Caught ball on the list", values = { true, false }, labels = { [true] = "Shown", [false] = "Hidden" } },
  { key = "listTypes", label = "Types (FR/LG)", games = "FR/LG", values = { true, false }, labels = { [true] = "Shown", [false] = "Hidden" } },
  { key = "entrySize", label = "Height and weight", values = { true, false }, labels = { [true] = "Shown", [false] = "Hidden" } },
  { key = "entryFootprint", label = "Footprint", values = { true, false }, labels = { [true] = "Shown", [false] = "Hidden" } },
}
M.TOGGLE_DEFAULTS = { numbers = "dex", digits = 3, listBall = true, listTypes = true, entrySize = true, entryFootprint = true }

-- Which game's Pokedex screens the dex uses ---------------------------------
--
-- A FireRed / LeafGreen game normally has FR/LG's Pokedex screens and an
-- Emerald one Emerald's. With the other game's region loaded (GAME PATCHES >
-- Emerald Maps / FireRed Maps) the other game's screens can be used
-- instead, drawn from that game's own files on the player's machine.
-- gen3Pokedex.style = "frlg" | "rse" (nil: the game's own).

--- "frlg" or "rse": the screens of the project's own game.
function M.hostFamily(project)
  local g = tostring((project or {}).game or (project or {}).version or ""):lower()
  if g == "emerald" or g == "ruby" or g == "sapphire" then return "rse" end
  return "frlg"
end

--- Is the other game's region loaded (so its screens can be used)?
function M.otherLoaded(project)
  local ok, Link = pcall(require, "Gen3Link")
  return ok and type(Link) == "table" and Link.enabled(project) == true
end

--- The screens the dex uses: "frlg" or "rse".
function M.family(project)
  local host = M.hostFamily(project)
  local p = M.get(project)
  local want = p and p.style
  if (want == "frlg" or want == "rse") and want ~= host and M.otherLoaded(project) then return want end
  return host
end

function M.setStyle(project, family)
  local p = M.ensure(project)
  p.style = (family ~= M.hostFamily(project)) and family or nil
end

--- Is a look / page option for these screens? Options are tagged by the
-- family they belong to; untagged ones are for both.
M.ART_FAMILY = { frlg_contents = "frlg", frlg_entry = "frlg", frlg_area = "frlg",
  rse_list_back = "rse", rse_list_frame = "rse", rse_entry = "rse" }
function M.forFamily(family, games)
  games = tostring(games or "all")
  if games == "all" then return true end
  if family == "frlg" then return games:find("FR/LG", 1, true) ~= nil end
  return games:find("Emerald", 1, true) ~= nil or games:find("R/S/E", 1, true) ~= nil
end

--- The screens in use, more exactly: "frlg", "emerald" (Emerald's, also what
-- a FireRed / LeafGreen game borrows) or "rs" (Ruby's and Sapphire's own,
-- which keep their words in their own place: a few options don't reach them).
function M.screens(project)
  local fam = M.family(project)
  if fam == "frlg" then return "frlg" end
  local g = tostring((project or {}).game or ""):lower()
  if (g == "ruby" or g == "sapphire") and M.hostFamily(project) == "rse" then return "rs" end
  return "emerald"
end

--- Is an option (tagged with the games it works on) for this project's screens?
function M.shown(project, games)
  games = tostring(games or "all")
  if games == "all" then return true end
  local kind = M.screens(project)
  if kind == "frlg" then return games:find("FR/LG", 1, true) ~= nil end
  if games:find("R/S/E", 1, true) then return true end
  if kind == "emerald" then return games:find("Emerald", 1, true) ~= nil end
  return games:find("R/S", 1, true) ~= nil
end

--- The look being edited: "default" (every dex), "national" or a dex id.
function M.look(project, scope)
  local p = M.ensure(project)
  local holder, key
  if scope == "default" then holder, key = p, "look"
  elseif scope == "national" then holder, key = p, "nationalLook"
  else
    holder, key = M.find(project, scope), "look"
    if not holder then return nil end
  end
  if type(holder[key]) ~= "table" then holder[key] = {} end
  local lk = holder[key]
  lk.art = type(lk.art) == "table" and lk.art or {}
  lk.words = type(lk.words) == "table" and lk.words or {}
  return lk
end

function M.hex(text)
  local h = tostring(text or ""):match("^%s*#?(%x%x%x%x%x%x)%s*$")
  if not h then return nil end
  return { tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16) }
end

--- Copy a PNG the modder picked into the mod (assets/pokedex/).
function M.importArt(S, scope, piece, picked, stage)
  local IO = require("ModIO")
  local bytes, err = IO.readText(picked)
  if not bytes then return nil, err end
  local ok = pcall(function() return love.image.newImageData(love.filesystem.newFileData(bytes, "art.png")) end)
  if not ok then return nil, "That isn't a PNG picture" end
  assert(IO.ensureDirectory(S.path .. "/assets/pokedex"))
  local name = (tostring(scope) .. "_" .. tostring(piece)):gsub("[^%w_-]", "_")
  local rel = IO.uniqueAssetPath(S.path, "assets/pokedex/" .. name .. ".png")
  local saved, why = IO.writeText(S.path .. "/" .. rel, bytes)
  if not saved then return nil, why end
  local lk = M.lookStage(S.project, scope, stage)
  lk.art[piece] = rel
  return rel
end

-- Before and after the National dex ------------------------------------------
--
-- Both games colour the Pokedex by whether the player has the National dex
-- (FR/LG: Kanto's palette, then National's; R/S/E: Hoenn's, then National's).
-- A look's colours and pictures are for before; `look.after` holds them for
-- after (the National dex itself only has after):
--   tint, tintAmount, swaps, art       as above, for after
--   regional = true                    the dex's own (Kanto / Hoenn) colours
--                                      underneath, not the game's National ones
--   from = dex id                      the dex it was copied from (for the editor)
--   game = true                        a dex's own: the game's National colours,
--                                      not "Every dex"'s after
-- No `after`: the game's National colours (a dex's own: "Every dex"'s after).

M.STAGE_KEYS = { "tint", "tintAmount", "swaps", "art" }

local function copyOf(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copyOf(x) end
  return out
end

--- Looks made before there were two stages kept their colours at both: they
-- still do (their after is a copy). The National dex's colours were always
-- after: they move there.
function M.stageLooks(p)
  p.looksStaged = 1
  local function has(lk)
    if type(lk) ~= "table" then return false end
    for _, k in ipairs(M.STAGE_KEYS) do
      local v = lk[k]
      if v ~= nil and not (type(v) == "table" and next(v) == nil) then return true end
    end
    return false
  end
  local function keepBoth(lk)
    if has(lk) and lk.after == nil then
      local after = {}
      for _, k in ipairs(M.STAGE_KEYS) do after[k] = copyOf(lk[k]) end
      lk.after = after
    end
  end
  keepBoth(p.look)
  for _, d in ipairs(p.dexes or {}) do keepBoth(d.look) end
  local nl = p.nationalLook
  if has(nl) and nl.after == nil then
    local after = {}
    for _, k in ipairs(M.STAGE_KEYS) do after[k], nl[k] = nl[k], nil end
    nl.after = after
  end
end

--- The colours and pictures being edited: a look's before ("before") or its
-- after ("after"). The National dex only has after.
function M.lookStage(project, scope, stage)
  local lk = M.look(project, scope)
  if not lk then return nil end
  if scope == "national" then stage = "after" end
  if stage ~= "after" then return lk end
  if type(lk.after) ~= "table" then lk.after = {} end
  lk.after.art = type(lk.after.art) == "table" and lk.after.art or {}
  return lk.after
end

--- A dex's colours and pictures before the National dex, with "Every dex"'s
-- under them: what it looks like.
function M.beforeOf(project, dexId)
  local def = M.look(project, "default")
  local own = dexId ~= "default" and M.look(project, dexId) or nil
  local out = { art = {} }
  for _, k in ipairs({ "tint", "tintAmount", "swaps" }) do
    local v = own and own[k]
    if v == nil or (type(v) == "table" and next(v) == nil) then v = def[k] end
    out[k] = copyOf(v)
  end
  for _, src in ipairs({ def, own or {} }) do
    for k, v in pairs(type(src.art) == "table" and src.art or {}) do out.art[k] = v end
  end
  return out
end

--- After the National dex, look like a dex does before it: its colours
-- underneath, its tint, swaps and pictures.
function M.copyStage(project, scope, fromId)
  local lk = M.look(project, scope)
  if not lk then return nil end
  local after = M.beforeOf(project, fromId)
  after.regional, after.from = true, fromId
  lk.after = after
  return after
end

--- After the National dex: the game's own National colours and pictures.
function M.clearStage(project, scope)
  local lk = M.look(project, scope)
  if not lk then return nil end
  lk.after = (scope ~= "default") and { game = true, art = {} } or nil
  return lk.after
end

local compileLook
local function compileStage(st)
  if type(st) ~= "table" then return nil end
  local out = compileLook(st)
  out.regional = st.regional == true or nil
  out.game = st.game == true or nil
  return out
end

compileLook = function(lk)
  if type(lk) ~= "table" then return nil end
  local out = { words = {}, art = {}, swaps = {} }
  out.tint = M.hex(lk.tint)
  out.tintAmount = tonumber(lk.tintAmount)
  for _, sw in ipairs(type(lk.swaps) == "table" and lk.swaps or {}) do
    local f, t = M.hex(sw.from), M.hex(sw.to)
    if f and t and #out.swaps < 8 then out.swaps[#out.swaps + 1] = { from = f, to = t } end
  end
  for k, v in pairs(type(lk.art) == "table" and lk.art or {}) do
    if type(v) == "string" and v:match("^assets/") and not v:find("..", 1, true) then out.art[k] = v end
  end
  for k, v in pairs(type(lk.words) == "table" and lk.words or {}) do
    if type(v) == "string" and v ~= "" then out.words[k] = v end
  end
  for _, t in ipairs(M.TOGGLES) do
    if lk[t.key] ~= nil then out[t.key] = lk[t.key] end
  end
  if #out.swaps == 0 then out.swaps = nil end
  if type(lk.after) == "table" then out.after = compileStage(lk.after) end
  return out
end
M.compileLook = compileLook

-- Entry pages (step 4) --------------------------------------------------------
--
-- Pages after the game's own on a Pokemon's entry. Each piece of a page is
-- shown once the Pokemon is seen, once it is caught, or never. Settings are
-- per dex with a default, like the look: `gen3Pokedex.pages` (every dex),
-- `nationalPages`, a dex's `pages`. Each holds
--   on    { [page] = false }          a page switched off (nil = the default)
--   show  { [piece] = "seen" | "caught" | "off" }
--   words { [key] = text }            page titles and the R/S/E hint

M.PAGES = {
  { key = "stats", label = "Base stats", items = {
    { key = "types", label = "Types", default = "seen" },
    { key = "stats", label = "Base stats", default = "caught" },
    { key = "total", label = "Stat total", default = "caught" },
    { key = "abilities", label = "Abilities", default = "caught" },
  } },
  { key = "moves", label = "Moves", items = {
    { key = "level", label = "Level-up moves", default = "caught" },
    { key = "tm", label = "TM and HM moves", default = "caught" },
    { key = "tutor", label = "Tutor moves", default = "caught" },
    { key = "egg", label = "Egg moves", default = "caught" },
  } },
  { key = "evolutions", label = "Evolutions", items = {
    { key = "evoFrom", label = "What it evolves from", default = "seen" },
    { key = "evoInto", label = "What it evolves into", default = "seen" },
    { key = "evoHow", label = "How (level, stone, trade...)", default = "caught" },
  } },
  { key = "forms", label = "Forms", items = {
    { key = "formNames", label = "Its forms", default = "seen" },
    { key = "formCaught", label = "Which forms are caught", default = "seen" },
  } },
  { key = "where", label = "Where to find", items = {
    { key = "whereMap", label = "Maps", default = "seen" },
    { key = "whereMethod", label = "Grass, surf, rock smash or rod", default = "seen" },
    { key = "whereTime", label = "Time of day", default = "caught" },
    { key = "whereSeason", label = "Season", default = "caught" },
    { key = "whereRate", label = "How rare (%)", default = "caught" },
    { key = "whereArea", label = "Area map", games = "FR/LG", default = "seen" },
  } },
}
M.SHOWS = { "off", "seen", "caught" }
M.SHOW_LABELS = { off = "Hidden", seen = "Once seen", caught = "Once caught" }
M.PAGE_WORDS = {
  { key = "titleStats", label = "Base stats title", hint = "BASE STATS" },
  { key = "titleMoves", label = "Moves title", hint = "MOVES" },
  { key = "titleEvolutions", label = "Evolutions title", hint = "EVOLUTION" },
  { key = "titleForms", label = "Forms title", hint = "FORMS" },
  { key = "titleWhere", label = "Where to find title", hint = "WHERE TO FIND" },
  { key = "whereNone", label = "Not in the wild", hint = "NOT FOUND IN THE WILD" },
  { key = "pagesHint", label = "How to open them", games = "R/S/E", hint = "SELECT: MORE" },
}

-- A scope's page settings (scope "default", "national" or a dex id)
function M.pages(project, scope)
  local p = M.ensure(project)
  local holder, key
  if scope == "default" then holder, key = p, "pages"
  elseif scope == "national" then holder, key = p, "nationalPages"
  else
    holder, key = M.find(project, scope), "pages"
    if not holder then return nil end
  end
  if type(holder[key]) ~= "table" then holder[key] = {} end
  local pg = holder[key]
  pg.on = type(pg.on) == "table" and pg.on or {}
  pg.show = type(pg.show) == "table" and pg.show or {}
  pg.words = type(pg.words) == "table" and pg.words or {}
  return pg
end

local SHOW_OK = { off = true, seen = true, caught = true }
local function compilePages(pg)
  if type(pg) ~= "table" then return nil end
  local out = { on = {}, show = {}, words = {} }
  local hint = type(pg.on) == "table" and pg.on.hint
  if hint == true or hint == false then out.on.hint = hint end
  for _, page in ipairs(M.PAGES) do
    local v = type(pg.on) == "table" and pg.on[page.key]
    if v == true or v == false then out.on[page.key] = v end
    for _, item in ipairs(page.items) do
      local m = type(pg.show) == "table" and pg.show[item.key]
      if SHOW_OK[m] then out.show[item.key] = m end
    end
  end
  for _, wd in ipairs(M.PAGE_WORDS) do
    local v = type(pg.words) == "table" and pg.words[wd.key]
    if type(v) == "string" and v ~= "" then out.words[wd.key] = v end
  end
  if not next(out.on) and not next(out.show) and not next(out.words) then return nil end
  return out
end
M.compilePages = compilePages

-- In the game -----------------------------------------------------------------

function M.used(project)
  local p = M.get(project)
  if not p or p.enabled == false then return false end
  if #(p.national or {}) > 0 then return true end
  for _, d in ipairs(p.dexes or {}) do
    if #(d.list or {}) > 0 then return true end
  end
  return false
end

--- What the game side gets: species numbers only.
function M.compile(project)
  if not M.used(project) then return nil end
  local p = M.get(project)
  local Regions = require("Gen3Regions")
  local function indexOf(id)
    local g = project.gen3 and project.gen3.pokemon and project.gen3.pokemon[id]
    if type(g) == "table" and tonumber(g.index) then return tonumber(g.index) end
    local w = project.pokemon and project.pokemon[id]
    if type(w) == "table" and tonumber(w.index) then return tonumber(w.index) end
    return tonumber((p.index or {})[id])
  end
  local function numbers(list)
    local out = {}
    for _, id in ipairs(list or {}) do
      local index = indexOf(id)
      if index then out[#out + 1] = index end
    end
    return out
  end
  local function rulesOf(r)
    r = type(r) == "table" and r or {}
    local out = { basis = r.basis, star = r.star == true, bandsBy = r.bandsBy, completeText = r.completeText,
      diploma = r.diploma, skip = numbers(r.skip), bands = {}, milestones = {} }
    for _, band in ipairs(r.bands or {}) do
      if tonumber(band.at) and type(band.text) == "string" and band.text ~= "" then
        out.bands[#out.bands + 1] = { at = tonumber(band.at), text = band.text }
      end
    end
    for i, m in ipairs(r.milestones or {}) do
      if tonumber(m.at) then
        out.milestones[#out.milestones + 1] = { key = m.key or i, at = tonumber(m.at), unit = m.unit, by = m.by,
          item = tonumber(m.itemIndex), qty = tonumber(m.qty), flag = tonumber(m.flag), text = m.text }
      end
    end
    return out
  end
  local cfg = {
    style = (M.family(project) ~= M.hostFamily(project)) and M.family(project) or nil,
    national = numbers(p.national), nationalName = p.nationalName or "National",
    nationalUnlock = p.nationalUnlock or "game", nationalFlag = tonumber(p.nationalFlag),
    nationalRules = rulesOf(p.nationalRules), rateDex = p.rateDex or "here", rateGame = p.rateGame ~= false,
    countsNational = p.countsNational ~= false,
    look = compileLook(p.look), nationalLook = compileLook(p.nationalLook), looksStaged = 1,
    pages = compilePages(p.pages), nationalPages = compilePages(p.nationalPages),
    dexes = {},
  }
  -- Forms, for the Forms page: the family's rows in order (the first is the
  -- Pokemon itself)
  for parent, family in pairs(project.gen3Forms or {}) do
    local base = indexOf(parent)
    local rows = {}
    for i, row in ipairs(type(family) == "table" and family.forms or {}) do
      local index = i == 1 and base or indexOf(row.species)
      if index then rows[#rows + 1] = { index = index, name = tostring(row.name or "") } end
    end
    if base and #rows > 1 then
      cfg.forms = cfg.forms or {}
      cfg.forms[base] = rows
    end
  end
  for _, d in ipairs(p.dexes or {}) do
    local region = d.regionId and Regions.find(project, d.regionId) or nil
    local unlock = d.unlock or "always"
    if unlock == "visit" and not region then unlock = "always" end
    cfg.dexes[#cfg.dexes + 1] = {
      key = d.id, name = d.name, list = numbers(d.list), unlock = unlock, flag = tonumber(d.flag),
      prefixes = region and region.prefixes or {}, include = region and region.include or {},
      exclude = region and region.exclude or {}, rules = rulesOf(d.rules), look = compileLook(d.look),
      pages = compilePages(d.pages),
    }
  end
  return cfg
end

function M.emit(project, encode, out)
  local cfg = M.compile(project)
  if not cfg then return end
  -- (in a function of its own: a long National list must not count against
  -- the entry point's limits)
  out[#out + 1] = "do local function applyDexLists()\nlocal dexLists=(function()\n"
    .. assert(love.filesystem.read("tools/content-editor/Gen3PokedexRuntime.lua"), "Gen3PokedexRuntime.lua missing")
    .. "\nend)()\ndexLists.install(mod," .. encode(cfg) .. ")\nend; applyDexLists() end"
end

return M
