-- Seasons for Gen 3 projects (GFX > Day & night > SEASONS)

local Core = require("Gen3SeasonCore")

local M = {}

M.Core = Core

local function clock() return require("Gen3DayNight") end

-- Drop settings that no longer exist from a saved project
M.GONE = { "off", "warm", "reach", "ocean", "sand", "v" }
function M.upgrade(project)
  local d = (project or {}).gen3Season
  if not d then return false end
  local any = false
  for _, k in ipairs(M.GONE) do
    if d[k] ~= nil then d[k] = nil; any = true end
  end
  -- A project that chose a hemisphere keeps real seasons
  if d.hemisphere ~= nil and d.mode == nil then d.mode = "months"; any = true end
  if any and not next(d) then project.gen3Season = nil end
  return any
end

local function own(project)
  project.gen3Season = project.gen3Season or {}
  return project.gen3Season
end

local function tidy(project)
  local d = project.gen3Season
  if d and not next(d) then project.gen3Season = nil end
end

-- Are seasons on?
function M.enabled(project)
  return clock().enabled(project) and ((project or {}).gen3Season or {}).enabled == true
end

-- Is the setting on in the project?
function M.wanted(project)
  return ((project or {}).gen3Season or {}).enabled == true
end

function M.setEnabled(project, on)
  if on and not clock().enabled(project) then return false end
  if M.wanted(project) == (on == true) then return false end
  local d = own(project)
  d.enabled = on == true or nil
  tidy(project)
  return true
end

-- The settings, defaults filled in
function M.settings(project)
  local d = (project or {}).gen3Season or {}
  local out = {}
  for k, v in pairs(Core.DEFAULTS) do out[k] = v end
  if Core.MODES[d.mode] then out.mode = d.mode end
  if d.hemisphere == "south" then out.hemisphere = "south" end
  if tonumber(d.days) then out.days = math.max(1, math.min(365, math.floor(tonumber(d.days)))) end
  for _, k in ipairs({ "weather", "snow", "heat", "recolour", "footprints" }) do
    if d[k] == false then out[k] = false end
  end
  out.test = Core.IS[d.test] and d.test or nil
  return out
end

-- Change one setting
function M.set(project, key, value)
  local before = M.settings(project)[key]
  if key == "mode" then
    if not Core.MODES[value] then return false end
  elseif key == "hemisphere" then
    if value ~= "north" and value ~= "south" then return false end
  elseif key == "days" then
    value = math.max(1, math.min(365, math.floor(tonumber(value) or Core.DEFAULTS.days)))
  elseif key == "weather" or key == "snow" or key == "heat" or key == "recolour" or key == "footprints" then
    value = value == true
  elseif key == "test" then
    if value ~= nil and not Core.IS[value] then return false end
  else
    return false
  end
  if before == value then return false end
  local d = own(project)
  if key == "test" then d.test = value
  elseif value == Core.DEFAULTS[key] then d[key] = nil
  else d[key] = value end
  tidy(project)
  return true
end

-- Is the test season on?
function M.testing(project)
  return M.settings(project).test ~= nil and M.enabled(project)
end

-- The season now, and whether it is the test season
function M.now(project, t)
  local s = M.settings(project)
  if s.test then return s.test, true end
  return Core.season(s, t or os.date("*t")), false
end

-- What the game needs, or nil when seasons are off
function M.compile(project)
  if not M.enabled(project) then return nil end
  local s = M.settings(project)
  return { mode = s.mode, hemisphere = s.hemisphere, days = s.days, weather = s.weather,
    snow = s.snow, heat = s.heat, recolour = s.recolour, footprints = s.footprints, test = s.test }
end

function M.validate(project)
  local d = (project or {}).gen3Season
  if d == nil then return end
  assert(type(d) == "table", "Season settings must be a table")
  assert(d.mode == nil or Core.MODES[d.mode], "Seasons: unknown mode " .. tostring(d.mode))
  assert(d.hemisphere == nil or d.hemisphere == "north" or d.hemisphere == "south",
    "Seasons: hemisphere must be north or south")
  assert(d.days == nil or (type(d.days) == "number" and d.days >= 1 and d.days <= 365 and d.days % 1 == 0),
    "Seasons: days per season must be 1 to 365")
  assert(d.test == nil or Core.IS[d.test], "Seasons: unknown test season " .. tostring(d.test))
  for _, k in ipairs({ "weather", "snow", "heat", "recolour", "footprints" }) do
    assert(d[k] == nil or d[k] == false, "Seasons: bad setting " .. k)
  end
end

-- When the seasons change, as a sentence
function M.describe(project)
  local s = M.settings(project)
  if s.mode == "monthly" then
    return "A new season every month, as in Black and White: January spring, February summer, March autumn, April winter, May spring again."
  elseif s.mode == "days" then
    return ("A new season every %d day%s, all year round."):format(s.days, s.days == 1 and "" or "s")
  end
  if s.hemisphere == "south" then
    return "Real seasons, southern half of the world: summer Dec-Feb, autumn Mar-May, winter Jun-Aug, spring Sep-Nov."
  end
  return "Real seasons, northern half of the world: winter Dec-Feb, spring Mar-May, summer Jun-Aug, autumn Sep-Nov."
end

return M
