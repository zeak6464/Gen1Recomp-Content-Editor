-- Dynamic weather: the rules shared by the editor and the game

local Core = {}

-- The weathers a group can have
Core.KINDS = {
  { key = "clear", label = "Clear" },
  { key = "clouds", label = "Clouds", id = 1 },
  { key = "overcast", label = "Overcast", id = 11 },
  { key = "rain", label = "Rain", id = 3 },
  { key = "storm", label = "Thunderstorm", id = 5 },
  { key = "downpour", label = "Downpour", id = 13 },
  { key = "fog", label = "Fog", id = 6 },
  { key = "mist", label = "Drifting fog", id = 9 },
  { key = "snow", label = "Snow", id = 4 },
  { key = "ash", label = "Volcanic ash", id = 7 },
  { key = "sandstorm", label = "Sandstorm", id = 8 },
  { key = "drought", label = "Harsh sun", id = 12 },
}
Core.BY_KEY = {}
for _, kind in ipairs(Core.KINDS) do Core.BY_KEY[kind.key] = kind end

Core.PERIODS = { "morning", "day", "night" }

Core.DEFAULTS = {
  minMinutes = 10, maxMinutes = 20,
  -- default odds
  odds = { clear = 55, clouds = 12, overcast = 10, rain = 12, storm = 4, fog = 5, mist = 2 },
}

-- A number from text, the same on every machine
function Core.hash(text)
  local h = 7
  for i = 1, #text do h = (h * 31 + text:byte(i)) % 2147483647 end
  for _ = 1, 3 do h = (h * 48271 + 11) % 2147483647 end
  return h
end

-- The part of the day an hour is in
function Core.period(cfg, hour)
  local m, d, n = tonumber(cfg.morning) or 4, tonumber(cfg.day) or 10, tonumber(cfg.night) or 18
  if hour >= m and hour < d then return "morning" end
  if hour >= d and hour < n then return "day" end
  return "night"
end

-- How long a weather lasts
function Core.minutes(cfg)
  if cfg.minMinutes == nil and cfg.maxMinutes == nil and tonumber(cfg.hours) then
    local m = math.max(1, math.min(24, math.floor(tonumber(cfg.hours)))) * 60
    return m, m
  end
  local lo = math.max(1, math.min(1440, math.floor(tonumber(cfg.minMinutes) or Core.DEFAULTS.minMinutes)))
  local hi = math.max(lo, math.min(1440, math.floor(tonumber(cfg.maxMinutes) or Core.DEFAULTS.maxMinutes)))
  return lo, hi
end

-- The time slot a time falls in
local memo = {}
function Core.slot(cfg, t)
  local lo, hi = Core.minutes(cfg)
  local day = t.year * 10000 + t.month * 100 + t.day
  local now = t.hour * 60 + (t.min or 0)
  if memo.day == day and memo.lo == lo and memo.hi == hi and now >= memo.from and now < memo.to then
    return day, memo.slot
  end
  local at, i = 0, 0
  while true do
    local len = lo
    if hi > lo then len = lo + Core.hash(day .. "|wait|" .. i) % (hi - lo + 1) end
    if now < at + len then
      memo.day, memo.lo, memo.hi, memo.from, memo.to, memo.slot = day, lo, hi, at, at + len, i
      return day, i
    end
    at, i = at + len, i + 1
  end
end

Core.SEASONS = { "spring", "summer", "autumn", "winter" }

-- The odds a group uses at an hour
function Core.oddsAt(cfg, group, hour, season)
  local period = Core.period(cfg, hour)
  local list, own
  if season then
    local mine = group[season]
    if type(mine) == "table" and next(mine) then list, own = mine, true end
  end
  if not list then
    list = group[period]
    if not (type(list) == "table" and next(list)) then list = group.odds or {} end
    if season and type(cfg.seasonNudge) == "function" then list = cfg.seasonNudge(list, season, period) end
  end
  if period == "night" and (tonumber(list.drought) or 0) > 0 then
    local copy = {}
    for k, v in pairs(list) do copy[k] = v end
    copy.drought = 0
    list = copy
  end
  return list, period, own
end

-- A group's weather at a time
function Core.pick(cfg, group, t, season)
  local odds, period, own = Core.oddsAt(cfg, group, t.hour, season)
  local function done(key)
    if season and not own and type(cfg.seasonAfter) == "function" then
      key = cfg.seasonAfter(key, season, period, t) or key
    end
    local kind = Core.BY_KEY[key]
    return key, kind and kind.id or nil
  end
  local total = 0
  for _, kind in ipairs(Core.KINDS) do total = total + math.max(0, math.floor(tonumber(odds[kind.key]) or 0)) end
  if total <= 0 then return "clear", nil end
  local day, slot = Core.slot(cfg, t)
  local roll = Core.hash(day .. "|" .. slot .. "|" .. tostring(group.name)) % total
  for _, kind in ipairs(Core.KINDS) do
    local weight = math.max(0, math.floor(tonumber(odds[kind.key]) or 0))
    if roll < weight then return done(kind.key) end
    roll = roll - weight
  end
  return done("clear")
end

return Core
