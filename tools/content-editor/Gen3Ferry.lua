-- Ferry between regions (GAME PATCHES > FireRed Maps / Emerald Maps > Ferry between regions):
-- a sailor at Slateport Harbor, Lilycove Harbor and Vermilion's dock takes the Champion to the other region.
-- The sailors' events and words are the project's (reword them in Dialog). The sailors themselves are put on
-- the maps in the game, so the maps stay the game's own and are not turned into project maps.

local M = {}

-- Game action the sailors' events run: go to the port numbered in VAR
M.SPECIAL = 0xE110
M.VAR = 0x8004

-- "Has entered the Hall of Fame" in each game
M.CHAMPION = { emerald = 0x864, ruby = 0x804, sapphire = 0x804, firered = 0x82C, leafgreen = 0x82C }
-- The sailor's sprite in each game
M.SAILOR = { emerald = 49, ruby = 49, sapphire = 49, firered = 62, leafgreen = 62 }

-- Ports: the map (its name with the game's prefix and underscores taken off), tiles the sailor can stand on,
-- and where passengers land, as a step from the sailor (one step left of him unless `land` says otherwise)
M.PORTS = {
  hoenn = {
    { map = "SLATEPORTCITYHARBOR", spots = { { 14, 12 }, { 15, 12 }, { 14, 11 } } },
    { map = "LILYCOVECITYHARBOR", spots = { { 14, 12 }, { 15, 12 }, { 14, 11 } } },
  },
  kanto = {
    -- on the pier, across from the game's own ferry sailor (24,33); passengers land at the head of the pier
    -- (face: the game's "stand facing" movement, 7 up, 8 down; he faces up like the sailor beside him)
    { map = "VERMILIONCITY", spots = { { 22, 33 }, { 22, 32 }, { 22, 31 } }, land = { 1, -1 }, face = 7 },
  },
}
M.NAMES = { hoenn = "HOENN", kanto = "KANTO" }
-- 1: sailors placed as map events; 2: sailors put on the maps in the game; 3: Vermilion's sailor on the pier;
-- 4: ...facing up
M.VERSION = 4

local function gameOf(project)
  return tostring(require("Generation").versionId(project or {}) or ""):lower()
end

-- The project's own region and the one it can import
function M.regions(project)
  if require("Gen3DayNight").isKanto(project) then return "kanto", "hoenn" end
  return "hoenn", "kanto"
end

function M.enabled(project)
  local f = (project or {}).gen3Ferry
  return type(f) == "table" and type(f.sailors) == "table" and #f.sailors > 0
end

-- Is the other region imported?
function M.imported(project)
  local info = require("Gen3DayNight").importInfo(project)
  return (project or {})[info.region] == true
end

local function plain(id)
  return (tostring(id):upper():gsub("_", ""))
end

-- A port's map in the project: the home game's own, or the imported region's
function M.findMap(S, name, imported)
  local prefix = require("Gen3DayNight").importInfo(S.project).map
  local best, bestRank
  local sources = { (S.data or {}).maps or {}, (S.data or {})._editorMaps or {}, (S.project or {}).maps or {},
    ((S.project or {}).gen3 or {}).maps or {} }
  for order, maps in ipairs(sources) do
    for id in pairs(maps) do
      if type(id) == "string" then
        local far = id:sub(1, #prefix) == prefix
        local rank
        if imported then
          if far and plain(id:sub(#prefix + 1)) == name then rank = order end
        elseif not far then
          -- the game's own name for the map (EM_..., FR_...) before any other spelling of it
          if id:match("^%u%u_") and plain((id:gsub("^%u%u_", ""))) == name then rank = order
          elseif plain(id) == name then rank = order + 10 end
        end
        if rank and (not bestRank or rank < bestRank or (rank == bestRank and id < best)) then
          best, bestRank = id, rank
        end
      end
    end
  end
  return best
end

-- The sailors to make: { map, spots, dest (a port number) }, and the ports: { map, x, y }
function M.plan(S)
  local home, far = M.regions(S.project)
  local sailors, ports, missing = {}, {}, {}
  local function add(region, imported)
    local first
    for _, port in ipairs(M.PORTS[region]) do
      local id = M.findMap(S, port.map, imported)
      if id then
        sailors[#sailors + 1] = { map = id, spots = port.spots, land = port.land, face = port.face, region = region }
        first = first or #sailors
      else
        missing[#missing + 1] = port.map
      end
    end
    return first
  end
  local homeFirst = add(home, false)
  local farFirst = add(far, true)
  if not homeFirst or not farFirst then return nil, missing end
  -- every sailor sails to the first port of the other region
  for _, s in ipairs(sailors) do
    s.to = s.region == home and far or home
    s.destSailor = s.region == home and farFirst or homeFirst
  end
  return sailors, missing
end

local function texts(to)
  local name = M.NAMES[to]
  return {
    offer = ("The ferry to %s is about to\\nset sail.\\pWould you like to come aboard?"):format(name),
    yes = ("All aboard!\\nNext stop: %s!"):format(name),
    no = "Come back whenever you'd like\\nto sail.",
    wait = ("This ferry sails to %s, but only\\nthe CHAMPION may board.\\pCome back once you've entered\\nthe HALL OF FAME!"):format(name),
  }
end

-- The sailor's event: Champions are asked, and a Yes sails
function M.scripts(key, flag, dest)
  return {
    [key] = { { op = "lockall" }, { op = "faceplayer" },
      { op = "checkflag", flag = flag }, { op = "goto_if", cond = 0, target = key .. "_Wait" },
      { op = "message", ptr = key .. "_Text" }, { op = "waitmessage" }, { op = "yesnobox", x = 20, y = 8 },
      { op = "closemessage" },
      { op = "compare_var_to_value", var = 0x800D, value = 1 }, { op = "goto_if", cond = 1, target = key .. "_Yes" },
      { op = "goto", target = key .. "_No" } },
    [key .. "_Yes"] = { { op = "message", ptr = key .. "_Yes_Text" }, { op = "waitmessage" },
      { op = "waitbuttonpress" }, { op = "closemessage" },
      { op = "setvar", var = M.VAR, value = dest }, { op = "special", id = M.SPECIAL, [1] = M.SPECIAL },
      { op = "waitstate" }, { op = "releaseall" }, { op = "end" } },
    [key .. "_No"] = { { op = "message", ptr = key .. "_No_Text" }, { op = "waitmessage" },
      { op = "waitbuttonpress" }, { op = "closemessage" }, { op = "releaseall" }, { op = "end" } },
    [key .. "_Wait"] = { { op = "message", ptr = key .. "_Wait_Text" }, { op = "waitmessage" },
      { op = "waitbuttonpress" }, { op = "closemessage" }, { op = "releaseall" }, { op = "end" } },
  }
end

local PARTS = { "", "_Yes", "_No", "_Wait" }

local function dropScripts(project, key)
  for _, part in ipairs(PARTS) do
    local name = key .. part
    if project.gen3 and project.gen3.map_scripts then project.gen3.map_scripts[name] = nil end
    if project.gen3Modes and project.gen3Modes.map_scripts then project.gen3Modes.map_scripts[name] = nil end
    if project.text then project.text[name .. "_Text"] = nil end
  end
end

-- Take the sailors back out
function M.remove(S)
  local p = S.project
  if not M.enabled(p) then
    if p.gen3Ferry then p.gen3Ferry = nil; return true end
    return false
  end
  for _, row in ipairs(p.gen3Ferry.sailors) do dropScripts(p, row.script) end
  p.gen3Ferry = nil
  return true
end

-- A sailor for each port: his event and his words. Returns true, or false and why not.
function M.add(S)
  local p = S.project
  if M.enabled(p) then return false end
  local game = gameOf(p)
  local flag, sprite = M.CHAMPION[game], M.SAILOR[game]
  if not flag then return false, "Ferries are for Ruby, Sapphire, Emerald, FireRed and LeafGreen projects" end
  if not M.imported(p) then return false, "Import the other region first (Import region, on this card)" end
  local sailors, missing = M.plan(S)
  if not sailors then
    return false, "Can't find the harbour maps (" .. table.concat(missing or {}, ", ") .. ")"
  end
  p.gen3 = p.gen3 or {}
  p.gen3.map_scripts = p.gen3.map_scripts or {}
  p.gen3Modes = p.gen3Modes or {}
  p.gen3Modes.map_scripts = p.gen3Modes.map_scripts or {}
  p.text = p.text or {}
  local encode = require("Gen3Dialog").encode
  local base = "EditorFerry_" .. tostring(p.id or "mod"):gsub("[^%w_]", "_") .. "_"
  local made = {}
  for i, s in ipairs(sailors) do
    local n = 1
    while p.gen3.map_scripts[base .. n] or p.text[base .. n .. "_Text"] do n = n + 1 end
    local key = base .. n
    local t = texts(s.to)
    p.text[key .. "_Text"] = encode(t.offer)
    p.text[key .. "_Yes_Text"] = encode(t.yes)
    p.text[key .. "_No_Text"] = encode(t.no)
    p.text[key .. "_Wait_Text"] = encode(t.wait)
    for name, rows in pairs(M.scripts(key, flag, s.destSailor)) do
      p.gen3.map_scripts[name] = rows
      p.gen3Modes.map_scripts[name] = "register"
    end
    made[i] = { map = s.map, script = key, x = s.spots[1][1], y = s.spots[1][2], spots = s.spots, land = s.land, face = s.face,
      region = s.region,
      dest = s.destSailor, sprite = sprite }
  end
  p.gen3Ferry = { version = M.VERSION, sailors = made }
  return true
end

function M.setEnabled(S, on)
  if M.enabled(S.project) == (on == true) then return false end
  if not on then return M.remove(S) end
  local ok, err = M.add(S)
  if not ok and err then S.status = err end
  return ok == true
end

-- The first version placed its sailors through MAPS > Events, which turned each harbour map into a
-- project map (drawn from its own copy of the tiles, without night looks or seasons). Take those
-- sailors and copies back out and set the ferry up again. Returns true when it changed anything.
function M.repair(S)
  local p = S and S.project
  local f = p and p.gen3Ferry
  if type(f) ~= "table" or f.version == M.VERSION or type(f.sailors) ~= "table" then return false end
  if f.version == 2 or f.version == 3 then
    -- the sailors' events and words are kept; only where they stand is brought up to date
    local now = M.plan(S)
    for _, row in ipairs(f.sailors) do
      for _, s in ipairs(now or {}) do
        if s.map == row.map then
          row.spots, row.land, row.face, row.x, row.y = s.spots, s.land, s.face, s.spots[1][1], s.spots[1][2]
          break
        end
      end
    end
    f.version = M.VERSION
    return true
  end
  for _, row in ipairs(f.sailors) do
    local map = (p.maps or {})[row.map]
    for i = #((map or {}).objects or {}), 1, -1 do
      if map.objects[i].scriptKey == row.script then table.remove(map.objects, i) end
    end
    dropScripts(p, row.script)
    -- the copy the sailor's placing made of the map
    if map and map._layeredSource == row.map then
      p.maps[row.map] = nil
      if p.layeredMaps then p.layeredMaps[row.map] = nil end
    end
  end
  p.gen3Ferry = nil
  M.add(S)
  return true
end

-- For the game: the sailors, and where each port's passengers land
function M.compile(project)
  if not M.enabled(project) then return nil end
  local ports, sailors = {}, {}
  for i, row in ipairs(project.gen3Ferry.sailors) do
    local x, y = tonumber(row.x) or 0, tonumber(row.y) or 0
    local land = type(row.land) == "table" and row.land or { -1, 0 }
    -- (kanto: which way the ferry is drawn sailing, for the game's own crossing scene)
    local kanto = (row.region or (tostring(row.map):upper():find("VERMILION", 1, true) and "kanto" or "hoenn")) == "kanto"
    ports[i] = { map = row.map, x = math.max(0, x + (tonumber(land[1]) or -1)), y = math.max(0, y + (tonumber(land[2]) or 0)),
      kanto = kanto }
    sailors[i] = { map = row.map, x = x, y = y, spots = row.spots, land = land, face = tonumber(row.face) or 8, script = row.script,
      sprite = row.sprite or M.SAILOR[gameOf(project)] }
  end
  return { ports = ports, sailors = sailors }
end

function M.emit(project, encode, out)
  local data = M.compile(project)
  if not data then return end
  out[#out + 1] = "  local ferry=" .. encode(data) .. "\n" .. ([=[
  -- Ferry between regions (Gen3Ferry.lua): the sailors stand on the game's own maps
  mod.events:on("game.ready",function(ctx)
    local maps=ctx and ctx.game and ctx.game.data and ctx.game.data.maps
    if type(maps)~="table" then
      local okR,R=pcall(require,"src.core.game3.runtime")
      maps=okR and type(R)=="table" and R._game and R._game.data and R._game.data.maps
    end
    -- The game spawns a map's people from its event list (and copies that list onto the map each
    -- time the map loads), so the sailor goes on the event list; the map's own copy gets him too.
    local okS,Space=pcall(require,"src.core.game3.scripting.space")
    local bundle=okS and type(Space)=="table" and (Space.bundle or (Space.ensureBundle and Space.ensureBundle(nil)))
    if type(bundle)=="table" then bundle.events=bundle.events or {} end
    for i,s in ipairs(ferry.sailors or {}) do
      local def=type(maps)=="table" and maps[s.map]
      local lists={}
      if type(bundle)=="table" then
        local ev=bundle.events[s.map]
        if type(ev)~="table" and type(def)=="table" then ev={objects=def.objects};bundle.events[s.map]=ev end
        if type(ev)=="table" then
          if type(ev.objects)~="table" and type(ev.objectEvents)~="table" then ev.objects={} end
          lists[#lists+1]=ev.objects or ev.objectEvents
        end
      end
      if type(def)=="table" then
        def.objects=def.objects or {}
        if def.objects~=lists[1] then lists[#lists+1]=def.objects end
      end
      local x,y
      for _,list in ipairs(lists) do
        local have,top,elevation=false,0,nil
        local taken={}
        for _,o in ipairs(list) do
          if o.scriptKey==s.script then have=true end
          top=math.max(top,tonumber(o.localId or o.index) or 0)
          elevation=elevation or tonumber(o.elevation)
          taken[tostring(o.x)..","..tostring(o.y)]=true
        end
        if not have then
          if not x then
            -- the first of his tiles nobody stands on
            x,y=s.x,s.y
            for _,spot in ipairs(s.spots or {}) do
              if not taken[spot[1]..","..spot[2]] then x,y=spot[1],spot[2];break end
            end
            local land=s.land or {-1,0}
            ferry.ports[i].x,ferry.ports[i].y=math.max(0,x+(land[1] or -1)),math.max(0,y+(land[2] or 0))
          end
          list[#list+1]={x=x,y=y,elevation=(elevation and elevation>0) and elevation or 3,
            localId=top+1,index=top+1,graphicsId=s.sprite,graphics=s.sprite,kind=0,flag=0,trainerType=0,trainerRange=0,
            sight=0,movementType=s.face or 8,movement="STAY",range=0,rangeX=0,rangeY=0,scriptKey=s.script}
        end
      end
    end
  end)
  -- ...and special %d "Sail to the port numbered in the script's variable"
  mod.events:on("game.ready",function()
    local okN,Natives=pcall(require,"src.core.game3.scripting.natives")
    if not okN or type(Natives)~="table" or type(Natives.ALLOW)~="table" then return end
    if type(Natives.ensureBound)=="function" then pcall(Natives.ensureBound) end
    Natives.ALLOW["special:%d"]=function(ctx,adapters)
      local okF,Flags=pcall(require,"src.core.game3.scripting.flags")
      local okS,Space=pcall(require,"src.core.game3.scripting.space")
      local n=okF and Flags.getVar and tonumber(Flags.getVar(okS and Space.store or nil,ctx,%d)) or 0
      local port=ferry.ports[n]
      if not port then return false end
      local function arrived() if ctx then ctx.warpPending=false end end
      if ctx then ctx.warpPending=true end
      local function sail()
        -- the game's own warp, told which map a made-up map number stands for
        local okV,Versions=pcall(require,"src.import.gba.versions")
        local okC,Catalog=pcall(require,"src.import.gba.map_catalog")
        local went=false
        if adapters and type(adapters.warp)=="function" and okC and type(Catalog)=="table" and Catalog.mapIdFor then
          local GROUP=254
          local frFor=okV and type(Versions)=="table" and Versions.frMapFor or nil
          local idFor=Catalog.mapIdFor
          if frFor then Versions.frMapFor=function(g,m,...) if g==GROUP then return port.map end return frFor(g,m,...) end end
          Catalog.mapIdFor=function(g,m,...) if g==GROUP then return port.map end return idFor(g,m,...) end
          went=pcall(adapters.warp,GROUP,n,255,port.x,port.y,arrived,"warp")
          if frFor then Versions.frMapFor=frFor end
          Catalog.mapIdFor=idFor
        end
        if not went then
          local okW,Warp=pcall(require,"src.core.game3.warp")
          local okFd,Field=pcall(require,"src.core.game3.field")
          local okRt,Runtime=pcall(require,"src.core.game3.runtime")
          if not okRt or type(Runtime)~="table" then Runtime=nil end
          if not okFd or type(Field)~="table" then Field={} end
          went=okW and type(Warp.scripted)=="function" and pcall(Warp.scripted,
            (Runtime and Runtime._mod) or Field._mod,Field._game or (Runtime and Runtime._game),
            "warp",port.map,port.x,port.y,"down",arrived)
        end
        if not went then arrived() end
      end
      -- FireRed / LeafGreen have a ferry crossing scene of their own (the Seagallop's): it plays
      -- first, sailing west for Hoenn and east for Kanto, and the game arrives when it ends.
      -- A game without its pictures (Ruby, Sapphire, Emerald) goes straight there.
      local played=false
      pcall(function()
        local Sea=require("src.ui.game3.seagallop")
        local CacheFs=require("src.import.CacheFs")
        local raw=CacheFs.readActive("data/generated/gba/seagallop/ferry.rgba")
        if type(Sea)=="table" and type(Sea.start)=="function" and type(raw)=="string" and #raw>0 then
          played=Sea.start(1,port.kanto and 2 or 0,sail,nil)==true
        end
      end)
      if not played then sail() end
      return false
    end
  end)
]=]):format(M.SPECIAL, M.SPECIAL, M.VAR)
end

return M
