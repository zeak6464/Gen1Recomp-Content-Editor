-- Dynamic weather for Gen 3 projects (GAME PATCHES > Real Time Clock > Dynamic weather)

local Core = require("Gen3WeatherCore")

local M = {}

M.Core = Core
M.EVERYWHERE = "Everywhere"

-- Message for FireRed / LeafGreen players without the weather art
M.NOTICE = {
  "Dynamic weather is off in this\ngame.",
  "It needs RUBY, SAPPHIRE or\nEMERALD imported to run.",
  "Show this message next time?",
}

local function own(project)
  project.gen3Weather = project.gen3Weather or {}
  return project.gen3Weather
end

local function clock() return require("Gen3DayNight") end

local function copyOdds(odds)
  local out = {}
  for _, kind in ipairs(Core.KINDS) do
    local w = math.floor(tonumber((odds or {})[kind.key]) or 0)
    if w > 0 then out[kind.key] = w end
  end
  return out
end
M.copyOdds = copyOdds

-- Is dynamic weather on?
function M.enabled(project)
  return clock().enabled(project) and ((project or {}).gen3Weather or {}).enabled == true
end

-- Is the setting on in the project?
function M.wanted(project)
  return ((project or {}).gen3Weather or {}).enabled == true
end

-- Turn dynamic weather on or off
function M.setEnabled(project, on)
  if on and not clock().enabled(project) then return false end
  if M.wanted(project) == (on == true) then return false end
  local d = own(project)
  d.enabled = on == true or nil
  if on and not (d.groups and next(d.groups)) then
    d.groups = { [M.EVERYWHERE] = { all = true, odds = copyOdds(Core.DEFAULTS.odds) } }
  end
  if not next(d) then project.gen3Weather = nil end
  return true
end

-- How long a weather lasts
function M.minutes(project)
  return Core.minutes((project or {}).gen3Weather or {})
end

function M.setMinutes(project, lo, hi)
  lo = math.max(1, math.min(1440, math.floor(tonumber(lo) or Core.DEFAULTS.minMinutes)))
  hi = math.max(lo, math.min(1440, math.floor(tonumber(hi) or Core.DEFAULTS.maxMinutes)))
  local a, b = M.minutes(project)
  if a == lo and b == hi then return false end
  local d = own(project)
  d.hours = nil -- the first version's fixed wait
  d.minMinutes = lo ~= Core.DEFAULTS.minMinutes and lo or nil
  d.maxMinutes = hi ~= Core.DEFAULTS.maxMinutes and hi or nil
  return true
end

-- Test settings (GFX > Day & night, under the test hour) ------------------------
M.TESTS = { force = true, noImport = true, askAgain = true }

function M.test(project, key)
  return ((((project or {}).gen3Weather or {}).test) or {})[key]
end

function M.setTest(project, key, value)
  if not M.TESTS[key] then return false end
  if key == "force" then
    if value ~= nil and not Core.BY_KEY[value] then return false end
  else
    value = value == true or nil
  end
  if M.test(project, key) == value then return false end
  local d = own(project)
  d.test = d.test or {}
  d.test[key] = value
  if not next(d.test) then d.test = nil end
  return true
end

-- Is any test setting on?
function M.testing(project)
  local t = ((project or {}).gen3Weather or {}).test
  return type(t) == "table" and next(t) ~= nil
end

-- The groups, sorted by name
function M.groups(project)
  local out = {}
  for name, g in pairs((((project or {}).gen3Weather or {}).groups) or {}) do
    local maps = {}
    for i, id in ipairs(g.maps or {}) do maps[i] = id end
    table.sort(maps, function(a, b) return tostring(a) < tostring(b) end)
    local row = { name = name, all = g.all == true or nil, maps = maps, odds = copyOdds(g.odds) }
    for _, period in ipairs(Core.PERIODS) do
      if type(g[period]) == "table" and next(g[period]) then row[period] = copyOdds(g[period]) end
    end
    for _, season in ipairs(Core.SEASONS) do
      if type(g[season]) == "table" and next(g[season]) then row[season] = copyOdds(g[season]) end
    end
    out[#out + 1] = row
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- What the game needs, or nil when dynamic weather is off
function M.compile(project)
  if not M.enabled(project) then return nil end
  local s = clock().settings(project)
  local d = project.gen3Weather
  return {
    minMinutes = (M.minutes(project)), maxMinutes = select(2, M.minutes(project)),
    morning = tonumber(s.morning), day = tonumber(s.day), night = tonumber(s.night),
    testHour = tonumber(s.testHour),
    groups = M.groups(project),
    season = require("Gen3Season").compile(project), -- nil with seasons off
    notice = d.notice ~= false,
    noticeText = M.NOTICE,
    test = M.testing(project) and { force = d.test.force, noImport = d.test.noImport, askAgain = d.test.askAgain } or nil,
  }
end

function M.validate(project)
  local d = (project or {}).gen3Weather
  if d == nil then return end
  assert(type(d) == "table", "Dynamic weather settings must be a table")
  assert(d.hours == nil or (type(d.hours) == "number" and d.hours >= 1 and d.hours <= 24 and d.hours % 1 == 0),
    "Dynamic weather: hours between changes must be 1 to 24")
  for _, k in ipairs({ "minMinutes", "maxMinutes" }) do
    assert(d[k] == nil or (type(d[k]) == "number" and d[k] >= 1 and d[k] <= 1440 and d[k] % 1 == 0),
      "Dynamic weather: minutes between changes must be 1 to 1440")
  end
  if d.test ~= nil then
    assert(type(d.test) == "table", "Dynamic weather: bad test settings")
    assert(d.test.force == nil or Core.BY_KEY[d.test.force], "Dynamic weather: unknown test weather " .. tostring(d.test.force))
  end
  local seen, everywhere = {}, 0
  for name, g in pairs(d.groups or {}) do
    assert(type(name) == "string" and name ~= "" and type(g) == "table", "Dynamic weather: bad group " .. tostring(name))
    if g.all then everywhere = everywhere + 1 end
    for _, id in ipairs(g.maps or {}) do
      assert(not seen[id], ("Dynamic weather: map %s is in two groups (%s and %s)"):format(tostring(id), tostring(seen[id]), name))
      seen[id] = name
    end
    for _, key in ipairs({ "odds", "morning", "day", "night", "spring", "summer", "autumn", "winter" }) do
      for kind, w in pairs(g[key] or {}) do
        assert(Core.BY_KEY[kind], ("Dynamic weather: group %s has an unknown weather %s"):format(name, tostring(kind)))
        assert(type(w) == "number" and w >= 0, ("Dynamic weather: bad odds for %s in group %s"):format(kind, name))
      end
    end
  end
  assert(everywhere <= 1, "Dynamic weather: only one group can cover every outdoor map")
end

-- The weather a group has at a time, for the editor's preview
function M.preview(project, groupName, t, season)
  local s = clock().settings(project)
  local Season = require("Gen3Season")
  local se = Season.compile(project)
  for _, g in ipairs(M.groups(project)) do
    if g.name == groupName then
      local lo, hi = M.minutes(project)
      local cfg = { minMinutes = lo, maxMinutes = hi, morning = s.morning, day = s.day, night = s.night }
      if se then
        season = season or Season.Core.season(se, t)
        if se.weather then
          cfg.seasonNudge = function(odds, k, p) return Season.Core.weatherOdds(odds, k, se.snow, p) end
          if se.heat then cfg.seasonAfter = function(key, k, p, at) return Season.Core.heatwave(key, k, p, at) end end
        end
      else
        season = nil
      end
      return Core.pick(cfg, g, t, season)
    end
  end
end

-- The game side, added to the mod when dynamic weather is on
function M.emit(project, encode, out)
  M.validate(project)
  local data = M.compile(project)
  if data then out[#out + 1] = require("Gen3WeatherRuntime")(data, encode) end
end

return M
