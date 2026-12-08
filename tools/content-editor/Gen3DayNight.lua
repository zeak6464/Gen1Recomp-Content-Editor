-- Day and night for Gen 3 projects (GFX > Day & night)

local Core = require("Gen3DayNightCore")

local M = {}

M.Core = Core
M.PREVIEWS = { { id = nil, label = "Off" }, { id = "morning", label = "Morning" }, { id = "day", label = "Day" }, { id = "night", label = "Night" } }

local function own(project)
  project.gen3DayNight = project.gen3DayNight or {}
  return project.gen3DayNight
end

-- Mark on an encounter table filled in from Crystal
local function crystalMark(project, targetId)
  return ((((project or {}).gen3DayNight or {}).crystalFilled) or {})[targetId]
end

local function tidy(project)
  local d = project.gen3DayNight
  if d and d.lit then
    for pair, set in pairs(d.lit) do if not next(set) then d.lit[pair] = nil end end
    if not next(d.lit) then d.lit = nil end
  end
  if d and d.paint then
    for pair, set in pairs(d.paint) do if not next(set) then d.paint[pair] = nil end end
    if not next(d.paint) then d.paint = nil end
  end
  if d and d.allDay then
    for id, kinds in pairs(d.allDay) do if not next(kinds) then d.allDay[id] = nil end end
    if not next(d.allDay) then d.allDay = nil end
  end
  if d and d.crystalFilled and not next(d.crystalFilled) then d.crystalFilled = nil end
  if d and d.seasonFilled and not next(d.seasonFilled) then d.seasonFilled = nil end
  if d and d.timeFilled and not next(d.timeFilled) then d.timeFilled = nil end
  if d and d.encounters then
    for id, periods in pairs(d.encounters) do
      for period, kinds in pairs(periods) do if not next(kinds) then periods[period] = nil end end
      if not next(periods) then d.encounters[id] = nil end
    end
    if not next(d.encounters) then d.encounters = nil end
  end
  if d and not next(d) then project.gen3DayNight = nil end
end

function M.enabled(project)
  return ((project or {}).gen3DayNight or {}).enabled == true
end

-- Turn day and night on or off
function M.setEnabled(project, on, kanto)
  kanto = kanto ~= false
  if M.enabled(project) == (on == true) then return false end
  own(project).enabled = on == true or nil
  if on then project.gen3DayNight.encountersOff = nil end -- Encounter tables come on with the clock
  if on and (kanto or next(M.defaultLooks(project))) and not (project.gen3DayNight.paint and next(project.gen3DayNight.paint)) then
    M.addDefaultLooks(project)
  end
  tidy(project)
  return true
end

-- Is this a FireRed / LeafGreen project?
local function gameOf(project)
  return tostring(require("Generation").versionId(project or {}) or ""):lower()
end

function M.isKanto(project)
  return not require("Generation").isRseId(gameOf(project))
end

-- Tileset names that differ between FireRed and LeafGreen
M.LEAFGREEN_TILESET_SHIFT = -0x20

-- A FireRed tileset pair's name on LeafGreen
function M.leafGreenPair(pair)
  return (tostring(pair):gsub("rom_(%x%x%x%x%x%x%x%x)", function(hex)
    return ("rom_%08x"):format(tonumber(hex, 16) + M.LEAFGREEN_TILESET_SHIFT)
  end))
end

local leafGreenLooks = {}

-- A file of looks under the tileset names of the project's game
local function looksFor(file, project)
  local ok, looks = pcall(require, file)
  if not ok or type(looks) ~= "table" then return {} end
  if not M.isKanto(project) then return {} end
  if gameOf(project) ~= "leafgreen" then return looks end
  if not leafGreenLooks[file] then
    leafGreenLooks[file] = {}
    for pair, set in pairs(looks) do leafGreenLooks[file][M.leafGreenPair(pair)] = set end
  end
  return leafGreenLooks[file]
end

-- Another game's maps in the mod (GAME PATCHES > FireRed Maps / Emerald Maps): which, and the names its things go by
M.IMPORTS = {
  kanto = { link = "Gen3FrLink", flag = "gen3FrLink", region = "gen3FrRegion", wild = "gen3FrWild",
    pair = "frlg__", map = "EM_KANTO_", looks = "Gen3DayNightDefaults" },
  hoenn = { link = "Gen3EmLink", flag = "gen3EmLink", region = "gen3EmRegion", wild = "gen3EmWild",
    pair = "em__", map = "FR_HOENN_", looks = "Gen3DayNightHoennDefaults" },
}

-- The other region the project can bring in: Kanto on Ruby, Sapphire and Emerald, Hoenn on FireRed and LeafGreen
function M.importInfo(project)
  local info = M.IMPORTS[M.isKanto(project) and "hoenn" or "kanto"]
  local ok, link = pcall(require, info.link)
  if ok and type(link) == "table" then
    info.pair, info.map = link.PAIR or info.pair, link.REGION or info.map
  end
  return info
end

-- Are the other game's tilesets in use?
function M.importOn(project)
  return (project or {})[M.importInfo(project).flag] == true
end

-- Is the other region imported with its wild Pokemon?
function M.importWild(project)
  local info = M.importInfo(project)
  return (project or {})[info.region] == true and (project or {})[info.wild] ~= false
end

-- The other region's default night looks, under the import's tileset names
local importLooks = {}
function M.importedLooks(project)
  if not M.importOn(project) then return {} end
  local info = M.importInfo(project)
  local key = info.looks .. "|" .. info.pair
  if not importLooks[key] then
    local out = {}
    local ok, looks = pcall(require, info.looks)
    if ok and type(looks) == "table" then
      for pair, set in pairs(looks) do out[info.pair .. pair] = set end
    end
    importLooks[key] = out
  end
  return importLooks[key]
end

local function homeLooks(project)
  local game = gameOf(project)
  if game == "emerald" then
    -- Emerald
    local ok, looks = pcall(require, "Gen3DayNightHoennDefaults")
    return ok and type(looks) == "table" and looks or {}
  elseif game == "ruby" or game == "sapphire" then
    -- Ruby / Sapphire
    local ok, looks = pcall(require, "Gen3DayNightRubyDefaults")
    return ok and type(looks) == "table" and looks or {}
  end
  return looksFor("Gen3DayNightDefaults", project)
end

-- The default night looks: the game's own, and an imported region's
local joinedLooks = setmetatable({}, { __mode = "k" })
function M.defaultLooks(project)
  local home, far = homeLooks(project), M.importedLooks(project)
  if not next(far) then return home end
  local cache = joinedLooks[home]
  if not (cache and cache.far == far) then
    cache = { far = far, all = {} }
    for pair, set in pairs(home) do cache.all[pair] = set end
    for pair, set in pairs(far) do cache.all[pair] = set end
    joinedLooks[home] = cache
  end
  return cache.all
end

-- Give an imported region's tilesets their night looks, once; tilesets that have looks already are left alone
function M.addImportedLooks(project)
  local d = (project or {}).gen3DayNight
  if not (d and d.enabled) then return 0 end
  local far = M.importedLooks(project)
  if not next(far) then
    if d.importLooks then d.importLooks = nil end
    return 0
  end
  if d.importLooks then return 0 end
  d.importLooks = true
  local n = 0
  for pair, set in pairs(far) do
    if not (d.paint and d.paint[pair]) then
      d.paint = d.paint or {}
      d.paint[pair] = {}
      for mid, rec in pairs(set) do
        local cols = {}
        for i, c in ipairs(rec.cols) do cols[i] = c end
        d.paint[pair][tostring(mid)] = { px = rec.px, cols = cols }
        n = n + 1
      end
    end
  end
  if n > 0 then M.paintRevision = (M.paintRevision or 0) + 1 end
  return n
end

-- Default looks that were removed or redrawn
function M.retiredLooks(project)
  local game = gameOf(project)
  if game == "ruby" or game == "sapphire" then
    local ok, looks = pcall(require, "Gen3DayNightRubyRetired")
    return ok and type(looks) == "table" and looks or {}
  end
  return looksFor("Gen3DayNightRetired", project)
end

-- Every set of retired looks, oldest first
function M.retiredSets(project)
  local sets = { M.retiredLooks(project) }
  local game = gameOf(project)
  if game ~= "ruby" and game ~= "sapphire" and game ~= "emerald" then
    for i = 2, 99 do
      local file = "Gen3DayNightRetired" .. i
      if not pcall(require, file) then break end
      sets[#sets + 1] = looksFor(file, project)
    end
  end
  return sets
end

-- Bring a project's unchanged old default looks up to date
function M.retireLooks(project)
  local d = (project or {}).gen3DayNight
  if not (d and d.paint) then return 0 end
  local n = 0
  local defaults = M.defaultLooks(project)
  for _, retired in ipairs(M.retiredSets(project)) do
  for pair, set in pairs(retired) do
    local mine = d.paint[pair]
    if mine then
      for mid, rec in pairs(set) do
        local have = mine[tostring(mid)]
        if type(have) == "table" and have.px == rec.px
            and table.concat(have.cols or {}, ",") == table.concat(rec.cols, ",") then
          local now = (defaults[pair] or {})[mid] -- redrawn: follow it; gone: clear
          if now then
            local cols = {}
            for i, c in ipairs(now.cols) do cols[i] = c end
            mine[tostring(mid)] = { px = now.px, cols = cols }
          else
            mine[tostring(mid)] = nil
          end
          n = n + 1
        end
      end
    end
  end
  end
  if n > 0 then
    M.paintRevision = (M.paintRevision or 0) + 1
    for pair, set in pairs(d.paint) do if not next(set) then d.paint[pair] = nil end end
    if not next(d.paint) then d.paint = nil end
  end
  return n
end

local function sameLook(a, b)
  return type(a) == "table" and type(b) == "table" and a.px == b.px
    and table.concat(a.cols or {}, ",") == table.concat(b.cols or {}, ",")
end

local function copyLook(rec)
  local cols = {}
  for i, c in ipairs(rec.cols) do cols[i] = c end
  return { px = rec.px, cols = cols }
end

-- A project moved between Ruby / Sapphire and Emerald keeps its tileset names, but the tilesets differ:
-- the other game's untouched default looks give way to this game's. Looks you drew yourself stay.
function M.repairSwitchedLooks(project)
  local d = (project or {}).gen3DayNight
  if not d then return 0 end
  local game = gameOf(project)
  if d.looksGame == game then return 0 end
  d.looksGame = game
  local other = game == "emerald" and "Gen3DayNightRubyDefaults"
    or (game == "ruby" or game == "sapphire") and "Gen3DayNightHoennDefaults" or nil
  if not (other and d.paint) then return 0 end
  local ok, old = pcall(require, other)
  if not ok or type(old) ~= "table" then return 0 end
  local now = homeLooks(project)
  local n = 0
  for pair, set in pairs(old) do
    local mine = d.paint[pair]
    if mine then
      local foreign = {}
      for mid, rec in pairs(set) do
        local have = mine[tostring(mid)]
        if have and sameLook(have, rec) and not sameLook(have, (now[pair] or {})[mid]) then
          foreign[#foreign + 1] = mid
        end
      end
      if #foreign > 0 then
        for _, mid in ipairs(foreign) do
          local rec = (now[pair] or {})[mid]
          mine[tostring(mid)] = rec and copyLook(rec) or nil
          n = n + 1
        end
        -- and the looks this game has for the tileset that the other didn't
        for mid, rec in pairs(now[pair] or {}) do
          if mine[tostring(mid)] == nil then mine[tostring(mid)] = copyLook(rec); n = n + 1 end
        end
      end
    end
  end
  if n > 0 then
    -- tilesets only this game has looks for
    for pair, set in pairs(now) do
      if d.paint[pair] == nil then
        d.paint[pair] = {}
        for mid, rec in pairs(set) do d.paint[pair][tostring(mid)] = copyLook(rec); n = n + 1 end
      end
    end
    M.paintRevision = (M.paintRevision or 0) + 1
    tidy(project)
  end
  return n
end

-- Move a LeafGreen project's looks stored under FireRed tileset names
function M.repairLeafGreenLooks(project)
  local d = (project or {}).gen3DayNight
  if not (d and d.paint) or gameOf(project) ~= "leafgreen" then return false end
  local ok, looks = pcall(require, "Gen3DayNightDefaults")
  if not ok or type(looks) ~= "table" then return false end
  local changed = false
  for pair in pairs(looks) do
    local to = M.leafGreenPair(pair)
    local from = d.paint[pair]
    if to ~= pair and from then
      local set = d.paint[to] or {}
      for id, rec in pairs(from) do if set[id] == nil then set[id] = rec end end
      d.paint[to], d.paint[pair] = set, nil
      changed = true
    end
  end
  if changed then M.paintRevision = (M.paintRevision or 0) + 1 end
  return changed
end

-- Give every block in the defaults that has no night look its default one
function M.addDefaultLooks(project)
  local n = 0
  M.repairLeafGreenLooks(project)
  M.retireLooks(project)
  for pair, set in pairs(M.defaultLooks(project)) do
    for mid, rec in pairs(set) do
      if not M.hasNightPixels(project, pair, mid) then
        local d = own(project)
        d.paint = d.paint or {}
        d.paint[pair] = d.paint[pair] or {}
        local cols = {}
        for i, c in ipairs(rec.cols) do cols[i] = c end
        d.paint[pair][tostring(mid)] = { px = rec.px, cols = cols }
        n = n + 1
      end
    end
  end
  if n > 0 then M.paintRevision = (M.paintRevision or 0) + 1 end
  tidy(project)
  return n
end

-- A short mark of the default looks as they are now: it changes when any are added or redrawn
local function defaultsMark(defaults)
  local blocks, lit = 0, 0
  for _, set in pairs(defaults) do
    for _, rec in pairs(set) do
      blocks = blocks + 1
      lit = lit + #(tostring(rec.px):gsub("%.", "")) + #rec.cols
    end
  end
  return blocks .. ":" .. lit
end

-- Keep a project's night looks in step with the editor's defaults. Run when the project's panels open and
-- every time the mod is built, so an older project never plays with an older set of looks:
-- old default looks nobody redrew follow their new drawing, and blocks the defaults have gained since
-- the project last saw them are added. Looks you drew or cleared yourself are left alone until the
-- defaults next change.
function M.refreshLooks(project)
  local d = (project or {}).gen3DayNight
  if not (d and d.enabled) then return 0 end
  local n = M.retireLooks(project)
  local defaults = M.defaultLooks(project)
  if not next(defaults) then return n end
  local mark = defaultsMark(defaults)
  d = project.gen3DayNight
  if d.looksMark ~= mark then
    d.looksMark = mark
    if d.paint and next(d.paint) then n = n + M.addDefaultLooks(project) end
  end
  return n
end

-- How many default night looks the project doesn't have
function M.missingDefaultLooks(project)
  local n = 0
  for pair, set in pairs(M.defaultLooks(project)) do
    for mid in pairs(set) do if not M.hasNightPixels(project, pair, mid) then n = n + 1 end end
  end
  return n
end

-- The settings in effect (defaults filled in)
function M.settings(project)
  local out = {}
  for k, v in pairs(Core.DEFAULTS) do out[k] = v end
  for k, v in pairs((project or {}).gen3DayNight or {}) do
    if k ~= "lit" and k ~= "enabled" and k ~= "paint" and k ~= "encounters" and k ~= "crystal"
        and k ~= "encountersOff" and k ~= "allDay" and k ~= "crystalFilled"
        and k ~= "seasonEncountersOff" and k ~= "seasonFilled" and k ~= "timeFilled"
        and k ~= "routeTimesOff" and k ~= "importLooks" and k ~= "looksGame" and k ~= "looksMark" then out[k] = v end
  end
  return out
end

-- Change one setting
function M.set(project, key, value)
  if value == Core.DEFAULTS[key] then value = nil end
  local d = own(project)
  if d[key] == value then tidy(project) return false end
  d[key] = value
  tidy(project)
  return true
end

-- Lit colours ---------------------------------------------------------------

local function litKey(pal, colour) return ("%d/%d"):format(pal, colour) end

function M.isLit(project, pair, pal, colour)
  local set = ((((project or {}).gen3DayNight or {}).lit or {})[pair])
  return set ~= nil and set[litKey(pal, colour)] == true
end

-- Turn "stays lit at night" on or off for one palette colour of a tileset
function M.setLit(project, pair, pal, colour, on)
  if colour == 0 or M.isLit(project, pair, pal, colour) == (on == true) then return false end
  local d = own(project)
  d.lit = d.lit or {}
  d.lit[pair] = d.lit[pair] or {}
  d.lit[pair][litKey(pal, colour)] = on == true or nil
  tidy(project)
  return true
end

-- Every lit colour
function M.litList(project)
  local out = {}
  for pair, set in pairs((((project or {}).gen3DayNight or {}).lit) or {}) do
    for key in pairs(set) do
      local pal, colour = key:match("^(%d+)/(%d+)$")
      if pal then out[#out + 1] = { pair = pair, pal = tonumber(pal), colour = tonumber(colour) } end
    end
  end
  table.sort(out, function(a, b)
    if a.pair ~= b.pair then return a.pair < b.pair end
    if a.pal ~= b.pal then return a.pal < b.pal end
    return a.colour < b.colour
  end)
  return out
end

-- How many pixels of the tileset's saved blocks use a palette colour
function M.colourUses(S, pair, pal, colour)
  local pack = require("Gen3Blocks").pack(S, pair)
  if not pack then return 0 end
  local want, n = pal * 16 + colour, 0
  for _, pixels in ipairs({ pack.under or {}, pack.over or {} }) do
    for i = 1, #pixels do if pixels[i] == want then n = n + 1 end end
  end
  return n
end

-- Night paint: pixels with their own night colour ---------------------------------

local DIGITS = "123456789abcdefghijklmnopqrstuvwxyz"
M.MAX_NIGHT_COLOURS = #DIGITS

-- A block's night colours
function M.nightPixels(project, pair, mid)
  local rec = ((((project or {}).gen3DayNight or {}).paint or {})[pair] or {})[tostring(mid)]
  local out = {}
  if not rec then return out end
  for i = 1, 256 do
    local k = DIGITS:find(rec.px:sub(i, i), 1, true)
    if k and rec.cols[k] then out[i] = rec.cols[k] end
  end
  return out
end

function M.hasNightPixels(project, pair, mid)
  return ((((project or {}).gen3DayNight or {}).paint or {})[pair] or {})[tostring(mid)] ~= nil
end

-- Give pixels a night colour, or nil to clear it
function M.setNightPixels(project, pair, mid, pixels, colour)
  if colour ~= nil then
    colour = tostring(colour):lower():gsub("^#", "")
    if not Core.hex(colour) then return false end
  end
  local cur = M.nightPixels(project, pair, mid)
  local changed = false
  for _, i in ipairs(pixels) do
    if i >= 1 and i <= 256 and cur[i] ~= colour then cur[i] = colour; changed = true end
  end
  if not changed then return false end
  local cols, index, px = {}, {}, {}
  for i = 1, 256 do
    local c = cur[i]
    if c and not index[c] then
      if #cols >= #DIGITS then return false end
      cols[#cols + 1] = c; index[c] = #cols
    end
    px[i] = c and DIGITS:sub(index[c], index[c]) or "."
  end
  M.paintRevision = (M.paintRevision or 0) + 1
  local d = own(project)
  d.paint = d.paint or {}
  d.paint[pair] = d.paint[pair] or {}
  d.paint[pair][tostring(mid)] = #cols > 0 and { px = table.concat(px), cols = cols } or nil
  tidy(project)
  return true
end

-- A block was rotated: turn its night look too
function M.rotateNightPixels(project, pair, mid)
  local rec = ((((project or {}).gen3DayNight or {}).paint or {})[pair] or {})[tostring(mid)]
  if not rec or type(rec.px) ~= "string" or #rec.px ~= 256 then return false end
  local out = {}
  for y = 0, 15 do
    for x = 0, 15 do
      local i = (15 - x) * 16 + y + 1
      out[y * 16 + x + 1] = rec.px:sub(i, i)
    end
  end
  rec.px = table.concat(out)
  M.paintRevision = (M.paintRevision or 0) + 1
  return true
end

-- A block was flipped: flip its night look too
function M.flipNightPixels(project, pair, mid, horizontal)
  local rec = ((((project or {}).gen3DayNight or {}).paint or {})[pair] or {})[tostring(mid)]
  if not rec or type(rec.px) ~= "string" or #rec.px ~= 256 then return false end
  local out = {}
  for y = 0, 15 do
    for x = 0, 15 do
      local i = (horizontal and y or 15 - y) * 16 + (horizontal and 15 - x or x) + 1
      out[y * 16 + x + 1] = rec.px:sub(i, i)
    end
  end
  rec.px = table.concat(out)
  M.paintRevision = (M.paintRevision or 0) + 1
  return true
end

-- Every painted block
function M.paintedBlocks(project)
  local out = {}
  for pair, set in pairs((((project or {}).gen3DayNight or {}).paint) or {}) do
    for mid in pairs(set) do out[#out + 1] = { pair = pair, mid = tonumber(mid) } end
  end
  table.sort(out, function(a, b) if a.pair ~= b.pair then return a.pair < b.pair end return a.mid < b.mid end)
  return out
end

-- A block's finished day picture
function M.dayPixels(S, pair, mid)
  local Blocks = require("Gen3Blocks")
  local def = Blocks.definition(S, pair, mid)
  local pack = Blocks.pack(S, pair)
  if not def or not pack then return nil end
  local u, o = Blocks.composeBlock(S, pair, def)
  if not u then return nil end
  local out = {}
  for i = 1, 256 do
    local v = (o and o[i] and o[i] % 16 ~= 0) and o[i] or u[i]
    local c = v and v % 16 ~= 0 and pack.rgb[math.floor(v / 16)] and pack.rgb[math.floor(v / 16)][v % 16]
    if not c and v and u[i] then
      -- colour 0 of the bottom layer is the backdrop
      c = pack.rgb[math.floor(u[i] / 16)] and pack.rgb[math.floor(u[i] / 16)][u[i] % 16]
    end
    out[i] = c and { c[1] / 255, c[2] / 255, c[3] / 255 } or false
  end
  return out
end

local overlays = {}
-- A 16x16 image of a block's night pixels (transparent elsewhere), or nil
function M.nightOverlay(S, pair, mid)
  local rec = ((((S.project or {}).gen3DayNight or {}).paint or {})[pair] or {})[tostring(mid)]
  if not rec then return nil end
  local key = pair .. "|" .. mid .. "|" .. rec.px .. table.concat(rec.cols, ",")
  local hit = overlays[pair .. "|" .. mid]
  if hit and hit.key == key then return hit.image end
  local data = love.image.newImageData(16, 16)
  for i, c in pairs(M.nightPixels(S.project, pair, mid)) do
    local r, g, b = Core.hex(c)
    data:setPixel((i - 1) % 16, math.floor((i - 1) / 16), r, g, b, 1)
  end
  local image = love.graphics.newImage(data)
  image:setFilter("nearest", "nearest")
  overlays[pair .. "|" .. mid] = { key = key, image = image }
  return image
end

-- Finding similar blocks -------------------------------------------------------

local function hexOf(c)
  return c and ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
    math.floor(c[3] * 255 + 0.5)) or nil
end

-- What a reference block's night look does
function M.learn(S, pair, mid)
  local day = M.dayPixels(S, pair, mid)
  local night = M.nightPixels(S.project, pair, mid)
  if not day or not next(night) then return nil end
  local votes, frame = {}, {}
  for i, n in pairs(night) do
    local d = hexOf(day[i])
    if d then
      votes[d] = votes[d] or {}
      votes[d][n] = (votes[d][n] or 0) + 1
    end
  end
  local map = {}
  for d, v in pairs(votes) do
    local best, most = nil, -1
    for n, count in pairs(v) do if count > most then best, most = n, count end end
    map[d] = best
  end
  for i in pairs(night) do
    local x, y = (i - 1) % 16, math.floor((i - 1) / 16)
    for _, dd in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local nx, ny = x + dd[1], y + dd[2]
      if nx >= 0 and nx < 16 and ny >= 0 and ny < 16 then
        local k = ny * 16 + nx + 1
        local h = hexOf(day[k])
        if h and not night[k] and not map[h] then frame[h] = true end
      end
    end
  end
  if not next(frame) then return nil end
  return { map = map, frame = frame }
end

M.FRAME_SHARE = 0.6
M.MIN_PATCH = 4 -- pixels; smaller specks are left alone

-- The pixels of a block the rule lights
function M.matchBlock(S, rule, pair, mid, opts)
  opts = opts or {}
  local share, minPatch = opts.share or M.FRAME_SHARE, opts.minPatch or M.MIN_PATCH
  local day = M.dayPixels(S, pair, mid)
  if not day then return {}, 0 end
  local hex = {}
  for i = 1, 256 do hex[i] = hexOf(day[i]) end
  local out, total, seen = {}, 0, {}
  for i = 1, 256 do
    if not seen[i] and rule.map[hex[i] or ""] then
      local comp, stack, fr, other = {}, { i }, 0, 0
      seen[i] = true
      while #stack > 0 do
        local k = table.remove(stack)
        comp[#comp + 1] = k
        local x, y = (k - 1) % 16, math.floor((k - 1) / 16)
        for _, dd in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
          local nx, ny = x + dd[1], y + dd[2]
          if nx >= 0 and nx < 16 and ny >= 0 and ny < 16 then
            local n = ny * 16 + nx + 1
            local h = hex[n] or ""
            if rule.map[h] then
              if not seen[n] then seen[n] = true; stack[#stack + 1] = n end
            elseif rule.frame[h] then fr = fr + 1
            else other = other + 1 end
          end
        end
      end
      if #comp >= minPatch and fr > 0 and fr / (fr + other) >= share then
        for _, k in ipairs(comp) do out[k] = rule.map[hex[k]] end
        total = total + #comp
      end
    end
  end
  return out, total
end

-- Tilesets that outdoor maps use
function M.outdoorPairs(S)
  local ids, usedBy = require("Gen3Blocks").pairs(S)
  local out = {}
  for _, pair in ipairs(ids or {}) do
    for _, mapId in ipairs(usedBy[pair] or {}) do
      if M.isOutdoorMap(S, mapId) or M.mapKind(S, mapId) == nil and (S.project.maps or {})[mapId] then
        out[#out + 1] = pair
        break
      end
    end
  end
  table.sort(out)
  return out
end

M.LOOSE = { share = 0.4, minPatch = 2 } -- "Looser match"

-- Every distinct rule from the examples
function M.rules(S, examples)
  local out, seen = {}, {}
  for _, e in ipairs(examples) do
    local rule = M.learn(S, e.pair, e.mid)
    if rule then
      local keys = {}
      for d, n in pairs(rule.map) do keys[#keys + 1] = d .. ">" .. n end
      for f in pairs(rule.frame) do keys[#keys + 1] = "|" .. f end
      table.sort(keys)
      local key = table.concat(keys, ",")
      if not seen[key] then seen[key] = true; out[#out + 1] = rule end
    end
  end
  return out
end

-- Blocks like the examples
function M.findSimilarTo(S, examples, pairList, opts)
  local rules = M.rules(S, examples)
  if #rules == 0 then return nil, "Give a block a night look first -- it's the example." end
  local skip = {}
  for _, e in ipairs(examples) do skip[e.pair .. "|" .. e.mid] = true end
  local Blocks = require("Gen3Blocks")
  local out = {}
  for _, pair in ipairs(pairList) do
    for _, mid in ipairs(Blocks.ids(S, pair) or {}) do
      if not skip[pair .. "|" .. mid] then
        local pixels, count = {}, 0
        for _, rule in ipairs(rules) do
          local px = M.matchBlock(S, rule, pair, mid, opts)
          for k, c in pairs(px) do if not pixels[k] then pixels[k] = c; count = count + 1 end end
        end
        if count > 0 then
          out[#out + 1] = { pair = pair, mid = mid, pixels = pixels, count = count,
            already = M.hasNightPixels(S.project, pair, mid) }
        end
      end
    end
  end
  return out, nil, #rules
end

-- Blocks like one reference block
function M.findSimilar(S, refPair, refMid, pairList, opts)
  if not M.learn(S, refPair, refMid) then return nil, "Give this block a night look first -- it's the example." end
  return M.findSimilarTo(S, { { pair = refPair, mid = refMid } }, pairList, opts)
end

local function luminance(hex)
  local r, g, b = Core.hex(hex)
  return 0.299 * r + 0.587 * g + 0.114 * b
end

-- Light pixels of a block the search missed
function M.likeExample(S, pair, mid, pixels, exPair, exMid)
  local rule = M.learn(S, exPair, exMid)
  if not rule then return nil, "The example has no night look" end
  local day = M.dayPixels(S, pair, mid)
  if not day or #pixels == 0 then return nil, "Select the pixels to light first" end
  local mine, seen = {}, {}
  for _, i in ipairs(pixels) do
    local h = hexOf(day[i])
    if h and not seen[h] then seen[h] = true; mine[#mine + 1] = h end
  end
  local theirs = {}
  for d in pairs(rule.map) do theirs[#theirs + 1] = d end
  table.sort(mine, function(a, b) return luminance(a) < luminance(b) end)
  table.sort(theirs, function(a, b) return luminance(a) < luminance(b) end)
  local to = {}
  for k, h in ipairs(mine) do
    local t = #mine == 1 and math.ceil(#theirs / 2) or 1 + math.floor((k - 1) * (#theirs - 1) / (#mine - 1) + 0.5)
    to[h] = rule.map[theirs[t]]
  end
  local out, n = {}, 0
  for _, i in ipairs(pixels) do
    local c = to[hexOf(day[i]) or ""]
    if c then out[i] = c; n = n + 1 end
  end
  return out, n
end

function M.lightLikeExample(S, pair, mid, pixels, exPair, exMid)
  local out, n = M.likeExample(S, pair, mid, pixels, exPair, exMid)
  if not out then return nil, n end
  local byColour = {}
  for i, c in pairs(out) do byColour[c] = byColour[c] or {}; table.insert(byColour[c], i) end
  for c, list in pairs(byColour) do M.setNightPixels(S.project, pair, mid, list, c) end
  return n
end

-- Take a block's night look away
function M.clearNightLook(project, pair, mid)
  if not M.hasNightPixels(project, pair, mid) then return false end
  local d = own(project)
  d.paint[pair][tostring(mid)] = nil
  M.paintRevision = (M.paintRevision or 0) + 1
  tidy(project)
  return true
end

-- Take every night look away
function M.clearAllNightLooks(project)
  local n = #M.paintedBlocks(project)
  if n == 0 then return 0 end
  own(project).paint = nil
  M.paintRevision = (M.paintRevision or 0) + 1
  tidy(project)
  return n
end

-- Give a found block its night pixels
function M.applySimilar(project, item)
  local byColour = {}
  for i, c in pairs(item.pixels) do
    byColour[c] = byColour[c] or {}
    byColour[c][#byColour[c] + 1] = i
  end
  local changed = false
  for c, list in pairs(byColour) do
    changed = M.setNightPixels(project, item.pair, item.mid, list, c) or changed
  end
  return changed
end

-- Map editor
function M.drawMapNight(S, source, x0, y0, x1, y1, cell, previewIndex)
  if not M.previewIsNight(S) or not ((S.project.gen3DayNight or {}).paint) then return end
  love.graphics.setColor(1, 1, 1, 1)
  for cy = y0, y1 do
    for cx = x0, x1 do
      local index = previewIndex and previewIndex(cx, cy) or cy * source.cellWidth + cx + 1
      for _, layer in ipairs(source.layers or {}) do
        local ref = layer.visible ~= false and layer.cells[index]
        local pair = ref and type(ref.source) == "string" and ref.source:match("^@runtime:(.+)$")
        local image = pair and M.nightOverlay(S, pair, ref.tile)
        if image then love.graphics.draw(image, cx * cell, cy * cell, 0, cell / 16, cell / 16) end
      end
    end
  end
end

-- A map's cells whose block has a night look
local paintedCellCache = {}
function M.paintedCells(S, mapId)
  local p = S.project or {}
  local source = (p.gen3Layered or {})[mapId] or (p.layeredMaps or {})[mapId]
  local key = tostring(M.paintRevision or 0) .. "|" .. tostring(source) .. "|" .. tostring(S.data)
  local hit = paintedCellCache[mapId]
  if hit and hit.key == key then return hit.cells end
  local cells = { width = 0 }
  if (p.gen3DayNight or {}).paint then
    if source then
      local w = source.cellWidth or 0
      cells.width = w
      for _, layer in ipairs(source.layers or {}) do
        if layer.visible ~= false then
          for i, ref in pairs(layer.cells or {}) do
            local pair = type(ref.source) == "string" and ref.source:match("^@runtime:(.+)$")
            if pair and M.hasNightPixels(p, pair, ref.tile) then
              cells[#cells + 1] = { (i - 1) % w, math.floor((i - 1) / w), pair, ref.tile }
            end
          end
        end
      end
    else
      local ok, layout = pcall(require("Gen3Map").layout, S.data, mapId, p)
      if ok and layout and layout.pair and layout.cellAt then
        cells.width = layout.width or 0
        for y = 0, (layout.height or 0) - 1 do
          for x = 0, (layout.width or 0) - 1 do
            local c = layout:cellAt(x, y)
            if c and M.hasNightPixels(p, layout.pair, c.mid) then cells[#cells + 1] = { x, y, layout.pair, c.mid } end
          end
        end
      end
    end
  end
  paintedCellCache[mapId] = { key = key, cells = cells }
  return cells
end

-- World view
function M.drawWorldNight(S, mapId, x, y, w)
  if not M.previewIsNight(S) then return end
  local cells = M.paintedCells(S, mapId)
  if #cells == 0 or cells.width < 1 then return end
  local cs = w / cells.width
  love.graphics.setColor(1, 1, 1, 1)
  for _, c in ipairs(cells) do
    local image = M.nightOverlay(S, c[3], c[4])
    if image then love.graphics.draw(image, x + c[1] * cs, y + c[2] * cs, 0, cs / 16, cs / 16) end
  end
end

-- Is the preview time at night?
function M.previewIsNight(S)
  local h = M.previewHour(S)
  if not h then return false end
  local _, _, _, period = Core.tintAt(M.settings(S.project), math.floor(h) % 24, math.floor((h % 1) * 60))
  return period == "night"
end

-- Wild encounters by time of day ------------------------------------------------

M.ENCOUNTER_KINDS = { land = true, water = true, rocks = true, fishing = true }

local function copyArea(area)
  if type(area) ~= "table" then return nil end
  local out = { rate = tonumber(area.rate) or 0, slots = {} }
  for i, slot in ipairs(area.slots or area.mons or {}) do
    out.slots[i] = { species = slot.species or slot[1], minLevel = tonumber(slot.minLevel or slot[2]) or 1,
      maxLevel = tonumber(slot.maxLevel or slot.minLevel or slot[2]) or 1 }
  end
  return out
end
M.copyArea = copyArea

-- Seasons a table can have a list of its own for (Gen3Season)
local function isSeason(key)
  return require("Gen3SeasonCore").IS[key] == true
end
M.isSeasonKey = isSeason

local IS_PERIOD = { morning = true, day = true, night = true }

-- A list's key into its season and part of the day: "winter_night", "winter" (all day) or "night" (all year)
function M.splitKey(key)
  if type(key) ~= "string" then return nil, nil end
  if IS_PERIOD[key] then return nil, key end
  if isSeason(key) then return key, nil end
  local season, period = key:match("^(%a+)_(%a+)$")
  if season and isSeason(season) and IS_PERIOD[period] then return season, period end
  return nil, nil
end

function M.listKey(season, period)
  if period == "all" then period = nil end
  if season == "year" then season = nil end
  if season and period then return season .. "_" .. period end
  return season or period
end

local function validKey(key)
  local season, period = M.splitKey(key)
  return season ~= nil or period ~= nil
end

-- "Winter night", "Winter", "Night"
function M.keyLabel(key)
  local season, period = M.splitKey(key)
  local text = season and period and (season .. " " .. period) or season or period or tostring(key)
  return text:sub(1, 1):upper() .. text:sub(2)
end

-- An encounter table's own list under one key (see splitKey), or nil
function M.timeArea(project, id, period, kind)
  local t = ((((project or {}).gen3DayNight or {}).encounters or {})[id] or {})[period]
  return t and t[kind] or nil
end

-- Give a table its own list under one key
function M.setTimeArea(project, id, period, kind, area)
  if not M.ENCOUNTER_KINDS[kind] or not validKey(period) then return false end
  if area == nil and M.timeArea(project, id, period, kind) == nil then return false end
  local d = own(project)
  d.encounters = d.encounters or {}
  d.encounters[id] = d.encounters[id] or {}
  d.encounters[id][period] = d.encounters[id][period] or {}
  d.encounters[id][period][kind] = copyArea(area)
  tidy(project)
  return true
end

-- Does this table's kind have lists for the parts of the day?
function M.hasTimeLists(project, id, kind)
  for _, period in ipairs(Core.PERIODS) do
    if M.timeArea(project, id, period, kind) then return true end
  end
  return false
end

-- Give morning, day and night each their own list
function M.startTimeLists(project, id, kind, area)
  local n = 0
  for _, period in ipairs(Core.PERIODS) do
    if not M.timeArea(project, id, period, kind) and M.setTimeArea(project, id, period, kind, area) then n = n + 1 end
  end
  return n
end

-- Back to one all-day list
function M.clearTimeLists(project, id, kind)
  local changed = false
  for _, period in ipairs(Core.PERIODS) do
    changed = M.setTimeArea(project, id, period, kind, nil) or changed
  end
  -- a table filled in from Crystal, back on its all-day list
  if changed and kind == "land" then
    for _, mark in pairs(((project.gen3DayNight or {}).crystalFilled) or {}) do
      if mark.id == id then mark.cleared = true end
    end
  end
  return changed
end

-- Seasons: each can have an all-day list, or morning, day and night lists, of its own
local function seasonList(season)
  if season then return { season } end
  return require("Gen3SeasonCore").SEASONS
end

-- Does this season have morning, day and night lists for the kind?
function M.hasSeasonTimeLists(project, id, season, kind)
  for _, period in ipairs(Core.PERIODS) do
    if M.timeArea(project, id, season .. "_" .. period, kind) then return true end
  end
  return false
end

-- Does this season (or, without one, any season) have lists of its own for the kind?
function M.hasSeasonLists(project, id, kind, season)
  for _, name in ipairs(seasonList(season)) do
    if M.timeArea(project, id, name, kind) or M.hasSeasonTimeLists(project, id, name, kind) then return true end
  end
  return false
end

-- Give a season its own lists, as a copy of the table's usual ones
function M.startSeasonLists(project, id, season, kind, area)
  if not isSeason(season) or M.hasSeasonLists(project, id, kind, season) then return false end
  if not M.setTimeArea(project, id, season, kind, area) then return false end
  if M.hasTimeLists(project, id, kind) then
    for _, period in ipairs(Core.PERIODS) do
      M.setTimeArea(project, id, season .. "_" .. period, kind, M.timeArea(project, id, period, kind) or area)
    end
  end
  return true
end

-- Give a season's morning, day and night each their own list
function M.startSeasonTimeLists(project, id, season, kind, area)
  if not isSeason(season) then return 0 end
  local base = M.timeArea(project, id, season, kind) or area
  if not M.timeArea(project, id, season, kind) then M.setTimeArea(project, id, season, kind, base) end
  local n = 0
  for _, period in ipairs(Core.PERIODS) do
    local key = season .. "_" .. period
    if not M.timeArea(project, id, key, kind) and M.setTimeArea(project, id, key, kind, base) then n = n + 1 end
  end
  return n
end

-- A season back to its one all-day list
function M.clearSeasonTimeLists(project, id, season, kind)
  local changed = false
  for _, period in ipairs(Core.PERIODS) do
    changed = M.setTimeArea(project, id, season .. "_" .. period, kind, nil) or changed
  end
  return changed
end

-- Take a season's lists (or, without one, every season's) away
function M.clearSeasonLists(project, id, kind, season)
  local changed = false
  for _, name in ipairs(seasonList(season)) do
    changed = M.clearSeasonTimeLists(project, id, name, kind) or changed
    changed = M.setTimeArea(project, id, name, kind, nil) or changed
  end
  return changed
end

-- Tables with lists of their own for some part of the day or season, sorted
function M.timeTables(project)
  local out = {}
  for id, periods in pairs((((project or {}).gen3DayNight or {}).encounters) or {}) do
    for period, kinds in pairs(periods) do
      for kind in pairs(kinds) do out[#out + 1] = { id = id, period = period, kind = kind } end
    end
  end
  local seasons, times = { spring = 1, summer = 2, autumn = 3, winter = 4 }, { morning = 1, day = 2, night = 3 }
  local function rank(key)
    local season, period = M.splitKey(key)
    return (seasons[season] or 0) * 4 + (times[period] or 0)
  end
  table.sort(out, function(a, b)
    if a.id ~= b.id then return a.id < b.id end
    if a.period ~= b.period then return rank(a.period) < rank(b.period) end
    return a.kind < b.kind
  end)
  return out
end

-- For the game: time lists while Encounter tables is on, season lists while seasons are, a season's time lists with both
function M.compileEncounters(project)
  local out = {}
  local times = M.encountersEnabled(project)
  local seasons = M.seasonEncountersEnabled(project)
  for _, e in ipairs(M.timeTables(project)) do
    local season, period = M.splitKey(e.period)
    local wanted = times
    if season then wanted = seasons and (period == nil or times) end
    if wanted then
      out[e.id] = out[e.id] or {}
      out[e.id][e.period] = out[e.id][e.period] or {}
      out[e.id][e.period][e.kind] = copyArea(M.timeArea(project, e.id, e.period, e.kind))
    end
  end
  return out
end

-- Pokemon Crystal's encounters (GAME PATCHES > Encounter tables) -----------------

-- Crystal's seven grass slots spread over FireRed's twelve
M.CRYSTAL_SLOTS = { 1, 2, 1, 2, 3, 3, 4, 4, 5, 6, 5, 7 }

-- Encounter tables (GAME PATCHES > Real time clock)
function M.encountersEnabled(project)
  return M.enabled(project) and project.gen3DayNight.encountersOff ~= true
end

function M.setEncounters(project, on)
  if on and not M.enabled(project) then return false end -- the clock comes first
  if M.encountersEnabled(project) == (on == true) then return false end
  local d = own(project)
  d.encountersOff = (not on) or nil
  d.crystal = nil -- an earlier switch, folded into this one
  tidy(project)
  return true
end

-- A table that keeps its all-day list at every time
function M.isAllDay(project, id, kind)
  local t = ((((project or {}).gen3DayNight or {}).allDay) or {})[id]
  return t ~= nil and t[kind] == true
end

function M.setAllDay(project, id, kind, on)
  if M.isAllDay(project, id, kind) == (on == true) then return false end
  local d = own(project)
  d.allDay = d.allDay or {}
  d.allDay[id] = d.allDay[id] or {}
  d.allDay[id][kind] = on == true or nil
  tidy(project)
  return true
end

-- Tables kept on their all-day list
function M.allDayList(project)
  local out = {}
  for id, kinds in pairs((((project or {}).gen3DayNight or {}).allDay) or {}) do
    for kind in pairs(kinds) do out[#out + 1] = { id = id, kind = kind } end
  end
  table.sort(out, function(a, b) return a.id == b.id and a.kind < b.kind or a.id < b.id end)
  return out
end

-- kept for older callers
M.crystalEnabled = M.encountersEnabled
M.setCrystal = M.setEncounters

-- A FireRed land list from Crystal's seven { level, species } slots
function M.crystalArea(slots, rate)
  local area = { rate = rate, slots = {} }
  for i, k in ipairs(M.CRYSTAL_SLOTS) do
    local c = slots[k]
    area.slots[i] = { species = c[2], minLevel = c[1], maxLevel = c[1] }
  end
  return area
end

function M.projectHasTable(project, targetId)
  local tbl = (project or {}).encounters
  if type(tbl) ~= "table" then return false end
  if tbl[targetId] then return true end
  -- by name with spaces taken out
  local labels = require("Gen3Labels")
  local function norm(id)
    local ok, name = pcall(labels.map, id)
    return ok and (tostring(name):gsub(" ", "")) or nil
  end
  local name = norm(targetId)
  if not name then return false end
  for id in pairs(tbl) do
    if norm(id) == name then return true end
  end
  return false
end

-- Where Crystal's lists go
function M.crystalTargets(project)
  local C = require("Gen3CrystalEncounters")
  local out = {}
  -- Kanto imported into Ruby, Sapphire or Emerald: the same tables under the import's names
  local prefix
  if not M.isKanto(project) then
    if not M.importWild(project) then return out end
    prefix = M.importInfo(project).map
  end
  for name, ids in pairs(C.kanto) do
    for _, id in ipairs(ids) do
      if prefix then id = prefix .. (id:gsub("^FR_", "")) end
      out[#out + 1] = { crystal = name, id = id }
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- For the game
function M.compileCrystal(project)
  local C = require("Gen3CrystalEncounters")
  local out = {}
  for _, e in ipairs(M.crystalTargets(project)) do
    local m = C.maps[e.crystal]
    -- only tables the editor hasn't filled in yet
    if crystalMark(project, e.id) == nil and not M.projectHasTable(project, e.id) then
      out[e.id] = {}
      for _, period in ipairs(Core.PERIODS) do
        out[e.id][period] = { land = M.crystalArea(m[period], nil) }
      end
    end
  end
  return out
end

-- Crystal's lists for an encounter table
function M.crystalFor(S, id)
  local C = require("Gen3CrystalEncounters")
  local catalog = (S.data or {}).encounters or {}
  local rec = catalog[id] or ((S.project or {}).encounters or {})[id]
  for _, e in ipairs(M.crystalTargets(S.project)) do
    local other = catalog[e.id]
    if e.id == id or (rec and other and rec.mapGroup ~= nil and other.mapGroup == rec.mapGroup
        and other.mapNum == rec.mapNum) then
      local m = C.maps[e.crystal]
      local lists = {}
      for i, period in ipairs(Core.PERIODS) do
        local base = rec and (rec.land or rec.grass)
        lists[period] = M.crystalArea(m[period], (base and base.rate) or 21)
      end
      return e.crystal, lists
    end
  end
end

-- Is this table filled in with Crystal's lists?
function M.isCrystalFilled(project, id)
  for _, mark in pairs((((project or {}).gen3DayNight or {}).crystalFilled) or {}) do
    if mark.id == id and not mark.cleared then return true end
  end
  return false
end

-- The id the Encounters list shows for one of Crystal's FireRed tables
function M.shownTableId(S, targetId)
  local labels = require("Gen3Labels")
  local proj, data = (S.project or {}).encounters, (S.data or {}).encounters
  local key = labels.encounterKey(targetId, proj, data)
  return labels.preferredEncounterIds(proj, data)[key] or targetId
end

local function sameArea(a, b)
  if not a or not b or #a.slots ~= #b.slots then return false end
  if (tonumber(a.rate) or 0) ~= (tonumber(b.rate) or 0) then return false end
  for i, x in ipairs(a.slots) do
    local y = b.slots[i]
    if x.species ~= y.species or x.minLevel ~= y.minLevel or x.maxLevel ~= y.maxLevel then return false end
  end
  return true
end

-- Has the project changed this table's all-day land list?
function M.userEditedLand(S, id)
  local proj = ((S.project or {}).encounters or {})[id]
  if type(proj) ~= "table" then return false end
  local base = ((S.data or {}).encounters or {})[id]
  local pl = proj.land or proj.grass
  local bl = base and (base.land or base.grass)
  if pl == nil then return bl ~= nil end
  if bl == nil then return true end
  return not sameArea(copyArea(pl), copyArea(bl))
end

-- Give Crystal's morning / day / night lists to FireRed's tables
function M.populateCrystal(S)
  local n = 0
  for _, e in ipairs(M.crystalTargets(S.project)) do
    local mark = crystalMark(S.project, e.id)
    local id = M.shownTableId(S, e.id)
    if mark == nil then
      if M.userEditedLand(S, id) then
        local d = own(S.project)
        d.crystalFilled = d.crystalFilled or {}
        d.crystalFilled[e.id] = { id = id, cleared = true, yours = true }
      elseif not M.hasTimeLists(S.project, id, "land") then
        local _, lists = M.crystalFor(S, id)
        if lists then
          for _, period in ipairs(Core.PERIODS) do M.setTimeArea(S.project, id, period, "land", lists[period]) end
          local d = own(S.project)
          d.crystalFilled = d.crystalFilled or {}
          d.crystalFilled[e.id] = { id = id }
          n = n + 1
        end
      end
    elseif not mark.cleared and M.userEditedLand(S, mark.id) then
      -- Repair for older projects
      local _, lists = M.crystalFor(S, mark.id)
      local untouched = lists ~= nil
      for _, period in ipairs(Core.PERIODS) do
        local t = M.timeArea(S.project, mark.id, period, "land")
        if untouched and not sameArea(t, lists[period]) then untouched = false end
      end
      if untouched then
        M.clearTimeLists(S.project, mark.id, "land")
        mark.cleared, mark.yours = true, true
        n = n + 1
      end
    end
  end
  tidy(S.project)
  return n
end

-- Take Crystal's lists back out
function M.unpopulateCrystal(S)
  local project = S.project
  local d = project.gen3DayNight
  if not (d and d.crystalFilled) then return 0 end
  local n = 0
  local marks = d.crystalFilled
  d.crystalFilled = nil
  for _, mark in pairs(marks) do
    if not mark.cleared then
      local _, lists = M.crystalFor(S, mark.id)
      local untouched = lists ~= nil
      for _, period in ipairs(Core.PERIODS) do
        if untouched and not sameArea(M.timeArea(project, mark.id, period, "land"), lists[period]) then untouched = false end
      end
      if untouched and M.clearTimeLists(project, mark.id, "land") then n = n + 1 end
    end
  end
  tidy(project)
  return n
end

-- Keep the stored tables matching the Encounter tables switch
function M.syncCrystalPopulation(S)
  if not S or not S.project then return false end
  local moved = M.repairLeafGreenLooks(S.project) -- night looks under FireRed's tileset names
  if M.repairSwitchedLooks(S.project) > 0 then moved = true end -- looks left from another game of the pair
  local okFerry, Ferry = pcall(require, "Gen3Ferry") -- sailors placed the first way, with their maps copied
  if okFerry and type(Ferry) == "table" and Ferry.repair and Ferry.repair(S) then moved = true end
  if M.addImportedLooks(S.project) > 0 then moved = true end -- an imported region's night looks
  if M.refreshLooks(S.project) > 0 then moved = true end -- default looks redrawn, taken back out or added since
  local changed, crystal
  if M.encountersEnabled(S.project) then
    crystal = M.populateCrystal(S) > 0
    changed = crystal or moved
  else
    local had = ((S.project.gen3DayNight or {}).crystalFilled) ~= nil
    M.unpopulateCrystal(S)
    crystal = had
    changed = had or moved
  end
  -- Crystal's lists came or went: the routes' season lists are made from them
  if M.syncRouteLists(S, crystal) then changed = true end
  return changed
end

-- Ready-made route lists (Gen3SeasonEncounters) ---------------------------------

-- Seasonal encounters (GAME PATCHES > Real Time Clock): on with Seasons unless switched off
function M.seasonEncountersEnabled(project)
  return M.enabled(project) and require("Gen3Season").enabled(project)
    and project.gen3DayNight.seasonEncountersOff ~= true
end

function M.setSeasonEncounters(project, on)
  if on and not (M.enabled(project) and require("Gen3Season").enabled(project)) then return false end -- Seasons come first
  if M.seasonEncountersEnabled(project) == (on == true) then return false end
  own(project).seasonEncountersOff = (not on) or nil
  tidy(project)
  return true
end

-- Hoenn's morning and night guests (GAME PATCHES > Real Time Clock): on with Encounter tables unless switched off.
-- The switch is for Ruby, Sapphire and Emerald projects; a Hoenn imported into FireRed / LeafGreen follows Encounter tables.
function M.routeTimesEnabled(project)
  return M.encountersEnabled(project) and (M.isKanto(project) or project.gen3DayNight.routeTimesOff ~= true)
end

function M.setRouteTimes(project, on)
  if M.isKanto(project) then return false end
  if on and not M.encountersEnabled(project) then return false end -- Encounter tables come first
  if M.routeTimesEnabled(project) == (on == true) then return false end
  own(project).routeTimesOff = (not on) or nil
  tidy(project)
  return true
end

local SEASON_KEYS = {}
for _, season in ipairs({ "spring", "summer", "autumn", "winter" }) do
  SEASON_KEYS[#SEASON_KEYS + 1] = season
  for _, period in ipairs(Core.PERIODS) do SEASON_KEYS[#SEASON_KEYS + 1] = season .. "_" .. period end
end

-- A number that changes when any of a table's lists under these keys does
local function listSig(project, id, kind, keys)
  local h = 7
  local function add(text)
    text = tostring(text)
    for i = 1, #text do h = (h * 31 + text:byte(i)) % 2147483647 end
  end
  for _, key in ipairs(keys) do
    local area = M.timeArea(project, id, key, kind)
    add(key)
    if area then
      add(area.rate)
      for _, slot in ipairs(area.slots or {}) do add(slot.species); add(slot.minLevel); add(slot.maxLevel) end
    end
  end
  return h
end

-- A table's usual list for a kind: the project's, else the game's
local function usualArea(S, id, kind)
  local rec = ((S.project or {}).encounters or {})[id] or ((S.data or {}).encounters or {})[id]
  if type(rec) ~= "table" then return nil end
  local area = rec[kind]
  if area == nil and kind == "land" then area = rec.grass end
  return copyArea(area)
end

-- The routes' encounter tables, under the ids the Encounters list shows
function M.routeTables(S)
  local G = require("Gen3SeasonEncounters")
  local out = {}
  local proj, data = (S.project or {}).encounters, (S.data or {}).encounters
  for _, id in pairs(require("Gen3Labels").preferredEncounterIds(proj, data)) do
    local region, n = G.routeOf(id)
    if region then out[#out + 1] = { id = id, region = region, n = n } end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- The ready-made season lists for one table and kind: { winter = area, winter_night = area, ... }
function M.routeSeasonLists(S, id, kind)
  local lists = { all = usualArea(S, id, kind) }
  if not lists.all then return nil end
  if kind == "land" and M.hasTimeLists(S.project, id, "land") then
    for _, period in ipairs(Core.PERIODS) do lists[period] = M.timeArea(S.project, id, period, "land") end
  end
  return require("Gen3SeasonEncounters").seasonLists(id, kind, lists)
end

local function fillSeasons(S, id, kind, timed)
  local lists = M.routeSeasonLists(S, id, kind)
  if not lists then return false end
  for key, area in pairs(lists) do M.setTimeArea(S.project, id, key, kind, area) end
  local d = own(S.project)
  d.seasonFilled = d.seasonFilled or {}
  d.seasonFilled[id .. "|" .. kind] = { id = id, kind = kind, timed = timed or nil,
    sig = listSig(S.project, id, kind, SEASON_KEYS) }
  return true
end

-- Give the routes their seasonal guests; tables with season lists already are left alone
function M.populateRouteSeasons(S)
  local n = 0
  for _, t in ipairs(M.routeTables(S)) do
    for _, kind in ipairs({ "land", "water" }) do
      local mark = (((S.project.gen3DayNight or {}).seasonFilled) or {})[t.id .. "|" .. kind]
      local timed = kind == "land" and M.hasTimeLists(S.project, t.id, "land")
      if mark == nil then
        if M.hasSeasonLists(S.project, t.id, kind) then
          local d = own(S.project)
          d.seasonFilled = d.seasonFilled or {}
          d.seasonFilled[t.id .. "|" .. kind] = { id = t.id, kind = kind, yours = true }
        elseif fillSeasons(S, t.id, kind, timed) then
          n = n + 1
        end
      elseif mark.sig and (mark.timed == true) ~= timed
          and listSig(S.project, t.id, kind, SEASON_KEYS) == mark.sig then
        -- the table gained or lost its morning, day and night lists: the untouched season lists follow
        M.clearSeasonLists(S.project, t.id, kind)
        if fillSeasons(S, t.id, kind, timed) then n = n + 1 end
      end
    end
  end
  tidy(S.project)
  return n
end

-- Take the seasonal guests back out; lists that were edited stay
function M.unpopulateRouteSeasons(S)
  local d = S.project.gen3DayNight
  if not (d and d.seasonFilled) then return 0 end
  local n = 0
  local marks = d.seasonFilled
  d.seasonFilled = nil
  for _, mark in pairs(marks) do
    if mark.sig and listSig(S.project, mark.id, mark.kind, SEASON_KEYS) == mark.sig
        and M.clearSeasonLists(S.project, mark.id, mark.kind) then n = n + 1 end
  end
  tidy(S.project)
  return n
end

-- Give Hoenn's routes their morning and night guests; tables with time lists already are left alone
function M.populateRouteTimes(S)
  local G = require("Gen3SeasonEncounters")
  local n = 0
  for _, t in ipairs(M.routeTables(S)) do
    if t.region == "hoenn" and (((S.project.gen3DayNight or {}).timeFilled) or {})[t.id] == nil then
      local mark
      if M.hasTimeLists(S.project, t.id, "land") then
        mark = { id = t.id, yours = true }
      else
        local area = usualArea(S, t.id, "land")
        local lists = area and G.timeLists(t.id, area)
        if lists then
          for _, period in ipairs(Core.PERIODS) do M.setTimeArea(S.project, t.id, period, "land", lists[period]) end
          mark = { id = t.id, sig = listSig(S.project, t.id, "land", Core.PERIODS) }
          n = n + 1
        end
      end
      if mark then
        local d = own(S.project)
        d.timeFilled = d.timeFilled or {}
        d.timeFilled[t.id] = mark
      end
    end
  end
  tidy(S.project)
  return n
end

-- Take Hoenn's morning and night guests back out; lists that were edited stay
function M.unpopulateRouteTimes(S)
  local d = S.project.gen3DayNight
  if not (d and d.timeFilled) then return 0 end
  local n = 0
  local marks = d.timeFilled
  d.timeFilled = nil
  for _, mark in pairs(marks) do
    if mark.sig and listSig(S.project, mark.id, "land", Core.PERIODS) == mark.sig
        and M.clearTimeLists(S.project, mark.id, "land") then n = n + 1 end
  end
  tidy(S.project)
  return n
end

-- Is this table's kind filled in with ready-made season lists, or its grass with ready-made time lists?
function M.isRouteFilled(project, id, kind)
  local d = (project or {}).gen3DayNight or {}
  local season = (d.seasonFilled or {})[id .. "|" .. kind]
  local times = kind == "land" and (d.timeFilled or {})[id] or nil
  return (season ~= nil and season.sig ~= nil), (times ~= nil and times.sig ~= nil)
end

-- Keep the routes' ready-made lists matching the switches. Only does anything when a switch, the project
-- or the list of encounter tables changes (an imported region adds its tables to the same list).
function M.syncRouteLists(S, again)
  local p = S.project
  if not p then return false end
  -- the editor's own encounter tables (names for species, imported regions' tables): made on first use
  if not (((S.data or {})._gen3EditorContent or {}).encounters) then
    pcall(function() require("Gen3ContentAdapter").prepare(S) end)
    if not (((S.data or {})._gen3EditorContent or {}).encounters) then return false end
  end
  local tables = 0
  for _ in pairs(S.data.encounters or {}) do tables = tables + 1 end
  local token = table.concat({ tostring(p), tostring(S.data.encounters), tostring(tables),
    tostring(M.routeTimesEnabled(p)), tostring(M.seasonEncountersEnabled(p)) }, "|")
  if not again and S._g3RouteLists == token then return false end
  S._g3RouteLists = token
  local changed = false
  -- times first: a season's lists are made from them
  if M.routeTimesEnabled(p) then
    if M.populateRouteTimes(S) > 0 then changed = true end
  elseif (p.gen3DayNight or {}).timeFilled then
    M.unpopulateRouteTimes(S)
    changed = true
  end
  if M.seasonEncountersEnabled(p) then
    if M.populateRouteSeasons(S) > 0 then changed = true end
  elseif (p.gen3DayNight or {}).seasonFilled then
    M.unpopulateRouteSeasons(S)
    changed = true
  end
  return changed
end

-- In the game ------------------------------------------------------------------

-- What the game needs, or nil when day and night is off
function M.compile(project)
  if not M.enabled(project) then return nil end
  M.repairLeafGreenLooks(project)
  M.repairSwitchedLooks(project)
  M.refreshLooks(project) -- the mod is always built with the current default looks
  local s = M.settings(project)
  local lit = {}
  for _, e in ipairs(M.litList(project)) do lit[#lit + 1] = { e.pair, e.pal, e.colour } end
  return {
    morning = tonumber(s.morning), day = tonumber(s.day), night = tonumber(s.night),
    blend = tonumber(s.blend), morningTint = tostring(s.morningTint), nightTint = tostring(s.nightTint),
    testHour = tonumber(s.testHour), lit = lit, paint = M.compilePaint(project),
    encounters = M.compileEncounters(project),
    crystal = M.encountersEnabled(project) and M.compileCrystal(project) or nil,
    allDay = M.encountersEnabled(project) and (((project.gen3DayNight or {}).allDay)) or nil,
    season = require("Gen3Season").compile(project), -- seasons (Gen3Season), nil when off
  }
end

-- Night paint for the game
function M.compilePaint(project)
  local out = {}
  for _, e in ipairs(M.paintedBlocks(project)) do
    local rec = project.gen3DayNight.paint[e.pair][tostring(e.mid)]
    out[#out + 1] = { e.pair, e.mid, rec.px, rec.cols }
  end
  return out
end

function M.validate(project)
  require("Gen3Season").validate(project)
  local d = (project or {}).gen3DayNight
  if d == nil then return end
  assert(type(d) == "table", "Day and night settings must be a table")
  for _, k in ipairs({ "morning", "day", "night" }) do
    assert(d[k] == nil or (type(d[k]) == "number" and d[k] >= 0 and d[k] <= 23), "Day and night: bad hour " .. k)
  end
  local s = M.settings(project)
  assert(s.morning < s.day and s.day < s.night, "Day and night: morning, day and night must start in that order")
  assert(d.blend == nil or (type(d.blend) == "number" and d.blend >= 0 and d.blend <= 180), "Day and night: bad blend")
  assert(d.testHour == nil or (type(d.testHour) == "number" and d.testHour >= 0 and d.testHour <= 23),
    "Day and night: bad test hour")
  for _, k in ipairs({ "morningTint", "nightTint" }) do
    assert(d[k] == nil or Core.hex(d[k]), "Day and night: bad colour " .. k)
  end
  assert(#M.litList(project) <= Core.MAX_LIT, ("Day and night: at most %d lit colours"):format(Core.MAX_LIT))
  for pair, set in pairs(d.paint or {}) do
    for mid, rec in pairs(set) do
      assert(tonumber(mid) and type(rec) == "table" and type(rec.px) == "string" and #rec.px == 256
        and not rec.px:find("[^%.1-9a-z]") and type(rec.cols) == "table",
        ("Day and night: bad night paint on %s block %s"):format(pair, tostring(mid)))
      for _, c in ipairs(rec.cols) do assert(Core.hex(c), "Day and night: bad night colour " .. tostring(c)) end
    end
  end
  for id, periods in pairs(d.encounters or {}) do
    for period, kinds in pairs(periods) do
      assert(validKey(period),
        ("Day and night: %s has encounters for an unknown time %s"):format(tostring(id), tostring(period)))
      for kind, area in pairs(kinds) do
        assert(M.ENCOUNTER_KINDS[kind] and type(area) == "table" and type(area.slots) == "table",
          ("Day and night: bad %s %s encounters on %s"):format(period, tostring(kind), tostring(id)))
        for i, slot in ipairs(area.slots) do
          assert(type(slot) == "table" and slot.species ~= nil and tonumber(slot.minLevel) and tonumber(slot.maxLevel),
            ("Day and night: bad slot %d in %s %s encounters on %s"):format(i, period, kind, tostring(id)))
        end
      end
    end
  end
end

-- Editor previews --------------------------------------------------------------

local shader, shaderFailed

-- The editor's preview time
function M.previewHour(S) return S and tonumber(S.g3DayNightHour) end

-- A typical hour for each part of the day
function M.hourFor(S, period)
  local s = M.settings(S.project)
  if period == "morning" then return math.min(s.day - 0.5, s.morning + 2) end
  if period == "night" then return (s.night + 4) % 24 end
  if period == "day" then return math.min(s.night - 0.5, s.day + 3) end
  return nil
end

-- The tint the editor previews, or nil when colours stay as they are
function M.previewTint(S)
  local h = M.previewHour(S)
  if not h then return nil end
  local r, g, b = Core.tintAt(M.settings(S.project), math.floor(h) % 24, math.floor((h % 1) * 60))
  if r > 0.999 and g > 0.999 and b > 0.999 then return nil end
  return r, g, b
end

-- Draw what follows as it looks at the previewed time
function M.beginPreview(S)
  local r, g, b = M.previewTint(S)
  if not r or shaderFailed then return false end
  if not shader then
    local ok, sh = pcall(love.graphics.newShader, Core.SHADER)
    if not ok then shaderFailed = true return false end
    shader = sh
  end
  local lit = {}
  for _, e in ipairs(M.litList(S.project)) do
    local c = require("Gen3Blocks").paletteColours(S, e.pair, e.pal)[e.colour]
    if c and #lit < Core.MAX_LIT then
      lit[#lit + 1] = { math.floor(c[1] * 31 + 0.5), math.floor(c[2] * 31 + 0.5), math.floor(c[3] * 31 + 0.5) }
    end
  end
  shader:send("tint", { r, g, b })
  shader:send("litCount", #lit)
  if #lit > 0 then shader:send("lit", (table.unpack or unpack)(lit)) end
  love.graphics.setShader(shader)
  return true
end

-- The map editor's preview
function M.beginMapPreview(S, mapId)
  if not M.previewHour(S) then return false end
  local kind = M.mapKind(S, mapId)
  if kind ~= nil and not Core.OUTDOOR[kind] then return false end
  return M.beginPreview(S)
end

-- A map's type
function M.mapKind(S, mapId)
  local p = S.project or {}
  local rec = (p.maps or {})[mapId] or ((p.gen3 or {}).maps or {})[mapId]
  local kind = rec and tonumber(rec.mapType)
  if kind == nil then
    local ok, Props = pcall(require, "Gen3MapProperties")
    if ok and Props.resolve then
      local okR, r = pcall(Props.resolve, S, setmetatable({ id = mapId }, { __index = rec or {} }))
      kind = okR and r and tonumber(r.mapType) or nil
    end
  end
  if kind == nil then
    local native = ((S.data or {}).maps or {})[mapId]
    kind = native and tonumber(native.mapType)
  end
  return kind
end

-- Does a map change with the time in game?
function M.isOutdoorMap(S, mapId)
  local kind = M.mapKind(S, mapId)
  return kind ~= nil and Core.OUTDOOR[kind] == true
end

function M.endPreview()
  love.graphics.setShader()
end

return M
