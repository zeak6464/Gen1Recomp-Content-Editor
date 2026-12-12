-- Serialize editor_project.lua and emit a loadable mod main.lua.

local Generation = require("Generation")

local ModWriter = {}

local function isArray(t)
  if type(t) ~= "table" then return false end
  local n = 0
  for k in pairs(t) do
    if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then return false end
    if k > n then n = k end
  end
  -- LuaJIT # is unreliable on holes (e.g. {[2]=x} may report #=2).
  if n ~= #t then return false end
  for i = 1, n do
    if t[i] == nil then return false end
  end
  return true
end

-- Keep strings on one line: writeValue re-indents multi-line array items.
local function escapeStr(s)
  return (string.format("%q", tostring(s)):gsub("\\\n", "\\n"))
end

-- MK301: mods must not reference the player's ROM-derived cache.
local function isRomCachePath(p)
  return type(p) == "string" and (
    p:sub(1, #"assets/generated/") == "assets/generated/"
    or p:sub(1, #"data/generated/") == "data/generated/")
end

local function deepCopy(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local out = {}
  seen[v] = out
  for k, val in pairs(v) do
    out[deepCopy(k, seen)] = deepCopy(val, seen)
  end
  return out
end

-- Drop ROM-cache path strings in place (and icon tables that lost their image).
local function scrubRomCachePaths(t, seen)
  if type(t) ~= "table" then return t end
  seen = seen or {}
  if seen[t] then return t end
  seen[t] = true
  for k, v in pairs(t) do
    if isRomCachePath(v) then
      t[k] = nil
    elseif type(v) == "table" then
      scrubRomCachePaths(v, seen)
      if k == "icon" and v.image == nil and v.file == nil then
        local hasOther = false
        for ik in pairs(v) do
          if ik ~= "frames" and ik ~= "trueColor" then
            hasOther = true
            break
          end
        end
        if not hasOther then t[k] = nil end
      end
    end
  end
  return t
end

local function pruneEmpty(t)
  if type(t) ~= "table" then return t end
  for k, v in pairs(t) do
    if type(v) == "table" then
      pruneEmpty(v)
      if next(v) == nil then t[k] = nil end
    end
  end
  return t
end

local LUA_KEYWORDS_FLAT = {
  ["and"]=true, ["break"]=true, ["do"]=true, ["else"]=true, ["elseif"]=true, ["end"]=true,
  ["false"]=true, ["for"]=true, ["function"]=true, ["goto"]=true, ["if"]=true, ["in"]=true,
  ["local"]=true, ["nil"]=true, ["not"]=true, ["or"]=true, ["repeat"]=true, ["return"]=true,
  ["then"]=true, ["true"]=true, ["until"]=true, ["while"]=true,
}
local function writeValue(v, indent, lines)
  indent = indent or 0
  local pad = string.rep("  ", indent)
  local t = type(v)
  if t == "nil" then
    lines[#lines + 1] = "nil"
  elseif t == "boolean" then
    lines[#lines + 1] = v and "true" or "false"
  elseif t == "number" then
    lines[#lines + 1] = tostring(v)
  elseif t == "string" then
    lines[#lines + 1] = escapeStr(v)
  elseif t == "table" then
    if isArray(v) then
      if #v == 0 then
        lines[#lines + 1] = "{}"
        return
      end
      -- compact numeric arrays (blocks) on one line when short enough
      local numeric = true
      for i = 1, #v do
        if type(v[i]) ~= "number" then numeric = false; break end
      end
      if numeric and #v <= 40 then
        local parts = {}
        for i = 1, #v do parts[i] = tostring(v[i]) end
        lines[#lines + 1] = "{ " .. table.concat(parts, ", ") .. " }"
        return
      end
      lines[#lines + 1] = "{"
      for i = 1, #v do
        local chunk = {}
        writeValue(v[i], indent + 1, chunk)
        local inner = table.concat(chunk, "\n")
        if inner:find("\n") then
          lines[#lines + 1] = string.rep("  ", indent + 1) .. inner:gsub("\n", "\n" .. string.rep("  ", indent + 1)) .. ","
        else
          lines[#lines + 1] = string.rep("  ", indent + 1) .. inner .. ","
        end
      end
      lines[#lines + 1] = pad .. "}"
    else
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = k end
      table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
      -- a small record of plain values (a map cell: source + tile) goes on one
      -- line; a region of large maps is otherwise mostly indentation
      if #keys <= 4 then
        local flat, parts = true, {}
        for _, k in ipairs(keys) do
          local val = v[k]
          local tv = type(val)
          if type(k) ~= "string" or not k:match("^[%a_][%w_]*$")
              or LUA_KEYWORDS_FLAT[k]
              or not (tv == "number" or tv == "boolean" or tv == "string") then
            flat = false; break
          end
          parts[#parts + 1] = k .. " = " .. (tv == "string" and escapeStr(val) or tostring(val))
        end
        if flat and #parts > 0 then
          lines[#lines + 1] = "{ " .. table.concat(parts, ", ") .. " }"
          return
        end
      end
      lines[#lines + 1] = "{"
      for _, k in ipairs(keys) do
        local key
        if type(k) == "number" then
          key = "[" .. tostring(k) .. "]"
        elseif type(k) == "string" and k:match("^[%a_][%w_]*$") then
          key = k
        else
          key = "[" .. escapeStr(tostring(k)) .. "]"
        end
        local chunk = {}
        writeValue(v[k], indent + 1, chunk)
        local inner = table.concat(chunk, "\n")
        if inner:find("\n") then
          lines[#lines + 1] = string.rep("  ", indent + 1) .. key .. " = " .. inner .. ","
        else
          lines[#lines + 1] = string.rep("  ", indent + 1) .. key .. " = " .. inner .. ","
        end
      end
      lines[#lines + 1] = pad .. "}"
    end
  else
    lines[#lines + 1] = "nil -- unsupported " .. t
  end
end

function ModWriter.encodeLua(v)
  local lines = {}
  writeValue(v, 0, lines)
  return table.concat(lines, "\n")
end

local PROJECT_SPLIT_BAGS = {
  layeredMaps = true,
  -- one function per map: LuaJIT allows 65536 constants per function and every
  -- cell is one, so a region of large maps overflows a single function
  gen3Layered = true,
  maps = true,
  tilesets = true,
  mapTileSources = true,
  mapTileSourceArchive = true,
  mapWarpNodes = true,
}

local function fieldName(prefix, key)
  if type(key) == "string" and key:match("^[%a_][%w_]*$") then
    return prefix .. "." .. key
  end
  if type(key) == "number" then
    return prefix .. "[" .. tostring(key) .. "]"
  end
  return prefix .. "[" .. escapeStr(tostring(key)) .. "]"
end

local function appendReturnFn(lines, assign, value, pad)
  pad = pad or "  "
  local chunk = {}
  writeValue(value, 0, chunk)
  lines[#lines + 1] = pad .. assign .. " = (function() return "
  lines[#lines + 1] = table.concat(chunk, "\n")
  lines[#lines + 1] = pad .. "end)()"
end

-- LuaJIT allows 65536 constants per function, and a table written as one
-- constructor costs about one per table plus one per string key of a nested
-- table. Blocks (gen3Blocks, gen3BlockRuntime) grow past that on big region
-- projects: the save then can't be opened again. A value heavier than
-- SPLIT_WEIGHT is built in pieces instead -- heavy children in their own
-- function (recursively), the rest in chunk functions of at most
-- SPLIT_WEIGHT each. Lighter values are written exactly as before.
local SPLIT_WEIGHT = 30000

local function weight(v)
  if type(v) == "string" then return 1 end
  if type(v) ~= "table" then return 0 end
  local n = 1
  for k, x in pairs(v) do
    if type(k) == "string" then n = n + 1 end
    if type(x) == "table" or type(x) == "string" then n = n + weight(x) end
  end
  return n
end

local function splitField(prefix, key)
  if type(key) == "string" and key:match("^[%a_][%w_]*$") and not LUA_KEYWORDS_FLAT[key] then
    return prefix .. "." .. key
  end
  if type(key) == "number" then
    return prefix .. "[" .. tostring(key) .. "]"
  end
  return prefix .. "[" .. escapeStr(tostring(key)) .. "]"
end

local function appendSplitFn(lines, assign, value, pad, w)
  w = w or weight(value)
  if type(value) ~= "table" or w <= SPLIT_WEIGHT then
    return appendReturnFn(lines, assign, value, pad)
  end
  local keys = {}
  for k in pairs(value) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  lines[#lines + 1] = pad .. assign .. " = (function()"
  lines[#lines + 1] = pad .. "  local t = {}"
  local chunk, cw = {}, 0
  local function flush()
    if #chunk == 0 then return end
    lines[#lines + 1] = pad .. "  t = (function(t)"
    for _, k in ipairs(chunk) do
      local sub = {}
      writeValue(value[k], 0, sub)
      lines[#lines + 1] = pad .. "    " .. splitField("t", k) .. " = " .. table.concat(sub, "\n")
    end
    lines[#lines + 1] = pad .. "    return t"
    lines[#lines + 1] = pad .. "  end)(t)"
    chunk, cw = {}, 0
  end
  for _, k in ipairs(keys) do
    local kw = weight(value[k]) + 1
    if kw > SPLIT_WEIGHT then
      flush()
      appendSplitFn(lines, splitField("t", k), value[k], pad .. "  ", kw - 1)
    else
      if cw + kw > SPLIT_WEIGHT then flush() end
      chunk[#chunk + 1] = k
      cw = cw + kw
    end
  end
  flush()
  lines[#lines + 1] = pad .. "  return t"
  lines[#lines + 1] = pad .. "end)()"
end

function ModWriter.serializeProject(project)
  -- Never persist ROM-cache paths into editor_project.lua (MK301).
  local scrubbed = scrubRomCachePaths(deepCopy(project or {}))
  local keys = {}
  for k in pairs(scrubbed) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  -- LuaJIT allows 65536 constants per function. One giant return { ... }
  -- overflows on large Map Builder projects; each bag/entry is its own chunk.
  local lines = {
    "-- Auto-generated by the Gen1Recomp content editor.  Edit in the editor",
    "-- and save again to regenerate this file. Manual edits are overwritten.",
    "return (function()",
    "  local p = {}",
  }
  for _, k in ipairs(keys) do
    if type(k) == "string" or type(k) == "number" then
      local v = scrubbed[k]
      local assign = fieldName("p", k)
      if PROJECT_SPLIT_BAGS[k] and type(v) == "table" then
        lines[#lines + 1] = "  " .. assign .. " = (function()"
        lines[#lines + 1] = "    local t = {}"
        local sub = {}
        for sk in pairs(v) do sub[#sub + 1] = sk end
        table.sort(sub, function(a, b) return tostring(a) < tostring(b) end)
        for _, sk in ipairs(sub) do
          appendSplitFn(lines, fieldName("t", sk), v[sk], "    ")
        end
        lines[#lines + 1] = "    return t"
        lines[#lines + 1] = "  end)()"
      else
        appendSplitFn(lines, assign, v, "  ")
      end
    end
  end
  lines[#lines + 1] = "  return p"
  lines[#lines + 1] = "end)()"
  lines[#lines + 1] = ""
  return table.concat(lines, "\n")
end

-- Rewrite a one-table editor_project.lua that LuaJIT cannot compile
-- (more than 65536 constants in the main chunk).
function ModWriter.rewriteOversizeProject(src)
  if type(src) ~= "string" or src == "" then
    return nil, "empty project file"
  end
  if src:find("return %(function%(%)", 1, false) then
    return src
  end
  local function skipSpace(s, i)
    local n = #s
    while i <= n do
      local c = s:byte(i)
      if c == 32 or c == 9 or c == 13 or c == 10 then
        i = i + 1
      elseif c == 45 and s:byte(i + 1) == 45 then
        while i <= n and s:byte(i) ~= 10 do i = i + 1 end
      else
        break
      end
    end
    return i
  end
  local function skipString(s, i)
    i = i + 1
    local n = #s
    while i <= n do
      local c = s:byte(i)
      if c == 92 then
        i = i + 2
      elseif c == 34 then
        return i + 1
      else
        i = i + 1
      end
    end
    return i
  end
  local function skipValue(s, i)
    i = skipSpace(s, i)
    local c = s:byte(i)
    if not c then return i end
    if c == 123 then
      local depth = 1
      i = i + 1
      local n = #s
      while i <= n and depth > 0 do
        local b = s:byte(i)
        if b == 34 then
          i = skipString(s, i)
        elseif b == 45 and s:byte(i + 1) == 45 then
          while i <= n and s:byte(i) ~= 10 do i = i + 1 end
        elseif b == 123 then
          depth = depth + 1
          i = i + 1
        elseif b == 125 then
          depth = depth - 1
          i = i + 1
        else
          i = i + 1
        end
      end
      return i
    end
    if c == 34 then return skipString(s, i) end
    local n = #s
    while i <= n do
      local b = s:byte(i)
      if b == 44 or b == 125 or b == 10 or b == 13 or b == 32 or b == 9 then
        break
      end
      i = i + 1
    end
    return i
  end
  local function parseEntries(s, openIdx)
    local i = skipSpace(s, openIdx + 1)
    local entries = {}
    local n = #s
    while i <= n do
      i = skipSpace(s, i)
      if i > n or s:byte(i) == 125 then break end
      local key
      if s:byte(i) == 91 then
        local ks = i + 1
        i = skipValue(s, ks)
        key = s:sub(ks, i - 1):match("^%s*(.-)%s*$")
        i = skipSpace(s, i)
        if s:byte(i) == 93 then i = i + 1 end
        if key:match("^[%a_][%w_]*$") then
          -- keep
        elseif key:match("^\"") then
          key = key:sub(2, -2)
        end
      else
        local j = i
        while j <= n do
          local b = s:byte(j)
          if (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
              or (b >= 48 and b <= 57) or b == 95 then
            j = j + 1
          else
            break
          end
        end
        key = s:sub(i, j - 1)
        i = j
      end
      i = skipSpace(s, i)
      if s:byte(i) ~= 61 then
        return nil, "expected '=' after " .. tostring(key)
      end
      i = skipSpace(s, i + 1)
      local v0 = i
      i = skipValue(s, i)
      if not key or key == "" then
        return nil, "missing table key"
      end
      entries[#entries + 1] = { key = key, from = v0, to = i - 1 }
      i = skipSpace(s, i)
      if s:byte(i) == 44 then i = i + 1 end
    end
    return entries
  end
  local ret = src:find("return", 1, true)
  if not ret then return nil, "no return table" end
  local open = src:find("{", ret, true)
  if not open then return nil, "no return table" end
  local top, topErr = parseEntries(src, open)
  if not top then return nil, topErr end
  local out = {
    "-- Auto-generated by the Gen1Recomp content editor.  Edit in the editor",
    "-- and save again to regenerate this file. Manual edits are overwritten.",
    "return (function()",
    "  local p = {}",
  }
  for _, e in ipairs(top) do
    local body = src:sub(e.from, e.to)
    local assign = fieldName("p", e.key)
    if PROJECT_SPLIT_BAGS[e.key] and body:sub(1, 1) == "{" then
      local kids, kidErr = parseEntries(body, 1)
      if not kids then return nil, kidErr end
      out[#out + 1] = "  " .. assign .. " = (function()"
      out[#out + 1] = "    local t = {}"
      for _, kid in ipairs(kids) do
        out[#out + 1] = "    " .. fieldName("t", kid.key)
          .. " = (function() return " .. body:sub(kid.from, kid.to)
          .. " end)()"
      end
      out[#out + 1] = "    return t"
      out[#out + 1] = "  end)()"
    else
      out[#out + 1] = "  " .. assign .. " = (function() return "
        .. body .. " end)()"
    end
  end
  out[#out + 1] = "  return p"
  out[#out + 1] = "end)()"
  out[#out + 1] = ""
  return table.concat(out, "\n")
end

local function emitTableLiteral(v, indent)
  local lines = {}
  writeValue(v, indent or 1, lines)
  return table.concat(lines, "\n")
end

-- LuaJIT allows 65536 constants per function. A packed 8x8 atlas is
-- row 1 = sixteen zeros, then sequential tile ids 1, 2, 3, …
local function packedAtlasRowCount(blocks)
  if type(blocks) ~= "table" or #blocks < 2 then return nil end
  local first = blocks[1]
  if type(first) ~= "table" or #first ~= 16 then return nil end
  for i = 1, 16 do
    if first[i] ~= 0 then return nil end
  end
  local n = 1
  for i = 2, #blocks do
    local row = blocks[i]
    if type(row) ~= "table" or #row ~= 16 then return nil end
    for j = 1, 16 do
      if row[j] ~= n then return nil end
      n = n + 1
    end
  end
  return #blocks
end

-- Locals inside the tileset IIFE. A nested `(function() ... end)()` here
-- is parsed as a new call after the previous statement (ambiguous syntax).
local function emitPackedAtlasBlocks(rows)
  return string.format([[    local _blocks = {}
    _blocks[1] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    local n = 1
    for i = 2, %d do
      local r = {}
      for j = 1, 16 do
        r[j] = n
        n = n + 1
      end
      _blocks[i] = r
    end]], rows)
end

-- Project id for the emit in progress. mapbuilder/ atlases are transform
-- output under save/mod-derived/<id>/, not files inside the mod folder.
local emitProjectId = ""

-- Turn relative asset strings into mod.path joins for runtime loading.
-- NOTE: Lua patterns have no "|"; match assets/ and tilesets/ separately.
local function rewriteModPaths(lit)
  local function rewrite(rel)
    -- Vanilla ROM cache paths stay game-root relative.
    if rel:sub(1, #"assets/generated/") == "assets/generated/" then
      return '"' .. rel .. '"'
    end
    -- Layered atlases: AssetTransform writes save/mod-derived/<id>/mapbuilder/.
    if rel:sub(1, 11) == "mapbuilder/" and emitProjectId ~= "" then
      return '"save/mod-derived/' .. emitProjectId .. '/' .. rel .. '"'
    end
    return 'mod.path .. "/' .. rel .. '"'
  end
  -- Some records hold "mods/<editor folder>/assets/...". That only resolves
  -- when the mod is installed under the same folder name; ship it relative.
  lit = lit:gsub('"mods/[^/"]+/(assets/[^"]+)"', '"%1"')
  lit = lit:gsub('"mods/[^/"]+/(tilesets/[^"]+)"', '"%1"')
  -- Rewrite nested path arrays too (for example animatedTiles.images).
  lit = lit:gsub('"(assets/[^"]+)"', rewrite)
  lit = lit:gsub('"(tilesets/[^"]+)"', rewrite)
  lit = lit:gsub('"(mapbuilder/[^"]+)"', rewrite)
  -- Editor preview stores the derived path; keep it pointing at the cache.
  if emitProjectId ~= "" then
    lit = lit:gsub('"save/mod%-derived/[^"]-/(mapbuilder/[^"]+)"', function(rel)
      return '"save/mod-derived/' .. emitProjectId .. '/' .. rel .. '"'
    end)
  end
  return lit
end

local EDITOR_ONLY = {
  effectTemplate = true, healAmount = true, statusCures = true,
  ballRandMax = true, ballHpFactor = true, ballWobble = true,
  ballAutoCatch = true, ballMultiplier = true,
  vitaminStat = true, xStat = true,
  ppFull = true, ppAllMoves = true, encounters = true, superRod = true,
  source = true,
}

-- Editor preview writes atlases under save/mod-derived; ship the transform path.
local function shipModRelativePath(p)
  if type(p) ~= "string" then return p end
  local rel = p:match("^save/mod%-derived/[^/]+/(mapbuilder/.+)$")
  if rel then return rel end
  return p
end

local function stripEditorFields(rec)
  local out = {}
  for k, v in pairs(rec) do
    if type(k) == "string" and k:sub(1, 1) ~= "_" and not EDITOR_ONLY[k] then
      if isRomCachePath(v) then
        -- omit (MK301)
      elseif type(v) == "string" then
        local shipped = shipModRelativePath(v)
        if shipped ~= "" then out[k] = shipped end
      elseif v ~= "" then
        out[k] = v
      end
    end
  end
  scrubRomCachePaths(out)
  return out
end

local GROWTH_TO_GEN2 = {
  MEDIUM_FAST = "GROWTH_MEDIUM_FAST", MEDIUM_SLOW = "GROWTH_MEDIUM_SLOW",
  FAST = "GROWTH_FAST", SLOW = "GROWTH_SLOW",
  SLIGHTLY_FAST = "GROWTH_SLIGHTLY_FAST", SLIGHTLY_SLOW = "GROWTH_SLIGHTLY_SLOW",
}
local GROWTH_RATE_IDS = {
  GROWTH_MEDIUM_FAST = 0, GROWTH_SLIGHTLY_FAST = 1, GROWTH_SLIGHTLY_SLOW = 2,
  GROWTH_MEDIUM_SLOW = 3, GROWTH_FAST = 4, GROWTH_SLOW = 5,
}
local EVO_METHOD_TO_GEN2 = {
  LEVEL = "EVOLVE_LEVEL", ITEM = "EVOLVE_ITEM", TRADE = "EVOLVE_TRADE",
  HAPPINESS = "EVOLVE_HAPPINESS", HAPPINESS_DAY = "EVOLVE_HAPPINESS",
  HAPPINESS_NITE = "EVOLVE_HAPPINESS", STAT = "EVOLVE_STAT",
}

local function formHasArt(form)
  if type(form) ~= "table" then return false end
  if type(form.spriteFront) == "string" and form.spriteFront ~= "" then return true end
  if type(form.spriteBack) == "string" and form.spriteBack ~= "" then return true end
  local anim = form.anim
  return type(anim) == "table" and type(anim.sheet) == "string" and anim.sheet ~= ""
end

local function projectNeedsFormSpriteHook(project)
  for pid, mon in pairs(project.pokemon or {}) do
    if type(mon) == "table" then
      if type(mon.forms) == "table" and next(mon.forms) ~= nil then
        return true
      end
      if type(mon.letters) == "table" then
        if pid ~= "UNOWN" and next(mon.letters) ~= nil then return true end
        for k in pairs(mon.letters) do
          if type(k) ~= "string" or #k ~= 1 or not k:find("^[A-Z]$") then
            return true
          end
        end
      end
    end
  end
  return false
end

local function slotHasForm(slot)
  return type(slot) == "table" and type(slot.form) == "string" and slot.form ~= ""
end

local function walkSlotsForForm(slots, found)
  if found[1] or type(slots) ~= "table" then return end
  if slots.MORN or slots.DAY or slots.NITE then
    walkSlotsForForm(slots.MORN, found)
    walkSlotsForForm(slots.DAY, found)
    walkSlotsForForm(slots.NITE, found)
    return
  end
  for _, slot in ipairs(slots) do
    if slotHasForm(slot) then found[1] = true; return end
    walkSlotsForForm(slot.day, found)
    walkSlotsForForm(slot.nite, found)
  end
end

local function projectHasEncounterForms(project)
  local found = { false }
  for _, map in pairs((project and project.maps) or {}) do
    if type(map) == "table" then
      local enc = map.encounters
      if type(enc) == "table" then
        for _, band in pairs(enc) do
          if type(band) == "table" then walkSlotsForForm(band.slots, found) end
        end
      end
      walkSlotsForForm(map.superRod, found)
      for _, obj in ipairs(map.objects or {}) do
        if slotHasForm(obj) then found[1] = true end
      end
    end
  end
  for _, group in pairs((project and project.fishGroups) or {}) do
    if type(group) == "table" then
      walkSlotsForForm(group.old, found)
      walkSlotsForForm(group.good, found)
      walkSlotsForForm(group.super, found)
    end
  end
  for _, set in pairs((project and project.treeSets) or {}) do
    if type(set) == "table" then
      walkSlotsForForm(set.common, found)
      walkSlotsForForm(set.rare, found)
    end
  end
  local fishing = project and project.fishing
  if type(fishing) == "table" then
    if fishing.OLD_ROD and slotHasForm(fishing.OLD_ROD.always) then
      found[1] = true
    end
    walkSlotsForForm(fishing.GOOD_ROD and fishing.GOOD_ROD.pool, found)
  end
  return found[1]
end

-- Remap editor Gen1 keys to Gen2 schema shapes when authoring Gold.
local function shapePokemonForEmit(rec, gen2)
  if type(rec) ~= "table" then return rec end
  if gen2 then
    local bs = rec.baseStats
    if type(bs) == "table" then
      if bs.special ~= nil then
        if bs.specialAttack == nil then bs.specialAttack = bs.special end
        if bs.specialDefense == nil then bs.specialDefense = bs.special end
        bs.special = nil
      end
    end
    if rec.learnset and not rec.levelMoves then
      rec.levelMoves = rec.learnset
    end
    rec.learnset = nil
    rec.level1Moves = nil
    if rec.frontSize and not rec.picSize then
      rec.picSize = rec.frontSize
    end
    rec.frontSize = nil
    if type(rec.growthRate) == "string" then
      if rec.growthRate:sub(1, 7) ~= "GROWTH_" then
        rec.growthRate = GROWTH_TO_GEN2[rec.growthRate]
          or ("GROWTH_" .. rec.growthRate)
      end
      if rec.growthRateId == nil then
        rec.growthRateId = GROWTH_RATE_IDS[rec.growthRate]
      end
    end
    for _, evo in ipairs(rec.evolutions or {}) do
      if type(evo) == "table" then
        if evo.species and not evo.into then
          evo.into = evo.species
        end
        evo.species = nil
        if type(evo.method) == "string" and evo.method:sub(1, 7) ~= "EVOLVE_" then
          local prev = evo.method
          evo.method = EVO_METHOD_TO_GEN2[prev] or evo.method
          if prev == "HAPPINESS_DAY" then evo.time = evo.time or "MORNDAY" end
          if prev == "HAPPINESS_NITE" then evo.time = evo.time or "NITE" end
          if prev == "HAPPINESS" then evo.time = evo.time or "ANYTIME" end
        end
      end
    end
    -- Dex / Gen1 icon live elsewhere on Gold.
    rec.dexEntry = nil
    rec.icon = nil
    rec.palette = nil
    -- ROM species byte is 0–255 (253 is EGG). Extra species omit index.
    if type(rec.index) == "number" and (rec.index < 0 or rec.index > 255) then
      rec.index = nil
    end
  end
  -- Unown A–Z cloned from the ROM cache become empty shells after path
  -- scrub. Drop those so Save does not emit letters.B = {} and hide vanilla art.
  local letters = rec.letters
  if type(letters) == "table" then
    for id, form in pairs(letters) do
      if type(id) == "string" and #id == 1
          and id:find("^[A-Z]$") and not formHasArt(form) then
        letters[id] = nil
      end
    end
    if next(letters) == nil then rec.letters = nil end
  end
  return rec
end

local POCKET_IDS = { ITEM = 1, KEY_ITEM = 2, BALL = 3, TM_HM = 4 }

-- Gold items use canToss / teaches / pocket — not Gen1 tossable / machine / effect.
local function shapeItemForEmit(rec, gen2)
  if not gen2 or type(rec) ~= "table" then return rec end
  if rec.canToss == nil and rec.tossable ~= nil then
    rec.canToss = rec.tossable and true or false
  end
  if rec.keyItem then
    rec.canToss = false
    rec.pocket = rec.pocket or "KEY_ITEM"
  end
  if type(rec.machine) == "table" then
    if rec.teaches == nil and type(rec.machine.move) == "string" then
      rec.teaches = rec.machine.move
    end
    if rec.tmNumber == nil and type(rec.machine.number) == "number" then
      rec.tmNumber = rec.machine.number
    end
    if rec.tmLabel == nil and type(rec.machine.kind) == "string"
        and type(rec.machine.number) == "number" then
      rec.tmLabel = string.format("%s%02d", rec.machine.kind, rec.machine.number)
    end
    if rec.pocket == nil and rec.teaches then rec.pocket = "TM_HM" end
  end
  if rec.pocket and POCKET_IDS[rec.pocket] then
    rec.pocketId = POCKET_IDS[rec.pocket]
  end
  rec.tossable = nil
  rec.keyItem = nil
  rec.machine = nil
  rec.effect = nil
  rec.ball = nil
  rec.needsTarget = nil
  -- Gen1 editor stand-ins; Gold pack never draws per-item icons.
  rec.icon = nil
  rec.palette = nil
  rec.trueColor = nil
  return rec
end

-- Gold moves: percent ↔ raw bytes, drop Gen1-only flags / anim tables.
local function shapeMoveForEmit(rec, gen2)
  if not gen2 or type(rec) ~= "table" then return rec end
  local acc = tonumber(rec.accuracy)
  if acc ~= nil then
    rec.accuracyRaw = math.floor(math.max(0, math.min(100, acc)) * 255 / 100 + 0.5)
  end
  local ech = tonumber(rec.effectChance)
  if ech ~= nil then
    rec.effectChanceRaw = math.floor(math.max(0, math.min(100, ech)) * 255 / 100 + 0.5)
  end
  rec.category = nil
  rec.priority = nil
  rec.highCrit = nil
  rec.fixedDamage = nil
  rec.chargeText = nil
  rec.semiInvulnerable = nil
  rec.multiHit = nil
  rec.counterable = nil
  rec.anim = nil
  return rec
end

local function shapeGen2PartyMon(mon, trainerType)
  if type(mon) ~= "table" then return nil end
  local out = {
    level = mon.level or 5,
    species = mon.species or "PIDGEY",
  }
  if type(mon.item) == "string" and mon.item ~= "" then
    out.item = mon.item
  end
  if type(mon.moves) == "table" then
    local moves = {}
    for i = 1, math.min(4, #mon.moves) do
      local id = mon.moves[i]
      if type(id) == "string" and id ~= "" then
        moves[#moves + 1] = id
      end
    end
    if #moves > 0 then out.moves = moves end
  end
  if type(mon.dvs) == "table" then
    local dvs, any = {}, false
    for _, k in ipairs({ "attack", "defense", "speed", "special", "hp" }) do
      local n = tonumber(mon.dvs[k])
      if n ~= nil then
        dvs[k] = math.max(0, math.min(15, math.floor(n)))
        any = true
      end
    end
    if any then out.dvs = dvs end
  end
  if type(mon.statExp) == "table" then
    local se, any = {}, false
    for _, k in ipairs({ "hp", "attack", "defense", "speed", "special" }) do
      local n = tonumber(mon.statExp[k])
      if n ~= nil then
        se[k] = math.max(0, math.min(65535, math.floor(n)))
        any = true
      end
    end
    if any then out.statExp = se end
  end
  return out
end

local function inferGen2TrainerType(party)
  local hasItem, hasMoves = false, false
  for _, mon in ipairs(party or {}) do
    if type(mon) == "table" then
      if type(mon.item) == "string" and mon.item ~= "" then hasItem = true end
      if type(mon.moves) == "table" and #mon.moves > 0 then hasMoves = true end
    end
  end
  if hasItem and hasMoves then return "TRAINERTYPE_ITEM_MOVES" end
  if hasItem then return "TRAINERTYPE_ITEM" end
  if hasMoves then return "TRAINERTYPE_MOVES" end
  return "TRAINERTYPE_NORMAL"
end

local function shapeTrainerForEmit(rec, gen2)
  if not gen2 or type(rec) ~= "table" then return rec end
  local parties = rec.parties
  rec.parties = nil
  rec.battleTheme = nil
  rec.aiClass = nil
  rec.basePic = nil
  -- Gold pics live in gen2MenuGfx.battleHud.trainerPics, not trainers schema.
  rec.pic = nil
  rec.paletteSource = nil
  rec.trueColor = nil
  if type(rec.trainers) == "table" and #rec.trainers > 0 then
    for _, named in ipairs(rec.trainers) do
      if type(named) == "table" and type(named.party) == "table" then
        local party = {}
        for mi, mon in ipairs(named.party) do
          party[mi] = shapeGen2PartyMon(mon, named.trainerType)
        end
        named.party = party
        named.trainerType = inferGen2TrainerType(party)
      end
    end
    return rec
  end
  -- Promote Gen1 parties into named trainers for Gold.
  if type(parties) == "table" and #parties > 0 then
    local trainers = {}
    for i, party in ipairs(parties) do
      local mons = {}
      for mi, mon in ipairs(party or {}) do
        mons[mi] = shapeGen2PartyMon(mon, "TRAINERTYPE_NORMAL")
      end
      trainers[i] = {
        name = rec.name or ("TRAINER" .. i),
        trainerType = inferGen2TrainerType(mons),
        party = mons,
      }
    end
    rec.trainers = trainers
  end
  return rec
end

-- Only brand-new ids should register.  Missing/_isNew=false → patch.
-- (Old logic defaulted to register, which fails on vanilla ids under api 2
-- and silently drops the whole mod — including accuracy tweaks.)
local function emitVerb(raw)
  return (raw and raw._isNew == true) and "register" or "patch"
end

-- Engine comment in Schemas.lua: mod maps use index >= 1000.
-- Owning a custom map that was already in Data (after compile / mods:load)
-- stamps _isNew=false, which would MK103-patch a non-vanilla id.
local function isCustomMapRecord(raw)
  if type(raw) ~= "table" then return false end
  if raw._isNew == true then return true end
  return type(raw.index) == "number" and raw.index >= 1000
end

local function catalogVerb(raw, id, vanillaSet)
  if raw and (raw._isNew == true or raw._layeredGenerated) then
    return "register"
  end
  if isCustomMapRecord(raw) then return "register" end
  if type(vanillaSet) == "table" then
    return vanillaSet[id] and "patch" or "register"
  end
  return emitVerb(raw)
end

local function shapeMapForEmit(rec, gen2, verb)
  if type(rec) ~= "table" then return rec end
  rec.blockdata = nil
  if gen2 and verb == "register" then
    if rec.bgEvents == nil then rec.bgEvents = {} end
    if rec.generation == nil then rec.generation = 2 end
    if rec.group == nil then rec.group = 0 end
    if rec.map == nil then rec.map = 0 end
    if rec.music == nil then rec.music = 0 end
    if rec.fishGroup == nil then rec.fishGroup = "FISHGROUP_NONE" end
    if rec.phoneService == nil then rec.phoneService = true end
  end
  return rec
end

local function valuesEqual(a, b)
  if a == b then return true end
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return false end
  local na, nb = 0, 0
  for k, v in pairs(a) do
    na = na + 1
    if not valuesEqual(v, b[k]) then return false end
  end
  for _ in pairs(b) do nb = nb + 1 end
  return na == nb
end

-- Patch payload: only fields that differ from the vanilla/base record.
-- Falls back to the full stripped record when no base is available.
local function diffAgainstBase(base, rec)
  if type(base) ~= "table" then return rec end
  local out = {}
  local any = false
  for k, v in pairs(rec) do
    if k ~= "id" and not valuesEqual(v, base[k]) then
      out[k] = v
      any = true
    end
  end
  if not any then return nil end
  return out
end

local function effectIdFor(item)
  return (item.id or "ITEM") .. "_EFFECT"
end

-- Gold statuses use lowercase names on mon.status (burn/sleep/…), not BRN/SLP.
local GEN2_STATUS_FROM_GEN1 = {
  BRN = "burn", FRZ = "freeze", PAR = "paralyze", PSN = "poison",
  SLP = "sleep", TOX = "toxic", CONFUSE = "confuse",
  burn = "burn", freeze = "freeze", paralyze = "paralyze", poison = "poison",
  sleep = "sleep", toxic = "toxic", confuse = "confuse",
}

-- Authorable move_effects templates -> register()/override() with generated body.
-- Gen1 templates emit a run(ctx) for the Red battle pipeline.
-- Gold templates emit { kind, status } records Battle.moveEffectRecordFor reads.
local function emitMoveEffectRegister(eff, gen2)
  if type(eff) ~= "table" then return nil end
  local eid = eff.id
  if type(eid) ~= "string" or eid == "" then return nil end
  local tmpl = eff.template or (gen2 and "status_secondary" or "status_side")
  local qeid = string.format("%q", eid)
  local verb = (eff._isNew == false) and "override" or "register"

  if gen2 then
    if tmpl == "status_primary" or tmpl == "status_secondary"
        or tmpl == "status_side" then
      local kind = (tmpl == "status_primary") and "primary" or "secondary"
      local raw = tostring(eff.status or "burn")
      local status = GEN2_STATUS_FROM_GEN1[raw] or GEN2_STATUS_FROM_GEN1[raw:upper()]
        or raw:lower()
      return string.format([[
  mod.content.move_effects:%s(%s, {
    kind = %q,
    status = %q,
  })]], verb, qeid, kind, status)
    end
    if tmpl == "empty" then
      return string.format([[
  mod.content.move_effects:%s(%s, {
    kind = "full",
  })]], verb, qeid)
    end
    -- Other Gen1 templates are not valid on Gold; skip rather than emit broken run().
    return nil
  end

  local chance = tonumber(eff.chance) or 26
  local status = tostring(eff.status or "BRN")
  local stat = tostring(eff.stat or "attack")
  local delta = tonumber(eff.delta) or 1
  local acc = eff.accuracyChecked ~= false

  if tmpl == "empty" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "full",
  })]], qeid)
  end

  if tmpl == "status_side" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "secondary",
    run = function(ctx)
      local battle, target, move = ctx.battle, ctx.target, ctx.move
      local StatusRegistry = require("src.battle.StatusRegistry")
      local romText = require("src.core.RomText")
      local function displayName(b)
        return b.isPlayer and b.name or ("Enemy " .. b.name)
      end
      if move and move.type == "FIRE" and target.mon.status == "FRZ" then
        target.mon.status = nil
        return { romText(battle.data, "_FireDefrostedText",
          "Fire defrosted\n%%s!", displayName(target)) }
      end
      if battle.rng(0, 255) >= %d then return {} end
      return StatusRegistry.inflict(battle, target, %q, {
        moveType = move and move.type, secondary = true,
        source = move and move.id,
      })
    end,
  })]], qeid, chance, status)
  end

  if tmpl == "flinch_side" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "secondary",
    run = function(ctx)
      local battle, target = ctx.battle, ctx.target
      if target.substituteHP then return {} end
      if battle.rng(0, 255) < %d then target.flinched = true end
      return {}
    end,
  })]], qeid, chance)
  end

  if tmpl == "confuse_side" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "secondary",
    run = function(ctx)
      local battle, target = ctx.battle, ctx.target
      local romText = require("src.core.RomText")
      local function displayName(b)
        return b.isPlayer and b.name or ("Enemy " .. b.name)
      end
      if target.confusedTurns then return {} end
      if battle.rng(0, 255) >= %d then return {} end
      target.confusedTurns = battle.rng(2, 5)
      return { romText(battle.data, "_BecameConfusedText",
        "%%s\nbecame confused!", displayName(target)) }
    end,
  })]], qeid, chance)
  end

  if tmpl == "status_primary" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "primary",
    accuracyChecked = %s,
    run = function(ctx)
      local battle, target, move = ctx.battle, ctx.target, ctx.move
      local StatusRegistry = require("src.battle.StatusRegistry")
      local romText = require("src.core.RomText")
      if target.mon.status then
        return { romText(battle.data, "_ButItFailedText", "But, it failed!") }
      end
      local msgs = StatusRegistry.inflict(battle, target, %q, {
        toxic = move and move.id == "TOXIC",
        moveType = move and move.type,
        source = move and move.id,
      })
      if not msgs or #msgs == 0 then
        return { romText(battle.data, "_ButItFailedText", "But, it failed!") }
      end
      return msgs
    end,
  })]], qeid, acc and "true" or "false", status)
  end

  if tmpl == "stat_up" or tmpl == "stat_down" then
    local sign = (tmpl == "stat_down") and -1 or 1
    local fromEnemy = tmpl == "stat_down"
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "primary",
    accuracyChecked = %s,
    run = function(ctx)
      local MoveEffects = require("src.battle.MoveEffects")
      local who = %s and ctx.target or ctx.user
      return MoveEffects.changeStage(ctx.battle, who, %q, %d, %s)
    end,
  })]], qeid,
      (tmpl == "stat_down" and acc) and "true" or "false",
      fromEnemy and "true" or "false",
      stat, sign * delta, fromEnemy and "true" or "false")
  end

  if tmpl == "stat_down_side" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "secondary",
    run = function(ctx)
      local battle, target = ctx.battle, ctx.target
      local MoveEffects = require("src.battle.MoveEffects")
      if target.substituteHP then return {} end
      if battle.rng(0, 255) >= %d then return {} end
      return MoveEffects.changeStage(battle, target, %q, -%d, false)
    end,
  })]], qeid, chance, stat, delta)
  end

  if tmpl == "recoil" then
    local div = tonumber(eff.recoilDiv) or 4
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "full",
    afterDamage = function(ctx)
      local romText = require("src.core.RomText")
      local function displayName(b)
        return b.isPlayer and b.name or ("Enemy " .. b.name)
      end
      local recoil = math.max(1, math.floor(ctx.rawDamage / %d))
      ctx.say(romText(ctx.battle.data, "_HitWithRecoilText",
        "%%s's\nhit with recoil!", displayName(ctx.user)))
      ctx.battle:applyDamage(ctx.user, recoil)
    end,
  })]], qeid, div)
  end

  if tmpl == "drain" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "full",
    afterDamage = function(ctx)
      local romText = require("src.core.RomText")
      local function displayName(b)
        return b.isPlayer and b.name or ("Enemy " .. b.name)
      end
      ctx.drain()
      ctx.say(romText(ctx.battle.data, "_SuckedHealthText",
        "Sucked health from\n%%s!", displayName(ctx.target)))
    end,
  })]], qeid)
  end

  if tmpl == "ohko" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "full",
    gate = function(ctx)
      local TypeChart = require("src.battle.TypeChart")
      local TurnOrder = require("src.battle.TurnOrder")
      local romText = require("src.core.RomText")
      local function displayName(b)
        return b.isPlayer and b.name or ("Enemy " .. b.name)
      end
      if TypeChart.effectiveness(ctx.move.type, ctx.target.curTypes) == 0 then
        return false, romText(ctx.battle.data, "_DoesntAffectMonText",
          "It doesn't affect\n%%s!", displayName(ctx.target))
      end
      if TurnOrder.effectiveSpeed(ctx.user) < TurnOrder.effectiveSpeed(ctx.target) then
        return false, "But, it failed!"
      end
      return true
    end,
    chooseDamage = function()
      return 65535, { crit = false, typeMult = 10, ohko = true }
    end,
  })]], qeid)
  end

  if tmpl == "multi_hit" then
    local dist = eff.multiHit
    local lit
    if type(dist) == "table" then
      lit = emitTableLiteral(dist, 1)
    else
      lit = tostring(tonumber(dist) or 2)
    end
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "full",
    hitCount = function(ctx)
      local dist = ctx.move.multiHit or %s
      if type(dist) == "number" then return dist end
      return dist[ctx.rng(0, #dist - 1) + 1]
    end,
  })]], qeid, lit)
  end

  if tmpl == "fixed_damage" then
    local dmg = tonumber(eff.fixedDamage) or 40
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "full",
    chooseDamage = function(ctx)
      return %d, { crit = false, typeMult = 10 }
    end,
  })]], qeid, dmg)
  end

  if tmpl == "charge" then
    local inv = eff.semiInvulnerable and true or false
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "full",
    charge = { invulnerable = %s, anim = %q },
  })]], qeid, inv and "true" or "false",
      tostring(eff.chargeAnim or "TELEPORT"))
  end

  if tmpl == "confuse_primary" then
    return string.format([[
  mod.content.move_effects:register(%s, {
    kind = "primary",
    accuracyChecked = %s,
    run = function(ctx)
      local battle, target = ctx.battle, ctx.target
      local romText = require("src.core.RomText")
      local function displayName(b)
        return b.isPlayer and b.name or ("Enemy " .. b.name)
      end
      if target.confusedTurns then
        return { romText(battle.data, "_ButItFailedText", "But, it failed!") }
      end
      target.confusedTurns = battle.rng(2, 5)
      return { romText(battle.data, "_BecameConfusedText",
        "%%s\nbecame confused!", displayName(target)) }
    end,
  })]], qeid, acc and "true" or "false")
  end

  return nil
end

local function emitEffectRegister(item)
  local tmpl = item.effectTemplate or "key"
  local eid = item.effect or effectIdFor(item)
  local qeid = string.format("%q", eid)
  local lines = {}

  if tmpl == "heal" then
    local amt = tonumber(item.healAmount) or 20
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = true,
    use = function(data, save, itemId, target)
      if not target then return "failed", { "No target." } end
      if (target.hp or 0) <= 0 then return "failed", { "It won't have any effect." } end
      local max = target.stats and target.stats.hp or target.hp
      if target.hp >= max then return "failed", { "It won't have any effect." } end
      target.hp = math.min(max, target.hp + %d)
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. " recovered HP." }
    end,
  })]], qeid, amt)

  elseif tmpl == "max_heal" then
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = true,
    use = function(data, save, itemId, target)
      if not target or (target.hp or 0) <= 0 then return "failed", { "It won't have any effect." } end
      local max = target.stats and target.stats.hp or target.hp
      if target.hp >= max then return "failed", { "It won't have any effect." } end
      target.hp = max
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. " recovered HP." }
    end,
  })]], qeid)

  elseif tmpl == "full_restore" then
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = true,
    use = function(data, save, itemId, target)
      if not target or (target.hp or 0) <= 0 then return "failed", { "It won't have any effect." } end
      local max = target.stats and target.stats.hp or target.hp
      local changed = target.hp < max or target.status ~= nil
      if not changed then return "failed", { "It won't have any effect." } end
      target.hp = max
      target.status = nil
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. " recovered HP." }
    end,
  })]], qeid)

  elseif tmpl == "status" then
    local cures = item.statusCures or { "PSN", "BRN", "FRZ", "SLP", "PAR" }
    local set = {}
    for _, s in ipairs(cures) do set[#set + 1] = string.format("[%q] = true", s) end
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = true,
    use = function(data, save, itemId, target)
      if not target or not target.status then return "failed", { "It won't have any effect." } end
      local cures = { %s }
      if not cures[target.status] then return "failed", { "It won't have any effect." } end
      target.status = nil
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. "'s status was cured." }
    end,
  })]], qeid, table.concat(set, ", "))

  elseif tmpl == "revive" or tmpl == "max_revive" then
    local full = tmpl == "max_revive"
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = true,
    use = function(data, save, itemId, target)
      if not target or (target.hp or 0) > 0 then return "failed", { "It won't have any effect." } end
      local max = target.stats and target.stats.hp or 1
      target.hp = %s
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. " was revived." }
    end,
  })]], qeid, full and "max" or "math.max(1, math.floor(max / 2))")

  elseif tmpl == "rare_candy" then
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = false,
    use = function(data, save, itemId, target)
      if not target then return "failed", { "No target." } end
      local lvl = target.level or 1
      if lvl >= 100 then return "failed", { "It won't have any effect." } end
      target.level = lvl + 1
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. " grew to level " .. target.level .. "!" }
    end,
  })]], qeid)

  elseif tmpl == "vitamin" then
    local stat = item.vitaminStat or "hp"
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = false,
    use = function(data, save, itemId, target)
      if not target then return "failed", { "No target." } end
      target.statExp = target.statExp or {}
      local key = %q
      local cur = target.statExp[key] or 0
      if cur >= 25600 then return "failed", { "It won't have any effect." } end
      target.statExp[key] = math.min(25600, cur + 2560)
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. "'s " .. key .. " rose." }
    end,
  })]], qeid, stat)

  elseif tmpl == "pp_restore" then
    local full = item.ppFull and true or false
    local all = item.ppAllMoves and true or false
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = true,
    use = function(data, save, itemId, target, battle, moveIndex)
      if not target or not target.moves then return "failed", { "It won't have any effect." } end
      local function restore(slot)
        if not slot then return false end
        local max = slot.ppMax or slot.pp or 0
        local cur = slot.pp or 0
        if cur >= max then return false end
        if %s then slot.pp = max else slot.pp = math.min(max, cur + 10) end
        return true
      end
      local changed = false
      if %s then
        for _, slot in ipairs(target.moves) do if restore(slot) then changed = true end end
      else
        changed = restore(target.moves[moveIndex or 1])
      end
      if not changed then return "failed", { "It won't have any effect." } end
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. "'s PP was restored." }
    end,
  })]], qeid, full and "true" or "false", all and "true" or "false")

  elseif tmpl == "pp_up" then
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = true, field = true, battle = false,
    use = function(data, save, itemId, target, battle, moveIndex)
      if not target or not target.moves then return "failed", { "It won't have any effect." } end
      local slot = target.moves[moveIndex or 1]
      if not slot then return "failed", { "It won't have any effect." } end
      local ups = slot.ppUps or 0
      if ups >= 3 then return "failed", { "It won't have any effect." } end
      slot.ppUps = ups + 1
      local base = slot.ppMax or slot.pp or 5
      slot.ppMax = math.floor(base * (1 + 0.2 * slot.ppUps) + 0.5)
      local name = target.nickname or (data.pokemon[target.species] and data.pokemon[target.species].name) or "?"
      return "consumed", { name .. "'s PP was raised." }
    end,
  })]], qeid)

  elseif tmpl == "x_item" then
    local stat = item.xStat or "attack"
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    needsTarget = false, field = false, battle = true,
    use = function(data, save, itemId, target, battle)
      if not battle or not battle.player then return "failed", { "It won't have any effect." } end
      battle.player.stages = battle.player.stages or {}
      local key = %q
      local cur = battle.player.stages[key] or 0
      if cur >= 6 then return "failed", { "It won't have any effect." } end
      battle.player.stages[key] = cur + 1
      return "consumed", { "Stat rose." }
    end,
  })]], qeid, stat)

  elseif tmpl == "flute" then
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    field = true, battle = true,
    use = function()
      return "kept", { "Played the POKé FLUTE." }
    end,
  })]], qeid)

  elseif tmpl == "ball" or tmpl == "machine" or tmpl == "stone" or tmpl == "custom" or tmpl == "none" then
    -- ball/machine/stone/custom/none: no generated use(), or custom binds an existing id
    return nil

  elseif tmpl == "key" then
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    field = true, battle = false,
    use = function(data, save, itemId)
      local def = data.items[itemId]
      local n = def and def.name or itemId
      return "kept", { "This is the " .. n .. "." }
    end,
  })]], qeid)

  else
    lines[#lines + 1] = string.format([[
  mod.content.item_effects:register(%s, {
    field = true,
    use = function()
      return "failed", { "It won't have any effect." }
    end,
  })]], qeid)
  end
  return table.concat(lines, "\n")
end

local function trainerSlotHasFieldOverrides(mon)
  if type(mon) ~= "table" then return false end
  if type(mon.moves) == "table" then
    for i = 1, math.min(4, #mon.moves) do
      if type(mon.moves[i]) == "string" and mon.moves[i] ~= "" then
        return true
      end
    end
  end
  if type(mon.dvs) == "table" then
    for _, k in ipairs({ "attack", "defense", "speed", "special", "hp" }) do
      if tonumber(mon.dvs[k]) ~= nil then return true end
    end
  end
  if type(mon.statExp) == "table" then
    for _, k in ipairs({ "hp", "attack", "defense", "speed", "special" }) do
      if tonumber(mon.statExp[k]) ~= nil then return true end
    end
  end
  return false
end

local function trainerSlotHasStatOverrides(mon)
  if type(mon) ~= "table" then return false end
  if type(mon.dvs) == "table" then
    for _, k in ipairs({ "attack", "defense", "speed", "special", "hp" }) do
      if tonumber(mon.dvs[k]) ~= nil then return true end
    end
  end
  if type(mon.statExp) == "table" then
    for _, k in ipairs({ "hp", "attack", "defense", "speed", "special" }) do
      if tonumber(mon.statExp[k]) ~= nil then return true end
    end
  end
  return false
end

local function eachTrainerPartySlot(project, fn)
  for _, rec in pairs((project and project.trainers) or {}) do
    if type(rec) == "table" then
      if type(rec.parties) == "table" then
        for _, party in ipairs(rec.parties) do
          if type(party) == "table" then
            for _, mon in ipairs(party) do
              if fn(mon) then return true end
            end
          end
        end
      end
      if type(rec.trainers) == "table" then
        for _, named in ipairs(rec.trainers) do
          local party = type(named) == "table" and named.party
          if type(party) == "table" then
            for _, mon in ipairs(party) do
              if fn(mon) then return true end
            end
          end
        end
      end
    end
  end
  return false
end

-- True when Save must ship mod Schemas.lua (party moves/dvs/statExp).
function ModWriter.trainerPartyHasOverrides(project)
  if eachTrainerPartySlot(project, trainerSlotHasFieldOverrides) then
    return true
  end
  for _, spec in pairs((project and project.specialEncounters) or {}) do
    if type(spec) == "table" and (spec.kind or "gift") == "battle" then
      if trainerSlotHasFieldOverrides(spec) then return true end
    end
  end
  return false
end

function ModWriter.trainerPartyHasStatOverrides(project)
  if eachTrainerPartySlot(project, trainerSlotHasStatOverrides) then
    return true
  end
  for _, spec in pairs((project and project.specialEncounters) or {}) do
    if type(spec) == "table" and (spec.kind or "gift") == "battle" then
      if trainerSlotHasStatOverrides(spec) then return true end
    end
  end
  return false
end

-- Vanilla maps.blocks is 0..255 (ROM byte). Layered true-color maps index
-- unique 16x16 cells, so allow any non-negative block id. Width/height are
-- also unbounded (the ROM header was a byte; mods are not).
function ModWriter.mapsNeedWideBlocks(project)
  for _, map in pairs((project and project.maps) or {}) do
    if type(map) == "table" then
      if (tonumber(map.width) or 0) > 255
          or (tonumber(map.height) or 0) > 255 then
        return true
      end
      local blocks = map.blocks
      if type(blocks) == "table" then
        for i = 1, #blocks do
          local n = blocks[i]
          if type(n) == "number" and (n > 255 or n < 0) then return true end
        end
      end
    end
  end
  return false
end

function ModWriter.mapBlockSchemasLua()
  return table.concat({
    "-- Generated by tools/content-editor. Loaded by main.lua before",
    "-- maps:register. Vanilla maps.blocks is 0..255 (ROM byte); layered",
    "-- maps index unique cells, so allow any non-negative block id.",
    "-- Width/height have no byte cap.",
    "local Schemas = require(\"src.mods.Schemas\")",
    "local f = Schemas.f",
    "local maps = Schemas.REGISTRIES and Schemas.REGISTRIES.maps",
    "if maps and maps.fields then",
    "  maps.fields.blocks = f.list(f.int(0))",
    "  maps.fields.borderBlock = f.opt(f.int(0))",
    "  maps.fields.width = f.int(1)",
    "  maps.fields.height = f.int(1)",
    "end",
    "",
  }, "\n")
end

function ModWriter.contentSchemasLua(project, gen2)
  local parts = {}
  if ModWriter.mapsNeedWideBlocks(project) then
    parts[#parts + 1] = ModWriter.mapBlockSchemasLua()
  end
  if ModWriter.trainerPartyHasOverrides(project) then
    parts[#parts + 1] = ModWriter.trainerPartySchemasLua()
  end
  if projectHasEncounterForms(project) then
    parts[#parts + 1] = ModWriter.encounterFormSchemasLua()
  end
  if #parts == 0 then return nil end
  return table.concat(parts, "\n")
end

local function emitLoadSchemas(out)
  out[#out + 1] = "  -- Schema extensions from Schemas.lua (wide map blocks / trainer parties)"
  out[#out + 1] = "  do (function()"
  out[#out + 1] = "    local body = mod:read(\"Schemas.lua\")"
  out[#out + 1] = "    if type(body) == \"string\" and body ~= \"\" then"
  out[#out + 1] = "      local loadstring = loadstring or load"
  out[#out + 1] = "      local chunk, err = loadstring(body, \"@Schemas.lua\")"
  out[#out + 1] = "      assert(chunk, err or \"Schemas.lua failed to load\")"
      out[#out + 1] = "      chunk()"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end)() end"
      out[#out + 1] = ""
      out[#out + 1] = "  do (function()"
      out[#out + 1] = "    local body = mod:read(\"gold_runtime.lua\")"
      out[#out + 1] = "    if type(body) == \"string\" and body ~= \"\" then"
      out[#out + 1] = "      local loadstring = loadstring or load"
      out[#out + 1] = "      local chunk, err = loadstring(body, \"@gold_runtime.lua\")"
      out[#out + 1] = "      assert(chunk, err or \"gold_runtime.lua failed to load\")"
      out[#out + 1] = "      chunk()(mod)"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end)() end"
      out[#out + 1] = ""
end
function ModWriter.trainerPartySchemasLua()
  return table.concat({
    "-- Generated by tools/content-editor. Loaded by main.lua before",
    "-- trainers:patch so stock Gen1Recomp accepts party moves/dvs/statExp.",
    "local Schemas = require(\"src.mods.Schemas\")",
    "local f = Schemas.f",
    "local tr = Schemas.REGISTRIES and Schemas.REGISTRIES.trainers",
    "if not tr then return end",
    "local slot = f.rec{",
    "  level = f.int(1),",
    "  species = f.id(\"pokemon\"),",
    "  item = f.opt(f.id(\"items\")),",
    "  moves = f.opt(f.list(f.id(\"moves\"))),",
    "  dvs = f.opt(f.rec{",
    "    attack = f.int(0, 15), defense = f.int(0, 15),",
    "    speed = f.int(0, 15), special = f.int(0, 15),",
    "    hp = f.opt(f.int(0, 15)),",
    "  }),",
    "  statExp = f.opt(f.rec{",
    "    hp = f.int(0), attack = f.int(0), defense = f.int(0),",
    "    speed = f.int(0), special = f.int(0),",
    "  }),",
    "}",
    "if tr.fields then",
    "  tr.fields.parties = f.list(f.list(slot))",
    "end",
    "if tr.gen2Fields then",
    "  tr.gen2Fields.trainers = f.list(f.rec{",
    "    id = f.opt(f.str), name = f.str, index = f.opt(f.int(0, 255)),",
    "    trainerType = f.opt(f.enum{",
    "      \"TRAINERTYPE_NORMAL\", \"TRAINERTYPE_MOVES\",",
    "      \"TRAINERTYPE_ITEM\", \"TRAINERTYPE_ITEM_MOVES\",",
    "    }),",
    "    party = f.list(slot),",
    "  })",
    "end",
    "",
  }, "\n")
end

function ModWriter.encounterFormSchemasLua()
  return table.concat({
    "-- Generated by tools/content-editor. Adds optional form on wild slots",
    "-- so grass/water/fish rows may name a species form without engine edits.",
    "local Schemas = require(\"src.mods.Schemas\")",
    "local f = Schemas.f",
    "local function addForm(t, seen)",
    "  if type(t) ~= \"table\" or seen[t] then return end",
    "  seen[t] = true",
    "  if t.kind == \"opt\" or t.kind == \"list\" then",
    "    addForm(t.inner, seen)",
    "  elseif t.kind == \"map\" then",
    "    addForm(t.value, seen)",
    "  elseif t.kind == \"union\" then",
    "    for _, alt in ipairs(t.alts or {}) do addForm(alt, seen) end",
    "  elseif t.kind == \"rec\" and t.fields then",
    "    if t.fields.level and t.fields.species then",
    "      t.fields.form = f.opt(f.str)",
    "    end",
    "    for _, sub in pairs(t.fields) do addForm(sub, seen) end",
    "  end",
    "end",
    "local enc = Schemas.REGISTRIES and Schemas.REGISTRIES.encounters",
    "if enc then",
    "  addForm({ kind = \"rec\", fields = enc.fields or {} }, {})",
    "  for _, t in pairs(enc.gen2Keys or {}) do addForm(t, {}) end",
    "end",
    "",
  }, "\n")
end

function ModWriter.bootItemMap(list)
  if type(list) ~= "table" then return nil end
  local map = {}
  for _, row in ipairs(list) do
    local id, n
    if type(row) == "table" then
      id = row.id or row.item
      n = tonumber(row.count or row.qty) or 1
    elseif type(row) == "string" then
      id, n = row, 1
    end
    if type(id) == "string" and id ~= "" then
      n = math.max(0, math.floor(n or 1))
      if n > 0 then
        map[id] = (map[id] or 0) + n
      end
    end
  end
  return map
end

function ModWriter.fieldBootWithoutItems(boot)
  local out = {}
  if type(boot) ~= "table" then return out end
  for k, v in pairs(boot) do
    if k ~= "startItems" and k ~= "startPcItems" then
      out[k] = v
    end
  end
  return out
end

-- Field.boot has no item-list schema keys; bag/PC go through save.new_game.
-- Gold also ignores field.boot spawn/money, so those ride the same hook.
function ModWriter.emitNewGameStart(out, project, gen2)
  local boot = project and project.boot
  local g3 = ({ emerald = true, ruby = true, sapphire = true, firered = true, leafgreen = true })[project and (project.game or project.version) or ""]
  if type(boot) == "table" and g3 then boot = require("Gen3Workbench").bootFor(project) end
  if type(boot) ~= "table" then return end

  local inv = ModWriter.bootItemMap(boot.startItems)
  local pc = ModWriter.bootItemMap(boot.startPcItems)
  local startMap = type(boot.startMap) == "string" and boot.startMap ~= ""
    and boot.startMap or nil
  local startX = tonumber(boot.startX) or 0
  local startY = tonumber(boot.startY) or 0
  local facing = type(boot.startFacing) == "string" and boot.startFacing ~= ""
    and boot.startFacing or "down"
  local money = tonumber(boot.startMoney)
  local heal = boot.lastHeal
  local healMap = type(heal) == "table" and type(heal.map) == "string"
    and heal.map ~= "" and heal.map or nil
  local healX = healMap and (tonumber(heal.x) or 0)
  local healY = healMap and (tonumber(heal.y) or 0)

  local spawnMap = healMap or startMap
  local spawnX = healMap and healX or startX
  local spawnY = healMap and healY or startY

  if gen2 and spawnMap then
    out[#out + 1] = "  -- Gold new-game / whiteout spawn (landmarks.spawns.SPAWN_HOME)"
    out[#out + 1] = "  do"
    out[#out + 1] = string.format(
      "    local _spawn = { map = %q, x = %d, y = %d }",
      spawnMap, spawnX, spawnY)
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
    out[#out + 1] = "      local data = ev and ev.data"
    out[#out + 1] = "      if type(data) ~= \"table\" then return end"
    out[#out + 1] = "      local lm = data.gen2Landmarks or data.landmarks"
    out[#out + 1] = "      if type(lm) ~= \"table\" then return end"
    out[#out + 1] = "      lm.spawns = lm.spawns or {}"
    out[#out + 1] = "      lm.spawns.SPAWN_HOME = _spawn"
    out[#out + 1] = "      if not lm.spawns.SPAWN_NEW_BARK then"
    out[#out + 1] = "        lm.spawns.SPAWN_NEW_BARK = _spawn"
    out[#out + 1] = "      end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  local playerName = type(boot.playerName) == "string" and boot.playerName ~= ""
    and boot.playerName or nil
  local rivalName = type(boot.rivalName) == "string" and boot.rivalName ~= ""
    and boot.rivalName or nil
  local needPos = gen2 and startMap
  local needMoney = gen2 and money ~= nil
  local needItems = inv ~= nil or pc ~= nil
  local needNames = gen2 and (playerName or rivalName)
  if not needPos and not needMoney and not needItems and not needNames then return end

  out[#out + 1] = "  -- New-game bag / PC / spawn / money"
  out[#out + 1] = "  do"
  if needPos then
    out[#out + 1] = string.format(
      "    local _pos = { map = %q, x = %d, y = %d, facing = %q }",
      startMap, startX, startY, facing)
  end
  if needMoney then
    out[#out + 1] = string.format("    local _money = %d", math.floor(money))
  end
  if playerName then
    out[#out + 1] = string.format("    local _pname = %q", playerName)
  end
  if rivalName then
    out[#out + 1] = string.format("    local _rname = %q", rivalName)
  end
  if inv ~= nil then
    out[#out + 1] = "    local _inv = " .. emitTableLiteral(inv, 2)
  end
  if pc ~= nil then
    out[#out + 1] = "    local _pc = " .. emitTableLiteral(pc, 2)
  end
  out[#out + 1] = "    mod.hooks:wrap(\"save.new_game\", function(next, save)"
  out[#out + 1] = "      save = next(save)"
  out[#out + 1] = "      if type(save) ~= \"table\" then return save end"
  if needPos then
    out[#out + 1] = "      save.position = {"
    out[#out + 1] = "        map = _pos.map, x = _pos.x, y = _pos.y, facing = _pos.facing,"
    out[#out + 1] = "      }"
    out[#out + 1] = "      if type(save.player) == \"table\" then"
    out[#out + 1] = "        save.player.map, save.player.x = _pos.map, _pos.x"
    out[#out + 1] = "        save.player.y, save.player.facing = _pos.y, _pos.facing"
    out[#out + 1] = "      end"
  end
  if needMoney then
    out[#out + 1] = "      save.money = _money"
    out[#out + 1] = "      if type(save.player) == \"table\" then save.player.money = _money end"
  end
  if playerName then
    out[#out + 1] = "      if type(save.player) == \"table\" then save.player.name = _pname end"
  end
  if rivalName then
    out[#out + 1] = "      if type(save.rival) == \"table\" then save.rival.name = _rname"
    out[#out + 1] = "      elseif type(save.player) == \"table\" then save.player.rival = _rname end"
  end
  if inv ~= nil then
    out[#out + 1] = "      local inv = {}"
    out[#out + 1] = "      for k, n in pairs(_inv) do inv[k] = n end"
    out[#out + 1] = "      save.inventory = inv"
  end
  if pc ~= nil then
    out[#out + 1] = "      local pc = {}"
    out[#out + 1] = "      for k, n in pairs(_pc) do pc[k] = n end"
    out[#out + 1] = "      save.pcItems = pc"
  end
  out[#out + 1] = "      return save"
  out[#out + 1] = "    end)"
  out[#out + 1] = "  end"
  out[#out + 1] = ""
end

local FITTED_SCREENS = {
  pack = { "src.ui.gen2.PackMenu" },
  pokedex = { "src.ui.gen2.PokedexMenu", "src.ui.PokedexMenu" },
  pokegear = { "src.ui.gen2.Pokegear" },
  naming = { "src.ui.gen2.NamingScreen", "src.ui.NamingScreen" },
  billsPc = { "src.ui.gen2.PcMenu" },
  stats = { "src.ui.gen2.SummaryMenu", "src.ui.SummaryMenu" },
  diploma = { "src.ui.gen2.Diploma", "src.ui.Diploma" },
  battleHud = { "src.ui.gen2.BattleState", "src.battle.BattleState" },
  overworldFx = {},
  emotionBubbles = {},
  emotes = {},
}

local function walkMenuGfx(t, prefix, fn)
  if type(t) ~= "table" then return end
  for k, v in pairs(t) do
    local key = prefix == "" and tostring(k) or (prefix .. "." .. tostring(k))
    if type(v) == "table" and v.path == nil and v.image == nil and v.sheet == nil then
      walkMenuGfx(v, key, fn)
    else
      fn(t, k, v, key)
    end
  end
end

function ModWriter.stripUnsafeMenuGfx(project, gfx)
  if type(gfx) ~= "table" then return gfx end
  local mismatch = type(project) == "table" and project.uiMismatch or {}
  walkMenuGfx(gfx, "", function(t, k, _, key)
    local parent = key:match("^(.*)%.path$") or key
    if mismatch[parent] or mismatch[key] then
      t[k] = nil
    end
  end)
  return gfx
end

function ModWriter.customLayout(project, bucket)
  local rec = type(project) == "table" and project[bucket]
  return type(rec) == "table" and tostring(rec.layout or "") == "custom"
end

function ModWriter.emitUiScripts(out, project)
  if type(out) ~= "table" or type(project) ~= "table" then return end
  local bag = project.uiScripts
  if type(bag) ~= "table" then return end
  local items = {}
  for id, rec in pairs(bag) do
    if type(rec) == "table"
        and type(rec.module) == "string" and rec.module ~= ""
        and type(rec.rel) == "string" and rec.rel ~= ""
        and not tostring(rec.rel):find("%.%.") then
      items[#items + 1] = {
        id = tostring(id),
        module = rec.module,
        rel = rec.rel:gsub("\\", "/"):gsub("^/+", ""),
      }
    end
  end
  if #items == 0 then return end
  table.sort(items, function(a, b)
    if a.module == b.module then return a.id < b.id end
    return a.module < b.module
  end)
  out[#out + 1] = "  -- Custom UI scripts (UI → Scripts)"
  out[#out + 1] = "  do"
  for _, rec in ipairs(items) do
    out[#out + 1] = string.format("    package.loaded[%q] = nil", rec.module)
    out[#out + 1] = string.format("    package.preload[%q] = function()", rec.module)
    out[#out + 1] = string.format(
      "      local chunk, err = loadfile(mod.path .. %q)", "/" .. rec.rel)
    out[#out + 1] = "      if not chunk then error(err) end"
    out[#out + 1] = "      return chunk()"
    out[#out + 1] = "    end"
  end
  out[#out + 1] = "  end"
  out[#out + 1] = ""
end

function ModWriter.emitUiTrueColor(out, project)
  local rels = {}
  for rel, on in pairs(type(project) == "table" and project.uiTrueColor or {}) do
    if on and type(rel) == "string" and rel:match("^assets/")
        and not rel:match("^assets/generated/") then
      rels[#rels + 1] = string.format("mod.path .. %q", "/" .. rel)
    end
  end
  if #rels == 0 then return end
  table.sort(rels)
  out[#out + 1] = "  -- True-color UI images (UI tab)"
  out[#out + 1] = "  do"
  out[#out + 1] = "    local uiTrueColor = package.loaded.UiTrueColorRuntime"
  out[#out + 1] = "    if not uiTrueColor then"
  out[#out + 1] = "      uiTrueColor = (function()\n"
    .. assert(love.filesystem.read("tools/content-editor/UiTrueColorRuntime.lua")) .. "\nend)()"
  out[#out + 1] = "      package.loaded.UiTrueColorRuntime = uiTrueColor"
  out[#out + 1] = "    end"
  out[#out + 1] = "    uiTrueColor.setPaths(mod.path, { " .. table.concat(rels, ", ") .. " })"
  out[#out + 1] = "    uiTrueColor.installRuntime()"
  out[#out + 1] = "  end"
  out[#out + 1] = ""
end

function ModWriter.emitCustomUi(out, project, gen2)
  if type(out) ~= "table" or type(project) ~= "table" then return end
  local titleCustom = ModWriter.customLayout(project, "title")
  local introCustom = ModWriter.customLayout(project, "intro")
  local tm = project.townMap
  local tmImage = type(tm) == "table" and type(tm.background) == "table"
    and (tm.background.image or (type(tm.background.image) == "table"
      and tm.background.image.path))
  if type(tmImage) == "table" then tmImage = tmImage.path end
  local function uiPath(v)
    if type(v) == "table" then v = v.path or v.image end
    if type(v) == "string" and v ~= "" then return v end
  end
  local poke = project.menuGfx and project.menuGfx.pokegear
  local johtoImg = type(poke) == "table" and uiPath(poke.johtoImage)
  local kantoImg = type(poke) == "table" and uiPath(poke.kantoImage)
  local customImg = type(poke) == "table" and uiPath(poke.customImage)
  local johtoMap = type(poke) == "table" and uiPath(poke.johtoMap)
  local kantoMap = type(poke) == "table" and uiPath(poke.kantoMap)
  local customMap = type(poke) == "table" and uiPath(poke.customMap)
  local extraRegions = {}
  local tmRegions = type(tm) == "table" and tm.regions
  if type(tmRegions) == "table" then
    for _, r in ipairs(tmRegions) do
      if type(r) == "table" and type(r.id) == "string"
          and r.id ~= "johto" and r.id ~= "kanto" and r.id ~= "custom" then
        extraRegions[r.id] = {
          pokegear = uiPath(r.pokegear),
          townmap = uiPath(r.townmap),
        }
      end
    end
  end
  local hasLocRegion = false
  if type(tm) == "table" and type(tm.locations) == "table" then
    for _, row in pairs(tm.locations) do
      if type(row) == "table" and type(row.region) == "string" and row.region ~= "" then
        hasLocRegion = true
        break
      end
    end
  end
  local hasExtra = next(extraRegions) ~= nil
  local hasPgImg = johtoImg or kantoImg or customImg or hasExtra
  local hasTmImg = johtoMap or kantoMap or customMap or hasExtra
  local fitted = project.uiFitted or {}
  local mismatch = project.uiMismatch or {}
  local hasFitted = false
  for key, on in pairs(fitted) do
    if on and mismatch[key] then hasFitted = true; break end
  end
  if not (titleCustom or introCustom or (type(tmImage) == "string" and tmImage ~= "")
      or hasPgImg or hasTmImg or hasLocRegion
      or hasFitted) then
    return
  end

  out[#out + 1] = "  -- Size-safe custom title / intro / map / UI overlays"
  out[#out + 1] = "  do"
  out[#out + 1] = "    local function uiLoad(path)"
  out[#out + 1] = "      if type(path) == \"table\" then path = path.path or path.image end"
  out[#out + 1] = "      if type(path) ~= \"string\" or path == \"\" then return nil end"
  out[#out + 1] = "      local Assets = require(\"src.render.Assets\")"
  out[#out + 1] = "      local ok, img = pcall(Assets.image, path)"
  out[#out + 1] = "      if ok and img then return img end"
  out[#out + 1] = "      ok, img = pcall(love.graphics.newImage, path)"
  out[#out + 1] = "      return ok and img or nil"
  out[#out + 1] = "    end"
  out[#out + 1] = "    local function uiFitted(img, x, y, w, h)"
  out[#out + 1] = "      if not img then return false end"
  out[#out + 1] = "      local ok, iw, ih = pcall(function() return img:getDimensions() end)"
  out[#out + 1] = "      if not (ok and iw and ih and iw > 0 and ih > 0) then return false end"
  out[#out + 1] = "      local sc = math.min(w / iw, h / ih)"
  out[#out + 1] = "      love.graphics.setColor(1, 1, 1, 1)"
  out[#out + 1] = "      love.graphics.draw(img, x + (w - iw * sc) / 2, y + (h - ih * sc) / 2, 0, sc, sc)"
  out[#out + 1] = "      return true"
  out[#out + 1] = "    end"
  out[#out + 1] = "    local function titleBucket(game)"
  out[#out + 1] = "      local data = game and game.data"
  if gen2 then
    out[#out + 1] = "      return (data and (data.title or data.gen2Title)) or {}"
  else
    out[#out + 1] = "      return (data and data.field and data.field.title) or {}"
  end
  out[#out + 1] = "    end"
  out[#out + 1] = "    local function introBucket(game)"
  out[#out + 1] = "      local data = game and game.data"
  if gen2 then
    out[#out + 1] = "      return (data and (data.gen2Intro or data.intro)) or {}"
  else
    out[#out + 1] = "      return (data and data.field and data.field.intro) or {}"
  end
  out[#out + 1] = "    end"
  out[#out + 1] = "    local function paintCustomTitle(self, title)"
  out[#out + 1] = "      if self.menuOpen then return end"
  out[#out + 1] = "      love.graphics.setColor(1, 1, 1, 1)"
  out[#out + 1] = "      love.graphics.rectangle(\"fill\", 0, 0, 160, 144)"
  out[#out + 1] = "      uiFitted(self._customScreen, 0, 0, 160, 144)"
  out[#out + 1] = "      uiFitted(self._customLogo, 0, 0, 160, 144)"
  out[#out + 1] = "      uiFitted(self._customCopy, 0, 0, 160, 144)"
  out[#out + 1] = "    end"
  out[#out + 1] = "    local function adoptCustomTitle(self, title)"
  out[#out + 1] = "      if type(title) ~= \"table\" or title.layout ~= \"custom\" then return self end"
  out[#out + 1] = "      self.phase = \"loop\""
  out[#out + 1] = "      self._customScreen = uiLoad(title.screen)"
  out[#out + 1] = "      self._customLogo = uiLoad(title.logo or title.image)"
  out[#out + 1] = "      self._customCopy = uiLoad(title.copyright)"
  out[#out + 1] = "      function self:draw() paintCustomTitle(self, title) end"
  out[#out + 1] = "      return self"
  out[#out + 1] = "    end"
  out[#out + 1] = "    local function adoptCustomIntro(self, intro)"
  out[#out + 1] = "      if type(intro) ~= \"table\" or intro.layout ~= \"custom\" then return self end"
  out[#out + 1] = "      local stills = {}"
  out[#out + 1] = "      if type(intro.stills) == \"table\" then"
  out[#out + 1] = "        for _, row in ipairs(intro.stills) do"
  out[#out + 1] = "          local path = row"
  out[#out + 1] = "          if type(row) == \"table\" then path = row.path or row.image end"
  out[#out + 1] = "          local img = uiLoad(path)"
  out[#out + 1] = "          if img then"
  out[#out + 1] = "            stills[#stills + 1] = {"
  out[#out + 1] = "              img = img, frames = tonumber(type(row) == \"table\" and row.frames) or 180,"
  out[#out + 1] = "            }"
  out[#out + 1] = "          end"
  out[#out + 1] = "        end"
  out[#out + 1] = "      end"
  out[#out + 1] = "      self._stills, self._si, self._st = stills, 1, 0"
  out[#out + 1] = "      local function done()"
  out[#out + 1] = "        if self.finish then self:finish() return end"
  out[#out + 1] = "        if type(self.onDone) == \"function\" then self.onDone() return end"
  out[#out + 1] = "        local game = self.game"
  out[#out + 1] = "        if game and game.showTitle then game:showTitle() end"
  out[#out + 1] = "      end"
  out[#out + 1] = "      function self:update()"
  out[#out + 1] = "        if intro.skip or #self._stills == 0 then"
  out[#out + 1] = "          done()"
  out[#out + 1] = "          return"
  out[#out + 1] = "        end"
  out[#out + 1] = "        local input = self.game and self.game.input"
  out[#out + 1] = "        local skip = input and (input:wasPressed(\"a\") or input:wasPressed(\"start\"))"
  out[#out + 1] = "        self._st = self._st + 1"
  out[#out + 1] = "        local cur = self._stills[self._si]"
  out[#out + 1] = "        if skip or (cur and self._st >= (cur.frames or 180)) then"
  out[#out + 1] = "          self._si = self._si + 1"
  out[#out + 1] = "          self._st = 0"
  out[#out + 1] = "          if not self._stills[self._si] then"
  out[#out + 1] = "            done()"
  out[#out + 1] = "          end"
  out[#out + 1] = "        end"
  out[#out + 1] = "      end"
  out[#out + 1] = "      function self:draw()"
  out[#out + 1] = "        love.graphics.setColor(1, 1, 1, 1)"
  out[#out + 1] = "        love.graphics.rectangle(\"fill\", 0, 0, 160, 144)"
  out[#out + 1] = "        local cur = self._stills[self._si]"
  out[#out + 1] = "        if cur then uiFitted(cur.img, 0, 0, 160, 144) end"
  out[#out + 1] = "      end"
  out[#out + 1] = "      return self"
  out[#out + 1] = "    end"
  out[#out + 1] = "    local function wrapNew(modname, adopt, ctors)"
  out[#out + 1] = "      local ok, M = pcall(require, modname)"
  out[#out + 1] = "      if not (ok and type(M) == \"table\") then return end"
  out[#out + 1] = "      for _, name in ipairs(ctors or { \"new\" }) do"
  out[#out + 1] = "        local orig = M[name]"
  out[#out + 1] = "        if type(orig) == \"function\" then"
  out[#out + 1] = "          M[name] = function(game, ...)"
  out[#out + 1] = "            local self = orig(game, ...)"
  out[#out + 1] = "            if type(self) == \"table\" then adopt(self, game) end"
  out[#out + 1] = "            return self"
  out[#out + 1] = "          end"
  out[#out + 1] = "        end"
  out[#out + 1] = "      end"
  out[#out + 1] = "    end"

  if titleCustom then
    if gen2 then
      out[#out + 1] = "    wrapNew(\"src.ui.gen2.TitleState\", function(self, game)"
      out[#out + 1] = "      adoptCustomTitle(self, titleBucket(game))"
      out[#out + 1] = "    end)"
    else
      out[#out + 1] = "    wrapNew(\"src.ui.TitleState\", function(self, game)"
      out[#out + 1] = "      adoptCustomTitle(self, titleBucket(game))"
      out[#out + 1] = "    end)"
      out[#out + 1] = "    pcall(function()"
      out[#out + 1] = "      mod.content.screens:register(\"CustomTitle\", {"
      out[#out + 1] = "        new = function(game, opts)"
      out[#out + 1] = "          return require(\"src.ui.TitleState\").new(game, opts)"
      out[#out + 1] = "        end,"
      out[#out + 1] = "      })"
      out[#out + 1] = "    end)"
    end
  end

  if introCustom then
    if gen2 then
      out[#out + 1] = "    wrapNew(\"src.ui.gen2.GoldSilverIntro\", function(self, game)"
      out[#out + 1] = "      adoptCustomIntro(self, introBucket(game))"
      out[#out + 1] = "    end)"
      out[#out + 1] = "    wrapNew(\"src.ui.gen2.CrystalIntro\", function(self, game)"
      out[#out + 1] = "      adoptCustomIntro(self, introBucket(game))"
      out[#out + 1] = "    end)"
    else
      out[#out + 1] = "    wrapNew(\"src.ui.IntroMovie\", function(self, game)"
      out[#out + 1] = "      adoptCustomIntro(self, introBucket(game))"
      out[#out + 1] = "    end)"
      out[#out + 1] = "    wrapNew(\"src.ui.YellowIntro\", function(self, game)"
      out[#out + 1] = "      adoptCustomIntro(self, introBucket(game))"
      out[#out + 1] = "    end)"
    end
  end

  if type(tmImage) == "string" and tmImage ~= "" and not gen2 then
    out[#out + 1] = "    wrapNew(\"src.ui.TownMap\", function(self, game)"
    out[#out + 1] = "      local tm = game and game.data and game.data.field and game.data.field.townMap"
    out[#out + 1] = "      local bg = type(tm) == \"table\" and tm.background"
    out[#out + 1] = "      local path = bg and (type(bg.image) == \"table\" and bg.image.path or bg.image)"
    out[#out + 1] = "      local img = uiLoad(path)"
    out[#out + 1] = "      if not img then return end"
    out[#out + 1] = "      function self:draw()"
    out[#out + 1] = "        love.graphics.setColor(1, 1, 1, 1)"
    out[#out + 1] = "        love.graphics.rectangle(\"fill\", 0, 0, 160, 144)"
    out[#out + 1] = "        uiFitted(img, 0, 0, 160, 144)"
    out[#out + 1] = "        local selected = self.locs and self.locs[self.sel]"
    out[#out + 1] = "        if selected then"
    out[#out + 1] = "          local x = (tonumber(selected.x) or 0) * 8 + 16"
    out[#out + 1] = "          local y = (tonumber(selected.y) or 0) * 8 + 8"
    out[#out + 1] = "          if (self.blink or 0) < 25 then"
    out[#out + 1] = "            love.graphics.setColor(1, 0.2, 0.2, 1)"
    out[#out + 1] = "            love.graphics.rectangle(\"fill\", x, y, 8, 8)"
    out[#out + 1] = "            love.graphics.setColor(1, 1, 1, 1)"
    out[#out + 1] = "          end"
    out[#out + 1] = "          local Font = require(\"src.render.Font\")"
    out[#out + 1] = "          love.graphics.setColor(0, 0, 0, 1)"
    out[#out + 1] = "          love.graphics.rectangle(\"fill\", 0, 0, 160, 8)"
    out[#out + 1] = "          pcall(Font.draw, tostring(selected.name or \"\"), 8, 0)"
    out[#out + 1] = "          love.graphics.setColor(1, 1, 1, 1)"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "    end)"
  end

  if gen2 and (hasPgImg or hasTmImg or hasLocRegion) then
    out[#out + 1] = "    local _pgExtra = " .. emitTableLiteral(extraRegions, 2)
    out[#out + 1] = "    local function _pgPath(gfx, region, kind)"
    out[#out + 1] = "      gfx = gfx or {}"
    out[#out + 1] = "      local extra = _pgExtra[region]"
    out[#out + 1] = "      if type(extra) == \"table\" then"
    out[#out + 1] = "        local p = kind == \"townmap\" and extra.townmap or extra.pokegear"
    out[#out + 1] = "        if p then return p end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      if kind == \"townmap\" then"
    out[#out + 1] = "        if region == \"kanto\" then return gfx.kantoMap end"
    out[#out + 1] = "        if region == \"custom\" then return gfx.customMap end"
    out[#out + 1] = "        return gfx.johtoMap"
    out[#out + 1] = "      end"
    out[#out + 1] = "      if region == \"kanto\" then return gfx.kantoImage end"
    out[#out + 1] = "      if region == \"custom\" then return gfx.customImage end"
    out[#out + 1] = "      return gfx.johtoImage"
    out[#out + 1] = "    end"
    out[#out + 1] = "    local function _pgRegionOf(lm, fallback)"
    out[#out + 1] = "      if type(lm) == \"table\" and type(lm.region) == \"string\" and lm.region ~= \"\" then"
    out[#out + 1] = "        return lm.region"
    out[#out + 1] = "      end"
    out[#out + 1] = "      local i = tonumber(lm and lm.index) or 0"
    out[#out + 1] = "      if i == 94 then return \"johto\" end"
    out[#out + 1] = "      if i >= 46 then return \"kanto\" end"
    out[#out + 1] = "      return fallback or \"johto\""
    out[#out + 1] = "    end"
    out[#out + 1] = "    local function _pgGfx(self, game)"
    out[#out + 1] = "      local gfx = self and self.gfx"
    out[#out + 1] = "      if type(gfx) == \"table\" then return gfx end"
    out[#out + 1] = "      local data = (game or (self and self.game) or {}).data"
    out[#out + 1] = "      local mg = data and (data.gen2MenuGfx or data.menu_gfx)"
    out[#out + 1] = "      return (mg and mg.pokegear) or {}"
    out[#out + 1] = "    end"
    if hasPgImg or hasLocRegion then
      out[#out + 1] = "    do"
      out[#out + 1] = "      local ok, PG = pcall(require, \"src.ui.gen2.Pokegear\")"
      out[#out + 1] = "      if ok and PG then"
      out[#out + 1] = "        if type(PG.region) == \"function\" then"
      out[#out + 1] = "          local origR = PG.region"
      out[#out + 1] = "          function PG:region()"
      out[#out + 1] = "            local lm = self.mapLandmark and self:mapLandmark()"
      out[#out + 1] = "            if type(lm) == \"table\" and type(lm.region) == \"string\" and lm.region ~= \"\" then"
      out[#out + 1] = "              return lm.region"
      out[#out + 1] = "            end"
      out[#out + 1] = "            return origR(self)"
      out[#out + 1] = "          end"
      out[#out + 1] = "        end"
      out[#out + 1] = "        if type(PG.drawMap) == \"function\" then"
      out[#out + 1] = "        local orig = PG.drawMap"
      out[#out + 1] = "        function PG:drawMap()"
      out[#out + 1] = "          local gfx = _pgGfx(self)"
      out[#out + 1] = "          local current = self.mapLandmark and self:mapLandmark()"
      out[#out + 1] = "          local region = _pgRegionOf(current, self.region and self:region() or \"johto\")"
      out[#out + 1] = "          local img = uiLoad(_pgPath(gfx, region, \"pokegear\"))"
      out[#out + 1] = "          if not img then return orig(self) end"
      out[#out + 1] = "          love.graphics.setColor(1, 1, 1, 1)"
      out[#out + 1] = "          love.graphics.rectangle(\"fill\", 0, 0, 160, 144)"
      out[#out + 1] = "          uiFitted(img, 0, 0, 160, 144)"
      out[#out + 1] = "          if current and current.x and current.y and (self.blink or 0) % 30 < 15 then"
      out[#out + 1] = "            love.graphics.setColor(1, 0.15, 0.15, 1)"
      out[#out + 1] = "            love.graphics.rectangle(\"fill\", current.x - 2, current.y - 2, 5, 5)"
      out[#out + 1] = "            love.graphics.setColor(1, 1, 1, 1)"
      out[#out + 1] = "            love.graphics.rectangle(\"fill\", current.x - 1, current.y - 1, 3, 3)"
      out[#out + 1] = "          end"
      out[#out + 1] = "          if current and current.name then"
      out[#out + 1] = "            local Font = require(\"src.render.Font\")"
      out[#out + 1] = "            love.graphics.setColor(0, 0, 0, 1)"
      out[#out + 1] = "            local name = tostring(current.name)"
      out[#out + 1] = "            local line1, line2 = name:match(\"^(.-)\\n(.*)$\")"
      out[#out + 1] = "            if not line1 then line1 = name end"
      out[#out + 1] = "            pcall(Font.draw, line1, 72, 0)"
      out[#out + 1] = "            if line2 and line2 ~= \"\" then pcall(Font.draw, line2, 72, 8) end"
      out[#out + 1] = "            love.graphics.setColor(1, 1, 1, 1)"
      out[#out + 1] = "          end"
      out[#out + 1] = "        end"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end"
    end
    if hasTmImg or hasLocRegion then
      out[#out + 1] = "    local function adoptTownMapPaper(self, game)"
      out[#out + 1] = "      local origDraw = self.draw"
      out[#out + 1] = "      function self:draw()"
      out[#out + 1] = "        local locs = self.locs or {}"
      out[#out + 1] = "        local selected = locs[self.sel]"
      out[#out + 1] = "        local region = _pgRegionOf(selected, self.region)"
      out[#out + 1] = "        local img = uiLoad(_pgPath(_pgGfx(self, game), region, \"townmap\"))"
      out[#out + 1] = "        if not img then"
      out[#out + 1] = "          if origDraw then return origDraw(self) end"
      out[#out + 1] = "          return"
      out[#out + 1] = "        end"
      out[#out + 1] = "        love.graphics.setColor(1, 1, 1, 1)"
      out[#out + 1] = "        love.graphics.rectangle(\"fill\", 0, 0, 160, 144)"
      out[#out + 1] = "        uiFitted(img, 0, 0, 160, 144)"
      out[#out + 1] = "        for _, loc in ipairs(locs) do"
      out[#out + 1] = "          if type(loc) == \"table\" and _pgRegionOf(loc, region) == region"
      out[#out + 1] = "              and loc.x and loc.y then"
      out[#out + 1] = "            local on = selected == loc"
      out[#out + 1] = "            if (not on) or (self.blink or 0) % 30 < 15 then"
      out[#out + 1] = "              love.graphics.setColor(on and 1 or 0.85, on and 0.15 or 0.25, on and 0.15 or 0.3, 1)"
      out[#out + 1] = "              love.graphics.rectangle(\"fill\", loc.x - 2, loc.y - 2, 5, 5)"
      out[#out + 1] = "              if on then"
      out[#out + 1] = "                love.graphics.setColor(1, 1, 1, 1)"
      out[#out + 1] = "                love.graphics.rectangle(\"fill\", loc.x - 1, loc.y - 1, 3, 3)"
      out[#out + 1] = "              end"
      out[#out + 1] = "            end"
      out[#out + 1] = "          end"
      out[#out + 1] = "        end"
      out[#out + 1] = "        if selected and selected.name then"
      out[#out + 1] = "          local Font = require(\"src.render.Font\")"
      out[#out + 1] = "          love.graphics.setColor(0, 0, 0, 1)"
      out[#out + 1] = "          love.graphics.rectangle(\"fill\", 0, 0, 160, 8)"
      out[#out + 1] = "          pcall(Font.draw, tostring(selected.name), 8, 0)"
      out[#out + 1] = "          love.graphics.setColor(1, 1, 1, 1)"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end"
      out[#out + 1] = "    wrapNew(\"src.ui.gen2.TownMap\", adoptTownMapPaper)"
      out[#out + 1] = "    wrapNew(\"src.ui.TownMap\", adoptTownMapPaper)"
    end
  end

  if hasFitted then
    local byScreen = {}
    for key, on in pairs(fitted) do
      if on and mismatch[key] then
        local spec = tostring(key):match("^([^%.]+)")
        local mods = FITTED_SCREENS[spec]
        if type(mods) == "table" then
          local path
          local cur = spec == "diploma" and project.diploma or project.menuGfx
          local walk = spec == "diploma"
            and (tostring(key):match("^diploma%.(.+)$") or "")
            or tostring(key)
          if type(cur) == "table" then
            for part in (walk .. "."):gmatch("([^%.]+)%.") do
              if type(cur) ~= "table" then cur = nil; break end
              cur = cur[part]
            end
            if type(cur) == "string" then path = cur
            elseif type(cur) == "table" then path = cur.path or cur.image end
          end
          if type(path) == "string" and path ~= "" then
            for _, modname in ipairs(mods) do
              byScreen[modname] = path
            end
          end
        end
      end
    end
    for _, modname in ipairs({
      "src.ui.gen2.PackMenu", "src.ui.gen2.PokedexMenu", "src.ui.PokedexMenu",
      "src.ui.gen2.Pokegear", "src.ui.gen2.NamingScreen", "src.ui.NamingScreen",
      "src.ui.gen2.PcMenu", "src.ui.gen2.SummaryMenu", "src.ui.SummaryMenu",
      "src.ui.gen2.Diploma", "src.ui.Diploma",
      "src.ui.gen2.BattleState", "src.battle.BattleState",
    }) do
      local path = byScreen[modname]
      -- Gen 1's battle state has no `new`; battles are built by these two.
      local ctors = modname == "src.battle.BattleState"
        and ', { "newWild", "newTrainer" }' or ""
      if path then
        local lit = rewriteModPaths(string.format("%q", path))
        out[#out + 1] = "    wrapNew(" .. string.format("%q", modname) .. ", function(self)"
        out[#out + 1] = "      local overlay = uiLoad(" .. lit .. ")"
        out[#out + 1] = "      if not overlay then return end"
        out[#out + 1] = "      local orig = self.draw"
        out[#out + 1] = "      function self:draw(...)"
        out[#out + 1] = "        love.graphics.setColor(1, 1, 1, 1)"
        out[#out + 1] = "        love.graphics.rectangle(\"fill\", 0, 0, 160, 144)"
        out[#out + 1] = "        uiFitted(overlay, 0, 0, 160, 144)"
        out[#out + 1] = "        if type(orig) == \"function\" then orig(self, ...) end"
        out[#out + 1] = "      end"
        out[#out + 1] = "    end" .. ctors .. ")"
      end
    end
  end

  out[#out + 1] = "  end"
  out[#out + 1] = ""
end

function ModWriter.emitMain(project, baseData, derivedModId)
  if project.gen3 and next(project.gen3) then
    assert(Generation.isGen3({ version = project.game or project.version }),
      "Select FireRed, LeafGreen or Emerald to export this project's Gen 3 edits")
  end
  if Generation.isGen3({ version = project.game or project.version }) then
    return require("Gen3").emit(project, ModWriter.encodeLua)
  end
  baseData = baseData or {}
  emitProjectId = tostring(derivedModId or (project and project.id) or "")
  local gen2 = Generation.isGen2({
    version = project.game or project.version,
    data = baseData,
  })
  -- Seed trainer_headers / trainerClass before maps + headers are emitted.
  if not gen2 then
    ModWriter.ensureTrainerHeaders(project)
  end
  local id = project.id or "content_mod"
  local out = {
    string.format("-- %s: generated by tools/content-editor (do not hand-edit;", id),
    "-- re-Save from the content editor, or maintain editor_project.lua).",
    "return function(mod)",
    "",
  }
  if ModWriter.contentSchemasLua(project, gen2) then
    emitLoadSchemas(out)
  end

  -- palettes (before sprites / pokemon that may reference them)
  if gen2 then
    -- Gold: project.palettes[context] = patch payload (pokemon/trainers/…)
    local GEN2_PAL_CONTEXTS = {
      "pokemon", "trainers", "objects", "bg", "environments", "roofs",
      "hpBar", "expBar", "partyMenu", "battleObjects",
    }
    -- An RGB triple is {r,g,b} numbers (or .r/.g/.b). A list of those triples
    -- is one palette row. A list of rows (BG pool, OW OBJ per TOD) must recurse
    -- — treating val[1][1] ~= nil as "this is a row" flattened nested tables
    -- into junk RGB and crashed Gold on load.
    local function isRgb(c)
      if type(c) ~= "table" then return false end
      if type(c.r) == "number" then return true end
      return type(c[1]) == "number" and type(c[2]) == "number"
        and type(c[3]) == "number" and c[4] == nil
    end
    local function cleanPalValue(val)
      if type(val) ~= "table" then return val end
      if isRgb(val) then
        if val.r then return { val.r, val.g, val.b } end
        return { val[1] or 0, val[2] or 0, val[3] or 0 }
      end
      if type(val[1]) == "table" and isRgb(val[1]) then
        local row = {}
        for i, c in ipairs(val) do
          if type(c) == "table" then
            if c.r then row[i] = { c.r, c.g, c.b }
            else row[i] = { c[1] or 0, c[2] or 0, c[3] or 0 } end
          end
        end
        return row
      end
      local outv = {}
      for k, v in pairs(val) do
        if type(k) == "string" and k:sub(1, 1) ~= "_" then
          outv[k] = cleanPalValue(v)
        elseif type(k) == "number" then
          outv[k] = cleanPalValue(v)
        end
      end
      return outv
    end
    for _, ctx in ipairs(GEN2_PAL_CONTEXTS) do
      local raw = project.palettes and project.palettes[ctx]
      if raw ~= nil then
        local payload = cleanPalValue(raw)
        if type(payload) == "table" then
          local lit = rewriteModPaths(emitTableLiteral(payload, 1))
          out[#out + 1] = string.format(
            "  mod.content.palettes:patch(%q, %s)", ctx, lit)
          out[#out + 1] = ""
        end
      end
    end
  else
    local palIds = {}
    for pid in pairs(project.palettes or {}) do palIds[#palIds + 1] = pid end
    table.sort(palIds)
    for _, pid in ipairs(palIds) do
      local raw = project.palettes[pid]
      local colors = raw and (raw.colors or raw)
      if type(colors) == "table" then
        local named, triples = {}, {}
        for i = 1, 4 do
          local c = colors[i] or { 0, 0, 0 }
          local r, g, b
          if c.r then r, g, b = c.r, c.g, c.b
          else r, g, b = c[1] or 0, c[2] or 0, c[3] or 0 end
          named[i] = { r = r, g = g, b = b }
          triples[i] = { r, g, b }
        end
        if raw._isNew == true then
          out[#out + 1] = string.format(
            "  mod.content.palettes:register(%q, { colors = %s })",
            pid, emitTableLiteral(named, 1))
        else
          out[#out + 1] = string.format(
            "  mod.content.palettes:override(%q, %s)",
            pid, emitTableLiteral(triples, 1))
        end
        out[#out + 1] = ""
      end
    end
  end

  if gen2 then
    local Preview = require("Preview")
    local stub = { project = project, data = baseData }
    local seen, ids = {}, {}
    local function consider(mid)
      if type(mid) == "string" and mid ~= "" and not seen[mid] then
        seen[mid] = true
        ids[#ids + 1] = mid
      end
    end
    if type(project.mapBgAssign) == "table" then
      for mid in pairs(project.mapBgAssign) do consider(mid) end
    end
    if type(project.mapBgSets) == "table" then
      for mid in pairs(project.mapBgSets) do consider(mid) end
    end
    table.sort(ids)
    local payload = {}
    for _, mid in ipairs(ids) do
      local tods = {}
      for _, tod in ipairs(Preview.GEN2_DAYTIMES) do
        local set = Preview.mapBgOverride(stub, mid, tod)
        if type(set) == "table" then
          local rows = {}
          for i = 1, 8 do
            local row = {}
            for c = 1, 4 do
              local col = set[i] and set[i][c] or { 0, 0, 0 }
              row[c] = { col[1] or 0, col[2] or 0, col[3] or 0 }
            end
            rows[i] = row
          end
          tods[tod] = rows
        end
      end
      if next(tods) then payload[mid] = tods end
    end
    if next(payload) then
      out[#out + 1] = "  -- Per-map BG palettes"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _mapBg = " .. emitTableLiteral(payload, 2)
      out[#out + 1] = "    local okP, Palettes = pcall(require, \"src.world.gen2.Palettes\")"
      out[#out + 1] = "    if okP and Palettes and Palettes.bgSet then"
      out[#out + 1] = "      local _prev = Palettes.bgSet"
      out[#out + 1] = "      function Palettes.bgSet(data, mapDef, daytime)"
      out[#out + 1] = "        local id = mapDef and mapDef.id"
      out[#out + 1] = "        local rec = id and _mapBg[id]"
      out[#out + 1] = "        local set = rec and (rec[daytime] or rec.DAY)"
      out[#out + 1] = "        if type(set) == \"table\" then return set end"
      out[#out + 1] = "        return _prev(data, mapDef, daytime)"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- GBC ADVANCED tileset BG groups (8×4). Gen1 only (Gold uses palettes.bg).
  if not gen2 then
    local gw = project.gbcWorld and project.gbcWorld.groupColors
    local tsIds = {}
    if type(gw) == "table" then
      for ts in pairs(gw) do
        if type(ts) == "string" and type(gw[ts]) == "table" then
          tsIds[#tsIds + 1] = ts
        end
      end
    end
    table.sort(tsIds)
    if #tsIds > 0 then
      local payload = {}
      for _, ts in ipairs(tsIds) do
        local groups = {}
        for gi = 1, 8 do
          local g = gw[ts][gi] or {}
          local row = {}
          for ci = 1, 4 do
            local c = g[ci] or { 0, 0, 0 }
            if c.r then row[ci] = { c.r, c.g, c.b }
            else row[ci] = { c[1] or 0, c[2] or 0, c[3] or 0 } end
          end
          groups[gi] = row
        end
        payload[ts] = groups
      end
      out[#out + 1] = "  -- GBC tileset BG palette groups (COLORS = ADVANCED)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _gbcWorldGroups = " .. emitTableLiteral(payload, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local ok, PaletteFX = pcall(require, \"src.render.PaletteFX\")"
      out[#out + 1] = "      if not (ok and PaletteFX and PaletteFX.worldGroupColors) then return end"
      out[#out + 1] = "      local previous = PaletteFX.worldGroupColors"
      out[#out + 1] = "      PaletteFX.worldGroupColors = function(data, tileset, mapId, playerCellY)"
      out[#out + 1] = "        local base = previous(data, tileset, mapId, playerCellY)"
      out[#out + 1] = "        local override = _gbcWorldGroups[tileset]"
      out[#out + 1] = "        if type(base) ~= \"table\" or type(override) ~= \"table\" then return base end"
      out[#out + 1] = "        local merged = {}"
      out[#out + 1] = "        for i = 1, 8 do"
      out[#out + 1] = "          local colors = (mapId and i == 7) and nil or override[i]"
      out[#out + 1] = "          if colors and PaletteFX.darkWorld and PaletteFX.darkWorld()"
      out[#out + 1] = "              and PaletteFX.permute and PaletteFX.DARK_BGP then"
      out[#out + 1] = "            colors = PaletteFX.permute(colors, PaletteFX.DARK_BGP)"
      out[#out + 1] = "          end"
      out[#out + 1] = "          merged[i] = colors or base[i]"
      out[#out + 1] = "        end"
      out[#out + 1] = "        return merged"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- overworld sprites
  local function shapeSpriteForEmit(rec)
    if gen2 then
      rec.paletteSource = nil
    else
      rec.palette = nil
      rec.paletteId = nil
      rec.spriteType = nil
      rec.species = nil
      rec.icon = nil
    end
    return rec
  end
  local sprIds = {}
  for sid in pairs(project.sprites or {}) do sprIds[#sprIds + 1] = sid end
  table.sort(sprIds)
  for _, sid in ipairs(sprIds) do
    local raw = project.sprites[sid]
    local rec = shapeSpriteForEmit(stripEditorFields(raw))
    rec.id = rec.id or sid
    local verb = emitVerb(raw)
    local lit = rewriteModPaths(emitTableLiteral(rec, 1))
    out[#out + 1] = string.format("  mod.content.sprites:%s(%q, %s)",
      verb, sid, lit)
    out[#out + 1] = ""
  end

  -- tilesets (maps may reference them). Patch only fields that differ from
  -- vanilla — a full OVERWORLD clone (terrain paint) must not dump animation /
  -- water tile sheets into the mod (ROM-cache / water-anim side effects).
  local function shapeTilesetForEmit(rec)
    if gen2 then
      rec.walkable = nil
      rec.waterTiles = nil
      rec.shoreTiles = nil
      rec.doorTiles = nil
      rec.warpTiles = nil
      rec.counterTiles = nil
      rec.animation = nil
      rec.grassTile = nil
    else
      rec.collision = nil
      rec.anim = nil
      rec.tilePalettes = nil
      rec.palMap = nil
      rec.generation = nil
    end
    return rec
  end
  local tsIds = {}
  for tid in pairs(project.tilesets or {}) do tsIds[#tsIds + 1] = tid end
  table.sort(tsIds)
  local baseTilesets = baseData.tilesets or {}
  for _, tid in ipairs(tsIds) do
    local raw = project.tilesets[tid]
    local rec = shapeTilesetForEmit(stripEditorFields(raw))
    rec.id = rec.id or tid
    -- Layered maps may reuse a ROM tileset sheet. Strip drops that path
    -- (MK301); the schema still requires image on a registered tileset.
    if (not rec.image or rec.image == "") and isRomCachePath(raw.image) then
      rec.image = raw.image
    end
    local vanillaTs = type(baseData._vanillaTilesetIds) == "table"
      and baseData._vanillaTilesetIds
    local verb = catalogVerb(raw, tid, vanillaTs)
    local payload = rec
    local skip = false
    if verb == "patch" then
      local base = baseTilesets[tid]
      if base then
        base = shapeTilesetForEmit(stripEditorFields(base))
      end
      local diff = diffAgainstBase(base, rec)
      if not diff then
        skip = true
      else
        payload = diff
      end
    end
    if not skip then
      local packed = packedAtlasRowCount(payload.blocks)
      local lit
      out[#out + 1] = "  do (function()"
      if packed then
        local copy = {}
        for k, v in pairs(payload) do
          if k ~= "blocks" then copy[k] = v end
        end
        lit = rewriteModPaths(emitTableLiteral(copy, 1))
        lit = lit:gsub("^%{", "{\n    blocks = _blocks,", 1)
        out[#out + 1] = emitPackedAtlasBlocks(packed)
      else
        lit = rewriteModPaths(emitTableLiteral(payload, 1))
      end
      out[#out + 1] = string.format("  mod.content.tilesets:%s(%q, %s)",
        verb, tid, lit)
      out[#out + 1] = "  end)() end"
      out[#out + 1] = ""
    end
  end

  -- Gold 0.2.19 FieldMoves.CUT_BLOCKS is keyed by tileset id and ignores
  -- tileset.cutBlocks. Register the compiled replacements so Yes swaps.
  if gen2 then
    local cutRows = {}
    for _, tid in ipairs(tsIds) do
      local raw = project.tilesets[tid]
      if type(raw) == "table" and type(raw.cutBlocks) == "table"
          and next(raw.cutBlocks) then
        cutRows[#cutRows + 1] = { id = tid, cuts = raw.cutBlocks }
      end
    end
    if #cutRows > 0 then
      out[#out + 1] = "  do"
      out[#out + 1] = "    local ok, FieldMoves = pcall(require,"
      out[#out + 1] = "      \"src.world.gen2.FieldMoves\")"
      out[#out + 1] = "    if ok and FieldMoves and FieldMoves.CUT_BLOCKS then"
      for _, row in ipairs(cutRows) do
        out[#out + 1] = string.format(
          "      FieldMoves.CUT_BLOCKS[%q] = %s",
          row.id, emitTableLiteral(row.cuts, 3))
      end
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- types before pokemon/moves so f.id("type_chart") resolves
  local baseChart = baseData.type_chart or {}
  local baseTypeTbl = baseChart.types or {}
  local baseMatch = {}
  for _, row in ipairs(baseChart.matchups or {}) do
    if row.attacker and row.defender then
      baseMatch[row.attacker .. ">" .. row.defender] = true
    end
  end
  -- Gen1 TypeChart literals also count as vanilla when the chart has no types.
  if not next(baseTypeTbl) then
    local okTc, TypeChart = pcall(require, "src.battle.TypeChart")
    if okTc and TypeChart and TypeChart.TYPES then
      baseTypeTbl = TypeChart.TYPES
    end
  end

  local typeIds = {}
  for tid in pairs(project.types or {}) do typeIds[#typeIds + 1] = tid end
  table.sort(typeIds)
  for _, tid in ipairs(typeIds) do
    local raw = project.types[tid]
    local rec = {
      name = raw.name or tid,
      category = raw.category or "special",
    }
    if raw.index ~= nil then rec.index = raw.index end
    if raw.image then rec.image = raw.image end
    local verb = emitVerb(raw)
    if verb == "register" and baseTypeTbl[tid] then
      verb = "override"
    end
    out[#out + 1] = string.format(
      "  mod.content.type_chart:%s(%q, %s)",
      verb, tid, emitTableLiteral(rec, 1))
    out[#out + 1] = ""
  end
  local matchKeys = {}
  for key in pairs(project.type_matchups or {}) do matchKeys[#matchKeys + 1] = key end
  table.sort(matchKeys)
  for _, key in ipairs(matchKeys) do
    local mult = project.type_matchups[key]
    local verb = baseMatch[key] and "override" or "register"
    out[#out + 1] = string.format(
      "  mod.content.type_chart:%s(%q, { multiplier = %d })",
      verb, key, tonumber(mult) or 10)
    out[#out + 1] = ""
  end

  -- Gold foresightMatchups (TypeMatchups block after $FE) — not a registry id.
  if gen2 and type(project.type_foresight) == "table"
      and next(project.type_foresight) then
    local fKeys = {}
    for key in pairs(project.type_foresight) do fKeys[#fKeys + 1] = key end
    table.sort(fKeys)
    out[#out + 1] = "  -- Gold foresightMatchups (post-$FE TypeMatchups rows)"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local _fs = {"
    for _, key in ipairs(fKeys) do
      local atk, def = key:match("^([^>]+)>([^>]+)$")
      local mult = tonumber(project.type_foresight[key]) or 0
      if atk and def then
        out[#out + 1] = string.format(
          "      { attacker = %q, defender = %q, multiplier = %d },",
          atk, def, mult)
      end
    end
    out[#out + 1] = "    }"
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
    out[#out + 1] = "      local data = ev and ev.data"
    out[#out + 1] = "      if type(data) ~= \"table\" then return end"
    out[#out + 1] = "      local chart = data.type_chart"
    out[#out + 1] = "      if type(chart) ~= \"table\" then"
    out[#out + 1] = "        chart = {}; data.type_chart = chart"
    out[#out + 1] = "      end"
    out[#out + 1] = "      local rows = {}"
    out[#out + 1] = "      for _, row in ipairs(chart.foresightMatchups or {}) do"
    out[#out + 1] = "        local key = tostring(row.attacker) .. \">\" .. tostring(row.defender)"
    out[#out + 1] = "        local keep = true"
    out[#out + 1] = "        for _, patch in ipairs(_fs) do"
    out[#out + 1] = "          if patch.attacker == row.attacker and patch.defender == row.defender then"
    out[#out + 1] = "            keep = false; break"
    out[#out + 1] = "          end"
    out[#out + 1] = "        end"
    out[#out + 1] = "        if keep then rows[#rows + 1] = row end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      for _, patch in ipairs(_fs) do rows[#rows + 1] = patch end"
    out[#out + 1] = "      chart.foresightMatchups = rows"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  local pIds = {}
  for pid in pairs(project.pokemon or {}) do pIds[#pIds + 1] = pid end
  table.sort(pIds)
  for _, pid in ipairs(pIds) do
    local raw = project.pokemon[pid]
    local rec = shapePokemonForEmit(stripEditorFields(raw), gen2)
    rec.id = rec.id or pid
    local verb = emitVerb(raw)
    -- New species need sprite paths for schema; patches omit ROM-cache paths
    -- (stripEditorFields) so MAGIKARP-style stat edits stay MK301-clean.
    if verb == "register" then
      if not rec.spriteFront or rec.spriteFront == "" then
        rec.spriteFront = "assets/" .. pid:lower() .. "_front.png"
      end
      if not rec.spriteBack or rec.spriteBack == "" then
        rec.spriteBack = "assets/" .. pid:lower() .. "_back.png"
      end
      if gen2 and not rec.picSize then rec.picSize = 5 end
    end
    local lit = rewriteModPaths(emitTableLiteral(rec, 1))
    out[#out + 1] = string.format("  mod.content.pokemon:%s(%q, %s)",
      verb, pid, lit)
    out[#out + 1] = ""

    -- Gold party icons live in the icons registry (species → ICON_* sheet).
    if gen2 then
      local icon = raw.icon
      if type(icon) == "string" and icon:sub(1, 5) == "ICON_" then
        out[#out + 1] = string.format(
          "  mod.content.icons:override(%q, %q)", pid, icon)
        out[#out + 1] = ""
      elseif type(icon) == "table" and type(icon.image) == "string"
          and icon.image ~= "" then
        local sheetId = "ICON_MOD_" .. pid
        local frames = tonumber(icon.frames) or 2
        local sheetLit = rewriteModPaths(string.format(
          "{ image = %s, width = 16, height = 32, frames = %d }",
          escapeStr(icon.image), frames))
        out[#out + 1] = string.format(
          "  mod.content.icons:register(%q, %s)", sheetId, sheetLit)
        out[#out + 1] = string.format(
          "  mod.content.icons:override(%q, %q)", pid, sheetId)
        out[#out + 1] = ""
      end
    end
  end
  local delP = {}
  for pid in pairs((project.deleted and project.deleted.pokemon) or {}) do
    delP[#delP + 1] = pid
  end
  table.sort(delP)
  for _, pid in ipairs(delP) do
    out[#out + 1] = string.format("  mod.content.pokemon:remove(%q)", pid)
    out[#out + 1] = ""
  end

  -- Extra forms (not Unown A–Z) live on the species record. The engine only
  -- swaps Unown letters by DV; pokemon.sprite picks other forms from mon.form.
  if projectNeedsFormSpriteHook(project) then
    out[#out + 1] = "  -- Form pics: species.forms / letters keyed by mon.form"
    out[#out + 1] = "  mod.hooks:wrap(\"pokemon.sprite\", function(next, path, ctx)"
    out[#out + 1] = "    if not (ctx and type(ctx.mon) == \"table\") then"
    out[#out + 1] = "      return next(path, ctx)"
    out[#out + 1] = "    end"
    out[#out + 1] = "    local id = ctx.mon.form"
    out[#out + 1] = "    if type(id) ~= \"string\" or id == \"\" then"
    out[#out + 1] = "      return next(path, ctx)"
    out[#out + 1] = "    end"
    out[#out + 1] = "    local data = ctx.data or (ctx.game and ctx.game.data)"
    out[#out + 1] = "    local def = data and data.pokemon and ctx.species"
    out[#out + 1] = "      and data.pokemon[ctx.species]"
    out[#out + 1] = "    local rec = def and ((def.forms and def.forms[id])"
    out[#out + 1] = "      or (def.letters and def.letters[id]))"
    out[#out + 1] = "    if type(rec) == \"table\" then"
    out[#out + 1] = "      local p"
    out[#out + 1] = "      if ctx.side == \"back\" then p = rec.spriteBack else p = rec.spriteFront end"
    out[#out + 1] = "      if type(p) == \"string\" and p ~= \"\" then path = p end"
    out[#out + 1] = "    end"
    out[#out + 1] = "    return next(path, ctx)"
    out[#out + 1] = "  end)"
    out[#out + 1] = ""
  end

  -- Wild slots copy form onto the battler. The engine roll returns
  -- {species, level} only; stamp mon.form before pokemon.sprite runs.
  if projectHasEncounterForms(project) then
    out[#out + 1] = "  -- Wild form: slot.form -> pending -> battle enemy.mon.form"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local pendingForm = nil"
    out[#out + 1] = "    local function takeForm(enc)"
    out[#out + 1] = "      pendingForm = enc and enc.form or nil"
    out[#out + 1] = "      return enc"
    out[#out + 1] = "    end"
    out[#out + 1] = "    local function formFromSlots(slots, enc)"
    out[#out + 1] = "      if not (type(slots) == \"table\" and enc) then return nil end"
    out[#out + 1] = "      if type(enc.slot) == \"number\" then"
    out[#out + 1] = "        local row = slots[enc.slot]"
    out[#out + 1] = "        return row and row.form or nil"
    out[#out + 1] = "      end"
    out[#out + 1] = "      for _, row in ipairs(slots) do"
    out[#out + 1] = "        if row.species == enc.species and row.level == enc.level"
    out[#out + 1] = "            and type(row.form) == \"string\" and row.form ~= \"\" then"
    out[#out + 1] = "          return row.form"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      return nil"
    out[#out + 1] = "    end"
    out[#out + 1] = "    mod.hooks:wrap(\"encounter.roll\", function(next, tables, ctx)"
    out[#out + 1] = "      local enc = next(tables, ctx)"
    out[#out + 1] = "      if not enc then return takeForm(nil) end"
    out[#out + 1] = "      local form = enc.form"
    out[#out + 1] = "      local grass = tables and tables.grass"
    out[#out + 1] = "      if type(grass) == \"table\" and grass.slots then"
    out[#out + 1] = "        form = form or formFromSlots(grass.slots, enc)"
    out[#out + 1] = "      elseif ctx then"
    out[#out + 1] = "        local root = ctx.tables or tables"
    out[#out + 1] = "        local kind = (ctx.terrain == \"water\") and \"water\" or \"grass\""
    out[#out + 1] = "        local entry = root and root[kind] and ctx.mapId and root[kind][ctx.mapId]"
    out[#out + 1] = "        local slots = entry and entry.slots"
    out[#out + 1] = "        if kind == \"grass\" and type(slots) == \"table\" and slots.MORN then"
    out[#out + 1] = "          local tod = ctx.daytime == \"DARK\" and \"NITE\" or (ctx.daytime or \"DAY\")"
    out[#out + 1] = "          slots = slots[tod] or slots.DAY"
    out[#out + 1] = "        end"
    out[#out + 1] = "        form = form or formFromSlots(slots, enc)"
    out[#out + 1] = "      end"
    out[#out + 1] = "      if type(form) == \"string\" and form ~= \"\" then enc.form = form end"
    out[#out + 1] = "      return takeForm(enc)"
    out[#out + 1] = "    end)"
    out[#out + 1] = "    mod.hooks:wrap(\"encounter.fishing\", function(next, rod, mapId, pool, ctx)"
    out[#out + 1] = "      local enc = next(rod, mapId, pool, ctx)"
    out[#out + 1] = "      if not enc then return takeForm(nil) end"
    out[#out + 1] = "      local list = pool"
    out[#out + 1] = "      if type(pool) == \"table\" and (pool.old or pool.good or pool.super) then"
    out[#out + 1] = "        local key = rod"
    out[#out + 1] = "        if rod == \"OLD_ROD\" then key = \"old\""
    out[#out + 1] = "        elseif rod == \"GOOD_ROD\" then key = \"good\""
    out[#out + 1] = "        elseif rod == \"SUPER_ROD\" then key = \"super\" end"
    out[#out + 1] = "        list = pool[key] or pool[rod]"
    out[#out + 1] = "      end"
    out[#out + 1] = "      local tod = ctx and (ctx.tod or ctx.daytime)"
    out[#out + 1] = "      if type(list) == \"table\" then"
    out[#out + 1] = "        for _, row in ipairs(list) do"
    out[#out + 1] = "          local sub = row"
    out[#out + 1] = "          if tod == \"NITE\" or tod == \"DARK\" then sub = row.nite or row"
    out[#out + 1] = "          else sub = row.day or row end"
    out[#out + 1] = "          if sub.species == enc.species and sub.level == enc.level then"
    out[#out + 1] = "            enc.form = sub.form or row.form or enc.form"
    out[#out + 1] = "            break"
    out[#out + 1] = "          end"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      return takeForm(enc)"
    out[#out + 1] = "    end)"
    out[#out + 1] = "    mod.events:on(\"battle.started\", function(ev)"
    out[#out + 1] = "      local form = pendingForm"
    out[#out + 1] = "      pendingForm = nil"
    out[#out + 1] = "      if not (ev and ev.kind == \"wild\") then return end"
    out[#out + 1] = "      if type(form) ~= \"string\" or form == \"\" then"
    out[#out + 1] = "        local b = ev.battle"
    out[#out + 1] = "        local game = b and b.game"
    out[#out + 1] = "        local map = game and ((game.world and game.world.map) or game.map)"
    out[#out + 1] = "        local def = map and (map.def or map)"
    out[#out + 1] = "        local species = ev.species"
    out[#out + 1] = "        local level = ev.level"
    out[#out + 1] = "        for _, obj in ipairs((def and def.objects) or {}) do"
    out[#out + 1] = "          if obj.pokemon == species and obj.level == level"
    out[#out + 1] = "              and type(obj.form) == \"string\" and obj.form ~= \"\" then"
    out[#out + 1] = "            form = obj.form; break"
    out[#out + 1] = "          end"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      if type(form) ~= \"string\" or form == \"\" then return end"
    out[#out + 1] = "      local mon = ev.battle and ev.battle.enemy"
    out[#out + 1] = "      if type(mon) == \"table\" and type(mon.mon) == \"table\" then mon = mon.mon end"
    out[#out + 1] = "      if type(mon) == \"table\" then mon.form = form end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  -- Gold pokedex entries (kind / height / weight / text) — not on the mon.
  -- New Gold species omit the ROM index byte; they still need a dex row so
  -- NEW/OLD/A-Z lists pick them up past #251.
  if gen2 then
    local dIds, seen = {}, {}
    local function addDexId(id)
      if type(id) == "string" and id ~= "" and not seen[id] then
        seen[id] = true
        dIds[#dIds + 1] = id
      end
    end
    local nextDex = 252
    local function bump(n)
      n = tonumber(n)
      if n and n >= nextDex then nextDex = n + 1 end
    end
    local vanilla = baseData.gen2Pokedex and baseData.gen2Pokedex.entries
    for _, rec in pairs(vanilla or {}) do
      if type(rec) == "table" then bump(rec.dex) end
    end
    for _, rec in pairs(baseData.pokemon or {}) do
      if type(rec) == "table" then bump(rec.dex) end
    end
    for did, rec in pairs(project.pokedex or {}) do
      addDexId(did)
      if type(rec) == "table" then bump(rec.dex) end
    end
    for _, rec in pairs(project.pokemon or {}) do
      if type(rec) == "table" then bump(rec.dex) end
    end
    for _, pid in ipairs(pIds) do
      if emitVerb(project.pokemon[pid]) == "register" then addDexId(pid) end
    end
    table.sort(dIds)
    if #dIds > 0 then
      out[#out + 1] = "  -- Gold pokedex entries (gen2Pokedex.entries)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _dex = {"
      for _, did in ipairs(dIds) do
        local row = (project.pokedex and project.pokedex[did]) or {}
        local mon = project.pokemon and project.pokemon[did]
        local dexNo = tonumber(row.dex) or (mon and tonumber(mon.dex))
        if emitVerb(mon) == "register"
            and (type(row) ~= "table" or row.dex == nil)
            and (not dexNo or dexNo <= 251) then
          dexNo = nextDex
          nextDex = nextDex + 1
        end
        if type(row) == "table" or dexNo then
          local patch = {
            id = row.id or did,
            kind = row.kind or "???",
            height = row.height or 0,
            weight = row.weight or 10,
            text = row.text or "",
            text2 = row.text2,
            dex = dexNo or row.dex,
          }
          out[#out + 1] = string.format("      [%q] = %s,",
            did, emitTableLiteral(patch, 3))
        end
      end
      out[#out + 1] = "    }"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local dex = data.gen2Pokedex or data.pokedex"
      out[#out + 1] = "      if type(dex) ~= \"table\" then"
      out[#out + 1] = "        dex = { entries = {} }"
      out[#out + 1] = "        data.gen2Pokedex = dex; data.pokedex = dex"
      out[#out + 1] = "      end"
      out[#out + 1] = "      dex.entries = dex.entries or {}"
      out[#out + 1] = "      dex.newOrder = dex.newOrder or {}"
      out[#out + 1] = "      dex.alphabeticalOrder = dex.alphabeticalOrder or {}"
      out[#out + 1] = ""
      out[#out + 1] = "      local inNew, inAZ = {}, {}"
      out[#out + 1] = "      for _, id in ipairs(dex.newOrder) do inNew[id] = true end"
      out[#out + 1] = "      for _, id in ipairs(dex.alphabeticalOrder) do inAZ[id] = true end"
      out[#out + 1] = ""
      out[#out + 1] = "      for id, patch in pairs(_dex) do"
      out[#out + 1] = "        local row = dex.entries[id] or {}"
      out[#out + 1] = "        for k, v in pairs(patch) do row[k] = v end"
      out[#out + 1] = "        dex.entries[id] = row"
      out[#out + 1] = ""
      out[#out + 1] = "        if not inNew[id] then"
      out[#out + 1] = "          dex.newOrder[#dex.newOrder + 1] = id"
      out[#out + 1] = "          inNew[id] = true"
      out[#out + 1] = "        end"
      out[#out + 1] = "        if not inAZ[id] then"
      out[#out + 1] = "          dex.alphabeticalOrder[#dex.alphabeticalOrder + 1] = id"
      out[#out + 1] = "          inAZ[id] = true"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = ""
      out[#out + 1] = "      table.sort(dex.alphabeticalOrder)"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Custom move effects before moves so f.id("move_effects") resolves.
  local meIds = {}
  for eid in pairs(project.moveEffects or {}) do meIds[#meIds + 1] = eid end
  table.sort(meIds)
  for _, eid in ipairs(meIds) do
    local chunk = emitMoveEffectRegister(project.moveEffects[eid], gen2)
    if chunk and chunk ~= "" then
      out[#out + 1] = chunk
      out[#out + 1] = ""
    end
  end

  local mvIds = {}
  for mid in pairs(project.moves or {}) do mvIds[#mvIds + 1] = mid end
  table.sort(mvIds)
  local baseMoves = baseData.moves or {}
  for _, mid in ipairs(mvIds) do
    local raw = project.moves[mid]
    local rec = shapeMoveForEmit(stripEditorFields(raw), gen2)
    rec.id = rec.id or mid
    local verb = emitVerb(raw)
    local payload = rec
    local skip = false
    if verb == "patch" then
      local base = baseMoves[mid]
      if gen2 and type(base) == "table" then
        base = shapeMoveForEmit(stripEditorFields(base), true)
      end
      local diff = diffAgainstBase(base, rec)
      if not diff then
        skip = true -- identical to vanilla; no-op
      else
        payload = diff
      end
    end
    if not skip then
      out[#out + 1] = string.format("  mod.content.moves:%s(%q, %s)",
        verb, mid, emitTableLiteral(payload, 1))
      out[#out + 1] = ""
    end
  end

  -- Gen1: one record per moveAnim / subanim:N / tilesheet:N.
  -- Gold: patch top-level buckets (moves/scripts/ids/objects/gfx/…).
  if gen2 then
    -- stripEditorFields only keeps string keys — scripts/framesets are arrays.
    local function cleanBaEntry(v)
      if type(v) ~= "table" then return v end
      if v[1] ~= nil then
        local outRows = {}
        for i, row in ipairs(v) do
          if type(row) == "table" then
            local copy = {}
            for j = 1, #row do copy[j] = row[j] end
            outRows[i] = copy
          else
            outRows[i] = row
          end
        end
        return outRows
      end
      return stripEditorFields(v)
    end
    local GEN2_BA = {
      "moves", "scripts", "ids", "objects", "gfx", "framesets", "oamsets",
    }
    local ba = project.battle_anims or {}
    for _, bucket in ipairs(GEN2_BA) do
      local patch = ba[bucket]
      if type(patch) == "table" then
        local clean = {}
        local n = 0
        for k, v in pairs(patch) do
          if type(k) == "string" and k:sub(1, 1) ~= "_" then
            if type(v) == "table" then
              clean[k] = cleanBaEntry(v)
            elseif v ~= nil and v ~= "" then
              clean[k] = v
            end
            n = n + 1
          end
        end
        if n > 0 then
          out[#out + 1] = string.format(
            "  mod.content.battle_anims:patch(%q, %s)",
            bucket, rewriteModPaths(emitTableLiteral(clean, 1)))
          out[#out + 1] = ""
        end
      end
    end
  else
    local baIds = {}
    for bid in pairs(project.battle_anims or {}) do baIds[#baIds + 1] = bid end
    table.sort(baIds)
    for _, bid in ipairs(baIds) do
      local raw = project.battle_anims[bid]
      local rec = stripEditorFields(raw)
      local verb = emitVerb(raw)
      out[#out + 1] = string.format("  mod.content.battle_anims:%s(%q, %s)",
        verb, bid, rewriteModPaths(emitTableLiteral(rec, 1)))
      out[#out + 1] = ""
    end
  end

  local iIds = {}
  for iid in pairs(project.items or {}) do iIds[#iIds + 1] = iid end
  table.sort(iIds)
  local NEEDS_TARGET = {
    heal = true, max_heal = true, full_restore = true, status = true,
    revive = true, max_revive = true, vitamin = true, rare_candy = true,
    pp_restore = true, pp_up = true, machine = true, stone = true,
  }
  local EMIT_EFFECT = {
    heal = true, max_heal = true, full_restore = true, status = true,
    revive = true, max_revive = true, vitamin = true, rare_candy = true,
    pp_restore = true, pp_up = true, x_item = true, flute = true, key = true,
  }

  for _, iid in ipairs(iIds) do
    local raw = project.items[iid]
    local tmpl = raw.effectTemplate or (raw._isNew == false and "none" or "heal")
    if gen2 then
      -- Gold: no Gen1 item_effects use() shape. Balls use multiplier.
      if tmpl == "ball" then
        local ballId = raw.ball or iid
        local mult = raw.ballMultiplier
        if raw.ballAutoCatch or mult == math.huge then
          out[#out + 1] = string.format([[
  mod.content.balls:register(%q, {
    randMax = 255, multiplier = math.huge,
  })]], ballId)
        else
          out[#out + 1] = string.format([[
  mod.content.balls:register(%q, {
    randMax = 255, multiplier = %s,
  })]], ballId, tostring(tonumber(mult) or 1))
        end
        out[#out + 1] = ""
      end
      local rec = shapeItemForEmit(stripEditorFields(raw), true)
      rec.id = rec.id or iid
      if tmpl == "key" then
        rec.canToss = false
        rec.pocket = rec.pocket or "KEY_ITEM"
        rec.pocketId = POCKET_IDS.KEY_ITEM
      end
      if tmpl == "ball" then
        rec.pocket = rec.pocket or "BALL"
        rec.pocketId = POCKET_IDS.BALL
      end
      if tmpl == "machine" then
        rec.pocket = rec.pocket or "TM_HM"
        rec.pocketId = POCKET_IDS.TM_HM
      end
      local verb = emitVerb(raw)
      out[#out + 1] = string.format("  mod.content.items:%s(%q, %s)",
        verb, iid, rewriteModPaths(emitTableLiteral(rec, 1)))
      out[#out + 1] = ""
    else
      if tmpl == "ball" then
        local ballId = raw.ball or iid
        out[#out + 1] = string.format([[
  mod.content.balls:register(%q, {
    randMax = %d, hpFactor = %d, wobbleFactor = %d, autoCatch = %s,
    tossAnim = "TOSS_ANIM",
  })]], ballId,
          tonumber(raw.ballRandMax) or 255,
          tonumber(raw.ballHpFactor) or 12,
          tonumber(raw.ballWobble) or 255,
          raw.ballAutoCatch and "true" or "false")
        out[#out + 1] = ""
      elseif EMIT_EFFECT[tmpl] then
        local chunk = emitEffectRegister(raw)
        if chunk and chunk ~= "" then
          out[#out + 1] = chunk
          out[#out + 1] = ""
        end
      end
      local rec = stripEditorFields(raw)
      rec.id = rec.id or iid
      if EMIT_EFFECT[tmpl] or tmpl == "custom" then
        rec.effect = raw.effect or effectIdFor(raw)
      end
      if NEEDS_TARGET[tmpl] then
        rec.needsTarget = true
      end
      if tmpl == "ball" then
        rec.ball = raw.ball or iid
      end
      if tmpl == "key" then
        rec.tossable = false
      end
      if tmpl == "x_item" then
        rec.needsTarget = false
      end
      local verb = emitVerb(raw)
      out[#out + 1] = string.format("  mod.content.items:%s(%q, %s)",
        verb, iid, emitTableLiteral(rec, 1))
      out[#out + 1] = ""
    end
  end
  require("LegacyEvolutionItems").emit(project, gen2, ModWriter.encodeLua, out)
  local delI = {}
  for iid in pairs((project.deleted and project.deleted.items) or {}) do
    delI[#delI + 1] = iid
  end
  table.sort(delI)
  for _, iid in ipairs(delI) do
    out[#out + 1] = string.format("  mod.content.items:remove(%q)", iid)
    out[#out + 1] = ""
  end

  -- Gold: object.pokemon is editor-only. World A-press needs scriptKey
  -- loadwildmon, so bind those scripts before maps are emitted.
  if gen2 then
    ModWriter.applyGen2FixedWildBinds(project, baseData)
  end

  local mIds = {}
  for mid in pairs(project.maps or {}) do mIds[#mIds + 1] = mid end
  table.sort(mIds)
  local gen2Grass, gen2Water = {}, {}
  for _, mid in ipairs(mIds) do
    local raw = project.maps[mid]
    local rec = stripEditorFields(raw)
    -- Encounters are emitted separately (Gen2: by kind; Gen1: by map).
    rec.encounters = nil
    rec.superRod = nil
    rec.id = rec.id or mid
    local vanillaMaps = type(baseData._vanillaMapIds) == "table"
      and baseData._vanillaMapIds
    local verb = catalogVerb(raw, mid, vanillaMaps)
    rec = shapeMapForEmit(rec, gen2, verb)
    out[#out + 1] = "  do (function()"
    out[#out + 1] = string.format("  mod.content.maps:%s(%q, %s)",
      verb, mid, rewriteModPaths(emitTableLiteral(rec, 1)))
    out[#out + 1] = "  end)() end"
    out[#out + 1] = ""
    if not gen2 and raw.encounters then
      local everb = verb
      out[#out + 1] = string.format("  mod.content.encounters:%s(%q, %s)",
        everb, mid, emitTableLiteral(raw.encounters, 1))
      out[#out + 1] = ""
    elseif gen2 and type(raw.encounters) == "table" then
      if raw.encounters.grass then gen2Grass[mid] = raw.encounters.grass end
      if raw.encounters.water then gen2Water[mid] = raw.encounters.water end
    end
  end
  if gen2 then
    if next(gen2Grass) then
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "grass", emitTableLiteral(gen2Grass, 1))
      out[#out + 1] = ""
    end
    if next(gen2Water) then
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "water", emitTableLiteral(gen2Water, 1))
      out[#out + 1] = ""
    end
    -- Gen 2 fishing groups. A time-of-day edit also rewrites the day/night
    -- pair stored on every rod slot that points at that group, because the
    -- battle lookup uses the slot's pair before the shared table.
    local function copyFishRows(rows)
      local outRows = {}
      for i, row in ipairs(rows or {}) do
        local slot = {}
        if type(row) == "table" then
          for key, value in pairs(row) do
            if type(value) == "table" then
              slot[key] = { species = value.species, level = value.level }
            else
              slot[key] = value
            end
          end
        end
        outRows[i] = slot
      end
      return outRows
    end
    local function copyFishGroup(group)
      local copy = {}
      if type(group) ~= "table" then return copy end
      for key, value in pairs(group) do
        if key == "old" or key == "good" or key == "super" then
          copy[key] = copyFishRows(value)
        else
          copy[key] = value
        end
      end
      return copy
    end
    local fishGroups = {}
    for id, group in pairs(project.fishGroups or {}) do
      fishGroups[id] = copyFishGroup(group)
    end
    local timeEdits = project.timeFishGroups
    if type(timeEdits) == "table" and next(timeEdits) then
      local root = baseData and (baseData.gen2Encounters or baseData.encounters) or {}
      local vanilla = (type(root) == "table" and root.fishGroups) or {}
      for id, group in pairs(vanilla) do
        if fishGroups[id] == nil then fishGroups[id] = copyFishGroup(group) end
      end
      local function edited(index)
        return timeEdits[index] or timeEdits[tostring(index)]
      end
      local drop = {}
      for id, group in pairs(fishGroups) do
        local used = project.fishGroups and project.fishGroups[id] ~= nil
        for _, rod in ipairs({ "old", "good", "super" }) do
          for _, row in ipairs(group[rod] or {}) do
            local tg = edited(row.timeGroup)
            if type(tg) == "table" then
              if type(tg.day) == "table" then
                row.day = { species = tg.day.species, level = tg.day.level }
              end
              if type(tg.nite) == "table" then
                row.nite = { species = tg.nite.species, level = tg.nite.level }
              end
              used = true
            end
          end
        end
        if not used then drop[#drop + 1] = id end
      end
      for _, id in ipairs(drop) do fishGroups[id] = nil end
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "timeFishGroups", emitTableLiteral(timeEdits, 1))
      out[#out + 1] = ""
    end
    if next(fishGroups) then
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "fishGroups", emitTableLiteral(fishGroups, 1))
      out[#out + 1] = ""
    end
    if next(project.treeSets or {}) then
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "treeSets", emitTableLiteral(project.treeSets, 1))
      out[#out + 1] = ""
    end
    if next(project.trees or {}) then
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "trees", emitTableLiteral(project.trees, 1))
      out[#out + 1] = ""
    end
    if next(project.rocks or {}) then
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "rocks", emitTableLiteral(project.rocks, 1))
      out[#out + 1] = ""
    end
    -- Gen 2 Bug-Catching Contest. override replaces the list; patch would
    -- append rows onto the vanilla pool.
    if type(project.bugContest) == "table" and #project.bugContest > 0 then
      out[#out + 1] = string.format(
        "  mod.content.encounters:override(%q, %s)",
        "bugContest", emitTableLiteral(project.bugContest, 1))
      out[#out + 1] = ""
    end
    if type(project.bugContestRules) == "table"
        or (type(project.bugContestants) == "table" and #project.bugContestants > 0) then
      out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "    local BugContest = require(\"src.core.gen2.BugContest\")"
      if type(project.bugContestRules) == "table" then
        local balls = math.max(1, math.min(99, tonumber(project.bugContestRules.balls) or 20))
        local minutes = math.max(1, math.min(99, tonumber(project.bugContestRules.minutes) or 20))
        out[#out + 1] = string.format("    BugContest.BALLS = %d", balls)
        out[#out + 1] = string.format("    BugContest.MINUTES = %d", minutes)
        local scoreFields = {
          { "hpMult", "HP_MULT", 0, 255 },
          { "statAdd", "STAT_ADD", 0, 255 },
          { "itemBonus", "ITEM_BONUS", 0, 255 },
          { "hpDiv", "HP_DIV", 0, 256 },
          { "scoreBump", "SCORE_BUMP", 0, 256 },
          { "dvDef", "DV_DEF", 0, 255 },
          { "dvAtk", "DV_ATK", 0, 255 },
          { "dvSpc", "DV_SPC", 0, 255 },
          { "dvSpd", "DV_SPD", 0, 255 },
          { "tallRate", "ENCOUNTER_RATE_SUPER_TALL", 0, 256 },
          { "grassRate", "ENCOUNTER_RATE_GRASS", 0, 256 },
          { "chooseLimit", "CHOOSE_LIMIT", 1, 256 },
          { "chooseDiv", "CHOOSE_DIV", 1, 256 },
        }
        for _, row in ipairs(scoreFields) do
          local n = tonumber(project.bugContestRules[row[1]])
          if n ~= nil then
            n = math.max(row[3], math.min(row[4], math.floor(n)))
            out[#out + 1] = string.format("    BugContest.%s = %d", row[2], n)
          end
        end
      end
      if type(project.bugContestants) == "table" and #project.bugContestants > 0 then
        out[#out + 1] = "    BugContest.CONTESTANTS = "
          .. emitTableLiteral(project.bugContestants, 2)
      end
      out[#out + 1] = "  end)"
      out[#out + 1] = ""
    end
    -- Gen 2 roaming beasts. Same override: the lists are ordered, and a
    -- patch would append onto the vanilla roster and route table.
    if type(project.roamMons) == "table" and #project.roamMons > 0 then
      out[#out + 1] = string.format(
        "  mod.content.encounters:override(%q, %s)",
        "roamMons", emitTableLiteral(project.roamMons, 1))
      out[#out + 1] = ""
    end
    if type(project.roamMaps) == "table" and #project.roamMaps > 0 then
      out[#out + 1] = string.format(
        "  mod.content.encounters:override(%q, %s)",
        "roamMaps", emitTableLiteral(project.roamMaps, 1))
      out[#out + 1] = ""
    end
    -- Swarm rows merge by map. false removes a vanilla row.
    local function emitSwarm(key, bucket)
      if type(bucket) ~= "table" then return end
      local data, deletes = {}, {}
      for mapId, row in pairs(bucket) do
        if row == false then deletes[#deletes + 1] = mapId
        elseif type(row) == "table" then data[mapId] = row end
      end
      if next(data) then
        out[#out + 1] = string.format(
          "  mod.content.encounters:patch(%q, %s)",
          key, emitTableLiteral(data, 1))
        out[#out + 1] = ""
      end
      table.sort(deletes)
      for _, mapId in ipairs(deletes) do
        out[#out + 1] = string.format(
          "  mod.content.encounters:patch(%q, { [%q] = mod.DELETE })",
          key, mapId)
        out[#out + 1] = ""
      end
    end
    emitSwarm("swarmGrass", project.swarmGrass)
    emitSwarm("swarmWater", project.swarmWater)
    if type(project.fishSwarmGroups) == "table" then
      local swaps = {}
      for _, row in ipairs(project.fishSwarmGroups) do
        if type(row) == "table" then
          local flag = math.floor(tonumber(row.flag) or -1)
          local from = type(row.from) == "string" and row.from or ""
          local to = type(row.to) == "string" and row.to or ""
          if flag >= 0 and flag <= 255 and from ~= "" and to ~= "" then
            swaps[flag] = swaps[flag] or {}
            swaps[flag][from] = to
          end
        end
      end
      out[#out + 1] = string.format(
        "  mod.content.encounters:override(%q, %s)",
        "fishSwarmGroups", emitTableLiteral(swaps, 1))
      out[#out + 1] = ""
    end
    if Generation.isCrystal({ version = project.game or project.version })
        and type(project.treeMonsAsleep) == "table"
        and next(project.treeMonsAsleep) then
      out[#out + 1] = string.format(
        "  mod.content.encounters:patch(%q, %s)",
        "treeMonsAsleep", emitTableLiteral(project.treeMonsAsleep, 1))
      out[#out + 1] = ""
    end
    if Generation.isCrystal({ version = project.game or project.version })
        and tonumber(project.treeSleepTurns) then
      local turns = math.max(0, math.min(255, math.floor(tonumber(project.treeSleepTurns))))
      out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "    require(\"src.battle.gen2.Encounter\").TREEMON_SLEEP_TURNS = " .. turns
      out[#out + 1] = "  end)"
      out[#out + 1] = ""
    end
  end

  -- Super Rod / fishing are Gen1 field registries (gated on Gold).
  if not gen2 then
    local superRod = {}
    local superRodDelete = {}
    for _, mid in ipairs(mIds) do
      local slots = project.maps[mid] and project.maps[mid].superRod
      if type(slots) == "table" then
        if #slots == 0 then
          superRodDelete[#superRodDelete + 1] = mid
        else
          local clean = {}
          for i, slot in ipairs(slots) do
            clean[i] = { level = slot.level, species = slot.species }
          end
          superRod[mid] = clean
        end
      end
    end
    if next(superRod) then
      out[#out + 1] = string.format(
        "  mod.content.field:patch(%q, %s)",
        "superRod", emitTableLiteral(superRod, 1))
      out[#out + 1] = ""
    end
    table.sort(superRodDelete)
    for _, mid in ipairs(superRodDelete) do
      out[#out + 1] = string.format(
        "  mod.content.field:patch(%q, { [%q] = mod.DELETE })",
        "superRod", mid)
      out[#out + 1] = ""
    end

    if type(project.fishing) == "table" and next(project.fishing) then
      out[#out + 1] = string.format(
        "  mod.content.field:patch(%q, %s)",
        "fishing", emitTableLiteral(project.fishing, 1))
      out[#out + 1] = ""
    end
  end

  -- text strings (_LABEL -> string); override so vanilla labels replace cleanly
  local textIds = {}
  for tid in pairs(project.text or {}) do textIds[#textIds + 1] = tid end
  table.sort(textIds)
  local textChunk = 0
  for _, tid in ipairs(textIds) do
    local body = project.text[tid]
    if type(body) == "string" and body ~= "" then
      if textChunk == 0 then out[#out + 1] = "  do (function()" end
      textChunk = textChunk + 1
      out[#out + 1] = string.format("  mod.content.text:override(%q, %s)",
        tid, escapeStr(body))
      if textChunk >= 40 then
        out[#out + 1] = "  end)() end"
        textChunk = 0
      end
    end
  end
  if textChunk > 0 then out[#out + 1] = "  end)() end" end
  if #textIds > 0 then out[#out + 1] = "" end

  -- Gold overworld scripts (scriptKey → opcode rows). No content.scripts
  -- registry (ALIASES scripts→map_scripts); merge into data.scripts on load.
  -- Recompile scriptSteps bags first so Save never ships stale opcodes.
  local goldMapHooksIndex = {}
  if gen2 then
    local Gen2Talk = require("Gen2Talk")
    goldMapHooksIndex = ModWriter.commitGoldMapHooks(project)
    ModWriter.applySpecialEncounterBindsGold(project)
    Gen2Talk.commitAllSteps({ project = project, data = baseData })
  end
  if gen2 and type(project.scripts) == "table" and next(project.scripts) then
    local skIds = {}
    for sk in pairs(project.scripts) do
      if type(sk) == "string" and sk ~= "" then skIds[#skIds + 1] = sk end
    end
    table.sort(skIds)
    if #skIds > 0 then
      local clean = {}
      for _, sk in ipairs(skIds) do
        local cmds = project.scripts[sk]
        if type(cmds) == "table" then clean[sk] = cmds end
      end
      out[#out + 1] = "  -- Gold talk scripts (editor-placed NPCs / signs)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _scripts = "
        .. rewriteModPaths(emitTableLiteral(clean, 1))
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local scripts = data.gen2Scripts or data.scripts or {}"
      out[#out + 1] = "      data.gen2Scripts = scripts"
      out[#out + 1] = "      data.scripts = scripts"
      out[#out + 1] = "      for k, v in pairs(_scripts) do"
      out[#out + 1] = "        scripts[k] = v"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if gen2 and type(project.movements) == "table" and next(project.movements) then
    out[#out + 1] = "  -- Gold applymovement streams from Map Builder paths"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local _moves = "
      .. rewriteModPaths(emitTableLiteral(project.movements, 1))
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
    out[#out + 1] = "      local data = ev and ev.data"
    out[#out + 1] = "      if type(data) ~= \"table\" then return end"
    out[#out + 1] = "      local scripts = data.gen2Scripts or data.scripts or {}"
    out[#out + 1] = "      scripts.movements = scripts.movements or {}"
    out[#out + 1] = "      for k, v in pairs(_moves) do scripts.movements[k] = v end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  -- Gold map hooks (map.entered / world.stepped / battle.ended → vm:start)
  if gen2 and next(goldMapHooksIndex) then
    out[#out + 1] = "  -- Gold map hooks (map.entered / world.stepped / battle.ended → vm:start)"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local hooks = "
      .. rewriteModPaths(emitTableLiteral(goldMapHooksIndex, 1))
    out[#out + 1] = "    mod.events:on(\"map.entered\", function(ev)"
    out[#out + 1] = "      local h = ev and hooks[ev.mapId]"
    out[#out + 1] = "      if not (h and h.onEnter) then return end"
    out[#out + 1] = "      local ow = mod.world and mod.world:overworld and mod.world:overworld()"
    out[#out + 1] = "      if ow and ow.vm then ow.vm:start(h.onEnter) end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "    mod.events:on(\"world.stepped\", function(ev)"
    out[#out + 1] = "      local h = ev and hooks[ev.mapId]"
    out[#out + 1] = "      if not (h and h.onStep) then return end"
    out[#out + 1] = "      for _, c in ipairs(h.onStep) do"
    out[#out + 1] = "        if c.x == ev.x and c.y == ev.y then"
    out[#out + 1] = "          local ow = mod.world and mod.world:overworld and mod.world:overworld()"
    out[#out + 1] = "          if ow and ow.vm then ow.vm:start(c.key) end"
    out[#out + 1] = "          return"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "    mod.events:on(\"battle.ended\", function(ev)"
    out[#out + 1] = "      if not ev or (ev.result ~= \"win\" and ev.result ~= \"caught\") then return end"
    out[#out + 1] = "      local ow = mod.world and mod.world:overworld and mod.world:overworld()"
    out[#out + 1] = "      if not (ow and ow.map and ow.vm) then return end"
    out[#out + 1] = "      local h = hooks[ow.map.id]"
    out[#out + 1] = "      if h and h.onVictory then ow.vm:start(h.onVictory) end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  -- text_pointers keyed by map label (Gen1 only; Gold text ids ARE pointers)
  if not gen2 then
    local ptrLabels = {}
    for lbl in pairs(project.text_pointers or {}) do ptrLabels[#ptrLabels + 1] = lbl end
    table.sort(ptrLabels)
    for _, lbl in ipairs(ptrLabels) do
      local ptrs = project.text_pointers[lbl]
      if type(ptrs) == "table" and next(ptrs) then
        out[#out + 1] = string.format(
          "  mod.content.text_pointers:patch(%q, %s)",
          lbl, emitTableLiteral(ptrs, 1))
        out[#out + 1] = ""
      end
    end
  end

  if type(project.sellRules) == "table" and project.sellRules.div ~= nil then
    local div = math.floor(tonumber(project.sellRules.div) or 2)
    if div < 1 then div = 1 end
    if div > 16 then div = 16 end
    local target = gen2 and "src.ui.gen2.MartMenu" or "src.ui.ShopMenu"
    out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "    require(\"" .. target .. "\").SELL_DIV = " .. div
    out[#out + 1] = "  end)"
    out[#out + 1] = ""
  end

  -- Gen 2 Poké Mart shelves live on data.gen2Marts.lists (1-based, mart id 0..33).
  -- There is no mod.content.marts registry.
  if gen2 then
    local MART_ORDER = {
      "MART_CHERRYGROVE", "MART_CHERRYGROVE_DEX", "MART_VIOLET", "MART_AZALEA",
      "MART_CIANWOOD", "MART_GOLDENROD_2F_1", "MART_GOLDENROD_2F_2",
      "MART_GOLDENROD_3F", "MART_GOLDENROD_4F", "MART_GOLDENROD_5F_1",
      "MART_GOLDENROD_5F_2", "MART_GOLDENROD_5F_3", "MART_GOLDENROD_5F_4",
      "MART_OLIVINE", "MART_ECRUTEAK", "MART_MAHOGANY_1", "MART_MAHOGANY_2",
      "MART_BLACKTHORN", "MART_VIRIDIAN", "MART_PEWTER", "MART_CERULEAN",
      "MART_LAVENDER", "MART_VERMILION", "MART_CELADON_2F_1", "MART_CELADON_2F_2",
      "MART_CELADON_3F", "MART_CELADON_4F", "MART_CELADON_5F_1", "MART_CELADON_5F_2",
      "MART_FUCHSIA", "MART_SAFFRON", "MART_MT_MOON", "MART_INDIGO_PLATEAU",
      "MART_UNDERGROUND",
    }
    local nameToIndex = {}
    for i, name in ipairs(MART_ORDER) do nameToIndex[name] = i - 1 end
    local lists = {}
    for mid, stock in pairs(project.marts or {}) do
      if type(stock) == "table" then
        local idx
        if type(mid) == "number" then
          idx = mid
        elseif nameToIndex[mid] then
          idx = nameToIndex[mid]
        else
          local n = tostring(mid):match("^MART_PM_(%d+)$")
          if n then idx = tonumber(n) - 1 end
        end
        if idx and idx >= 0 and idx <= 33 then
          lists[idx + 1] = stock
        end
      end
    end
    if next(lists) then
      out[#out + 1] = "  do (function()"
      out[#out + 1] = "    local _lists = " .. emitTableLiteral(lists, 2)
      out[#out + 1] = [[    mod.events:on("mods.loaded", function(ev)
      local data = ev and ev.data
      if type(data) ~= "table" then return end
      local marts = data.gen2Marts
      if type(marts) ~= "table" then
        marts = { lists = {} }
        data.gen2Marts = marts
      end
      local dest = marts.lists
      if type(dest) ~= "table" then dest = marts end
      for i, stock in pairs(_lists) do dest[i] = stock end
    end)]]
      out[#out + 1] = "  end)() end"
      out[#out + 1] = ""
    end
  end

  -- trainers
  -- Vanilla slots are { level, species }. Optional moves / dvs / statExp
  -- overwrite learnset moves and constants.trainerDvs when present (BattleState).
  local function sanitizeTrainerPartySlot(mon)
    local slot = {
      level = math.max(1, math.min(100, tonumber(mon.level) or 5)),
      species = tostring(mon.species or "PIDGEY"),
    }
    if type(mon.item) == "string" and mon.item ~= "" then
      slot.item = mon.item
    end
    if type(mon.moves) == "table" and #mon.moves > 0 then
      local moves = {}
      for i = 1, math.min(4, #mon.moves) do
        local mid = mon.moves[i]
        if type(mid) == "string" and mid ~= "" then
          moves[#moves + 1] = mid
        end
      end
      if #moves > 0 then slot.moves = moves end
    end
    if type(mon.dvs) == "table" then
      local dvs, any = {}, false
      for _, k in ipairs({ "attack", "defense", "speed", "special", "hp" }) do
        local n = tonumber(mon.dvs[k])
        if n ~= nil then
          dvs[k] = math.max(0, math.min(15, math.floor(n)))
          any = true
        end
      end
      if any then slot.dvs = dvs end
    end
    if type(mon.statExp) == "table" then
      local se, any = {}, false
      for _, k in ipairs({ "hp", "attack", "defense", "speed", "special" }) do
        local n = tonumber(mon.statExp[k])
        if n ~= nil then
          se[k] = math.max(0, math.min(65535, math.floor(n)))
          any = true
        end
      end
      if any then slot.statExp = se end
    end
    return slot
  end
  local function sanitizeTrainerParties(rec)
    if type(rec) ~= "table" or type(rec.parties) ~= "table" then return rec end
    local parties = {}
    for pi, party in ipairs(rec.parties) do
      local slot = {}
      if type(party) == "table" then
        for mi, mon in ipairs(party) do
          if type(mon) == "table" then
            slot[mi] = sanitizeTrainerPartySlot(mon)
          end
        end
      end
      parties[pi] = slot
    end
    rec.parties = parties
    return rec
  end
  local trIds = {}
  for tid in pairs(project.trainers or {}) do trIds[#trIds + 1] = tid end
  table.sort(trIds)
  local trainerThemes = {}
  local trainerTrueColor = {}
  for _, tid in ipairs(trIds) do
    local raw = project.trainers[tid]
    local rec = shapeTrainerForEmit(
      sanitizeTrainerParties(stripEditorFields(raw)), gen2)
    rec.id = rec.id or tid
    local verb = emitVerb(raw)
    local lit = rewriteModPaths(emitTableLiteral(rec, 1))
    out[#out + 1] = string.format("  mod.content.trainers:%s(%q, %s)",
      verb, tid, lit)
    out[#out + 1] = ""
    if (not gen2) and type(raw.battleTheme) == "string" and raw.battleTheme ~= "" then
      trainerThemes[#trainerThemes + 1] = { tid, raw.battleTheme }
    end
    if raw.trueColor then
      trainerTrueColor[#trainerTrueColor + 1] = tid
    end
  end
  local delT = {}
  for tid in pairs((project.deleted and project.deleted.trainers) or {}) do
    delT[#delT + 1] = tid
  end
  table.sort(delT)
  for _, tid in ipairs(delT) do
    out[#out + 1] = string.format("  mod.content.trainers:remove(%q)", tid)
    out[#out + 1] = ""
  end

  -- Gold class frontpics (editor stores override on project.trainers[id].pic).
  if gen2 then
    local picPatch = {}
    for _, tid in ipairs(trIds) do
      local raw = project.trainers[tid]
      if type(raw) == "table" and type(raw.pic) == "string" and raw.pic ~= "" then
        picPatch[tid] = raw.pic
      end
    end
    if next(picPatch) then
      local lit = rewriteModPaths(emitTableLiteral(picPatch, 1))
      out[#out + 1] = "  -- Gold trainer class pics → gen2MenuGfx.battleHud.trainerPics"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _pics = " .. lit
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local gfx = data.gen2MenuGfx or data.menu_gfx"
      out[#out + 1] = "      if type(gfx) ~= \"table\" then"
      out[#out + 1] = "        gfx = {}; data.gen2MenuGfx = gfx; data.menu_gfx = gfx"
      out[#out + 1] = "      end"
      out[#out + 1] = "      gfx.battleHud = gfx.battleHud or {}"
      out[#out + 1] = "      gfx.battleHud.trainerPics = gfx.battleHud.trainerPics or {}"
      out[#out + 1] = "      for classId, path in pairs(_pics) do"
      out[#out + 1] = "        gfx.battleHud.trainerPics[classId] = path"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Stock Gen1Recomp keeps battleTheme / trainer trueColor in the schema but
  -- does not apply them yet. Emit hooks so mods work without patching the game.
  if #trainerThemes > 0 or #trainerTrueColor > 0 then
    out[#out + 1] = "  -- Trainer Theme / TrueColor (stock Gen1Recomp workarounds)"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local themes = {"
    for _, pair in ipairs(trainerThemes) do
      out[#out + 1] = string.format("      [%q] = %q,", pair[1], pair[2])
    end
    out[#out + 1] = "    }"
    out[#out + 1] = "    local trueColor = {"
    for _, tid in ipairs(trainerTrueColor) do
      out[#out + 1] = string.format("      [%q] = true,", tid)
    end
    out[#out + 1] = "    }"
    out[#out + 1] = "    local pendingClass = nil"
    out[#out + 1] = "    mod.hooks:wrap(\"trainer.party\", function(next, class, idx, party)"
    out[#out + 1] = "      pendingClass = class"
    out[#out + 1] = "      return next(class, idx, party)"
    out[#out + 1] = "    end)"
    out[#out + 1] = "    mod.hooks:wrap(\"music.select\", function(next, chosen, ctx)"
    out[#out + 1] = "      if not (ctx and ctx.reason == \"battle\") then"
    out[#out + 1] = "        return next(chosen, ctx)"
    out[#out + 1] = "      end"
    out[#out + 1] = "      if ctx.kind == \"wild\" then"
    out[#out + 1] = "        pendingClass = nil"
    out[#out + 1] = "        return next(chosen, ctx)"
    out[#out + 1] = "      end"
    out[#out + 1] = "      local song = pendingClass and themes[pendingClass]"
    out[#out + 1] = "      if song then return next(song, ctx) end"
    out[#out + 1] = "      return next(chosen, ctx)"
    out[#out + 1] = "    end)"
    out[#out + 1] = "    mod.events:on(\"battle.started\", function(ev)"
    out[#out + 1] = "      local class = pendingClass"
    out[#out + 1] = "      pendingClass = nil"
    out[#out + 1] = "      local b = ev and ev.battle"
    out[#out + 1] = "      local id = (ev and ev.trainerId) or class"
    out[#out + 1] = "      if not (b and id) then return end"
    out[#out + 1] = "      if trueColor[id] then"
    out[#out + 1] = "        local tr = b.trainer"
    out[#out + 1] = "        local path = tr and tr.pic"
    out[#out + 1] = "        if type(path) == \"string\" and path ~= \"\" then"
    out[#out + 1] = "          local Assets = require(\"src.render.Assets\")"
    out[#out + 1] = "          local ok, data = pcall(Assets.imageData, path)"
    out[#out + 1] = "          if ok and data then"
    out[#out + 1] = "            b.trainerPic = love.graphics.newImage(data)"
    out[#out + 1] = "          end"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      local song = themes[id]"
    out[#out + 1] = "      if song and b.data then"
    out[#out + 1] = "        require(\"src.core.Music\").play(b.data, song, true, {"
    out[#out + 1] = "          reason = \"battle\", kind = \"trainer\", trainerId = id,"
    out[#out + 1] = "        })"
    out[#out + 1] = "      end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  -- Stock Gen1 engines ignore slot.dvs / slot.statExp even when schema accepts
  -- them. Re-apply from the merged trainer party once the battle object exists.
  -- Gen2: skip — Gen1 battle shape (oppClass / Stats) and src.pokemon.Stats.
  if (not gen2) and ModWriter.trainerPartyHasStatOverrides(project) then
    out[#out + 1] = "  -- Apply trainer party DVs / Stat Exp on stock Gen1Recomp"
    out[#out + 1] = "  mod.events:on(\"battle.started\", function(ev)"
    out[#out + 1] = "    local b = ev and ev.battle"
    out[#out + 1] = "    if not (b and b.kind == \"trainer\" and type(b.enemyParty) == \"table\") then"
    out[#out + 1] = "      return"
    out[#out + 1] = "    end"
    out[#out + 1] = "    local class = b.oppClass"
    out[#out + 1] = "    local data = b.game and b.game.data"
    out[#out + 1] = "    local tr = data and data.trainers and data.trainers[class]"
    out[#out + 1] = "    local party = tr and tr.parties and tr.parties[b.partyIndex or 1]"
    out[#out + 1] = "    if type(party) ~= \"table\" then return end"
    out[#out + 1] = "    local Stats = require(\"src.pokemon.Stats\")"
    out[#out + 1] = "    for i, mon in ipairs(b.enemyParty) do"
    out[#out + 1] = "      local slot = party[i]"
    out[#out + 1] = "      if mon and type(slot) == \"table\""
    out[#out + 1] = "          and (type(slot.dvs) == \"table\" or type(slot.statExp) == \"table\") then"
    out[#out + 1] = "        local dvs = mon.dvs"
    out[#out + 1] = "        if type(slot.dvs) == \"table\" then"
    out[#out + 1] = "          dvs = {"
    out[#out + 1] = "            attack = tonumber(slot.dvs.attack) or 0,"
    out[#out + 1] = "            defense = tonumber(slot.dvs.defense) or 0,"
    out[#out + 1] = "            speed = tonumber(slot.dvs.speed) or 0,"
    out[#out + 1] = "            special = tonumber(slot.dvs.special) or 0,"
    out[#out + 1] = "          }"
    out[#out + 1] = "          if slot.dvs.hp ~= nil then"
    out[#out + 1] = "            dvs.hp = tonumber(slot.dvs.hp) or 0"
    out[#out + 1] = "          else"
    out[#out + 1] = "            dvs.hp = (dvs.attack % 2) * 8 + (dvs.defense % 2) * 4"
    out[#out + 1] = "              + (dvs.speed % 2) * 2 + (dvs.special % 2)"
    out[#out + 1] = "          end"
    out[#out + 1] = "          mon.dvs = dvs"
    out[#out + 1] = "        end"
    out[#out + 1] = "        if type(slot.statExp) == \"table\" then"
    out[#out + 1] = "          mon.statExp = {"
    out[#out + 1] = "            hp = tonumber(slot.statExp.hp) or 0,"
    out[#out + 1] = "            attack = tonumber(slot.statExp.attack) or 0,"
    out[#out + 1] = "            defense = tonumber(slot.statExp.defense) or 0,"
    out[#out + 1] = "            speed = tonumber(slot.statExp.speed) or 0,"
    out[#out + 1] = "            special = tonumber(slot.statExp.special) or 0,"
    out[#out + 1] = "          }"
    out[#out + 1] = "        end"
    out[#out + 1] = "        local def = data.pokemon and data.pokemon[mon.species]"
    out[#out + 1] = "        if def then"
    out[#out + 1] = "          mon.stats = Stats.calc(def, mon.level, dvs, mon.statExp)"
    out[#out + 1] = "          mon.hp = mon.stats.hp"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "    end"
    out[#out + 1] = "    if b.enemy and b.enemy.mon then"
    out[#out + 1] = "      b.enemy.curStats = b.enemy.mon.stats"
    out[#out + 1] = "      b.enemy.shownHP = b.enemy.mon.hp"
    out[#out + 1] = "      if b.syncSides then b:syncSides() end"
    out[#out + 1] = "    end"
    out[#out + 1] = "  end)"
    out[#out + 1] = ""
  end

  -- Gold trainer DVs / Stat Exp: Trainers.party hardcodes 9/8/8/8.
  if gen2 and ModWriter.trainerPartyHasStatOverrides(project) then
    out[#out + 1] = "  -- Apply trainer party DVs / Stat Exp (Gold Trainers.party is fixed 9/8/8/8)"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local dataRef"
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
    out[#out + 1] = "      dataRef = ev and ev.data"
    out[#out + 1] = "    end)"
    out[#out + 1] = "    mod.hooks:wrap(\"trainer.party\", function(nxt, class, idx, party)"
    out[#out + 1] = "      party = nxt(class, idx, party) or party"
    out[#out + 1] = "      local data = dataRef or (mod.game and mod.game.data)"
    out[#out + 1] = "      local root = data and (data.gen2Trainers or data.trainers)"
    out[#out + 1] = "      local cls = root and ((root.classes and root.classes[class]) or root[class])"
    out[#out + 1] = "      local named"
    out[#out + 1] = "      if cls and type(cls.trainers) == \"table\" then"
    out[#out + 1] = "        if type(idx) == \"number\" then named = cls.trainers[idx] end"
    out[#out + 1] = "        if not named then"
    out[#out + 1] = "          for _, t in ipairs(cls.trainers) do"
    out[#out + 1] = "            if t and (t.id == idx or t.name == idx or t.index == idx) then"
    out[#out + 1] = "              named = t; break"
    out[#out + 1] = "            end"
    out[#out + 1] = "          end"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      local roster = named and named.party"
    out[#out + 1] = "      if type(party) ~= \"table\" or type(roster) ~= \"table\" then return party end"
    out[#out + 1] = "      local Mon = require(\"src.battle.gen2.Mon\")"
    out[#out + 1] = "      for i, mon in ipairs(party) do"
    out[#out + 1] = "        local slot = roster[i]"
    out[#out + 1] = "        if mon and type(slot) == \"table\" then"
    out[#out + 1] = "          if type(slot.dvs) == \"table\" then"
    out[#out + 1] = "            local dvs = {"
    out[#out + 1] = "              attack = tonumber(slot.dvs.attack) or 0,"
    out[#out + 1] = "              defense = tonumber(slot.dvs.defense) or 0,"
    out[#out + 1] = "              speed = tonumber(slot.dvs.speed) or 0,"
    out[#out + 1] = "              special = tonumber(slot.dvs.special) or 0,"
    out[#out + 1] = "            }"
    out[#out + 1] = "            if slot.dvs.hp ~= nil then"
    out[#out + 1] = "              dvs.hp = tonumber(slot.dvs.hp) or 0"
    out[#out + 1] = "            else"
    out[#out + 1] = "              dvs.hp = (dvs.attack % 2) * 8 + (dvs.defense % 2) * 4"
    out[#out + 1] = "                + (dvs.speed % 2) * 2 + (dvs.special % 2)"
    out[#out + 1] = "            end"
    out[#out + 1] = "            mon.dvs = dvs"
    out[#out + 1] = "            local def = data.pokemon and data.pokemon[mon.species]"
    out[#out + 1] = "            mon.shiny = Mon.isShiny(dvs, { species = mon.species,"
    out[#out + 1] = "              def = def, level = mon.level })"
    out[#out + 1] = "          end"
    out[#out + 1] = "          if type(slot.statExp) == \"table\" then"
    out[#out + 1] = "            mon.statExp = {"
    out[#out + 1] = "              hp = tonumber(slot.statExp.hp) or 0,"
    out[#out + 1] = "              attack = tonumber(slot.statExp.attack) or 0,"
    out[#out + 1] = "              defense = tonumber(slot.statExp.defense) or 0,"
    out[#out + 1] = "              speed = tonumber(slot.statExp.speed) or 0,"
    out[#out + 1] = "              special = tonumber(slot.statExp.special) or 0,"
    out[#out + 1] = "            }"
    out[#out + 1] = "          end"
    out[#out + 1] = "          Mon.refreshStats(mon, data)"
    out[#out + 1] = "        end"
    out[#out + 1] = "      end"
    out[#out + 1] = "      return party"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end
  -- Gift path uses Gen1 src.script.Commands / Party / Boxes — Gen2 gets battle
  -- trainers only (gift command gated inside emitSpecialEncounters).
  ModWriter.emitSpecialEncounters(project, out, gen2)
  require("OfflineGifts").emit(project, ModWriter.encodeLua, out, gen2 and 2 or 1)
  if gen2 then require("Gen2Decorations").emit(project, ModWriter.encodeLua, out) end
  if gen2 then require("TrainerHouseEditor").emit(project, ModWriter.encodeLua, out)
  else require("SafariSettings").emit(project, ModWriter.encodeLua, out, 1) end

  -- trainer_headers keyed by map label (Gen1 only — no Gold counterpart).
  -- Newer engines expose mod.content.trainer_headers. Older Gen1Recomp still
  -- loads Data.trainer_headers at runtime but has no registry — apply the
  -- same rows on mods.loaded so sight/dialogue/beat flags work there too.
  if not gen2 then
    local thLabels = {}
    for lbl in pairs(project.trainer_headers or {}) do
      thLabels[#thLabels + 1] = lbl
    end
    table.sort(thLabels)
    local thTable = {}
    for _, lbl in ipairs(thLabels) do
      local headers = project.trainer_headers[lbl]
      if type(headers) == "table" and next(headers) then
        local idxs = {}
        for idx in pairs(headers) do
          if type(idx) == "number" and idx > 0 then idxs[#idxs + 1] = idx end
        end
        table.sort(idxs)
        if #idxs > 0 then
          local bucket = {}
          for _, idx in ipairs(idxs) do
            local hdr = headers[idx]
            if type(hdr) == "table" then
              bucket[idx] = stripEditorFields(hdr)
            end
          end
          if next(bucket) then thTable[lbl] = bucket end
        end
      end
    end
    if next(thTable) then
      local lit = emitTableLiteral(thTable, 2)
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _ceTrainerHeaders = " .. lit
      out[#out + 1] = "    if mod.content.trainer_headers then"
      out[#out + 1] = "      for label, bucket in pairs(_ceTrainerHeaders) do"
      -- [0]=DELETE forces dictionary merge (avoids array-concat duplicates).
      out[#out + 1] = "        local patch = { [0] = mod.DELETE }"
      out[#out + 1] = "        for idx, hdr in pairs(bucket) do patch[idx] = hdr end"
      out[#out + 1] = "        mod.content.trainer_headers:patch(label, patch)"
      out[#out + 1] = "      end"
      out[#out + 1] = "    else"
      out[#out + 1] = "      mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "        local th = ev.data and ev.data.trainer_headers"
      out[#out + 1] = "        if type(th) ~= \"table\" then return end"
      out[#out + 1] = "        for label, bucket in pairs(_ceTrainerHeaders) do"
      out[#out + 1] = "          local dest = th[label]"
      out[#out + 1] = "          if type(dest) ~= \"table\" then"
      out[#out + 1] = "            dest = {}"
      out[#out + 1] = "            th[label] = dest"
      out[#out + 1] = "          end"
      out[#out + 1] = "          for idx, hdr in pairs(bucket) do"
      out[#out + 1] = "            if type(idx) == \"number\" and type(hdr) == \"table\" then"
      out[#out + 1] = "              dest[idx] = hdr"
      out[#out + 1] = "            end"
      out[#out + 1] = "          end"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end)"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Compile talkScripts + mapHooks into map_scripts registers.
  -- Gold: map_scripts is gated (Schemas.GEN2); the Gen2 VM does not run Lua
  -- row-lists, so never emit this family on Gen 2.
  if not gen2 then
    local scripts = ModWriter.compileTalkScripts(project)
    ModWriter.applySpecialEncounterBinds(project, scripts)
    local hooksByMap = ModWriter.compileMapHooks(project)
    local msSeen, msIds = {}, {}
    local function addMs(mid)
      if mid and not msSeen[mid] then
        msSeen[mid] = true
        msIds[#msIds + 1] = mid
      end
    end
    for mid in pairs(scripts) do addMs(mid) end
    for mid in pairs(hooksByMap) do addMs(mid) end
    for mid in pairs(project.map_scripts or {}) do addMs(mid) end
    table.sort(msIds)
    for _, mid in ipairs(msIds) do
      local talk = (scripts[mid] and scripts[mid].talk) or {}
      local hand = project.map_scripts and project.map_scripts[mid]
      if hand and type(hand.talk) == "table" then
        for textId, rows in pairs(hand.talk) do
          if not talk[textId] then talk[textId] = rows end
        end
      end
      local hooks = hooksByMap[mid] or {}
      if hand and type(hand.scripts) == "table" then
        hooks.scripts = hooks.scripts or {}
        for name, rows in pairs(hand.scripts) do
          if not hooks.scripts[name] then hooks.scripts[name] = rows end
        end
      end
      local hasTalk = next(talk) ~= nil
      local hasScripts = type(hooks.scripts) == "table" and next(hooks.scripts) ~= nil
      local hasEnter = type(hooks.onEnterRows) == "table" and #hooks.onEnterRows > 0
      local hasVictory = type(hooks.onVictoryRows) == "table" and #hooks.onVictoryRows > 0
      local hasStep = type(hooks.onStepCells) == "table" and #hooks.onStepCells > 0
      if hasTalk or hasScripts or hasEnter or hasVictory or hasStep then
        out[#out + 1] = string.format(
          "  mod.content.map_scripts:register(%q, {", mid)
        if hasTalk then
          out[#out + 1] = "    talk = "
            .. rewriteModPaths(emitTableLiteral(talk, 2)) .. ","
        end
        if hasScripts then
          out[#out + 1] = "    scripts = "
            .. rewriteModPaths(emitTableLiteral(hooks.scripts, 2)) .. ","
        end
        if hasEnter then
          out[#out + 1] = "    onEnter = function(game, ow)"
          out[#out + 1] = "      ow:queueScript("
            .. rewriteModPaths(emitTableLiteral(hooks.onEnterRows, 3)) .. ")"
          out[#out + 1] = "    end,"
        end
        if hasVictory then
          out[#out + 1] = "    onVictory = function(game, ow)"
          out[#out + 1] = "      ow:queueScript("
            .. rewriteModPaths(emitTableLiteral(hooks.onVictoryRows, 3)) .. ")"
          out[#out + 1] = "    end,"
        end
        if hasStep then
          out[#out + 1] = "    onStep = function(game, ow, x, y)"
          out[#out + 1] = "      local cells = "
            .. rewriteModPaths(emitTableLiteral(hooks.onStepCells, 3))
          out[#out + 1] = "      for _, c in ipairs(cells) do"
          out[#out + 1] = "        if c.x == x and c.y == y then"
          out[#out + 1] = "          ow:queueScript(c.rows)"
          out[#out + 1] = "          return true"
          out[#out + 1] = "        end"
          out[#out + 1] = "      end"
          out[#out + 1] = "    end,"
        end
        out[#out + 1] = "  })"
        out[#out + 1] = ""
      end
    end
  end

  -- Gold phone book (Pokegear contacts)
  if gen2 and type(project.phoneContacts) == "table" then
    local ids = {}
    for pid in pairs(project.phoneContacts) do ids[#ids + 1] = pid end
    table.sort(ids)
    for _, pid in ipairs(ids) do
      local raw = project.phoneContacts[pid]
      if type(raw) == "table" then
        local rec = stripEditorFields(raw)
        if type(rec.index) ~= "number" then
          -- keep emit honest: Phone.applyRegistryRows keys by index
          local order = (baseData.gen2Constants or baseData.constants
            or {}).phoneContactOrder
          if type(order) == "table" then
            for i, name in ipairs(order) do
              if name == pid then rec.index = i - 1; break end
            end
          end
        end
        if type(rec.index) == "number" then
          local lit = rewriteModPaths(emitTableLiteral(rec, 1))
          out[#out + 1] = string.format(
            "  mod.content.phone_contacts:patch(%q, %s)", pid, lit)
          out[#out + 1] = ""
        end
      end
    end
  end

  -- Drop typing partials (M / MA / MAP) left by older editor builds.
  local State = require("State")
  State.rebuildEventFlags(project)
  if next(project.eventFlags or {}) then
    out[#out + 1] = "  -- event flags declared in the content editor:"
    local flags = {}
    for name in pairs(project.eventFlags) do flags[#flags + 1] = name end
    table.sort(flags)
    for _, name in ipairs(flags) do
      out[#out + 1] = string.format("  --   %s", name)
    end
    out[#out + 1] = ""
  end

  -- audio: music / cries / sfx / map_songs
  local audio = project.audio or {}
  local baseAudio = baseData.audio or {}
  local function shapeAudioForEmit(rec, kind)
    if type(rec) ~= "table" then return rec end
    if not gen2 then
      rec.generation = nil
      if type(rec.header) == "table" then rec.header.generation = nil end
      return rec
    end
    -- Gold ROM chip refs use `generation`, not Gen 1's multi-bank `engine`.
    if rec.address and rec.bank then
      rec.engine = nil
      if rec.generation == nil then rec.generation = 2 end
    end
    if type(rec.header) == "table" then
      rec.header.engine = nil
      if rec.header.address and rec.header.bank
          and rec.header.generation == nil then
        rec.header.generation = 2
      end
    end
    if kind ~= "sfx" then rec.fanfare = nil end
    return rec
  end
  local function emitAudioBucket(regName, bucket, preferOverride, baseBucket)
    local ids = {}
    for aid in pairs(bucket or {}) do ids[#ids + 1] = aid end
    table.sort(ids)
    for _, aid in ipairs(ids) do
      local val = bucket[aid]
      local lit
      if type(val) == "string" then
        lit = escapeStr(val)
      else
        local clean = shapeAudioForEmit(stripEditorFields(val), regName)
        lit = rewriteModPaths(emitTableLiteral(clean, 1))
      end
      local isNew = type(val) == "table" and val._isNew == true
      local inBase = baseBucket and baseBucket[aid] ~= nil
      local verb
      if isNew then
        verb = "register"
      elseif preferOverride or inBase
          or (type(val) == "table" and val._isNew == false) then
        verb = "override"
      else
        verb = "register"
      end
      out[#out + 1] = string.format("  mod.content.%s:%s(%q, %s)",
        regName, verb, aid, lit)
      out[#out + 1] = ""
    end
  end
  emitAudioBucket("music", audio.songs, false, baseAudio.songs)
  emitAudioBucket("cries", audio.cries, true, baseAudio.cries)
  -- Pokemon panel Cry field: when a species sets cry = "ABRA" but has no
  -- audio.cries[species] of its own, emit a derived cry so playCry /
  -- validators see the species key too (Sound also aliases at runtime).
  do
    local authored = audio.cries or {}
    local aliases = {}
    for pid, mon in pairs(project.pokemon or {}) do
      if type(pid) == "string" and type(mon) == "table"
          and type(mon.cry) == "string" and mon.cry ~= ""
          and mon.cry ~= pid and authored[pid] == nil then
        aliases[#aliases + 1] = pid
      end
    end
    table.sort(aliases)
    for _, pid in ipairs(aliases) do
      local base = project.pokemon[pid].cry
      out[#out + 1] = string.format(
        "  mod.content.cries:register(%q, { base = %q })", pid, base)
      out[#out + 1] = ""
    end
  end
  emitAudioBucket("sfx", audio.sfx, false, baseAudio.sfx)
  emitAudioBucket("map_songs", audio.mapSongs, true, baseAudio.mapSongs)

  -- AI classes (Gen1 item/switch) / Gold scoring-layer metadata
  local aiIds = {}
  for aid in pairs(project.aiClasses or {}) do aiIds[#aiIds + 1] = aid end
  table.sort(aiIds)
  for _, aid in ipairs(aiIds) do
    local raw = project.aiClasses[aid]
    local rec = stripEditorFields(raw)
    if rec.item == "" then rec.item = nil end
    if gen2 then
      -- score/choose/brain are engine functions; never emit nil stubs.
      rec.score = nil
      rec.choose = nil
      rec.brain = nil
      if rec.flag == "" then rec.flag = nil end
    end
    local verb = emitVerb(raw)
    out[#out + 1] = string.format("  mod.content.ai_classes:%s(%q, %s)",
      verb, aid, emitTableLiteral(rec, 1))
    out[#out + 1] = ""
  end

  -- Wiki data registries (statuses / rulesets / fades / scales / Gold extras).
  -- Functions (canInflict, draw, …) stay on the Code tab — strip them here.
  local function emitDataRegistry(bag, regName, rewritePaths)
    local ids = {}
    for id in pairs(bag or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local raw = bag[id]
      local rec = stripEditorFields(raw)
      for k, v in pairs(rec) do
        if type(v) == "function" then rec[k] = nil end
      end
      if type(rec.statPenalty) == "table"
          and (type(rec.statPenalty.stat) ~= "string" or rec.statPenalty.stat == "") then
        rec.statPenalty = nil
      end
      if regName == "battle_sprite_scales"
          and (type(rec.path) ~= "string" or rec.path == "") then
        -- incomplete; skip
      else
        local lit = emitTableLiteral(rec, 1)
        if rewritePaths then lit = rewriteModPaths(lit) end
        out[#out + 1] = string.format("  mod.content.%s:%s(%q, %s)",
          regName, emitVerb(raw), id, lit)
        out[#out + 1] = ""
      end
    end
  end
  emitDataRegistry(project.statuses, "statuses")
  if not gen2 then
    emitDataRegistry(project.rulesets, "rulesets")
    emitDataRegistry(project.transitions, "transitions")
  end
  emitDataRegistry(project.battle_sprite_scales, "battle_sprite_scales", true)
  if gen2 then
    emitDataRegistry(project.apricorns, "apricorns")
    emitDataRegistry(project.radio_channels, "radio_channels")
  end

  -- constants (deep patches / overrides for lists)
  local constants = project.constants or {}
  local constKeys = {}
  for k in pairs(constants) do constKeys[#constKeys + 1] = k end
  table.sort(constKeys)
  for _, key in ipairs(constKeys) do
    local val = constants[key]
    if key == "badges" or key == "hmMoves" or key == "encounterBuckets" then
      local lit = emitTableLiteral(val, 1)
      if key == "badges" then lit = rewriteModPaths(lit) end
      out[#out + 1] = string.format(
        "  mod.content.constants:override(%q, %s)",
        key, lit)
    else
      out[#out + 1] = string.format(
        "  mod.content.constants:patch(%q, %s)",
        key, emitTableLiteral(val, 1))
    end
    out[#out + 1] = ""
  end
  if gen2 and constants.levelCap ~= nil then
    local cap = math.max(1, math.min(100, math.floor(tonumber(constants.levelCap) or 100)))
    out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "    require(\"src.battle.gen2.Mon\").MAX_LEVEL = " .. cap
    out[#out + 1] = "  end)"
    out[#out + 1] = ""
  end
  require("MoneyCaps").emit(project, nil, out)
  require("EncounterGrace").emit(project, nil, out)
  require("Whiteout").emit(project, nil, out)
  require("PoisonField").emit(project, nil, out)
  require("EncounterRate").emit(project, nil, out)
  require("EncounterSlots").emit(project, nil, out)
  require("WildOdds").emit(project, nil, out)
  require("Gen2Clock").emit(project, nil, out)
  require("StepCounters").emit(project, nil, out)
  require("PhoneOdds").emit(project, nil, out)
  require("SlotPayouts").emit(project, nil, out)
  require("SlotBets").emit(project, nil, out)
  require("SlotLuck").emit(project, nil, out)
  require("SlotBias").emit(project, nil, out)
  require("SlotStreak").emit(project, nil, out)
  require("CardFlipRules").emit(project, nil, out)
  require("LotteryOdds").emit(project, nil, out)
  require("CoinOffers").emit(project, nil, out)
  require("PrizeShop").emit(project, nil, out)

  -- Boot screens + UI field buckets.
  -- Gen1: field.boot / field.title / intro / theme / townMap.
  -- Gold: field is gated — title/intro → data.title + data.gen2Intro,
  -- landmarks → mod.content.landmarks, boot → data.gen2BootScreens,
  -- trainer card sheets → gen2MenuGfx.trainerCard.
  -- startItems / startPcItems are not field.boot keys; Gold also ignores
  -- field.boot spawn/money. Those go through save.new_game.
  ModWriter.emitNewGameStart(out, project, gen2)

  if gen2 then
    if type(project.boot) == "table" then
      local presets = project.boot.namePresets
      if type(presets) == "table"
          and (type(presets.player) == "table" or type(presets.rival) == "table") then
        local lit = emitTableLiteral(presets, 2)
        out[#out + 1] = "  -- Naming-screen presets (OakSpeech reads field.boot.namePresets)"
        out[#out + 1] = "  do"
        out[#out + 1] = "    local _presets = " .. lit
        out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
        out[#out + 1] = "      local data = ev and ev.data"
        out[#out + 1] = "      if type(data) ~= \"table\" then return end"
        out[#out + 1] = "      data.field = data.field or {}"
        out[#out + 1] = "      data.field.boot = data.field.boot or {}"
        out[#out + 1] = "      data.field.boot.namePresets = _presets"
        out[#out + 1] = "    end)"
        out[#out + 1] = "  end"
        out[#out + 1] = ""
      end
    end

    if type(project.boot) == "table" and type(project.boot.screens) == "table"
        and next(project.boot.screens) then
      local lit = emitTableLiteral(project.boot.screens, 2)
      out[#out + 1] = "  -- Gold boot screen ids (Game2:showCopyright / Title / Oak)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _boot = " .. lit
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      data.gen2BootScreens = data.gen2BootScreens or {}"
      out[#out + 1] = "      for k, v in pairs(_boot) do data.gen2BootScreens[k] = v end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    if type(project.title) == "table" and next(project.title) then
      local lit = rewriteModPaths(emitTableLiteral(stripEditorFields(project.title), 2))
      out[#out + 1] = "  -- Gold title art (game.titleData == data.title)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _title = " .. lit
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local t = data.title or data.gen2Title"
      out[#out + 1] = "      if type(t) ~= \"table\" then t = {}; data.title = t; data.gen2Title = t end"
      out[#out + 1] = "      for k, v in pairs(_title) do"
      out[#out + 1] = "        if (k == \"suicuneFrames\" or k == \"suicuneFramesGray\") and type(t[k]) == \"table\" then"
      out[#out + 1] = "          local frames = {}"
      out[#out + 1] = "          for i, p in ipairs(t[k]) do frames[i] = p end"
      out[#out + 1] = "          for i, p in pairs(v) do frames[i] = p end"
      out[#out + 1] = "          t[k] = frames"
      out[#out + 1] = "        else t[k] = v end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    if type(project.intro) == "table" and next(project.intro) then
      local lit = rewriteModPaths(emitTableLiteral(stripEditorFields(project.intro), 2))
      out[#out + 1] = "  -- Gen2 intro cinema (data.gen2Intro)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _intro = " .. lit
      out[#out + 1] = "    local function merge(dst, src)"
      out[#out + 1] = "      for k, v in pairs(src) do"
      out[#out + 1] = "        if type(v) == \"table\" and type(dst[k]) == \"table\" then"
      out[#out + 1] = "          merge(dst[k], v)"
      out[#out + 1] = "        else"
      out[#out + 1] = "          dst[k] = v"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local intro = data.gen2Intro or data.intro"
      out[#out + 1] = "      if type(intro) ~= \"table\" then"
      out[#out + 1] = "        intro = {}; data.gen2Intro = intro; data.intro = intro"
      out[#out + 1] = "      end"
      out[#out + 1] = "      merge(intro, _intro)"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    if type(project.oakSpeech) == "table" and next(project.oakSpeech) then
      local lit = rewriteModPaths(emitTableLiteral(stripEditorFields(project.oakSpeech), 2))
      out[#out + 1] = "  -- Gen2 Oak speech (game.oakSpeechData)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _oak = " .. lit
      out[#out + 1] = "    local function merge(dst, src)"
      out[#out + 1] = "      for k, v in pairs(src) do"
      out[#out + 1] = "        if type(v) == \"table\" and type(dst[k]) == \"table\" then"
      out[#out + 1] = "          merge(dst[k], v)"
      out[#out + 1] = "        else"
      out[#out + 1] = "          dst[k] = v"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      local game = ev and ev.loader and ev.loader.game"
      out[#out + 1] = "      local function apply(dst)"
      out[#out + 1] = "        if type(dst) ~= \"table\" then return end"
      out[#out + 1] = "        merge(dst, _oak)"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if game then"
      out[#out + 1] = "        game.oakSpeechData = game.oakSpeechData or {}"
      out[#out + 1] = "        apply(game.oakSpeechData)"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if type(data) == \"table\" then"
      out[#out + 1] = "        data.oakSpeech = data.oakSpeech or {}"
      out[#out + 1] = "        apply(data.oakSpeech)"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      -- OakSpeech.new loads data.marillPic (Crystal ships wooper.png) and
      -- ignores a demoSpecies-only patch. Resolve the pic after construction.
      out[#out + 1] = "    local OS = require(\"src.ui.gen2.OakSpeech\")"
      out[#out + 1] = "    local orig = OS.new"
      out[#out + 1] = "    function OS.new(game, opts)"
      out[#out + 1] = "      local self = orig(game, opts)"
      out[#out + 1] = "      local function load(path)"
      out[#out + 1] = "        if type(path) == \"table\" then path = path.path or path.image end"
      out[#out + 1] = "        if type(path) ~= \"string\" or path == \"\" then return nil end"
      out[#out + 1] = "        local Assets = require(\"src.render.Assets\")"
      out[#out + 1] = "        local ok, img = pcall(Assets.image, path)"
      out[#out + 1] = "        if ok and img then return img end"
      out[#out + 1] = "        ok, img = pcall(love.graphics.newImage, path)"
      out[#out + 1] = "        return ok and img or nil"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local function loadMon(species)"
      out[#out + 1] = "        if type(species) ~= \"string\" or species == \"\" then return nil end"
      out[#out + 1] = "        local data = game and game.data"
      out[#out + 1] = "        local def = data and data.pokemon and data.pokemon[species]"
      out[#out + 1] = "        local img = load(def and def.spriteFront)"
      out[#out + 1] = "        if img then return img end"
      out[#out + 1] = "        local ok, Sprites = pcall(require, \"src.pokemon.Sprites\")"
      out[#out + 1] = "        if not (ok and Sprites and Sprites.path) then return nil end"
      out[#out + 1] = "        local path"
      out[#out + 1] = "        ok, path = pcall(Sprites.path, data, species, \"front\","
      out[#out + 1] = "          { kind = \"oak\" })"
      out[#out + 1] = "        return ok and load(path) or nil"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local oak, player = load(_oak.oakPic), load(_oak.playerPic)"
      out[#out + 1] = "      local playerF = load(_oak.playerPicFemale)"
      out[#out + 1] = "      local sh1, sh2 = load(_oak.shrink1), load(_oak.shrink2)"
      out[#out + 1] = "      if oak then self.oakPic = oak end"
      out[#out + 1] = "      if player then self.playerPic = player end"
      out[#out + 1] = "      if playerF then self.playerPicFemale = playerF end"
      out[#out + 1] = "      if sh1 then self.shrinkPic1 = sh1 end"
      out[#out + 1] = "      if sh2 then self.shrinkPic2 = sh2 end"
      out[#out + 1] = "      if type(_oak.music) == \"string\" and _oak.music ~= \"\" then"
      out[#out + 1] = "        self.music = _oak.music"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local species = _oak.demoSpecies"
      out[#out + 1] = "      if type(species) == \"string\" and species ~= \"\" then"
      out[#out + 1] = "        self.demoSpecies = species"
      out[#out + 1] = "        local ok, Palettes = pcall(require, \"src.world.gen2.Palettes\")"
      out[#out + 1] = "        if ok and Palettes and Palettes.monColors then"
      out[#out + 1] = "          self.marillColors = Palettes.monColors(self.palettes, species)"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local demo = load(_oak.marillPic) or load(_oak.demoPic)"
      out[#out + 1] = "      if not demo then demo = loadMon(self.demoSpecies) end"
      out[#out + 1] = "      if demo then self.marillPic = demo end"
      out[#out + 1] = "      return self"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local locs = project.townMap and project.townMap.locations
    if type(locs) == "table" then
      local ids = {}
      for lid in pairs(locs) do ids[#ids + 1] = lid end
      table.sort(ids)
      local wrote = false
      for _, lid in ipairs(ids) do
        local row = locs[lid]
        if type(row) == "table" then
          local patch = { id = row.id or lid }
          if row.name ~= nil then patch.name = row.name end
          if row.x ~= nil then patch.x = row.x end
          if row.y ~= nil then patch.y = row.y end
          if row.index ~= nil then patch.index = row.index end
          if type(row.region) == "string" and row.region ~= "" then
            patch.region = row.region
          end
          -- landmarks schema requires name; fall back to the id token
          if patch.name == nil then patch.name = lid end
          local lit = emitTableLiteral(patch, 1)
          out[#out + 1] = string.format(
            "  mod.content.landmarks:patch(%q, %s)", lid, lit)
          wrote = true
        end
      end
      if wrote then out[#out + 1] = "" end
    end

    if type(project.trainerCard) == "table" and next(project.trainerCard) then
      local lit = rewriteModPaths(emitTableLiteral(project.trainerCard, 2))
      out[#out + 1] = "  -- Gold trainer-card badge / leader sheets"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _tc = " .. lit
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local gfx = data.gen2MenuGfx or data.menu_gfx"
      out[#out + 1] = "      if type(gfx) ~= \"table\" then"
      out[#out + 1] = "        gfx = {}; data.gen2MenuGfx = gfx; data.menu_gfx = gfx"
      out[#out + 1] = "      end"
      out[#out + 1] = "      gfx.trainerCard = gfx.trainerCard or {}"
      out[#out + 1] = "      for k, v in pairs(_tc) do gfx.trainerCard[k] = v end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local menuGfx = project.menuGfx
    if type(menuGfx) == "table" then
      menuGfx = pruneEmpty(stripEditorFields(deepCopy(menuGfx)))
      menuGfx.trainerCard = nil
      menuGfx.trainerPics = nil
      if menuGfx.battleHud then
        menuGfx.battleHud.playerBack = nil
        menuGfx.battleHud.playerBackFemale = nil
        menuGfx.battleHud.dudeBack = nil
        menuGfx.battleHud.trainerPics = nil
        if next(menuGfx.battleHud) == nil then menuGfx.battleHud = nil end
      end
    end
    if type(menuGfx) == "table" then
      menuGfx = pruneEmpty(ModWriter.stripUnsafeMenuGfx(project, menuGfx))
    end
    if type(menuGfx) == "table" and next(menuGfx) then
      local lit = rewriteModPaths(emitTableLiteral(menuGfx, 2))
      out[#out + 1] = "  -- Gold menu chrome (data.gen2MenuGfx)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _mg = " .. lit
      out[#out + 1] = "    local function merge(dst, src)"
      out[#out + 1] = "      for k, v in pairs(src) do"
      out[#out + 1] = "        if type(v) == \"table\" and type(dst[k]) == \"table\" then"
      out[#out + 1] = "          merge(dst[k], v)"
      out[#out + 1] = "        else"
      out[#out + 1] = "          dst[k] = v"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local gfx = data.gen2MenuGfx or data.menu_gfx"
      out[#out + 1] = "      if type(gfx) ~= \"table\" then"
      out[#out + 1] = "        gfx = {}; data.gen2MenuGfx = gfx; data.menu_gfx = gfx"
      out[#out + 1] = "      end"
      out[#out + 1] = "      merge(gfx, _mg)"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    if type(project.diploma) == "table" and next(project.diploma) then
      local dip = pruneEmpty(stripEditorFields(deepCopy(project.diploma)))
      if type(dip) == "table" and next(dip) then
        local lit = rewriteModPaths(emitTableLiteral(dip, 2))
        out[#out + 1] = "  -- Gold diploma sheet (data.gen2Diploma)"
        out[#out + 1] = "  do"
        out[#out + 1] = "    local _dip = " .. lit
        out[#out + 1] = "    local function merge(dst, src)"
        out[#out + 1] = "      for k, v in pairs(src) do"
        out[#out + 1] = "        if type(v) == \"table\" and type(dst[k]) == \"table\" then"
        out[#out + 1] = "          merge(dst[k], v)"
        out[#out + 1] = "        else"
        out[#out + 1] = "          dst[k] = v"
        out[#out + 1] = "        end"
        out[#out + 1] = "      end"
        out[#out + 1] = "    end"
        out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
        out[#out + 1] = "      local data = ev and ev.data"
        out[#out + 1] = "      if type(data) ~= \"table\" then return end"
        out[#out + 1] = "      local d = data.gen2Diploma or data.diploma"
        out[#out + 1] = "      if type(d) ~= \"table\" then"
        out[#out + 1] = "        d = {}; data.gen2Diploma = d; data.diploma = d"
        out[#out + 1] = "      end"
        out[#out + 1] = "      merge(d, _dip)"
        out[#out + 1] = "    end)"
        out[#out + 1] = "  end"
        out[#out + 1] = ""
      end
    end

    if gen2 then
      require("Gen2MagnetTrain").emit(project, function(v)
        return emitTableLiteral(v, 4)
      end, out)
    end

    if gen2 and type(project.tradeGfx) == "table" and next(project.tradeGfx) then
      local gfx = pruneEmpty(stripEditorFields(deepCopy(project.tradeGfx)))
      if type(gfx) == "table" and next(gfx) then
        local lit = rewriteModPaths(emitTableLiteral(gfx, 2))
        out[#out + 1] = "  -- Gen 2 trade animation sheets (data.gen2Trade)"
        out[#out + 1] = "  do"
        out[#out + 1] = "    local _trade = " .. lit
        out[#out + 1] = "    local function merge(dst, src)"
        out[#out + 1] = "      for k, v in pairs(src) do"
        out[#out + 1] = "        if type(v) == \"table\" and type(dst[k]) == \"table\" then"
        out[#out + 1] = "          merge(dst[k], v)"
        out[#out + 1] = "        else"
        out[#out + 1] = "          dst[k] = v"
        out[#out + 1] = "        end"
        out[#out + 1] = "      end"
        out[#out + 1] = "    end"
        out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
        out[#out + 1] = "      local data = ev and ev.data"
        out[#out + 1] = "      if type(data) ~= \"table\" then return end"
        out[#out + 1] = "      local gfx = data.gen2Trade or data.trade"
        out[#out + 1] = "      if type(gfx) ~= \"table\" then"
        out[#out + 1] = "        gfx = {}; data.gen2Trade = gfx; data.trade = gfx"
        out[#out + 1] = "      end"
        out[#out + 1] = "      merge(gfx, _trade)"
        out[#out + 1] = "      data.gen2Trade = gfx"
        out[#out + 1] = "      data.trade = gfx"
        out[#out + 1] = "    end)"
        out[#out + 1] = "  end"
        out[#out + 1] = ""
      end
    end

    if type(project.credits) == "table" and next(project.credits) then
      local gfx = {}
      for k, v in pairs(project.credits) do
        if k ~= "strings" then gfx[k] = v end
      end
      if next(gfx) then
        local lit = rewriteModPaths(emitTableLiteral(stripEditorFields(gfx), 2))
        out[#out + 1] = "  -- Gen2 credits gfx (data.gen2Credits)"
        out[#out + 1] = "  do"
        out[#out + 1] = "    local _cred = " .. lit
        out[#out + 1] = "    local function merge(dst, src)"
        out[#out + 1] = "      for k, v in pairs(src) do"
        out[#out + 1] = "        if type(v) == \"table\" and type(dst[k]) == \"table\" then"
        out[#out + 1] = "          merge(dst[k], v)"
        out[#out + 1] = "        else"
        out[#out + 1] = "          dst[k] = v"
        out[#out + 1] = "        end"
        out[#out + 1] = "      end"
        out[#out + 1] = "    end"
        out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
        out[#out + 1] = "      local data = ev and ev.data"
        out[#out + 1] = "      if type(data) ~= \"table\" then return end"
        out[#out + 1] = "      local cred = data.gen2Credits or data.credits"
        out[#out + 1] = "      if type(cred) ~= \"table\" then"
        out[#out + 1] = "        cred = {}; data.gen2Credits = cred; data.credits = cred"
        out[#out + 1] = "      end"
        out[#out + 1] = "      merge(cred, _cred)"
        out[#out + 1] = "    end)"
        out[#out + 1] = "  end"
        out[#out + 1] = ""
      end
      local strings = project.credits.strings
      if type(strings) == "table" and next(strings) then
        local lit = emitTableLiteral(strings, 2)
        out[#out + 1] = "  -- Gen2 credits staff-roll strings"
        out[#out + 1] = "  do"
        out[#out + 1] = "    local _names = " .. lit
        out[#out + 1] = "    local C = require(\"src.ui.gen2.Credits\")"
        out[#out + 1] = "    for name, text in pairs(_names) do"
        out[#out + 1] = "      local id = C.ID and C.ID[name]"
        out[#out + 1] = "      if id ~= nil and C.STRINGS then C.STRINGS[id] = text end"
        out[#out + 1] = "    end"
        out[#out + 1] = "  end"
        out[#out + 1] = ""
      end
    end

    local function minigameTextMap(src)
      if type(src) ~= "table" then return nil end
      local outT = {}
      for k, v in pairs(src) do
        if type(k) == "string" then
          local lines
          if type(v) == "string" and v ~= "" then
            lines = {}
            for line in (v .. "\n"):gmatch("(.-)\n") do
              lines[#lines + 1] = line
            end
            if #lines == 0 then lines[1] = v end
          elseif type(v) == "table" and v[1] then
            lines = v
          end
          if lines then outT[k] = lines end
        end
      end
      return next(outT) and outT or nil
    end

    local function gfxPathMap(src, keys)
      if type(src) ~= "table" then return nil end
      local mapped = {}
      for _, k in ipairs(keys) do
        local v = src[k]
        if type(v) == "table" then v = v.path or v.sheet or v.image end
        if type(v) == "string" and v ~= "" then mapped[k] = v end
      end
      return next(mapped) and mapped or nil
    end

    local mg = type(project.minigames) == "table" and project.minigames or {}
    local menu = type(project.menuGfx) == "table" and project.menuGfx or {}

    local slotTexts = type(mg.slots) == "table" and minigameTextMap(mg.slots.texts)
    if slotTexts then
      out[#out + 1] = "  -- Slot machine prompts (SlotMachine.TEXTS)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _t = " .. emitTableLiteral(slotTexts, 2)
      out[#out + 1] = "    local SM = require(\"src.ui.gen2.SlotMachine\")"
      out[#out + 1] = "    if SM and SM.TEXTS then"
      out[#out + 1] = "      for k, v in pairs(_t) do SM.TEXTS[k] = v end"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local cardTexts = type(mg.cardflip) == "table" and minigameTextMap(mg.cardflip.texts)
    if cardTexts then
      out[#out + 1] = "  -- Card flip prompts (CardFlip.TEXTS)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _t = " .. emitTableLiteral(cardTexts, 2)
      out[#out + 1] = "    local CF = require(\"src.ui.gen2.CardFlip\")"
      out[#out + 1] = "    if CF and CF.TEXTS then"
      out[#out + 1] = "      for k, v in pairs(_t) do CF.TEXTS[k] = v end"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local slotSong = type(mg.slots) == "table" and mg.slots.music
    local cardSong = type(mg.cardflip) == "table" and mg.cardflip.music
    if type(slotSong) == "string" and slotSong ~= "" then
      out[#out + 1] = "  -- Slot machine music (SlotMachine:playMusic hardcodes Game Corner)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local SM = require(\"src.ui.gen2.SlotMachine\")"
      out[#out + 1] = string.format("    local _song = %s", escapeStr(slotSong))
      out[#out + 1] = "    function SM.playMusic(self)"
      out[#out + 1] = "      local data = self.game and self.game.data"
      out[#out + 1] = "      if data then require(\"src.core.Music\").play(data, _song) end"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
    if type(cardSong) == "string" and cardSong ~= "" then
      out[#out + 1] = "  -- Card flip music (CardFlip:playMusic hardcodes Game Corner)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local CF = require(\"src.ui.gen2.CardFlip\")"
      out[#out + 1] = string.format("    local _song = %s", escapeStr(cardSong))
      out[#out + 1] = "    function CF.playMusic(self)"
      out[#out + 1] = "      local data = self.game and self.game.data"
      out[#out + 1] = "      if data then require(\"src.core.Music\").play(data, _song) end"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local slotGfx = gfxPathMap(menu.slots, { "sheet1", "sheet2", "sheet3", "actors" })
    if slotGfx then
      local lit = rewriteModPaths(emitTableLiteral(slotGfx, 2))
      out[#out + 1] = "  -- Slot machine sheets (SlotMachine:sheets hardcodes generated paths)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _g = " .. lit
      out[#out + 1] = "    local SM = require(\"src.ui.gen2.SlotMachine\")"
      out[#out + 1] = "    local origSheets = SM.sheets"
      out[#out + 1] = "    function SM.sheets(self)"
      out[#out + 1] = "      if self.sheet1 == nil then"
      out[#out + 1] = "        local TileSheet = require(\"src.ui.gen2.TileSheet\")"
      out[#out + 1] = "        local function p(key, fallback)"
      out[#out + 1] = "          local v = _g[key]"
      out[#out + 1] = "          if type(v) == \"string\" and v ~= \"\" then return v end"
      out[#out + 1] = "          return fallback"
      out[#out + 1] = "        end"
      out[#out + 1] = "        self.sheet1 = TileSheet.new({ path = p(\"sheet1\", \"assets/generated/slots/gold_slots_1.png\"), wide = 2, firstTile = 0 })"
      out[#out + 1] = "        self.sheet2 = TileSheet.new({ path = p(\"sheet2\", \"assets/generated/slots/gold_slots_2.png\"), wide = 2, firstTile = 0 })"
      out[#out + 1] = "        self.sheet3 = TileSheet.new({ path = p(\"sheet3\", \"assets/generated/slots/gold_slots_3.png\"), wide = 3, firstTile = 0 })"
      out[#out + 1] = "      end"
      out[#out + 1] = "      return origSheets(self)"
      out[#out + 1] = "    end"
      if slotGfx.actors or slotGfx.sheet3 then
        out[#out + 1] = "    local origActors = SM.actorsImage"
        out[#out + 1] = "    function SM.actorsImage(self)"
        out[#out + 1] = "      if self.actorsLoaded ~= nil then return self.actorsLoaded or nil end"
        out[#out + 1] = "      local path = _g.actors or _g.sheet3"
        out[#out + 1] = "      if type(path) ~= \"string\" or path == \"\" then return origActors(self) end"
        out[#out + 1] = "      local Assets = require(\"src.render.Assets\")"
        out[#out + 1] = "      local ok, img = pcall(Assets.image, path)"
        out[#out + 1] = "      if not (ok and img) then return origActors(self) end"
        out[#out + 1] = "      self.actorsLoaded = img"
        out[#out + 1] = "      local G = love.graphics"
        out[#out + 1] = "      self.quadGolemStand  = G.newQuad(0, 0,   24, 32, 24, 240)"
        out[#out + 1] = "      self.quadGolemBall   = G.newQuad(0, 32,  24, 32, 24, 240)"
        out[#out + 1] = "      self.quadChansey1    = G.newQuad(0, 64,  24, 32, 24, 240)"
        out[#out + 1] = "      self.quadChansey2    = G.newQuad(0, 96,  24, 32, 24, 240)"
        out[#out + 1] = "      self.quadChansey3    = G.newQuad(0, 128, 24, 32, 24, 240)"
        out[#out + 1] = "      self.quadChansey4    = G.newQuad(0, 160, 24, 32, 24, 240)"
        out[#out + 1] = "      self.quadChanseyDrop = G.newQuad(0, 192, 24, 32, 24, 240)"
        out[#out + 1] = "      self.quadEgg         = G.newQuad(0, 224, 8,  16, 24, 240)"
        out[#out + 1] = "      return img"
        out[#out + 1] = "    end"
      end
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local cardGfx = gfxPathMap(menu.cardFlip, { "sheet1", "sheet2", "sheet3", "on", "off" })
    if cardGfx then
      local lit = rewriteModPaths(emitTableLiteral(cardGfx, 2))
      out[#out + 1] = "  -- Card flip sheets (CardFlip:sheets hardcodes generated paths)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _g = " .. lit
      out[#out + 1] = "    local CF = require(\"src.ui.gen2.CardFlip\")"
      out[#out + 1] = "    local origSheets = CF.sheets"
      out[#out + 1] = "    function CF.sheets(self)"
      out[#out + 1] = "      if self.sheet1 == nil then"
      out[#out + 1] = "        local TileSheet = require(\"src.ui.gen2.TileSheet\")"
      out[#out + 1] = "        local function p(key, fallback)"
      out[#out + 1] = "          local v = _g[key]"
      out[#out + 1] = "          if type(v) == \"string\" and v ~= \"\" then return v end"
      out[#out + 1] = "          return fallback"
      out[#out + 1] = "        end"
      out[#out + 1] = "        self.sheet1 = TileSheet.new({ path = p(\"sheet1\", \"assets/generated/card_flip/card_flip_1.png\"), wide = 16, firstTile = 0 })"
      out[#out + 1] = "        self.sheet2 = TileSheet.new({ path = p(\"sheet2\", \"assets/generated/card_flip/card_flip_2.png\"), wide = 3, firstTile = 0 })"
      out[#out + 1] = "        self.sheet3 = TileSheet.new({ path = p(\"sheet3\", \"assets/generated/card_flip/card_flip_3.png\"), wide = 1, firstTile = 0 })"
      out[#out + 1] = "        self.sheetOn = TileSheet.new({ path = p(\"on\", \"assets/generated/card_flip/on.png\"), wide = 1, firstTile = 0 })"
      out[#out + 1] = "        self.sheetOff = TileSheet.new({ path = p(\"off\", \"assets/generated/card_flip/off.png\"), wide = 1, firstTile = 0 })"
      out[#out + 1] = "      end"
      out[#out + 1] = "      return origSheets(self)"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  else
    if type(project.boot) == "table"
        and next(ModWriter.fieldBootWithoutItems(project.boot)) then
      out[#out + 1] = string.format(
        "  mod.content.field:patch(%q, %s)",
        "boot", emitTableLiteral(ModWriter.fieldBootWithoutItems(project.boot), 1))
      out[#out + 1] = ""
    end

    for _, key in ipairs({ "title", "intro", "oakSpeech", "credits", "theme", "townMap" }) do
      local rec = project[key]
      if type(rec) == "table" and next(rec) then
        local lit = rewriteModPaths(emitTableLiteral(stripEditorFields(rec), 1))
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)", key, lit)
        out[#out + 1] = ""
      end
    end

    if type(project.menuGfx) == "table" then
      local chrome = pruneEmpty(stripEditorFields(deepCopy(project.menuGfx)))
      chrome = pruneEmpty(ModWriter.stripUnsafeMenuGfx(project, chrome))
      if type(chrome) == "table" then
        local keys = {}
        for k in pairs(chrome) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, key in ipairs(keys) do
          local rec = chrome[key]
          if rec ~= nil then
            local lit = rewriteModPaths(emitTableLiteral(rec, 1))
            out[#out + 1] = string.format(
              "  mod.content.field:patch(%q, %s)", tostring(key), lit)
            out[#out + 1] = ""
          end
        end
      end
    end

    -- YellowIntro hardcodes atlas paths via love.graphics.newImage, so a
    -- field.intro patch alone never reaches the cinema.  Re-load the
    -- sheets from field.intro.yellowIntro after construction.
    local yellowIntro = project.intro and project.intro.yellowIntro
    if type(yellowIntro) == "table" and next(yellowIntro) then
      out[#out + 1] = "  -- Yellow cinema atlases (YellowIntro.new bypasses field.intro)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local YI = require(\"src.ui.YellowIntro\")"
      out[#out + 1] = "    local orig = YI.new"
      out[#out + 1] = "    function YI.new(game, onDone)"
      out[#out + 1] = "      local self = orig(game, onDone)"
      out[#out + 1] = "      local intro = game and game.data and game.data.field"
      out[#out + 1] = "        and game.data.field.intro"
      out[#out + 1] = "      local y = type(intro) == \"table\" and intro.yellowIntro"
      out[#out + 1] = "      if type(y) ~= \"table\" then return self end"
      out[#out + 1] = "      local function load(path)"
      out[#out + 1] = "        if type(path) == \"table\" then path = path.path end"
      out[#out + 1] = "        if type(path) ~= \"string\" or path == \"\" then return nil end"
      out[#out + 1] = "        local Assets = require(\"src.render.Assets\")"
      out[#out + 1] = "        local ok, img = pcall(Assets.image, path)"
      out[#out + 1] = "        if ok and img then return img end"
      out[#out + 1] = "        ok, img = pcall(love.graphics.newImage, path)"
      out[#out + 1] = "        return ok and img or nil"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local a1, a2, clouds = load(y.atlas1), load(y.atlas2), load(y.clouds)"
      out[#out + 1] = "      if a1 then self.atlas1 = a1 end"
      out[#out + 1] = "      if a2 then self.atlas2 = a2 end"
      out[#out + 1] = "      if clouds then self.clouds = clouds end"
      out[#out + 1] = "      self.quads = {}"
      out[#out + 1] = "      return self"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    -- OakSpeech.new loads trainer / species pics and ignores oakSpeech.oakPic
    -- etc. Re-load those paths after construction so the editor fields work.
    local oakGfx = project.oakSpeech
    if type(oakGfx) == "table" and (oakGfx.oakPic or oakGfx.rivalPic
        or oakGfx.playerPic or oakGfx.demoPic) then
      out[#out + 1] = "  -- Oak intro pics (OakSpeech.new bypasses field.oakSpeech paths)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local OS = require(\"src.ui.OakSpeech\")"
      out[#out + 1] = "    local orig = OS.new"
      out[#out + 1] = "    function OS.new(game, onDone)"
      out[#out + 1] = "      local self = orig(game, onDone)"
      out[#out + 1] = "      local gfx = game and game.data and game.data.field"
      out[#out + 1] = "        and game.data.field.oakSpeech"
      out[#out + 1] = "      if type(gfx) ~= \"table\" then return self end"
      out[#out + 1] = "      local function load(path)"
      out[#out + 1] = "        if type(path) == \"table\" then path = path.path end"
      out[#out + 1] = "        if type(path) ~= \"string\" or path == \"\" then return nil end"
      out[#out + 1] = "        local Assets = require(\"src.render.Assets\")"
      out[#out + 1] = "        local ok, img = pcall(Assets.image, path)"
      out[#out + 1] = "        if ok and img then return img end"
      out[#out + 1] = "        ok, img = pcall(love.graphics.newImage, path)"
      out[#out + 1] = "        return ok and img or nil"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local oak, rival = load(gfx.oakPic), load(gfx.rivalPic)"
      out[#out + 1] = "      local player, demo = load(gfx.playerPic), load(gfx.demoPic)"
      out[#out + 1] = "      if oak then self.oakPic = oak end"
      out[#out + 1] = "      if rival then self.rivalPic = rival end"
      out[#out + 1] = "      if player then self.playerPic = player end"
      out[#out + 1] = "      if demo then self.demoPic = demo end"
      out[#out + 1] = "      return self"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local surfGfx = project.menuGfx and project.menuGfx.surfPikachu
    local surfMini = project.minigames and project.minigames.surf
    local hasSurfArt = type(surfGfx) == "table" and next(surfGfx)
    local surfTexts, surfSong
    if type(surfMini) == "table" then
      if type(surfMini.texts) == "table" then
        surfTexts = {}
        for k, v in pairs(surfMini.texts) do
          if type(k) == "string" and type(v) == "string" and v ~= "" then
            surfTexts[k] = v
          elseif type(k) == "string" and type(v) == "table" and v[1] then
            surfTexts[k] = table.concat(v, "\n")
          end
        end
        if not next(surfTexts) then surfTexts = nil end
      end
      if type(surfMini.music) == "string" and surfMini.music ~= "" then
        surfSong = surfMini.music
      end
    end
    if hasSurfArt or surfTexts or surfSong then
      out[#out + 1] = "  -- Surfing Pikachu minigame (SurfingMinigame.new hardcodes paths / music)"
      out[#out + 1] = "  do"
      if hasSurfArt then
        out[#out + 1] = "    local _g = " .. rewriteModPaths(
          emitTableLiteral(stripEditorFields(deepCopy(surfGfx)), 2))
      else
        out[#out + 1] = "    local _g = {}"
      end
      if surfTexts then
        out[#out + 1] = "    local _t = " .. emitTableLiteral(surfTexts, 2)
      else
        out[#out + 1] = "    local _t = {}"
      end
      if surfSong then
        out[#out + 1] = string.format("    local _song = %s", escapeStr(surfSong))
      else
        out[#out + 1] = "    local _song = nil"
      end
      out[#out + 1] = "    local SM = require(\"src.ui.SurfingMinigame\")"
      out[#out + 1] = "    local orig = SM.new"
      out[#out + 1] = "    function SM.new(game, onDone, skipTitle)"
      out[#out + 1] = "      local self = orig(game, onDone, skipTitle)"
      out[#out + 1] = "      local function load(path)"
      out[#out + 1] = "        if type(path) == \"table\" then path = path.path or path.sheet or path.image end"
      out[#out + 1] = "        if type(path) ~= \"string\" or path == \"\" then return nil end"
      out[#out + 1] = "        local Assets = require(\"src.render.Assets\")"
      out[#out + 1] = "        local ok, img = pcall(Assets.image, path)"
      out[#out + 1] = "        if ok and img then return img end"
      out[#out + 1] = "        ok, img = pcall(love.graphics.newImage, path)"
      out[#out + 1] = "        return ok and img or nil"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local gfx = game and game.data and game.data.field"
      out[#out + 1] = "        and game.data.field.surfPikachu"
      out[#out + 1] = "      if type(gfx) ~= \"table\" then gfx = _g end"
      out[#out + 1] = "      local G = love.graphics"
      out[#out + 1] = "      local bg = load(gfx.bg)"
      out[#out + 1] = "      local ob = load(gfx.sprites)"
      out[#out + 1] = "      local intro = load(gfx.intro)"
      out[#out + 1] = "      local titleBg = load(gfx.titleBg)"
      out[#out + 1] = "      if bg and G and G.newQuad then"
      out[#out + 1] = "        self.bg = bg"
      out[#out + 1] = "        self.tq = {}"
      out[#out + 1] = "        local bgW, bgH = bg:getDimensions()"
      out[#out + 1] = "        for n = 0, 64 do"
      out[#out + 1] = "          self.tq[n] = G.newQuad((n % 5) * 8, math.floor(n / 5) * 8, 8, 8, bgW, bgH)"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if ob and G and G.newQuad then"
      out[#out + 1] = "        self.ob = ob"
      out[#out + 1] = "        self.oq = {}"
      out[#out + 1] = "        local obW, obH = ob:getDimensions()"
      out[#out + 1] = "        for n = 0, 255 do"
      out[#out + 1] = "          self.oq[n] = G.newQuad((n % 16) * 8, math.floor(n / 16) * 8, 8, 8, obW, obH)"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if intro and G and G.newQuad then"
      out[#out + 1] = "        self.intro = intro"
      out[#out + 1] = "        local iW, iH = intro:getDimensions()"
      out[#out + 1] = "        self.iq = {}"
      out[#out + 1] = "        for n = 0, 143 do"
      out[#out + 1] = "          self.iq[n] = G.newQuad((n % 12) * 8, math.floor(n / 12) * 8, 8, 8, iW, iH)"
      out[#out + 1] = "        end"
      out[#out + 1] = "        self.introPikaQuad1 = G.newQuad(0, 0, 24, 32, iW, iH)"
      out[#out + 1] = "        self.introPikaQuad2 = G.newQuad(24, 0, 24, 32, iW, iH)"
      out[#out + 1] = "        self.introPikaQuad3 = G.newQuad(48, 0, 24, 32, iW, iH)"
      out[#out + 1] = "        self.introLogoQuad = G.newQuad(0, 32, 96, 32, iW, iH)"
      out[#out + 1] = "        self.introTextQuad = G.newQuad(0, 64, 96, 32, iW, iH)"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if titleBg then self.titleBg = titleBg end"
      out[#out + 1] = "      if _song then"
      out[#out + 1] = "        require(\"src.core.Music\").play(game and game.data, _song)"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if next(_t) then"
      out[#out + 1] = "        local function wrap(origDrawFn)"
      out[#out + 1] = "          if type(origDrawFn) ~= \"function\" then return origDrawFn end"
      out[#out + 1] = "          return function(screen)"
      out[#out + 1] = "            local Font = require(\"src.render.Font\")"
      out[#out + 1] = "            local origDraw = Font.draw"
      out[#out + 1] = "            Font.draw = function(text, x, y, ...)"
      out[#out + 1] = "              text = tostring(text or \"\")"
      out[#out + 1] = "              if text == \"PIKACHU'S BEACH\" and _t.beach then text = _t.beach"
      out[#out + 1] = "              elseif text == \"PRESS START\" and _t.pressStart then text = _t.pressStart"
      out[#out + 1] = "              elseif text == \"Hi-Score!!\" and _t.hiScoreRecord then text = _t.hiScoreRecord"
      out[#out + 1] = "              elseif _t.hiScore and text:sub(1, 8) == \"Hi-Score\" then"
      out[#out + 1] = "                if _t.hiScore:find(\"%\", 1, true) then"
      out[#out + 1] = "                  text = string.format(_t.hiScore, screen.hiScore or 0)"
      out[#out + 1] = "                else text = _t.hiScore end"
      out[#out + 1] = "              elseif text == \"HP Left\" and _t.hpLeft then text = _t.hpLeft"
      out[#out + 1] = "              elseif text == \"Radness\" and _t.radness then text = _t.radness"
      out[#out + 1] = "              elseif text == \"Total\" and _t.total then text = _t.total"
      out[#out + 1] = "              elseif text == \"Pts\" and _t.pts then text = _t.pts end"
      out[#out + 1] = "              return origDraw(text, x, y, ...)"
      out[#out + 1] = "            end"
      out[#out + 1] = "            local ok, err = pcall(origDrawFn, screen)"
      out[#out + 1] = "            Font.draw = origDraw"
      out[#out + 1] = "            if not ok then error(err) end"
      out[#out + 1] = "          end"
      out[#out + 1] = "        end"
      out[#out + 1] = "        self.drawTitleScreen = wrap(self.drawTitleScreen)"
      out[#out + 1] = "        self.drawResultsOutro = wrap(self.drawResultsOutro)"
      out[#out + 1] = "      end"
      out[#out + 1] = "      return self"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end

    local cardGfx = project.trainerCard
    if type(cardGfx) == "table" and next(cardGfx) then
      out[#out + 1] = "  -- Trainer card sheets (TrainerCard.new hardcodes generated paths)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _tc = " .. rewriteModPaths(emitTableLiteral(cardGfx, 2))
      out[#out + 1] = "    local TC = require(\"src.ui.TrainerCard\")"
      out[#out + 1] = "    local orig = TC.new"
      out[#out + 1] = "    function TC.new(game, opts)"
      out[#out + 1] = "      local self = orig(game, opts)"
      out[#out + 1] = "      local function load(path)"
      out[#out + 1] = "        if type(path) == \"table\" then path = path.path end"
      out[#out + 1] = "        if type(path) ~= \"string\" or path == \"\" then return nil end"
      out[#out + 1] = "        local Assets = require(\"src.render.Assets\")"
      out[#out + 1] = "        local ok, img = pcall(Assets.image, path)"
      out[#out + 1] = "        if ok and img then return img end"
      out[#out + 1] = "        ok, img = pcall(love.graphics.newImage, path)"
      out[#out + 1] = "        return ok and img or nil"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local function quads16(img, count, stride, x0, y0)"
      out[#out + 1] = "        local q = {}"
      out[#out + 1] = "        local iw, ih = img:getDimensions()"
      out[#out + 1] = "        for i = 0, count - 1 do"
      out[#out + 1] = "          q[i] = love.graphics.newQuad(x0 or 0, (y0 or 0) + i * stride, 16, 16, iw, ih)"
      out[#out + 1] = "        end"
      out[#out + 1] = "        return q"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local sheet = load(_tc.badges)"
      out[#out + 1] = "      if sheet then"
      out[#out + 1] = "        self.faces = { img = sheet, quads = quads16(sheet, 8, 32, 0, 0) }"
      out[#out + 1] = "        self.badges = { img = sheet, quads = quads16(sheet, 8, 32, 0, 16) }"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local nums = load(_tc.numbers)"
      out[#out + 1] = "      if nums then"
      out[#out + 1] = "        self.nums = { img = nums, quads = {} }"
      out[#out + 1] = "        local iw, ih = nums:getDimensions()"
      out[#out + 1] = "        for i = 0, 7 do"
      out[#out + 1] = "          self.nums.quads[i] = love.graphics.newQuad((i % 2) * 8, math.floor(i / 2) * 8, 8, 8, iw, ih)"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local frame = load(_tc.frame)"
      out[#out + 1] = "      if frame then"
      out[#out + 1] = "        self.frame = { img = frame, quads = {} }"
      out[#out + 1] = "        for i = 0, 8 do"
      out[#out + 1] = "          self.frame.quads[i] = love.graphics.newQuad((i % 3) * 8, math.floor(i / 3) * 8, 8, 8, frame:getDimensions())"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "      local circle = load(_tc.circle)"
      out[#out + 1] = "      if circle then self.circle = circle end"
      out[#out + 1] = "      return self"
      out[#out + 1] = "    end"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- font pages
  local fontIds = {}
  for fid in pairs(project.font or {}) do fontIds[#fontIds + 1] = fid end
  table.sort(fontIds)
  for _, fid in ipairs(fontIds) do
    local raw = project.font[fid]
    if type(raw) == "table" then
      local rec = stripEditorFields(raw)
      local verb = emitVerb(raw)
      local lit = rewriteModPaths(emitTableLiteral(rec, 1))
      out[#out + 1] = string.format("  mod.content.font:%s(%q, %s)",
        verb, fid, lit)
      out[#out + 1] = ""
    end
  end

  ModWriter.emitUiScripts(out, project)
  ModWriter.emitUiTrueColor(out, project)
  ModWriter.emitCustomUi(out, project, gen2)

  -- engine Strings() overrides
  local strIds = {}
  for sid in pairs(project.strings or {}) do strIds[#strIds + 1] = sid end
  table.sort(strIds)
  for _, sid in ipairs(strIds) do
    local body = project.strings[sid]
    if type(body) == "string" and body ~= "" then
      out[#out + 1] = string.format("  mod.content.strings:override(%q, %s)",
        sid, escapeStr(body))
    end
  end
  if #strIds > 0 then out[#out + 1] = "" end

  -- Player overworld remaps + battle/intro pics.
  -- Gen1: field.playerSprites / field.playerPics (Schemas.field).
  -- Gold: field is gated; write gen2PlayerSprites + gen2MenuGfx / playerPic.
  if type(project.playerSprites) == "table" then
    local ps = {}
    for k, v in pairs(project.playerSprites) do
      if type(k) == "string" and type(v) == "string" and v ~= "" then
        ps[k] = v
      end
    end
    if next(ps) then
      if gen2 then
        out[#out + 1] = "  -- Gold player state sprites (FieldMoves.spriteId)"
        out[#out + 1] = "  do"
        out[#out + 1] = "    local _ps = " .. emitTableLiteral(ps, 2)
        out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
        out[#out + 1] = "      local data = ev and ev.data"
        out[#out + 1] = "      if type(data) ~= \"table\" then return end"
        out[#out + 1] = "      data.gen2PlayerSprites = data.gen2PlayerSprites or {}"
        out[#out + 1] = "      for k, v in pairs(_ps) do data.gen2PlayerSprites[k] = v end"
        out[#out + 1] = "    end)"
        out[#out + 1] = "  end"
        out[#out + 1] = ""
      else
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)",
          "playerSprites", emitTableLiteral(ps, 1))
        out[#out + 1] = ""
      end
    end
  end

  if type(project.playerPics) == "table" then
    local pp = {}
    for k, v in pairs(project.playerPics) do
      if type(k) == "string" and type(v) == "string" and v ~= "" then
        pp[k] = v
      end
    end
    if next(pp) then
      local lit = rewriteModPaths(emitTableLiteral(pp, 1))
      if gen2 then
        out[#out + 1] = "  -- Gold player battle / intro pics (gen2MenuGfx + playerPic)"
        out[#out + 1] = "  do"
        out[#out + 1] = "    local _pp = " .. lit
        out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
        out[#out + 1] = "      local data = ev and ev.data"
        out[#out + 1] = "      if type(data) ~= \"table\" then return end"
        out[#out + 1] = "      local gfx = data.gen2MenuGfx or data.menu_gfx"
        out[#out + 1] = "      if type(gfx) ~= \"table\" then"
        out[#out + 1] = "        gfx = {}; data.gen2MenuGfx = gfx; data.menu_gfx = gfx"
        out[#out + 1] = "      end"
        out[#out + 1] = "      gfx.battleHud = gfx.battleHud or {}"
        out[#out + 1] = "      if _pp.back then gfx.battleHud.playerBack = _pp.back end"
        out[#out + 1] = "      if _pp.backFemale then gfx.battleHud.playerBackFemale = _pp.backFemale end"
        out[#out + 1] = "      if _pp.demoBack then gfx.battleHud.dudeBack = _pp.demoBack end"
        out[#out + 1] = "      if _pp.front then data.playerPic = _pp.front end"
        out[#out + 1] = "      if _pp.frontFemale then data.playerPicFemale = _pp.frontFemale end"
        out[#out + 1] = "    end)"
        out[#out + 1] = "  end"
        out[#out + 1] = ""
      else
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)",
          "playerPics", lit)
        out[#out + 1] = ""
      end
    end
  end

  -- Gen1 field.* buckets (Schemas.GEN2.field = false — drop on Gold).
  if not gen2 then
    -- field.ledges (deep-merge lists append; emit only author-added rows)
    if type(project.ledges) == "table" and #project.ledges > 0 then
      local rows = {}
      for _, ledge in ipairs(project.ledges) do
        if type(ledge) == "table" then
          rows[#rows + 1] = stripEditorFields(ledge)
        end
      end
      if #rows > 0 then
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)",
          "ledges", emitTableLiteral(rows, 1))
        out[#out + 1] = ""
      end
    end

    -- field.hiddenItems
    if type(project.hiddenItems) == "table" and next(project.hiddenItems) then
      out[#out + 1] = string.format(
        "  mod.content.field:patch(%q, %s)",
        "hiddenItems", emitTableLiteral(project.hiddenItems, 1))
      out[#out + 1] = ""
    end

    -- field.badgeGates (false = suppress / DELETE so deep-merge removes it)
    if type(project.badgeGates) == "table" then
      local gates, gateDelete = {}, {}
      for mid, gate in pairs(project.badgeGates) do
        if gate == false then
          gateDelete[#gateDelete + 1] = mid
        elseif type(gate) == "table" then
          gates[mid] = stripEditorFields(gate)
        end
      end
      if next(gates) then
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)",
          "badgeGates", emitTableLiteral(gates, 1))
        out[#out + 1] = ""
      end
      table.sort(gateDelete)
      for _, mid in ipairs(gateDelete) do
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, { [%q] = mod.DELETE })",
          "badgeGates", mid)
        out[#out + 1] = ""
      end
    end

    -- field.darkMaps (maps that need FLASH until lit)
    if type(project.darkMaps) == "table" and type(project.darkMaps.maps) == "table" then
      local dm = { maps = {} }
      for i, mid in ipairs(project.darkMaps.maps) do
        if type(mid) == "string" and mid ~= "" then
          dm.maps[#dm.maps + 1] = mid
        end
      end
      if type(project.darkMaps.palOffset) == "number" then
        dm.palOffset = project.darkMaps.palOffset
      end
      out[#out + 1] = string.format(
        "  mod.content.field:patch(%q, %s)",
        "darkMaps", emitTableLiteral(dm, 1))
      out[#out + 1] = ""
    end
  end

  -- Gen1 field.trades / Gold npc_trades (events.lua NPC trade rows)
  if type(project.trades) == "table" and #project.trades > 0 then
    if gen2 then
      for i, t in ipairs(project.trades) do
        if type(t) == "table" and t.give and t.get then
          local id = t.id
          if id == nil then id = i - 1 end
          local row = {
            id = id,
            dialog = t.dialog,
            give = t.give,
            get = t.get,
            giveIndex = t.giveIndex,
            getIndex = t.getIndex,
            nickname = t.nickname,
            dvs = type(t.dvs) == "table" and {
              tonumber(t.dvs[1]) or 0, tonumber(t.dvs[2]) or 0,
            } or nil,
            item = t.item,
            otId = tonumber(t.otId) or 0,
            otName = t.otName,
            gender = t.gender,
          }
          out[#out + 1] = string.format(
            "  mod.content.npc_trades:override(%q, %s)",
            tostring(id), emitTableLiteral(row, 1))
          out[#out + 1] = ""
        end
      end
    else
      local rows = {}
      for _, t in ipairs(project.trades) do
        if type(t) == "table" and t.give and t.get then
          rows[#rows + 1] = {
            give = t.give, get = t.get,
            dialogset = tonumber(t.dialogset) or 1,
            nickname = t.nickname,
          }
        end
      end
      if #rows > 0 then
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)",
          "trades", emitTableLiteral(rows, 1))
        out[#out + 1] = ""
      end
    end
  end

  -- field.flyOrder / field.flyWarps (Gen1 Town Map + Fly; gated on Gold)
  if not gen2 then
    if type(project.flyOrder) == "table" and #project.flyOrder > 0 then
      local order = {}
      for _, mid in ipairs(project.flyOrder) do
        if type(mid) == "string" and mid ~= "" then
          order[#order + 1] = mid
        end
      end
      if #order > 0 then
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)",
          "flyOrder", emitTableLiteral(order, 1))
        out[#out + 1] = ""
      end
    end
    if type(project.flyWarps) == "table" and next(project.flyWarps) then
      local warps = {}
      for mid, spot in pairs(project.flyWarps) do
        if type(mid) == "string" and type(spot) == "table" then
          warps[mid] = {
            x = tonumber(spot.x) or 0,
            y = tonumber(spot.y) or 0,
          }
        end
      end
      if next(warps) then
        out[#out + 1] = string.format(
          "  mod.content.field:patch(%q, %s)",
          "flyWarps", emitTableLiteral(warps, 1))
        out[#out + 1] = ""
      end
    end
  end

  -- Gold fly points: gen2Landmarks.spawns landing coords. FieldMoves has
  -- no setFlyPoints; SPAWN_HOME is also copied to SPAWN_NEW_BARK.
  if gen2 and type(project.flyPoints) == "table" and #project.flyPoints > 0 then
    local rows, spawns = {}, {}
    for _, row in ipairs(project.flyPoints) do
      if type(row) == "table" and type(row.landmark) == "string" and row.landmark ~= ""
          and type(row.spawn) == "string" and row.spawn ~= "" then
        rows[#rows + 1] = {
          landmark = row.landmark, spawn = row.spawn,
          flag = tonumber(row.flag) or 0,
        }
        if type(row.map) == "string" and row.map ~= "" then
          spawns[row.spawn] = {
            map = row.map, x = tonumber(row.x) or 0, y = tonumber(row.y) or 0,
          }
        end
      end
    end
    if #rows > 0 then
      out[#out + 1] = "  -- Gold fly points (gen2Landmarks.spawns)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local _flySpawns = " .. emitTableLiteral(spawns, 1)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) ~= \"table\" then return end"
      out[#out + 1] = "      local lm = data.gen2Landmarks or data.landmarks"
      out[#out + 1] = "      if type(lm) ~= \"table\" then return end"
      out[#out + 1] = "      lm.spawns = lm.spawns or {}"
      out[#out + 1] = "      for spawnId, spot in pairs(_flySpawns) do"
      out[#out + 1] = "        lm.spawns[spawnId] = spot"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if lm.spawns.SPAWN_HOME and not lm.spawns.SPAWN_NEW_BARK then"
      out[#out + 1] = "        lm.spawns.SPAWN_NEW_BARK = lm.spawns.SPAWN_HOME"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Lab starter remap (pokemon.before_give): Oak on Gen1, Elm on Gold.
  local remap = project.starterRemap
  if type(remap) == "table" and next(remap) then
    local has = false
    for _, to in pairs(remap) do
      if type(to) == "table" and to.species and to.species ~= "" then
        has = true; break
      elseif type(to) == "string" and to ~= "" then
        has = true; break
      end
    end
    if has then
      local labMap = gen2 and "ELMS_LAB" or "OAKS_LAB"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local remap = {"
      local keys = {}
      for from in pairs(remap) do keys[#keys + 1] = from end
      table.sort(keys)
      for _, from in ipairs(keys) do
        local to = remap[from]
        local sp, lv
        if type(to) == "table" then
          sp, lv = to.species, tonumber(to.level) or 5
        else
          sp, lv = to, 5
        end
        if sp and sp ~= "" then
          out[#out + 1] = string.format(
            "      [%q] = { species = %q, level = %d },", from, sp, lv)
        end
      end
      out[#out + 1] = "    }"
      out[#out + 1] = "    mod.events:on(\"pokemon.before_give\", function(gift)"
      out[#out + 1] = "      local ctx = gift.ctx or {}"
      out[#out + 1] = "      local map = ctx.overworld and ctx.overworld.map"
      out[#out + 1] = "      local mapId = ctx.mapId or (map and map.id)"
      out[#out + 1] = string.format(
        "      if mapId ~= %q then return end", labMap)
      if not gen2 then
        out[#out + 1] = "      local save = ctx.save or (ctx.game and ctx.game.save)"
        out[#out + 1] = "      if save and save.flags and save.flags.EVENT_GOT_STARTER then return end"
      end
      out[#out + 1] = "      local hit = remap[gift.species]"
      out[#out + 1] = "      if not hit then return end"
      out[#out + 1] = "      gift.species = hit.species"
      out[#out + 1] = "      gift.level = hit.level"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Gen 2 shiny encounter rate (denominator). Mon.rollEncounterDVs reads
  -- data.shinyRate; unset keeps the cart DV-pattern odds (~1/8192).
  if gen2 and tonumber(project.shinyRate) and tonumber(project.shinyRate) >= 1 then
    local rate = math.floor(tonumber(project.shinyRate))
    out[#out + 1] = "  -- Shiny encounter rate (1 / N; Mon.rollEncounterDVs)"
    out[#out + 1] = "  do"
    out[#out + 1] = string.format("    local shinyRate = %d", rate)
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
    out[#out + 1] = "      local data = ev and ev.data"
    out[#out + 1] = "      if type(data) == \"table\" then data.shinyRate = shinyRate end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  -- Gen 2 wild flee lists (data.fleeMons, read by Battle:tryEnemyFlee).
  if gen2 and type(project.fleeMons) == "table" and next(project.fleeMons) then
    local flee = {}
    for _, key in ipairs({ "always", "often", "sometimes" }) do
      if type(project.fleeMons[key]) == "table" then
        local list = {}
        for _, id in ipairs(project.fleeMons[key]) do
          if type(id) == "string" and id ~= "" then list[#list + 1] = id end
        end
        flee[key] = list
      end
    end
    local oftenRoll = tonumber(project.fleeMons.oftenRoll)
    local sometimesRoll = tonumber(project.fleeMons.sometimesRoll)
    if oftenRoll then flee.oftenRoll = math.max(0, math.min(256, math.floor(oftenRoll))) end
    if sometimesRoll then
      flee.sometimesRoll = math.max(0, math.min(256, math.floor(sometimesRoll)))
    end
    if next(flee) then
      out[#out + 1] = "  -- Wild flee lists (Battle:tryEnemyFlee)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local fleeMons = " .. emitTableLiteral(flee, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
      out[#out + 1] = "      local data = ev and ev.data"
      out[#out + 1] = "      if type(data) == \"table\" then data.fleeMons = fleeMons end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Gen 2 friendship (Happiness.CHANGES and the thresholds the battle reads).
  if gen2 and type(project.happiness) == "table" and next(project.happiness) then
    local happiness = {}
    local function byte(key)
      local n = tonumber(project.happiness[key])
      if not n then return end
      n = math.floor(n)
      if n < 0 then n = 0 end
      if n > 255 then n = 255 end
      happiness[key] = n
    end
    byte("base")
    byte("friendBall")
    byte("toEvolve")
    byte("threshold1")
    byte("threshold2")
    local stepGain = tonumber(project.happiness.stepGain)
    if stepGain ~= nil then
      stepGain = math.floor(stepGain)
      if stepGain < -255 then stepGain = -255 end
      if stepGain > 255 then stepGain = 255 end
      happiness.stepGain = stepGain
    end
    local stepSkip = tonumber(project.happiness.stepSkip)
    if stepSkip ~= nil then
      stepSkip = math.floor(stepSkip)
      if stepSkip < 0 then stepSkip = 0 end
      if stepSkip > 255 then stepSkip = 255 end
      happiness.stepSkip = stepSkip
    end
    if type(project.happiness.changes) == "table" then
      local changes = {}
      for i, row in ipairs(project.happiness.changes) do
        if type(row) == "table" then
          local function cell(n)
            n = math.floor(tonumber(n) or 0)
            if n < -255 then return -255 end
            if n > 255 then return 255 end
            return n
          end
          changes[i] = { cell(row[1]), cell(row[2]), cell(row[3]) }
        end
      end
      if #changes > 0 then happiness.changes = changes end
    end
    if next(happiness) then
      out[#out + 1] = "  -- Friendship amounts (Happiness.change / step / evolve)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local happiness = " .. emitTableLiteral(happiness, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Happiness = require(\"src.core.gen2.Happiness\")"
      out[#out + 1] = "      local Evolution = require(\"src.core.gen2.Evolution\")"
      out[#out + 1] = "      local Catching = require(\"src.battle.gen2.Catching\")"
      out[#out + 1] = "      if happiness.base ~= nil then Happiness.BASE = happiness.base end"
      out[#out + 1] = "      if happiness.friendBall ~= nil then"
      out[#out + 1] = "        Happiness.FRIEND_BALL = happiness.friendBall"
      out[#out + 1] = "        Catching.FRIEND_BALL_HAPPINESS = happiness.friendBall"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if happiness.toEvolve ~= nil then"
      out[#out + 1] = "        Happiness.TO_EVOLVE = happiness.toEvolve"
      out[#out + 1] = "        Evolution.HAPPINESS_TO_EVOLVE = happiness.toEvolve"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if happiness.threshold1 ~= nil then Happiness.THRESHOLD_1 = happiness.threshold1 end"
      out[#out + 1] = "      if happiness.threshold2 ~= nil then Happiness.THRESHOLD_2 = happiness.threshold2 end"
      out[#out + 1] = "      if happiness.stepGain ~= nil then Happiness.STEP_GAIN = happiness.stepGain end"
      out[#out + 1] = "      if happiness.stepSkip ~= nil then Happiness.STEP_SKIP = happiness.stepSkip end"
      out[#out + 1] = "      if type(happiness.changes) == \"table\" then"
      out[#out + 1] = "        for i, row in ipairs(happiness.changes) do"
      out[#out + 1] = "          Happiness.CHANGES[i] = { row[1], row[2], row[3] }"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Gen 2 critical-hit ladder and damage roll (Damage.criticalChance / calc).
  if type(project.hitRules) == "table" then
    local bag = project.hitRules
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local function hitList()
      if type(bag.multiHit) ~= "table" then return nil end
      local list = {}
      for i, n in ipairs(bag.multiHit) do
        n = math.floor(tonumber(n) or 2)
        if n < 1 then n = 1 end
        if n > 16 then n = 16 end
        list[i] = n
      end
      if #list == 0 then return nil end
      return "{ " .. table.concat(list, ", ") .. " }"
    end
    local hits = hitList()
    if not gen2 then
      local lines = {}
      if hits then lines[#lines + 1] = "    MoveEffects.MULTI_HIT = " .. hits end
      local double = take("doubleHits", 1, 16)
      if double ~= nil then lines[#lines + 1] = "    MoveEffects.DOUBLE_HITS = " .. double end
      if #lines > 0 then
        out[#out + 1] = "  -- Hit counts"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local MoveEffects = require(\"src.battle.MoveEffects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    else
      local lines = {}
      if hits then lines[#lines + 1] = "      Effects.MULTI_HIT = " .. hits end
      local double = take("doubleHits", 1, 16)
      if double ~= nil then
        lines[#lines + 1] = "      Effects.HIT_COUNTS.EFFECT_DOUBLE_HIT = " .. double
        lines[#lines + 1] = "      Effects.HIT_COUNTS.EFFECT_POISON_MULTI_HIT = " .. double
      end
      local triple = take("tripleHits", 1, 16)
      if triple ~= nil then lines[#lines + 1] = "      Effects.HIT_COUNTS.EFFECT_TRIPLE_KICK = " .. triple end
      local perish = take("perish", 1, 16)
      if perish ~= nil then lines[#lines + 1] = "      Effects.PERISH_TURNS = " .. perish end
      local encoreMin = take("encoreMin", 0, 16)
      if encoreMin ~= nil then lines[#lines + 1] = "      Effects.ENCORE_MIN = " .. encoreMin end
      local encoreSpan = take("encoreSpan", 1, 16)
      if encoreSpan ~= nil then lines[#lines + 1] = "      Effects.ENCORE_SPAN = " .. encoreSpan end
      if #lines > 0 then
        out[#out + 1] = "  -- Hit counts"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
  end

  if type(project.xItem) == "table" and project.xItem.stages ~= nil then
    local n = math.floor(tonumber(project.xItem.stages) or 1)
    if n < 0 then n = 0 end
    if n > 6 then n = 6 end
    local path = gen2 and "src.battle.gen2.Battle" or "src.inventory.ItemEffects"
    local owner = gen2 and "Battle" or "ItemEffects"
    out[#out + 1] = "  -- X items"
    out[#out + 1] = "  do"
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      local " .. owner .. " = require(\"" .. path .. "\")"
    out[#out + 1] = "      " .. owner .. ".X_STAGE = " .. n
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  if type(project.vitaminRules) == "table" then
    local function take(key, maxV)
      local n = project.vitaminRules[key]
      if n == nil then return nil end
      n = math.floor(tonumber(n) or 0)
      if n < 0 then n = 0 end
      if n > maxV then n = maxV end
      return n
    end
    local gain = take("gain", 65535)
    local cap = take("cap", 65535)
    if gain ~= nil or cap ~= nil then
      local path = gen2 and "src.core.gen2.ItemEffects" or "src.inventory.ItemEffects"
      out[#out + 1] = "  -- Vitamins"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local ItemEffects = require(\"" .. path .. "\")"
      if gain ~= nil then out[#out + 1] = "      ItemEffects.VITAMIN_GAIN = " .. gain end
      if cap ~= nil then out[#out + 1] = "      ItemEffects.VITAMIN_CAP = " .. cap end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if type(project.repelSteps) == "table" then
    local allowed = { REPEL = true, SUPER_REPEL = true, MAX_REPEL = true }
    local lines = {}
    for id, amount in pairs(project.repelSteps) do
      if allowed[id] then
        local n = math.floor(tonumber(amount) or 0)
        if n < 0 then n = 0 end
        if n > 999 then n = 999 end
        local field = gen2 and "World.REPEL_STEPS." or "ItemEffects.REPEL_STEPS."
        lines[#lines + 1] = "      " .. field .. id .. " = " .. n
      end
    end
    if #lines > 0 then
      local path = gen2 and "src.world.gen2.World" or "src.inventory.ItemEffects"
      local owner = gen2 and "World" or "ItemEffects"
      out[#out + 1] = "  -- Repel"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local " .. owner .. " = require(\"" .. path .. "\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if type(project.ppRestore) == "table" then
    local allowed = gen2
      and { ETHER = true, ELIXER = true, MYSTERYBERRY = true }
      or { ETHER = true, ELIXER = true }
    local lines = {}
    for id, amount in pairs(project.ppRestore) do
      if allowed[id] then
        local n = math.floor(tonumber(amount) or 0)
        if n < 0 then n = 0 end
        if n > 63 then n = 63 end
        if gen2 then
          lines[#lines + 1] = "      ItemEffects.RESTORE_PP." .. id .. ".amount = " .. n
        else
          lines[#lines + 1] = "      ItemEffects.PP_RESTORE." .. id .. " = " .. n
        end
      end
    end
    if #lines > 0 then
      local path = gen2 and "src.core.gen2.ItemEffects" or "src.inventory.ItemEffects"
      out[#out + 1] = "  -- PP restore"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local ItemEffects = require(\"" .. path .. "\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if type(project.reviveRules) == "table" and project.reviveRules.div ~= nil then
    local n = math.floor(tonumber(project.reviveRules.div) or 2)
    if n < 1 then n = 1 end
    if n > 16 then n = 16 end
    local path = gen2 and "src.core.gen2.ItemEffects" or "src.inventory.ItemEffects"
    out[#out + 1] = "  -- Revive"
    out[#out + 1] = "  do"
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      local ItemEffects = require(\"" .. path .. "\")"
    out[#out + 1] = "      ItemEffects.REVIVE_DIV = " .. n
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  if type(project.ppRules) == "table" then
    local pp = project.ppRules
    local function take(key, minV, maxV)
      local n = pp[key]
      if n == nil then return nil end
      n = math.floor(tonumber(n) or 0)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local owner = gen2 and "Mon" or "ItemEffects"
    local lines = {}
    local function set(field, key, minV, maxV)
      local n = take(key, minV, maxV)
      if n == nil then return end
      lines[#lines + 1] = "      " .. owner .. "." .. field .. " = " .. n
    end
    set(gen2 and "PP_DIV" or "PP_DIV", "div", 1, 255)
    if gen2 then set("PP_BONUS_CAP", "cap", 0, 63) end
    set("PP_MAX_UPS", "maxUps", 0, 3)
    if #lines > 0 then
      local modPath = gen2 and "src.battle.gen2.Mon" or "src.inventory.ItemEffects"
      out[#out + 1] = "  -- PP Up"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local " .. owner .. " = require(\"" .. modPath .. "\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if type(project.effort) == "table" then
    local e = project.effort
    local function take(key, minV, maxV)
      local n = e[key]
      if n == nil then return nil end
      n = math.floor(tonumber(n) or 0)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local lines = {}
    local function set(field, key, minV, maxV)
      local n = take(key, minV, maxV)
      if n == nil then return end
      lines[#lines + 1] = "      Target." .. field .. " = " .. n
    end
    set("MAX_STAT_EXP", "cap", 0, 65535)
    if gen2 then
      set("STAT_EXP_POKERUS", "pokerus", 0, 16)
      set("STAT_EXP_SHARE_DIV", "shareDiv", 1, 16)
    end
    if #lines > 0 then
      local owner = gen2 and "Mon" or "Stats"
      local modPath = gen2 and "src.battle.gen2.Mon" or "src.pokemon.Stats"
      out[#out + 1] = "  -- Effort"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local " .. owner .. " = require(\"" .. modPath .. "\")"
      for _, line in ipairs(lines) do
        out[#out + 1] = line:gsub("Target", owner)
      end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if type(project.catchMath) == "table" then
    local c = project.catchMath
    local function take(key, minV, maxV)
      local n = c[key]
      if n == nil then return nil end
      n = math.floor(tonumber(n) or 0)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local owner = gen2 and "Catching" or "Catching"
    local lines = {}
    local function set(field, key, minV, maxV)
      local n = take(key, minV, maxV)
      if n == nil then return end
      lines[#lines + 1] = "      Catching." .. field .. " = " .. n
    end
    if gen2 then
      set("HP_MAX_MULT", "maxMult", 0, 16)
      set("HP_CUR_MULT", "curMult", 0, 16)
      set("HP_OVERFLOW", "overflow", 1, 9999)
      set("HP_SHIFT", "shift", 1, 255)
      set("HP_LOW", "lowByte", 1, 9999)
      set("CATCH_DICE", "catchDice", 1, 9999)
    else
      set("HP_DIV", "hpDiv", 1, 255)
      set("HP_SCALE", "hpScale", 0, 255)
      set("FACTOR_CAP", "factorCap", 0, 255)
      set("WOBBLE_NUM", "wobbleNum", 0, 255)
      set("WOBBLE_DEN", "wobbleDen", 1, 255)
      set("SHAKE_BONUS", "shakeBonus", 0, 255)
      set("SHAKE_1", "shake1", 0, 255)
      set("SHAKE_2", "shake2", 0, 255)
      set("SHAKE_3", "shake3", 0, 255)
      set("CHECK_SPAN", "checkSpan", 1, 256)
    end
    if #lines > 0 then
      local modPath = gen2 and "src.battle.gen2.Catching" or "src.battle.Catching"
      out[#out + 1] = "  -- Catch formula"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local " .. owner .. " = require(\"" .. modPath .. "\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  require("WobbleOdds").emit(project, nil, out)

  if type(project.statCalc) == "table" then
    local sc = project.statCalc
    local function take(key, minV, maxV)
      local n = sc[key]
      if n == nil then return nil end
      n = math.floor(tonumber(n) or 0)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local owner = gen2 and "Mon" or "Stats"
    local lines = {}
    local function set(field, key, minV, maxV)
      local n = take(key, minV, maxV)
      if n == nil then return end
      lines[#lines + 1] = "      " .. owner .. "." .. field .. " = " .. n
    end
    set("BASE_MULT", "baseMult", 0, 16)
    set("EV_DIV", "evDiv", 1, 255)
    set("LEVEL_DEN", "levelDen", 1, 255)
    set("STAT_ADD", "statAdd", 0, 255)
    set("HP_ADD", "hpAdd", 0, 255)
    set("HP_LEVEL", "hpLevel", 0, 16)
    if gen2 then
      set("DV_MULT", "dvMult", 0, 16)
    else
      set("EV_CAP", "evCap", 0, 255)
    end
    if #lines > 0 then
      local modPath = gen2 and "src.battle.gen2.Mon" or "src.pokemon.Stats"
      out[#out + 1] = "  -- Stat calculation"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local " .. owner .. " = require(\"" .. modPath .. "\")"
      for _, line in ipairs(lines) do
        out[#out + 1] = line
      end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if type(project.accuracyRules) == "table" then
    local a = project.accuracyRules
    local function take(key, minV, maxV)
      local n = a[key]
      if n == nil then return nil end
      n = math.floor(tonumber(n) or 0)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local lines = {}
    local function set(field, key, minV, maxV)
      local n = take(key, minV, maxV)
      if n == nil then return end
      lines[#lines + 1] = "      Damage." .. field .. " = " .. n
    end
    if gen2 then
      set("HIT_MIN", "hitMin", 0, 255)
      set("HIT_MAX", "hitMax", 0, 255)
      set("HIT_SPAN", "hitSpan", 1, 256)
      set("POWDER_NUM", "powderNum", 0, 255)
      set("POWDER_DEN", "powderDen", 1, 256)
    else
      set("ACC_NUM", "accNum", 0, 255)
      set("ACC_DEN", "accDen", 1, 255)
      set("ACC_CAP", "accCap", 0, 255)
      set("ACC_SPAN", "accSpan", 1, 256)
    end
    if #lines > 0 then
      local modPath = gen2 and "src.battle.gen2.Damage" or "src.battle.Damage"
      out[#out + 1] = "  -- Accuracy"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Damage = require(\"" .. modPath .. "\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if type(project.formulaRules) == "table" then
    local f = project.formulaRules
    local function take(key, minV, maxV)
      local n = f[key]
      if n == nil then return nil end
      n = math.floor(tonumber(n) or 0)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local lines = {}
    local function set(field, key, minV, maxV)
      local n = take(key, minV, maxV)
      if n == nil then return end
      lines[#lines + 1] = "      Damage." .. field .. " = " .. n
    end
    set("LEVEL_NUM", "levelNum", 0, 16)
    set("LEVEL_DEN", "levelDen", 1, 255)
    set("LEVEL_ADD", "levelAdd", 0, 255)
    set("STAT_DIV", "statDiv", 1, 255)
    set("MIN_DAMAGE", "minDamage", 0, 999)
    set("MAX_DAMAGE", "maxDamage", 1, 9999)
    if #lines > 0 then
      local modPath = gen2 and "src.battle.gen2.Damage" or "src.battle.Damage"
      out[#out + 1] = "  -- Damage formula"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Damage = require(\"" .. modPath .. "\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if gen2 and type(project.spikesRules) == "table" and project.spikesRules.div ~= nil then
    local div = math.floor(tonumber(project.spikesRules.div) or 8)
    if div < 1 then div = 1 end
    if div > 255 then div = 255 end
    out[#out + 1] = "  -- Spikes"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local div = " .. div
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      require(\"src.battle.gen2.Effects\").SPIKES_DIV = div"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  if type(project.fleeRules) == "table" then
    local bag = project.fleeRules
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local fields = {
      { key = "speedDiv", min = 1, max = 255, gen1 = "BattleState.FLEE_SPEED_DIV", gen2 = "Battle.FLEE_SPEED_DIV" },
      { key = "num", min = 0, max = 999, gen1 = "BattleState.FLEE_NUM", gen2 = "Battle.FLEE_NUM" },
      { key = "bonus", min = 0, max = 255, gen1 = "BattleState.FLEE_BONUS", gen2 = "Battle.FLEE_BONUS" },
      { key = "cap", min = 2, max = 999, gen1 = "BattleState.FLEE_CAP", gen2 = "Battle.FLEE_CAP" },
    }
    local lines = {}
    for _, row in ipairs(fields) do
      local n = take(row.key, row.min, row.max)
      if n ~= nil then
        local field = gen2 and row.gen2 or row.gen1
        lines[#lines + 1] = (gen2 and "      " or "    ") .. field .. " = " .. n
      end
    end
    if #lines > 0 then
      out[#out + 1] = "  -- Running from a wild battle"
      out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
      if gen2 then
        out[#out + 1] = "    local Battle = require(\"src.battle.gen2.Battle\")"
      else
        out[#out + 1] = "    local BattleState = require(\"src.battle.BattleState\")"
      end
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "  end)"
      out[#out + 1] = ""
    end
  end

  if type(project.switchRules) == "table" then
    local bag = project.switchRules
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local div = take("forceOutDiv", 1, 255)
    local pp = take("transformPp", 0, 64)
    if not gen2 then
      local lines = {}
      if div ~= nil then lines[#lines + 1] = "    MoveEffects.FORCE_OUT_DIV = " .. div end
      if pp ~= nil then lines[#lines + 1] = "    MoveEffects.TRANSFORM_PP = " .. pp end
      if #lines > 0 then
        out[#out + 1] = "  -- Forced switches"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local MoveEffects = require(\"src.battle.MoveEffects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    else
      local lines = {}
      if div ~= nil then lines[#lines + 1] = "      Effects.FORCE_OUT_DIV = " .. div end
      if pp ~= nil then lines[#lines + 1] = "      Effects.TRANSFORM_PP = " .. pp end
      if #lines > 0 then
        out[#out + 1] = "  -- Forced switches"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
  end

  if type(project.lockRules) == "table" then
    local bag = project.lockRules
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    if not gen2 then
      local fields = {
        { key = "disableLo", min = 0, max = 16, field = "MoveEffects.DISABLE_LO" },
        { key = "disableHi", min = 0, max = 16, field = "MoveEffects.DISABLE_HI" },
        { key = "crashDamage", min = 0, max = 255, field = "MoveEffects.CRASH_DAMAGE" },
      }
      local lines = {}
      for _, row in ipairs(fields) do
        local n = take(row.key, row.min, row.max)
        if n ~= nil then lines[#lines + 1] = "    " .. row.field .. " = " .. n end
      end
      if #lines > 0 then
        out[#out + 1] = "  -- Disable and crash damage"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local MoveEffects = require(\"src.battle.MoveEffects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    else
      local fields = {
        { key = "disableRoll", min = 1, max = 16, field = "Effects.DISABLE_ROLL" },
        { key = "disableTries", min = 1, max = 16, field = "Effects.DISABLE_TRIES" },
        { key = "disableAdd", min = 0, max = 16, field = "Effects.DISABLE_ADD" },
        { key = "spiteMin", min = 0, max = 16, field = "Effects.SPITE_MIN" },
        { key = "spiteSpan", min = 1, max = 16, field = "Effects.SPITE_SPAN" },
      }
      local lines = {}
      for _, row in ipairs(fields) do
        local n = take(row.key, row.min, row.max)
        if n ~= nil then lines[#lines + 1] = "      " .. row.field .. " = " .. n end
      end
      if #lines > 0 then
        out[#out + 1] = "  -- Disable and Spite"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
  end

  if type(project.specialRules) == "table" then
    local bag = project.specialRules
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    if not gen2 then
      local fields = {
        { key = "bideLo", min = 1, max = 16, field = "MoveEffects.BIDE_LO" },
        { key = "bideHi", min = 1, max = 16, field = "MoveEffects.BIDE_HI" },
        { key = "bideMult", min = 0, max = 16, field = "MoveEffects.BIDE_MULT" },
      }
      local lines = {}
      for _, row in ipairs(fields) do
        local n = take(row.key, row.min, row.max)
        if n ~= nil then lines[#lines + 1] = "    " .. row.field .. " = " .. n end
      end
      if #lines > 0 then
        out[#out + 1] = "  -- Bide"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local MoveEffects = require(\"src.battle.MoveEffects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    else
      local fields = {
        { key = "protectStart", min = 0, max = 255, field = "Effects.PROTECT_START" },
        { key = "protectDiv", min = 1, max = 16, field = "Effects.PROTECT_DIV" },
        { key = "bideMin", min = 1, max = 16, field = "Effects.BIDE_MIN" },
        { key = "bideSpan", min = 1, max = 16, field = "Effects.BIDE_SPAN" },
        { key = "bideMult", min = 0, max = 16, field = "Effects.BIDE_MULT" },
        { key = "ohkoScale", min = 0, max = 16, field = "Effects.OHKO_SCALE" },
        { key = "ohkoCap", min = 0, max = 255, field = "Effects.OHKO_CAP" },
      }
      local lines = {}
      for _, row in ipairs(fields) do
        local n = take(row.key, row.min, row.max)
        if n ~= nil then lines[#lines + 1] = "      " .. row.field .. " = " .. n end
      end
      if #lines > 0 then
        out[#out + 1] = "  -- Protect, Bide, and OHKO"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
  end

  if type(project.residualRules) == "table" then
    local bag = project.residualRules
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    if not gen2 then
      local lines = {}
      if type(bag.trapTurns) == "table" then
        local list = {}
        for _, n in ipairs(bag.trapTurns) do
          n = math.floor(tonumber(n) or 1)
          if n < 0 then n = 0 end
          if n > 16 then n = 16 end
          list[#list + 1] = n
        end
        if #list > 0 then
          lines[#lines + 1] = "    MoveEffects.TRAP_TURNS = { " .. table.concat(list, ", ") .. " }"
        end
      end
      local lo = take("thrashLo", 0, 16)
      if lo ~= nil then lines[#lines + 1] = "    MoveEffects.THRASH_LO = " .. lo end
      local hi = take("thrashHi", 0, 16)
      if hi ~= nil then lines[#lines + 1] = "    MoveEffects.THRASH_HI = " .. hi end
      if #lines > 0 then
        out[#out + 1] = "  -- Residual turns"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local MoveEffects = require(\"src.battle.MoveEffects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    else
      local fields = {
        { key = "leechDiv", min = 1, max = 255, field = "Effects.LEECH_DIV" },
        { key = "nightmareDiv", min = 1, max = 255, field = "Effects.NIGHTMARE_DIV" },
        { key = "curseDiv", min = 1, max = 255, field = "Effects.CURSE_DIV" },
        { key = "wrapDiv", min = 1, max = 255, field = "Effects.WRAP_DIV" },
        { key = "wrapMin", min = 1, max = 16, field = "Effects.WRAP_MIN" },
        { key = "wrapSpan", min = 1, max = 16, field = "Effects.WRAP_SPAN" },
        { key = "leftoversDiv", min = 1, max = 255, field = "Effects.LEFTOVERS_DIV" },
        { key = "berryDiv", min = 1, max = 255, field = "Effects.BERRY_HP_DIV" },
      }
      local lines = {}
      for _, row in ipairs(fields) do
        local n = take(row.key, row.min, row.max)
        if n ~= nil then lines[#lines + 1] = "      " .. row.field .. " = " .. n end
      end
      if #lines > 0 then
        out[#out + 1] = "  -- Residual fractions"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
  end

  if type(project.healRules) == "table" then
    local bag = project.healRules
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    if not gen2 then
      local lines = {}
      local recover = take("recoverDiv", 1, 16)
      local sub = take("substituteDiv", 1, 16)
      if recover ~= nil then lines[#lines + 1] = "    MoveEffects.HEAL_DIV = " .. recover end
      if sub ~= nil then lines[#lines + 1] = "    MoveEffects.SUBSTITUTE_DIV = " .. sub end
      if #lines > 0 then
        out[#out + 1] = "  -- Healing"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local MoveEffects = require(\"src.battle.MoveEffects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    else
      local lines = {}
      local recover = take("recoverDiv", 1, 16)
      local sub = take("substituteDiv", 1, 16)
      local counter = take("counterMult", 0, 16)
      local belly = take("bellyDiv", 1, 16)
      local curse = take("curseCost", 1, 16)
      if recover ~= nil then lines[#lines + 1] = "      Effects.HEAL_DIV = " .. recover end
      if sub ~= nil then lines[#lines + 1] = "      Effects.SUBSTITUTE_DIV = " .. sub end
      if counter ~= nil then lines[#lines + 1] = "      Effects.COUNTER_MULT = " .. counter end
      if belly ~= nil then lines[#lines + 1] = "      Effects.BELLY_DIV = " .. belly end
      if curse ~= nil then lines[#lines + 1] = "      Effects.CURSE_COST_DIV = " .. curse end
      if type(bag.bands) == "table" then
        local parts = {}
        for i = 1, 4 do
          local row = bag.bands[i]
          if type(row) == "table" then
            local num = math.max(0, math.min(255, math.floor(tonumber(row.num) or 0)))
            local den = math.max(1, math.min(255, math.floor(tonumber(row.den) or 1)))
            parts[i] = num .. "/" .. den
          end
        end
        if #parts == 4 then
          lines[#lines + 1] = "      Effects.HEAL_MULTIPLIERS = { " .. table.concat(parts, ", ") .. " }"
        end
      end
      if #lines > 0 then
        out[#out + 1] = "  -- Healing"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
  end

  if type(project.moveFormulas) == "table" then
    local bag = project.moveFormulas
    local function take(key, minV, maxV)
      local n = tonumber(bag[key])
      if n == nil then return nil end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      return n
    end
    local payDay = take("payDay", 0, 255)
    if not gen2 then
      local lines = {}
      local function me(field, key, minV, maxV)
        local n = take(key, minV, maxV)
        if n ~= nil then lines[#lines + 1] = "    MoveEffects." .. field .. " = " .. n end
      end
      if payDay ~= nil then lines[#lines + 1] = "    MoveEffects.PAY_DAY_PER_LEVEL = " .. payDay end
      me("SUPER_FANG_DIV", "superFangDiv", 1, 16)
      me("PSYWAVE_NUM", "psywaveNum", 0, 255)
      me("PSYWAVE_DEN", "psywaveDen", 1, 255)
      me("RECOIL_DIV", "recoilDiv", 1, 16)
      me("STRUGGLE_RECOIL_DIV", "struggleRecoilDiv", 1, 16)
      me("DRAIN_DIV", "drainDiv", 1, 16)
      local sonic = take("sonicBoom", 0, 255)
      local rage = take("dragonRage", 0, 255)
      if sonic ~= nil then lines[#lines + 1] = "    MoveEffects.FIXED_DAMAGE.SONICBOOM = " .. sonic end
      if rage ~= nil then lines[#lines + 1] = "    MoveEffects.FIXED_DAMAGE.DRAGON_RAGE = " .. rage end
      if #lines > 0 then
        out[#out + 1] = "  -- Move formulas"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        out[#out + 1] = "    local MoveEffects = require(\"src.battle.MoveEffects\")"
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
    if gen2 then
      local lines = {}
      local function effect(field, key, minV, maxV)
        local n = take(key, minV, maxV)
        if n ~= nil then lines[#lines + 1] = "      Effects." .. field .. " = " .. n end
      end
      if payDay ~= nil then lines[#lines + 1] = "      Effects.PAY_DAY_PER_LEVEL = " .. payDay end
      effect("SUPER_FANG_DIV", "superFangDiv", 1, 16)
      effect("PSYWAVE_NUM", "psywaveNum", 0, 255)
      effect("PSYWAVE_DEN", "psywaveDen", 1, 255)
      effect("RECOIL_DIV", "recoilDiv", 1, 16)
      effect("DRAIN_DIV", "drainDiv", 1, 16)
      effect("RAMP_MULT", "rampMult", 0, 16)
      effect("CURL_MULT", "curlMult", 0, 16)
      effect("FUTURE_SIGHT_TURNS", "futureTurns", 1, 16)
      local rollout = take("rolloutTurns", 1, 16)
      local fury = take("furyCap", 1, 16)
      if rollout ~= nil then lines[#lines + 1] = "      Effects.RAMPING.EFFECT_ROLLOUT = " .. rollout end
      if fury ~= nil then lines[#lines + 1] = "      Effects.RAMPING.EFFECT_FURY_CUTTER = " .. fury end
      local battleLines = {}
      local function battle(field, key, minV, maxV)
        local n = take(key, minV, maxV)
        if n ~= nil then battleLines[#battleLines + 1] = "      Battle." .. field .. " = " .. n end
      end
      battle("HIDDEN_POWER_BASE", "hpBase", 0, 255)
      battle("HIDDEN_POWER_BIT_SCALE", "hpScale", 0, 255)
      battle("HIDDEN_POWER_DIV", "hpDiv", 1, 255)
      if type(bag.types) == "table" then
        local vanilla = {
          "FIGHTING", "FLYING", "POISON", "GROUND", "ROCK", "BUG", "GHOST", "STEEL",
          "FIRE", "WATER", "GRASS", "ELECTRIC", "PSYCHIC_TYPE", "ICE", "DRAGON", "DARK",
        }
        local names = {}
        local changed = false
        for i = 1, 16 do
          local name = bag.types[i]
          if type(name) ~= "string" or name == "" then name = vanilla[i] end
          name = name:upper():gsub("[^%w_]", "")
          if name == "" then name = vanilla[i] end
          if name ~= vanilla[i] then changed = true end
          names[i] = name
        end
        if changed then
          battleLines[#battleLines + 1] = "      Battle.HIDDEN_POWER_TYPES = " .. emitTableLiteral(names, 3)
        end
      end
      if #lines > 0 or #battleLines > 0 then
        out[#out + 1] = "  -- Move formulas"
        out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
        if #lines > 0 then
          out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
          for _, line in ipairs(lines) do out[#out + 1] = line end
        end
        if #battleLines > 0 then
          out[#out + 1] = "    local Battle = require(\"src.battle.gen2.Battle\")"
          for _, line in ipairs(battleLines) do out[#out + 1] = line end
        end
        out[#out + 1] = "  end)"
        out[#out + 1] = ""
      end
    end
  end

  if gen2 and type(project.magnitudeBands) == "table" and project.magnitudeBands[1] and project.magnitudeBands[1].at ~= nil then
    local bands = {}
    for i, band in ipairs(project.magnitudeBands) do
      if type(band) == "table" then
        bands[i] = {
          math.max(0, math.min(255, math.floor(tonumber(band.at) or 0))),
          math.max(0, math.min(255, math.floor(tonumber(band.power) or 0))),
          math.max(0, math.min(255, math.floor(tonumber(band.number) or 0))),
        }
      end
    end
    if #bands > 0 then
      out[#out + 1] = "  -- Magnitude roll"
      out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
      out[#out + 1] = "      Effects.MAGNITUDE_POWER = " .. emitTableLiteral(bands, 3)
      out[#out + 1] = "  end)"
      out[#out + 1] = ""
    end
  end

  if gen2 and type(project.flailRules) == "table" then
    local lines = {}
    if project.flailRules.scale ~= nil then
      local scale = math.max(0, math.min(255, math.floor(tonumber(project.flailRules.scale) or 48)))
      lines[#lines + 1] = "      Effects.FLAIL_SCALE = " .. scale
    end
    if type(project.flailRules.bands) == "table" then
      local bands = {}
      for i, band in ipairs(project.flailRules.bands) do
        if type(band) == "table" then
          local power = math.max(0, math.min(255, math.floor(tonumber(band.power) or 0)))
          if band.atMost ~= nil then
            local atMost = math.max(0, math.min(255, math.floor(tonumber(band.atMost) or 0)))
            bands[i] = { atMost = atMost, power = power }
          else
            bands[i] = { power = power }
          end
        end
      end
      if #bands > 0 then
        lines[#lines + 1] = "      Effects.FLAIL_BANDS = " .. emitTableLiteral(bands, 3)
      end
    end
    if #lines > 0 then
      out[#out + 1] = "  -- Reversal power bands"
      out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "    local Effects = require(\"src.battle.gen2.Effects\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "  end)"
      out[#out + 1] = ""
    end
  end

  if gen2 and type(project.returnPower) == "table" then
    local num = project.returnPower.num
    local den = project.returnPower.den
    if num ~= nil or den ~= nil then
      if num ~= nil then
        num = math.max(0, math.min(255, math.floor(tonumber(num) or 10)))
      end
      if den ~= nil then
        den = math.max(1, math.min(255, math.floor(tonumber(den) or 25)))
      end
      out[#out + 1] = "  -- Return and Frustration power"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local returnPower = " .. emitTableLiteral({ num = num, den = den }, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Effects = require(\"src.battle.gen2.Effects\")"
      out[#out + 1] = "      if returnPower.num ~= nil then Effects.RETURN_NUM = returnPower.num end"
      out[#out + 1] = "      if returnPower.den ~= nil then Effects.RETURN_DEN = returnPower.den end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if not gen2 and type(project.battleCrit) == "table" and next(project.battleCrit) then
    local crit = {}
    local function take(key, minV, maxV)
      local n = tonumber(project.battleCrit[key])
      if n == nil then return end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      crit[key] = n
    end
    take("speedDiv", 1, 16)
    take("plainShifts", 0, 16)
    take("highShifts", 0, 16)
    take("normalDiv", 1, 16)
    take("focusShifts", 0, 16)
    take("focusBugDiv", 1, 16)
    take("levelMult", 1, 16)
    if next(crit) then
      out[#out + 1] = "  -- Gen 1 critical-hit shifts"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local battleCrit = " .. emitTableLiteral(crit, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Damage = require(\"src.battle.Damage\")"
      out[#out + 1] = "      if battleCrit.speedDiv ~= nil then Damage.CRIT_SPEED_DIV = battleCrit.speedDiv end"
      out[#out + 1] = "      if battleCrit.plainShifts ~= nil then Damage.CRIT_PLAIN_SHIFTS = battleCrit.plainShifts end"
      out[#out + 1] = "      if battleCrit.highShifts ~= nil then Damage.CRIT_HIGH_SHIFTS = battleCrit.highShifts end"
      out[#out + 1] = "      if battleCrit.normalDiv ~= nil then Damage.CRIT_NORMAL_DIV = battleCrit.normalDiv end"
      out[#out + 1] = "      if battleCrit.focusShifts ~= nil then Damage.CRIT_FOCUS_SHIFTS = battleCrit.focusShifts end"
      out[#out + 1] = "      if battleCrit.focusBugDiv ~= nil then Damage.CRIT_FOCUS_BUG_DIV = battleCrit.focusBugDiv end"
      out[#out + 1] = "      if battleCrit.levelMult ~= nil then Damage.CRIT_LEVEL_MULT = battleCrit.levelMult end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if gen2 and type(project.battleCrit) == "table" and next(project.battleCrit) then
    local crit = {}
    local function clamp(key, minV, maxV)
      local n = tonumber(project.battleCrit[key])
      if not n then return end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      crit[key] = n
    end
    clamp("multiplier", 1, 16)
    clamp("variationMin", 1, 100)
    clamp("variationMax", 1, 100)
    if type(project.battleCrit.chances) == "table" then
      local chances = {}
      for stage = 0, 6 do
        local n = tonumber(project.battleCrit.chances[stage])
        if n then
          n = math.floor(n)
          if n < 1 then n = 1 end
          if n > 255 then n = 255 end
          chances[stage] = n
        end
      end
      if next(chances) then crit.chances = chances end
    end
    if crit.variationMin and crit.variationMax and crit.variationMax < crit.variationMin then
      crit.variationMax = crit.variationMin
    end
    if next(crit) then
      out[#out + 1] = "  -- Critical hits (Damage.criticalChance)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local battleCrit = " .. emitTableLiteral(crit, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Damage = require(\"src.battle.gen2.Damage\")"
      out[#out + 1] = "      if battleCrit.multiplier ~= nil then Damage.CRIT_MULTIPLIER = battleCrit.multiplier end"
      out[#out + 1] = "      if battleCrit.variationMin ~= nil then Damage.MIN_VARIATION = battleCrit.variationMin end"
      out[#out + 1] = "      if battleCrit.variationMax ~= nil then Damage.MAX_VARIATION = battleCrit.variationMax end"
      out[#out + 1] = "      if Damage.MAX_VARIATION < Damage.MIN_VARIATION then"
      out[#out + 1] = "        Damage.MAX_VARIATION = Damage.MIN_VARIATION"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if type(battleCrit.chances) == \"table\" then"
      out[#out + 1] = "        for stage, chance in pairs(battleCrit.chances) do"
      out[#out + 1] = "          Damage.CRITICAL_CHANCES[stage] = chance"
      out[#out + 1] = "        end"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Gen 2 Day-Care knobs (data.breeding, read by Breeding.knob).
  if gen2 and type(project.breeding) == "table" and next(project.breeding) then
    local lit = emitTableLiteral(project.breeding, 2)
    out[#out + 1] = "  -- Day-Care / breeding overrides (Breeding.knobs)"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local breeding = " .. lit
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function(ev)"
    out[#out + 1] = "      local data = ev and ev.data"
    out[#out + 1] = "      if type(data) ~= \"table\" then return end"
    out[#out + 1] = "      data.breeding = data.breeding or {}"
    out[#out + 1] = "      for k, v in pairs(breeding) do data.breeding[k] = v end"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  -- Gen 2 battle weather. Effects.weatherModifier reads these tables live.
  if gen2 and type(project.weather) == "table" and next(project.weather) then
    local weather = {}
    local function take(key, minV, maxV)
      local n = tonumber(project.weather[key])
      if n == nil then return end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      weather[key] = n
    end
    take("turns", 1, 255)
    take("sandstormFraction", 1, 255)
    take("rainWater", 0, 1000)
    take("rainFire", 0, 1000)
    take("sunFire", 0, 1000)
    take("sunWater", 0, 1000)
    take("solarbeam", 0, 1000)
    take("thunderRain", 0, 100)
    take("thunderSun", 0, 100)
    if next(weather) then
      out[#out + 1] = "  -- Battle weather (Effects.weatherModifier)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local weather = " .. emitTableLiteral(weather, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Effects = require(\"src.battle.gen2.Effects\")"
      out[#out + 1] = "      local function ratio(percent) return percent / 100 end"
      out[#out + 1] = "      if weather.turns ~= nil then Effects.WEATHER_TURNS = weather.turns end"
      out[#out + 1] = "      if weather.sandstormFraction ~= nil then Effects.SANDSTORM_FRACTION = weather.sandstormFraction end"
      out[#out + 1] = "      if weather.rainWater ~= nil then Effects.WEATHER_TYPE_MODIFIERS.rain.WATER = ratio(weather.rainWater) end"
      out[#out + 1] = "      if weather.rainFire ~= nil then Effects.WEATHER_TYPE_MODIFIERS.rain.FIRE = ratio(weather.rainFire) end"
      out[#out + 1] = "      if weather.sunFire ~= nil then Effects.WEATHER_TYPE_MODIFIERS.sun.FIRE = ratio(weather.sunFire) end"
      out[#out + 1] = "      if weather.sunWater ~= nil then Effects.WEATHER_TYPE_MODIFIERS.sun.WATER = ratio(weather.sunWater) end"
      out[#out + 1] = "      if weather.solarbeam ~= nil then Effects.WEATHER_MOVE_MODIFIERS.rain.EFFECT_SOLARBEAM = ratio(weather.solarbeam) end"
      out[#out + 1] = "      if weather.thunderRain ~= nil then Effects.WEATHER_ACCURACY_OVERRIDES.rain.EFFECT_THUNDER = weather.thunderRain end"
      out[#out + 1] = "      if weather.thunderSun ~= nil then Effects.WEATHER_ACCURACY_OVERRIDES.sun.EFFECT_THUNDER = weather.thunderSun end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Gen 2 Pokerus. Spread, direction, and the new-infection gate are live.
  if gen2 and type(project.pokerus) == "table" and next(project.pokerus) then
    local pokerus = {}
    local function take(key)
      local n = tonumber(project.pokerus[key])
      if n == nil then return end
      n = math.floor(n)
      if n < 0 then n = 0 end
      if n > 256 then n = 256 end
      pokerus[key] = n
    end
    take("spreadChance")
    take("backwardChance")
    take("contractThreshold")
    if next(pokerus) then
      out[#out + 1] = "  -- Pokerus odds (Pokerus.give)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local pokerus = " .. emitTableLiteral(pokerus, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Pokerus = require(\"src.core.gen2.Pokerus\")"
      out[#out + 1] = "      if pokerus.spreadChance ~= nil then Pokerus.SPREAD_CHANCE = pokerus.spreadChance end"
      out[#out + 1] = "      if pokerus.backwardChance ~= nil then Pokerus.BACKWARD_CHANCE = pokerus.backwardChance end"
      out[#out + 1] = "      if pokerus.contractThreshold ~= nil then Pokerus.CONTRACT_THRESHOLD = pokerus.contractThreshold end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  if gen2 and type(project.badgeBoost) == "table" and project.badgeBoost.divisor ~= nil then
    local divisor = math.floor(tonumber(project.badgeBoost.divisor) or 8)
    if divisor < 0 then divisor = 0 end
    if divisor > 255 then divisor = 255 end
    out[#out + 1] = "  -- Badge boost (Battle.boostStat, Damage.badgeTypeExtra)"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local divisor = " .. divisor
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      require(\"src.battle.gen2.Battle\").BADGE_BOOST_DIVISOR = divisor"
    out[#out + 1] = "      require(\"src.battle.gen2.Damage\").BADGE_TYPE_DIVISOR = divisor"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end
  if gen2 and type(project.obedience) == "table" then
    local rows = {
      { key = "none", default = 10 },
      { key = "hive", default = 30 },
      { key = "fog", default = 50 },
      { key = "storm", default = 70 },
    }
    local lines = {}
    for _, row in ipairs(rows) do
      local n = project.obedience[row.key]
      if n ~= nil then
        n = math.max(0, math.min(100, math.floor(tonumber(n) or row.default)))
        lines[#lines + 1] = "      Battle.OBEDIENCE_LEVELS." .. row.key .. " = " .. n
      end
    end
    if #lines > 0 then
      out[#out + 1] = "  -- Traded Pokémon obedience"
      out[#out + 1] = "  do"
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Battle = require(\"src.battle.gen2.Battle\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end
  if not gen2 and type(project.badgeBoosts) == "table" and #project.badgeBoosts > 0 then
    out[#out + 1] = string.format(
      "  mod.content.constants:override(%q, %s)",
      "badgeBoosts", emitTableLiteral(project.badgeBoosts, 1))
    out[#out + 1] = ""
  end

  if gen2 and type(project.screenRules) == "table" and project.screenRules.turns ~= nil then
    local turns = math.floor(tonumber(project.screenRules.turns) or 5)
    if turns < 1 then turns = 1 end
    if turns > 255 then turns = 255 end
    out[#out + 1] = "  -- Reflect, Light Screen, and Safeguard duration"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local turns = " .. turns
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      require(\"src.battle.gen2.Battle\").SCREEN_TURNS = turns"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  if type(project.screenRules) == "table" and project.screenRules.mult ~= nil then
    local mult = math.floor(tonumber(project.screenRules.mult) or 2)
    if mult < 1 then mult = 1 end
    if mult > 255 then mult = 255 end
    local moduleName = gen2 and "src.battle.gen2.Damage" or "src.battle.Damage"
    out[#out + 1] = "  -- Reflect and Light Screen"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local mult = " .. mult
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      require(\"" .. moduleName .. "\").SCREEN_MULT = mult"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  if project.explodeDiv ~= nil then
    local div = math.floor(tonumber(project.explodeDiv) or 2)
    if div < 1 then div = 1 end
    if div > 255 then div = 255 end
    local moduleName = gen2 and "src.battle.gen2.Damage" or "src.battle.Damage"
    out[#out + 1] = "  -- Self-Destruct and Explosion defense cut"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local div = " .. div
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      require(\"" .. moduleName .. "\").EXPLOSION_DEF_DIV = div"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  if project.stabPercent ~= nil then
    local percent = math.floor(tonumber(project.stabPercent) or 150)
    if percent < 0 then percent = 0 end
    if percent > 999 then percent = 999 end
    local moduleName = gen2 and "src.battle.gen2.Damage" or "src.battle.Damage"
    out[#out + 1] = "  -- Same-type attack bonus"
    out[#out + 1] = "  do"
    out[#out + 1] = "    local percent = " .. percent
    out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
    out[#out + 1] = "      local Damage = require(\"" .. moduleName .. "\")"
    out[#out + 1] = "      Damage.STAB_NUM = percent"
    out[#out + 1] = "      Damage.STAB_DEN = 100"
    out[#out + 1] = "    end)"
    out[#out + 1] = "  end"
    out[#out + 1] = ""
  end

  -- Status chip. Gen 1 reads Status.CHIP_DIVISOR. Gen 2 reads Battle fractions.
  if type(project.ailments) == "table" and next(project.ailments) then
    local ail = {}
    local function take(key)
      local n = tonumber(project.ailments[key])
      if n == nil then return end
      n = math.floor(n)
      if n < 1 then n = 1 end
      if n > 255 then n = 255 end
      ail[key] = n
    end
    if gen2 then
      take("burnFraction")
      take("poisonFraction")
      take("toxicFraction")
      take("burnAttack")
      take("paralysisSpeed")
      take("paralysisSkip")
      take("thaw")
      take("rampageSpan")
      take("sleepMin")
      take("sleepSpan")
      take("sleepTowerSpan")
      take("restTurns")
      take("napMin")
      take("napSpan")
    else
      take("chip")
      take("burnAttack")
      take("paralysisSpeed")
      take("sleepMin")
      take("sleepSpan")
      take("restTurns")
    end
    take("confusionMin")
    take("confusionSpan")
    local function takeRange(key, minV, maxV)
      local n = tonumber(project.ailments[key])
      if n == nil then return end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      ail[key] = n
    end
    takeRange("confusionHit", 0, 256)
    takeRange("confusionPower", 0, 255)
    if gen2 then takeRange("attractFail", 0, 256) end
    if not gen2 then takeRange("paralysisFull", 0, 256) end
    if next(ail) and not gen2 then
      out[#out + 1] = "  -- Status damage (Status.CHIP_DIVISOR)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local ailments = " .. emitTableLiteral(ail, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Status = require(\"src.battle.Status\")"
      out[#out + 1] = "      if ailments.chip ~= nil then Status.CHIP_DIVISOR = ailments.chip end"
      out[#out + 1] = "      if ailments.paralysisFull ~= nil then Status.PARALYSIS_THRESHOLD = ailments.paralysisFull end"
      out[#out + 1] = "      if ailments.paralysisSpeed ~= nil then Status.PARALYSIS_SPEED_DIV = ailments.paralysisSpeed end"
      out[#out + 1] = "      if ailments.burnAttack ~= nil then Status.BURN_ATTACK_DIV = ailments.burnAttack end"
      out[#out + 1] = "      if ailments.confusionMin ~= nil then Status.CONFUSION_MIN = ailments.confusionMin end"
      out[#out + 1] = "      if ailments.confusionSpan ~= nil then Status.CONFUSION_SPAN = ailments.confusionSpan end"
      out[#out + 1] = "      if ailments.confusionHit ~= nil then Status.CONFUSION_HIT = ailments.confusionHit end"
      out[#out + 1] = "      if ailments.confusionPower ~= nil then Status.CONFUSION_POWER = ailments.confusionPower end"
      out[#out + 1] = "      if ailments.sleepMin ~= nil then Status.SLEEP_MIN = ailments.sleepMin end"
      out[#out + 1] = "      if ailments.sleepSpan ~= nil then Status.SLEEP_SPAN = ailments.sleepSpan end"
      out[#out + 1] = "      if ailments.restTurns ~= nil then Status.REST_TURNS = ailments.restTurns end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    elseif next(ail) then
      out[#out + 1] = "  -- Status damage (Battle burn / poison / paralysis)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local ailments = " .. emitTableLiteral(ail, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Battle = require(\"src.battle.gen2.Battle\")"
      out[#out + 1] = "      if ailments.burnFraction ~= nil then Battle.BURN_FRACTION = ailments.burnFraction end"
      out[#out + 1] = "      if ailments.poisonFraction ~= nil then Battle.POISON_FRACTION = ailments.poisonFraction end"
      out[#out + 1] = "      if ailments.toxicFraction ~= nil then Battle.TOXIC_FRACTION = ailments.toxicFraction end"
      out[#out + 1] = "      if ailments.burnAttack ~= nil then Battle.BURN_ATTACK_DIVISOR = ailments.burnAttack end"
      out[#out + 1] = "      if ailments.paralysisSpeed ~= nil then Battle.PARALYSIS_SPEED_DIVISOR = ailments.paralysisSpeed end"
      out[#out + 1] = "      if ailments.paralysisSkip ~= nil then Battle.PARALYSIS_SKIP_CHANCE = ailments.paralysisSkip end"
      out[#out + 1] = "      if ailments.thaw ~= nil then Battle.THAW_CHANCE = ailments.thaw end"
      out[#out + 1] = "      if ailments.confusionMin ~= nil then Battle.CONFUSION_MIN = ailments.confusionMin end"
      out[#out + 1] = "      if ailments.confusionSpan ~= nil then Battle.CONFUSION_SPAN = ailments.confusionSpan end"
      out[#out + 1] = "      if ailments.confusionHit ~= nil then Battle.CONFUSION_HIT = ailments.confusionHit end"
      out[#out + 1] = "      if ailments.confusionPower ~= nil then Battle.CONFUSION_POWER = ailments.confusionPower end"
      out[#out + 1] = "      if ailments.attractFail ~= nil then Battle.ATTRACT_FAIL = ailments.attractFail end"
      out[#out + 1] = "      if ailments.rampageSpan ~= nil then Battle.RAMPAGE_SPAN = ailments.rampageSpan end"
      out[#out + 1] = "      if ailments.sleepMin ~= nil then Battle.SLEEP_MIN = ailments.sleepMin end"
      out[#out + 1] = "      if ailments.sleepSpan ~= nil then Battle.SLEEP_SPAN = ailments.sleepSpan end"
      out[#out + 1] = "      if ailments.sleepTowerSpan ~= nil then Battle.SLEEP_TOWER_SPAN = ailments.sleepTowerSpan end"
      out[#out + 1] = "      if ailments.restTurns ~= nil then Battle.REST_TURNS = ailments.restTurns end"
      out[#out + 1] = "      if ailments.napMin ~= nil then Battle.NAP_MIN = ailments.napMin end"
      out[#out + 1] = "      if ailments.napSpan ~= nil then Battle.NAP_SPAN = ailments.napSpan end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Trainer prize. Gen 1 reads Prize.MULTIPLIER. Gen 2 reads Prize.QUARTERS.
  if type(project.prizeRules) == "table" and next(project.prizeRules) then
    local prize = {}
    local function take(key)
      local n = tonumber(project.prizeRules[key])
      if n == nil then return end
      n = math.floor(n)
      if n < 0 then n = 0 end
      if n > 255 then n = 255 end
      prize[key] = n
    end
    if gen2 then
      take("quarters")
      take("amulet")
      local mod = tonumber(project.prizeRules.rewardMod)
      if mod ~= nil then
        mod = math.floor(mod)
        if mod < 1 then mod = 1 end
        if mod > 9999999 then mod = 9999999 end
        prize.rewardMod = mod
      end
      local cap = tonumber(project.prizeRules.rewardCap)
      if cap ~= nil then
        cap = math.floor(cap)
        if cap < 0 then cap = 0 end
        if cap > 16777215 then cap = 16777215 end
        prize.rewardCap = cap
      end
    else
      take("multiplier")
    end
    if next(prize) then
      out[#out + 1] = "  -- Trainer prize money"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local prizeRules = " .. emitTableLiteral(prize, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      if gen2 then
        out[#out + 1] = "      local Prize = require(\"src.battle.gen2.Prize\")"
        out[#out + 1] = "      if prizeRules.quarters ~= nil then Prize.QUARTERS = prizeRules.quarters end"
        out[#out + 1] = "      if prizeRules.amulet ~= nil then Prize.AMULET_MULTIPLIER = prizeRules.amulet end"
        out[#out + 1] = "      if prizeRules.rewardMod ~= nil then Prize.REWARD_MOD = prizeRules.rewardMod end"
        out[#out + 1] = "      if prizeRules.rewardCap ~= nil then Prize.REWARD_CAP = prizeRules.rewardCap end"
      else
        out[#out + 1] = "      local Prize = require(\"src.battle.Prize\")"
        out[#out + 1] = "      if prizeRules.multiplier ~= nil then Prize.MULTIPLIER = prizeRules.multiplier end"
      end
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Gen 2 specialty balls. The catch arm reads these fields live.
  if gen2 and type(project.specialtyBalls) == "table" and next(project.specialtyBalls) then
    local MULT_KEY = {
      LEVEL_BALL = "LEVEL_BALL_MULT", LURE_BALL = "LURE_BALL_MULT",
      FAST_BALL = "FAST_BALL_MULT", MOON_BALL = "MOON_BALL_MULT",
      LOVE_BALL = "LOVE_BALL_MULT",
    }
    local lines = {}
    local ids = {}
    for id in pairs(project.specialtyBalls) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local row = project.specialtyBalls[id]
      local fieldName = MULT_KEY[id]
      if id == "HEAVY_BALL" and type(row) == "table" and (type(row.bands) == "table" or type(row.divs) == "table") then
        local bands = {}
        for i, band in ipairs(type(row.bands) == "table" and row.bands or {}) do
          if type(band) == "table" then
            local bonus = math.floor(tonumber(band.bonus) or 0)
            bonus = math.max(-255, math.min(255, bonus))
            if band.below ~= nil then
              local below = math.floor(tonumber(band.below) or 0)
              below = math.max(0, math.min(255, below))
              bands[i] = { below = below, bonus = bonus }
            else
              bands[i] = { bonus = bonus }
            end
          end
        end
        if #bands > 0 then
          lines[#lines + 1] = "      Catching.HEAVY_BANDS = " .. emitTableLiteral(bands, 3)
        end
        if type(row.divs) == "table" then
          for i = 1, 4 do
            local n = tonumber(row.divs[i])
            if n ~= nil then
              n = math.max(1, math.min(65535, math.floor(n)))
              lines[#lines + 1] = string.format("      Catching.HEAVY_DIV[%d] = %d", i, n)
            end
          end
        end
      elseif fieldName and type(row) == "table" then
        local n = tonumber(row.mult)
        if n ~= nil then
          n = math.max(0, math.min(255, math.floor(n)))
          lines[#lines + 1] = string.format("      Catching.%s = %d", fieldName, n)
        end
        if id == "LEVEL_BALL" and type(row.divs) == "table" then
          for i = 1, 2 do
            local d = tonumber(row.divs[i])
            if d ~= nil then
              d = math.max(1, math.min(255, math.floor(d)))
              lines[#lines + 1] = string.format("      Catching.LEVEL_BALL_DIV[%d] = %d", i, d)
            end
          end
        end
        if id == "FAST_BALL" and type(row.species) == "table" then
          local set = {}
          for _, name in ipairs(row.species) do
            if type(name) == "string" and name:match("^[%w_]+$") then
              set[name:upper()] = true
            end
          end
          lines[#lines + 1] = "      Catching.FAST_BALL_SPECIES = " .. emitTableLiteral(set, 3)
        end
      end
    end
    if #lines > 0 then
      out[#out + 1] = "  -- Specialty ball catch arms"
      out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "    local Catching = require(\"src.battle.gen2.Catching\")"
      for _, line in ipairs(lines) do out[#out + 1] = line end
      out[#out + 1] = "  end)"
      out[#out + 1] = ""
    end
  end

  -- Stat stage percents. Gen 1 reads Stats.STAGE_MULT. Gen 2 reads Damage.STAGE.
  if type(project.statStages) == "table" and next(project.statStages) then
    local lines = {}
    for key, percent in pairs(project.statStages) do
      local stage = tonumber(key)
      local n = tonumber(percent)
      if stage and stage >= -6 and stage <= 6 and stage % 1 == 0 and n ~= nil then
        n = math.max(0, math.min(1000, math.floor(n)))
        lines[#lines + 1] = string.format("[%d] = { %d, 100 }", stage, n)
      end
    end
    table.sort(lines)
    if #lines > 0 then
      out[#out + 1] = "  -- Stat stage multipliers"
      out[#out + 1] = "  mod.events:on(\"mods.loaded\", function()"
      if gen2 then
        out[#out + 1] = "    local Damage = require(\"src.battle.gen2.Damage\")"
        for _, line in ipairs(lines) do
          out[#out + 1] = "    Damage.STAGE" .. line
        end
      else
        out[#out + 1] = "    local Stats = require(\"src.pokemon.Stats\")"
        for _, line in ipairs(lines) do
          out[#out + 1] = "    Stats.STAGE_MULT" .. line
        end
      end
      out[#out + 1] = "  end)"
      out[#out + 1] = ""
    end
  end

  -- Experience formula. Gen 1 reads data.constants.exp. Gen 2 reads Mon.EXP_*.
  if type(project.expRules) == "table" and next(project.expRules) then
    local exp = {}
    local function take(key, minV, maxV)
      local n = tonumber(project.expRules[key])
      if n == nil then return end
      n = math.floor(n)
      if n < minV then n = minV end
      if n > maxV then n = maxV end
      exp[key] = n
    end
    take("divisor", 1, 255)
    take("trainerPercent", 0, 1000)
    take("tradedPercent", 0, 1000)
    if gen2 then take("luckyPercent", 0, 1000) end
    if next(exp) and not gen2 then
      out[#out + 1] = "  -- Experience formula (Experience.gainFor)"
      out[#out + 1] = string.format(
        "  mod.content.constants:patch(%q, %s)",
        "exp", emitTableLiteral(exp, 1))
      out[#out + 1] = ""
    elseif next(exp) then
      out[#out + 1] = "  -- Experience formula (Mon.experienceGain)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local expRules = " .. emitTableLiteral(exp, 2)
      out[#out + 1] = "    mod.events:on(\"mods.loaded\", function()"
      out[#out + 1] = "      local Mon = require(\"src.battle.gen2.Mon\")"
      out[#out + 1] = "      if expRules.divisor ~= nil then Mon.EXP_DIVISOR = expRules.divisor end"
      out[#out + 1] = "      if expRules.trainerPercent ~= nil then"
      out[#out + 1] = "        Mon.EXP_TRAINER_NUM = expRules.trainerPercent"
      out[#out + 1] = "        Mon.EXP_TRAINER_DEN = 100"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if expRules.tradedPercent ~= nil then"
      out[#out + 1] = "        Mon.EXP_TRADED_NUM = expRules.tradedPercent"
      out[#out + 1] = "        Mon.EXP_TRADED_DEN = 100"
      out[#out + 1] = "      end"
      out[#out + 1] = "      if expRules.luckyPercent ~= nil then"
      out[#out + 1] = "        Mon.EXP_LUCKY_NUM = expRules.luckyPercent"
      out[#out + 1] = "        Mon.EXP_LUCKY_DEN = 100"
      out[#out + 1] = "      end"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  -- Stock Gen1Recomp: map index >= firstIndoorMap (37) rolls wilds on EVERY
  -- tile (terrain "indoor"), unless the tileset is FOREST.  Content-editor
  -- Outside maps often use index 1000+.  Suppress those indoor rolls from the
  -- mod so grass/water-only behavior works without patching the game install.
  -- Gold has no firstIndoorMap indoor-wild rule — skip on Gen 2.
  if not gen2 then
    local outsideIds = {}
    for _, mid in ipairs(mIds) do
      local m = project.maps[mid]
      if type(m) == "table" then
        local env = m.environment
        local outside = false
        if env == "outside" then
          outside = true
        elseif env ~= "inside" and env ~= "cave" then
          if m.outdoor == true then
            outside = true
          elseif m.outdoor ~= false then
            local ts = m.tileset
            outside = (ts == "OVERWORLD" or ts == "PLATEAU")
          end
        end
        if outside then outsideIds[#outsideIds + 1] = mid end
      end
    end
    if #outsideIds > 0 then
      out[#out + 1] = "  -- Outside maps: block stock every-tile indoor wilds (index >= 37)"
      out[#out + 1] = "  do"
      out[#out + 1] = "    local outsideMaps = {"
      for _, mid in ipairs(outsideIds) do
        out[#out + 1] = string.format("      [%q] = true,", mid)
      end
      out[#out + 1] = "    }"
      out[#out + 1] = "    mod.hooks:wrap(\"encounter.roll\", function(next, encDef, ctx)"
      out[#out + 1] = "      if ctx and ctx.terrain == \"indoor\" and ctx.mapId"
      out[#out + 1] = "         and outsideMaps[ctx.mapId] then"
      out[#out + 1] = "        return nil"
      out[#out + 1] = "      end"
      out[#out + 1] = "      return next(encDef, ctx)"
      out[#out + 1] = "    end)"
      out[#out + 1] = "  end"
      out[#out + 1] = ""
    end
  end

  require("CameraLock").emit(project, out, false)
  require("EventArtwork").emit(out,project,false)

  out[#out + 1] = "end"
  out[#out + 1] = ""
  return table.concat(out, "\n")
end

local function specialTrainerId(specId)
  return "OPP_SPEC_" .. tostring(specId)
end

local function projectMapLabel(project, mapId)
  local m = project.maps and project.maps[mapId]
  if m and type(m.label) == "string" and m.label ~= "" then return m.label end
  if type(mapId) ~= "string" or mapId == "" then return "Map" end
  return (mapId:lower():gsub("_(%w)", function(c) return c:upper() end)
    :gsub("^%w", string.upper))
end

-- Ensure every trainer object has a trainer_headers row, and wire Special
-- battle encounters (bind TEXT_*) as real overworld trainers (trainerClass +
-- headers).  Without headers, engageTrainer has no beat flag / won text.
function ModWriter.ensureTrainerHeaders(project)
  if type(project) ~= "table" then return end
  local State = require("State")
  project.trainer_headers = project.trainer_headers or {}
  project.text = project.text or {}
  project.eventFlags = project.eventFlags or {}

  for mapId, map in pairs(project.maps or {}) do
    if type(map) == "table" then
      local label = projectMapLabel(project, mapId)
      for i, obj in ipairs(map.objects or {}) do
        if type(obj) == "table" and obj.trainerClass and obj.trainerClass ~= "" then
          local idx = obj.index or i
          project.trainer_headers[label] = project.trainer_headers[label] or {}
          local bucket = project.trainer_headers[label]
          if type(bucket[idx]) ~= "table" then
            local base = "_" .. mapId .. "Trainer" .. idx
            local beat = State.modFlag(project, "BEAT_" .. mapId .. "_" .. idx)
            project.eventFlags[beat] = true
            bucket[idx] = {
              range = 2,
              battle = base .. "Battle",
              won = base .. "Won",
              after = base .. "After",
              event = beat,
              opponent = obj.trainerClass,
              party = tonumber(obj.trainerParty) or 1,
            }
            project.text[base .. "Battle"] = project.text[base .. "Battle"]
              or "Let's fight!"
            project.text[base .. "Won"] = project.text[base .. "Won"] or "I lost..."
            project.text[base .. "After"] = project.text[base .. "After"]
              or "You're strong."
          else
            bucket[idx].opponent = obj.trainerClass
            bucket[idx].party = tonumber(obj.trainerParty)
              or bucket[idx].party or 1
          end
        end
      end
    end
  end

  for sid, spec in pairs(project.specialEncounters or {}) do
    if type(spec) == "table"
        and (spec.kind or "gift") == "battle"
        and type(spec.mapId) == "string" and spec.mapId ~= ""
        and type(spec.bindTextId) == "string" and spec.bindTextId ~= "" then
      local map = project.maps and project.maps[spec.mapId]
      if type(map) == "table" then
        for i, obj in ipairs(map.objects or {}) do
          if type(obj) == "table" and obj.text == spec.bindTextId then
            local idx = obj.index or i
            local tid = specialTrainerId(sid)
            local label = projectMapLabel(project, spec.mapId)
            local base = "_" .. spec.mapId .. "Trainer" .. idx
            local beat = State.modFlag(project,
              (spec.flag and spec.flag ~= "" and spec.flag)
                or ("BEAT_" .. sid))
            project.eventFlags[beat] = true
            obj.trainerClass = tid
            obj.trainerParty = 1
            project.text[base .. "Battle"] = spec.text or "Let's fight!"
            project.text[base .. "Won"] = spec.won or "I lost..."
            project.text[base .. "After"] = spec.after or "You're strong."
            project.trainer_headers[label] = project.trainer_headers[label] or {}
            project.trainer_headers[label][idx] = {
              range = tonumber(spec.range) or 2,
              battle = base .. "Battle",
              won = base .. "Won",
              after = base .. "After",
              event = beat,
              opponent = tid,
              party = 1,
            }
          end
        end
      end
    end
  end

  -- Drop headers / battle text / beat flags for object indices that no longer
  -- exist (delete-object used to leave them in main.lua).
  local live = {}
  for mapId, map in pairs(project.maps or {}) do
    if type(map) == "table" then
      local label = projectMapLabel(project, mapId)
      live[label] = live[label] or {}
      for i, obj in ipairs(map.objects or {}) do
        if type(obj) == "table" and obj.trainerClass and obj.trainerClass ~= "" then
          live[label][obj.index or i] = true
        end
      end
    end
  end
  for label, bucket in pairs(project.trainer_headers) do
    if type(bucket) == "table" then
      local drop = {}
      for idx, hdr in pairs(bucket) do
        if type(idx) == "number" and type(hdr) == "table"
            and not (live[label] and live[label][idx]) then
          drop[#drop + 1] = idx
        end
      end
      for _, idx in ipairs(drop) do
        local hdr = bucket[idx]
        for _, key in ipairs({ "battle", "won", "after" }) do
          local tid = hdr[key]
          if type(tid) == "string" and tid ~= "" then
            project.text[tid] = nil
          end
        end
        if type(hdr.event) == "string" and hdr.event ~= "" then
          project.eventFlags[hdr.event] = nil
        end
        bucket[idx] = nil
      end
      if not next(bucket) then
        project.trainer_headers[label] = nil
      end
    end
  end
end

local function specialMonSlot(spec)
  local slot = {
    species = spec.species or "MAGIKARP",
    level = tonumber(spec.level) or 5,
  }
  if type(spec.moves) == "table" and #spec.moves > 0 then
    local moves = {}
    for i = 1, math.min(4, #spec.moves) do
      local mid = spec.moves[i]
      if type(mid) == "string" and mid ~= "" then
        moves[#moves + 1] = mid
      end
    end
    if #moves > 0 then slot.moves = moves end
  end
  if type(spec.dvs) == "table" then
    local dvs, any = {}, false
    for _, k in ipairs({ "attack", "defense", "speed", "special", "hp" }) do
      local n = tonumber(spec.dvs[k])
      if n ~= nil then
        dvs[k] = math.max(0, math.min(15, math.floor(n)))
        any = true
      end
    end
    if any then slot.dvs = dvs end
  end
  return slot
end

-- Gold give_special: builds the mon through src.battle.gen2.Mon / Party
-- (Gen1's Pokemon/Boxes/BattleState modules do not exist on Gold) and reads
-- SPECIALS off the closure `emitSpecialEncounters` already emitted.
function ModWriter.emitGoldGiveSpecial(out, cmd)
  out[#out + 1] = string.format(
    "  mod.content.commands:register(%q, {", cmd)
  out[#out + 1] = "    foreground = true,"
  out[#out + 1] = "    fn = function(ctx, specialId)"
  out[#out + 1] = "      local game = mod.world and mod.world.game"
  out[#out + 1] = "      local save = game and game.save"
  out[#out + 1] = "      local data = game and game.data"
  out[#out + 1] = "      if not (data and save) then return end"
  out[#out + 1] = "      local spec = SPECIALS[specialId]"
  out[#out + 1] = "      if not spec then return end"
  out[#out + 1] = "      if ctx.vm and ctx.vm.facePlayerFn then ctx.vm.facePlayerFn() end"
  out[#out + 1] = "      save.flags = save.flags or {}"
  out[#out + 1] = "      if spec.flag and save.flags[spec.flag] then"
  out[#out + 1] = "        if ctx.vm then ctx.vm:showRaw(spec.after) end"
  out[#out + 1] = "        return"
  out[#out + 1] = "      end"
  out[#out + 1] = "      if ctx.vm then ctx.vm:showRaw(spec.text) end"
  out[#out + 1] = "      local Mon = require(\"src.battle.gen2.Mon\")"
  out[#out + 1] = "      local Party = require(\"src.pokemon.Party\")"
  out[#out + 1] = "      local opts = {}"
  out[#out + 1] = "      if type(spec.dvs) == \"table\" then"
  out[#out + 1] = "        opts.dvs = {"
  out[#out + 1] = "          attack = tonumber(spec.dvs.attack) or 0,"
  out[#out + 1] = "          defense = tonumber(spec.dvs.defense) or 0,"
  out[#out + 1] = "          speed = tonumber(spec.dvs.speed) or 0,"
  out[#out + 1] = "          special = tonumber(spec.dvs.special) or 0,"
  out[#out + 1] = "        }"
  out[#out + 1] = "      end"
  out[#out + 1] = "      if type(spec.moves) == \"table\" then"
  out[#out + 1] = "        opts.moves = {}"
  out[#out + 1] = "        for _, moveId in ipairs(spec.moves) do"
  out[#out + 1] = "          local mdef = data.moves and data.moves[moveId]"
  out[#out + 1] = "          opts.moves[#opts.moves + 1] = {"
  out[#out + 1] = "            id = moveId, pp = mdef and mdef.pp or 0,"
  out[#out + 1] = "          }"
  out[#out + 1] = "        end"
  out[#out + 1] = "      end"
  out[#out + 1] = "      local mon = Mon.new(data, spec.species, spec.level, opts)"
  out[#out + 1] = "      if not mon then return end"
  out[#out + 1] = "      Mon.stampOT(save, mon)"
  out[#out + 1] = "      save.party = save.party or {}"
  out[#out + 1] = "      if not Party.add(save.party, mon) then"
  out[#out + 1] = "        if ctx.vm then ctx.vm:showRaw(\"Your party is full. Make room and come back.\") end"
  out[#out + 1] = "        return"
  out[#out + 1] = "      end"
  out[#out + 1] = "      if ctx.vm then"
  out[#out + 1] = "        local def = data.pokemon and data.pokemon[spec.species]"
  out[#out + 1] = "        local name = (def and def.name) or spec.species"
  out[#out + 1] = "        local Strings = require(\"src.core.Strings\")"
  out[#out + 1] = "        ctx.vm:showRaw(Strings(\"{PLAYER} received\\n%s.\", name))"
  out[#out + 1] = "      end"
  out[#out + 1] = "      if spec.flag then save.flags[spec.flag] = true end"
  out[#out + 1] = "      -- Pokédex reads pokedex.caught. Same write as givepoke."
  out[#out + 1] = "      require(\"src.core.gen2.Breeding\").markPokedex(save, spec.species)"
  out[#out + 1] = "    end,"
  out[#out + 1] = "  })"
  out[#out + 1] = ""
end

-- Emit OPP_SPEC_* trainers and mod:give_special for Encounters-tab specials.
-- The gift command's mon-building differs by generation (Gen1's
-- src.pokemon.Pokemon/Boxes/BattleState vs Gen2's src.battle.gen2.Mon), so
-- the fn body below branches on `gen2` while sharing one SPECIALS table.
function ModWriter.emitSpecialEncounters(project, out, gen2)
  local specs = project.specialEncounters
  if type(specs) ~= "table" or not next(specs) then return end

  local ids = {}
  for sid in pairs(specs) do ids[#ids + 1] = sid end
  table.sort(ids)

  local gifts = {}
  for _, sid in ipairs(ids) do
    local spec = specs[sid]
    if type(spec) == "table" then
      if (spec.kind or "gift") == "battle" then
        local tid = specialTrainerId(sid)
        local mon = specialMonSlot(spec)
        local rec = {
          id = tid,
          name = (spec.name and spec.name ~= "" and spec.name)
            or (spec.species or sid),
          baseMoney = 0,
          parties = { { mon } },
        }
        out[#out + 1] = string.format(
          "  mod.content.trainers:register(%q, %s)",
          tid, emitTableLiteral(rec, 1))
        out[#out + 1] = ""
      else
        gifts[#gifts + 1] = sid
      end
    end
  end

  if #gifts == 0 then return end

  out[#out + 1] = "  -- Special gift encounters (Encounters tab)"
  out[#out + 1] = "  local SPECIALS = {"
  for _, sid in ipairs(gifts) do
    local spec = specs[sid]
    local entry = {
      species = spec.species or "MAGIKARP",
      level = tonumber(spec.level) or 5,
    }
    if gen2 then
      local State = require("State")
      entry.flag = spec.unique ~= false and State.modFlag(project,
        (spec.flag and spec.flag ~= "" and spec.flag) or ("GOT_" .. sid)) or nil
      entry.text = spec.text or "Here! Take this POKeMON!"
      entry.after = spec.after or "I already gave you one."
    end
    if type(spec.moves) == "table" and #spec.moves > 0 then
      entry.moves = {}
      for i = 1, math.min(4, #spec.moves) do
        local mid = spec.moves[i]
        if type(mid) == "string" and mid ~= "" then
          entry.moves[#entry.moves + 1] = mid
        end
      end
    end
    if type(spec.dvs) == "table" then
      entry.dvs = {}
      for _, k in ipairs({ "attack", "defense", "speed", "special", "hp" }) do
        if spec.dvs[k] ~= nil then
          entry.dvs[k] = tonumber(spec.dvs[k]) or 0
        end
      end
    end
    out[#out + 1] = string.format("    [%q] = %s,",
      sid, emitTableLiteral(entry, 2))
  end
  out[#out + 1] = "  }"

  local cmd = (project.id or "content_mod") .. ":give_special"
  if gen2 then
    ModWriter.emitGoldGiveSpecial(out, cmd)
    return
  end
  out[#out + 1] = string.format(
    "  mod.content.commands:register(%q, {", cmd)
  out[#out + 1] = "    foreground = true,"
  out[#out + 1] = "    fn = function(ctx, specialId)"
  out[#out + 1] = "      local spec = SPECIALS[specialId]"
  out[#out + 1] = "      if not spec then return end"
  out[#out + 1] = "      local Pokemon = require(\"src.pokemon.Pokemon\")"
  out[#out + 1] = "      local Stats = require(\"src.pokemon.Stats\")"
  out[#out + 1] = "      local Party = require(\"src.pokemon.Party\")"
  out[#out + 1] = "      local Boxes = require(\"src.pokemon.Boxes\")"
  out[#out + 1] = "      local BattleState = require(\"src.battle.BattleState\")"
  out[#out + 1] = "      local mon = Pokemon.new(ctx.game.data, spec.species, spec.level)"
  out[#out + 1] = "      if type(spec.dvs) == \"table\" then"
  out[#out + 1] = "        local dvs = {"
  out[#out + 1] = "          attack = tonumber(spec.dvs.attack) or 0,"
  out[#out + 1] = "          defense = tonumber(spec.dvs.defense) or 0,"
  out[#out + 1] = "          speed = tonumber(spec.dvs.speed) or 0,"
  out[#out + 1] = "          special = tonumber(spec.dvs.special) or 0,"
  out[#out + 1] = "        }"
  out[#out + 1] = "        if spec.dvs.hp ~= nil then"
  out[#out + 1] = "          dvs.hp = tonumber(spec.dvs.hp) or 0"
  out[#out + 1] = "        else"
  out[#out + 1] = "          dvs.hp = (dvs.attack % 2) * 8 + (dvs.defense % 2) * 4"
  out[#out + 1] = "            + (dvs.speed % 2) * 2 + (dvs.special % 2)"
  out[#out + 1] = "        end"
  out[#out + 1] = "        mon.dvs = dvs"
  out[#out + 1] = "        mon.stats = Stats.calc(ctx.game.data.pokemon[spec.species],"
  out[#out + 1] = "          spec.level, dvs, mon.statExp)"
  out[#out + 1] = "        mon.hp = mon.stats.hp"
  out[#out + 1] = "      end"
  out[#out + 1] = "      if type(spec.moves) == \"table\" then"
  out[#out + 1] = "        mon.moves = {}"
  out[#out + 1] = "        for _, moveId in ipairs(spec.moves) do"
  out[#out + 1] = "          local mdef = ctx.game.data.moves[moveId]"
  out[#out + 1] = "          mon.moves[#mon.moves + 1] = {"
  out[#out + 1] = "            id = moveId, pp = mdef and mdef.pp or 0,"
  out[#out + 1] = "          }"
  out[#out + 1] = "        end"
  out[#out + 1] = "      end"
  out[#out + 1] = "      local def = ctx.game.data.pokemon[spec.species]"
  out[#out + 1] = "      ctx.game.stringBuffer = (def and def.name) or spec.species"
  out[#out + 1] = "      ctx.pendingPokemonName = spec.species"
  out[#out + 1] = "      BattleState.stampOT(ctx.save, mon)"
  out[#out + 1] = "      local addedToParty = Party.add(ctx.save.party, mon)"
  out[#out + 1] = "      local boxNum = nil"
  out[#out + 1] = "      if not addedToParty then"
  out[#out + 1] = "        boxNum = Boxes.deposit(ctx.save, mon)"
  out[#out + 1] = "        if not boxNum then ctx.lastCheck = false; return end"
  out[#out + 1] = "      end"
  out[#out + 1] = "      local dex = ctx.save.pokedex"
  out[#out + 1] = "      if dex then"
  out[#out + 1] = "        dex.seen[spec.species] = true"
  out[#out + 1] = "        dex.owned[spec.species] = true"
  out[#out + 1] = "      end"
  out[#out + 1] = "      ctx.lastCheck = true"
  out[#out + 1] = "      ctx.addedToParty = addedToParty"
  out[#out + 1] = "      ctx.boxNum = boxNum"
  out[#out + 1] = "      if boxNum and ctx.runner then"
  out[#out + 1] = "        local name = mon.nickname"
  out[#out + 1] = "          or (def and def.name) or spec.species"
  out[#out + 1] = "        ctx.game.boxMonNicks = name"
  out[#out + 1] = "        ctx.game.stringBuffer = tostring(boxNum)"
  out[#out + 1] = "        local Commands = require(\"src.script.Commands\")"
  out[#out + 1] = "        Commands.show_text(ctx, \"_SentToBoxText\")"
  out[#out + 1] = "      end"
  out[#out + 1] = "    end,"
  out[#out + 1] = "  })"
  out[#out + 1] = ""
end

-- Wire bindTextId specials into compiled map talk scripts (oneshot gift/battle).
function ModWriter.applySpecialEncounterBinds(project, scripts)
  local specs = project.specialEncounters
  if type(specs) ~= "table" or not next(specs) then return end
  local State = require("State")
  local cmd = (project.id or "content_mod") .. ":give_special"
  local ids = {}
  for sid in pairs(specs) do ids[#ids + 1] = sid end
  table.sort(ids)
  for _, sid in ipairs(ids) do
    local spec = specs[sid]
    local mapId = type(spec) == "table" and spec.mapId
    local textId = type(spec) == "table" and spec.bindTextId
    if type(spec) == "table"
        and type(mapId) == "string" and mapId ~= ""
        and type(textId) == "string" and textId ~= "" then
      local unique = spec.unique ~= false
      local done = State.modFlag(project, (spec.flag and spec.flag ~= "" and spec.flag)
        or ((spec.kind == "battle") and ("BEAT_" .. sid) or ("GOT_" .. sid)))

      -- Battle + Bind text on a map object: headers/trainerClass already
      -- wired by ensureTrainerHeaders.  A talk script would suppress sight
      -- (checkTrainerSight skips NPCs with talkScript) and is unnecessary
      -- because engageTrainer runs on interact.
      local wiredBattle = false
      if (spec.kind or "gift") == "battle" then
        local map = project.maps and project.maps[mapId]
        local wantClass = specialTrainerId(sid)
        if type(map) == "table" then
          for _, obj in ipairs(map.objects or {}) do
            if type(obj) == "table" and obj.text == textId
                and obj.trainerClass == wantClass then
              wiredBattle = true
              break
            end
          end
        end
      end
      if wiredBattle then
        if scripts[mapId] and scripts[mapId].talk then
          scripts[mapId].talk[textId] = nil
        end
      else
        local rows = {}
        if (spec.kind or "gift") == "battle" then
          local cls = specialTrainerId(sid)
          local before = spec.text or "Let's fight!"
          local won = spec.won or "I lost..."
          local after = spec.after or "You're strong."
          rows[#rows + 1] = { "face_player" }
          if unique then
            rows[#rows + 1] = { "check_flag", done }
            rows[#rows + 1] = { "jump_if_true", "after_fight" }
          end
          rows[#rows + 1] = { "show_text", before }
          rows[#rows + 1] = { "start_battle", "trainer", cls, 1 }
          rows[#rows + 1] = { "jump_if_false", "end" }
          rows[#rows + 1] = { "show_text", won }
          if unique then
            rows[#rows + 1] = { "set_flag", done }
          end
          rows[#rows + 1] = { "jump", "end" }
          if unique then
            rows[#rows + 1] = { "label", "after_fight" }
            rows[#rows + 1] = { "show_text", after }
          end
        else
          local intro = spec.text or "Here! Take this POKeMON!"
          local after = spec.after or "I already gave you one."
          rows[#rows + 1] = { "face_player" }
          if unique then
            rows[#rows + 1] = { "check_flag", done }
            rows[#rows + 1] = { "jump_if_true", "after_mon" }
          end
          rows[#rows + 1] = { "show_text", intro }
          rows[#rows + 1] = { cmd, sid }
          rows[#rows + 1] = { "jump_if_false", "end" }
          if unique then
            rows[#rows + 1] = { "set_flag", done }
            rows[#rows + 1] = { "jump", "end" }
            rows[#rows + 1] = { "label", "after_mon" }
            rows[#rows + 1] = { "show_text", after }
          end
        end
        rows[#rows + 1] = { "label", "end" }
        rows = ModWriter.relabelNumericJumps(rows)
        scripts[mapId] = scripts[mapId] or { talk = {} }
        scripts[mapId].talk[textId] = rows
      end
    end
  end
end

-- Gold: compile project.mapHooks step bags into project.scripts (Gen2Talk
-- opcode rows) and return an index of the resulting script keys per map, for
-- the map.entered / world.stepped / battle.ended wiring emitted in emitMain.
function ModWriter.commitGoldMapHooks(project)
  local index = {}
  if type(project) ~= "table" or type(project.mapHooks) ~= "table" then
    return index
  end
  local Gen2Talk = require("Gen2Talk")
  project.scripts = project.scripts or {}
  local mapIds = {}
  for mapId in pairs(project.mapHooks) do mapIds[#mapIds + 1] = mapId end
  table.sort(mapIds)
  for _, mapId in ipairs(mapIds) do
    local hooks = project.mapHooks[mapId]
    if type(hooks) == "table" then
      local entry = {}
      if type(hooks.onEnter) == "table" and type(hooks.onEnter.steps) == "table"
          and #hooks.onEnter.steps > 0 then
        local key = string.format("mod:HOOK_%s_onEnter", mapId)
        project.scripts[key] = Gen2Talk.stepsToCmds(
          { project = project }, key, hooks.onEnter.steps)
        entry.onEnter = key
      end
      if type(hooks.onVictory) == "table" and type(hooks.onVictory.steps) == "table"
          and #hooks.onVictory.steps > 0 then
        local key = string.format("mod:HOOK_%s_onVictory", mapId)
        project.scripts[key] = Gen2Talk.stepsToCmds(
          { project = project }, key, hooks.onVictory.steps)
        entry.onVictory = key
      end
      if type(hooks.onStepCells) == "table" then
        local onStep = {}
        for i, cell in ipairs(hooks.onStepCells) do
          if type(cell) == "table" and type(cell.steps) == "table"
              and #cell.steps > 0 then
            local key = string.format("mod:HOOK_%s_step_%d", mapId, i)
            project.scripts[key] = Gen2Talk.stepsToCmds(
              { project = project }, key, cell.steps)
            onStep[#onStep + 1] = {
              x = tonumber(cell.x) or 0, y = tonumber(cell.y) or 0, key = key,
            }
          end
        end
        if #onStep > 0 then entry.onStep = onStep end
      end
      if type(hooks.scripts) == "table" then
        local names = {}
        for name in pairs(hooks.scripts) do names[#names + 1] = name end
        table.sort(names)
        local scripts = {}
        for _, name in ipairs(names) do
          local bag = hooks.scripts[name]
          if type(bag) == "table" and type(bag.steps) == "table"
              and #bag.steps > 0 then
            local key = string.format("mod:HOOK_%s_scr_%s", mapId, name)
            project.scripts[key] = Gen2Talk.stepsToCmds(
              { project = project }, key, bag.steps)
            scripts[name] = key
          end
        end
        if next(scripts) then entry.scripts = scripts end
      end
      if next(entry) then index[mapId] = entry end
    end
  end
  return index
end

-- Gold: editor-placed static wilds store species on object.pokemon (Gen1
-- shape). World:interactBody only starts a battle from scriptKey, so write
-- a loadwildmon script and point the object at it. Vanilla ROM keys are
-- left alone; only empty / mod:*_WILD_* keys are bound.
function ModWriter.applyGen2FixedWildBinds(project, baseData)
  if type(project) ~= "table" or type(project.maps) ~= "table" then return end
  local Gen2Talk = require("Gen2Talk")
  project.scripts = project.scripts or {}
  project.scriptSteps = project.scriptSteps or {}
  local function speciesIndex(id)
    if type(id) == "number" then return id end
    if type(id) ~= "string" or id == "" then return nil end
    local rec = project.pokemon and project.pokemon[id]
    if type(rec) == "table" and type(rec.index) == "number" then
      return rec.index
    end
    rec = baseData and baseData.pokemon and baseData.pokemon[id]
    if type(rec) == "table" and type(rec.index) == "number" then
      return rec.index
    end
    return tonumber(id)
  end
  local mids = {}
  for mid in pairs(project.maps) do mids[#mids + 1] = mid end
  table.sort(mids)
  for _, mid in ipairs(mids) do
    local map = project.maps[mid]
    if type(map) == "table" then
      for i, obj in ipairs(map.objects or {}) do
        if type(obj) == "table" and type(obj.pokemon) == "string"
            and obj.pokemon ~= "" then
          local idx = speciesIndex(obj.pokemon)
          if idx then
            local sk = obj.scriptKey
            if not Gen2Talk.isModWildKey(sk) then
              local n = i
              sk = string.format("mod:%s_WILD_%d", mid, n)
              while project.scripts[sk] do
                n = n + 1
                sk = string.format("mod:%s_WILD_%d", mid, n)
              end
              obj.scriptKey = sk
            end
            if project.scriptSteps[sk] then
              Gen2Talk.commitSteps({project=project}, sk)
            elseif not project.scripts[sk] then
              local cmds = Gen2Talk.fixedWildCmds(idx, obj.level, obj.forceShiny)
              project.scripts[sk] = cmds
              project.scriptSteps[sk] = {
                mapId = mid,
                scriptKey = sk,
                steps = Gen2Talk.cmdsToSteps(cmds),
              }
            end
          end
        end
      end
    end
  end
end

-- Gold gifts use a mod command for saved named completion flags and custom stats.
function ModWriter.applySpecialEncounterBindsGold(project)
  local specs = project.specialEncounters
  if type(specs) ~= "table" or not next(specs) then return end
  project.scripts = project.scripts or {}
  project.text = project.text or {}
  local cmd = (project.id or "content_mod") .. ":give_special"
  local ids = {}
  for sid in pairs(specs) do ids[#ids + 1] = sid end
  table.sort(ids)
  for _, sid in ipairs(ids) do
    local spec = specs[sid]
    if type(spec) == "table" and (spec.kind or "gift") == "gift" then
      local key = (type(spec.bindTextId) == "string" and spec.bindTextId ~= "")
        and spec.bindTextId or ("mod:SPECIAL_" .. sid)
      local textKey = key .. "_TEXT"
      project.text[textKey] = spec.text or "Here! Take this POKeMON!"
      project.scripts[key] = {
        { op = "faceplayer" },
        { op = "opentext" },
        { op = "modcommand", verb = cmd, args = { sid } },
        { op = "closetext" },
        { op = "end" },
      }
    end
  end
end

-- Convert editor step lists into ScriptRunner command rows.
function ModWriter.compileTalkScripts(project)
  local byMap = {}
  for key, script in pairs(project.talkScripts or {}) do
    local mapId = script.mapId or key:match("^([^/]+)/")
    local textId = script.textId or key:match("/(.+)$")
    if mapId and textId and type(script.steps) == "table" then
      local rows = ModWriter.stepsToRows(project, script.steps)
      if #rows > 0 then
        byMap[mapId] = byMap[mapId] or { talk = {} }
        byMap[mapId].talk[textId] = rows
      end
    end
  end
  return byMap
end

-- Compile map lifecycle hooks (onEnter / onVictory / onStep / named scripts).
function ModWriter.compileMapHooks(project)
  local byMap = {}
  for mapId, hooks in pairs(project.mapHooks or {}) do
    if type(mapId) == "string" and type(hooks) == "table" then
      local entry = {}
      if type(hooks.onEnter) == "table" and type(hooks.onEnter.steps) == "table" then
        local rows = ModWriter.stepsToRows(project, hooks.onEnter.steps)
        if #rows > 0 then entry.onEnterRows = rows end
      end
      if type(hooks.onVictory) == "table" and type(hooks.onVictory.steps) == "table" then
        local rows = ModWriter.stepsToRows(project, hooks.onVictory.steps)
        if #rows > 0 then entry.onVictoryRows = rows end
      end
      if type(hooks.onStepCells) == "table" then
        local cells = {}
        for _, cell in ipairs(hooks.onStepCells) do
          if type(cell) == "table" and type(cell.steps) == "table" then
            local rows = ModWriter.stepsToRows(project, cell.steps)
            if #rows > 0 then
              cells[#cells + 1] = {
                x = tonumber(cell.x) or 0,
                y = tonumber(cell.y) or 0,
                rows = rows,
              }
            end
          end
        end
        if #cells > 0 then entry.onStepCells = cells end
      end
      if type(hooks.scripts) == "table" then
        local scripts = {}
        for name, scr in pairs(hooks.scripts) do
          if type(name) == "string" and type(scr) == "table"
              and type(scr.steps) == "table" then
            local rows = ModWriter.stepsToRows(project, scr.steps)
            if #rows > 0 then scripts[name] = rows end
          end
        end
        if next(scripts) then entry.scripts = scripts end
      end
      if next(entry) then byMap[mapId] = entry end
    end
  end
  return byMap
end

-- Qualify set_flag / clear_flag / check_flag args the same way as the
-- Set flag / Clear flag / If flag step kinds (MOD_<modId>_…, pass EVENT_*/MOD_*).
function ModWriter.qualifyFlagArgs(project, row)
  if type(row) ~= "table" then return row end
  local verb = row[1]
  if (verb == "set_flag" or verb == "clear_flag" or verb == "check_flag")
      and type(row[2]) == "string" and row[2] ~= "" then
    local State = require("State")
    local copy = {}
    for i, v in ipairs(row) do copy[i] = v end
    copy[2] = State.modFlag(project, row[2])
    return copy
  end
  return row
end

function ModWriter.stepsToRows(project, steps)
  local rows = {}
  local function flagName(short)
    local State = require("State")
    return State.modFlag(project, short)
  end

  for _, step in ipairs(steps) do
    local kind = step.kind or "show_text"
    if kind == "raw" then
      local note = step.note
      local handled = false
      -- Display-only Events placeholders must never emit as verbs.
      if type(note) == "string" then
        local item = note:match("^Engine item%-ball:%s*(%S+)")
        if item and item ~= "0" then
          rows[#rows + 1] = { "give_item", item, 1 }
          handled = true
        else
          local trainer, party = note:match(
            "^Engine trainer:%s*(%S+)%s+party%s+(%d+)")
          if trainer then
            rows[#rows + 1] = {
              "start_battle", "trainer", trainer, tonumber(party) or 1,
            }
            handled = true
          else
            local species, level = note:match(
              "^Engine fixed wild:%s*(%S+)%s+Lv(%d+)")
            if species then
              rows[#rows + 1] = {
                "start_battle", "wild", species, tonumber(level) or 5,
              }
              handled = true
            elseif note:match("^Engine%s") or note:match("^Lua%s")
                or note:match("^ASM/") or note:match("^ASM%s") then
              handled = true
            end
          end
        end
      end
      if not handled then
        local row = step.row
        if type(note) == "string" and note:match("%S") then
          row = ModWriter.parseEngineLine(note)
        end
        if type(row) == "table" and row[1] then
          local copy = {}
          for i, v in ipairs(row) do copy[i] = v end
          -- Same MOD_ prefix as Set flag / Clear flag tags so Engine cmd and
          -- structured steps stay in sync for short flag names.
          rows[#rows + 1] = ModWriter.qualifyFlagArgs(project, copy)
        end
      end
    elseif kind == "visual_event" then
      require("VisualEvent").gen1(project,step.flow,rows)
    elseif kind == "show_image" then
      rows[#rows + 1] = { "show_text", require("EventArtwork").pack(project.id,step) }
    elseif kind == "show_text" or kind == "show_label" then
      local t = step.text or step.label or ""
      if t ~= "" then rows[#rows + 1] = { "show_text", t } end
    elseif kind == "ask" then
      local t = step.text or "OK?"
      rows[#rows + 1] = { "ask", t }
      if step.skipOnNo ~= false then
        rows[#rows + 1] = { "jump_if_false", "end" }
      end
    elseif kind == "label" then
      local name = step.name or step.label or "label"
      if name ~= "" then rows[#rows + 1] = { "label", name } end
    elseif kind == "jump" then
      local name = step.name or step.label or "end"
      rows[#rows + 1] = { "jump", name }
    elseif kind == "jump_if_yes" then
      local name = step.name or step.label or "end"
      rows[#rows + 1] = { "jump_if_true", name }
    elseif kind == "jump_if_no" then
      local name = step.name or step.label or "end"
      rows[#rows + 1] = { "jump_if_false", name }
    elseif kind == "face_player" then
      rows[#rows + 1] = { "face_player" }
    elseif kind == "heal_party" then
      rows[#rows + 1] = { "heal_party" }
    elseif kind == "set_flag" then
      rows[#rows + 1] = { "set_flag", flagName(step.flag or "FLAG") }
    elseif kind == "clear_flag" then
      rows[#rows + 1] = { "clear_flag", flagName(step.flag or "FLAG") }
    elseif kind == "check_flag_skip" then
      rows[#rows + 1] = { "check_flag", flagName(step.flag or "FLAG") }
      rows[#rows + 1] = { "jump_if_true", "end" }
    elseif kind == "check_flag_missing" then
      rows[#rows + 1] = { "check_flag", flagName(step.flag or "FLAG") }
      rows[#rows + 1] = { "jump_if_false", "end" }
    elseif kind == "give_item" then
      rows[#rows + 1] = {
        "give_item", step.item or "POTION", tonumber(step.count) or 1,
      }
    elseif kind == "take_item" then
      rows[#rows + 1] = {
        "take_item", step.item or "POTION", tonumber(step.count) or 1,
      }
    elseif kind == "check_item_skip" then
      rows[#rows + 1] = { "check_item", step.item or "POTION" }
      rows[#rows + 1] = { "jump_if_true", "end" }
    elseif kind == "check_item_missing" then
      rows[#rows + 1] = { "check_item", step.item or "POTION" }
      rows[#rows + 1] = { "jump_if_false", "end" }
    elseif kind == "give_pokemon" then
      local sp = step.species or "PIKACHU"
      local lv = tonumber(step.level) or 5
      -- gotText prints "{PLAYER} received …" (give_pokemon.asm:46).
      rows[#rows + 1] = { "give_pokemon", sp, lv, step.skipNickname and true or false, true }
    elseif kind == "give_starter" then
      -- Gift + vanilla starter flag (and optional rival index 1/2/3).
      local sp = step.species or "BULBASAUR"
      local lv = tonumber(step.level) or 5
      if step.text and step.text ~= "" then
        rows[#rows + 1] = { "show_text", step.text }
      end
      rows[#rows + 1] = { "give_pokemon", sp, lv, step.skipNickname and true or false, true }
      rows[#rows + 1] = { "set_flag", "EVENT_GOT_STARTER" }
      if step.choseFlag and step.choseFlag ~= "" then
        rows[#rows + 1] = { "set_flag", flagName(step.choseFlag) }
      end
      local rival = tonumber(step.rivalStarter)
      if rival and rival >= 1 and rival <= 3 then
        rows[#rows + 1] = { "set_field", "rivalStarter", rival }
      end
    elseif kind == "give_money" then
      rows[#rows + 1] = { "give_money", tonumber(step.amount) or 500 }
    elseif kind == "warp" then
      rows[#rows + 1] = {
        "warp",
        step.map or "PALLET_TOWN",
        tonumber(step.x) or 0,
        tonumber(step.y) or 0,
        step.facing or "down",
      }
    elseif kind == "wild_battle" then
      rows[#rows + 1] = {
        "start_battle", "wild",
        step.species or "PIDGEY", tonumber(step.level) or 5,
      }
    elseif kind == "trainer_battle" then
      if step.text and step.text ~= "" then
        rows[#rows + 1] = { "show_text", step.text }
      end
      rows[#rows + 1] = {
        "start_battle", "trainer",
        step.trainer or "OPP_BUG_CATCHER", tonumber(step.party) or 1,
      }
      if step.won and step.won ~= "" then
        rows[#rows + 1] = { "jump_if_false", "end" }
        rows[#rows + 1] = { "show_text", step.won }
      end
    elseif kind == "oneshot_trainer" then
      local done = flagName(step.flag or "BEAT_TRAINER")
      local before = step.text or "Let's fight!"
      local won = step.won or "I lost..."
      local after = step.after or "You're strong."
      local cls = step.trainer or "OPP_BUG_CATCHER"
      local party = tonumber(step.party) or 1
      rows[#rows + 1] = { "face_player" }
      rows[#rows + 1] = { "check_flag", done }
      rows[#rows + 1] = { "jump_if_true", "after_fight" }
      rows[#rows + 1] = { "show_text", before }
      rows[#rows + 1] = { "start_battle", "trainer", cls, party }
      rows[#rows + 1] = { "jump_if_false", "end" }
      rows[#rows + 1] = { "show_text", won }
      rows[#rows + 1] = { "set_flag", done }
      rows[#rows + 1] = { "jump", "end" }
      rows[#rows + 1] = { "label", "after_fight" }
      rows[#rows + 1] = { "show_text", after }
    elseif kind == "set_field" then
      local key = step.field or "mod:value"
      local val = step.value
      if step.valueType == "number" then
        val = tonumber(val) or 0
      elseif step.valueType == "bool" then
        val = (tostring(val) == "true" or val == true)
      end
      rows[#rows + 1] = { "set_field", key, val }
    elseif kind == "trade" then
      rows[#rows + 1] = {
        "trade",
        tonumber(step.index) or 1,
        flagName(step.flag or "TRADED"),
      }
    elseif kind == "oneshot_gift" then
      local done = flagName(step.flag or "DONE")
      local intro = step.text or "Here you go!"
      local after = step.after or "I already gave you one."
      local item = step.item or "POTION"
      rows[#rows + 1] = { "check_flag", done }
      rows[#rows + 1] = { "jump_if_true", "after" }
      rows[#rows + 1] = { "show_text", intro }
      rows[#rows + 1] = { "give_item", item, tonumber(step.count) or 1 }
      rows[#rows + 1] = { "set_flag", done }
      rows[#rows + 1] = { "jump", "end" }
      rows[#rows + 1] = { "label", "after" }
      rows[#rows + 1] = { "show_text", after }
    elseif kind == "oneshot_pokemon" then
      local done = flagName(step.flag or "GOT_MON")
      local intro = step.text or "Here! Take this POKeMON!"
      local after = step.after or "I already gave you one."
      local sp = step.species or "EEVEE"
      local lv = tonumber(step.level) or 25
      rows[#rows + 1] = { "check_flag", done }
      rows[#rows + 1] = { "jump_if_true", "after_mon" }
      rows[#rows + 1] = { "show_text", intro }
      rows[#rows + 1] = { "give_pokemon", sp, lv, step.skipNickname and true or false, true }
      rows[#rows + 1] = { "set_flag", done }
      rows[#rows + 1] = { "jump", "end" }
      rows[#rows + 1] = { "label", "after_mon" }
      rows[#rows + 1] = { "show_text", after }
    end
  end
  -- Avoid duplicating a trailing end label already present from decompile.
  local last = rows[#rows]
  if not (last and last[1] == "label" and last[2] == "end") then
    rows[#rows + 1] = { "label", "end" }
  end
  -- Vanilla ports use numeric jump targets (row indices).  Cloning through
  -- the editor stringifies them ("22"), which fails validation — rewrite
  -- digit targets into real labels before emit.
  return ModWriter.relabelNumericJumps(rows)
end

-- Turn numeric / digit-string jump targets into { "label", "_row_N" } anchors
-- so ScriptRunner.validate accepts editor-emitted talk scripts.
function ModWriter.relabelNumericJumps(rows)
  if type(rows) ~= "table" then return rows end
  local function jumpNum(t)
    if type(t) == "number" and t % 1 == 0 then return t end
    if type(t) == "string" and t:match("^%d+$") then return tonumber(t) end
    return nil
  end
  local src = {}
  for i, row in ipairs(rows) do
    if type(row) == "table" then
      local c = {}
      for j = 1, #row do c[j] = row[j] end
      src[i] = c
    else
      src[i] = row
    end
  end
  local targets = {}
  for _, row in ipairs(src) do
    if type(row) == "table" then
      local v = row[1]
      if v == "jump" or v == "jump_if_true" or v == "jump_if_false" then
        local n = jumpNum(row[2])
        if n and n >= 1 and n <= #src then targets[n] = true end
      end
    end
  end
  if not next(targets) then return src end
  local function labelName(n) return ("_row_%d"):format(n) end
  local out = {}
  for i, row in ipairs(src) do
    if targets[i] then
      out[#out + 1] = { "label", labelName(i) }
    end
    out[#out + 1] = row
  end
  for _, row in ipairs(out) do
    if type(row) == "table" then
      local v = row[1]
      if v == "jump" or v == "jump_if_true" or v == "jump_if_false" then
        local n = jumpNum(row[2])
        if n and targets[n] then row[2] = labelName(n) end
      end
    end
  end
  return out
end

-- Tokenize an "Engine cmd" line into a ScriptRunner row.
-- Supports words, numbers, booleans, "quoted strings", and {table} literals.
function ModWriter.parseEngineLine(line)
  line = tostring(line or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if line == "" then return { "wait", 0 } end
  local parts = {}
  local i, n = 1, #line
  while i <= n do
    local c = line:sub(i, i)
    if c:match("%s") then
      i = i + 1
    elseif c == '"' or c == "'" then
      local q, j, buf = c, i + 1, {}
      while j <= n do
        local ch = line:sub(j, j)
        if ch == "\\" and j < n then
          buf[#buf + 1] = line:sub(j + 1, j + 1)
          j = j + 2
        elseif ch == q then
          j = j + 1
          break
        else
          buf[#buf + 1] = ch
          j = j + 1
        end
      end
      parts[#parts + 1] = table.concat(buf)
      i = j
    elseif c == "{" then
      local depth, j = 1, i + 1
      while j <= n and depth > 0 do
        local ch = line:sub(j, j)
        if ch == "{" then depth = depth + 1
        elseif ch == "}" then depth = depth - 1 end
        j = j + 1
      end
      local chunk = line:sub(i, j - 1)
      local ok, val = pcall(function()
        return assert(load("return " .. chunk, "=engine_cmd"))()
      end)
      parts[#parts + 1] = ok and val or chunk
      i = j
    else
      local j = i
      while j <= n and not line:sub(j, j):match("%s") do j = j + 1 end
      local tok = line:sub(i, j - 1)
      if tok == "true" then parts[#parts + 1] = true
      elseif tok == "false" then parts[#parts + 1] = false
      elseif tonumber(tok) then parts[#parts + 1] = tonumber(tok)
      else parts[#parts + 1] = tok end
      i = j
    end
  end
  if #parts == 0 then return { "wait", 0 } end
  return parts
end

local function formatEngineValue(v, depth, bareOk)
  depth = (depth or 0) + 1
  if depth > 4 then return "{...}" end
  local tv = type(v)
  if tv == "string" then
    -- Bare identifiers only for top-level script args (verb, FLAG, SPECIES).
    -- Inside {tables} always quote so load() round-trips.
    if bareOk and v:match("^[%w_]+$") then return v end
    return string.format("%q", v)
  elseif tv == "number" or tv == "boolean" then
    return tostring(v)
  elseif tv == "table" then
    local bits, n = {}, #v
    for i = 1, n do bits[#bits + 1] = formatEngineValue(v[i], depth, false) end
    local keys = {}
    for k in pairs(v) do
      if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then
        keys[#keys + 1] = k
      end
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
      local key = (type(k) == "string" and k:match("^[%a_][%w_]*$"))
        and k or ("[" .. formatEngineValue(k, depth, false) .. "]")
      bits[#bits + 1] = key .. " = " .. formatEngineValue(v[k], depth, false)
    end
    return "{ " .. table.concat(bits, ", ") .. " }"
  end
  return "nil"
end

function ModWriter.formatEngineLine(row)
  if type(row) ~= "table" then return tostring(row or "") end
  local parts = {}
  for i = 1, #row do
    parts[i] = formatEngineValue(row[i], 0, true)
  end
  return table.concat(parts, " ")
end

-- Inverse of stepsToRows for browsing vanilla / mod ScriptRunner rows.
-- Recognizes common editor pairings; unknown verbs become raw steps.
function ModWriter.rowsToSteps(rows)
  local steps = {}
  if type(rows) ~= "table" then return steps end
  rows = ModWriter.relabelNumericJumps(rows)

  local function shortFlag(name)
    name = tostring(name or "")
    return name:gsub("^MOD_[^_]+_", "")
  end

  local function pushRaw(row)
    local copy = {}
    for i = 1, #row do copy[i] = row[i] end
    steps[#steps + 1] = {
      kind = "raw",
      note = ModWriter.formatEngineLine(copy),
      row = copy,
    }
  end

  local i = 1
  while i <= #rows do
    local row = rows[i]
    if type(row) == "function" then
      steps[#steps + 1] = { kind = "raw", note = "(inline Lua)" }
      i = i + 1
    elseif type(row) ~= "table" or row[1] == nil then
      i = i + 1
    else
      local verb = row[1]
      local n1 = rows[i + 1]
      local paired = type(n1) == "table" and n1[1]

      if verb == "show_image" then
        steps[#steps + 1] = {
          kind = "show_image",
          path = tostring(row[2] or ""),
          text = (type(row[3]) == "string" and row[3]) or "",
        }
        i = i + 1
      elseif verb == "show_text" then
        steps[#steps + 1] = require("EventArtwork").unpack(row[2]) or { kind = "show_text", text = tostring(row[2] or "") }
        i = i + 1
      elseif verb == "ask" then
        local step = { kind = "ask", text = tostring(row[2] or "OK?"), skipOnNo = false }
        if paired == "jump_if_false" and (n1[2] == "end" or n1[2] == nil) then
          step.skipOnNo = true
          i = i + 2
        else
          i = i + 1
        end
        steps[#steps + 1] = step
      elseif verb == "label" then
        -- Skip synthetic trailing end unless it's mid-script.
        if row[2] == "end" and i == #rows then
          i = i + 1
        else
          steps[#steps + 1] = { kind = "label", name = tostring(row[2] or "label") }
          i = i + 1
        end
      elseif verb == "jump" then
        steps[#steps + 1] = { kind = "jump", name = tostring(row[2] or "end") }
        i = i + 1
      elseif verb == "jump_if_true" then
        steps[#steps + 1] = { kind = "jump_if_yes", name = tostring(row[2] or "end") }
        i = i + 1
      elseif verb == "jump_if_false" then
        steps[#steps + 1] = { kind = "jump_if_no", name = tostring(row[2] or "end") }
        i = i + 1
      elseif verb == "face_player" then
        steps[#steps + 1] = { kind = "face_player" }
        i = i + 1
      elseif verb == "heal_party" then
        steps[#steps + 1] = { kind = "heal_party" }
        i = i + 1
      elseif verb == "set_flag" then
        steps[#steps + 1] = { kind = "set_flag", flag = shortFlag(row[2]) }
        i = i + 1
      elseif verb == "clear_flag" then
        steps[#steps + 1] = { kind = "clear_flag", flag = shortFlag(row[2]) }
        i = i + 1
      elseif verb == "check_flag" and paired == "jump_if_true" and n1[2] == "end" then
        steps[#steps + 1] = { kind = "check_flag_skip", flag = shortFlag(row[2]) }
        i = i + 2
      elseif verb == "check_flag" and paired == "jump_if_false" and n1[2] == "end" then
        steps[#steps + 1] = { kind = "check_flag_missing", flag = shortFlag(row[2]) }
        i = i + 2
      elseif verb == "check_item" and paired == "jump_if_true" and n1[2] == "end" then
        steps[#steps + 1] = { kind = "check_item_skip", item = tostring(row[2] or "POTION") }
        i = i + 2
      elseif verb == "check_item" and paired == "jump_if_false" and n1[2] == "end" then
        steps[#steps + 1] = {
          kind = "check_item_missing", item = tostring(row[2] or "POTION"),
        }
        i = i + 2
      elseif verb == "give_item" then
        steps[#steps + 1] = {
          kind = "give_item",
          item = tostring(row[2] or "POTION"),
          count = tonumber(row[3]) or 1,
        }
        i = i + 1
      elseif verb == "take_item" then
        steps[#steps + 1] = {
          kind = "take_item",
          item = tostring(row[2] or "POTION"),
          count = tonumber(row[3]) or 1,
        }
        i = i + 1
      elseif verb == "give_pokemon" then
        steps[#steps + 1] = {
          kind = "give_pokemon",
          species = tostring(row[2] or "PIKACHU"),
          level = tonumber(row[3]) or 5,
          skipNickname = row[4] and true or nil,
        }
        i = i + 1
      elseif verb == "give_money" then
        steps[#steps + 1] = { kind = "give_money", amount = tonumber(row[2]) or 500 }
        i = i + 1
      elseif verb == "warp" then
        steps[#steps + 1] = {
          kind = "warp",
          map = tostring(row[2] or "PALLET_TOWN"),
          x = tonumber(row[3]) or 0,
          y = tonumber(row[4]) or 0,
          facing = tostring(row[5] or "down"),
        }
        i = i + 1
      elseif verb == "start_battle" and row[2] == "wild" then
        steps[#steps + 1] = {
          kind = "wild_battle",
          species = tostring(row[3] or "PIDGEY"),
          level = tonumber(row[4]) or 5,
        }
        i = i + 1
      elseif verb == "start_battle" and row[2] == "trainer" then
        steps[#steps + 1] = {
          kind = "trainer_battle",
          trainer = tostring(row[3] or "OPP_BUG_CATCHER"),
          party = tonumber(row[4]) or 1,
        }
        i = i + 1
      elseif verb == "set_field" then
        local val = row[3]
        local vt = "str"
        if type(val) == "number" then vt = "number"
        elseif type(val) == "boolean" then vt = "bool" end
        steps[#steps + 1] = {
          kind = "set_field",
          field = tostring(row[2] or "mod:value"),
          value = tostring(val == nil and "" or val),
          valueType = vt,
        }
        i = i + 1
      else
        pushRaw(row)
        i = i + 1
      end
    end
  end
  return steps
end

return ModWriter
