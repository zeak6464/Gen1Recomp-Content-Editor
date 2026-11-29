-- Seasons: the rules shared by the editor and the game

local Core = {}

Core.SEASONS = { "spring", "summer", "autumn", "winter" }
Core.LABELS = { spring = "Spring", summer = "Summer", autumn = "Autumn", winter = "Winter" }
Core.IS = { spring = true, summer = true, autumn = true, winter = true }

-- Season clock modes
Core.MODES = { months = true, monthly = true, days = true }

Core.DEFAULTS = {
  mode = "monthly", hemisphere = "north", days = 7,
  weather = true, -- seasonal weather odds
  snow = true, -- winter brings snow where it rains
  heat = true,
  recolour = true,
  footprints = true,
}

-- Real seasons by month
local NORTH = { "winter", "winter", "spring", "spring", "spring", "summer", "summer", "summer",
  "autumn", "autumn", "autumn", "winter" }
local FLIP = { spring = "autumn", summer = "winter", autumn = "spring", winter = "summer" }

-- Days since 1 January 2000
local function dayNumber(y, m, d)
  if m <= 2 then y, m = y - 1, m + 12 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m - 3) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 730425 -- 730425 = 1 Jan 2000
end
Core.dayNumber = dayNumber

-- The season at a time
function Core.season(cfg, t)
  cfg = cfg or {}
  local mode = Core.MODES[cfg.mode] and cfg.mode or Core.DEFAULTS.mode
  if mode == "monthly" then
    return Core.SEASONS[(t.month - 1) % 4 + 1]
  elseif mode == "days" then
    local n = math.max(1, math.floor(tonumber(cfg.days) or Core.DEFAULTS.days))
    return Core.SEASONS[math.floor(dayNumber(t.year, t.month, t.day) / n) % 4 + 1]
  end
  local s = NORTH[t.month]
  if cfg.hemisphere == "south" then s = FLIP[s] end
  return s
end

-- The look -----------------------------------------------------------------------
-- Which colours change: grass and leaves

local function clamp(v) return math.max(0, math.min(1, v)) end

local function hsv(r, g, b)
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local d = mx - mn
  local h = 0
  if d > 0 then
    if mx == r then h = ((g - b) / d) % 6
    elseif mx == g then h = (b - r) / d + 2
    else h = (r - g) / d + 4 end
    h = h * 60
  end
  return h, mx > 0 and d / mx or 0, mx
end

local function rgb(h, s, v)
  s, v = math.max(0, math.min(1, s)), math.max(0, math.min(1, v))
  h = (h % 360) / 60
  local c = v * s
  local x = c * (1 - math.abs(h % 2 - 1))
  local r, g, b
  if h < 1 then r, g, b = c, x, 0
  elseif h < 2 then r, g, b = x, c, 0
  elseif h < 3 then r, g, b = 0, c, x
  elseif h < 4 then r, g, b = 0, x, c
  elseif h < 5 then r, g, b = x, 0, c
  else r, g, b = c, 0, x end
  local m = v - c
  return r + m, g + m, b + m
end

-- Is a colour grass or leaves?
function Core.isGreen(r, g, b)
  local h, s, v = hsv(r, g, b)
  return h >= 65 and h <= 170 and s >= 0.18 and v >= 0.12
end

-- Grass or leaves, by hue
local function grassShare(h) return clamp((h - 125) / 20) end

local function mix(a, b, t) return a + (b - a) * t end

-- The season looks
local AUTUMN_LEAVES = function(h, s, v) return 20 + 24 * v, math.min(1, s * 1.1 + 0.05), v * 0.95 end
local AUTUMN_GRASS = function(h, s, v) return 95, s * 0.55, v * 0.9 end -- dull, olive green
Core.LOOKS = {
  spring = {
    leaves = function(h, s, v) return h - 6, s * 0.9, v + (1 - v) * 0.12 end, -- fresh and light
    grass = function(h, s, v) return 132, math.min(1, s * 1.15 + 0.04), math.min(1, v * 1.02) end, -- vibrant green
  },
  autumn = { leaves = AUTUMN_LEAVES, grass = AUTUMN_GRASS },
  -- Winter
  winter = { snow = true, leaves = AUTUMN_LEAVES, grass = AUTUMN_GRASS },
}
Core.SNOW = { 0.93, 0.96, 1.0 } -- snow white, a touch of blue

-- How much snow a green gets in winter
function Core.snowAmount(v) return clamp(0.12 + 0.88 * v ^ 2.6) end

-- A colour under snow
function Core.snowOver(r, g, b, k)
  return mix(r, Core.SNOW[1], k), mix(g, Core.SNOW[2], k), mix(b, Core.SNOW[3], k)
end

-- Winter's parts for a 5-bit colour
function Core.winterParts(r, g, b)
  local fr, fg, fb = r / 31, g / 31, b / 31
  if not Core.isGreen(fr, fg, fb) then return nil end
  local h, s, v = hsv(fr, fg, fb)
  local lr, lg, lb = rgb(AUTUMN_LEAVES(h, s, v))
  local gr, gg, gb = rgb(AUTUMN_GRASS(h, s, v))
  local t = grassShare(h)
  return mix(lr, gr, t), mix(lg, gg, t), mix(lb, gb, t), Core.snowAmount(v)
end

-- Winter on the ground
function Core.isSandColour(r, g, b)
  local h, s, v = hsv(r / 31, g / 31, b / 31)
  return h >= 25 and h <= 62 and s >= 0.15 and s <= 0.8 and v >= 0.6
end
Core.DUST = { light = 0.80, dark = 0.75 }
-- A ground colour dusted with snow, or nil
function Core.dust(r, g, b)
  if not Core.isSandColour(r, g, b) then return nil end
  local _, _, v = hsv(r / 31, g / 31, b / 31)
  local t = v >= 0.88 and Core.DUST.light or Core.DUST.dark
  return mix(r / 31, Core.SNOW[1], t), mix(g / 31, Core.SNOW[2], t), mix(b / 31, Core.SNOW[3], t)
end

-- Put the weather's change back on a season colour
function Core.reapply(s, b, w)
  if w >= b then return math.floor(s + (w - b) * (31 - s) / math.max(31 - b, 1) + 0.5) end
  return math.floor(s * w / math.max(b, 1) + 0.5)
end
-- Harsh sun strength on FireRed / LeafGreen
Core.KANTO_SUN = 0.45

-- Footprints in the snow
Core.PRINT_FRAMES = {
  down = { 0, false, true }, up = { 0, false, false }, left = { 1, false, false }, right = { 1, true, false },
}
-- Bike tyre tracks: the picture's frame by the last step's direction and this one's
Core.TIRE_TRANSITIONS = {
  down = { down = 1, up = 2, left = 7, right = 8 },
  up = { down = 1, up = 2, left = 6, right = 5 },
  left = { down = 5, up = 8, left = 3, right = 4 },
  right = { down = 6, up = 7, left = 3, right = 4 },
}
Core.TIRE_FRAMES = {
  { 2, false, false }, { 2, false, false }, { 1, false, false }, { 1, false, false },
  { 0, false, false }, { 0, true, false }, { 3, true, false }, { 3, false, false },
}
-- frame, hflip, vflip of a tyre track
function Core.tireFrame(last, facing)
  local row = Core.TIRE_TRANSITIONS[last] or Core.TIRE_TRANSITIONS[facing] or Core.TIRE_TRANSITIONS.down
  local f = Core.TIRE_FRAMES[row[facing] or 1]
  return f[1], f[2], f[3]
end
Core.PRINT_DARK = { 0.58, 0.66, 0.82 }
Core.PRINT_LIGHT = { 0.76, 0.82, 0.92 }
-- A footprint's colour in the snow
function Core.printColour(t)
  t = clamp(t)
  return mix(Core.PRINT_DARK[1], Core.PRINT_LIGHT[1], t), mix(Core.PRINT_DARK[2], Core.PRINT_LIGHT[2], t),
    mix(Core.PRINT_DARK[3], Core.PRINT_LIGHT[3], t)
end
-- Is a colour snow-covered in winter?
function Core.snowsOver(r, g, b)
  return Core.isGreen(r / 31, g / 31, b / 31) or Core.isSandColour(r, g, b)
end

-- Where the ground gets dusted, per map
function Core.floorMask(w, h, midAt, isFloor, pixel, uses)
  local mids, count = {}, {}
  for y = 0, h - 1 do for x = 0, w - 1 do
    local mid = midAt(x, y)
    mids[y * w + x] = mid
    if mid then
      -- how often each metatile is used
      if uses then count[mid] = count[mid] or uses(mid) or 0
      else count[mid] = (count[mid] or 0) + 1 end
    end
  end end
  -- per metatile
  local info = {}
  local function infoOf(mid)
    local t = info[mid]
    if t then return t end
    t = { sandy = {}, cover = {}, covered = false }
    if pixel then
      for py = 0, 15 do for px = 0, 15 do
        local s, cv = pixel(mid, px, py)
        t.sandy[py * 16 + px] = s == true
        t.cover[py * 16 + px] = cv == true
        if cv then t.covered = true end
      end end
    end
    info[mid] = t
    return t
  end
  local W = w * 16
  local tiles, pixels, floor = {}, {}, {}
  for cell, mid in pairs(mids) do
    if count[mid] >= 3 and isFloor(cell % w, math.floor(cell / w), mid) then floor[cell] = true end
  end
  local function floorPixel(gx, gy)
    if gx < 0 or gy < 0 or gx >= W or gy >= h * 16 then return false end
    local cell = math.floor(gy / 16) * w + math.floor(gx / 16)
    if not floor[cell] then return false end
    return not infoOf(mids[cell]).cover[(gy % 16) * 16 + gx % 16]
  end
  for cell in pairs(floor) do
    local t = infoOf(mids[cell])
    if not t.covered then tiles[cell] = true
    else
      local bx, by = (cell % w) * 16, math.floor(cell / w) * 16
      for i = 0, 255 do
        if t.sandy[i] and not t.cover[i] then pixels[(by + math.floor(i / 16)) * W + bx + i % 16] = true end
      end
    end
  end
  if not pixel then return tiles, pixels end
  -- next to the floor
  local cand = {}
  for y = 0, h - 1 do for x = 0, w - 1 do
    local cell = y * w + x
    if mids[cell] and not floor[cell] then
      for dy = -1, 1 do for dx = -1, 1 do
        local xx, yy = x + dx, y + dy
        if xx >= 0 and xx < w and yy >= 0 and yy < h and floor[yy * w + xx] then cand[cell] = true end
      end end
    end
  end end
  local function ground(gx, gy)
    if gx < 0 or gy < 0 or gx >= W or gy >= h * 16 then return false end
    local cell = math.floor(gy / 16) * w + math.floor(gx / 16)
    if not cand[cell] then return false end
    local t, i = infoOf(mids[cell]), (gy % 16) * 16 + gx % 16
    return t.sandy[i] and not t.cover[i]
  end
  local done, fill = {}, {}
  local D4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
  for cell in pairs(cand) do
    local bx, by = (cell % w) * 16, math.floor(cell / w) * 16
    for i = 0, 255 do
      local gx, gy = bx + i % 16, by + math.floor(i / 16)
      local k = gy * W + gx
      if not done[k] and ground(gx, gy) then
        for _, d in ipairs(D4) do
          if floorPixel(gx + d[1], gy + d[2]) then done[k] = true; fill[#fill + 1] = k; break end
        end
      end
    end
  end
  local n = 1
  while n <= #fill do
    local k = fill[n]; n = n + 1
    pixels[k] = true
    local gx, gy = k % W, math.floor(k / W)
    for _, d in ipairs(D4) do
      local nx, ny = gx + d[1], gy + d[2]
      local nk = ny * W + nx
      if not done[nk] and ground(nx, ny) then done[nk] = true; fill[#fill + 1] = nk end
    end
  end
  return tiles, pixels
end

-- A colour as it looks in a season
function Core.recolour(season, r, g, b)
  local look = Core.LOOKS[season]
  if not look then return nil end
  local fr, fg, fb = r / 31, g / 31, b / 31
  if not Core.isGreen(fr, fg, fb) then return nil end
  local h, s, v = hsv(fr, fg, fb)
  local lr, lg, lb = rgb(look.leaves(h, s, v))
  local gr, gg, gb = rgb(look.grass(h, s, v))
  local t = grassShare(h)
  local nr, ng, nb = mix(lr, gr, t), mix(lg, gg, t), mix(lb, gb, t)
  if look.snow then
    nr, ng, nb = Core.snowOver(nr, ng, nb, Core.snowAmount(v))
  end
  nr, ng, nb = math.floor(clamp(nr) * 31 + 0.5), math.floor(clamp(ng) * 31 + 0.5), math.floor(clamp(nb) * 31 + 0.5)
  if nr == r and ng == g and nb == b then return nil end
  return nr, ng, nb
end

-- Seasonal weather ----------------------------------------------------------------
-- Odds multipliers per season (0 = never)
Core.WEATHER = {
  spring = { rain = 1.4, clouds = 1.2, storm = 0.8, downpour = 0.5, snow = 0, drought = 0 },
  summer = { clear = 1.3, storm = 1.5, rain = 0.8, mist = 0.5, fog = 0.5, snow = 0 },
  autumn = { overcast = 1.4, fog = 1.5, mist = 1.5, rain = 1.1, storm = 0.6, downpour = 0.8, snow = 0, drought = 0 },
  winter = { clear = 0.9, overcast = 1.3, rain = 0.5, storm = 0, downpour = 0, drought = 0 },
}
-- What falls in winter, when it snows there
Core.WINTER_FALLS = { "rain", "storm", "downpour" }

-- Can a weather happen in a season?
function Core.weatherAllowed(kind, season, snow)
  if season == "winter" and snow and kind == "rain" then return false end
  return ((Core.WEATHER[season] or {})[kind] or 1) > 0
end

-- A group's odds in a season
function Core.weatherOdds(base, season, snow, period)
  local nudge = Core.WEATHER[season]
  if not nudge then return base end
  local out = {}
  for k, w in pairs(base or {}) do
    w = math.max(0, tonumber(w) or 0)
    local by = nudge[k] or 1
    out[k] = math.floor(w * by + 0.5)
    if w > 0 and by > 0 and out[k] == 0 then out[k] = 1 end -- turned down, not off
  end
  if season == "winter" and snow then
    local falls = 0
    for _, k in ipairs(Core.WINTER_FALLS) do falls = falls + math.max(0, tonumber((base or {})[k]) or 0) end
    if falls > 0 then
      out.snow = (out.snow or 0) + math.floor(falls + 0.5)
      out.rain = 0
    end
  end
  if period == "night" then out.drought = 0 end
  return out
end

-- Heatwaves
Core.HEAT_DAYS, Core.HEAT_ONE_IN = 2, 5
local function heatHash(n)
  local h = n % 2147483647
  for _ = 1, 4 do
    h = (h * 48271 + 11) % 2147483647
    h = (h % 65536) * 32749 + math.floor(h / 65536) -- swap the halves, so near numbers part ways
  end
  return h
end

-- Is a date in a heatwave?
function Core.heatwaveDay(t)
  local spell = math.floor(dayNumber(t.year, t.month, t.day) / Core.HEAT_DAYS)
  return heatHash(spell + 977) % Core.HEAT_ONE_IN == 0
end

-- A pick, with heatwaves applied
function Core.heatwave(kind, season, period, t)
  if kind == "clear" and season == "summer" and period == "day" and Core.heatwaveDay(t) then return "drought" end
  return kind
end

return Core
