-- Export source (not bytecode): Town Map and Fly for regions a mod brings in
-- from a game. Used by Emerald Maps / Hoenn Region / FireRed Maps / Kanto
-- Region (Gen3EmLink, Gen3HoennRegion, Gen3FrLink, Gen3KantoRegion).
--
--  * Maps from the OTHER game (Hoenn in FireRed / LeafGreen, Kanto in
--    Emerald): on those maps the Town Map and Fly open that game's own map
--    screen, read from the player's own import, with the player's position
--    and the towns they have visited. Fly lands on the imported maps.
--  * Maps from the SAME game (Kanto Region in FireRed / LeafGreen, Hoenn
--    Region in Emerald): the game's own screens already fit; this sets the
--    "visited" flags the original maps' scripts would have set and sends Fly
--    to the imported copies when the originals aren't there.
--
-- Nothing in the engine is changed. While the other game's screen is open the
-- engine is told it is that game (version, constants, import folder, texts);
-- visited flags for it live in the mod's own save data, not the game's flags.
local M = {}

--- Flag ids a map script sets that mean "visited": `accept(op, id)` decides
-- which. Follows call / goto up to depth 4.
function M.scanFlags(scripts, key, accept, out, depth, seen)
  out = out or {}
  seen = seen or {}
  depth = depth or 0
  if type(key) ~= "string" or seen[key] or depth > 4 or type(scripts) ~= "table" then return out end
  seen[key] = true
  local list = scripts[key]
  if type(list) ~= "table" then return out end
  for _, op in ipairs(list) do
    if op.op == "setflag" or op.op == "setworldmapflag" then
      local id = tonumber(op.flag or op[1])
      if id and accept(op.op, id) then out[#out + 1] = id end
    elseif (op.op == "call" or op.op == "goto") and op.target then
      M.scanFlags(scripts, op.target, accept, out, depth + 1, seen)
    end
  end
  return out
end

local ORIGIN_ID = { emerald = { "emerald" }, firered = { "firered", "leafgreen" } }

function M.install(mod, cfg)
  cfg = cfg or {}
  local okF, Field = pcall(require, "src.core.game3.field")
  local okG, GV = pcall(require, "src.core.GameVersion")
  local okC, CacheFs = pcall(require, "src.import.CacheFs")
  local okK, Constants = pcall(require, "src.core.game3.constants")
  if not (okF and okG and okC and okK) then return end
  local okFl, Flags = pcall(require, "src.core.game3.scripting.flags")
  local okR, RomText = pcall(require, "src.core.game3.rom_text")
  if not (okFl and okR) then return end

  local St = Field._regionMap
  local first = St == nil
  if first then
    St = { regions = {}, scope = 0, maps = nil, pending = nil, ui = nil, mods = {} }
    Field._regionMap = St
  end
  St.host = St.host or (cfg.host == "frlg" and "frlg" or "rse")
  local origin = cfg.origin == "firered" and "firered" or "emerald"
  local cross = cfg.cross == true
  local region = {
    region = cfg.region, prefix = cfg.prefix or "", origin = origin, cross = cross,
    secBase = tonumber(cfg.secBase) or 0, visits = cfg.visits or {}, derive = cfg.derive == true,
    modId = mod.id, nav = type(cfg.nav) == "table" and cfg.nav or nil,
  }
  St.regions[#St.regions + 1] = region

  -- the player's import of the other game ("emerald/", "firered/" or "leafgreen/")
  if cross then
    for _, id in ipairs(ORIGIN_ID[origin]) do
      local prefix = GV.cachePrefix(id)
      local format = require("src.import.CacheContract").VERSION_FORMAT[id]
      local okM, marker = pcall(CacheFs.readAt, prefix .. "rom-cache.complete")
      if okM and type(marker) == "string" and format and marker:sub(1, #format) == format then
        region.game, region.prefixDir = id, prefix
        break
      end
    end
    if not region.game then return end
  end

  mod.events:on("game.ready", function(ctx)
    St.maps = ctx and ctx.game and ctx.game.data and ctx.game.data.maps or St.maps
  end)

  local function regionOf(mapId)
    if type(mapId) ~= "string" then return nil end
    for _, r in ipairs(St.regions) do
      if r.region and mapId:sub(1, #r.region) == r.region then return r end
    end
    return nil
  end
  local function session() return Field.getSession and Field.getSession() or nil end
  local function foreignFlags(r)
    local s = session()
    if not s then return {} end
    s.modData = s.modData or {}
    local d = s.modData[r.modId] or {}
    s.modData[r.modId] = d
    d.regionFlags = d.regionFlags or {}
    d.regionFlags[r.origin] = d.regionFlags[r.origin] or {}
    return d.regionFlags[r.origin]
  end

  -- ---- visited flags -------------------------------------------------
  local derived = {}
  local function nativeVisits(r, mapId)
    if derived[mapId] ~= nil then return derived[mapId] end
    derived[mapId] = false
    local rest = mapId:sub(#r.region + 1)
    local maps = St.maps
    local def = maps and (maps[r.prefix .. rest] or maps[rest])
    local ms = def and type(def.mapScripts) == "table" and def.mapScripts
    local okS, Space = pcall(require, "src.core.game3.scripting.space")
    local bundle = okS and Space and Space.bundle
    local key = ms and ms.onTransition
    if not (key and bundle) then return false end
    local accept
    if r.origin == "emerald" then
      local base = Constants.of("emerald"):flag("FLAG_VISITED_LITTLEROOT_TOWN")
      accept = function(op, id) return op == "setflag" and base ~= nil and id >= base and id < base + 16 end
    else
      accept = function(op) return op == "setworldmapflag" end
    end
    local ids = M.scanFlags(bundle.scripts, key, accept)
    if #ids > 0 then derived[mapId] = ids end
    return derived[mapId]
  end
  mod.events:on("map.entered", function(e)
    local mapId = e and e.mapId
    local r = regionOf(mapId)
    if not r then return end
    if r.cross then
      -- (entry 65535 is no flag of the game's: the player has been to this region)
      foreignFlags(r)[65535] = true
      local ids = r.visits[mapId]
      if ids then
        local store = foreignFlags(r)
        for _, id in ipairs(ids) do store[id] = true end
      end
    elseif r.derive then
      local ids = nativeVisits(r, mapId)
      local okS, Space = pcall(require, "src.core.game3.scripting.space")
      if ids and okS and Space and Space.store then
        for _, id in ipairs(ids) do pcall(Flags.setFlag, Space.store, Space.vm and Space.vm.ctx or nil, id, true) end
      end
    end
  end)

  -- ---- Fly: same-game regions land on the imported copies -------------
  local function copyOf(r, orig)
    local rest = orig:sub(1, #r.prefix) == r.prefix and orig:sub(#r.prefix + 1) or orig
    return r.region .. rest
  end
  local function native(mapId)
    local maps = St.maps
    if not maps or maps[mapId] then return nil end
    for _, r in ipairs(St.regions) do
      if not r.cross and r.region then
        local copy = copyOf(r, mapId)
        if maps[copy] then return copy end
      end
    end
    return nil
  end

  if not first then return end

  -- ---- shared wrappers (installed once, for every region) -------------
  local flyDestination, flyTo = Field.flyDestination, Field.flyTo
  Field.flyDestination = function(section)
    local p = St.pending
    if p then St.pending = nil; return p end
    return flyDestination(section)
  end
  Field.flyTo = function(section, mon, info)
    local dest = (info and info.dest) or Field.flyDestination(section)
    if type(dest) == "table" and type(dest.map) == "string" then
      local copy = native(dest.map)
      if copy then
        local d = {}
        for k, v in pairs(dest) do d[k] = v end
        d.map = copy
        info = { dest = d, posWithinMapSec = info and info.posWithinMapSec }
        return flyTo(section, mon, info)
      end
    end
    return flyTo(section, mon, info)
  end

  -- ---- "act as the other game" ----------------------------------------
  local function foreignRun(r, fn, ...)
    local saved = GV.current
    St.scope = St.scope + 1
    St.cur = r
    GV.current = r.game
    local ok, a, b = pcall(fn, ...)
    GV.current = saved
    St.scope = St.scope - 1
    if St.scope == 0 then St.cur = nil end
    if not ok then error(a, 0) end
    return a, b
  end

  -- the other game's flags (the mod's own save data) and texts
  local getFlag, getVar = Flags.getFlag, Flags.getVar
  Flags.getFlag = function(store, ctx, id)
    if St.scope > 0 and St.cur then return foreignFlags(St.cur)[id] == true end
    return getFlag(store, ctx, id)
  end
  Flags.getVar = function(store, ctx, id)
    if St.scope > 0 and St.cur then return 0 end
    return getVar(store, ctx, id)
  end
  local function readLua(r, rel)
    local bytes = CacheFs.readAt(r.prefixDir .. rel)
    local chunk = bytes and load(bytes, "=" .. rel, "t", {})
    if not chunk then return nil end
    local ok, v = pcall(chunk)
    return ok and type(v) == "table" and v or nil
  end
  local texts = {}
  local ir, has = RomText.ir, RomText.has
  local function foreignText(r, key)
    local t = texts[r.game]
    if t == nil then t = readLua(r, "data/generated/gba/scripts/text.lua") or false; texts[r.game] = t end
    return t and t[key] or nil
  end
  RomText.ir = function(key)
    if St.scope > 0 and St.cur then
      local v = foreignText(St.cur, key)
      if v ~= nil then return v end
    end
    return ir(key)
  end
  RomText.has = function(key)
    if St.scope > 0 and St.cur and foreignText(St.cur, key) ~= nil then return true end
    return has(key)
  end

  -- Emerald's screen reads its pictures and tables by path
  local okKit, Kit = pcall(require, "src.ui.game3.rse.scene_kit")
  local kImage, kLoad
  local skinImage
  local manifests = {}
  -- Emerald's screen inside FireRed / LeafGreen shows the player of the game being played
  local function emeraldIcon(r, path)
    local ui = St.ui
    if not (ui and ui.icon and r.origin == "emerald") then return nil end
    local man = manifests[r.game .. ":data/generated/gba/rse/region_map/manifest.lua"]
    local sp = type(man) == "table" and man.sprites
    if not sp then return nil end
    for _, e in ipairs({ sp.brendan, sp.may }) do
      if (type(e) == "table" and e.png or e) == path then return ui.icon end
    end
    return nil
  end
  if okKit and Kit then
    local images = {}
    kImage, kLoad = Kit.image, Kit.loadLua
    Kit.image = function(path)
      if skinImage and type(path) == "string" and path:sub(1, 17) == "editor:regionmap:" then return skinImage(path) end
      local r = St.scope > 0 and St.cur
      if not (r and type(path) == "string") then return kImage(path) end
      local own = emeraldIcon(r, path)
      if own then return own end
      local key = r.game .. ":" .. path
      local hit = images[key]
      if hit ~= nil then return hit or nil end
      local img = false
      local bytes = CacheFs.readAt(r.prefixDir .. path)
      if bytes then
        local ok, data = pcall(love.image.newImageData, love.data.newByteData(bytes))
        if ok then img = love.graphics.newImage(data); img:setFilter("nearest", "nearest") end
      end
      images[key] = img
      return img or nil
    end
    Kit.loadLua = function(path)
      local r = St.scope > 0 and St.cur
      if not (r and type(path) == "string") then return kLoad(path) end
      local key = r.game .. ":" .. path
      local hit = manifests[key]
      if hit ~= nil then return hit or nil end
      local t = readLua(r, path) or false
      manifests[key] = t
      return t or nil
    end
  end

  -- FireRed's screen finds a map's place in its list of maps by name; the
  -- imported copies are matched by their names instead
  local okMC, MC = pcall(require, "src.import.gba.map_catalog")
  if okMC and MC then
    local function norm(id)
      id = tostring(id):gsub("^EM_KANTO_", ""):gsub("^FR_KANTO_", ""):gsub("^FR_", ""):gsub("^SEVII_", "")
      return (id:gsub("[_%s]", ""):upper())
    end
    local slotKeyFor, resolve = MC.slotKeyFor, MC.resolve
    MC.slotKeyFor = function(id, ...)
      if St.scope > 0 and type(id) == "string" then
        local h = 0
        for c in norm(id):gmatch(".") do h = (h * 31 + c:byte()) % 1000003 end
        return "0_" .. h
      end
      return slotKeyFor(id, ...)
    end
    MC.resolve = function(a, b)
      if St.scope > 0 and type(a) == "string" and b == nil then return a end
      return resolve(a, b)
    end
  end

  -- `over`: where the player "is" for a map of a region they are not in
  local NONE = {}
  local function proxy(s, r, over)
    local empty = {}
    return setmetatable({}, {
      __index = function(_, k)
        if r and k == "version" then return r.game end
        if r and k == "flags" then return empty end
        local o = over and over[k]
        if o ~= nil then if o == NONE then return nil end return o end
        return s[k]
      end,
      __newindex = function(_, k, v) s[k] = v end,
    })
  end

  -- the other game's Fly destinations, on the imported maps
  local flyData = {}
  local function foreignDest(r, sec)
    local data = flyData[r.game]
    if data == nil then
      local t = readLua(r, "data/generated/gba/region_map/fly_destinations.lua")
      data = {}
      for _, row in pairs(t and t.fly_destinations or {}) do data[tonumber(row.mapsec)] = row end
      flyData[r.game] = data
    end
    local row = data[tonumber(sec)]
    if not row then return nil end
    local copy = copyOf(r, row.map)
    if not (St.maps and St.maps[copy]) then return nil end
    return { mapsec = tonumber(sec), map = copy, x = row.x, y = row.y }
  end

  -- ---- the screens ------------------------------------------------------
  local okRse, Rse = pcall(require, "src.ui.game3.rse.region_map")
  local okFr, Fr = pcall(require, "src.ui.game3.region_map")

  -- ---- the other region's map from anywhere -------------------------------
  -- Either map screen can be switched (SELECT) to the other region's. A region
  -- the player is not in is shown from its harbour town, without the player.
  local ANCHOR = { emerald = "SLATEPORT_CITY", firered = "VERMILION_CITY" }
  local NAMES = { emerald = "HOENN", firered = "KANTO" }
  local function crossRegion()
    for _, r in ipairs(St.regions) do
      if r.cross and r.game then return r end
    end
    return nil
  end
  local function anchorMap(r)
    local maps = St.maps
    if not maps then return nil end
    if r then
      local id = r.region .. ANCHOR[r.origin]
      return maps[id] and id or nil
    end
    local name = ANCHOR[St.host == "frlg" and "firered" or "emerald"]
    local best
    for id in pairs(maps) do
      if type(id) == "string" and id:sub(-#name) == name and not regionOf(id) then
        local head = id:sub(1, #id - #name)
        if (head == "" or head:match("^%u%u_$")) and (not best or #id < #best) then best = id end
      end
    end
    return best
  end
  local function awayAt(id)
    return { map = id, x = 0, y = 0, escapeWarp = NONE, dynamicWarp = NONE }
  end
  local function isFemale(s)
    local g = s and s.gender
    return g == 1 or g == "female" or g == "girl" or g == "F" or (s and s.playerGender == 1) or false
  end
  local okGpu, FrGpu = pcall(require, "src.ui.game3.region_map_gpu")
  local gImage = okGpu and FrGpu and FrGpu.image or nil
  -- the picture of the player the game being played uses on its own map
  local function hostIcon(s)
    if St.host == "frlg" then
      if not gImage then return nil end
      local ok, img = pcall(gImage, isFemale(s) and "player_leaf" or "player_red")
      return ok and img or nil
    end
    if not (kLoad and kImage and okRse and Rse) then return nil end
    local okM, man = pcall(kLoad, (Rse.SUB or "data/generated/gba/rse/region_map") .. "/manifest.lua")
    local sp = okM and type(man) == "table" and man.sprites
    local e = sp and (isFemale(s) and sp.may or sp.brendan)
    local path = type(e) == "table" and e.png or e
    if type(path) ~= "string" then return nil end
    local okI, img = pcall(kImage, path)
    return okI and img or nil
  end
  local blank
  local function noIcon()
    if blank == nil then
      local ok, img = pcall(function() return love.graphics.newImage(love.image.newImageData(16, 16)) end)
      blank = ok and img or false
    end
    return blank or nil
  end
  -- FireRed's screen draws the player from its own pictures
  if gImage and not FrGpu._regionImage then
    FrGpu._regionImage = gImage
    FrGpu.image = function(name)
      local fk = St.frSkin
      if fk and name == "kanto_map" and St.frPicture then
        local pic = St.frPicture(fk)
        if pic then return pic end
      end
      local ui = St.ui
      if ui and ui.tbl == Fr and (name == "player_red" or name == "player_leaf") then
        if ui.away then
          local none = noIcon()
          if none then return none end
        elseif ui.icon then
          return ui.icon
        end
      end
      return gImage(name)
    end
  end

  -- FireRed's own screen on the imported copies of FireRed's maps: only the
  -- map lookups need the copies matched by name
  local function nativeRun(fn, ...)
    St.scope = St.scope + 1
    local ok, a, b = pcall(fn, ...)
    St.scope = St.scope - 1
    if not ok then error(a, 0) end
    return a, b
  end

  local function wrapHost(tbl, names, r)
    for _, name in ipairs(names) do
      local fn = tbl[name]
      if type(fn) == "function" and not rawget(tbl, "_regionWrap_" .. name) then
        tbl["_regionWrap_" .. name] = true
        tbl[name] = function(...)
          local cur = St.ui
          if cur and cur.tbl == tbl then
            if cur.native then return nativeRun(fn, ...) end
            return foreignRun(cur.r, fn, ...)
          end
          return fn(...)
        end
      end
    end
  end

  -- Emerald's screen inside FireRed / LeafGreen
  local function openEmerald(r, opts, away)
    local s = proxy(opts.session, r)
    local fly = opts.mode == "fly"
    local anchor = away and anchorMap(r) or nil
    if away and not anchor then return false, "no harbour map" end
    local Runtime = require("src.core.game3.runtime")
    local game = Runtime._game
    local gdata = game and game.data
    local real = gdata and gdata.maps
    local base = r.secBase
    local function conv(def)
      local v = type(def) == "table" and tonumber(def.regionMapSectionId)
      if v and base > 0 and v >= base then return setmetatable({ regionMapSectionId = v - base }, { __index = def }) end
      return def
    end
    local Map = require("src.core.game3.map")
    local cur = Map.currentDef and Map.currentDef()
    if anchor then cur = real and real[anchor] end
    St.ui = { tbl = Rse.Host, r = r, away = away, icon = hostIcon(opts.session) }
    wrapHost(Rse.Host, { "update", "draw", "handleInput" }, r)
    local function done(picked)
      St.ui = nil
      if not picked and opts.onClose then opts.onClose() end
    end
    local ok, err = pcall(function()
      if real and base > 0 then
        gdata.maps = setmetatable({}, { __index = function(_, k) return conv(real[k]) end })
      end
      local okS, e2 = pcall(foreignRun, r, Rse._regionShow or Rse.show, {
        session = s, mode = fly and "fly" or "wall", mapDef = conv(cur),
        onPick = function(sec)
          local dest = foreignDest(r, sec)
          if not dest then return false end
          St.pending = dest
          if opts.onPick then opts.onPick(sec) end
          return true
        end,
        onClose = done,
      })
      if real and base > 0 then gdata.maps = real end
      if not okS then error(e2, 0) end
      if away and type(e2) == "table" then e2.showPlayerIcon = false end
    end)
    if not ok then
      if real and gdata then gdata.maps = real end
      St.ui = nil
      return false, err
    end
    return true
  end

  -- FireRed's screen inside Emerald
  local function openFireRed(r, opts, away)
    local anchor = away and anchorMap(r) or nil
    if away and not anchor then return false, "no harbour map" end
    local s = proxy(opts.session, r, anchor and awayAt(anchor) or nil)
    St.ui = { tbl = Fr, r = r, away = away, icon = hostIcon(opts.session) }
    wrapHost(Fr, { "update", "draw", "handleInput" }, r)
    local ok, err = pcall(foreignRun, r, Fr._regionShow or Fr.show, {
      session = s, mode = opts.mode,
      onPick = function(sym, mapsec)
        local sec = tonumber(mapsec) or tonumber(sym)
        local dest = sec and foreignDest(r, sec)
        if not dest then return false end
        St.pending = dest
        St.ui = nil
        if opts.onPick then opts.onPick(sec, { posWithinMapSec = 0 }) end
        return true
      end,
      onClose = function(picked)
        St.ui = nil
        if not picked and opts.onClose then opts.onClose() end
      end,
    })
    if not ok then St.ui = nil; return false, err end
    return true
  end

  local function currentRegion()
    local okM, Map = pcall(require, "src.core.game3.map")
    local id = okM and Map and Map.current
    local r = regionOf(id)
    return r and r.cross and r or nil
  end

  -- ---- Kanto on Emerald's own map screen ---------------------------------
  -- The screen, cursor, frame, Fly icons and player icon stay the game's own.
  -- Only what it shows is swapped: the picture, the grid of places, their
  -- names and the Fly spots, all read from the player's FireRed import.
  local SKIN_NONE, SKIN_OFFX = 255, 3
  local FR_VISIT = {
    MAPSEC_PALLET_TOWN = "FLAG_WORLD_MAP_PALLET_TOWN", MAPSEC_VIRIDIAN_CITY = "FLAG_WORLD_MAP_VIRIDIAN_CITY",
    MAPSEC_PEWTER_CITY = "FLAG_WORLD_MAP_PEWTER_CITY", MAPSEC_CERULEAN_CITY = "FLAG_WORLD_MAP_CERULEAN_CITY",
    MAPSEC_LAVENDER_TOWN = "FLAG_WORLD_MAP_LAVENDER_TOWN", MAPSEC_VERMILION_CITY = "FLAG_WORLD_MAP_VERMILION_CITY",
    MAPSEC_CELADON_CITY = "FLAG_WORLD_MAP_CELADON_CITY", MAPSEC_FUCHSIA_CITY = "FLAG_WORLD_MAP_FUCHSIA_CITY",
    MAPSEC_CINNABAR_ISLAND = "FLAG_WORLD_MAP_CINNABAR_ISLAND", MAPSEC_INDIGO_PLATEAU = "FLAG_WORLD_MAP_INDIGO_PLATEAU_EXTERIOR",
    MAPSEC_SAFFRON_CITY = "FLAG_WORLD_MAP_SAFFRON_CITY", MAPSEC_ONE_ISLAND = "FLAG_WORLD_MAP_ONE_ISLAND",
    MAPSEC_TWO_ISLAND = "FLAG_WORLD_MAP_TWO_ISLAND", MAPSEC_THREE_ISLAND = "FLAG_WORLD_MAP_THREE_ISLAND",
    MAPSEC_FOUR_ISLAND = "FLAG_WORLD_MAP_FOUR_ISLAND", MAPSEC_FIVE_ISLAND = "FLAG_WORLD_MAP_FIVE_ISLAND",
    MAPSEC_SEVEN_ISLAND = "FLAG_WORLD_MAP_SEVEN_ISLAND", MAPSEC_SIX_ISLAND = "FLAG_WORLD_MAP_SIX_ISLAND",
    MAPSEC_ROUTE_4_POKECENTER = "FLAG_WORLD_MAP_ROUTE4_POKEMON_CENTER_1F",
    MAPSEC_ROUTE_10_POKECENTER = "FLAG_WORLD_MAP_ROUTE10_POKEMON_CENTER_1F",
  }
  local SKIN_PICTURES = { [0] = "kanto_map", "sevii123_map", "sevii45_map", "sevii67_map" }
  local SKIN_TITLES = { [0] = "KANTO", "SEVII", "SEVII", "SEVII" }
  local skinData, skins, skinPictures = {}, {}, {}

  -- FireRed's picture has its map in a window (24..215 across, from 16 down)
  -- with the top row of places 16 lower than Emerald's. It is moved up, set
  -- between two dark side panels with a white edge (Kanto is 6 squares
  -- narrower than Hoenn), its own Cancel button is painted out, and the rest
  -- is sea (the PokeNav scrolls a 512 x 512 picture).
  local PANEL, PANEL_EDGE = { 24 / 255, 40 / 255, 88 / 255 }, { 248 / 255, 248 / 255, 248 / 255 }
  local function buildPicture(r, name)
    local bytes = CacheFs.readAt(r.prefixDir .. "data/generated/gba/region_map/" .. name .. ".png")
    if not bytes then return nil end
    local src = love.image.newImageData(love.data.newByteData(bytes))
    if src:getWidth() < 240 or src:getHeight() < 160 then return nil end
    local sea = { { src:getPixel(215, 16) }, { src:getPixel(215, 17) } }
    local out = love.image.newImageData(512, 512)
    out:mapPixel(function(x, y)
      local c = sea[y % 2 + 1]
      if y < 160 and x < 240 then
        if x == 23 or x == 216 then
          c = PANEL_EDGE
        elseif x < 23 or x > 216 then
          c = PANEL
        else
          local sy = y + 16
          if sy < 160 and not (x >= 196 and x < 212 and sy >= 132 and sy < 148) then
            return src:getPixel(x, sy)
          end
        end
      end
      return c[1], c[2], c[3], 1
    end)
    local img = love.graphics.newImage(out)
    img:setFilter("nearest", "nearest")
    return img
  end
  skinImage = function(path)
    local hit = skinPictures[path]
    if hit ~= nil then return hit or nil end
    local game, name = path:match("^editor:regionmap:([^:]+):(.+)$")
    local img = false
    for _, r in ipairs(St.regions) do
      if r.game == game and r.cross then
        local ok, res = pcall(buildPicture, r, name)
        img = ok and res or false
        break
      end
    end
    skinPictures[path] = img
    return img or nil
  end

  local function kantoData(r)
    local d = skinData[r.game]
    if d ~= nil then return d or nil end
    skinData[r.game] = false
    local dir = "data/generated/gba/region_map/"
    local lay, geo, secs = readLua(r, dir .. "layouts.lua"), readLua(r, dir .. "section_geometry.lua"), readLua(r, dir .. "map_sections.lua")
    if not (lay and type(lay[0]) == "table" and geo and type(geo.topLeft) == "table" and type(geo.dimensions) == "table"
        and secs and type(secs.sections) == "table") then
      return nil
    end
    d = { layouts = lay, geometry = geo, sections = secs.sections, flags = {} }
    local okC, C = pcall(Constants.of, "firered")
    for m, row in pairs(secs.sections) do
      local name = type(row) == "table" and FR_VISIT[row.id]
      if name and okC and C then
        local okFlag, id = pcall(C.flag, C, name)
        if okFlag and tonumber(id) then d.flags[m] = tonumber(id) end
      end
    end
    skinData[r.game] = d
    return d
  end
  -- which of FireRed's four pictures a place is on: 0 Kanto, 1..3 the Sevii Islands
  local function pictureOf(d, sec)
    sec = tonumber(sec)
    local lists = d.layouts.seviiMapsecs
    if sec and type(lists) == "table" then
      for j = 0, 2 do
        for _, m in pairs(lists[j] or {}) do
          if m == sec then return j + 1 end
        end
      end
    end
    return 0
  end
  local function kantoSkin(r, idx)
    if not (St.host == "rse" and r and r.origin == "firered" and r.game and okRse and Rse and kImage) then return nil end
    idx = tonumber(idx) or 0
    local key = r.game .. ":" .. idx
    local k = skins[key]
    if k ~= nil then return k or nil end
    skins[key] = false
    local d = kantoData(r)
    local L = d and d.layouts[idx]
    if not (L and type(L.map) == "table") then return nil end
    local okH, host = pcall(Rse._regionManifest or Rse.manifest)
    if not (okH and type(host) == "table" and type(host.layers) == "table") then return nil end
    local path = "editor:regionmap:" .. r.game .. ":" .. SKIN_PICTURES[idx]
    if not skinImage(path) then return nil end
    local grid, onGrid = {}, {}
    for y = 1, 15 do
      local row, from = {}, L.map[y - 1]
      for x = 1, 28 do row[x] = SKIN_NONE end
      for x = 0, 21 do
        local m = type(from) == "table" and tonumber(from[x])
        if m and d.sections[m] then
          row[x + SKIN_OFFX + 1] = m
          onGrid[m] = true
        end
      end
      grid[y] = row
    end
    local entries, names = {}, {}
    for m, tl in pairs(d.geometry.topLeft) do
      local dim = d.geometry.dimensions[m]
      if type(tl) == "table" then
        entries[m] = { x = (tonumber(tl[1]) or 0) + SKIN_OFFX, y = tonumber(tl[2]) or 0,
          width = math.max(1, type(dim) == "table" and tonumber(dim[1]) or 1),
          height = math.max(1, type(dim) == "table" and tonumber(dim[2]) or 1) }
      end
    end
    for m, row in pairs(d.sections) do names[m] = type(row) == "table" and tostring(row.name or "") or "" end
    for m, e in pairs(entries) do e.name = names[m] or "" end
    local empty = {}
    local man = setmetatable({
      layers = setmetatable({ map = { png = path } }, { __index = host.layers }),
      layout = grid,
      -- (Ruby / Sapphire's PokeNav reads these two)
      map = { png = path }, sections = entries,
      -- no place on this map is one of Hoenn's special ones
      mapsecs = setmetatable({ NONE = SKIN_NONE, LITTLEROOT_TOWN = 1, EVER_GRANDE_CITY = 0 }, { __index = function() return -9 end }),
      offMap = empty, aquaHideoutOld = empty, marineCaveMapSecIds = empty, specialPlaces = empty,
      terraOrMarineCaveMapSecIds = empty, marineCaveCoords = empty, multiNameFlyDestinations = empty,
      redOutlineFlyDestinations = empty, heal = empty,
    }, { __index = host })
    k = { r = r, idx = idx, man = man, entries = entries, names = names, onGrid = onGrid, data = d, title = SKIN_TITLES[idx] }
    skins[key] = k
    return k
  end
  local function skinVisited(k, sec)
    local flag = k.data.flags[sec]
    return flag ~= nil and foreignFlags(k.r)[flag] == true
  end
  local function skinCanFly(k, sec)
    return k.data.flags[sec] ~= nil and k.onGrid[sec] == true and foreignDest(k.r, sec) ~= nil
  end

  if St.host == "rse" and okRse and Rse and not Rse._regionManifest then
    local TYPE = Rse.TYPE or { NONE = 0, ROUTE = 1, CITY_CANFLY = 2, CITY_CANTFLY = 3 }
    Rse._regionManifest = Rse.manifest
    Rse.manifest = function(...)
      local k = St.skin
      if k then return k.man end
      return Rse._regionManifest(...)
    end
    local secType, mapName, correct = Rse.mapSecType, Rse.mapName, Rse.correctSpecialMapSecId
    Rse.mapSecType = function(s, id)
      local k = St.skin
      if not k then return secType(s, id) end
      id = tonumber(id)
      if not id or id == SKIN_NONE or not k.names[id] then return TYPE.NONE end
      if skinCanFly(k, id) then return skinVisited(k, id) and TYPE.CITY_CANFLY or TYPE.CITY_CANTFLY end
      return TYPE.ROUTE
    end
    Rse.mapName = function(id)
      local k = St.skin
      if not k then return mapName(id) end
      return k.names[tonumber(id) or -1] or ""
    end
    Rse.correctSpecialMapSecId = function(s, id)
      if St.skin then return id end
      return correct(s, id)
    end
    local okMs, Mapsec = pcall(require, "src.ui.game3.rse.mapsec")
    if okMs and type(Mapsec) == "table" and type(Mapsec.entry) == "function" then
      local entry, name = Mapsec.entry, Mapsec.name
      Mapsec.entry = function(sec)
        local k = St.skin
        if k then return k.entries[tonumber(sec) or -1] end
        return entry(sec)
      end
      if type(name) == "function" then
        Mapsec.name = function(sec)
          local k = St.skin
          if k then return k.names[tonumber(sec) or -1] or "" end
          return name(sec)
        end
      end
    end
    -- the region's name in the corner of the wall map
    local plain = RomText.plain
    if type(plain) == "function" then
      RomText.plain = function(key, ...)
        local k = St.skin
        if k and key == "gText_Hoenn" then return k.title end
        return plain(key, ...)
      end
    end
  end

  -- the Fly icons, in the game's own shapes, for this region's Fly spots
  local function skinFlyIcons(s, k)
    if type(s) ~= "table" or s.mode ~= "fly" then return end
    local x0, y0 = Rse.CURSOR_X_MIN or 1, Rse.CURSOR_Y_MIN or 2
    local icons = {}
    for sec in pairs(k.data.flags) do
      local e = k.entries[sec]
      if e and skinCanFly(k, sec) then
        local shape = 0
        if e.width == 2 then shape = 1 elseif e.height == 2 then shape = 2 end
        local can = skinVisited(k, sec)
        icons[#icons + 1] = { sec = sec, x = (e.x + x0) * 8 + 4, y = (e.y + y0) * 8 + 4,
          frame = can and (shape + 1) or (shape + 4), flicker = can, timer = 0, visible = true }
      end
    end
    table.sort(icons, function(a, b) return a.sec < b.sec end)
    s.flyIcons = icons
    if Rse.updateFlyText then pcall(Rse.updateFlyText, s) end
  end

  local function openSkin(r, opts, away)
    local okM, Map = pcall(require, "src.core.game3.map")
    local cur = okM and Map and Map.currentDef and Map.currentDef() or nil
    local d = kantoData(r)
    local k = d and kantoSkin(r, away and 0 or pictureOf(d, type(cur) == "table" and cur.regionMapSectionId))
    if not k then return false end
    local o = {}
    for key, v in pairs(opts) do o[key] = v end
    o.mode = opts.mode == "fly" and "fly" or "wall"
    if away then
      local anchor = anchorMap(r)
      if not anchor then return false end
      o.mapDef = St.maps[anchor]
    end
    St.skin = k
    local ok, state = pcall(Rse._regionShow or Rse.show, o)
    if not ok then St.skin = nil; return false end
    if type(state) == "table" then
      if away then state.showPlayerIcon = false end
      skinFlyIcons(state, k)
    end
    return true
  end

  -- ---- Hoenn on FireRed / LeafGreen's own map screen ----------------------
  -- The screen stays the game's own (frame, cursor, Fly icons, Red / Leaf,
  -- name box, buttons). It is handed Hoenn through the things it reads: the
  -- grid of places, their names, which have been visited, the picture and
  -- where the player is. Hoenn is 28 squares wide and the screen shows 22, so
  -- the map slides sideways when the cursor is pushed against an edge.
  --
  -- The screen knows places by FireRed's own place numbers, and a town is one
  -- because its number is one of FireRed's Fly towns. So each Hoenn place on
  -- the map borrows a FireRed number of the right kind while the screen is open.
  local FR_NONE, FR_COLS, HOENN_COLS = 197, 22, 28
  local FR_TOWN_SLOTS = { 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 143, 144, 145, 146, 147, 148, 149 }
  local okRX, RegionExtract = pcall(require, "src.import.gba.region_map_extract")
  local okMSX, FrSections = pcall(require, "src.import.gba.map_sections_extract")
  local okPos, FrPosition = pcall(require, "src.ui.game3.region_map_position")
  local hoennSkins = {}
  local function hoennSkin(r)
    if not (St.host == "frlg" and r and r.origin == "emerald" and r.game and okFr and Fr and gImage
        and okRX and type(RegionExtract) == "table" and okMSX and type(FrSections) == "table"
        and type(FrSections.SECTIONS) == "table" and okPos and type(FrPosition) == "table") then
      return nil
    end
    local k = hoennSkins[r.game]
    if k ~= nil then return k or nil end
    hoennSkins[r.game] = false
    local man = readLua(r, "data/generated/gba/rse/region_map/manifest.lua")
    local pack = readLua(r, "data/generated/gba/region_map/map_sections.lua")
    local grid, sections = man and man.layout, pack and pack.sections
    if not (type(grid) == "table" and type(grid[1]) == "table" and type(sections) == "table") then return nil end
    local okC, C = pcall(Constants.of, "emerald")
    local okB, base = pcall(function() return C:flag("FLAG_VISITED_LITTLEROOT_TOWN") end)
    base = okC and okB and tonumber(base) or nil
    local first = type(man.mapsecs) == "table" and tonumber(man.mapsecs.LITTLEROOT_TOWN) or 0
    local last = type(man.mapsecs) == "table" and tonumber(man.mapsecs.EVER_GRANDE_CITY) or 15
    -- FireRed numbers to lend: its Fly towns for Hoenn's, any other place for the rest
    local townSym = {}
    for sym in pairs(FR_VISIT) do townSym[sym] = true end
    local plain = {}
    for m, row in pairs(FrSections.SECTIONS) do
      if type(m) == "number" and m ~= FR_NONE and type(row) == "table" and type(row.id) == "string" and not townSym[row.id] then
        plain[#plain + 1] = m
      end
    end
    table.sort(plain)
    local used, order = {}, {}
    for y = 1, 15 do
      for x = 1, HOENN_COLS do
        local h = type(grid[y]) == "table" and tonumber(grid[y][x])
        if h and sections[h] and not used[h] then used[h] = true; order[#order + 1] = h end
      end
    end
    table.sort(order)
    local slotOf, hoennOf, flagOf, bySym, nextTown, nextPlain = {}, {}, {}, {}, 1, 1
    for _, h in ipairs(order) do
      local slot
      if base and h >= first and h <= last and FR_TOWN_SLOTS[nextTown] and FrSections.SECTIONS[FR_TOWN_SLOTS[nextTown]] then
        slot = FR_TOWN_SLOTS[nextTown]; nextTown = nextTown + 1
        flagOf[h] = base + (h - first)
      else
        slot = plain[nextPlain]; nextPlain = nextPlain + 1
      end
      if not slot then return nil end
      slotOf[h], hoennOf[slot] = slot, h
      bySym[FrSections.SECTIONS[slot].id] = h
    end
    k = { r = r, grid = grid, sections = sections, slotOf = slotOf, hoennOf = hoennOf, flagOf = flagOf, bySym = bySym,
      sx = 0, maxSx = HOENN_COLS - FR_COLS, pictures = {} }
    -- what the screen reads: 15 rows of 22, slid by k.sx
    local rows = {}
    local map = setmetatable({}, { __index = function(_, y)
      local row = rows[y]
      if not row and type(y) == "number" then
        row = setmetatable({}, { __index = function(_, x)
          local from = type(x) == "number" and grid[y + 1]
          local h = from and tonumber(from[x + 1 + k.sx])
          return h and slotOf[h] or FR_NONE
        end })
        rows[y] = row
      end
      return row
    end })
    local none = setmetatable({}, { __index = function() return setmetatable({}, { __index = function() return FR_NONE end }) end })
    k.layouts = { [0] = { name = "hoenn", map = map, dungeon = none }, seviiMapsecs = { [0] = {}, {}, {} } }
    hoennSkins[r.game] = k
    return k
  end
  local function hoennVisited(k, h)
    local flag = k.flagOf[h]
    return flag ~= nil and foreignFlags(k.r)[flag] == true and foreignDest(k.r, h) ~= nil
  end
  -- the square of Hoenn's grid (0-based) a map def and a spot on it stand for
  local function hoennCell(k, def, x, y)
    local h = type(def) == "table" and tonumber(def.regionMapSectionId)
    if h and k.r.secBase > 0 and h >= k.r.secBase then h = h - k.r.secBase end
    local e = h and k.sections[h]
    if type(e) ~= "table" then return nil end
    local w, hgt = math.max(1, tonumber(e.width) or 1), math.max(1, tonumber(e.height) or 1)
    local cx = math.min(w - 1, math.floor((tonumber(x) or 0) / math.max(1, math.floor((tonumber(def.width) or 1) / w))))
    local cy = math.min(hgt - 1, math.floor((tonumber(y) or 0) / math.max(1, math.floor((tonumber(def.height) or 1) / hgt))))
    return (tonumber(e.x) or 0) + math.max(0, cx), (tonumber(e.y) or 0) + math.max(0, cy)
  end
  local function hoennPlayerCell(k, sess, away)
    local maps = St.maps or {}
    local def, x, y
    if away then
      local anchor = anchorMap(k.r)
      def, x, y = anchor and maps[anchor], 0, 0
    else
      def, x, y = maps[sess and sess.map], sess and sess.x, sess and sess.y
      local okM, Map = pcall(require, "src.core.game3.map")
      if not def and okM and Map and Map.currentDef then def = Map.currentDef() end
      -- indoors and in caves: where the way out is
      local esc = sess and sess.escapeWarp
      local out = type(esc) == "table" and maps[esc.map]
      local t = type(def) == "table" and tonumber(def.mapType)
      if out and (t == 4 or t == 7 or t == 8 or t == 9) then def, x, y = out, esc.x, esc.y end
    end
    local hx, hy = hoennCell(k, def, x, y)
    if not hx then return nil end
    return hx, hy
  end
  local function slideTo(k, hx)
    k.sx = math.max(0, math.min(k.maxSx, hx - math.floor(FR_COLS / 2)))
  end
  -- the picture for where the map has slid to: FireRed's own picture (its
  -- white edges and Cancel button kept) with Hoenn's map in the window
  local function hoennPicture(k)
    local hit = k.pictures[k.sx]
    if hit ~= nil then return hit or nil end
    k.pictures[k.sx] = false
    pcall(function()
      if not k.source then
        local bytes = CacheFs.readAt(k.r.prefixDir .. "data/generated/gba/rse/region_map/map.png")
        k.source = bytes and love.image.newImageData(love.data.newByteData(bytes)) or false
        local own = gImage("kanto_map")
        local w, h = own:getDimensions()
        local c = love.graphics.newCanvas(w, h)
        love.graphics.push("all")
        love.graphics.origin()
        love.graphics.setScissor()
        love.graphics.setShader()
        love.graphics.setCanvas(c)
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setBlendMode("replace", "premultiplied")
        love.graphics.draw(own, 0, 0)
        love.graphics.pop()
        k.frame = c:newImageData()
        if c.release then c:release() end
      end
      local src, own = k.source, k.frame
      if not (src and own) or src:getWidth() < 240 or src:getHeight() < 144 or own:getWidth() < 240 or own:getHeight() < 160 then return end
      local s1, s2 = { own:getPixel(215, 16) }, { own:getPixel(215, 17) }
      local function sea(r, g, b)
        return (math.abs(r - s1[1]) < 0.02 and math.abs(g - s1[2]) < 0.02 and math.abs(b - s1[3]) < 0.02)
          or (math.abs(r - s2[1]) < 0.02 and math.abs(g - s2[2]) < 0.02 and math.abs(b - s2[3]) < 0.02)
      end
      local off = 8 * k.sx - 24
      local out = love.image.newImageData(240, 160)
      out:mapPixel(function(x, y)
        local r, g, b, a = own:getPixel(x, y)
        if x >= 24 and x < 216 and y >= 16 then
          -- (the Cancel button stays where FireRed has it)
          if not (x >= 196 and x < 212 and y >= 132 and y < 148 and not sea(r, g, b)) then
            return src:getPixel(x + off, y - 16)
          end
        end
        return r, g, b, a
      end)
      local img = love.graphics.newImage(out)
      img:setFilter("nearest", "nearest")
      k.pictures[k.sx] = img
    end)
    return k.pictures[k.sx] or nil
  end
  St.frPicture = hoennPicture

  -- one Fly icon for each visited town, kept in step with the slide
  local function hoennIcons(k, state)
    local list = state and state.icons and state.icons.fly
    if type(list) ~= "table" then return end
    if not list._hoenn then
      if not (state.perms and state.perms.flyDestinations) then return end
      local shown = false
      for _, icon in ipairs(list) do if icon.visible then shown = true end end
      local new = { _hoenn = true }
      for h in pairs(k.flagOf) do
        local e = k.sections[h]
        if type(e) == "table" and hoennVisited(k, h) then
          new[#new + 1] = { region = 0, hx = tonumber(e.x) or 0, hy = tonumber(e.y) or 0, x = 0, y = -100, mapsec = k.slotOf[h], visible = shown }
        end
      end
      table.sort(new, function(a, b) return a.mapsec < b.mapsec end)
      state.icons.fly = new
      list = new
    end
    for _, icon in ipairs(list) do
      local x = icon.hx - k.sx
      if x >= 0 and x < FR_COLS then icon.x, icon.y = x, icon.hy else icon.x, icon.y = 0, -100 end
    end
  end

  -- slide the map when the cursor is held against the left or right edge;
  -- the cursor steps back one square and the screen's own move carries on
  local function hoennSlide(k, input)
    local state = Fr.state and Fr.state()
    local c = state and state.cursor
    if not (c and c.exists and c.handler == "input" and c.moveCounter == 0 and Fr.inputReady and Fr.inputReady()) then return end
    if type(input) ~= "table" or not input.isDown then return end
    local d = 0
    if input:isDown("right") and Fr.cursorX == FR_COLS - 1 and k.sx < k.maxSx then d = 1
    elseif input:isDown("left") and Fr.cursorX == 0 and k.sx > 0 then d = -1 end
    if d == 0 then return end
    k.sx = k.sx + d
    Fr.cursorX = Fr.cursorX - d
    c.spriteX = 8 * Fr.cursorX + 36
    if Fr.playerX then Fr.playerX = Fr.playerX - d end
    hoennIcons(k, state)
  end

  if St.host == "frlg" and okFr and Fr and okRX and type(RegionExtract) == "table" and not Fr._regionFlag then
    Fr._regionFlag = Fr.isFlagSet
    if type(Fr._regionFlag) == "function" then
      Fr.isFlagSet = function(name, ...)
        local k = St.frSkin
        if not k then return Fr._regionFlag(name, ...) end
        -- a FireRed town's "visited" flag asks about the Hoenn town borrowing its number
        for sym, flag in pairs(FR_VISIT) do
          if flag == name then
            local h = k.bySym[sym]
            return h ~= nil and hoennVisited(k, h)
          end
        end
        return false
      end
    end
    if okPos and type(FrPosition) == "table" then
      local cell, regionFor = FrPosition.playerCell, FrPosition.regionFor
      -- the game's own answer, for putting the player back on its map
      St.frPlayerCell = cell
      if type(cell) == "function" then
        FrPosition.playerCell = function(...)
          local k = St.frSkin
          if k and k.cell then return k.cell[1] - k.sx, k.cell[2] end
          -- (a page of the game's own map that the player is not on: start mid-map)
          if St.frForce then return 10, 7 end
          return cell(...)
        end
      end
      if type(regionFor) == "function" then
        FrPosition.regionFor = function(...)
          if St.frSkin then return 0 end
          if St.frForce then return St.frForce end
          return regionFor(...)
        end
        -- which of FireRed's four map pages a place is on
        St.frRegionFor = function(mapsec) return regionFor(mapsec, RegionExtract.LAYOUTS) end
      end
    end
  end
  -- the screen's tables, answered from Hoenn while its map is shown
  local frTablesDone = false
  local function frTables()
    if frTablesDone then return true end
    if type(RegionExtract.ensureGenerated) == "function" and not pcall(RegionExtract.ensureGenerated) then return false end
    local layouts, names = RegionExtract.LAYOUTS, RegionExtract.SECTION_NAMES
    if type(layouts) ~= "table" or type(names) ~= "table" then return false end
    RegionExtract.LAYOUTS = setmetatable({}, { __index = function(_, key)
      local k = St.frSkin
      if k then return k.layouts[key] end
      return layouts[key]
    end })
    RegionExtract.SECTION_NAMES = setmetatable({}, {
      __index = function(_, sym)
        local k = St.frSkin
        local h = k and k.bySym[sym]
        if h then return tostring(k.sections[h].name or "") end
        return names[sym]
      end,
      __newindex = function(_, sym, v) names[sym] = v end,
    })
    frTablesDone = true
    return true
  end

  local function openFrSkin(r, opts, away)
    local k = hoennSkin(r)
    if not (k and Fr._regionShow) then return false end
    local hx, hy = hoennPlayerCell(k, opts.session, away)
    if not hx then return false end
    if not frTables() then return false end
    slideTo(k, hx)
    k.cell = { hx, hy }
    St.frForce = nil
    St.frSkin = k
    if not hoennPicture(k) then St.frSkin = nil; return false end
    St.ui = away and { tbl = Fr, native = true, away = true } or nil
    if away then wrapHost(Fr, { "update", "draw", "handleInput" }) end
    local ok = pcall(Fr._regionShow, opts)
    if not ok then St.frSkin, St.ui = nil, nil; return false end
    if St.frAfterShow then St.frAfterShow() end
    return true
  end

  -- ---- which map is open, and switching it -------------------------------
  -- St.view = { side = "host" | "cross", opts = what the game asked for }
  local function track(opts, side)
    St.view = nil
    if not (crossRegion() and type(opts) == "table" and opts.session) then return opts end
    local o = {}
    for k, v in pairs(opts) do o[k] = v end
    local onPick, onClose = opts.onPick, opts.onClose
    if onPick then
      o.onPick = function(sec, ...)
        local k, fk = St.skin, St.frSkin
        St.view, St.skin, St.frSkin, St.frForce = nil, nil, nil, nil
        if fk then
          -- FireRed's screen names the town by the number it borrowed
          if St.ui and St.ui.native then St.ui = nil end
          local h = fk.hoennOf[tonumber((...)) or tonumber(sec) or -1]
          local dest = h and foreignDest(fk.r, h)
          if not dest then
            if onClose then onClose(false) end
            return false
          end
          St.pending = dest
          return onPick(h)
        end
        if k then
          -- a place on the other region's map: where its own Fly lands, on the imported maps
          local dest = foreignDest(k.r, sec)
          if not dest then
            if onClose then onClose(false) end
            return false
          end
          St.pending = dest
        end
        return onPick(sec, ...)
      end
    end
    o.onClose = function(...)
      if (St.frSkin or St.frForce) and St.ui and St.ui.native then St.ui = nil end
      St.view, St.skin, St.frSkin, St.frForce = nil, nil, nil, nil
      if onClose then return onClose(...) end
    end
    St.view = { side = side, opts = o }
    return o
  end

  -- the map of the game being played
  -- `page` (FireRed / LeafGreen): which of its own map pages to show, 0 Kanto, 1..3 the Sevii Islands
  local function openHost(opts, away, page)
    if St.host == "rse" then
      St.skin = nil
      local o = {}
      for k, v in pairs(opts) do o[k] = v end
      o.mode = opts.mode == "fly" and "fly" or "wall"
      local anchor = away and anchorMap(nil) or nil
      if away and not anchor then return false end
      if anchor then o.mapDef = St.maps[anchor] end
      local ok, state = pcall(Rse._regionShow or Rse.show, o)
      if not ok then return false end
      if away and type(state) == "table" then state.showPlayerIcon = false end
      return true
    end
    -- FireRed / LeafGreen: its own screen, also on the imported copies of its maps
    St.frSkin, St.frForce = nil, nil
    local okM, Map = pcall(require, "src.core.game3.map")
    if page ~= nil and not (away and page == 0) then
      -- the page the player is on is the game's own business; any other is shown without the player
      local natural = nil
      if not away then
        local cur = okM and Map and Map.currentDef and Map.currentDef() or nil
        local okR, n = pcall(function() return St.frRegionFor(tonumber(cur.regionMapSectionId)) end)
        natural = okR and tonumber(n) or 0
      end
      if page ~= natural then
        wrapHost(Fr, { "update", "draw", "handleInput" })
        local o2 = {}
        for k, v in pairs(opts) do o2[k] = v end
        local function done() if St.ui and St.ui.native then St.ui = nil end; St.frForce = nil end
        local onPick, onClose = opts.onPick, opts.onClose
        if onPick then o2.onPick = function(...) done(); return onPick(...) end end
        o2.onClose = function(...) done(); if onClose then return onClose(...) end end
        St.frForce = page
        St.ui = { tbl = Fr, native = true, away = true }
        local ok = pcall(nativeRun, Fr._regionShow, o2)
        if not ok then St.ui, St.frForce = nil, nil end
        if ok and St.frAfterShow then St.frAfterShow() end
        return ok
      end
    end
    local nat = not away and okM and Map and regionOf(Map.current) or nil
    if nat and (nat.cross or nat.origin ~= "firered") then nat = nil end
    if not (nat or away) then
      local ok = pcall(Fr._regionShow, opts)
      if ok and St.frAfterShow then St.frAfterShow() end
      return ok
    end
    local anchor = away and anchorMap(nil) or nil
    if away and not anchor then return false end
    wrapHost(Fr, { "update", "draw", "handleInput" }, nat)
    local o2 = {}
    for k, v in pairs(opts) do o2[k] = v end
    if anchor then o2.session = proxy(opts.session, nil, awayAt(anchor)) end
    local function done() if St.ui and St.ui.native then St.ui = nil end end
    local onPick, onClose = opts.onPick, opts.onClose
    if onPick then o2.onPick = function(...) done(); return onPick(...) end end
    o2.onClose = function(...) done(); if onClose then return onClose(...) end end
    St.ui = { tbl = Fr, r = nat, native = true, away = away }
    local ok = pcall(nativeRun, Fr._regionShow, o2)
    if not ok then St.ui = nil end
    if ok and St.frAfterShow then St.frAfterShow() end
    return ok
  end

  -- the map of the region brought in from the other game
  local function openCross(r, opts, away)
    if r.origin == "emerald" then
      -- FireRed's own screen showing this region; Emerald's screen only if that cannot be built
      if openFrSkin(r, opts, away) then return true end
      if not okRse then return false end
      return (openEmerald(r, { session = opts.session, mode = opts.mode == "fly" and "fly" or "wall",
        onPick = opts.onPick, onClose = opts.onClose }, away)) == true
    end
    -- Emerald's own screen showing this region; FireRed's screen only if that cannot be built
    if openSkin(r, opts, away) then return true end
    if not okFr then return false end
    return (openFireRed(r, { session = opts.session, mode = opts.mode == "fly" and "fly" or (opts.mode or "normal"),
      onPick = opts.onPick, onClose = opts.onClose }, away)) == true
  end

  local function closeQuietly()
    if okFr and Fr and Fr.isOpen and Fr.isOpen() then pcall(Fr.close, true) end
    if okRse and Rse and Rse.Host and Rse.Host._s then
      Rse.Host._s = nil
      local okSt, Stack = pcall(require, "src.ui.game3.stack")
      if okSt and Stack and Stack.pop then pcall(Stack.pop, Rse.ID) end
    end
    St.ui, St.skin, St.frSkin, St.frForce, St.frMenu = nil, nil, nil, nil, nil
  end

  local function switchView()
    local v, r = St.view, crossRegion()
    if not (v and r) then return false end
    local here = currentRegion()
    local to = v.side == "host" and "cross" or "host"
    closeQuietly()
    local ok
    if to == "cross" then ok = openCross(r, v.opts, here ~= r) else ok = openHost(v.opts, here ~= nil) end
    if ok then
      v.side = to
    else
      -- back to the one that was open
      closeQuietly()
      if v.side == "cross" then ok = openCross(r, v.opts, here ~= r) else ok = openHost(v.opts, here ~= nil) end
      if not ok then
        St.view = nil
        if v.opts.onClose then pcall(v.opts.onClose) end
      end
    end
    return true
  end
  St.switchView = switchView

  local function pressed(input, key)
    return type(input) == "table" and input.wasPressed and input:wasPressed(key) or false
  end

  -- ---- FireRed / LeafGreen: the map screen's own switch button ------------
  -- The game's button (bottom right of the map) opens a list of its map
  -- pages. Once the player has been to Hoenn, the button is always there and
  -- its list is this one: Kanto, the Sevii pages the game has unlocked, and
  -- Hoenn. It is drawn from the game's own menu picture, with a panel for
  -- Hoenn drawn the same way from Hoenn's grid of places.
  local FR_BUTTON_X, FR_BUTTON_Y = 21, 11
  local function hoennReached()
    local r = crossRegion()
    if St.host == "frlg" and r and r.origin == "emerald" and next(foreignFlags(r)) ~= nil then return r end
    return nil
  end
  local function frMenuEntries()
    local r = hoennReached()
    if not (r and okFr and Fr and Fr._regionShow and hoennSkin(r)) then return nil end
    local flag = Fr._regionFlag or Fr.isFlagSet
    local list = { 0 }
    local ok1, a = pcall(flag, "FLAG_SYS_SEVII_MAP_123")
    local ok2, b = pcall(flag, "FLAG_SYS_SEVII_MAP_4567")
    if ok2 and b == true then list = { 0, 1, 2, 3 }
    elseif ok1 and a == true then list = { 0, 1 } end
    list[#list + 1] = "cross"
    return list, r
  end
  St.frAfterShow = function()
    if not hoennReached() then return end
    local state = Fr.state and Fr.state()
    if type(state) == "table" and type(state.perms) == "table" then
      state.perms.switchButton = true
      -- (swapped from the list: straight in, without the map unfolding again)
      if St.frReopen then
        state.perms.openAnim = false
        state._regionNoAnim = true
      end
    end
  end
  local frMenuPics, frMenuSource, frQuads = {}, nil, {}
  local function frMenuPicture(entries, r)
    local n = #entries
    local pitch = n > 4 and 28 or 32
    local key = table.concat(entries, ",")
    local hit = frMenuPics[key]
    if hit ~= nil then return hit or nil, pitch end
    frMenuPics[key] = false
    pcall(function()
      if frMenuSource == nil then
        frMenuSource = false
        local own = gImage("switch_menu_all")
        local w, h = own:getDimensions()
        local c = love.graphics.newCanvas(w, h)
        love.graphics.push("all")
        love.graphics.origin()
        love.graphics.setScissor()
        love.graphics.setShader()
        love.graphics.setCanvas(c)
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setBlendMode("replace", "premultiplied")
        love.graphics.draw(own, 0, 0)
        love.graphics.pop()
        frMenuSource = c:newImageData()
        if c.release then c:release() end
      end
      local src = frMenuSource
      local k = hoennSkin(r)
      if not (src and k) or src:getWidth() < 168 or src:getHeight() < 152 then return end
      local sea = { src:getPixel(80, 40) }
      local ROUTE, TOWN, WATER = { 222 / 255, 156 / 255, 58 / 255 }, { 1, 58 / 255, 16 / 255 }, { 90 / 255, 132 / 255, 173 / 255 }
      local RIM = { 107 / 255, 66 / 255, 66 / 255 }
      -- Hoenn's towns, marked as the game marks Kanto's: a red dot with a dark rim, four pixels across
      local MARK = { ".dd.", "dRRd", "dRRd", ".dd." }
      -- (the panel's inside is 28 rows, or 24 when five panels share the screen; Hoenn's 15 rows are
      -- fitted to it with a row to spare top and bottom so no marker is cut)
      local inside = pitch - 4
      local span = inside - 2
      local marks = {}
      for h in pairs(k.flagOf) do
        local e = k.sections[h]
        if type(e) == "table" then
          local w, hgt = math.max(1, tonumber(e.width) or 1), math.max(1, tonumber(e.height) or 1)
          local mx = 4 + math.floor(((tonumber(e.x) or 0) + (w - 1) / 2) * 3)
          local my = math.floor(((tonumber(e.y) or 0) + (hgt - 1) / 2) * span / 15)
          for dy = 0, 3 do
            for dx = 0, 3 do
              local ch = MARK[dy + 1]:sub(dx + 1, dx + 1)
              local x, y = mx + dx, my + dy
              if ch ~= "." and x >= 0 and x < 92 and y >= 0 and y < inside then marks[y * 92 + x] = ch == "R" and TOWN or RIM end
            end
          end
        end
      end
      local function place(col, row)
        local h = col >= 0 and col < HOENN_COLS and type(k.grid[row + 1]) == "table" and tonumber(k.grid[row + 1][col + 1]) or nil
        return h and k.sections[h] and h or nil
      end
      local out = love.image.newImageData(96, n * pitch)
      out:mapPixel(function(x, y)
        local e = entries[math.floor(y / pitch) + 1]
        local ry = y % pitch
        -- (five panels: each loses two rows of sea top and bottom)
        local sy = ry
        if pitch == 28 then
          if ry >= 26 then sy = ry + 4 elseif ry >= 2 then sy = ry + 2 end
        end
        if e ~= "cross" then return src:getPixel(72 + x, 24 + 32 * e + sy) end
        if sy < 2 or sy >= 30 or x < 2 or x >= 94 then return src:getPixel(72 + x, 24 + sy) end
        if ry < 2 or ry >= pitch - 2 then return sea[1], sea[2], sea[3], 1 end
        -- Hoenn in miniature: three pixels a square across, its 15 rows over the panel's 28;
        -- routes two pixels thick like the game's, joined across to the next square
        local ix, iy = x - 2, ry - 2
        local c = marks[iy * 92 + ix]
        if not c then
          c = sea
          local col, row = math.floor((ix - 4) / 3), math.floor((iy - 1) * 15 / span)
          local h = iy >= 1 and iy <= span and place(col, row) or nil
          if h and ((ix - 4) % 3 < 2 or place(col + 1, row)) then
            c = ((h >= 20 and h <= 24) or (h >= 37 and h <= 49)) and WATER or ROUTE
          end
        end
        return c[1], c[2], c[3], 1
      end)
      local img = love.graphics.newImage(out)
      img:setFilter("nearest", "nearest")
      frMenuPics[key] = img
    end)
    return frMenuPics[key] or nil, pitch
  end
  local function frMenuCurrent()
    local v = St.view
    if v and v.side == "cross" then return "cross" end
    local state = Fr.state and Fr.state()
    return type(state) == "table" and tonumber(state.selectedRegion) or 0
  end
  local function frMenuOpen()
    local entries, r = frMenuEntries()
    if not (entries and St.view) then return false end
    local cur, sel = frMenuCurrent(), 1
    for i, e in ipairs(entries) do if e == cur then sel = i end end
    St.frMenu = { entries = entries, r = r, sel = sel, from = cur, t = 0 }
    return true
  end
  -- Showing one of the list's maps on the screen as it stands, the way the
  -- game's own list does: the map changes as the list is moved through, with
  -- nothing reloaded. The game's screen keeps its place; what is swapped is
  -- which map it reads, the picture, the Fly and dungeon icons, and whether the
  -- player is on it.
  local function frOwnIcons(state)
    -- the game's own icons for all four of its pages (it only made them if it opened on its own map)
    local keep = St.frIcons
    if keep and keep.state == state then return keep end
    keep = { state = state }
    St.frIcons = keep
    local fly, dungeon = state.icons.fly, state.icons.dungeon
    if type(fly) == "table" and not fly._hoenn and St.frSkin == nil then
      keep.fly, keep.dungeon = fly, dungeon
      return keep
    end
    local saved = St.frSkin
    St.frSkin = nil
    keep.fly, keep.dungeon = {}, {}
    pcall(function()
      local VISITED = Fr.MAPSECTYPE and Fr.MAPSECTYPE.VISITED or 2
      local layouts = RegionExtract.LAYOUTS
      for page = 0, 3 do
        local L = layouts[page]
        for y = 0, 14 do
          for x = 0, FR_COLS - 1 do
            local m = L and L.map and L.map[y] and tonumber(L.map[y][x]) or FR_NONE
            if m ~= FR_NONE and state.perms.flyDestinations and Fr.mapsecType(m) == VISITED then
              keep.fly[#keep.fly + 1] = { region = page, x = x, y = y, mapsec = m, visible = false }
            end
            local d = L and L.dungeon and L.dungeon[y] and tonumber(L.dungeon[y][x]) or FR_NONE
            local row = d ~= FR_NONE and FrSections.SECTIONS[d]
            if row and not (row.id == "MAPSEC_CERULEAN_CAVE" and not Fr.isFlagSet("FLAG_SYS_CAN_LINK_WITH_RS")) then
              local off = Fr.dungeonIconOffset(x, y, page)
              keep.dungeon[#keep.dungeon + 1] = { region = page, x = x, y = y, mapsec = d, visible = false,
                px = 8 * x + 32 + off, py = 8 * y + 32 + off, frame = Fr.dungeonMapsecType(d) == VISITED and 1 or 0 }
            end
          end
        end
      end
    end)
    St.frSkin = saved
    return keep
  end
  local function frApply(e, r)
    local state = Fr.state and Fr.state()
    local v = St.view
    if not (type(state) == "table" and type(state.icons) == "table" and v) then return false end
    local sess = v.opts.session
    local here = currentRegion()
    local own = frOwnIcons(state)
    -- (whether the player shows is decided here from now on, not by how the screen was opened)
    if St.ui then St.ui.away = nil end
    if e == "cross" then
      local k = hoennSkin(r)
      if not k then return false end
      local hx, hy = hoennPlayerCell(k, sess, here ~= r)
      if not hx then return false end
      slideTo(k, hx)
      k.cell = { hx, hy }
      St.frSkin = k
      state.selectedRegion = 0
      state.playersRegion = here == r and 0 or -1
      state.icons.fly, state.icons.dungeon = {}, {}
      hoennIcons(k, state)
      Fr.playerX, Fr.playerY = hx - k.sx, hy
      state.player.visible = here == r
      v.side = "cross"
    else
      St.frSkin = nil
      state.selectedRegion = e
      state.icons.fly, state.icons.dungeon = own.fly or {}, own.dungeon or {}
      -- is the player on this page of the game's own map?
      local on = false
      if here == nil then
        pcall(function()
          local maps = St.maps or {}
          local def = maps[sess.map]
          if St.frRegionFor(tonumber(def.regionMapSectionId)) == e then
            local x, y = St.frPlayerCell({ map = sess.map, x = sess.x, y = sess.y, escapeWarp = sess.escapeWarp,
              dynamicWarp = sess.dynamicWarp, def = function(id) return assert(maps[id], id) end }, RegionExtract.GEOMETRY)
            Fr.playerX, Fr.playerY = x, y
            on = true
          end
        end)
      end
      state.playersRegion = on and e or -1
      state.player.visible = on
      v.side = "host"
    end
    for _, kind in ipairs({ "fly", "dungeon" }) do
      for _, icon in ipairs(state.icons[kind]) do icon.visible = icon.region == state.selectedRegion end
    end
    local flag = Fr._regionFlag or Fr.isFlagSet
    local page = state.selectedRegion
    state.bg0 = { region = page, switchButton = state.perms.switchButton == true,
      navelPatch = e == 2 and not flag("FLAG_WORLD_MAP_NAVEL_ROCK_EXTERIOR"),
      birthPatch = e == 3 and not flag("FLAG_WORLD_MAP_BIRTH_ISLAND_EXTERIOR") }
    return true
  end
  local function frMenuMove(m, to)
    if to == m.sel or not m.entries[to] then return end
    local was = m.sel
    m.sel = to
    local ok, done = pcall(frApply, m.entries[to], m.r)
    if not (ok and done) then
      m.sel = was
      pcall(frApply, m.entries[was], m.r)
    end
  end
  local function frMenuInput(input)
    local m = St.frMenu
    m.t = m.t + 1
    if pressed(input, "up") then frMenuMove(m, m.sel - 1)
    elseif pressed(input, "down") then frMenuMove(m, m.sel + 1)
    elseif pressed(input, "b") then
      -- back to the map it was on
      for i, e in ipairs(m.entries) do
        if e == m.from then frMenuMove(m, i) end
      end
      St.frMenu = nil
    elseif pressed(input, "a") then
      St.frMenu = nil
    end
  end
  local function frMenuDraw()
    local m = St.frMenu
    local img, pitch = frMenuPicture(m.entries, m.r)
    if not img then return end
    pcall(function()
      local n = #m.entries
      local top = 88 - math.floor(n * pitch / 2)
      love.graphics.push("all")
      love.graphics.setShader()
      love.graphics.setBlendMode("alpha")
      love.graphics.setColor(0, 0, 0, 0.45)
      love.graphics.rectangle("fill", 24, 16, 192, 144)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(img, 72, top)
      love.graphics.setColor(0, 0, 0, 0.4)
      for i = 1, n do
        if i ~= m.sel then love.graphics.rectangle("fill", 72, top + (i - 1) * pitch, 96, pitch) end
      end
      love.graphics.setColor(1, 1, 1, 1)
      local frame = math.floor(m.t / 20) % 2
      for _, side in ipairs({ { "switch_cursor_left", 88 }, { "switch_cursor_right", 152 } }) do
        local okI, cur = pcall(gImage, side[1])
        if okI and cur then
          local w, h = cur:getDimensions()
          local qk = side[1] .. frame
          if not frQuads[qk] then frQuads[qk] = love.graphics.newQuad(0, math.min(frame * 32, math.max(0, h - 32)), 32, 32, w, h) end
          love.graphics.draw(cur, frQuads[qk], side[2] - 16, top + (m.sel - 1) * pitch + math.floor(pitch / 2) - 16)
        end
      end
      love.graphics.pop()
    end)
  end

  St.frMenuDraw = frMenuDraw

  local function otherName()
    local v, r = St.view, crossRegion()
    if not (v and r) then return nil end
    if v.side == "host" then return NAMES[r.origin] end
    return NAMES[St.host == "frlg" and "firered" or "emerald"]
  end
  local okFont, Font = pcall(require, "src.ui.game3.frlg_font")
  local function hint(backing)
    local name = otherName()
    if not (name and okFont and Font and Font.draw) then return end
    pcall(function()
      local text = "SELECT: " .. name
      local white = Font.COLOR and Font.COLOR.WHITE or {}
      local opts = { small = true, colors = { fg = white.fg or { 1, 1, 1, 1 }, shadow = white.shadow or { 0.3, 0.3, 0.3, 1 }, bg = { 0, 0, 0, 0 } } }
      love.graphics.push("all")
      if backing then
        local w = Font.measure and tonumber(Font.measure(text, opts)) or 70
        love.graphics.setColor(0, 0, 0, 0.55)
        love.graphics.rectangle("fill", 2, 1, w + 6, 13)
      end
      love.graphics.setColor(1, 1, 1, 1)
      Font.draw(text, 5, 2, opts)
      love.graphics.pop()
    end)
  end

  -- FireRed / LeafGreen: the Town Map item, Town Map scripts and Fly
  if okFr and Fr and Fr.show and not Fr._regionShow then
    Fr._regionShow = Fr.show
    Fr.show = function(opts)
      if not (type(opts) == "table" and opts.session) then return Fr._regionShow(opts) end
      local r = currentRegion()
      if r and r.game then
        local o = track(opts, "cross")
        if openCross(r, o, false) then return end
      end
      local o = track(opts, "host")
      if openHost(o, false) then return end
      St.view = nil
      return Fr._regionShow(opts)
    end
    -- the screens' own frame functions, then SELECT and the hint outside them
    wrapHost(Fr, { "update", "draw", "handleInput" })
    local frInput, frDraw = Fr.handleInput, Fr.draw
    Fr.handleInput = function(input, ...)
      local hoennHere = St.host == "frlg" and crossRegion()
      if hoennHere and hoennSkin(hoennHere) then
        -- The Town Map's border and backdrop are put up by its unfolding. Opened from the list
        -- without unfolding, they are put up here once the screen has loaded.
        local state = Fr.state and Fr.state()
        if type(state) == "table" and state._regionNoAnim and state.cb2 == "main" then
          state._regionNoAnim = nil
          if state.type == "normal" then
            if state.bg1 == nil then state.bg1 = "frame_normal" end
            state.backdropBlue = true
          end
        end
        -- the game's own switch button, once Hoenn has been reached (SELECT is not used here)
        if St.frMenu then
          if Fr.isOpen and Fr.isOpen() then frMenuInput(input) return end
          St.frMenu = nil
        end
        if St.view and pressed(input, "a") and Fr.cursorX == FR_BUTTON_X and Fr.cursorY == FR_BUTTON_Y
            and Fr.inputReady and Fr.inputReady() and frMenuOpen() then
          return
        end
      elseif St.view and pressed(input, "select") and Fr.inputReady and Fr.inputReady() and switchView() then
        return
      end
      local k = St.frSkin
      if not k then return frInput(input, ...) end
      pcall(hoennSlide, k, input)
      local a, b = frInput(input, ...)
      if St.frSkin == k then pcall(hoennIcons, k, Fr.state and Fr.state()) end
      return a, b
    end
    if type(frDraw) == "function" then
      Fr.draw = function(...)
        local a, b = frDraw(...)
        local hoennHere = St.host == "frlg" and crossRegion()
        if hoennHere and hoennSkin(hoennHere) then
          if St.frMenu then frMenuDraw() end
        elseif St.view and Fr.inputReady and Fr.inputReady() then
          hint(false)
        end
        return a, b
      end
    end
  end

  -- Emerald: Fly (the field move), map scripts and the PokeNav map
  if okRse and Rse and Rse.show and not Rse._regionShow then
    Rse._regionShow = Rse.show
    Rse.show = function(opts)
      if not (type(opts) == "table" and opts.session) then return Rse._regionShow(opts) end
      local r = currentRegion()
      if r and r.origin == "firered" and r.game then
        local o = track(opts, "cross")
        if openCross(r, o, false) then return end
      end
      if St.host ~= "rse" then St.view = nil; return Rse._regionShow(opts) end
      St.skin = nil
      return Rse._regionShow(track(opts, "host"))
    end
    local rwd = Rse.flyWarpDestination
    Rse.flyWarpDestination = function(...)
      local p = St.pending
      if p then St.pending = nil; return p end
      return rwd(...)
    end
    local Host = Rse.Host
    if type(Host) == "table" then
      wrapHost(Host, { "update", "draw", "handleInput" })
      local function ready()
        local s = Host._s
        if type(s) ~= "table" or s.inputFn == "move" then return false end
        return (s.mode == "fly" and s.state == 12) or (s.mode ~= "fly" and s.state == 4)
      end
      local hInput, hDraw = Host.handleInput, Host.draw
      Host.handleInput = function(input, ...)
        if St.view and pressed(input, "select") and ready() and switchView() then return end
        return hInput(input, ...)
      end
      if type(hDraw) == "function" then
        Host.draw = function(...)
          local a, b = hDraw(...)
          if St.view and ready() then hint(true) end
          return a, b
        end
      end
    end
  end

  local okP, Pokenav = pcall(require, "src.ui.game3.rse.pokenav.init")
  local okMM, MainMenu = pcall(require, "src.ui.game3.rse.pokenav.main_menu")
  if okP and okMM and Pokenav and MainMenu and type(MainMenu.callback) == "function" and not MainMenu._regionCb then
    MainMenu._regionCb = MainMenu.callback
    MainMenu.callback = function(self, inp)
      local res = MainMenu._regionCb(self, inp)
      if res == Pokenav.MENU.REGION_MAP then
        local r = currentRegion()
        -- (only when the PokeNav's own map cannot show this region)
        if r and r.origin == "firered" and okFr and not kantoSkin(r, 0) then
          St.townMap = { r = r, session = self.session }
          return Pokenav.EXIT
        end
      end
      return res
    end
    local show = Pokenav.show
    Pokenav.show = function(opts)
      opts = opts or {}
      local onClose = opts.onClose
      opts.onClose = function(...)
        if onClose then onClose(...) end
        local t = St.townMap
        St.townMap = nil
        if t then
          -- the PokeNav is gone; clear its frame before FireRed's screen opens
          local okG, Gfx = pcall(require, "src.ui.game3.rse.pokenav.gfx")
          if okG and Gfx and type(Gfx.reset) == "function" then pcall(Gfx.reset) end
          local o = track({ session = t.session or session(), mode = "normal" }, "cross")
          if not openCross(t.r, o, t.away == true) then St.view = nil end
        end
      end
      return show(opts)
    end
    -- The PokeNav's own map shows the region the player is in, and SELECT
    -- (zoomed out) swaps it for the other region's, on the same screen
    local okNM, NavMap = pcall(require, "src.ui.game3.rse.pokenav.region_map")
    if okNM and type(NavMap) == "table" and type(NavMap.new) == "function" and type(NavMap.callback) == "function"
        and not NavMap._regionCb then
      if okRse and Rse and type(Rse.newState) == "function" then
        local newState = Rse.newState
        Rse.newState = function(opts, ...)
          local def = St.navDef
          if def and type(opts) == "table" and opts.mapDef == nil then
            local o = {}
            for k, v in pairs(opts) do o[k] = v end
            o.mapDef = def
            opts = o
          end
          return newState(opts, ...)
        end
      end
      NavMap._regionNew = NavMap.new
      NavMap.new = function(shell, ...)
        local r, here = crossRegion(), currentRegion()
        local want = St.navWant
        St.navWant, St.navDef, St.skin = nil, nil, nil
        local away = false
        if r and r.origin == "firered" then
          if want == nil then want = here == r and "cross" or "host" end
          if want == "cross" then
            away = here ~= r
            local okM, Map = pcall(require, "src.core.game3.map")
            local cur = okM and Map and Map.currentDef and Map.currentDef() or nil
            local d = kantoData(r)
            local k = d and kantoSkin(r, away and 0 or pictureOf(d, type(cur) == "table" and cur.regionMapSectionId))
            local anchor = away and anchorMap(r) or nil
            if k and (anchor or not away) then
              St.skin = k
              St.navDef = anchor and St.maps[anchor] or nil
            else
              want, away = "host", here ~= nil
            end
          else
            away = here ~= nil
          end
          if want == "host" and away then
            local anchor = anchorMap(nil)
            St.navDef = anchor and St.maps[anchor] or nil
          end
        end
        local ok, self = pcall(NavMap._regionNew, shell, ...)
        St.navDef = nil
        if not ok then St.skin = nil; error(self, 0) end
        if type(self) == "table" then
          self._regionSide = want
          if away then self.iconVisible = false end
        end
        return self
      end
      if type(NavMap.free) == "function" then
        local free = NavMap.free
        NavMap.free = function(...)
          St.skin = nil
          return free(...)
        end
      end
      NavMap._regionCb = NavMap.callback
      NavMap.callback = function(self, inp)
        local r = crossRegion()
        if r and r.origin == "firered" and self._regionSide and not self.exitReady and not self.zoomed
            and self.inputFn == "full" and type(inp) == "table" and (inp.new or {}).select then
          local to = self._regionSide == "cross" and "host" or "cross"
          if to == "host" or kantoSkin(r, 0) then
            St.navWant = to
            return Pokenav.MENU.REGION_MAP
          elseif okFr then
            -- this screen cannot show it: the PokeNav closes and FireRed's own map opens
            St.townMap = { r = r, session = self.session, away = currentRegion() ~= r }
            return Pokenav.EXIT
          end
        end
        return NavMap._regionCb(self, inp)
      end
      if type(NavMap.draw) == "function" then
        local draw = NavMap.draw
        NavMap.draw = function(self, ...)
          local a, b = draw(self, ...)
          local r = crossRegion()
          if r and self.visible and self._regionSide and not self.zoomed and okFont and Font and Font.draw then
            pcall(function()
              local text = "SELECT: " .. (self._regionSide == "cross" and NAMES[St.host == "frlg" and "firered" or "emerald"] or NAMES[r.origin])
              local white = Font.COLOR and Font.COLOR.WHITE or {}
              local opts = { small = true, colors = { fg = white.fg or { 1, 1, 1, 1 }, shadow = white.shadow or { 0.3, 0.3, 0.3, 1 }, bg = { 0, 0, 0, 0 } } }
              local w = Font.measure and tonumber(Font.measure(text, opts)) or 70
              love.graphics.push("all")
              love.graphics.setColor(0, 0, 0, 0.55)
              love.graphics.rectangle("fill", 2, 145, w + 6, 13)
              love.graphics.setColor(1, 1, 1, 1)
              Font.draw(text, 5, 146, opts)
              love.graphics.pop()
            end)
          end
          return a, b
        end
      end
    end
    -- leaving the PokeNav always leaves the game's own map data in place
    local show2 = Pokenav.show
    Pokenav.show = function(opts)
      opts = opts or {}
      local onClose = opts.onClose
      opts.onClose = function(...)
        St.skin, St.navWant, St.navDef = nil, nil, nil
        if onClose then return onClose(...) end
      end
      St.navWant = nil
      return show2(opts)
    end
  end

  -- Ruby / Sapphire's PokeNav has its own map screen, which is handed its
  -- data when it opens: the same swap, and SELECT swaps it in place
  local okRsMap, RsMap = pcall(require, "src.ui.game3.rs.pokenav.map")
  if St.host == "rse" and okRsMap and type(RsMap) == "table" and type(RsMap.new) == "function" and not RsMap._regionNew then
    RsMap._regionNew = RsMap.new
    local function make(sess, game, man, want)
      local r, here = crossRegion(), currentRegion()
      if not (r and r.origin == "firered") then return RsMap._regionNew(sess, game, man) end
      if want == nil then want = here == r and "cross" or "host" end
      local away, useMan, useSess = false, man, sess
      if want == "cross" then
        away = here ~= r
        local okM, Map = pcall(require, "src.core.game3.map")
        local cur = okM and Map and Map.currentDef and Map.currentDef() or nil
        local d = kantoData(r)
        local k = d and kantoSkin(r, away and 0 or pictureOf(d, type(cur) == "table" and cur.regionMapSectionId))
        local anchor = away and anchorMap(r) or nil
        if k and (anchor or not away) then
          useMan = k.man
          if anchor then useSess = proxy(sess, nil, awayAt(anchor)) end
        else
          want, away = "host", here ~= nil
        end
      else
        away = here ~= nil
      end
      if want == "host" and away then
        local anchor = anchorMap(nil)
        if anchor then useSess = proxy(sess, nil, awayAt(anchor)) end
      end
      local okNew, self, err = pcall(RsMap._regionNew, useSess, game, useMan)
      if not okNew then return nil, tostring(self) end
      if type(self) == "table" then
        self.session = sess
        self._regionSide, self._regionGame, self._regionMan = want, game, man
        if away then self.playerX, self.playerY = -100, -100 end
      end
      return self, err
    end
    RsMap.new = function(sess, game, man) return make(sess, game, man, nil) end
    if type(RsMap.frame) == "function" then
      local frame = RsMap.frame
      RsMap.frame = function(self, inp, ...)
        local r = crossRegion()
        if r and r.origin == "firered" and self._regionSide and not self.zoomed and not self.zoomFrame
            and (self.moveFrames or 0) == 0 and type(inp) == "table" and (inp.new or {}).select then
          local other = make(self.session, self._regionGame, self._regionMan, self._regionSide == "cross" and "host" or "cross")
          if type(other) == "table" and other._regionSide ~= self._regionSide then
            for key in pairs(self) do self[key] = nil end
            for key, v in pairs(other) do self[key] = v end
            return
          end
        end
        return frame(self, inp, ...)
      end
    end
    if type(RsMap.draw) == "function" then
      local draw = RsMap.draw
      RsMap.draw = function(self, ...)
        St.rsCross = self._regionSide == "cross"
        local a, b = draw(self, ...)
        local r = crossRegion()
        if r and self._regionSide and not self.zoomed and not self.zoomFrame and okFont and Font and Font.draw then
          pcall(function()
            local text = "SELECT: " .. (self._regionSide == "cross" and NAMES.emerald or NAMES[r.origin])
            local white = Font.COLOR and Font.COLOR.WHITE or {}
            local opts = { small = true, colors = { fg = white.fg or { 1, 1, 1, 1 }, shadow = white.shadow or { 0.3, 0.3, 0.3, 1 }, bg = { 0, 0, 0, 0 } } }
            local w = Font.measure and tonumber(Font.measure(text, opts)) or 70
            love.graphics.push("all")
            love.graphics.setColor(0, 0, 0, 0.55)
            love.graphics.rectangle("fill", 2, 145, w + 6, 13)
            love.graphics.setColor(1, 1, 1, 1)
            Font.draw(text, 5, 146, opts)
            love.graphics.pop()
          end)
        end
        return a, b
      end
    end
  end

  -- ---- the PokeNav's lettered pictures -----------------------------------
  -- Its menu entries and screen headers are pictures with the words drawn in.
  -- A word is rewritten on a copy of the picture: letters the picture already
  -- has are copied from it, the others are drawn to match (5 wide, 9 or 11
  -- tall, with the same shadow to the right and below).
  local HAND = {
    [9] = {
      K = { "#...#", "#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#", "#...#" },
      T = { "#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.." },
      I = { "#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "#####" },
      R = { "####.", "#...#", "#...#", "#...#", "####.", "#..#.", "#...#", "#...#", "#...#" },
      G = { ".###.", "#...#", "#....", "#....", "#.###", "#...#", "#...#", "#...#", ".###." },
    },
    [11] = {
      K = { "#...#", "#...#", "#..#.", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#..#.", "#...#", "#...#" },
      T = { "#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.." },
      I = { "#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "#####" },
      R = { "####.", "#...#", "#...#", "#...#", "#...#", "####.", "#..#.", "#...#", "#...#", "#...#", "#...#" },
      G = { ".###.", "#...#", "#....", "#....", "#....", "#.###", "#...#", "#...#", "#...#", "#...#", ".###." },
    },
  }
  -- spec: x, y = the first letter's top-left (a lit pixel, with its shadow to
  -- the right and the bar's colour after that); h = letter height;
  -- clear = last column to wipe; letters = { { at, from = column | hand = "K" } }
  local function reletter(img, spec)
    local w, h = img:getDimensions()
    if w <= spec.clear + 1 or h <= spec.y + spec.h then return nil end
    local c = love.graphics.newCanvas(w, h)
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setShader()
    love.graphics.setCanvas(c)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.draw(img, 0, 0)
    love.graphics.pop()
    local data = c:newImageData()
    if c.release then c:release() end
    local fg, sh, bg = { data:getPixel(spec.x, spec.y) }, { data:getPixel(spec.x + 1, spec.y) }, { data:getPixel(spec.x + 2, spec.y) }
    local function same(a, r, g, b) return math.abs(a[1] - r) < 0.02 and math.abs(a[2] - g) < 0.02 and math.abs(a[3] - b) < 0.02 end
    if same(bg, fg[1], fg[2], fg[3]) or same(sh, fg[1], fg[2], fg[3]) or same(sh, bg[1], bg[2], bg[3]) then return nil end
    local lit = {}
    for _, l in ipairs(spec.letters) do
      local rows = l.hand and HAND[spec.h] and HAND[spec.h][l.hand]
      for y = 0, spec.h - 1 do
        for x = 0, 4 do
          local on
          if l.from then on = same(fg, data:getPixel(l.from + x, spec.y + y))
          else on = rows ~= nil and rows[y + 1]:sub(x + 1, x + 1) == "#" end
          if on then lit[(spec.y + y) * w + l.at + x] = true end
        end
      end
    end
    for y = spec.y, spec.y + spec.h do
      for x = spec.x, spec.clear do data:setPixel(x, y, bg[1], bg[2], bg[3], bg[4] or 1) end
    end
    for at in pairs(lit) do
      local x, y = at % w, math.floor(at / w)
      data:setPixel(x, y, fg[1], fg[2], fg[3], 1)
      for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
        if not lit[(y + d[2]) * w + x + d[1]] then data:setPixel(x + d[1], y + d[2], sh[1], sh[2], sh[3], 1) end
      end
    end
    local out = love.graphics.newImage(data)
    out:setFilter("nearest", "nearest")
    return out
  end
  local relettered = {}
  local function lettered(img, name, spec)
    local per = relettered[img]
    if not per then per = {}; relettered[img] = per end
    local hit = per[name]
    if hit == nil then
      local ok, res = pcall(reletter, img, spec)
      hit = ok and res or false
      per[name] = hit
    end
    return hit or img
  end
  -- "HOENN MAP" -> "REGION MAP" on the menu entry; "HOENN MAP" -> "KANTO MAP" on the map screen's header
  local function regionEntry(x, y, h)
    return { x = x, y = y, h = h, clear = x + 58, letters = {
      { at = x, hand = "R" }, { at = x + 6, from = x + 12 }, { at = x + 12, hand = "G" }, { at = x + 18, hand = "I" },
      { at = x + 24, from = x + 6 }, { at = x + 30, from = x + 18 },
      { at = x + 39, from = x + 33 }, { at = x + 45, from = x + 39 }, { at = x + 51, from = x + 45 } } }
  end
  local function kantoTitle(x, y, h)
    return { x = x, y = y, h = h, clear = x + 30, letters = {
      { at = x, hand = "K" }, { at = x + 6, from = x + 39 }, { at = x + 12, from = x + 18 }, { at = x + 18, hand = "T" },
      { at = x + 24, from = x + 6 } } }
  end
  local SPEC = {
    emerald = { entry = regionEntry(16, 4, 9), title = kantoTitle(4, 7, 9) },
    rs = { entry = regionEntry(16, 2, 11), title = kantoTitle(10, 6, 11) },
  }
  -- the region brought in from the other game, once the player has been there
  local function reached()
    local r = crossRegion()
    if r and next(foreignFlags(r)) ~= nil then return r end
    return nil
  end

  -- Ruby / Sapphire's PokeNav: the same entry, its help line, and the map screen's header
  local okRsGfx, RsGfx = pcall(require, "src.ui.game3.rs.pokenav.gfx")
  if St.host == "rse" and okRsGfx and type(RsGfx) == "table" and type(RsGfx.image) == "function" and not RsGfx._regionImage then
    RsGfx._regionImage = RsGfx.image
    local function ends(entry, name)
      local path = type(entry) == "table" and entry.png or entry
      return type(path) == "string" and path:sub(-#name) == name
    end
    RsGfx.image = function(entry, ...)
      local img = RsGfx._regionImage(entry, ...)
      if not img then return img end
      if ends(entry, "/options_main.png") then
        local r = reached()
        if r and r.origin == "firered" then return lettered(img, "entry", SPEC.rs.entry) end
      elseif ends(entry, "/lh_hoenn_map.png") and St.rsCross then
        return lettered(img, "title", SPEC.rs.title)
      end
      return img
    end
    if type(RsGfx.text) == "function" and type(RsGfx.manifest) == "function" then
      local text = RsGfx.text
      RsGfx.text = function(str, ...)
        local r = type(str) == "string" and reached()
        if r and r.origin == "firered" then
          local ok, man = pcall(RsGfx.manifest, "pokenav")
          local help = ok and type(man) == "table" and type(man.menus) == "table" and type(man.menus.main) == "table" and man.menus.main.help
          if type(help) == "table" and str == help[1] then
            local v = r.nav and r.nav.desc
            str = type(v) == "string" and v ~= "" and v or "Check the map of the region."
          end
        end
        return text(str, ...)
      end
    end
  end

  -- Once the player has been to Kanto, the PokeNav's first entry reads REGION
  -- MAP in either region (HOENN MAP until then): the entry's picture and its
  -- description line
  local okGx, PGfx = pcall(require, "src.ui.game3.rse.pokenav.gfx")
  if okGx and PGfx and okMM and MainMenu and not PGfx._regionPlain then
    -- (from the first visit to Kanto on, wherever the player is)
    local function onKanto()
      local r = reached()
      if r ~= nil and r.origin == "firered" then return r end
      return nil
    end
    local function navText(r, which)
      local v = r and r.nav and r.nav[which]
      if type(v) == "string" and v ~= "" then return v end
      return which == "label" and "REGION MAP" or "Check the map of the region."
    end
    local function relabel(img, man, text)
      local labels = {}
      for t = 0, 2 do
        local m = man.menus and man.menus[t]
        if m and m.items and m.items[1] then labels[m.items[1]] = true end
      end
      if next(labels) == nil then return nil end
      local w, h = img:getDimensions()
      local function canvas(draw)
        local c = love.graphics.newCanvas(w, h)
        love.graphics.push("all")
        love.graphics.origin()
        love.graphics.setCanvas(c)
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.setColor(1, 1, 1, 1)
        draw()
        love.graphics.pop()
        return c
      end
      local c1 = canvas(function()
        love.graphics.setBlendMode("replace", "premultiplied")
        love.graphics.draw(img, 0, 0)
      end)
      local data = c1:newImageData()
      local ink = {}
      for label in pairs(labels) do
        local y0 = (label - 1) * 16
        local fg = { data:getPixel(16, y0 + 4) }
        local shadow = { data:getPixel(17, y0 + 4) }
        ink[label] = { fg = fg, shadow = shadow }
        for y = 0, 15 do
          local bar = { data:getPixel(100, y0 + y) }
          for x = 14, 84 do data:setPixel(x, y0 + y, bar[1], bar[2], bar[3], bar[4]) end
        end
      end
      local base = love.graphics.newImage(data)
      local c2 = canvas(function()
        love.graphics.setBlendMode("replace", "premultiplied")
        love.graphics.draw(base, 0, 0)
        love.graphics.setBlendMode("alpha")
        for label, c in pairs(ink) do
          PGfx.text(text, 16, (label - 1) * 16 + 1, { bg = { 0, 0, 0, 0 }, fg = c.fg, shadow = c.shadow })
        end
      end)
      return love.graphics.newImage(c2:newImageData())
    end

    PGfx._regionPlain, PGfx._regionImage = PGfx.plain, PGfx.image
    PGfx.plain = function(key, ctx)
      local r = key and onKanto()
      if r then
        local man = PGfx.manifest()
        local d = man and man.pageDescriptions
        if d and key == d[MainMenu.ITEM.MAP] then return navText(r, "desc") end
      end
      return PGfx._regionPlain(key, ctx)
    end
    local sheets = {}
    PGfx.image = function(entry)
      local img = PGfx._regionImage(entry)
      -- the map screen's header while it shows Kanto
      if img and St.skin then
        local man = PGfx.manifest()
        local lh = man and man.leftHeaders and man.leftHeaders.hoenn_map
        if type(lh) == "table" and (entry == lh or (type(entry) == "table" and entry.png == lh.png)) then
          return lettered(img, "title", SPEC.emerald.title)
        end
      end
      local r = img and onKanto()
      if not r then return img end
      local man = PGfx.manifest()
      local opt = man and man.sprites and man.sprites.options
      if not (type(opt) == "table" and (entry == opt or (type(entry) == "table" and entry.png == opt.png))) then return img end
      local text = navText(r, "label")
      -- the usual wording, in the picture's own lettering; other wordings in the game's font
      if text == "REGION MAP" then return lettered(img, "entry", SPEC.emerald.entry) end
      local per = sheets[img]
      if not per then per = {}; sheets[img] = per end
      local hit = per[text]
      if hit == nil then
        local ok, res = pcall(relabel, img, man, text)
        hit = ok and res or false
        per[text] = hit
      end
      return hit or img
    end
  end
end

return M
