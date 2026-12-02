-- POKEDEX tab > Try it: the game's own Pokedex screen with the mod's dexes,
-- run in the editor on a pretend save. No game and no scripts: the rating,
-- rewards and diploma are worked out the way the game would work them out.
--
-- The mod's Pokedex code (Gen3PokedexRuntime) changes the game's screen
-- modules when it is installed. Here those changes, and the screens' own
-- state, only exist while the preview steps or draws: every module it
-- touches is swapped in for that moment and swapped back after, so the rest
-- of the editor (UI > Pokedex, the fonts) never sees them.

local M = {}

M.RUNTIME = "tools/content-editor/Gen3PokedexRuntime.lua"

-- Only the game's script actions and trainer card use these, and the
-- preview leaves both out.
local SKIP = {
  ["src.core.game3.scripting.natives"] = true,
  ["src.core.game3.scripting.stdscripts"] = true,
  ["src.ui.game3.trainer_card"] = true,
}
-- Modules that keep state of their own while the preview runs.
local STATEFUL = {
  "src.ui.game3.stack", "src.ui.game3.pokedex", "src.ui.game3.pokedex_chrome",
  "src.ui.game3.rse.pokedex", "src.ui.game3.rse.pokedex_list", "src.ui.game3.rse.pokedex_gfx",
  "src.ui.game3.diploma", "src.ui.game3.rs.diploma", "src.ui.game3.message",
  "src.core.game3.field", "src.core.game3.pokemon", "src.core.game3.audio",
}
local MUTED = { "playSe", "setSePan", "stopSe", "playCry", "stopCry", "playBgm", "playMusic", "fadeOutBgm" }

-- Keys while the preview has the keyboard (Escape lets go of it, so Start
-- is Enter here). The buttons under the screen do the same.
M.KEYS = {
  up = "up", w = "up", down = "down", s = "down", left = "left", a = "left", right = "right", d = "right",
  z = "a", space = "a", x = "b", backspace = "b", ["return"] = "start", kpenter = "start",
  tab = "select", rshift = "select", lshift = "select", q = "l", lctrl = "l", e = "r", rctrl = "r",
}
M.KEY_HELP = "Arrows move, Z = A, X = B, Enter = Start, Tab = Select, Q / E = L / R. Esc lets go."
-- The preview runs on these pages of the POKEDEX tab (Rules and Rewards on
-- the test save, the others on the showcase one).
M.PAGES = { entries = true, rules = true, rewards = true, pages = true, look = true, try = true }
M.TEST_PAGES = { rules = true, rewards = true, try = true }
M.STEP = 1 / 60

local unpackAll = table.unpack or unpack

local function copyOf(t)
  local c = {}
  for k, v in next, t do c[k] = v end
  return c
end
local function fill(t, from)
  for k in next, t do
    if from[k] == nil then rawset(t, k, nil) end
  end
  for k, v in next, from do rawset(t, k, v) end
end

-- Every module the runtime asks for by name.
function M.requires(src)
  local out, seen = {}, {}
  local function add(name)
    if not seen[name] then seen[name] = true; out[#out + 1] = name end
  end
  for name in tostring(src):gmatch('require%s*,%s*"([%w_%.]+)"') do add(name) end
  for name in tostring(src):gmatch('require%s*%(%s*"([%w_%.]+)"%s*%)') do add(name) end
  return out
end

-- The other family's screens are left alone (a FireRed project has no
-- Emerald screens to load, and the other way round).
local FRLG_ONLY = { ["src.ui.game3.pokedex"] = true, ["src.ui.game3.pokedex_chrome"] = true,
  ["src.core.game3.pokedex_rating"] = true }
function M.wanted(name, family)
  if family == "rse" then return not FRLG_ONLY[name] end
  return not (name:find("^src%.ui%.game3%.rse%.") or name:find("^src%.ui%.game3%.rs%.")
    or name:find("^src%.core%.game3%.profiles%.rs%.") or name:find("_rs_", 1, true) or name:find("_rse$"))
end

-- Run `fn` with the preview's modules swapped in.
local function scoped(p, fn, ...)
  if p.inside then return fn(...) end
  local outside = {}
  for _, t in ipairs(p.W) do
    outside[t] = copyOf(t)
    fill(t, p.copy[t])
  end
  p.inside = true
  local res = { xpcall(fn, debug.traceback, ...) }
  p.inside = false
  for _, t in ipairs(p.W) do
    p.copy[t] = copyOf(t)
    fill(t, outside[t])
  end
  if not res[1] then
    p.error = tostring(res[2])
    return nil
  end
  return unpackAll(res, 2)
end
M.scoped = scoped

function M.newSession(game, name)
  local Dex = require("src.core.game3.dex")
  local s = { version = game, name = name or "PLAYER", playerName = name or "PLAYER", gender = 0,
    dex = Dex.new(), flags = {}, vars = {}, modData = {} }
  s.store = s
  return s
end

-- What the game side is given (nil = the dexes are not used in the game).
-- `forced`: the same lists as if they were used, for the test bench.
function M.config(project, forced)
  local Pokedex = require("Gen3Pokedex")
  local dex = Pokedex.get(project)
  if not dex then return nil end
  if not forced then return Pokedex.compile(project) end
  local enabled = dex.enabled
  dex.enabled = true
  local ok, cfg = pcall(Pokedex.compile, project)
  dex.enabled = enabled
  return ok and cfg or nil
end

local function signature(cfg, game)
  if not cfg then return "off:" .. tostring(game) end
  return tostring(game) .. ":" .. require("ModWriter").encodeLua(cfg)
end
-- The parts of the settings a running preview can take on the spot (looks,
-- entry pages, forms) and the rest (lists, rules: start again).
local TUNE = { look = true, nationalLook = true, pages = true, nationalPages = true, forms = true }
function M.split(cfg)
  if type(cfg) ~= "table" then return nil, nil end
  local list, tune = { dexes = {} }, { dexes = {} }
  for k, v in pairs(cfg) do
    if TUNE[k] then tune[k] = v elseif k ~= "dexes" then list[k] = v end
  end
  for i, d in ipairs(cfg.dexes or {}) do
    local l = {}
    for k, v in pairs(d) do if k ~= "look" and k ~= "pages" then l[k] = v end end
    list.dexes[i] = l
    tune.dexes[i] = { key = d.key, look = d.look, pages = d.pages }
  end
  return list, tune
end

-- The project's own Pokedex entries (category, height, weight, description),
-- the way the game takes them: [species number] = row.
M.ENTRIES = "pokemon/pokedex/entries.lua"
function M.entryRows(S)
  local rows = {}
  for _, rec in pairs((S.project and S.project.pokemon) or {}) do
    if type(rec) == "table" and tonumber(rec.index) and type(rec.dexEntry) == "table" then
      rows[tonumber(rec.index)] = { category = rec.dexEntry.kind, height = rec.dexEntry.height, weight = rec.dexEntry.weight }
    end
  end
  for index, text in pairs((S.project and S.project.gen3DexText) or {}) do
    if tonumber(index) and type(text) == "string" then
      local row = rows[tonumber(index)] or {}
      row.description, row.description2 = text, text
      rows[tonumber(index)] = row
    end
  end
  return rows
end
function M.mergeEntries(pack, rows)
  local out = {}
  if type(pack) == "table" then
    for k, v in next, pack do out[k] = v end
    setmetatable(out, getmetatable(pack))
  end
  for index, row in pairs(rows or {}) do
    local e = {}
    for k, v in pairs(out[index] or out[0] or {}) do e[k] = v end
    for k, v in pairs(row) do e[k] = v end
    out[index] = e
  end
  return out
end

-- The game's screens for a game id: the Pokedex module and the family.
function M.screenFor(game)
  local okP, Profile = pcall(require, "src.core.game3.profile")
  local row = okP and Profile.of(game) or nil
  local family = type(row) == "table" and row.family or "frlg"
  local path = type(row) == "table" and type(row.ui) == "table" and type(row.ui.screens) == "table"
    and row.ui.screens.pokedex or nil
  if not path then path = family == "rse" and "src.ui.game3.rse.pokedex" or "src.ui.game3.pokedex" end
  return path, family
end

-- Names for Pokemon the game's data has no name for (the mod's new ones).
local function projectNames(project)
  local out = {}
  for _, rec in pairs((project and project.pokemon) or {}) do
    if type(rec) == "table" and tonumber(rec.index) and type(rec.name) == "string" then
      out[tonumber(rec.index)] = rec.name:upper()
    end
  end
  return out
end

-- The picture the editor shows for a Pokemon the game's data has none of (a
-- new one): the mod's own art, fitted into the game's 64 x 64.
function M.projectPic(S, cacheTable, species, shiny)
  species = tonumber(species)
  if not species then return nil end
  local key = species .. (shiny and ":shiny" or "")
  if cacheTable[key] ~= nil then return cacheTable[key] or nil end
  cacheTable[key] = false
  local mon
  for _, bag in ipairs({ (S.project or {}).pokemon or {}, (S.data or {}).pokemon or {} }) do
    for id, rec in pairs(bag) do
      if type(rec) == "table" and tonumber(rec.index) == species then
        mon = rec.id and rec or setmetatable({ id = id }, { __index = rec })
        break
      end
    end
    if mon then break end
  end
  if not mon then return nil end
  local field = shiny and "spriteShinyFront" or "spriteFront"
  local path
  local okA, Art = pcall(require, "ModPokemonArt")
  if okA and type(Art.path) == "function" then
    local ok, v = pcall(Art.path, S, mon, field)
    if ok then path = v end
  end
  if not path and type(mon[field]) == "string" and mon[field] ~= "" then path = mon[field] end
  if not path then
    local okF, Forms = pcall(require, "Gen3Forms")
    if okF and type(Forms.spritePath) == "function" then
      local ok, v = pcall(Forms.spritePath, mon, false, shiny, S)
      if ok then path = v end
    end
  end
  if not path then return nil end
  local okP, Prev = pcall(require, "Preview")
  local okI, img = false, nil
  if okP and type(Prev.image) == "function" then okI, img = pcall(Prev.image, S, path) end
  if not (okI and img and img.getWidth) then return nil end
  local ok, entry = pcall(function()
    local w, h = img:getWidth(), img:getHeight()
    local sc = math.min(64 / w, 64 / h)
    local c = love.graphics.newCanvas(64, 64)
    c:setFilter("nearest", "nearest")
    love.graphics.push("all")
    love.graphics.setCanvas(c)
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setShader()
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(img, math.floor((64 - w * sc) / 2), math.floor((64 - h * sc) / 2), 0, sc, sc)
    love.graphics.pop()
    return { image = c, w = 64, h = 64 }
  end)
  if ok and entry then cacheTable[key] = entry end
  return cacheTable[key] or nil
end

local function quiet(Pokemon, names, S, pics)
  local name = Pokemon.name
  if name then
    Pokemon.name = function(sp, ...)
      local ok, v = pcall(name, sp, ...)
      if ok and v then return v end
      return names[tonumber(sp) or -1] or "?????"
    end
  end
  local types = Pokemon.types
  if types then
    Pokemon.types = function(...)
      local ok, a, b = pcall(types, ...)
      if ok and a then return a, b end
      return { 0, 0 }
    end
  end
  for _, key in ipairs({ "dexFrontPic", "dexIcon", "frontPic" }) do
    local f = Pokemon[key]
    if f then
      Pokemon[key] = function(...)
        local ok, a, b = pcall(f, ...)
        if ok and a then return a, b end
        -- (new Pokemon: the mod's own art)
        if key == "frontPic" and S and pics then
          local species, _, shiny = ...
          return M.projectPic(S, pics, species, shiny)
        end
        return nil
      end
    end
  end
end

-- "Where to find" in the editor: the project's own encounter tables and its
-- lists by time of day and season (the game reads its own).
function M.whereSource(S)
  local project, data = S.project or {}, S.data or {}
  pcall(function() require("Gen3ContentAdapter").prepare(S) end)
  local tables = {}
  for id, rec in pairs(data.encounters or {}) do tables[id] = rec end
  for id, rec in pairs(project.encounters or {}) do tables[id] = rec end
  local index = {}
  for _, bag in ipairs({ data.pokemon or {}, project.pokemon or {} }) do
    for id, rec in pairs(bag) do
      if type(rec) == "table" and tonumber(rec.index) then index[id] = tonumber(rec.index) end
    end
  end
  local lists = {}
  local okD, DN = pcall(require, "Gen3DayNight")
  if okD and type(DN) == "table" then
    local okE, enc = pcall(DN.compileEncounters, project)
    lists.encounters = okE and enc or {}
    local on = select(2, pcall(DN.encountersEnabled, project)) == true
    if on then
      local okC, cry = pcall(DN.compileCrystal, project)
      lists.crystal = okC and cry or {}
      lists.allDay = ((project.gen3DayNight or {}).allDay) or {}
    end
  end
  return { tables = tables, lists = lists, speciesNum = function(id) return index[id] or tonumber(id) end }
end

-- A map id the runtime reads as being in dex `d`'s region.
function M.mapFor(d)
  if type(d) ~= "table" then return "PREVIEW_NOWHERE" end
  if type(d.include) == "table" and type(d.include[1]) == "string" then return d.include[1] end
  if type(d.prefixes) == "table" and type(d.prefixes[1]) == "string" then return d.prefixes[1] .. "PREVIEW" end
  return nil
end

local function fire(p, name, ...)
  for _, fn in ipairs((p.handlers or {})[name] or {}) do fn(...) end
end

-- Open the Pokedex again (after a change that decides which dexes it has).
local function clearScreens(p)
  local Stack = require("src.ui.game3.stack")
  Stack._layers = {}
  local Rse = package.loaded["src.ui.game3.rse.pokedex"]
  if p.family == "rse" and type(Rse) == "table" and type(Rse.reset) == "function" then
    -- (also drops the entries it read, so the project's own are read again)
    Rse.reset()
  elseif type(Rse) == "table" and type(Rse.Host) == "table" then
    Rse.Host._s, Rse.Host._step = nil, nil
  end
  local Gfx = package.loaded["src.ui.game3.rse.pokedex_gfx"]
  if Gfx and Gfx.resetSprites then Gfx.resetSprites() end
  Stack._layers = {}
end

function M.open(p)
  if not p or p.error then return end
  p.closed, p.showing, p.entrySp, p.following = false, "dex", nil, nil
  scoped(p, function()
    clearScreens(p)
    if p.tools then fire(p, "map.entered", { mapId = p.standing or "PREVIEW_NOWHERE" }) end
    local Screen = require(p.screen)
    Screen.show(p.session.dex, { session = p.session })
  end)
end

-- One Pokemon's entry page, as the player sees it once it is seen ("seen")
-- or caught ("caught"): the pretend save is set to match, and the Pokedex is
-- opened on that Pokemon from the dex's own list (`dexKey`, if the player has
-- it), so A goes on through its pages too. If it can't be reached from a
-- list, the page the game shows after a catch stands in.
function M.showEntry(p, species, view, dexKey)
  species = tonumber(species)
  if not p or p.error or not p.ready or not species then return end
  view = view == "seen" and "seen" or "caught"
  p.following = nil
  p.closed, p.showing, p.entrySp, p.entryView, p.entryDex = false, "entry", species, view, dexKey
  local dex = p.session.dex
  dex.seen, dex.caught, dex.owned = dex.seen or {}, dex.caught or {}, dex.owned or {}
  -- (the showcase save has everything caught: the last one shown as seen goes back)
  if p.sessionKind == "show" and p.seenOnly and p.seenOnly ~= species then dex.caught[p.seenOnly] = true end
  p.seenOnly = p.sessionKind == "show" and view == "seen" and species or nil
  dex.seen[species] = true
  if view == "caught" then dex.caught[species] = true else dex.caught[species], dex.owned[species] = nil, nil end
  local reached = scoped(p, function()
    clearScreens(p)
    if p.tools then
      if dexKey then p.tools.saved().last = dexKey end
      p.tools.checkFlags()
      fire(p, "map.entered", { mapId = p.standing or "PREVIEW_NOWHERE" })
    end
    local Screen = require(p.screen)
    if p.family == "rse" then
      local s = Screen.show(dex, { session = p.session })
      s = type(s) == "table" and s or (Screen.Host and Screen.Host._s)
      if type(s) ~= "table" then return false end
      local quiet = { new = {}, held = {}, rep = {} }
      local function run(want, first)
        local inp = first
        for _ = 1, 400 do
          Screen.frame(s, inp or quiet)
          inp = nil
          if s.fn == want and not (s.pal and s.pal.fadeActive and s.pal:fadeActive()) then return true end
        end
        return false
      end
      if not run("mainInput") or type(s.list) ~= "table" then return false end
      local at
      for i = 0, (s.list.count or 0) - 1 do
        local it = s.list.items and s.list.items[i]
        if it and tonumber(Screen.speciesOf(it.dexNum)) == species then at = i break end
      end
      if not at then return false end
      s.selected = at
      return run("infoInput", { new = { a = true }, held = {}, rep = {} })
    end
    Screen.show(dex, { session = p.session })
    local Data = require("src.core.game3.pokedex_data")
    local ok, list = pcall(Data.getOrderList, Screen.currentOrder, Screen._dex or dex)
    local at
    for i, sp in ipairs(ok and type(list) == "table" and list or {}) do
      if tonumber(sp) == species then at = i break end
    end
    if not at then return false end
    Screen.listCursor, Screen.cursor, Screen.listScroll = at, at, math.max(0, at - 1)
    Screen.selectedSpecies, Screen.dataPage, Screen.page = species, 1, "entry"
    Screen.screen, Screen.subScreenPrev = "data", "ordered_list"
    return true
  end)
  if reached == true then p.entryFallback = false; return end
  -- not on a list the player has: the page after a catch
  scoped(p, function()
    clearScreens(p)
    local Screen = require(p.screen)
    if p.family == "rse" and type(Screen.showCaughtMon) == "function" then
      Screen.showCaughtMon(species, { session = p.session, dex = dex, onDone = function() end })
    elseif type(Screen.showRegistration) == "function" then
      Screen.showRegistration(species, { session = p.session })
    else
      Screen.show(dex, { session = p.session })
    end
  end)
  p.error = nil
  p.entryFallback = true
end

-- The project's entries changed: the screens read them again.
function M.applyEntries(p, rows)
  if not p or p.error or not p.ready then return end
  p.entryRows = rows or {}
  scoped(p, function()
    if p.family ~= "rse" then
      local Data = require("src.core.game3.pokedex_data")
      if p.baseEntries then Data._entries = M.mergeEntries(p.baseEntries, p.entryRows) end
    end
  end)
  if p.showing == "entry" then M.showEntry(p, p.entrySp, p.entryView, p.entryDex)
  elseif p.family == "rse" then M.open(p) end
end

local function build(S, p)
  local src = assert(love.filesystem.read(M.RUNTIME), "Gen3PokedexRuntime.lua missing")
  local RT = assert(load(src, "=Gen3PokedexRuntime.lua"))()
  p.RT = RT
  local names = M.requires(src)
  for _, n in ipairs(STATEFUL) do names[#names + 1] = n end
  names[#names + 1] = p.screen
  names[#names + 1] = "src.ui.game3.screens"
  names[#names + 1] = "src.import.CacheFs"
  for _, n in ipairs(names) do
    if not SKIP[n] and M.wanted(n, p.family) then pcall(require, n) end
  end
  -- Before: every engine module as it is.
  local before, order = {}, {}
  local function watch(t)
    if type(t) == "table" and not before[t] then before[t] = copyOf(t); order[#order + 1] = t end
  end
  for n, t in pairs(package.loaded) do
    if type(n) == "string" and n:sub(1, 4) == "src." then watch(t) end
  end
  local RsePokedex = package.loaded["src.ui.game3.rse.pokedex"]
  local Host = type(RsePokedex) == "table" and type(RsePokedex.Host) == "table" and RsePokedex.Host or nil
  if Host then watch(Host) end
  -- (whatever happens next, the editor gets these back)
  p._before, p._order = before, order

  -- The preview's own world: its save, a quiet game and the mod's code.
  local okRun, runErr = xpcall(function()
    local Field = require("src.core.game3.field")
    Field.getSession = function() return p.session end
    local Runtime = package.loaded["src.core.game3.runtime"]
    if type(Runtime) == "table" then Runtime.getSession = function() return p.session end end
    require("src.ui.game3.stack")._layers = {}
    local Audio = require("src.core.game3.audio")
    for _, k in ipairs(MUTED) do if Audio[k] then Audio[k] = function() end end end
    if Audio.isSePlaying then Audio.isSePlaying = function() return false end end
    if Audio.isCryFinished then Audio.isCryFinished = function() return true end end
    p.pics = {}
    quiet(require("src.core.game3.pokemon"), projectNames(S.project), S, p.pics)
    M.mendNational(require("src.core.game3.pokemon"), S.project)
    M.bridgeAssets(p)
    -- the project's own entries in place of the game's
    p.entryRows = M.entryRows(S)
    if p.family == "rse" then
      local Mapsec = package.loaded["src.ui.game3.rse.mapsec"]
      if type(Mapsec) == "table" and type(Mapsec.readLua) == "function" then
        local read = Mapsec.readLua
        Mapsec.readLua = function(rel, ...)
          local v = read(rel, ...)
          if rel == M.ENTRIES and type(v) == "table" and next(p.entryRows or {}) then return M.mergeEntries(v, p.entryRows) end
          return v
        end
      end
    else
      local okD, Data = pcall(require, "src.core.game3.pokedex_data")
      if okD and type(Data) == "table" and pcall(Data.init) and type(Data._entries) == "table" then
        p.baseEntries = Data._entries
        Data._entries = M.mergeEntries(p.baseEntries, p.entryRows)
      end
    end
    if p.cfg then
      p.handlers = {}
      p.mod = {
        id = "pokedex_preview",
        preview = { where = function() return M.whereSource(S) end },
        events = { on = function(_, name, fn)
          p.handlers[name] = p.handlers[name] or {}
          table.insert(p.handlers[name], fn)
        end },
        assets = { image = function(_, rel)
          local bytes = assert(require("ModIO").readText(p.path .. "/" .. rel))
          return love.graphics.newImage(love.filesystem.newFileData(bytes, rel))
        end },
      }
      RT.install(p.mod, p.cfg)
      fire(p, "game.ready", {})
      p.tools = p.mod.preview.tools
    end
  end, debug.traceback)
  -- After: what changed is the preview's; the editor gets its modules back.
  local stateful = {}
  for _, n in ipairs(STATEFUL) do
    local t = package.loaded[n]
    if type(t) == "table" and before[t] then stateful[t] = true end
  end
  if Host then stateful[Host] = true end
  p.W, p.copy = {}, {}
  for _, t in ipairs(order) do
    local was, changed = before[t], false
    for k, v in next, t do if was[k] ~= v then changed = true break end end
    if not changed then for k in next, was do if rawget(t, k) == nil then changed = true break end end end
    if changed or stateful[t] then
      p.W[#p.W + 1] = t
      p.copy[t] = copyOf(t)
    end
    fill(t, was)
  end
  p._before, p._order = nil, nil
  if okRun ~= true then error("The Pokedex code did not start: " .. tostring(runErr), 0) end
  p.ready = true
end

-- Start (or start again) the preview for the open project. A rebuild keeps
-- the pretend save.
function M.start(S, keep)
  local old = S.g3DexPreview
  M.stop(S)
  local Generation = require("Generation")
  local game = Generation.id(S)
  local screen, family = M.screenFor(game)
  -- the other game's screens (its region loaded): drawn from that game's files
  local DexMod = require("Gen3Pokedex")
  local want = type(DexMod.family) == "function" and DexMod.family(S.project) or family
  local foreignRead
  if want ~= family then
    family = want
    screen = want == "rse" and "src.ui.game3.rse.pokedex" or "src.ui.game3.pokedex"
    foreignRead = function(rel)
      local Link = require("Gen3Link")
      local l = Link.editor(S.project)
      return l and l.read(rel) or nil
    end
  end
  local p = {
    project = S.project, data = S.data, path = S.path, game = game, screen = screen, family = family, foreignRead = foreignRead,
    W = {}, copy = {}, pressed = {}, held = {}, acc = 0, log = {}, bag = {},
  }
  if keep and type(old) == "table" and old.session and old.game == game then
    p.trySession, p.standing, p.log, p.bag = old.trySession or old.session, old.standing, old.log, old.bag
  end
  p.cfg = M.config(S.project)
  p.bench = p.cfg or M.config(S.project, true)
  local list, tune = M.split(p.cfg)
  p.listSig, p.tuneSig = signature(list, game), signature(tune, game)
  p.entrySig = require("ModWriter").encodeLua(M.entryRows(S))
  p.printSig = require("Gen3Footprints").signature(S.project)
  S.g3DexPreview = p
  local ok, err = xpcall(function()
    p.trySession = p.trySession or M.newSession(game, "PLAYER")
    p.showSession = M.newSession(game, "PLAYER")
    p.session, p.sessionKind = p.trySession, "try"
    build(S, p)
  end, debug.traceback)
  if not ok then
    -- put back anything changed before it went wrong
    for _, t in ipairs(p._order or {}) do pcall(fill, t, p._before[t]) end
    p._before, p._order, p.W, p.copy = nil, nil, {}, {}
    p.error = tostring(err)
    return p
  end
  M.usePage(p, S.g3DexPage)
  M.open(p)
  return p
end

-- Two pretend saves: a test save for Rules and Rewards, which starts empty
-- and the test bench fills, and a showcase one for Entries, Pages and UI,
-- with every Pokemon on the dexes caught: the dex as it will look in the
-- game, every Pokemon in it.
function M.usePage(p, page)
  if not p or p.error or not p.ready then return false end
  local want = M.TEST_PAGES[page] and "try" or "show"
  if p.sessionKind == want then return false end
  p.sessionKind = want
  p.session = want == "try" and p.trySession or p.showSession
  if want == "show" and not p.filled then
    p.filled = true
    for _, list in ipairs(M.benchLists(p)) do M.markList(p, list, "caught", true) end
    M.setNationalGame(p, true)
    if p.tools then scoped(p, p.tools.checkFlags) end
  end
  p.entryFor, p.seenOnly, p.following = nil, nil, nil
  return true
end

-- UI: the dex picked on the left, open on its list, as the player sees it.
function M.followDex(p, dexKey)
  if not p or p.error or not p.ready then return end
  local want = "dex|" .. tostring(dexKey)
  if p.following == want then return end
  p.following = want
  if p.tools then scoped(p, function() p.tools.saved().last = dexKey end) end
  M.open(p)
  -- FireRed / LeafGreen open on the list of dexes: A goes into this one
  if p.family ~= "rse" and p.cfg then p.pressed.a = true; M.step(p) end
  p.following = want
end

-- Pages: a Pokemon's entry, so its pages can be gone through with A.
function M.followEntry(p, species, dexKey)
  if not p or p.error or not p.ready then return end
  local want = "entry|" .. tostring(species) .. "|" .. tostring(dexKey)
  if p.following == want then return end
  M.showEntry(p, species, "caught", dexKey)
  p.following = want
end

-- New Pokemon's National numbers, as the exported mod gives them to the
-- game (Gen3NewPokemon): without them the game numbers them 000. The
-- game's table is copied, so only the preview's copy changes.
function M.mendNational(Pokemon, project)
  if type(Pokemon) ~= "table" then return end
  local okN, NewPokemon = pcall(require, "Gen3NewPokemon")
  if not okN or type(NewPokemon) ~= "table" then return end
  local okC, c = pcall(NewPokemon.compile, project)
  if not okC or type(c) ~= "table" or type(c.national) ~= "table" then return end
  if not Pokemon._national and type(Pokemon.install) == "function" then pcall(Pokemon.install, Pokemon._cache) end
  local old = Pokemon._national
  if type(old) ~= "table" then old = {} end
  local pack = {}
  for k, v in pairs(old) do pack[k] = v end
  pack.toNational, pack.toSpecies = {}, {}
  for k, v in pairs(old.toNational or {}) do pack.toNational[k] = v end
  for k, v in pairs(old.toSpecies or {}) do pack.toSpecies[k] = v end
  local forms, new = c.forms or {}, c.new or {}
  for species, nat in pairs(c.national) do
    pack.toNational[species] = nat
    -- (the same rules as the game side: forms keep their parent's number)
    local was = pack.toSpecies[nat]
    if was and forms[was] then pack.toSpecies[nat] = nil; was = nil end
    if not was and nat <= 251 then was = nat end
    if not forms[species] and (not was or was == 0 or (nat > 386 and (not new[was] or species < was))) then
      pack.toSpecies[nat] = species
    end
  end
  Pokemon._national = pack
end

-- The project's own pictures (footprints, icons ...) where the game reads
-- its cache, as the exported mod gives them to the game; and footprints
-- borrowed from another of the game's Pokemon.
function M.bridgeAssets(p)
  -- the other game's screens load some files straight from that game's
  -- folder (R/S/E's scene_kit): those come from the other game too
  if p.foreignRead and p.RT and type(p.RT.wrapSceneKit) == "function" then
    local okK, Kit = pcall(require, "src.ui.game3.rse.scene_kit")
    if okK then
      p.RT.wrapSceneKit(Kit, function(path) return p.RT.foreignPath(p.family, path) end, p.foreignRead)
    end
  end
  local Cache = package.loaded["src.import.CacheFs"]
  if type(Cache) ~= "table" then return end
  local name = type(Cache.readAt) == "function" and "readAt" or "read"
  local original = Cache[name]
  if type(original) ~= "function" then return end
  local IO = require("ModIO")
  Cache[name] = function(path, ...)
    local key = tostring(path)
    local okV, GameVersion = pcall(require, "src.core.GameVersion")
    local prefix = okV and type(GameVersion) == "table" and GameVersion.cachePrefix and GameVersion.cachePrefix() or ""
    if prefix ~= "" and key:sub(1, #prefix) == prefix then key = key:sub(#prefix + 1) end
    if not key:match("^data/generated/gba/") then key = "data/generated/gba/" .. key end
    local asset = p.path and ((p.project or {}).gen3Assets or {})[key]
    if asset and type(asset.file) == "string" and asset.file:match("^assets/") then
      local bytes = IO.readText(p.path .. "/" .. asset.file)
      if bytes then return bytes end
    end
    -- another Pokemon's print from the game
    local to = require("Gen3Footprints").redirect((p.project or {}).gen3FootprintFrom or {}, path)
    if to then return original(to, ...) end
    local bytes = original(path, ...)
    -- the other game's screens: what this game hasn't got comes from that game
    if bytes == nil and p.foreignRead then
      local okF, other = pcall(p.foreignRead, key)
      if okF and other then return other end
    end
    return bytes
  end
end

function M.stop(S)
  local p = S.g3DexPreview
  S.g3DexPreview = nil
  if type(p) ~= "table" then return end
  if p.canvas then pcall(function() p.canvas:release() end) end
  -- Pictures the screens made in the mod's colours go with it, and so do
  -- the entries R/S/E read with the project's own.
  local Gfx = package.loaded["src.ui.game3.rse.pokedex_gfx"]
  if Gfx and Gfx.resetSprites then pcall(Gfx.resetSprites) end
  local Rse = package.loaded["src.ui.game3.rse.pokedex"]
  if p.family == "rse" and type(Rse) == "table" and type(Rse.reset) == "function" then pcall(Rse.reset) end
end

-- The preview for the open project, kept up with the editor: looks, entry
-- pages and entries change on the spot; new lists or rules start it again
-- on the same pretend save.
function M.ensure(S)
  local p = S.g3DexPreview
  if type(p) ~= "table" or p.project ~= S.project or p.data ~= S.data then p = M.start(S) end
  local now = love.timer and love.timer.getTime() or 0
  if p.error or not (p.checkedAt == nil or now - p.checkedAt > 0.25 or now < p.checkedAt) then return p end
  p.checkedAt = now
  local game = require("Generation").id(S)
  local cfg = M.config(S.project)
  local list, tune = M.split(cfg)
  if signature(list, game) ~= p.listSig then
    local showing, sp, view, dexKey = p.showing, p.entrySp, p.entryView, p.entryDex
    p = M.start(S, true)
    p.checkedAt = now
    if showing == "entry" then M.showEntry(p, sp, view, dexKey) end
    return p
  end
  local tuneSig = signature(tune, game)
  if tuneSig ~= p.tuneSig then
    p.tuneSig = tuneSig
    p.cfg, p.bench = cfg, cfg or p.bench
    if p.tools and type(p.tools.retune) == "function" then scoped(p, p.tools.retune, cfg) end
  end
  local printSig = require("Gen3Footprints").signature(S.project)
  if printSig ~= p.printSig then
    p.printSig = printSig
    M.forgetPictures(p)
  end
  local rows = M.entryRows(S)
  local entrySig = require("ModWriter").encodeLua(rows)
  if entrySig ~= p.entrySig then
    p.entrySig = entrySig
    M.applyEntries(p, rows)
  end
  return p
end

-- The screens keep the pictures they read: a new footprint shows once
-- they read them again.
function M.forgetPictures(p)
  if not p or p.error or not p.ready then return end
  scoped(p, function()
    local Chrome = package.loaded["src.ui.game3.pokedex_chrome"]
    if type(Chrome) == "table" and type(Chrome._footprints) == "table" then Chrome._footprints = {} end
    local Kit = package.loaded["src.ui.game3.rse.scene_kit"]
    if type(Kit) == "table" and type(Kit.resetCaches) == "function" then Kit.resetCaches() end
  end)
  if p.showing == "entry" then M.showEntry(p, p.entrySp, p.entryView, p.entryDex)
  elseif p.family == "rse" then M.open(p) end
end

-- ---------------------------------------------------------------- running

-- A tap (a button under the screen, or a key let go at once) counts as held
-- for a couple of steps: R/S/E's list scrolls on a held direction, and the
-- game's 59.7 Hz frames don't fall on every one of the preview's steps.
M.TAP_STEPS = 3
local function newInput(p)
  local pressed, held = p.pressed, p.held
  p.tap = p.tap or {}
  for k in pairs(pressed) do p.tap[k] = M.TAP_STEPS end
  local tap = p.tap
  return {
    wasPressed = function(_, k) return pressed[k] == true end,
    isDown = function(_, k) return held[k] == true or (tap[k] or 0) > 0 end,
  }
end

function M.step(p)
  if not p or p.error or not p.ready then return end
  local input = newInput(p)
  scoped(p, function()
    local Stack = require("src.ui.game3.stack")
    local top = Stack.top()
    if top and top.mod then
      if top.mod.handleInput then top.mod.handleInput(input) end
      if top.mod.update then top.mod.update(M.STEP) end
    end
    p.closed = Stack.top() == nil
  end)
  if p.closed and p.pressed.a then M.open(p) end
  p.pressed = {}
  for k, n in pairs(p.tap or {}) do p.tap[k] = n > 1 and n - 1 or nil end
end

function M.update(S, dt)
  local p = S.g3DexPreview
  if type(p) ~= "table" then return end
  if S.tab ~= "pokedex" or not M.PAGES[S.g3DexPage or "list"] or S.project ~= p.project or S.data ~= p.data then
    M.stop(S)
    return
  end
  if p.error or not p.ready then return end
  -- (opened again on the new save at once: the screens keep the save they were shown)
  if M.usePage(p, S.g3DexPage) then M.open(p) end
  p.held = {}
  if p.focused and love.keyboard and love.keyboard.isDown then
    for key, button in pairs(M.KEYS) do
      local ok, down = pcall(love.keyboard.isDown, key)
      if ok and down then p.held[button] = true end
    end
  end
  p.acc = p.acc + math.min(math.max(tonumber(dt) or 0, 0), 0.1)
  local n = 0
  while p.acc >= M.STEP and n < 6 do
    p.acc = p.acc - M.STEP
    n = n + 1
    M.step(p)
    if p.error then break end
  end
end

-- Game keys while the preview has the keyboard. true = the key was used.
function M.keypressed(S, key)
  local p = S.g3DexPreview
  if type(p) ~= "table" or not p.focused then return false end
  if key == "escape" then p.focused = false; return true end
  -- Ctrl + a key stays the editor's (Ctrl+S saves)
  if key ~= "lctrl" and key ~= "rctrl" and love.keyboard and love.keyboard.isDown
      and (love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")) then
    return false
  end
  local button = M.KEYS[key]
  if not button then return false end
  p.pressed[button] = true
  return true
end

function M.render(p)
  if not p or p.error or not p.ready then return nil end
  if not p.canvas then
    p.canvas = love.graphics.newCanvas(240, 160)
    p.canvas:setFilter("nearest", "nearest")
  end
  local current = { love.graphics.getCanvas() }
  love.graphics.push("all")
  love.graphics.setCanvas({ p.canvas, stencil = true })
  love.graphics.origin(); love.graphics.setScissor(); love.graphics.setShader()
  love.graphics.clear(0, 0, 0, 1)
  scoped(p, function()
    local Stack = require("src.ui.game3.stack")
    local Screens = require("src.ui.game3.screens")
    for _, layer in ipairs(Stack.drawOrder()) do
      love.graphics.setColor(1, 1, 1, 1)
      Screens.draw(layer.id, layer.mod, p.session)
    end
  end)
  love.graphics.setCanvas(unpackAll(current))
  love.graphics.pop()
  return p.canvas
end

-- ---------------------------------------------------------------- the test bench

-- The bench's list for a dex id ("national" or a dex's id).
local function benchList(p, id)
  local cfg = p.bench
  if not cfg then return {} end
  if id == "national" then return cfg.national or {} end
  for _, d in ipairs(cfg.dexes or {}) do if d.key == id then return d.list or {} end end
  return {}
end

-- Every list the dexes have (the National one first).
function M.benchLists(p)
  local cfg, out = p.bench, {}
  if not cfg then return out end
  out[#out + 1] = cfg.national or {}
  for _, d in ipairs(cfg.dexes or {}) do out[#out + 1] = d.list or {} end
  return out
end

function M.markList(p, list, what, on)
  local dex = p.session.dex
  dex.seen, dex.caught, dex.owned = dex.seen or {}, dex.caught or {}, dex.owned or {}
  for _, sp in ipairs(list) do
    if what == "seen" then
      dex.seen[sp] = on or nil
      if not on then dex.caught[sp], dex.owned[sp] = nil, nil end
    else
      dex.caught[sp], dex.owned[sp] = on or nil, nil
      if on then dex.seen[sp] = true end
    end
  end
end

-- Seen / caught on the pretend save: `delta` +n marks the next n on the list,
-- -n takes back the last n; "all" / "none".
function M.mark(p, id, what, delta)
  local list = benchList(p, id)
  local dex = p.session.dex
  dex.seen, dex.caught, dex.owned = dex.seen or {}, dex.caught or {}, dex.owned or {}
  local function has(sp)
    if what == "seen" then return dex.seen[sp] == true end
    return dex.caught[sp] == true or dex.owned[sp] == true
  end
  local function set(sp, on)
    if what == "seen" then
      dex.seen[sp] = on or nil
      if not on then dex.caught[sp], dex.owned[sp] = nil, nil end
    else
      dex.caught[sp], dex.owned[sp] = on or nil, nil
      if on then dex.seen[sp] = true end
    end
  end
  if delta == "all" or delta == "none" then
    for _, sp in ipairs(list) do set(sp, delta == "all") end
  elseif delta > 0 then
    for _, sp in ipairs(list) do
      if delta <= 0 then break end
      if not has(sp) then set(sp, true); delta = delta - 1 end
    end
  else
    for i = #list, 1, -1 do
      if delta >= 0 then break end
      if has(list[i]) then set(list[i], false); delta = delta + 1 end
    end
  end
  if p.tools then scoped(p, p.tools.checkFlags) end
end

-- How many on dex `id`'s list are seen / caught on the pretend save.
function M.tally(p, id)
  local list = benchList(p, id)
  local dex = p.session.dex
  local seen, caught = 0, 0
  for _, sp in ipairs(list) do
    if dex.seen and dex.seen[sp] then seen = seen + 1 end
    if (dex.caught and dex.caught[sp]) or (dex.owned and dex.owned[sp]) then caught = caught + 1 end
  end
  return seen, caught, #list
end

-- The game's own National Pokedex switch.
function M.nationalGame(p)
  return scoped(p, function()
    local Dex = require("src.core.game3.dex")
    if p.family == "frlg" then
      local Data = require("src.core.game3.pokedex_data")
      return Data.isNationalUnlocked(p.session, p.session.dex) == true
    end
    return Dex.nationalEnabled(p.session) == true
  end) == true
end
function M.setNationalGame(p, on)
  scoped(p, function()
    local Dex = require("src.core.game3.dex")
    local s = p.session
    if on then
      Dex.enableNational(s)
      s.dex.nationalUnlocked = true
      return
    end
    local scratch = { version = s.version, dex = {}, flags = {}, vars = {} }
    Dex.enableNational(scratch)
    for k in pairs(scratch.flags) do s.flags[k] = nil end
    for k in pairs(scratch.vars) do s.vars[k] = nil end
    s.dex.national, s.dex.nationalUnlocked, s.dex.isNationalUnlocked, s.dex.nationalMagic = nil, nil, nil, nil
    s.pokedex = nil
  end)
end

function M.flag(p, id)
  return scoped(p, function()
    return require("src.core.game3.scripting.flags").getFlag(p.session, nil, id) == true
  end) == true
end
function M.setFlag(p, id, on)
  scoped(p, function() require("src.core.game3.scripting.flags").setFlag(p.session, nil, id, on and true or false) end)
end

function M.visited(p, key)
  if not p.tools then return false end
  return scoped(p, function() return p.tools.saved().visited[key] == true end) == true
end
function M.setVisited(p, key, on)
  if not p.tools then return end
  scoped(p, function() p.tools.saved().visited[key] = on and true or nil end)
end

-- Where the player stands: a dex key, or nil for nowhere in particular.
function M.stand(p, key)
  local d
  for _, row in ipairs((p.cfg and p.cfg.dexes) or {}) do if row.key == key then d = row end end
  p.standingKey = d and key or nil
  p.standing = d and M.mapFor(d) or "PREVIEW_NOWHERE"
end

local function plain(p, text)
  text = tostring(text or "")
  text = text:gsub("{PLAYER}", p.session.name or "PLAYER")
  text = text:gsub("\\[pl]", "\n"):gsub("\\n", "\n")
  return text
end

-- Everything the bench shows, worked out by the mod's own code.
function M.report(p)
  if not p or p.error or not p.ready then return nil end
  local T = p.tools
  if not T then return { off = true } end
  return scoped(p, function()
    local C = T.core
    local r = { dexes = {}, due = {}, stars = 0, flags = {} }
    local all = {}
    for _, d in ipairs(C.dexes) do all[#all + 1] = d end
    if #C.national.list > 0 then all[#all + 1] = C.national end
    local given = T.saved().given
    local flagged = T.saved().flagged
    for _, d in ipairs(all) do
      local count, need, done = C.progress(d)
      local seen = C.progress(d, "seen")
      local caught = C.progress(d, "caught")
      local has = C.unlocked(d)
      r.dexes[#r.dexes + 1] = { key = d.key, name = d.name, has = has, seen = seen, caught = caught,
        need = need, done = done, basis = d.basis, star = d.star, size = #d.list }
      if d.star and #d.list > 0 and done then r.stars = r.stars + 1 end
      if has then
        for _, m in ipairs(C.due(d, given)) do
          r.due[#r.due + 1] = { dex = d.name, item = T.itemName(m.item), qty = m.qty }
        end
      end
      for _, m in ipairs(d.milestones or {}) do
        if m.flag and flagged[m.key] then r.flags[#r.flags + 1] = string.format("0x%X", m.flag) end
      end
    end
    local rated = T.rated()
    if rated then
      local text = T.ratingMessage(rated, nil)
      r.rated = { name = rated.name, text = plain(p, text) }
    end
    local dip = T.diplomaDex()
    r.diploma = dip and dip.name or nil
    r.given = 0
    for _ in pairs(given) do r.given = r.given + 1 end
    return r
  end)
end

function M.handOut(p)
  if not p.tools then return end
  local lines = scoped(p, function()
    return p.tools.handOut(function(item, qty)
      p.bag[#p.bag + 1] = { item = item, qty = qty }
      return true
    end)
  end) or {}
  if #lines == 0 then lines = { "(Nothing to hand out yet.)" } end
  for _, line in ipairs(lines) do p.log[#p.log + 1] = plain(p, line) end
  while #p.log > 40 do table.remove(p.log, 1) end
end

function M.forgetRewards(p)
  if not p.tools then return end
  scoped(p, function()
    local sv = p.tools.saved()
    sv.given, sv.flagged = {}, {}
  end)
  p.bag = {}
end

function M.showDiploma(p)
  if not p.tools then return false end
  return scoped(p, function()
    local d = p.tools.diplomaDex()
    if not d then return false end
    return p.tools.showDiploma(d, function() end) == true
  end) == true
end

function M.resetSave(p)
  p.trySession = M.newSession(p.game, "PLAYER")
  if p.sessionKind == "try" then p.session = p.trySession end
  p.log, p.bag = {}, {}
  M.open(p)
end

-- ---------------------------------------------------------------- the game's art

-- Which family each art piece belongs to, and what it is on the screens.
M.ART_SOURCE = {
  frlg_contents = { family = "frlg", draw = "drawPaperBg", w = 240, h = 160 },
  frlg_entry = { family = "frlg", draw = "drawDataCardBg", w = 240, h = 160 },
  frlg_area = { family = "frlg", draw = "drawAreaCardBg", w = 240, h = 160 },
  rse_list_back = { family = "rse", layer = "list_underlay", w = 256, h = 256 },
  rse_list_frame = { family = "rse", layer = "list", w = 256, h = 256 },
  rse_entry = { family = "rse", layer = "info", w = 256, h = 256, entry = true },
}

-- The game's own picture behind one of the art pieces, as PNG bytes, drawn
-- by the game's own screen code from the player's copy of the game.
function M.gameArt(p, piece)
  local src = M.ART_SOURCE[piece]
  if not src then return nil, "Unknown picture" end
  if not p or p.error or not p.ready then return nil, "The preview isn't running" end
  if p.family ~= src.family then
    return nil, src.family == "rse" and "That one is Ruby / Sapphire / Emerald's" or "That one is FireRed / LeafGreen's"
  end
  local function findLayer()
    return scoped(p, function()
      local Screen = package.loaded[p.screen]
      local st = type(Screen) == "table" and type(Screen.Host) == "table" and Screen.Host._s or nil
      for _, l in pairs(type(st) == "table" and type(st.bg) == "table" and st.bg or {}) do
        if type(l) == "table" and l.key == src.layer and l.img then return l.img end
      end
    end)
  end
  local img
  if src.layer then
    img = findLayer()
    if not img then
      -- (the entry page's picture is only there on the entry page)
      if src.entry then
        local first = p.bench and p.bench.national and p.bench.national[1] or 1
        M.showEntry(p, first, "caught", "national")
      else
        M.open(p)
      end
      img = findLayer()
    end
    if not img then return nil, "The game's screen didn't show that picture" end
  end
  local current = { love.graphics.getCanvas() }
  local canvas = love.graphics.newCanvas(src.w, src.h)
  love.graphics.push("all")
  love.graphics.setCanvas(canvas)
  love.graphics.origin(); love.graphics.setScissor(); love.graphics.setShader()
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setColor(1, 1, 1, 1)
  local ok, err = true, nil
  if img then
    love.graphics.draw(img, 0, 0)
  else
    ok = scoped(p, function()
      local Chrome = package.loaded["src.ui.game3.pokedex_chrome"]
      if type(Chrome) ~= "table" or type(Chrome[src.draw]) ~= "function" then return false end
      local okD, e = pcall(Chrome[src.draw])
      err = not okD and tostring(e) or nil
      return okD
    end) == true
    if p.error then p.error = nil end
  end
  love.graphics.setCanvas(unpackAll(current))
  love.graphics.pop()
  if not ok then return nil, err or "The game's picture isn't there" end
  return canvas:newImageData():encode("png"):getString()
end

-- Save the game's picture as a PNG in the mod's gen3-export folder (not
-- part of the mod: the place to draw your own over it).
function M.exportArt(S, piece)
  if not S.path then return nil, "Save the project first" end
  local bytes, err = M.gameArt(S.g3DexPreview, piece)
  if not bytes then return nil, err end
  local IO = require("ModIO")
  local dir = S.path .. "/assets/gen3-export/pokedex"
  IO.ensureDirectory(dir)
  local dest = dir .. "/" .. piece .. ".png"
  local ok, werr = IO.writeText(dest, bytes)
  if not ok then return nil, werr end
  return dest
end

-- ---------------------------------------------------------------- the page

local function wrapLines(K, font, text, width)
  local f = K.fonts and K.fonts[font]
  local out = {}
  for line in (tostring(text) .. "\n"):gmatch("([^\n]*)\n") do
    if f and f.getWrap then
      local _, parts = f:getWrap(line, width)
      if #parts == 0 then out[#out + 1] = "" end
      for _, part in ipairs(parts) do out[#out + 1] = part end
    else
      out[#out + 1] = line
    end
  end
  return out
end

-- The game's screen with its buttons, kept up with the editor. `opts.maxScale`
-- caps the size. Returns the preview, and where the screen's column ends
-- (right edge, bottom).
M.BUTTONS = {
  { { "up", "Up" }, { "down", "Down" }, { "left", "Left" }, { "right", "Right" } },
  { { "a", "A" }, { "b", "B" }, { "l", "L" }, { "r", "R" }, { "start", "Start" }, { "select", "Select" } },
}
function M.drawScreen(S, App, x, y, w, h, opts)
  opts = opts or {}
  local K = require("Kit")
  local PAL = require("Theme").PAL
  local s = K.scale
  local p = M.ensure(S)
  local below = 34 * s + 2 * 30 * s + 8 * s
  local sc = math.max(1, math.floor(math.min(w / 240, (h - below) / 160)))
  if opts.maxScale then sc = math.max(1, math.min(sc, opts.maxScale)) end
  local cw, ch = 240 * sc, 160 * sc
  local cx, cy = x, y + 34 * s
  local hx = x
  if opts.title then
    K.text("small", opts.title, hx, y + 4 * s, PAL.heading)
    hx = hx + (K.textWidth("small", opts.title) or 80 * s) + 12 * s
  end
  if opts.views then
    -- the entry as the player sees it once seen, or once caught
    for _, v in ipairs({ { "seen", "Seen" }, { "caught", "Caught" } }) do
      local on = (S.g3EntryView == "seen" and "seen" or "caught") == v[1]
      if K.button(hx, y, 70 * s, 26 * s, v[2], { kind = on and "primary" or "ghost", font = "micro",
          tooltip = v[1] == "seen" and "Met but not caught: the game hides what needs a catch" or "Caught: everything shows" }) then
        S.g3EntryView = v[1]
      end
      hx = hx + 74 * s
    end
    hx = hx + 6 * s
  end
  if K.button(hx, y, 100 * s, 26 * s, "Start again", { kind = "ghost", font = "micro",
      tooltip = "Open the Pokedex again (picks up encounter changes too)" }) then
    p = M.start(S, true)
  end
  hx = hx + 108 * s
  K.text("micro", K.ellipsize("micro", p.focused and M.KEY_HELP or "Click the screen to use the keyboard.",
    math.max(40 * s, x + math.max(cw, w) - hx)), hx, y + 6 * s, p.focused and PAL.green or PAL.muted)
  if p.error then
    for i, line in ipairs(wrapLines(K, "micro", p.error, math.max(cw, w))) do
      if i > 14 then break end
      K.text("micro", line, cx, cy + (i - 1) * 16 * s, PAL.yellow)
    end
    return p, x + math.max(cw, w), cy + 14 * 16 * s
  end
  local canvas = M.render(p)
  if canvas then
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(canvas, cx, cy, 0, sc, sc)
  end
  if p.focused then
    require("Theme").col(PAL.green, 1)
    love.graphics.setLineWidth(2 * s)
    love.graphics.rectangle("line", cx - 2 * s, cy - 2 * s, cw + 4 * s, ch + 4 * s)
    love.graphics.setColor(1, 1, 1, 1)
  end
  if p.closed then
    K.text("small", "The Pokedex is closed. A opens it again.", cx + 8 * s, cy + ch / 2, PAL.text)
  end
  if K.press(cx, cy, cw, ch) then
    p.focused = true
    if K.blur then K.blur() end
  elseif K.mouseClicked and not K.hit(cx, cy, cw, ch) then
    p.focused = false
  end
  -- the GBA's buttons
  local by = cy + ch + 8 * s
  for _, row in ipairs(M.BUTTONS) do
    local bw = math.floor((cw - (#row - 1) * 4 * s) / #row)
    for i, b in ipairs(row) do
      if K.button(cx + (i - 1) * (bw + 4 * s), by, bw, 26 * s, b[2], { kind = "ghost", font = "micro" }) then
        p.pressed[b[1]] = true
      end
    end
    by = by + 30 * s
  end
  if not p.cfg then
    for _, line in ipairs(wrapLines(K, "micro", "These lists aren't used in the game yet: this is the game's own Pokedex, which stops at No. 386.", math.max(cw, 200 * s))) do
      K.text("micro", line, cx, by, PAL.yellow)
      by = by + 16 * s
    end
  end
  if opts.views and p.showing == "entry" and p.entryFallback then
    K.text("micro", "Not on a dex the player has: shown as the page after a catch.", cx, by, PAL.yellow)
    by = by + 18 * s
  end
  return p, cx + cw, by
end

-- The screen with the test bench beside it (or under it, when narrow).
function M.draw(S, App, x, y, w, h)
  local K = require("Kit")
  local s = K.scale
  local p, right, bottom = M.drawScreen(S, App, x, y, math.floor(w * 0.55), h)
  if p.error then return end
  local bx = right + 24 * s
  local bw = x + w - bx
  local by = y
  if bw < 300 * s then
    bx, bw, by = x, w, bottom + 8 * s
  end
  return M.drawBench(S, App, p, bx, by, bw, y + h)
end

-- The test bench: the test save (what's seen and caught, flags, places
-- visited) and what the game would do with it. Returns the bottom.
function M.drawBench(S, App, p, bx, by, bw, limit)
  local K = require("Kit")
  local PAL = require("Theme").PAL
  local s = K.scale
  if type(p) ~= "table" or p.error then return by end
  local function heading(text)
    K.text("small", text, bx, by, PAL.heading)
    by = by + 22 * s
  end
  local function button(bx2, label, opts)
    opts = opts or {}
    local bw2 = (K.textWidth("micro", label) or 80 * s) + 24 * s
    local hit = K.button(bx2, by, bw2, 24 * s, label, { kind = opts.on and "primary" or "ghost", font = "micro",
      tooltip = opts.tip, enabled = opts.enabled })
    return hit, bx2 + bw2 + 6 * s
  end

  heading("TEST SAVE")
  K.text("micro", "Starts empty: mark Pokemon to try out the rules and rewards.", bx, by, PAL.muted)
  by = by + 20 * s
  local id = S.g3DexId or "national"
  local dexName = id == "national" and ((p.bench and p.bench.nationalName) or "National") or id
  for _, d in ipairs((p.bench and p.bench.dexes) or {}) do if d.key == id then dexName = d.name end end
  local seen, caught, total = M.tally(p, id)
  K.text("micro", dexName .. " (the dex picked on the left)", bx, by, PAL.text)
  by = by + 20 * s
  for _, what in ipairs({ "seen", "caught" }) do
    local n = what == "seen" and seen or caught
    K.text("micro", (what == "seen" and "Seen " or "Caught ") .. n .. " / " .. total, bx, by + 5 * s, PAL.text)
    local hx = bx + 110 * s
    local changes = { { "-10", -10 }, { "-1", -1 }, { "+1", 1 }, { "+10", 10 }, { "All", "all" }, { "None", "none" } }
    for _, c in ipairs(changes) do
      local hit
      hit, hx = button(hx, c[1], { tip = "Marks Pokemon in the dex's own order" })
      if hit then M.mark(p, id, what, c[2]) end
    end
    by = by + 30 * s
  end

  if p.cfg then
    local hx = bx
    local natOn = M.nationalGame(p)
    local hit
    hit, hx = button(hx, natOn and "Game's National Dex: on" or "Game's National Dex: off",
      { on = natOn, tip = "The game's own National Pokedex (Oak / Birch hands it over)" })
    if hit then M.setNationalGame(p, not natOn); M.open(p) end
    local standLabel = "Standing in: nowhere in particular"
    for _, d in ipairs(p.cfg.dexes) do
      if d.key == p.standingKey then standLabel = "Standing in: " .. d.name .. "'s region" end
    end
    hit = button(hx, standLabel, { tip = "Click to change. On a region's maps the Pokedex opens on its dex" })
    if hit then
      local keys = { false }
      for _, d in ipairs(p.cfg.dexes) do if M.mapFor(d) then keys[#keys + 1] = d.key end end
      local at = 1
      for i, k in ipairs(keys) do if k == (p.standingKey or false) then at = i end end
      local nextKey = keys[at % #keys + 1]
      M.stand(p, nextKey or nil)
      M.open(p)
    end
    by = by + 30 * s
    -- the dexes' own ways in
    local any = false
    hx = bx
    local unlocks = {}
    if p.cfg.nationalUnlock == "flag" and p.cfg.nationalFlag then
      unlocks[#unlocks + 1] = { name = p.cfg.nationalName or "National", flag = p.cfg.nationalFlag }
    end
    for _, d in ipairs(p.cfg.dexes) do
      if d.unlock == "flag" and d.flag then unlocks[#unlocks + 1] = { name = d.name, flag = d.flag }
      elseif d.unlock == "visit" then unlocks[#unlocks + 1] = { name = d.name, visit = d.key } end
    end
    for _, u in ipairs(unlocks) do
      any = true
      local on, label
      if u.flag then
        on = M.flag(p, u.flag)
        label = u.name .. ": flag " .. string.format("0x%X", u.flag) .. (on and " on" or " off")
      else
        on = M.visited(p, u.visit)
        label = u.name .. ": been there " .. (on and "yes" or "no")
      end
      local bw2 = (K.textWidth("micro", label) or 80 * s) + 24 * s
      if hx + bw2 > bx + bw then hx = bx; by = by + 30 * s end
      local hit2
      hit2, hx = button(hx, label, { on = on, tip = "How this dex is unlocked in the game" })
      if hit2 then
        if u.flag then M.setFlag(p, u.flag, not on) else M.setVisited(p, u.visit, not on) end
        M.open(p)
      end
    end
    if any then by = by + 30 * s end
  end
  do
    local hit = button(bx, "Clear the test save", { tip = "Nothing seen or caught, no rewards given" })
    if hit then M.resetSave(p) end
    by = by + 38 * s
  end

  local r = M.report(p)
  if not r then return by end
  if r.off then
    K.text("micro", "\"Used in the game\" is off, so this is the game's own Pokedex.", bx, by, PAL.yellow)
    by = by + 18 * s
    K.text("micro", "Rules, rewards and your look start working once it is on.", bx, by, PAL.muted)
    return by + 18 * s
  end

  heading("WHAT THE GAME WOULD DO")
  for _, d in ipairs(r.dexes) do
    local line = d.name .. ": " .. (d.has and "" or "(not got yet) ") .. "seen " .. d.seen .. ", caught " .. d.caught
      .. " of " .. d.size .. (d.need ~= d.size and (" (" .. d.need .. " needed)") or "")
      .. (d.done and "  FINISHED" or "") .. (d.star and "  star" or "")
    K.text("micro", K.ellipsize("micro", line, bw), bx, by, d.done and PAL.green or (d.has and PAL.text or PAL.muted))
    by = by + 18 * s
  end
  K.text("micro", "Trainer card stars from your dexes: " .. r.stars, bx, by, PAL.text)
  by = by + 26 * s

  if r.rated then
    K.text("micro", "The rating (" .. r.rated.name .. "):", bx, by, PAL.heading)
    by = by + 18 * s
    for i, line in ipairs(wrapLines(K, "micro", r.rated.text, bw)) do
      if i > 4 then break end
      K.text("micro", line, bx + 10 * s, by, PAL.text)
      by = by + 16 * s
    end
    by = by + 8 * s
  end

  K.text("micro", #r.due == 0 and "Rewards waiting: none" or ("Rewards waiting: " .. #r.due), bx, by, PAL.heading)
  by = by + 18 * s
  for i, d in ipairs(r.due) do
    if i > 4 then
      K.text("micro", "... and " .. (#r.due - 4) .. " more", bx + 10 * s, by, PAL.muted)
      by = by + 16 * s
      break
    end
    K.text("micro", K.ellipsize("micro", d.dex .. ": " .. (d.qty > 1 and (d.qty .. " ") or "") .. d.item, bw - 10 * s),
      bx + 10 * s, by, PAL.text)
    by = by + 16 * s
  end
  if #r.flags > 0 then
    K.text("micro", K.ellipsize("micro", "Milestone flags set: " .. table.concat(r.flags, ", "), bw), bx, by, PAL.text)
    by = by + 16 * s
  end
  by = by + 6 * s
  local hx = bx
  local hit
  hit, hx = button(hx, "Hand out rewards", { enabled = #r.due > 0,
    tip = "What the \"Hand out Pokedex rewards\" action would say and give" })
  if hit then M.handOut(p) end
  hit, hx = button(hx, "Forget given rewards", { enabled = r.given > 0 or #r.flags > 0 })
  if hit then M.forgetRewards(p) end
  hit = button(hx, r.diploma and ("Show the diploma (" .. r.diploma .. ")") or "Diploma: no dex finished",
    { enabled = r.diploma ~= nil, tip = "The game's diploma screen, as the \"Show the Pokedex diploma\" action opens it" })
  if hit and M.showDiploma(p) then p.focused = true end
  by = by + 34 * s

  if #p.log > 0 then
    K.text("micro", "Said and given:", bx, by, PAL.heading)
    by = by + 18 * s
    local room = limit and math.max(1, math.floor((limit - by) / (16 * s))) or 8
    local first = math.max(1, #p.log - room + 1)
    for i = first, #p.log do
      K.text("micro", K.ellipsize("micro", p.log[i], bw - 10 * s), bx + 10 * s, by, PAL.text)
      by = by + 16 * s
    end
  end
  return by
end

return M
