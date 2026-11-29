-- Day and night: the rules shared by the editor and the game

local Core = {}

Core.PERIODS = { "morning", "day", "night" }

Core.DEFAULTS = {
  morning = 4, day = 10, night = 18, -- Crystal's hours
  blend = 30, -- minutes to fade into the next part
  morningTint = "ffe8d0", -- warm, slightly soft
  nightTint = "7080c8", -- dark and blue
}

-- Map types that change with the time
Core.OUTDOOR = { [1] = true, [2] = true, [3] = true, [6] = true }

-- "rrggbb" to three 0..1 numbers, or nil
function Core.hex(text)
  local r, g, b = tostring(text or ""):lower():match("^#?(%x%x)(%x%x)(%x%x)$")
  if not r then return nil end
  return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

-- Late-afternoon light held at night under the story's harsh sun
Core.HELD_SUN_TINT = "ffd6a8"

local function tintOf(s, period, held)
  if period == "day" then return 1, 1, 1 end
  if held and period == "night" then return Core.hex(Core.HELD_SUN_TINT) end
  local r, g, b = Core.hex(s[period .. "Tint"])
  if not r then r, g, b = Core.hex(Core.DEFAULTS[period .. "Tint"]) end
  return r, g, b
end

local function minutesOf(s, period) return (tonumber(s[period]) or Core.DEFAULTS[period]) * 60 end

-- Which part of the day it is at hour:minute
function Core.period(s, hour, minute)
  local now = (hour % 24) * 60 + (minute or 0)
  local m, d, n = minutesOf(s, "morning"), minutesOf(s, "day"), minutesOf(s, "night")
  if now >= m and now < d then return "morning", now - m end
  if now >= d and now < n then return "day", now - d end
  return "night", (now - n) % 1440
end

-- The tint at hour:minute
function Core.tintAt(s, hour, minute, held)
  local period, since = Core.period(s, hour, minute)
  local r, g, b = tintOf(s, period, held)
  local blend = math.max(0, tonumber(s.blend) or Core.DEFAULTS.blend)
  if blend > 0 and since < blend then
    local previous = period == "morning" and "night" or period == "day" and "morning" or "day"
    local pr, pg, pb = tintOf(s, previous, held)
    local t = since / blend
    r, g, b = pr + (r - pr) * t, pg + (g - pg) * t, pb + (b - pb) * t
  end
  return r, g, b, period
end

-- How much of harsh sun's glare shows at hour:minute
function Core.sunGlare(s, hour, minute)
  local period, since = Core.period(s, hour, minute)
  local blend = math.max(0, tonumber(s.blend) or Core.DEFAULTS.blend)
  if period == "night" then
    if blend > 0 and since < blend then return 1 - since / blend end
    return 0
  elseif period == "morning" and blend > 0 and since < blend then
    return since / blend
  end
  return 1
end

-- One colour under a tint
function Core.grade(r, g, b, tr, tg, tb)
  local function one(v, t)
    local c = math.floor(v * 31 / 255 + 0.5)
    c = math.floor(c * t + 0.5)
    return math.floor(c * 255 / 31 + 0.5)
  end
  return one(r, tr), one(g, tg), one(b, tb)
end

-- A BGR555 colour as three 5-bit numbers
function Core.bgr5(v)
  v = (tonumber(v) or 0) % 32768
  return v % 32, math.floor(v / 32) % 32, math.floor(v / 1024) % 32
end

Core.MAX_LIT = 96

-- The editor's preview shader
Core.SHADER = [[
extern vec3 tint;
extern vec3 lit[96];
extern float litCount;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec4 p = Texel(tex, tc);
  vec3 q = floor(p.rgb * 31.0 + 0.5);
  for (int i = 0; i < 96; i++) {
    if (float(i) >= litCount) break;
    vec3 d = abs(q - lit[i]);
    if (d.r + d.g + d.b < 0.5) return p * color;
  }
  return vec4(floor(q * tint + 0.5) / 31.0, p.a) * color;
}
]]

-- The game's shader: tint, lit colours, seasons, weather
Core.GAME_SHADER = [[
extern vec3 tint;
extern Image litTex;
extern Image keyTex;
extern Image maskTex;
extern Image seasonTex;
extern float useKey;
extern float useMask;
extern float useSeason;
extern float useSnow;
extern float weatherGain;
extern Image floorMask;
extern vec2 floorSize;
extern float floorScale;
extern vec2 camPos;
// a colour under snow
vec3 snowOver(vec3 c, float k) {
  return mix(c, vec3(0.93, 0.96, 1.0), k);
}
bool onFloor(vec2 w) {
  if (floorSize.x < 0.5) return false;
  vec2 cell = floor(w / floorScale);
  if (cell.x < 0.0 || cell.y < 0.0 || cell.x >= floorSize.x || cell.y >= floorSize.y) return false;
  return Texel(floorMask, (cell + 0.5) / floorSize).r > 0.5;
}
// put the weather's change back on a season colour
vec3 reapply(vec3 s, vec3 b, vec3 w) {
  vec3 dark = s * w / max(b, vec3(1.0));
  vec3 light = s + (w - b) * (31.0 - s) / max(31.0 - b, vec3(1.0));
  return floor(mix(dark, light, step(b, w)) + 0.5);
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec4 p = Texel(tex, tc);
  vec3 q = floor(p.rgb * 31.0 + 0.5);
  vec3 k = q;
  if (useKey > 0.5) k = floor(Texel(keyTex, tc).rgb * 31.0 + 0.5);
  // is this pixel a person?
  vec4 mk = Texel(maskTex, tc);
  bool person = useMask > 0.5 && mk.a > 0.0 && all(lessThan(abs(floor(mk.rgb * 31.0 + 0.5) - k), vec3(0.5)));
  // the weather's change, softened
  if (useKey > 0.5 && weatherGain < 0.999) q = floor(k + (q - k) * weatherGain + 0.5);
  // the season's colour
  if (useSeason > 0.5 && !person) {
    vec4 sv = Texel(seasonTex, vec2((k.r + k.g * 32.0 + 0.5) / 1024.0, (k.b + 0.5) / 32.0));
    vec3 s = k;
    bool changed = false;
    if (useSnow > 0.5) {
      if (sv.a > 0.5) { s = floor(snowOver(sv.rgb, (sv.a - 0.5) * 2.0) * 31.0 + 0.5); changed = true; }
      else if (sv.a > 0.1 && onFloor(camPos + sc)) { s = floor(sv.rgb * 31.0 + 0.5); changed = true; } // dusted ground
    } else if (sv.a > 0.5) { s = floor(sv.rgb * 31.0 + 0.5); changed = true; }
    if (changed) q = reapply(s, k, q);
  }
  float on = Texel(litTex, vec2((k.r + k.g * 32.0 + 0.5) / 1024.0, (k.b + 0.5) / 32.0)).r;
  if (person) on = 0.0;
  if (on > 0.5) return vec4(q / 31.0, p.a) * color;
  return vec4(floor(q * tint + 0.5) / 31.0, p.a) * color;
}
]]

return Core
