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
  for _, d in ipairs(p.dexes or {}) do note(d.list) end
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
  if ok and type(EngineDex) == "table" and type(EngineDex.regionalMax) == "function" then
    local okN, n = pcall(EngineDex.regionalMax, S.project and S.project.game)
    n = okN and tonumber(n) or nil
    if n and n >= 100 and n < 386 then return n end
  end
  return M.HOENN_SIZE
end

--- Hoenn's own order (number -> National number), from the game's cache when
-- the open game has one (Ruby / Sapphire / Emerald).
function M.hoennOrder(S)
  local read = S.data and S.data._gen3Read
  if type(read) ~= "function" then return nil end
  local ok, bytes = pcall(read, "data/generated/gba/pokemon/pokedex/regional.lua")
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
  local cfg = {
    national = numbers(p.national), nationalName = p.nationalName or "National",
    nationalUnlock = p.nationalUnlock or "game", nationalFlag = tonumber(p.nationalFlag),
    dexes = {},
  }
  for _, d in ipairs(p.dexes or {}) do
    local region = d.regionId and Regions.find(project, d.regionId) or nil
    local unlock = d.unlock or "always"
    if unlock == "visit" and not region then unlock = "always" end
    cfg.dexes[#cfg.dexes + 1] = {
      key = d.id, name = d.name, list = numbers(d.list), unlock = unlock, flag = tonumber(d.flag),
      prefixes = region and region.prefixes or {}, include = region and region.include or {},
      exclude = region and region.exclude or {},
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
