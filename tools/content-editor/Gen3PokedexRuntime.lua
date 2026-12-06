-- Export source (not bytecode): the Pokedex lists a mod defines (Gen3Pokedex,
-- the POKEDEX tab). One National list with a number for every Pokemon, and
-- any number of regional dexes with their own numbering; the player swaps
-- between the ones that are unlocked with L / R on the Pokedex list.
-- Only numbers and names are carried in the mod; the screens stay the game's.
local M = {}

-- the numero sign the game prints before a dex number (UTF-8 bytes, so this
-- file stays plain ASCII inside the exported mod)
local NUMERO = "\226\132\150"

local function has(list, v)
  for _, x in ipairs(list or {}) do if x == v then return true end end
  return false
end

-- ---- Entry pages (step 4): what they hold ---------------------------------
-- Pages after the game's own on a Pokemon's entry. Each piece is shown once
-- the Pokemon is seen, once it is caught, or never ("off").
M.PAGES = {
  { key = "stats", items = { "types", "stats", "total", "abilities" } },
  { key = "moves", items = { "level", "tm", "tutor", "egg" } },
  { key = "evolutions", items = { "evoFrom", "evoInto", "evoHow" } },
  { key = "forms", items = { "formNames", "formCaught" } },
  { key = "where", items = { "whereMap", "whereMethod", "whereTime", "whereSeason", "whereRate", "whereArea" } },
}
M.SHOW_DEFAULT = {
  types = "seen", stats = "caught", total = "caught", abilities = "caught",
  level = "caught", tm = "caught", tutor = "caught", egg = "caught",
  evoFrom = "seen", evoInto = "seen", evoHow = "caught",
  formNames = "seen", formCaught = "seen",
  whereMap = "seen", whereMethod = "seen", whereTime = "caught", whereSeason = "caught", whereRate = "caught",
  whereArea = "seen",
}
M.PAGE_WORDS = {
  titleStats = "BASE STATS", titleMoves = "MOVES", titleEvolutions = "EVOLUTION", titleForms = "FORMS",
  titleWhere = "WHERE TO FIND", whereNone = "NOT FOUND IN THE WILD", pagesHint = "SELECT: MORE",
}
local TITLE_KEY = { stats = "titleStats", moves = "titleMoves", evolutions = "titleEvolutions", forms = "titleForms", where = "titleWhere" }
M.LINES_PER_PAGE = 9
local HIDDEN = "?????"

-- how a Pokemon evolves, in a few words
local EVO_TEXT = {
  [1] = "FRIENDSHIP", [2] = "FRIENDSHIP, DAY", [3] = "FRIENDSHIP, NIGHT", [5] = "TRADE", [15] = "BEAUTY",
}
local function evoHow(e, data)
  local m, p = tonumber(e.method) or 0, tonumber(e.param) or 0
  if EVO_TEXT[m] then return EVO_TEXT[m] end
  if m == 4 or m == 11 or m == 12 or m == 13 then return "LV " .. p end
  if m == 8 then return "LV " .. p .. " ATK>DEF" end
  if m == 9 then return "LV " .. p .. " ATK=DEF" end
  if m == 10 then return "LV " .. p .. " ATK<DEF" end
  if m == 14 then return "LV " .. p .. " SPARE" end
  if m == 6 then return "TRADE, " .. tostring(data.itemName(p)) end
  if m == 7 then return tostring(data.itemName(p)) end
  return "SPECIAL"
end

--- The pages for one Pokemon: { {key, title, lines} }, each line a list of
-- { x, text } cells (x from the page's left edge). A long page is split in
-- parts ("MOVES 1/3"). `settings` = core.pagesOf(dex); `state` = {seen, caught};
-- `data` reads the game (see install). Pages with nothing to show are left out.
function M.buildPages(sp, settings, data, state, perPage)
  perPage = perPage or M.LINES_PER_PAGE
  local out = {}
  -- true = show, false = not yet (caught needed), nil = never
  local function vis(item)
    local m = settings.show[item]
    if m == "off" then return nil end
    if m == "caught" then return state.caught == true end
    return true
  end
  local function word(key) return settings.words[key] or M.PAGE_WORDS[key] end
  local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if ok then return v end
    return nil
  end
  local function add(key, lines, extra)
    if #lines == 0 then return end
    local parts = math.ceil(#lines / perPage)
    for part = 1, parts do
      local chunk = {}
      for i = (part - 1) * perPage + 1, math.min(#lines, part * perPage) do chunk[#chunk + 1] = lines[i] end
      local title = word(TITLE_KEY[key])
      if parts > 1 then title = title .. " " .. part .. "/" .. parts end
      local pg = { key = key, title = title, lines = chunk }
      for k, v in pairs(extra or {}) do pg[k] = v end
      out[#out + 1] = pg
    end
  end
  local pageExtra
  local function moveName(id) return tostring(call(data.moveName, id) or ("MOVE " .. tostring(id))) end
  -- a list of entries two to a line
  local function pairsOf(lines, items)
    for i = 1, #items, 2 do
      local line = { { x = 0, text = items[i] } }
      if items[i + 1] then line[2] = { x = 104, text = items[i + 1] } end
      lines[#lines + 1] = line
    end
  end

  for _, page in ipairs(M.PAGES) do
    if settings.on[page.key] then
      local lines = {}
      if page.key == "stats" then
        local v = vis("types")
        if v ~= nil then
          local text = HIDDEN
          if v then
            local t = call(data.types, sp) or {}
            local a, b = tonumber(t[1]), tonumber(t[2])
            text = tostring(a and call(data.typeName, a) or "")
            if b and b ~= a then text = text .. " / " .. tostring(call(data.typeName, b) or "") end
          end
          lines[#lines + 1] = { { x = 0, text = "TYPE" }, { x = 56, text = text } }
        end
        v = vis("stats")
        local st = call(data.stats, sp)
        if v ~= nil then
          local function n(k) return v and st and tostring(tonumber(st[k]) or 0) or "???" end
          lines[#lines + 1] = { { x = 0, text = "HP" }, { x = 56, text = n("hp") }, { x = 104, text = "SP. ATK" }, { x = 168, text = n("spa") } }
          lines[#lines + 1] = { { x = 0, text = "ATTACK" }, { x = 56, text = n("atk") }, { x = 104, text = "SP. DEF" }, { x = 168, text = n("spd") } }
          lines[#lines + 1] = { { x = 0, text = "DEFENSE" }, { x = 56, text = n("def") }, { x = 104, text = "SPEED" }, { x = 168, text = n("spe") } }
        end
        v = vis("total")
        if v ~= nil then
          local total = 0
          for _, k in ipairs({ "hp", "atk", "def", "spa", "spd", "spe" }) do total = total + (st and tonumber(st[k]) or 0) end
          lines[#lines + 1] = { { x = 0, text = "TOTAL" }, { x = 56, text = v and tostring(total) or "???" } }
        end
        v = vis("abilities")
        if v ~= nil then
          local ab = call(data.abilities, sp) or {}
          local names = {}
          if v then
            for _, id in ipairs({ tonumber(ab[1]), tonumber(ab[2]) }) do
              if id and id > 0 then
                local name = tostring(call(data.abilityName, id) or "")
                if name ~= "" and name ~= names[1] then names[#names + 1] = name end
              end
            end
          else
            names[1] = HIDDEN
          end
          for i, name in ipairs(names) do
            lines[#lines + 1] = { { x = 0, text = i == 1 and "ABILITY" or "" }, { x = 56, text = name } }
          end
        end
      elseif page.key == "moves" then
        local groups = {
          { item = "level", head = "LEVEL UP", list = function()
            local items = {}
            for _, e in ipairs(call(data.learnset, sp) or {}) do
              local lv = tonumber(e[1] or e.level) or 0
              local mv = tonumber(e[2] or e.move) or 0
              if mv > 0 then items[#items + 1] = "LV" .. lv .. " " .. moveName(mv) end
            end
            return items
          end },
          { item = "tm", head = "TM / HM", list = function()
            local items = {}
            for _, e in ipairs(call(data.tmMoves, sp) or {}) do items[#items + 1] = e.label .. " " .. moveName(e.move) end
            return items
          end },
          { item = "tutor", head = "TUTOR", list = function()
            local items = {}
            for _, mv in ipairs(call(data.tutorMoves, sp) or {}) do items[#items + 1] = moveName(mv) end
            return items
          end },
          { item = "egg", head = "EGG MOVES", list = function()
            local items = {}
            for _, mv in ipairs(call(data.eggMoves, sp) or {}) do items[#items + 1] = moveName(mv) end
            return items
          end },
        }
        for _, g in ipairs(groups) do
          local v = vis(g.item)
          if v ~= nil then
            local items = v and g.list() or { HIDDEN }
            if #items > 0 then
              lines[#lines + 1] = { { x = 0, text = g.head } }
              pairsOf(lines, items)
            end
          end
        end
      elseif page.key == "evolutions" then
        local how = vis("evoHow")
        local function row(e, nameSp)
          local line = { { x = 8, text = tostring(call(data.name, nameSp) or "?") } }
          if how ~= nil then line[2] = { x = 96, text = how and evoHow(e, data) or HIDDEN } end
          return line
        end
        local from, into = vis("evoFrom"), vis("evoInto")
        local fromList = from ~= nil and (call(data.evolvesFrom, sp) or {}) or {}
        local intoList = into ~= nil and (call(data.evolutions, sp) or {}) or {}
        if #fromList > 0 then
          lines[#lines + 1] = { { x = 0, text = "EVOLVES FROM" } }
          for _, e in ipairs(fromList) do lines[#lines + 1] = from and row(e, e.from) or { { x = 8, text = HIDDEN } } end
        end
        if #intoList > 0 then
          lines[#lines + 1] = { { x = 0, text = "EVOLVES INTO" } }
          for _, e in ipairs(intoList) do lines[#lines + 1] = into and row(e, e.target) or { { x = 8, text = HIDDEN } } end
        end
        if #lines == 0 and (from ~= nil or into ~= nil) then lines[1] = { { x = 0, text = "DOES NOT EVOLVE" } } end
      elseif page.key == "forms" then
        local names, which = vis("formNames"), vis("formCaught")
        local rows = call(data.forms, sp)
        if rows and #rows > 1 and names ~= nil then
          for _, r in ipairs(rows) do
            local line = { { x = 0, text = names and tostring(r.name ~= "" and r.name or call(data.name, r.index) or "?"):upper() or HIDDEN } }
            if which ~= nil then
              local status = HIDDEN
              if which then
                status = state.caughtSp and state.caughtSp(r.index) and "CAUGHT"
                  or (state.seenSp and state.seenSp(r.index) and "SEEN") or "-----"
              end
              line[2] = { x = 128, text = status }
            end
            lines[#lines + 1] = line
          end
        end
      elseif page.key == "where" then
        local map, method = vis("whereMap"), vis("whereMethod")
        local time, season, rate = vis("whereTime"), vis("whereSeason"), vis("whereRate")
        -- the area map beside the list, where the screen can draw one
        local area = vis("whereArea")
        local withMap = area ~= nil and type(data.areaMarkers) == "function"
        local entries = call(data.where, sp) or {}
        if map ~= nil or method ~= nil then
          if not map and map ~= nil then
            lines[1] = { { x = 0, text = HIDDEN } }
          elseif #entries == 0 then
            lines[1] = { { x = 0, text = word("whereNone") } }
          else
            for _, e in ipairs(entries) do
              local pct
              if rate ~= nil then
                pct = rate and ((e.rateMin and e.rateMin ~= e.rate) and (e.rateMin .. "-" .. e.rate .. "%") or (e.rate .. "%")) or "??%"
              end
              if withMap then
                -- (half the width: the map, then how and how rare under it)
                if map then lines[#lines + 1] = { { x = 0, text = e.map } } end
                local line = {}
                if method ~= nil then line[#line + 1] = { x = map and 8 or 0, text = method and e.method or HIDDEN } end
                if pct then line[#line + 1] = { x = 80, text = pct } end
                if #line > 0 then lines[#lines + 1] = line end
              else
                local line = {}
                if map then line[#line + 1] = { x = 0, text = e.map } end
                if method ~= nil then line[#line + 1] = { x = map and 104 or 0, text = method and e.method or HIDDEN } end
                if pct then line[#line + 1] = { x = 172, text = pct } end
                lines[#lines + 1] = line
              end
              local extra = {}
              if time and e.times then extra[#extra + 1] = e.times end
              if season and e.seasons then extra[#extra + 1] = e.seasons end
              if #extra > 0 then lines[#lines + 1] = { { x = 8, text = table.concat(extra, "  ") } } end
            end
          end
        end
        if withMap then
          if #lines == 0 then lines[1] = { { x = 0, text = "" } } end
          pageExtra = { area = { shown = area == true, markers = area and (call(data.areaMarkers, sp, entries) or {}) or {} } }
        end
      end
      add(page.key, lines, pageExtra)
      pageExtra = nil
    end
  end
  return out
end

-- ---- Where to find: every wild encounter table, by Pokemon ----------------
local LAND_W = { 20, 20, 10, 10, 10, 10, 5, 5, 4, 4, 1, 1 }
local WATER_W = { 60, 30, 5, 4, 1 }
local RODS = { { "OLD ROD", 1, { 70, 30 } }, { "GOOD ROD", 3, { 60, 20, 20 } }, { "SUPER ROD", 6, { 40, 40, 15, 4, 1 } } }
local KINDS = { { "land", "GRASS", LAND_W }, { "water", "SURF", WATER_W }, { "rocks", "ROCK SMASH", WATER_W }, { "fishing" } }
M.SEASONS = { "spring", "summer", "autumn", "winter" }
M.PERIODS = { "morning", "day", "night" }
local SHORT = { spring = "SPRING", summer = "SUMMER", autumn = "AUTUMN", winter = "WINTER", morning = "MORNING", day = "DAY", night = "NIGHT" }
local METHOD_ORDER = { GRASS = 1, SURF = 2, ["ROCK SMASH"] = 3, ["OLD ROD"] = 4, ["GOOD ROD"] = 5, ["SUPER ROD"] = 6 }

--- A map's name from an encounter table id ("FR_ROUTE_1" -> "ROUTE 1").
function M.mapLabel(id)
  local s = tostring(id or ""):gsub("^FR_", ""):gsub("^EM_", ""):gsub("^SEVII_", "")
  s = s:gsub("(%a)(%d)", "%1 %2"):gsub("_", " "):gsub("%s+", " ")
  return (s:gsub("^%s+", ""):gsub("%s+$", "")):upper()
end

--- species -> { {map, method, rate, rateMin, times, seasons} }, from
-- src = { tables = {[id] = table}, lists = {encounters, crystal, allDay},
--   speciesNum(id), original(table) }. `times` / `seasons` are nil when the
-- Pokemon is there at every time / in every season.
function M.whereIndex(src)
  local tables = type(src.tables) == "table" and src.tables or {}
  local lists = type(src.lists) == "table" and src.lists or {}
  local num = type(src.speciesNum) == "function" and src.speciesNum or tonumber
  local function speciesOf(slot)
    if type(slot) ~= "table" then return nil end
    local v = slot.species or slot[1]
    local ok, n = pcall(num, v)
    return ok and tonumber(n) or tonumber(v)
  end
  local function keyOf(id, t)
    if type(t) == "table" and t.mapGroup ~= nil and t.mapNum ~= nil then return tostring(t.mapGroup) .. ":" .. tostring(t.mapNum) end
    local g, n = tostring(id):match("^(%d+):(%d+)$")
    if g then return g .. ":" .. n end
    return "id:" .. tostring(id)
  end
  -- the maps, each once, named by one of their ids
  local maps, order = {}, {}
  local ids = {}
  for id in pairs(tables) do ids[#ids + 1] = id end
  table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
  for _, id in ipairs(ids) do
    local t = tables[id]
    if type(t) == "table" then
      local k = keyOf(id, t)
      local m = maps[k]
      if not m then
        m = { key = k, t = t, ids = {} }
        maps[k] = m
        order[#order + 1] = m
      end
      m.ids[#m.ids + 1] = id
      if not m.name and not tostring(id):match("^%d+:%d+$") then m.name = M.mapLabel(id) end
    end
  end
  -- the lists by time and season, found by id or by map
  local function byMap(set)
    local out = {}
    for id, v in pairs(type(set) == "table" and set or {}) do
      out[keyOf(id, tables[id])] = v
      out["id:" .. tostring(id)] = out["id:" .. tostring(id)] or v
    end
    return out
  end
  local users, crys, pins = byMap(lists.encounters), byMap(lists.crystal), byMap(lists.allDay)
  local function lookup(set, m)
    if set[m.key] then return set[m.key] end
    for _, id in ipairs(m.ids) do if set["id:" .. tostring(id)] then return set["id:" .. tostring(id)] end end
    return nil
  end
  local function slotsOf(area)
    if type(area) ~= "table" then return nil end
    if type(area.slots) == "table" then return area.slots end
    if type(area.mons) == "table" then return area.mons end
    if #area > 0 then return area end
    return nil
  end

  local found = {}   -- species -> key -> entry
  local function note(sp, m, method, season, period, pct)
    if not sp or sp <= 0 or pct <= 0 then return end
    found[sp] = found[sp] or {}
    local k = m.key .. "|" .. method
    local e = found[sp][k]
    if not e then
      local g, n = m.key:match("^(%d+):(%d+)$")
      e = { map = m.name or M.mapLabel(m.ids[1]), method = method, times = {}, seasons = {}, rate = pct, rateMin = pct,
        split = m.split, group = tonumber(g), num = tonumber(n) }
      found[sp][k] = e
    end
    e.rate, e.rateMin = math.max(e.rate, pct), math.min(e.rateMin, pct)
    if period then e.times[period] = true end
    if season then e.seasons[season] = true end
  end

  for _, m in ipairs(order) do
    local t = m.t
    if type(t.variants) == "table" and type(t.variants[1]) == "table" then t = t.variants[1] end
    local orig = type(src.original) == "function" and src.original(m.t) or nil
    local user, cry, pin = lookup(users, m), lookup(crys, m), lookup(pins, m) or {}
    local function base(kind)
      local a
      if type(orig) == "table" then
        a = orig[kind]
        if kind == "land" and not a then a = orig.grass end
        if a == false then a = nil end
      else
        a = t[kind]
        if kind == "land" and not a then a = t.grass end
      end
      return a
    end
    local function u(key, kind) return type(user) == "table" and type(user[key]) == "table" and user[key][kind] or nil end
    for _, K in ipairs(KINDS) do
      local kind = K[1]
      local seasonSplit, periodSplit = false, false
      for _, s in ipairs(M.SEASONS) do
        if u(s, kind) then seasonSplit = true end
        for _, p in ipairs(M.PERIODS) do if u(s .. "_" .. p, kind) then seasonSplit, periodSplit = true, true end end
      end
      for _, p in ipairs(M.PERIODS) do
        if u(p, kind) then periodSplit = true end
        if type(cry) == "table" and type(cry[p]) == "table" and cry[p][kind] then periodSplit = true end
      end
      if pin[kind] and not seasonSplit then periodSplit = false end
      local function resolve(s, p)
        if s then
          local sAll, sTimed = u(s, kind), false
          for _, q in ipairs(M.PERIODS) do if u(s .. "_" .. q, kind) then sTimed = true end end
          if sAll or sTimed then
            if sTimed and not pin[kind] and p and u(s .. "_" .. p, kind) then return u(s .. "_" .. p, kind) end
            if sAll then return sAll end
            return base(kind)
          end
        end
        if pin[kind] then return base(kind) end
        local timed = false
        for _, q in ipairs(M.PERIODS) do if u(q, kind) then timed = true end end
        if timed then return (p and u(p, kind)) or base(kind) end
        local cryTimed = false
        for _, q in ipairs(M.PERIODS) do if type(cry) == "table" and type(cry[q]) == "table" and cry[q][kind] then cryTimed = true end end
        if cryTimed then return (p and type(cry[p]) == "table" and cry[p][kind]) or base(kind) end
        return base(kind)
      end
      m.split = { seasons = seasonSplit, periods = periodSplit }
      local seasons = seasonSplit and M.SEASONS or { false }
      local periods = periodSplit and M.PERIODS or { false }
      for _, s in ipairs(seasons) do
        for _, p in ipairs(periods) do
          local slots = slotsOf(resolve(s or nil, p or nil))
          if slots then
            if kind == "fishing" then
              for _, rod in ipairs(RODS) do
                local per = {}
                for j, w in ipairs(rod[3]) do
                  local sp = speciesOf(slots[rod[2] + j - 1])
                  if sp then per[sp] = (per[sp] or 0) + w end
                end
                for sp, pct in pairs(per) do note(sp, m, rod[1], s or nil, p or nil, pct) end
              end
            else
              local per = {}
              for i, slot in ipairs(slots) do
                local sp = speciesOf(slot)
                if sp then per[sp] = (per[sp] or 0) + (K[3][i] or 0) end
              end
              for sp, pct in pairs(per) do note(sp, m, K[2], s or nil, p or nil, pct) end
            end
          end
        end
      end
    end
  end

  local out = {}
  for sp, byKey in pairs(found) do
    local list = {}
    for _, e in pairs(byKey) do
      local function summary(set, all)
        local n, words = 0, {}
        for _, k in ipairs(all) do if set[k] then n = n + 1; words[#words + 1] = SHORT[k] end end
        if n == 0 or n == #all then return nil end
        return table.concat(words, " ")
      end
      list[#list + 1] = { map = e.map, method = e.method, rate = e.rate, rateMin = e.rateMin, group = e.group, num = e.num,
        times = e.split and e.split.periods and summary(e.times, M.PERIODS) or nil,
        seasons = e.split and e.split.seasons and summary(e.seasons, M.SEASONS) or nil }
    end
    table.sort(list, function(a, b)
      if a.map ~= b.map then return a.map < b.map end
      return (METHOD_ORDER[a.method] or 9) < (METHOD_ORDER[b.method] or 9)
    end)
    out[sp] = list
  end
  return out
end

-- ---- The other game's Pokedex screens ---------------------------------------
-- (gen3Pokedex.style) A FireRed / LeafGreen game showing R/S/E's screens, or
-- the other way round. Their art and layouts are read from the player's own
-- import of that game (the mod carries none); what the game itself has
-- (entries, names, pictures) stays its own.
M.SCREEN = { rse = "src.ui.game3.rse.pokedex", frlg = "src.ui.game3.pokedex" }
M.OTHER_VERSIONS = { rse = { "emerald" }, frlg = { "firered", "leafgreen" } }
-- the files those screens need that the other game hasn't got
M.FOREIGN_PATHS = {
  rse = { "data/generated/gba/rse/", "data/generated/gba/region_map/map_sections.lua", "data/generated/gba/pokemon/pokedex/regional.lua" },
  frlg = { "data/generated/gba/pokemon/pokedex/", "data/generated/gba/region_map/" },
}
--- A footprint's path in the other family's folder (FR/LG keep them in
-- pokemon/pokedex/footprints, R/S/E in pokemon/footprints), or nil.
function M.footprintTwin(path)
  path = tostring(path or "")
  local head, n = path:match("^(.-pokemon/)pokedex/footprints/(%d+%.rgba)$")
  if head then return head .. "footprints/" .. n end
  head, n = path:match("^(.-pokemon/)footprints/(%d+%.rgba)$")
  if head then return head .. "pokedex/footprints/" .. n end
  return nil
end

function M.foreignPath(style, rel)
  rel = tostring(rel or "")
  for _, p in ipairs(M.FOREIGN_PATHS[style] or {}) do
    if rel:sub(1, #p) == p then return true end
  end
  return false
end

--- R/S/E's screens load layouts and pictures through scene_kit straight from
-- the game's files: what this game hasn't got is read with `read(path)`.
function M.wrapSceneKit(Kit, wanted, read)
  if type(Kit) ~= "table" or Kit._dexOtherScreens then return end
  Kit._dexOtherScreens = true
  local tables, pics = {}, {}
  local loadLua, image = Kit.loadLua, Kit.image
  if type(loadLua) == "function" then
    Kit.loadLua = function(path, ...)
      local v = loadLua(path, ...)
      if v ~= nil or not wanted(path) then return v end
      if tables[path] == nil then
        local t = false
        local okR, bytes = pcall(read, path)
        if okR and type(bytes) == "string" then
          local okL, fn = pcall(load, bytes, "@" .. tostring(path))
          if okL and fn then
            local okV, value = pcall(fn)
            if okV and type(value) == "table" then t = value end
          end
        end
        tables[path] = t
      end
      return tables[path] or nil
    end
  end
  if type(image) == "function" then
    Kit.image = function(path, ...)
      local v = image(path, ...)
      if v ~= nil or not wanted(path) then return v end
      if pics[path] == nil then
        local img = false
        local okR, bytes = pcall(read, path)
        if okR and type(bytes) == "string" and love and love.graphics then
          local okI, made = pcall(function() return love.graphics.newImage(love.filesystem.newFileData(bytes, tostring(path))) end)
          if okI and made then
            if made.setFilter then made:setFilter("nearest", "nearest") end
            img = made
          end
        end
        pics[path] = img
      end
      return pics[path] or nil
    end
  end
end

--- Set the game up for the other family's screens. false when the player
-- has no import of that game (the game's own screens stay).
function M.otherScreens(style)
  local Cache = require("src.import.CacheFs")
  local GV = require("src.core.GameVersion")
  local prefix
  for _, v in ipairs(M.OTHER_VERSIONS[style] or {}) do
    local okP, pre = pcall(GV.cachePrefix, v)
    if okP and type(pre) == "string" then
      local okR, marker = pcall(Cache.readAt, pre .. "rom-cache.complete")
      if okR and type(marker) == "string" then prefix = pre break end
    end
  end
  if not prefix then return false end
  local function wanted(rel) return M.foreignPath(style, rel) end
  -- the cache: a file this game hasn't got, from the other game
  if not Cache._dexOtherScreens then
    Cache._dexOtherScreens = true
    local readAt = Cache.readAt
    Cache.readAt = function(path, ...)
      local bytes = readAt(path, ...)
      if bytes ~= nil then return bytes end
      -- (a footprint: the game's own, from where this game keeps them)
      local twin = M.footprintTwin(path)
      if twin then
        bytes = readAt(twin, ...)
        if bytes ~= nil then return bytes end
      end
      local rel = tostring(path)
      local okH, host = pcall(GV.cachePrefix)
      host = okH and type(host) == "string" and host or ""
      if host ~= "" and rel:sub(1, #host) == host then rel = rel:sub(#host + 1) end
      if rel:sub(1, #prefix) == prefix or not wanted(rel) then return nil end
      return readAt(prefix .. rel)
    end
  end
  -- R/S/E's screens' own loaders
  local okK, Kit = pcall(require, "src.ui.game3.rse.scene_kit")
  if okK then M.wrapSceneKit(Kit, wanted, function(path) return Cache.readAt(prefix .. path) end) end
  -- the start menu opens these screens
  local Screens = require("src.ui.game3.screens")
  if not Screens._dexOtherScreens then
    Screens._dexOtherScreens = true
    local path = Screens.path
    Screens.path = function(id, session)
      if id == "pokedex" then return M.SCREEN[style] end
      return path(id, session)
    end
  end
  return true
end

-- The words the other family's screens ask the game for, which this game's
-- text hasn't got (plain English, as those games print them).
M.OTHER_TEXT = {
  rse = {
    gText_CryOf = "CRY OF", gText_SizeComparedTo = "SIZE COMPARED TO ",
    gText_PokedexRegistration = "POK\195\169DEX registration completed.",
    gText_HTHeight = "HT", gText_WTWeight = "WT", gText_UnkHeight = "??'??\"", gText_UnkWeight = "????.? lbs.",
    gText_Pokemon = "POK\195\169MON", gText_5MarksPokemon = "????? POK\195\169MON",
    gText_SearchingPleaseWait = "Searching...\nPlease wait.", gText_SearchCompleted = "Search completed.",
    gText_NoMatchingPkmnWereFound = "No matching POK\195\169MON were found.", gText_SelectorArrow = ">",
    gText_NumberClear01 = "No.",
  },
  frlg = {
    gText_5Dashes = "-----", gText_Area = "AREA", gText_AreaUnknown = "AREA UNKNOWN", gText_Cry = "CRY",
    gText_HT = "HT", gText_WT = "WT", gText_Lbs = "lbs.", gText_Kanto = "KANTO", gText_National = "NATIONAL",
    gText_Seen = "SEEN:", gText_Owned = "OWNED:", gText_Page = "PAGE", gText_Size = "SIZE", gText_Next = "A NEXT",
    gText_PokedexPokemon = "POK\195\169MON", gText_PokemonListNoColor = "POK\195\169MON LIST",
    gText_PokedexTableOfContents = "POK\195\169DEX   TABLE OF CONTENTS",
    gText_PickOK = "PICK   A OK", gText_PickOKExit = "PICK   A OK   B CANCEL",
    gText_PickFlipPageCheckCancel = "PICK   FLIP PAGE   A CHECK   B CANCEL",
    gText_NextDataCancel = "A NEXT DATA   B CANCEL", gText_CancelPreviousData = "B CANCEL/PREVIOUS DATA",
  },
}
do
  local habitats = { "GRASSLAND", "FOREST", "WATER'S-EDGE", "SEA", "CAVE", "MOUNTAIN", "ROUGH-TERRAIN", "URBAN", "RARE" }
  local T = M.OTHER_TEXT.frlg
  local kanto = { "POK\195\169MON LIST", "NUMERICAL MODE", "POK\195\169MON HABITATS" }
  local nat = { "POK\195\169MON LIST", "NUMERICAL MODE: KANTO", "NUMERICAL MODE: NATIONAL", "POK\195\169MON HABITATS" }
  for i, h in ipairs(habitats) do
    local name = h .. " POK\195\169MON"
    T[string.format("sDexCategoryNamePtrs[%d]", i - 1)] = name
    kanto[#kanto + 1], nat[#nat + 1] = name, name
  end
  for _, tail in ipairs({ "SEARCH", "A TO Z MODE", "TYPE MODE", "LIGHTEST MODE", "SMALLEST MODE", "POK\195\169DEX OTHER", "CLOSE POK\195\169DEX" }) do
    kanto[#kanto + 1], nat[#nat + 1] = tail, tail
  end
  for i, text in ipairs(kanto) do T[string.format("sListMenuItems_KantoDexModeSelect[%d]", i - 1)] = text end
  for i, text in ipairs(nat) do T[string.format("sListMenuItems_NatDexModeSelect[%d]", i - 1)] = text end
end

--- The other family's screens ask for words this game's text hasn't got (the
-- game stops on a missing one): those come from M.OTHER_TEXT.
function M.otherText()
  local okT, RomText = pcall(require, "src.core.game3.rom_text")
  if not (okT and type(RomText) == "table" and type(RomText.plain) == "function") then return false end
  if RomText._dexOtherText then return true end
  RomText._dexOtherText = true
  local plain, has = RomText.plain, RomText.has
  local function word(key)
    local w = M.OTHER_TEXT.frlg[key] or M.OTHER_TEXT.rse[key]
    if w == nil then return nil end
    if type(has) ~= "function" then return nil end
    local ok, there = pcall(has, key)
    if ok and there then return nil end
    return w
  end
  RomText.plain = function(key, ...)
    local w = word(key)
    if w ~= nil then return w end
    return plain(key, ...)
  end
  return true
end

--- The player's picture on the other family's SIZE page: this game's own
-- (R/S/E's page looks for Brendan / May, FR/LG's for Red / Leaf).
function M.otherTrainer(style, session)
  local okC, Chrome = pcall(require, "src.ui.game3.pokedex_chrome")
  if not (okC and type(Chrome) == "table") then return false end
  if style == "rse" then
    local okK, Kit = pcall(require, "src.ui.game3.rse.scene_kit")
    if not (okK and type(Kit) == "table" and type(Kit.rgbaImage) == "function") or Kit._dexOtherTrainer then return false end
    Kit._dexOtherTrainer = true
    local rgbaImage = Kit.rgbaImage
    Kit.rgbaImage = function(path, ...)
      local img = rgbaImage(path, ...)
      if img == nil and tostring(path):find("trainers/front/nil%.rgba$") and type(Chrome.getTrainerPic) == "function" then
        local s = type(session) == "function" and session() or nil
        local g = s and (s.gender or s.playerGender)
        local ok, pic = pcall(Chrome.getTrainerPic, (g == "female" or g == 1) and "female" or "male")
        if ok and pic then return pic end
      end
      return img
    end
    return true
  end
  local okN, Constants = pcall(require, "src.core.game3.constants")
  local okP, Profile = pcall(require, "src.core.game3.profile")
  if not (okN and okP) then return false end
  local ok = pcall(function()
    local C = Constants.of(Profile.forSession(type(session) == "function" and session() or nil).id)
    local male, female = C:id("trainer_classes", "TRAINER_PIC_BRENDAN"), C:id("trainer_classes", "TRAINER_PIC_MAY")
    if male and female then
      Chrome.TRAINER_PIC_IDS = { male = male, female = female }
      if type(Chrome._images) == "table" then Chrome._images.trainer_red, Chrome._images.trainer_leaf = nil, nil end
    end
  end)
  return ok
end

-- (A mod's code runs in the game's sandbox: no debug library and no
-- package.loaded. Everything here goes through require and the screens' own
-- module tables and state.)
local LOADED = (type(package) == "table" and type(package.loaded) == "table") and package.loaded or {}
local function loadedModule(name)
  local t = LOADED[name]
  if type(t) == "table" then return t end
  return nil
end

--- R/S/E's list only ever draws its first 386 rows (the game's National dex
-- ends there): past that the rows and pictures are blank.
M.RSE_ROWS = 386

--- After a catch the game shows its own "registered" screen: show the other
-- family's instead (the one the mod's dex uses).
function M.catchScreens(style)
  local okF, Fr = pcall(require, M.SCREEN.frlg)
  local okR, Rse = pcall(require, M.SCREEN.rse)
  if not (okF and okR and type(Fr) == "table" and type(Rse) == "table") then return false end
  if type(Fr.showRegistration) ~= "function" or type(Rse.showCaughtMon) ~= "function" then return false end
  local function battle()
    local B = loadedModule("src.core.game3.battle.init") or loadedModule("src.core.game3.battle")
    if B then return B end
    -- (a catch has just happened: the battle is loaded)
    local ok, mod = pcall(require, "src.core.game3.battle")
    return ok and type(mod) == "table" and mod or nil
  end
  if style == "rse" and not Fr._dexCatchScreens then
    -- a FireRed / LeafGreen game, R/S/E's screen
    Fr._dexCatchScreens = true
    local reg = Fr.showRegistration
    Fr.showRegistration = function(species, opts)
      opts = type(opts) == "table" and opts or {}
      local B = battle()
      -- (in a battle the game hands the buttons to R/S/E's screen itself)
      local inBattle = type(B) == "table" and B._active and B._phase == "pokedex_reg"
      if inBattle then B._rseDex = true end
      -- (the caught Pokemon itself: Spinda's spots, Unown's letter, shiny)
      local mon = inBattle and type(B._st) == "table" and type(B._st.enemy) == "table" and B._st.enemy.mon or nil
      local shiny = false
      if type(mon) == "table" then
        local okP, P = pcall(require, "src.core.game3.pokemon")
        if okP and type(P) == "table" and type(P.isShiny) == "function" then
          local okS, sh = pcall(P.isShiny, mon)
          shiny = okS and sh == true
        end
      end
      mon = type(mon) == "table" and mon or {}
      local ok = pcall(Rse.showCaughtMon, species, {
        session = opts.session,
        personality = mon.personality, otId = mon.otId, otSecretId = mon.otSecretId, shiny = shiny,
        onDone = function()
          if inBattle then B._rseDex = nil end
          local done = opts.onDone or opts.onClose
          if done then done() end
        end,
      })
      if ok then return end
      if inBattle then B._rseDex = nil end
      return reg(species, opts)
    end
  elseif style == "frlg" and not Rse._dexCatchScreens then
    -- a Ruby / Sapphire / Emerald game, FireRed / LeafGreen's screen
    Rse._dexCatchScreens = true
    local caught = Rse.showCaughtMon
    Rse.showCaughtMon = function(species, opts)
      opts = type(opts) == "table" and opts or {}
      local ok = pcall(Fr.showRegistration, species, {
        session = opts.session,
        onDone = function()
          if not opts.onDone then return end
          -- what the battle goes back to: the Pokemon where that screen had it
          local P = require("src.core.game3.pokemon")
          local pid = opts.personality or 0
          local pic = P.frontPic(P.picSpecies(species, pid), nil, opts.shiny, pid)
          opts.onDone({ family = "frlg", sprite = { img = pic.image, x = 120, y = 64 }, species = species,
            personality = opts.personality, otId = opts.otId, otSecretId = opts.otSecretId, shiny = opts.shiny })
        end,
      })
      if ok then return end
      return caught(species, opts)
    end
  end
  return true
end

--- The lists, worked out with no game behind them (also used by the tests).
-- cfg = { national = {species...}, nationalName, nationalUnlock, nationalFlag,
--   dexes = { {key, name, list = {species...}, unlock, flag, prefixes, include, exclude} } }
-- env = { seen(species), caught(species), flag(n), visited(key), nationalGame() }
function M.core(cfg, env)
  local C = { dexes = {} }
  local function make(key, name, list, isNational)
    local d = { key = key, name = name, list = {}, number = {}, isNational = isNational }
    for _, sp in ipairs(list or {}) do
      sp = tonumber(sp)
      if sp and sp > 0 and not d.number[sp] then
        d.list[#d.list + 1] = sp
        d.number[sp] = #d.list
      end
    end
    return d
  end
  -- Rules (step 2): what counts as done, who is not needed, the trainer card
  -- star, the rating lines, the diploma text and the milestone rewards.
  local function rules(d, r)
    r = type(r) == "table" and r or {}
    d.basis = r.basis == "seen" and "seen" or "caught"
    d.skip = {}
    for _, sp in ipairs(r.skip or {}) do
      sp = tonumber(sp)
      if sp then d.skip[sp] = true end
    end
    d.star = r.star == true
    d.bandsBy = r.bandsBy == "percent" and "percent" or "count"
    d.bands = {}
    for _, band in ipairs(r.bands or {}) do
      if tonumber(band.at) and type(band.text) == "string" and band.text ~= "" then
        d.bands[#d.bands + 1] = { at = tonumber(band.at), text = band.text }
      end
    end
    table.sort(d.bands, function(x, y) return x.at < y.at end)
    d.completeText = type(r.completeText) == "string" and r.completeText ~= "" and r.completeText or nil
    d.diploma = type(r.diploma) == "string" and r.diploma ~= "" and r.diploma or nil
    d.milestones = {}
    for i, m in ipairs(r.milestones or {}) do
      if tonumber(m.at) then
        d.milestones[#d.milestones + 1] = { key = d.key .. ":" .. tostring(m.key or i), at = tonumber(m.at),
          unit = m.unit == "percent" and "percent" or "count", by = m.by == "seen" and "seen" or (m.by == "caught" and "caught" or d.basis),
          item = tonumber(m.item), qty = math.max(1, math.floor(tonumber(m.qty) or 1)), flag = tonumber(m.flag),
          text = type(m.text) == "string" and m.text ~= "" and m.text or nil }
      end
    end
  end
  for i, raw in ipairs(cfg.dexes or {}) do
    local d = make(raw.key or ("dex" .. i), raw.name or ("Dex " .. i), raw.list, false)
    d.unlock, d.flag = raw.unlock or "always", tonumber(raw.flag)
    d.prefixes, d.include, d.exclude = raw.prefixes or {}, raw.include or {}, raw.exclude or {}
    rules(d, raw.rules)
    d.lookRaw = raw.look
    d.pagesRaw = raw.pages
    C.dexes[#C.dexes + 1] = d
  end
  C.national = make("national", cfg.nationalName or "National", cfg.national, true)
  C.national.unlock, C.national.flag = cfg.nationalUnlock or "game", tonumber(cfg.nationalFlag)
  rules(C.national, cfg.nationalRules)
  C.national.lookRaw = cfg.nationalLook
  C.national.pagesRaw = cfg.nationalPages

  -- Entry pages (step 4): the default settings with each dex's own on top.
  local pagesBase = type(cfg.pages) == "table" and cfg.pages or {}
  function C.pagesOf(d)
    if d and d._pages then return d._pages end
    local own = d and type(d.pagesRaw) == "table" and d.pagesRaw or {}
    local function pick(field, key)
      local v
      if type(own[field]) == "table" then v = own[field][key] end
      if v == nil and type(pagesBase[field]) == "table" then v = pagesBase[field][key] end
      return v
    end
    local out = { on = {}, show = {}, words = {} }
    out.on.hint = pick("on", "hint") ~= false   -- (R/S/E: the "SELECT: MORE" hint)
    for _, page in ipairs(M.PAGES) do
      out.on[page.key] = pick("on", page.key) ~= false
      for _, item in ipairs(page.items) do
        local m = pick("show", item)
        if m ~= "off" and m ~= "seen" and m ~= "caught" then m = M.SHOW_DEFAULT[item] end
        out.show[item] = m
      end
    end
    for _, src in ipairs({ pagesBase, own }) do
      for k, v in pairs(type(src.words) == "table" and src.words or {}) do
        if type(v) == "string" and v ~= "" then out.words[k] = v end
      end
    end
    if d then d._pages = out end
    return out
  end
  -- form families: [first Pokemon's number] = { {index, name}, ... }
  C.forms = {}
  for parent, rows in pairs(type(cfg.forms) == "table" and cfg.forms or {}) do
    if tonumber(parent) and type(rows) == "table" then C.forms[tonumber(parent)] = rows end
  end
  function C.familyOf(species)
    species = tonumber(species)
    if not species then return nil end
    if C.forms[species] then return C.forms[species] end
    for _, rows in pairs(C.forms) do
      for _, row in ipairs(rows) do if tonumber(row.index) == species then return rows end end
    end
    return nil
  end

  -- Looks (step 3): the mod's default look, with each dex's own settings on
  -- top. Colours are {r, g, b} 0-255.
  local LOOK_KEYS = { "tint", "tintAmount", "swaps", "art", "words", "digits", "numbers", "listBall", "listTypes",
    "entrySize", "entryFootprint" }
  local base = type(cfg.look) == "table" and cfg.look or {}
  -- the colours and pictures: a look's own (before the National dex) or its
  -- `after` (once the player has it)
  local STAGE = { tint = true, tintAmount = true, swaps = true, art = true }
  --- Has the player the National dex? (the screens' colours change with it)
  C.staged = cfg.looksStaged == 1
  function C.afterNational()
    if C.forceStage then return C.forceStage == "after" end
    if #C.national.list > 0 then return C.unlocked(C.national) end
    return env.nationalGame() == true
  end
  function C.look(d, after)
    if after == nil then after = C.afterNational() end
    if d and d.isNational then after = true end
    local slot = after and 2 or 1
    if d and type(d._look) == "table" and d._look[slot] then return d._look[slot] end
    local own = d and type(d.lookRaw) == "table" and d.lookRaw or {}
    -- before: the look itself; after: its `after` (a dex's own with nothing
    -- there: "Every dex"'s after; `game`: the game's National colours)
    local ownS, baseS = own, base
    if after and not C.staged then
      -- (a mod saved before looks had two stages: the same look at both)
    elseif after then
      ownS = type(own.after) == "table" and own.after or nil
      baseS = (ownS and ownS.game) and {} or (type(base.after) == "table" and base.after or {})
      ownS = ownS or {}
    end
    local out = {}
    for _, k in ipairs(LOOK_KEYS) do
      local o, b = own, base
      if STAGE[k] then o, b = ownS, baseS end
      local v = o[k]
      if v == nil or (type(v) == "table" and next(v) == nil and k ~= "words" and k ~= "art") then v = b[k] end
      out[k] = v
    end
    -- art and words merge piece by piece
    out.art, out.words = {}, {}
    for _, src in ipairs({ baseS, ownS }) do
      for k, v in pairs(type(src.art) == "table" and src.art or {}) do out.art[k] = v end
    end
    for _, src in ipairs({ base, own }) do
      for k, v in pairs(type(src.words) == "table" and src.words or {}) do out.words[k] = v end
    end
    -- after, with a dex's own colours underneath (copied from a regional dex)
    out.after = after
    if after then
      if ownS.regional ~= nil or ownS.game then out.regional = ownS.regional == true
      else out.regional = baseS.regional == true end
    end
    out.digits = tonumber(out.digits) == 4 and 4 or 3
    out.tintAmount = math.max(0, math.min(100, tonumber(out.tintAmount) or 0))
    if type(out.tint) ~= "table" then out.tintAmount = 0 end
    out.swaps = type(out.swaps) == "table" and out.swaps or {}
    out.recolours = out.tintAmount > 0 or #out.swaps > 0
    if d then
      if type(d._look) ~= "table" then d._look = {} end
      d._look[slot] = out
    end
    return out
  end
  --- The editor's preview: show the screens before or after the National dex
  -- whatever the save says (nil: as the save says).
  function C.setStage(stage)
    C.forceStage = (stage == "before" or stage == "after") and stage or nil
    for _, d in ipairs(C.dexes) do d._look = nil end
    C.national._look = nil
  end

  --- New looks and entry pages without starting over (the editor's preview:
  -- the dexes and their lists stay as they are).
  function C.retune(new)
    if type(new) ~= "table" then return end
    C.staged = new.looksStaged == 1
    base = type(new.look) == "table" and new.look or {}
    pagesBase = type(new.pages) == "table" and new.pages or {}
    local raws = {}
    for _, raw in ipairs(type(new.dexes) == "table" and new.dexes or {}) do
      if type(raw) == "table" and raw.key then raws[raw.key] = raw end
    end
    for _, d in ipairs(C.dexes) do
      local raw = raws[d.key] or {}
      d.lookRaw, d.pagesRaw, d._look, d._pages = raw.look, raw.pages, nil, nil
    end
    C.national.lookRaw, C.national.pagesRaw = new.nationalLook, new.nationalPages
    C.national._look, C.national._pages = nil, nil
    C.forms = {}
    for parent, rows in pairs(type(new.forms) == "table" and new.forms or {}) do
      if tonumber(parent) and type(rows) == "table" then C.forms[tonumber(parent)] = rows end
    end
  end

  --- A colour (0-255 each) through a look's swaps and tint.
  function C.recolour(look, r, g, b)
    for _, sw in ipairs(look.swaps or {}) do
      local f, t = sw.from, sw.to
      if type(f) == "table" and type(t) == "table" and math.abs(r - f[1]) <= 4 and math.abs(g - f[2]) <= 4 and math.abs(b - f[3]) <= 4 then
        r, g, b = t[1], t[2], t[3]
        break
      end
    end
    local a = (look.tintAmount or 0) / 100
    if a > 0 and type(look.tint) == "table" then
      local l = (0.299 * r + 0.587 * g + 0.114 * b) / 255
      local function mix(c, t)
        local z = math.max(0, math.min(255, t * l * 2))
        return math.floor(c + (z - c) * a + 0.5)
      end
      r, g, b = mix(r, look.tint[1]), mix(g, look.tint[2]), mix(b, look.tint[3])
    end
    return r, g, b
  end

  function C.formatNumber(look, n)
    return string.format(look.digits == 4 and "%04d" or "%03d", tonumber(n) or 0)
  end
  C.rateDex = cfg.rateDex or "here"
  C.rateGame = cfg.rateGame ~= false
  C.countsNational = cfg.countsNational ~= false

  --- The dex whose region a map is in: an explicit add, else the longest prefix.
  function C.ownerOf(mapId)
    if type(mapId) ~= "string" then return nil end
    for _, d in ipairs(C.dexes) do
      if has(d.include, mapId) then return d end
    end
    local best, bestLen
    for _, d in ipairs(C.dexes) do
      if not has(d.exclude, mapId) then
        for _, p in ipairs(d.prefixes) do
          if #p > 0 and mapId:sub(1, #p) == p and (not bestLen or #p > bestLen) then best, bestLen = d, #p end
        end
      end
    end
    return best
  end

  function C.unlocked(d)
    if d.isNational then
      if #d.list == 0 then return false end
      if C.forceStage then return C.forceStage == "after" end
      if d.unlock == "always" then return true end
      if d.unlock == "flag" then return d.flag ~= nil and env.flag(d.flag) == true end
      return env.nationalGame() == true
    end
    if #d.list == 0 then return false end
    if d.unlock == "flag" then return d.flag ~= nil and env.flag(d.flag) == true end
    if d.unlock == "visit" then return env.visited(d.key) == true end
    return true
  end

  --- Regional dexes in the mod's order, then the National one.
  function C.available()
    local out = {}
    for _, d in ipairs(C.dexes) do
      if C.unlocked(d) then out[#out + 1] = d end
    end
    if C.unlocked(C.national) then out[#out + 1] = C.national end
    return out
  end

  function C.find(key)
    if key == "national" then return C.national end
    for _, d in ipairs(C.dexes) do if d.key == key then return d end end
    return nil
  end

  --- The dex to open on: the region the player stands in, else the last one
  -- they looked at, else the first one they have.
  function C.home(mapId, lastKey)
    local avail = C.available()
    if #avail == 0 then return nil, avail end
    local own = C.ownerOf(mapId)
    for _, d in ipairs(avail) do if d == own then return d, avail end end
    for _, d in ipairs(avail) do if d.key == lastKey then return d, avail end end
    return avail[1], avail
  end

  function C.step(avail, cur, delta)
    if #avail == 0 then return cur end
    local at = 1
    for i, d in ipairs(avail) do if d == cur then at = i end end
    return avail[((at - 1 + delta) % #avail) + 1]
  end

  --- The list as the game shows it: up to the last Pokemon seen.
  function C.shown(d)
    local last = 0
    for i, sp in ipairs(d.list) do
      if env.seen(sp) then last = i end
    end
    local out = {}
    for i = 1, last do out[i] = d.list[i] end
    return out
  end

  function C.counts(d)
    local seen, own = 0, 0
    for _, sp in ipairs(d.list) do
      if env.seen(sp) then seen = seen + 1 end
      if env.caught(sp) then own = own + 1 end
    end
    return seen, own, #d.list
  end

  --- The number to print for a Pokemon: its number in `d`, else its National
  -- number, else nothing (the caller keeps the game's).
  function C.numberFor(d, species)
    species = tonumber(species)
    if not species then return nil end
    return (d and d.number[species]) or C.national.number[species]
  end

  --- How far along a dex is: how many have `by` (the dex's own rule when
  -- left out), how many are needed, and whether every needed one has it.
  function C.progress(d, by)
    by = by or d.basis or "caught"
    local has = by == "seen" and env.seen or env.caught
    local count, need, needHave = 0, 0, 0
    for _, sp in ipairs(d.list) do
      local h = has(sp) == true
      if h then count = count + 1 end
      if not (d.skip and d.skip[sp]) then
        need = need + 1
        if h then needHave = needHave + 1 end
      end
    end
    return count, need, need > 0 and needHave >= need
  end

  --- The dex the professor (and the Rate action) rates.
  function C.rated(mapId, lastKey)
    if C.rateDex == "national" then return C.national end
    if C.rateDex ~= "here" then
      local d = C.find(C.rateDex)
      if d then return d end
    end
    local own = C.ownerOf(mapId)
    if own and C.unlocked(own) then return own end
    local regional
    for _, d in ipairs(C.dexes) do
      if C.unlocked(d) then
        if d.key == lastKey then return d end
        regional = regional or d
      end
    end
    return regional or own or C.dexes[1] or C.national
  end

  --- The words a dex is rated with: the mod's own line for how far along it is
  -- (text), or a number on the game's own scale for its own lines (`scale`
  -- is the size of the game's dex: 151 FireRed / LeafGreen, 202 Hoenn).
  function C.rating(d, scale)
    local count, need, done = C.progress(d)
    local out = { count = count, need = need, complete = done }
    if done and d.completeText then out.text = d.completeText return out end
    if #d.bands > 0 then
      local value = count
      if d.bandsBy == "percent" then value = need > 0 and math.floor(count * 100 / need) or 0 end
      local pick = d.bands[1]
      for _, band in ipairs(d.bands) do
        if value >= band.at then pick = band end
      end
      out.text = pick.text
      return out
    end
    scale = scale or 151
    if done then out.scaled = scale
    else out.scaled = math.min(scale - 3, need > 0 and math.floor(count * (scale - 1) / need) or 0) end
    return out
  end

  --- Has the player reached milestone `m` of dex `d`?
  function C.reached(d, m)
    local count, need = C.progress(d, m.by)
    local at = m.at
    if m.unit == "percent" then at = math.ceil(m.at * need / 100) end
    return need > 0 and count >= math.max(1, at)
  end

  --- Milestones reached and not given yet (`given` = the save's list).
  function C.due(d, given)
    local out = {}
    for _, m in ipairs(d.milestones) do
      if m.item and not given[m.key] and C.reached(d, m) then out[#out + 1] = m end
    end
    return out
  end

  --- {DEX} {SEEN} {CAUGHT} {TOTAL} {LEFT} in a line of the mod's text.
  function C.fill(text, d)
    local caught, need = C.progress(d, "caught")
    local seen = C.progress(d, "seen")
    local count = C.progress(d)
    local values = { DEX = (tostring(d.name or "")):upper(), SEEN = tostring(seen), CAUGHT = tostring(caught),
      TOTAL = tostring(need), LEFT = tostring(math.max(0, need - count)) }
    return (tostring(text or ""):gsub("{(%u+)}", function(name) return values[name] end))
  end

  function C.listed(species)
    species = tonumber(species)
    if not species then return false end
    if C.national.number[species] then return true end
    for _, d in ipairs(C.dexes) do if d.number[species] then return true end end
    return false
  end

  return C
end

function M.install(mod, cfg)
  if type(cfg) ~= "table" then return end
  local okD, Dex = pcall(require, "src.core.game3.dex")
  local okP, Pokemon = pcall(require, "src.core.game3.pokemon")
  local okX, PokedexData = pcall(require, "src.core.game3.pokedex_data")
  if not (okD and okP and type(Dex) == "table" and type(Pokemon) == "table") then return end
  if not (okX and type(PokedexData) == "table") then PokedexData = nil end

  local St = { mapId = nil, cur = nil, avail = {}, drawing = false, gateOpen = false }
  local baseNational = PokedexData and PokedexData.isNationalUnlocked or nil

  local function session()
    local okF, Field = pcall(require, "src.core.game3.field")
    if okF and type(Field) == "table" and type(Field.getSession) == "function" then
      local okS, s = pcall(Field.getSession)
      if okS and type(s) == "table" then return s end
    end
    local Runtime = loadedModule("src.core.game3.runtime")
    if type(Runtime) == "table" and type(Runtime.getSession) == "function" then
      local okS, s = pcall(Runtime.getSession)
      if okS and type(s) == "table" then return s end
    end
    return nil
  end
  local function saved()
    local s = session()
    if not s then return {} end
    s.modData = s.modData or {}
    local d = s.modData[mod.id] or {}
    s.modData[mod.id] = d
    d.pokedex = d.pokedex or {}
    d.pokedex.visited = d.pokedex.visited or {}
    d.pokedex.given = d.pokedex.given or {}
    d.pokedex.flagged = d.pokedex.flagged or {}
    return d.pokedex
  end
  local function dexSave()
    local s = session()
    return (St.dexSave) or (s and s.dex) or nil
  end
  local function flagSet(id)
    local okF, Flags = pcall(require, "src.core.game3.scripting.flags")
    if not (okF and type(Flags) == "table" and type(Flags.getFlag) == "function") then return false end
    local s = session()
    local Space = loadedModule("src.core.game3.scripting.space")
    local store = (s and s.store) or (type(Space) == "table" and Space.store) or s
    if not store then return false end
    local ok, on = pcall(Flags.getFlag, store, nil, id)
    return ok and on == true
  end
  local function flagStore()
    local s = session()
    local Space = loadedModule("src.core.game3.scripting.space")
    return (s and s.store) or (type(Space) == "table" and Space.store) or s
  end
  local function setFlag(id)
    local okF, Flags = pcall(require, "src.core.game3.scripting.flags")
    local store = flagStore()
    if okF and type(Flags) == "table" and type(Flags.setFlag) == "function" and store then
      pcall(Flags.setFlag, store, nil, id, true)
    end
  end
  local function currentMap()
    if St.mapId then return St.mapId end
    local Map = loadedModule("src.core.game3.map")
    return type(Map) == "table" and Map.current or nil
  end

  local core = M.core(cfg, {
    seen = function(sp)
      local d = dexSave()
      return d ~= nil and Dex.isSeen(d, sp) == true
    end,
    caught = function(sp)
      local d = dexSave()
      return d ~= nil and Dex.isCaught(d, sp) == true
    end,
    flag = flagSet,
    visited = function(key) return saved().visited[key] == true end,
    nationalGame = function()
      if not baseNational then return false end
      local ok, on = pcall(baseNational, session(), dexSave())
      return ok and on == true
    end,
  })
  if #core.dexes == 0 and #core.national.list == 0 then return end
  M.active = core

  local function pick()
    local sv = saved()
    St.cur, St.avail = core.home(currentMap(), sv.last)
    return St.cur
  end
  local function choose(d)
    St.cur = d
    if d then saved().last = d.key end
  end
  local function upper(text)
    return (tostring(text or ""):upper())
  end
  local function se(name)
    pcall(function()
      local Audio = require("src.core.game3.audio")
      local SE = require("src.core.game3.se_ids")
      if SE and SE[name] and Audio and Audio.playSe then Audio.playSe(SE[name]) end
    end)
  end

  mod.events:on("map.entered", function(e)
    local mapId = e and e.mapId
    if type(mapId) ~= "string" then return end
    St.mapId = mapId
    local d = core.ownerOf(mapId)
    if d then saved().visited[d.key] = true end
    pcall(checkFlags)
  end)

  -- A Pokemon on any of the mod's lists is recorded when met or caught, with
  -- or without the National Pokedex (FireRed / LeafGreen hold back everything
  -- past Kanto's 151 until then).
  -- A milestone's flag is set as soon as it is reached (for the mod's own
  -- events); its item waits for the "Hand out Pokedex rewards" action.
  local function checkFlags()
    if not session() then return end
    local flagged = saved().flagged
    local all = { core.national }
    for _, d in ipairs(core.dexes) do all[#all + 1] = d end
    for _, d in ipairs(all) do
      for _, m in ipairs(d.milestones or {}) do
        if m.flag and not flagged[m.key] and core.reached(d, m) then
          setFlag(m.flag)
          flagged[m.key] = true
        end
      end
    end
  end
  M.checkFlags = checkFlags

  for _, name in ipairs({ "registerEncounter", "registerCapture" }) do
    local base = Dex[name]
    if type(base) == "function" then
      Dex[name] = function(dex, species, ...)
        local res
        if core.listed(species) then
          St.gateOpen = true
          res = { pcall(base, dex, species, ...) }
          St.gateOpen = false
        else
          res = { pcall(base, dex, species, ...) }
        end
        if not res[1] then error(res[2], 0) end
        pcall(checkFlags)
        return res[2]
      end
    end
  end
  if PokedexData and baseNational then
    PokedexData.isNationalUnlocked = function(sess, dex)
      -- (the screen's colours, after the National dex, kept as the dex's own)
      if St.paintRegional then return false end
      if St.gateOpen then return true end
      if core.forceStage then return core.forceStage == "after" end
      -- the mod's own rule for the National list, when it has one
      if #core.national.list > 0 then return core.unlocked(core.national) end
      return baseNational(sess, dex)
    end
  end

  -- ---- Looks: helpers shared by both screens ------------------------------
  local function look() return core.look(St.cur) end
  local artCache = {}
  local function artImage(path)
    if type(path) ~= "string" or not path:match("^assets/") then return nil end
    if artCache[path] == nil then
      local ok, img = pcall(function() return mod.assets:image(path) end)
      if ok and img then
        if img.setFilter then img:setFilter("nearest", "nearest") end
        artCache[path] = img
      else
        artCache[path] = false
      end
    end
    return artCache[path] or nil
  end
  local SHADER = [[
extern vec3 swapFrom[8];
extern vec3 swapTo[8];
extern float swapCount;
extern vec3 tint;
extern float tintAmount;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec4 c = Texel(tex, tc) * color;
  vec3 rgb = c.rgb;
  bool done = false;
  for (int i = 0; i < 8; i++) {
    if (!done && float(i) < swapCount && all(lessThanEqual(abs(rgb - swapFrom[i]), vec3(4.5 / 255.0)))) {
      rgb = swapTo[i];
      done = true;
    }
  }
  float l = dot(rgb, vec3(0.299, 0.587, 0.114));
  vec3 z = clamp(tint * l * 2.0, 0.0, 1.0);
  rgb = mix(rgb, z, tintAmount);
  return vec4(rgb, c.a);
}
]]
  local shader, shaderFor
  -- The recolouring shader set up for a look (nil when it has none).
  local function recolourShader(lk)
    if not (lk and lk.recolours and love and love.graphics and love.graphics.newShader) then return nil end
    if shader == false then return nil end
    if not shader then
      local ok, sh = pcall(love.graphics.newShader, SHADER)
      if not (ok and sh) then shader = false return nil end
      shader = sh
    end
    if shaderFor ~= lk then
      shaderFor = lk
      local from, to = {}, {}
      for i = 1, 8 do
        local sw = lk.swaps[i]
        local f = sw and type(sw.from) == "table" and sw.from or { 0, 0, 0 }
        local t = sw and type(sw.to) == "table" and sw.to or { 0, 0, 0 }
        from[i] = { f[1] / 255, f[2] / 255, f[3] / 255 }
        to[i] = { t[1] / 255, t[2] / 255, t[3] / 255 }
      end
      local tint = type(lk.tint) == "table" and lk.tint or { 255, 255, 255 }
      pcall(shader.send, shader, "swapFrom", (table.unpack or unpack)(from))
      pcall(shader.send, shader, "swapTo", (table.unpack or unpack)(to))
      pcall(shader.send, shader, "swapCount", math.min(8, #lk.swaps))
      pcall(shader.send, shader, "tint", { tint[1] / 255, tint[2] / 255, tint[3] / 255 })
      pcall(shader.send, shader, "tintAmount", (lk.tintAmount or 0) / 100)
    end
    return shader
  end
  -- Run `fn` with a look's recolouring on.
  local function recoloured(lk, fn, ...)
    local sh = recolourShader(lk)
    if not sh then return fn(...) end
    local prev = love.graphics.getShader and love.graphics.getShader()
    love.graphics.setShader(sh)
    local res = { pcall(fn, ...) }
    love.graphics.setShader(prev)
    if not res[1] then error(res[2], 0) end
    return (table.unpack or unpack)(res, 2)
  end
  M.recolourShaderSource = SHADER

  -- ---- FireRed / LeafGreen screen -----------------------------------------
  -- ---- Entry pages (step 4): the game's data behind them ------------------
  local function okReq(name)
    local ok, m = pcall(require, name)
    if ok and type(m) == "table" then return m end
    return nil
  end
  local reverseEvos
  local whereCache
  local function whereSource()
    if type(mod.preview) == "table" and type(mod.preview.where) == "function" then return mod.preview.where() end
    local E = okReq("src.core.game3.encounters")
    if not E then return nil end
    if type(E.ensureLoaded) == "function" then pcall(E.ensureLoaded) end
    local dn = type(E._dayNightLists) == "table" and E._dayNightLists or nil
    local function speciesNum(id)
      if dn and type(dn.speciesNum) == "function" then
        local ok, n = pcall(dn.speciesNum, id)
        if ok and tonumber(n) then return tonumber(n) end
      end
      if type(id) == "string" and type(Pokemon.speciesFromName) == "function" then
        local ok, n = pcall(Pokemon.speciesFromName, id)
        if ok and tonumber(n) then return tonumber(n) end
      end
      return tonumber(id)
    end
    return { tables = E._tables or {}, lists = dn, speciesNum = speciesNum, original = dn and dn.original or nil }
  end
  local pageData = {
    name = function(sp) return Pokemon.name(sp) end,
    types = function(sp) return Pokemon.types(sp) end,
    typeName = function(id)
      local RomText = okReq("src.core.game3.rom_text")
      local ok, v = pcall(RomText.at, "gTypeNames", id)
      if ok and type(v) == "string" and v ~= "" then return v end
      return "TYPE " .. tostring(id)
    end,
    stats = function(sp) return Pokemon.stats(sp) end,
    abilities = function(sp) return Pokemon.abilities(sp) end,
    abilityName = function(id) return Pokemon.abilityName(id) end,
    learnset = function(sp) return Pokemon.learnset(sp) end,
    moveName = function(id) return Pokemon.moveName(id) end,
    tmMoves = function(sp)
      local out = {}
      if type(Pokemon.canLearnTmIndex) ~= "function" or type(Pokemon.moveFromTmItem) ~= "function" then return out end
      for i = 0, 57 do
        if Pokemon.canLearnTmIndex(sp, i) then
          local mv = Pokemon.moveFromTmItem(289 + i)
          if mv then
            out[#out + 1] = { label = i < 50 and string.format("TM%02d", i + 1) or string.format("HM%02d", i - 49), move = mv }
          end
        end
      end
      return out
    end,
    tutorMoves = function(sp)
      local out = {}
      local ML = okReq("src.core.game3.move_learn")
      if not (ML and type(ML.canLearnTutorMove) == "function" and type(ML.tutorMove) == "function") then return out end
      local count = type(ML.tutorMoveCount) == "function" and ML.tutorMoveCount() or 15
      local seenMove = {}
      for i = 0, count + 2 do
        local ok, can = pcall(ML.canLearnTutorMove, sp, i)
        if ok and can then
          local mv = ML.tutorMove(i)
          if mv and not seenMove[mv] then seenMove[mv] = true; out[#out + 1] = mv end
        end
      end
      return out
    end,
    eggMoves = function(sp) return type(Pokemon.eggMoves) == "function" and Pokemon.eggMoves(sp) or {} end,
    evolutions = function(sp) return Pokemon.evolutions(sp) end,
    evolvesFrom = function(sp)
      if not reverseEvos then
        reverseEvos = {}
        local tried = {}
        local function scan(from)
          from = tonumber(from)
          if not from or tried[from] then return end
          tried[from] = true
          local ok, list = pcall(Pokemon.evolutions, from)
          for _, e in ipairs(ok and type(list) == "table" and list or {}) do
            local to = tonumber(e.target)
            if to and to > 0 then
              reverseEvos[to] = reverseEvos[to] or {}
              table.insert(reverseEvos[to], { from = from, method = e.method, param = e.param })
            end
          end
        end
        for i = 1, 411 do scan(i) end
        for _, sp2 in ipairs(core.national.list) do scan(sp2) end
        for _, d in ipairs(core.dexes) do for _, sp2 in ipairs(d.list) do scan(sp2) end end
      end
      return reverseEvos[tonumber(sp)] or {}
    end,
    itemName = function(id)
      local Items = okReq("src.core.game3.items")
      local ok, name = pcall(Items.displayName, id)
      if ok and name and name ~= "" then return tostring(name) end
      return "ITEM " .. tostring(id)
    end,
    forms = function(sp) return core.familyOf(sp) end,
    where = function(sp)
      if not whereCache then
        local src = whereSource()
        local ok, idx = pcall(M.whereIndex, src or {})
        whereCache = ok and idx or {}
      end
      return whereCache[tonumber(sp)] or {}
    end,
  }
  -- (the editor's preview reads the project's own Pokemon, which the game
  -- gets from the mod's content)
  if type(mod.preview) == "table" and type(mod.preview.pageData) == "function" then
    pcall(mod.preview.pageData, pageData)
  end
  M.pageData = pageData
  -- The pages for a Pokemon on dex `d` (worked out again when what is known
  -- of it changes)
  local pagesCache = setmetatable({}, { __mode = "k" })
  local function entryPages(d, sp)
    sp = tonumber(sp)
    local dex = dexSave()
    if not (d and sp and dex) then return {} end
    local seen, caught = Dex.isSeen(dex, sp) == true, Dex.isCaught(dex, sp) == true
    local key = d.key .. ":" .. sp .. ":" .. tostring(seen) .. tostring(caught)
    pagesCache[dex] = pagesCache[dex] or {}
    local hit = pagesCache[dex][key]
    if hit then return hit end
    local state = { seen = seen, caught = caught,
      seenSp = function(x) return Dex.isSeen(dex, x) == true end,
      caughtSp = function(x) return Dex.isCaught(dex, x) == true end }
    local ok, pages = pcall(M.buildPages, sp, core.pagesOf(d), pageData, state)
    hit = ok and pages or {}
    pagesCache[dex][key] = hit
    return hit
  end
  M.entryPages = entryPages
  local function forgetPages()
    for k in pairs(pagesCache) do pagesCache[k] = nil end
    whereCache = nil
  end
  local PAGE_INK = { fg = { 0, 0, 0, 1 }, shadow = { 230 / 255, 222 / 255, 197 / 255, 1 } }
  -- one page's lines, from the top left corner of its text
  local function drawPageLines(FrlgFont, pg, x0, y0)
    for i, line in ipairs(pg.lines) do
      for _, cell in ipairs(line) do
        if cell.text and cell.text ~= "" then
          pcall(FrlgFont.draw, cell.text, x0 + (cell.x or 0), y0 + (i - 1) * 12, { small = true, colors = PAGE_INK })
        end
      end
    end
  end

  -- Kanto's own area map (FireRed / LeafGreen): a marker for each place a
  -- Pokemon is found
  local areaOfMap = {}
  local function areaKeyFor(group, num)
    local key = tostring(group) .. ":" .. tostring(num)
    if areaOfMap[key] ~= nil then return areaOfMap[key] or nil end
    local found = false
    pcall(function()
      if not PokedexData then return end
      PokedexData.init()
      local data = PokedexData._areaData or {}
      local markers, mapsecToArea = data.markers or {}, data.mapsecToArea or {}
      local family = require("src.import.gba.family").active()
      local groups = family:groups()
      local gTable = groups and groups.groups and (groups.groups[group] or groups.groups[group + 1])
      local pretName = gTable and gTable.maps and (gTable.maps[num + 1] or gTable.maps[num])
      local secId
      local okM, Sections = pcall(require, "src.import.gba.map_sections_extract")
      if family.aliases and okM and type(Sections) == "table" and Sections.getInfo then
        local info = Sections.getInfo(nil, pretName)
        secId = info and info.id
      end
      local area = secId and mapsecToArea[secId]
      if not area and pretName then
        local norm = "DEX_AREA_" .. tostring(pretName):gsub("^FR_", ""):gsub("^SEVII_", ""):gsub("([a-z])([A-Z])", "%1_%2"):upper()
        if markers[norm] then area = norm end
      end
      if area and markers[area] then found = area end
    end)
    areaOfMap[key] = found
    return found or nil
  end
  local function kantoMarkers(sp, entries)
    local out, seenArea = {}, {}
    for _, e in ipairs(entries or {}) do
      local area = e.group and e.num and areaKeyFor(e.group, e.num)
      if area and not seenArea[area] and PokedexData and PokedexData.getAreaMapKey(area) == "kanto" then
        seenArea[area] = true
        local m = PokedexData.getAreaMarker(area)
        if m then out[#out + 1] = m end
      end
    end
    return out
  end

  -- Hoenn's own area map (Ruby / Sapphire / Emerald): the picture the game's
  -- AREA page shows for a Pokemon, to go in FireRed / LeafGreen's map box
  local function hoennArea(sp)
    sp = tonumber(sp)
    if not sp then return nil end
    St.hoennArea = St.hoennArea or {}
    if St.hoennArea[sp] ~= nil then return St.hoennArea[sp] or nil end
    local made = false
    pcall(function()
      local Rse = require("src.ui.game3.rse.pokedex")
      local Area = require("src.ui.game3.rse.pokedex_area")
      local Gfx = require("src.ui.game3.rse.pokedex_gfx")
      local Kit = require("src.ui.game3.rse.scene_kit")
      local Mapsec = require("src.ui.game3.rse.mapsec")
      local RegionMap = require("src.ui.game3.rse.region_map")
      local man = Gfx.manifest()
      local rs = man.assetLayout == "rs"
      local found = Area.findMapsWithMon(sp, Rse.areaContext({ session = session() }))
      local pal = {}
      for i = 0, 255 do pal[i] = 0 end
      Gfx.loadPalette(pal, "areaMap", 112)
      local map = rs and Kit.image(man.areaMap.png) or Gfx.renderMap8(Gfx.map("area_map"), "area_map", pal)
      local tiles = Area.buildGlowTilemap(found.overworld, RegionMap.mapSecAt, man.area.glowMapping)
      local glowPal = {}
      for i = 0, 255 do glowPal[i] = 0 end
      if rs then
        for i = 0, tiles.n - 1 do tiles[i] = tiles[i] % 4096 end
      end
      Gfx.loadPalette(glowPal, "areaGlow", rs and 0 or Area.GLOW_PALETTE * 16)
      local glow = Gfx.renderMap(tiles, "area_glow", glowPal, { rows = Area.SCREEN_HEIGHT })
      local marks = Area.markerPositions(found.special, Mapsec.entry)
      local canvas = love.graphics.newCanvas(240, 160)
      canvas:setFilter("linear", "linear")
      love.graphics.push("all")
      love.graphics.setCanvas(canvas)
      love.graphics.origin()
      love.graphics.setScissor()
      love.graphics.setShader()
      love.graphics.clear(0, 0, 0, 1)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(map, 0, rs and 0 or 8)
      if glow and #found.overworld > 0 then
        love.graphics.setBlendMode("add")
        love.graphics.setColor(0.75, 0.75, 0.75, 1)
        love.graphics.draw(glow, 0, 8)
        love.graphics.setBlendMode("alpha")
        love.graphics.setColor(1, 1, 1, 1)
      end
      if #marks > 0 then
        local img = Gfx.sprite("area_marker", 0, 16, 16, man.palettes.areaMarker)
        for _, m in ipairs(marks) do love.graphics.draw(img, m.x - 8, m.y - 8) end
      end
      love.graphics.pop()
      made = { canvas = canvas, places = #found.overworld + #marks }
    end)
    St.hoennArea[sp] = made
    return made or nil
  end
  -- ... drawn in the 96 x 72 box at x, y. nil when the game has no Hoenn map.
  local function drawHoennBox(sp, x, y)
    local a = hoennArea(sp)
    if not a then return nil end
    love.graphics.push("all")
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill", x, y, 96, 72)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(a.canvas, x, y + 4, 0, 0.4, 0.4)
    love.graphics.pop()
    return a
  end

  local function installFrlg()
    local okU, Pokedex = pcall(require, "src.ui.game3.pokedex")
    local okF, FrlgFont = pcall(require, "src.ui.game3.frlg_font")
    local okC, Chrome = pcall(require, "src.ui.game3.pokedex_chrome")
    local okR, RomText = pcall(require, "src.core.game3.rom_text")
    if not (okU and okF and PokedexData and type(Pokedex) == "table" and type(FrlgFont) == "table"
        and type(Pokedex.show) == "function" and type(Pokedex.handleInput) == "function"
        and type(Pokedex.draw) == "function" and type(PokedexData.getOrderList) == "function") then return false end

    local function numerical()
      return Pokedex.currentOrder == "numerical_kanto" or Pokedex.currentOrder == "numerical_national"
    end
    local function orderOf(d) return d.isNational and "numerical_national" or "numerical_kanto" end
    local function regionalHome()
      -- the dex the "regional" figures are for when the National one is open
      if St.cur and not St.cur.isNational then return St.cur end
      for _, d in ipairs(St.avail) do if not d.isNational then return d end end
      return St.cur
    end
    local function setCurrent(d)
      choose(d)
      Pokedex.currentOrder = orderOf(d)
      Pokedex.mode = d.isNational and "national" or "kanto"
    end
    -- the dex whose entry pages are open
    local function pageDex()
      if Pokedex.currentOrder == "numerical_national" then return core.national end
      return regionalHome() or St.cur or core.national
    end

    local function rebuildModes()
      local rows = Pokedex.MODES
      if type(rows) ~= "table" then return end
      local out, placed = {}, false
      for _, row in ipairs(rows) do
        if row.id == "numerical_kanto" or row.id == "numerical_national" then
          if not placed then
            placed = true
            for _, d in ipairs(St.avail) do
              out[#out + 1] = { id = orderOf(d), type = "order", icon = "numerical", unlocked = true,
                label = "NUMERICAL: " .. upper(d.name), _dex = d }
            end
          end
        else
          out[#out + 1] = row
        end
      end
      Pokedex.MODES = out
    end

    local show = Pokedex.show
    Pokedex.show = function(dex, opts)
      St.screen = "frlg"
      St.hoennArea = nil
      St.dexSave = dex or (type(opts) == "table" and opts.session and opts.session.dex) or nil
      pick()
      local res = show(dex, opts)
      St.dexSave = Pokedex._dex or St.dexSave
      if St.cur then
        rebuildModes()
        if Pokedex.screen == "ordered_list" then
          local want = St.cur
          if Pokedex.currentOrder == "numerical_national" and core.unlocked(core.national) then want = core.national end
          if Pokedex.currentOrder == "numerical_kanto" then want = regionalHome() or want end
          setCurrent(want)
        end
        -- open with the cursor on the dex of the region the player is in
        for i, row in ipairs(Pokedex.MODES) do
          if row._dex == St.cur and Pokedex.screen == "mode_select" then
            Pokedex.modeCursor = i
            break
          end
        end
      end
      return res
    end
    if type(Pokedex.showRegistration) == "function" then
      local reg = Pokedex.showRegistration
      Pokedex.showRegistration = function(species, opts)
        St.screen = "frlg"
        St.hoennArea = nil
        St.dexSave = type(opts) == "table" and opts.session and opts.session.dex or nil
        pick()
        return reg(species, opts)
      end
    end
    if type(Pokedex.close) == "function" then
      local close = Pokedex.close
      Pokedex.close = function(...)
        St.screen, St.dexSave = nil, nil
        return close(...)
      end
    end

    local getOrderList = PokedexData.getOrderList
    PokedexData.getOrderList = function(orderKey, dex)
      if St.screen == "frlg" and St.cur and (orderKey == "numerical_kanto" or orderKey == "numerical_national") then
        local d = St.cur
        if orderKey == "numerical_national" then d = core.national
        elseif d.isNational then d = regionalHome() or d end
        if not dex then
          local all = {}
          for i, sp in ipairs(d.list) do all[i] = sp end
          return all
        end
        return core.shown(d)
      end
      return getOrderList(orderKey, dex)
    end

    local LIST_VISIBLE = 9
    local function clampList()
      local total = #core.shown(St.cur)
      Pokedex.listCursor = math.max(1, math.min(math.max(total, 1), Pokedex.listCursor or 1))
      Pokedex.cursor = Pokedex.listCursor
      if Pokedex.listCursor <= (Pokedex.listScroll or 0) then Pokedex.listScroll = Pokedex.listCursor - 1 end
      if Pokedex.listCursor > (Pokedex.listScroll or 0) + LIST_VISIBLE then
        Pokedex.listScroll = Pokedex.listCursor - LIST_VISIBLE
      end
      Pokedex.listScroll = math.max(0, Pokedex.listScroll or 0)
    end

    local handleInput = Pokedex.handleInput
    Pokedex.handleInput = function(input)
      if not (input and St.screen == "frlg" and St.cur) then return handleInput(input) end
      if Pokedex.screen == "mode_select" then
        local row = Pokedex.MODES and Pokedex.MODES[Pokedex.modeCursor]
        handleInput(input)
        if Pokedex.screen == "ordered_list" and row and row._dex then setCurrent(row._dex) end
        return
      end
      if Pokedex.screen == "ordered_list" and numerical() then
        local l, r = input:wasPressed("l"), input:wasPressed("r")
        if (l or r) and #St.avail > 1 then
          setCurrent(core.step(St.avail, St.cur, l and -1 or 1))
          Pokedex.listCursor, Pokedex.listScroll = 1, 0
          clampList()
          se("SE_SELECT")
          return
        end
        local left, right = input:wasPressed("left"), input:wasPressed("right")
        if left or right or l or r then
          -- (the game's own Kanto <-> National flip on left / right is replaced by L / R)
          Pokedex.listCursor = (Pokedex.listCursor or 1) + ((left or l) and -10 or 10)
          clampList()
          se("SE_PAGE")
          return
        end
      end
      -- the entry's pages after the game's two: A on to the next, B back
      if Pokedex.screen == "data" and not Pokedex._regSpecies then
        local dp = Pokedex.dataPage or 1
        local pages = dp >= 2 and entryPages(pageDex(), Pokedex.selectedSpecies) or {}
        if #pages > 0 then
          if dp == 2 and input:wasPressed("a") then
            Pokedex.dataPage = 3
            se("SE_SELECT")
            return
          end
          if dp >= 3 then
            if input:wasPressed("a") then
              if dp - 2 < #pages then
                Pokedex.dataPage = dp + 1
              else
                Pokedex.dataPage = 1
                Pokedex.page = "list"
                Pokedex.screen = Pokedex.subScreenPrev
              end
              se("SE_SELECT")
              return
            elseif input:wasPressed("b") then
              Pokedex.dataPage = dp - 1
              se("SE_SELECT")
              return
            end
          end
        end
      end
      return handleInput(input)
    end

    -- numbers, names and counts while the screen draws
    local draw = Pokedex.draw
    -- Where to find: the game's own area map (the one its AREA page shows),
    -- with a marker on each place the Pokemon is found
    pageData.areaMarkers = kantoMarkers
    forgetPages()
    -- AREA UNKNOWN (or ????? before it's allowed) across the map box
    local function areaUnknown(mapX, mapY, text)
      local upper = { fg = { 0, 0, 0, 1 }, shadow = { 230 / 255, 222 / 255, 197 / 255, 1 } }
      local ellipse = okC and type(Chrome.getImage) == "function" and Chrome.getImage("blit_wide_ellipse") or nil
      if ellipse then love.graphics.setColor(1, 1, 1, 1); love.graphics.draw(ellipse, mapX + 4, mapY + 28) end
      if not text then
        local ok, t = false, nil
        if okR then ok, t = pcall(RomText.plain, "gText_AreaUnknown") end
        text = (ok and type(t) == "string") and t or "AREA UNKNOWN"
      end
      local w = FrlgFont.measure and FrlgFont.measure(text, { small = true }) or 60
      pcall(FrlgFont.draw, text, mapX + math.floor((96 - w) / 2), mapY + 29, { small = true, colors = upper })
    end
    -- In a Ruby / Sapphire / Emerald game the map box shows Hoenn, with the
    -- places the game's own AREA page marks
    local function hoennBox(sp, mapX, mapY, shown)
      if St.family ~= "rse" then return false end
      local a = drawHoennBox(shown ~= false and sp or 0, mapX, mapY)
      if not a then return false end
      if shown == false then areaUnknown(mapX, mapY, HIDDEN)
      elseif a.places == 0 then areaUnknown(mapX, mapY) end
      return true
    end
    local function drawArea(area)
      if not (okC and type(Chrome.drawMap) == "function") then return end
      local upper = { fg = { 0, 0, 0, 1 }, shadow = { 230 / 255, 222 / 255, 197 / 255, 1 } }
      if okR then
        local ok, label = pcall(RomText.plain, "gText_Area")
        if ok and label then
          local w = FrlgFont.measure and FrlgFont.measure(label, { small = true }) or 24
          pcall(FrlgFont.draw, label, 136 + math.floor((96 - w) / 2), 52, { small = true, colors = upper })
        end
      end
      local mapX, mapY = 136, 64
      if hoennBox(Pokedex.selectedSpecies, mapX, mapY, area.shown == true) then return end
      Chrome.drawMap("kanto", mapX, mapY)
      local markers = area.shown and area.markers or {}
      for _, m in ipairs(markers) do
        if type(Chrome.drawAreaMarker) == "function" then Chrome.drawAreaMarker(m.shape, mapX + (m.x - 32), mapY + m.y) end
      end
      if #markers == 0 then
        -- the game's own AREA UNKNOWN (or ????? before it's allowed)
        local ellipse = type(Chrome.getImage) == "function" and Chrome.getImage("blit_wide_ellipse") or nil
        if ellipse then love.graphics.setColor(1, 1, 1, 1); love.graphics.draw(ellipse, mapX + 4, mapY + 28) end
        local text = HIDDEN
        if area.shown then
          local ok, t = false, nil
          if okR then ok, t = pcall(RomText.plain, "gText_AreaUnknown") end
          text = (ok and type(t) == "string") and t or "AREA UNKNOWN"
        end
        local w = FrlgFont.measure and FrlgFont.measure(text, { small = true }) or 60
        pcall(FrlgFont.draw, text, mapX + math.floor((96 - w) / 2), mapY + 29, { small = true, colors = upper })
      end
    end
    local function drawEntryPage()
      local pages = entryPages(pageDex(), Pokedex.selectedSpecies)
      local pg = pages[(Pokedex.dataPage or 3) - 2]
      if not pg then
        Pokedex.dataPage = 1
        return draw()
      end
      if okC and type(Chrome.drawAreaCardBg) == "function" then Chrome.drawAreaCardBg() end
      if okC and type(Chrome.drawHeader) == "function" then Chrome.drawHeader(pg.title, nil, 2) end
      drawPageLines(FrlgFont, pg, 16, 24)
      if pg.area then pcall(drawArea, pg.area) end
      if okC and type(Chrome.drawControlInfo) == "function" and okR then
        local ok, text = pcall(RomText.plain, "gText_NextDataCancel")
        if ok and text then Chrome.drawControlInfo(text, 236, 146) end
      end
    end
    Pokedex.draw = function(...)
      if not (St.screen == "frlg" and St.cur) then return draw(...) end
      St.drawing = true
      local res
      if Pokedex.open and Pokedex.screen == "data" and not Pokedex._regSpecies and (Pokedex.dataPage or 1) >= 3 then
        res = { pcall(drawEntryPage) }
      else
        res = { pcall(draw, ...) }
        -- (the game's own SIZE / AREA card)
        if res[1] and St.family == "rse" and Pokedex.open and (Pokedex.screen == "data" or Pokedex.screen == "registration")
            and Pokedex.dataPage == 2 then
          pcall(hoennBox, Pokedex._regSpecies or Pokedex.selectedSpecies, 136, 64)
        end
      end
      St.drawing = false
      if not res[1] then error(res[2], 0) end
      return res[2]
    end
    local fontDraw = FrlgFont.draw
    if type(fontDraw) == "function" then
      FrlgFont.draw = function(text, ...)
        if St.drawing and type(text) == "string" and text:find(NUMERO .. "%d") then
          -- (the game prints the species number on the regional list and the
          -- National number everywhere else)
          local regional = Pokedex.currentOrder == "numerical_kanto"
          text = text:gsub(NUMERO .. "(%d+)", function(digits)
            local n = tonumber(digits)
            local sp = n
            if not regional then sp = Pokemon.speciesFromNational(n) end
            local lk = look()
            if lk.numbers == "national" then regional = false end
            local num = sp and core.numberFor(regional and regionalHome() or core.national, sp)
            if not num then
              if lk.digits == 4 and n then return NUMERO .. core.formatNumber(lk, n) end
              return nil
            end
            return NUMERO .. core.formatNumber(lk, num)
          end)
        end
        if St.drawing and St.cur then
          -- entry card without height and weight
          local x, y = ...
          if look().entrySize == false and (Pokedex.screen == "data" or Pokedex.screen == "registration")
              and (Pokedex.dataPage or 1) == 1 and (y == 60 or y == 72) and (x == 16 or x == 46) then
            return
          end
        end
        return fontDraw(text, ...)
      end
    end
    -- A type the dex has no badge for (a mod's own, No. 18 and up): the
    -- summary screen's badge, which mods draw their own types on
    if okC and type(Chrome) == "table" and type(Chrome.drawTypeBadge) == "function" and not Chrome._dexOwnTypes then
      Chrome._dexOwnTypes = true
      local badge = Chrome.drawTypeBadge
      Chrome.drawTypeBadge = function(id, x, y, ...)
        local n = tonumber(id)
        if n and (n < 0 or n > 17 or n % 1 ~= 0) then
          local okS, Summary = pcall(require, "src.ui.game3.summary_chrome")
          if okS and type(Summary) == "table" and type(Summary.drawTypeBadge) == "function" then
            pcall(Summary.drawTypeBadge, id, x, y)
          end
          return
        end
        return badge(id, x, y, ...)
      end
    end
    -- what the list and the entry card show
    if okC and type(Chrome) == "table" then
      for name, field in pairs({ drawCaughtMarker = "listBall", drawTypeBadge = "listTypes", drawFootprint = "entryFootprint" }) do
        local base = Chrome[name]
        if type(base) == "function" then
          Chrome[name] = function(...)
            if St.drawing and St.cur and look()[field] == false then return end
            return base(...)
          end
        end
      end
      -- recolouring and the mod's own art
      local function background(name, artKey)
        local base = Chrome[name]
        if type(base) ~= "function" then return end
        Chrome[name] = function(...)
          if not (St.drawing and St.cur) then return base(...) end
          local lk = look()
          local img = artImage(lk.art[artKey])
          if img then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, 0, 0)
            return
          end
          return recoloured(lk, base, ...)
        end
      end
      background("drawPaperBg", "frlg_contents")
      background("drawDataCardBg", "frlg_entry")
      background("drawAreaCardBg", "frlg_area")
      -- after the National dex the screens take National's colours: a look
      -- copied from a regional dex keeps Kanto's under it
      local function regionalPaint(fn, ...)
        if not (St.cur and look().regional) then return fn(...) end
        St.paintRegional = true
        local res = { pcall(fn, ...) }
        St.paintRegional = false
        if not res[1] then error(res[2], 0) end
        return (table.unpack or unpack)(res, 2)
      end
      local barsBase = Chrome.drawBars
      if type(barsBase) == "function" then
        Chrome.drawBars = function(...)
          if not (St.drawing and St.cur) then return barsBase(...) end
          return recoloured(look(), regionalPaint, barsBase, ...)
        end
      end
      local sheetBase = Chrome.cardSheet
      if type(sheetBase) == "function" then
        Chrome.cardSheet = function(...)
          if not St.cur then return sheetBase(...) end
          return regionalPaint(sheetBase, ...)
        end
      end
      -- the category icons (contents page) are recoloured copies
      local getImage = Chrome.getImage
      local copies = setmetatable({}, { __mode = "k" })
      if type(getImage) == "function" then
        Chrome.getImage = function(key, ...)
          local img = getImage(key, ...)
          if not (img and St.drawing and St.cur and type(key) == "string" and key:match("^cat_")) then return img end
          local lk = look()
          local sh = recolourShader(lk)
          if not sh or not love.graphics.newCanvas then return img end
          copies[lk] = copies[lk] or {}
          local hit = copies[lk][key]
          if hit == nil then
            local ok, canvas = pcall(function()
              local c = love.graphics.newCanvas(img:getWidth(), img:getHeight())
              c:setFilter("nearest", "nearest")
              love.graphics.push("all")
              love.graphics.setCanvas(c)
              love.graphics.clear(0, 0, 0, 0)
              love.graphics.origin()
              love.graphics.setShader(sh)
              love.graphics.setColor(1, 1, 1, 1)
              love.graphics.draw(img, 0, 0)
              love.graphics.pop()
              return c
            end)
            hit = ok and canvas or false
            copies[lk][key] = hit
          end
          return hit or img
        end
      end
    end
    if okC and type(Chrome) == "table" and type(Chrome.drawHeader) == "function" then
      local header = Chrome.drawHeader
      Chrome.drawHeader = function(title, ...)
        if St.drawing and Pokedex.screen == "ordered_list" and numerical() and type(title) == "string" then
          title = upper(St.cur.name) .. " " .. title
          if #St.avail > 1 then title = "L< " .. title .. " >R" end
        end
        return header(title, ...)
      end
    end
    for _, name in ipairs({ "countSeen", "countCaught" }) do
      local base = Dex[name]
      if type(base) == "function" then
        Dex[name] = function(dex, mode)
          if St.drawing and St.screen == "frlg" and St.cur then
            local d = mode == "national" and core.national or regionalHome()
            if d then
              local seen, own = core.counts(d)
              return name == "countSeen" and seen or own
            end
          end
          return base(dex, mode)
        end
      end
    end
    if okR and type(RomText) == "table" and type(RomText.plain) == "function" then
      local plain = RomText.plain
      local WORDS = { gText_PokemonListNoColor = "listTitle", gText_PokedexTableOfContents = "contentsTitle",
        gText_Seen = "seen", gText_Owned = "owned", gText_5Dashes = "unseen", gText_PokedexPokemon = "category" }
      RomText.plain = function(key, ...)
        if St.drawing and St.screen == "frlg" and Pokedex.screen == "mode_select" then
          local d = regionalHome()
          if key == "gText_Kanto" and d then return upper(d.name) end
          if key == "gText_National" then return upper(core.national.name) end
        end
        if St.drawing and St.screen == "frlg" and St.cur and WORDS[key] then
          local word = look().words[WORDS[key]]
          if type(word) == "string" and word ~= "" then return word end
        end
        return plain(key, ...)
      end
    end
    return true
  end

  -- ---- Ruby / Sapphire / Emerald screen -----------------------------------
  local function installRse()
    local okU, Pokedex = pcall(require, "src.ui.game3.rse.pokedex")
    local okL, List = pcall(require, "src.ui.game3.rse.pokedex_list")
    if not (okU and okL and type(Pokedex) == "table" and type(List) == "table"
        and type(Pokedex.show) == "function" and type(Pokedex.frame) == "function"
        and type(List.create) == "function" and type(List.counts) == "function") then return false end
    local okF, FrlgFont = pcall(require, "src.ui.game3.frlg_font")
    local okPal, Pal = pcall(require, "src.core.game3.pal_fade")

    -- (search only looks through as many rows as the game's National dex has)
    if type(List.search) == "function" then
      local search = List.search
      List.search = function(ctx, ...)
        if not (St.screen == "rse" and St.cur and type(ctx) == "table") then return search(ctx, ...) end
        local keep = ctx.nationalCount
        ctx.nationalCount = math.max(tonumber(keep) or 0, #(St.cur.list or {}), M.RSE_ROWS)
        local res = { pcall(search, ctx, ...) }
        ctx.nationalCount = keep
        if not res[1] then error(res[2], 0) end
        return res[2]
      end
    end

    local function natOf(sp) return Pokemon.national(sp) end
    local function speciesOf(nat)
      if type(Pokedex.speciesOf) == "function" then
        local sp = Pokedex.speciesOf(nat)
        if sp and sp ~= 0 then return sp end
        return nil
      end
      return Pokemon.speciesFromNational(nat)
    end
    local function counts(ctx, d)
      local seen, own = 0, 0
      for _, sp in ipairs(d.list) do
        local nat = natOf(sp)
        if nat then
          if ctx.seen(nat) then seen = seen + 1 end
          if ctx.owned(nat) then own = own + 1 end
        end
      end
      return { hoennSeen = seen, hoennOwned = own, nationalSeen = seen, nationalOwned = own }
    end

    local listCounts = List.counts
    List.counts = function(ctx)
      if St.screen == "rse" and St.cur then return counts(ctx, St.cur) end
      return listCounts(ctx)
    end

    local create = List.create
    List.create = function(ctx, dexMode, order)
      if not (St.screen == "rse" and St.cur) then return create(ctx, dexMode, order) end
      local d = St.cur
      local items, count = {}, 0
      if order == List.ORDER_NUMERICAL then
        local at, last = 0, 0
        for _, sp in ipairs(d.list) do
          local nat = natOf(sp)
          if nat then
            local seen = ctx.seen(nat)
            items[at] = { dexNum = nat, seen = seen, owned = ctx.owned(nat) }
            at = at + 1
            if seen then last = at end
          end
        end
        for i = last, at - 1 do items[i] = nil end
        count = last
      else
        local inDex = {}
        for _, sp in ipairs(d.list) do
          local nat = natOf(sp)
          if nat then inDex[nat] = true end
        end
        local function push(nat, seen, owned)
          items[count] = { dexNum = nat, seen = seen, owned = owned }
          count = count + 1
        end
        if order == List.ORDER_ALPHABETICAL then
          for _, nat in ipairs(ctx.orders.atoz or {}) do
            if inDex[nat] and ctx.seen(nat) then push(nat, true, ctx.owned(nat)) end
          end
        else
          local byWeight = order == List.ORDER_HEAVIEST or order == List.ORDER_LIGHTEST
          local src = (byWeight and ctx.orders.lightest or ctx.orders.smallest) or {}
          local reverse = order == List.ORDER_HEAVIEST or order == List.ORDER_TALLEST
          local n = #src
          for k = 1, n do
            local nat = src[reverse and (n - k + 1) or k]
            if inDex[nat] and ctx.owned(nat) then push(nat, true, true) end
          end
        end
      end
      return { items = items, count = count }
    end

    if type(Pokedex.hoennNumber) == "function" then
      local hoennNumber = Pokedex.hoennNumber
      Pokedex.hoennNumber = function(nat)
        if St.screen == "rse" and St.cur then
          local sp = speciesOf(nat)
          local d = look().numbers == "national" and core.national or St.cur
          local num = sp and core.numberFor(d, sp)
          if num then return num end
        end
        return hoennNumber(nat)
      end
    end

    local lastKey
    local function adopt(s, fresh)
      if type(s) ~= "table" then return s end
      St.dexSave = s.dex
      pick()
      if not St.cur then return s end
      -- one list at a time: the game's own Hoenn / National switch is replaced
      -- by L / R, and every number goes through the open dex
      s.nationalEnabled = false
      if type(s.ctx) == "table" then s.ctx.nationalEnabled = false end
      s.dexMode, s.dexModeBackup = List.DEX_MODE_HOENN or 0, List.DEX_MODE_HOENN or 0
      if type(s.ctx) == "table" then
        s.counts = counts(s.ctx, St.cur)
        s.seenCount, s.ownCount = s.counts.hoennSeen, s.counts.hoennOwned
      end
      if fresh and lastKey ~= St.cur.key then
        s.selected, s.pokeBallRotation = 0, 64
      end
      lastKey = St.cur.key
      return s
    end

    local show = Pokedex.show
    Pokedex.show = function(dex, opts)
      St.screen = "rse"
      St.dexSave = dex or (type(opts) == "table" and (opts.dex or (opts.session and opts.session.dex))) or nil
      pick()
      return adopt(show(dex, opts), true)
    end
    if type(Pokedex.showCaughtMon) == "function" then
      local caught = Pokedex.showCaughtMon
      Pokedex.showCaughtMon = function(species, opts)
        St.screen = "rse"
        St.dexSave = type(opts) == "table" and (opts.dex or (opts.session and opts.session.dex)) or nil
        pick()
        return adopt(caught(species, opts), false)
      end
    end

    local PAGE = type(Pokedex.PAGE) == "table" and Pokedex.PAGE or {}
    local QUIET = { new = {}, held = {}, rep = {} }
    local function infoSpecies(s)
      local info = type(s.info) == "table" and s.info or nil
      return info and info.dexNum and speciesOf(info.dexNum) or nil
    end
    -- The screen leaves rows and pictures past its 386th blank. They are put
    -- in after each step, the way the screen makes its own:
    --   rows      the 11 on screen are entries selected-5 .. selected+5, in a
    --             ring of 16 that starts at s.listVOffset
    --   pictures  the selected one and its neighbours, 32 apart (data5), the
    --             screen then moves and drops them like its own
    local PAGE = type(Pokedex.PAGE) == "table" and Pokedex.PAGE or {}
    local function tenDashes()
      local okM, man = pcall(function() return require("src.ui.game3.rse.pokedex_gfx").manifest() end)
      return okM and type(man) == "table" and man.tenDashes or "----------"
    end
    local function picOf(dexNum)
      if dexNum == 0 then
        local okK, Kit = pcall(require, "src.ui.game3.rse.scene_kit")
        if okK and type(Kit) == "table" and type(Kit.rgbaImage) == "function" then
          local ok, img = pcall(Kit.rgbaImage, "data/generated/gba/pokemon/front/0.rgba", 64, 64)
          return ok and img or nil
        end
        return nil
      end
      local sp = speciesOf(dexNum)
      local ok, entry = pcall(function() return Pokemon.frontPic(Pokemon.picSpecies(sp, 0), nil, false, 0) end)
      return ok and type(entry) == "table" and entry.image or nil
    end
    local function sineOf(a)
      local okS, v = pcall(function() return require("src.ui.game3.rse.pokedex_gfx").sine(a % 256) end)
      if okS and tonumber(v) then return v end
      return math.floor(math.sin(a / 128 * math.pi) * 256 + 0.5)
    end
    local function past386(s)
      if not (St.screen == "rse" and St.cur and type(s) == "table") then return end
      local list = s.list
      if type(list) ~= "table" or type(list.items) ~= "table" then return end
      local count = tonumber(list.count) or 0
      if count <= M.RSE_ROWS then return end
      if not (s.page == PAGE.MAIN or s.page == PAGE.SEARCH_RESULTS) then return end
      if type(s.fn) == "string" and (s.fn:find("^load") or s.fn:find("^open")) then return end
      if type(s.rows) ~= "table" or type(s.monSprites) ~= "table" then return end
      local sel, off = tonumber(s.selected), tonumber(s.listVOffset) or 0
      if not sel then return end
      -- rows
      local dashes
      for i = 0, 10 do
        local e = sel - 5 + i
        local it = e >= M.RSE_ROWS and e < count and list.items[e] or nil
        if it then
          local num = it.dexNum
          if s.dexMode == (List.DEX_MODE_HOENN or 0) and type(Pokedex.hoennNumber) == "function" then
            num = Pokedex.hoennNumber(num) or num
          end
          local name
          if it.seen then
            name = Pokemon.name(speciesOf(it.dexNum))
          else
            dashes = dashes or tenDashes()
            name = dashes
          end
          s.rows[((off + i) % 16) * 2] = { num = string.format("%03d", num), owned = it.seen and it.owned, name = name }
        end
      end
      -- pictures
      local timer = tonumber(s.scrollTimer) or 0
      local shift = 0
      if timer > 0 then
        shift = (tonumber(s.scrollMonIncrement) or 0) * timer
        if s.scrollDirection == 1 then shift = -shift end
      end
      for k = -1, 1 do
        local e = sel + k
        local it = e >= M.RSE_ROWS and e < count and list.items[e] or nil
        local data5 = 32 * k + shift
        if it and data5 > -64 and data5 < 64 then
          local have, free = false, nil
          for slot = 0, 3 do
            local spr = s.monSprites[slot]
            if spr == nil then free = free or slot
            elseif spr.dexEntry == e and spr.dexList == list then have = true end
          end
          if not have and free then
            local dexNum = it.seen and it.dexNum or 0
            local c = sineOf(data5 + 64)
            s.monSprites[free] = { dexNum = dexNum, img = picOf(dexNum), x = 0x60, y = 0x50, x2 = 0,
              y2 = (function(v) return v >= 0 and math.floor(v) or math.ceil(v) end)(sineOf(data5) * 76 / 256),
              scaleY = c > 0 and math.max(1 / 256, c / 256) or 0,
              data0 = 1, slot = free, data5 = data5, prio = 3, affine = true, invisible = false, cb = "list",
              dexEntry = e, dexList = list }
          end
        end
      end
    end
    local frame0 = Pokedex.frame
    local function frame(s, inp)
      local res = { frame0(s, inp) }
      pcall(past386, s)
      return (table.unpack or unpack)(res)
    end
    local areaSpecies
    Pokedex.frame = function(s, inp)
      if St.screen == "rse" and St.cur and type(s) == "table" and not s.detached then
        local new = type(inp) == "table" and inp.new or nil
        -- In a FireRed / LeafGreen game the AREA page is Kanto's own map (the
        -- game's AREA page looks its places up on Hoenn's)
        if St.family ~= "rse" then
          areaSpecies = infoSpecies(s) or areaSpecies
          local fading = okPal and type(s.pal) == "table" and s.pal:fadeActive()
          local a = s.dexArea
          if a then
            if a.leave then
              if not fading then
                s.dexArea = nil
                s.screenSwitchState, s.state = a.leave, 0
                s.fn = a.leave == 2 and "loadCry" or "loadInfo"
              end
            elseif not fading and new and (new.b or new.right) then
              a.leave = new.b and 1 or 2
              se(new.b and "SE_PC_OFF" or "SE_DEX_PAGE")
              if okPal and type(s.pal) == "table" then s.pal:beginFade(Pal.ALL, 0, 0, 16, Pal.BLACK) end
            end
            return frame(s, QUIET)
          end
          if s.fn == "loadArea" and (s.state or 0) >= 1 then
            local sp = areaSpecies
            local okM, marks = pcall(kantoMarkers, sp, sp and pageData.where(sp) or {})
            s.dexArea = { species = sp, markers = okM and marks or {} }
            s.fn, s.state, s.area, s.shown = "dexAreaOther", 0, nil, true
            if okPal and type(s.pal) == "table" then
              s.fadeExempt = { select = true }
              s.pal:beginFade(Pal.ALL, 0, 16, 0, Pal.BLACK)
            end
            return frame(s, QUIET)
          end
        end
        -- the entry's own pages: SELECT on the INFO page; A / right on, B / left back
        if s.dexPages then
          local dp = s.dexPages
          if new and (new.a or new.right) then
            if dp.at < #dp.pages then dp.at = dp.at + 1; se("SE_DEX_PAGE")
            elseif new.a then s.dexPages = nil; se("SE_PIN") end
          elseif new and (new.b or new.left) then
            if dp.at > 1 then dp.at = dp.at - 1; se("SE_DEX_PAGE")
            elseif new.b then s.dexPages = nil; se("SE_PIN") end
          end
          return frame(s, QUIET)
        end
        if new and new.select and s.fn == "infoInput" and s.page == PAGE.INFO and not (s.info and s.info.scrolling) then
          local sp = infoSpecies(s)
          local pages = sp and entryPages(St.cur, sp) or {}
          if #pages > 0 then
            s.dexPages = { at = 1, pages = pages, species = sp }
            se("SE_PIN")
            return frame(s, QUIET)
          end
        end
        if s.fn == "mainInput" and not s.isSearchResults and not s.caught and (s.menuY or 0) == 0
            and new and (new.l or new.r) and #St.avail > 1 and okPal and type(s.pal) == "table" then
          choose(core.step(St.avail, St.cur, new.l and -1 or 1))
          lastKey = St.cur.key
          s.selected, s.pokeBallRotation = 0, 64
          s.monSprites = {}
          s.counts = counts(s.ctx, St.cur)
          s.seenCount, s.ownCount = s.counts.hoennSeen, s.counts.hoennOwned
          s.pal:beginFade(Pal.ALL, 0, 0, 16, Pal.BLACK)
          s.state = 0
          s.fn = "openMain"
          se("SE_DEX_PAGE")
          return frame(s, { new = {}, held = {}, rep = {} })
        end
      end
      return frame(s, inp)
    end

    -- which dex is open (the game's screen has no room of its own for it)
    if type(Pokedex.draw) == "function" and okF and type(FrlgFont) == "table" and type(FrlgFont.draw) == "function" then
      local draw = Pokedex.draw
      Pokedex.draw = function(s, ...)
        draw(s, ...)
        if not (St.screen == "rse" and St.cur and type(s) == "table" and s.shown and not s.isSearchResults and not s.caught
            and (s.fn == "mainInput" or s.fn == "waitScroll" or s.fn == "startMenu")) then return end
        local text = upper(St.cur.name)
        if #St.avail > 1 then text = "L< " .. text .. " >R" end
        local w = (type(FrlgFont.measure) == "function" and FrlgFont.measure(text)) or (#text * 6)
        love.graphics.push("all")
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 2, 145, w + 8, 14, 3, 3)
        love.graphics.setColor(1, 1, 1, 1)
        pcall(FrlgFont.draw, text, 6, 146, { colors = { fg = { 1, 1, 1, 1 }, shadow = { 0.25, 0.25, 0.25, 1 } } })
        love.graphics.pop()
      end
    end
    -- ---- looks on the R/S/E screen ----
    local okG, Gfx = pcall(require, "src.ui.game3.rse.pokedex_gfx")
    if okG and type(Gfx) == "table" and type(Gfx.bgPalette) == "function" then
      -- the screen's colours: Hoenn's, then National's once the player has the
      -- National dex (the game's own switch is off for the mod's dexes, so the
      -- screen always asks for Hoenn's: the mod says which); a look copied
      -- from a regional dex keeps Hoenn's
      local bgPalette = Gfx.bgPalette
      Gfx.bgPalette = function(set, ...)
        if St.screen == "rse" and St.cur and (set == nil or set == "hoenn" or set == "national") then
          local lk = look()
          set = (lk.after and not lk.regional) and "national" or "hoenn"
        end
        return bgPalette(set, ...)
      end
    end
    if okG and type(Gfx) == "table" and type(Gfx.rgb8) == "function" then
      -- the screen's art is drawn from palette colours: recolour those
      local rgb8 = Gfx.rgb8
      Gfx.rgb8 = function(c, ...)
        local r, g, b = rgb8(c, ...)
        if St.screen == "rse" and St.cur then
          local lk = look()
          if lk.recolours then
            local R, G, B = core.recolour(lk, math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
            return R / 255, G / 255, B / 255
          end
        end
        return r, g, b
      end
    end
    local okT, RomText = pcall(require, "src.core.game3.rom_text")
    if okT and type(RomText) == "table" and type(RomText.plain) == "function" then
      local plain = RomText.plain
      local WORDS = { gText_Pokemon = "category", gText_5MarksPokemon = "unseenCategory" }
      RomText.plain = function(key, ...)
        if St.screen == "rse" and St.cur and WORDS[key] then
          local word = look().words[WORDS[key]]
          if type(word) == "string" and word ~= "" then return word end
        end
        return plain(key, ...)
      end
    end
    local ART = { list_underlay = "rse_list_back", list = "rse_list_frame", info = "rse_entry" }
    local function rsNative()
      local okC, Constants = pcall(require, "src.core.game3.constants")
      local v = okC and type(Constants) == "table" and type(Constants.versionOf) == "function"
        and select(2, pcall(Constants.versionOf, session())) or nil
      return v == "ruby" or v == "sapphire"
    end
    -- entry text rows for a look (a copy): number digits, no size, unseen name
    local function entryRows(rows, lk, dashes)
      if type(rows) ~= "table" then return rows end
      local rs = rsNative()
      local out = {}
      for _, row in ipairs(rows) do
        local keep = true
        local r = row
        local isNumber = rs and (row.x == 104 and row.y == 24) or (not rs and row.x == 0x60 and row.y == 0x19)
        local isSize = rs and (row.y == 56 or row.y == 72) or (not rs and (row.y == 0x39 or row.y == 0x49))
        if lk.entrySize == false and isSize then keep = false end
        if keep and isNumber and type(row.text) == "string" and lk.digits == 4 then
          r = setmetatable({ text = row.text:gsub("(%d+)$", function(d) return core.formatNumber(lk, tonumber(d)) end) }, { __index = row })
        end
        if keep and dashes and row.text == dashes and type(lk.words.unseen) == "string" and lk.words.unseen ~= "" then
          r = setmetatable({ text = lk.words.unseen }, { __index = r })
        end
        if keep then out[#out + 1] = r end
      end
      return out
    end
    -- Kanto's area map on the AREA page (a FireRed / LeafGreen game)
    local function drawOtherArea(s)
      local okC, Chrome = pcall(require, "src.ui.game3.pokedex_chrome")
      if not (okC and type(Chrome) == "table" and type(Chrome.getImage) == "function") then return end
      local img = Chrome.getImage("map_kanto")
      if not img then return end
      local w, h = img:getWidth(), img:getHeight()
      local k = (w * 2 <= 240 and h * 2 <= 144) and 2 or 1
      love.graphics.push("all")
      love.graphics.translate(math.floor((240 - w * k) / 2), 16 + math.floor((144 - h * k) / 2))
      love.graphics.scale(k, k)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(img, 0, 0)
      local marks = s.dexArea.markers or {}
      for _, m in ipairs(marks) do
        if type(Chrome.drawAreaMarker) == "function" then Chrome.drawAreaMarker(m.shape, m.x - 32, m.y) end
      end
      if #marks == 0 and okF and type(FrlgFont) == "table" then
        local text = "AREA UNKNOWN"
        local okT, RomText = pcall(require, "src.core.game3.rom_text")
        if okT and type(RomText) == "table" and type(RomText.plain) == "function" then
          local okP, t = pcall(RomText.plain, "gText_AreaUnknown")
          if okP and type(t) == "string" and t ~= "" then text = t end
        end
        local tw = type(FrlgFont.measure) == "function" and FrlgFont.measure(text, { small = true }) or (#text * 5)
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", math.floor((w - tw) / 2) - 3, math.floor(h / 2) - 7, tw + 6, 13, 2, 2)
        love.graphics.setColor(1, 1, 1, 1)
        pcall(FrlgFont.draw, text, math.floor((w - tw) / 2), math.floor(h / 2) - 6,
          { small = true, colors = { fg = { 1, 1, 1, 1 }, shadow = { 0.25, 0.25, 0.25, 1 } } })
      end
      -- (the screen's own fade)
      local okK, Kit = pcall(require, "src.ui.game3.rse.scene_kit")
      if okK and type(Kit) == "table" and type(Kit.fadeY) == "function" and type(s.pal) == "table" then
        local okY, y = pcall(Kit.fadeY, s.pal, 0)
        if okY and tonumber(y) and y > 0 then
          love.graphics.setColor(0, 0, 0, math.min(16, y) / 16)
          love.graphics.rectangle("fill", 0, 0, w, h)
        end
      end
      love.graphics.pop()
    end
    local drawBase = Pokedex.draw
    if type(drawBase) == "function" then
      Pokedex.draw = function(s, ...)
        if not (St.screen == "rse" and St.cur and type(s) == "table") then return drawBase(s, ...) end
        -- (again here: whatever steps the screen, what is drawn has its rows)
        pcall(past386, s)
        local lk = look()
        if St.rseLook ~= lk and okG and type(Gfx.resetSprites) == "function" then
          St.rseLook = lk
          pcall(Gfx.resetSprites)
        end
        local dashes = okG and Gfx.manifest and (function() local ok, m = pcall(Gfx.manifest) return ok and m and m.tenDashes end)() or nil
        local saved = {}
        local function swap(t, k, v) saved[#saved + 1] = { t, k, t[k] }; t[k] = v end
        -- the mod's own art in place of the game's layers
        for _, l in pairs(type(s.bg) == "table" and s.bg or {}) do
          local img = type(l) == "table" and ART[l.key] and artImage(lk.art[ART[l.key]])
          if img then swap(l, "img", img) end
        end
        -- list rows
        if type(s.rows) == "table" then
          local rows = {}
          for k, row in pairs(s.rows) do
            local r = row
            if type(row) == "table" then
              r = setmetatable({}, { __index = row })
              if lk.digits == 4 and tonumber(row.num) then r.num = core.formatNumber(lk, tonumber(row.num)) end
              if lk.listBall == false then r.owned = false end
              if dashes and row.name == dashes and type(lk.words.unseen) == "string" and lk.words.unseen ~= "" then r.name = lk.words.unseen end
            end
            rows[k] = r
          end
          swap(s, "rows", rows)
        end
        for _, holder in ipairs({ s.info, s.caught }) do
          if type(holder) == "table" then
            if holder.text then swap(holder, "text", entryRows(holder.text, lk, dashes)) end
            if lk.entryFootprint == false and holder.footprint then swap(holder, "footprint", nil) end
          end
        end
        local res = { pcall(drawBase, s, ...) }
        for i = #saved, 1, -1 do local e = saved[i]; e[1][e[2]] = e[3] end
        if not res[1] then error(res[2], 0) end
        if s.dexArea and s.shown then pcall(drawOtherArea, s) end
        return (table.unpack or unpack)(res, 2)
      end
    end
    -- the entry's own pages over the INFO page, and the hint that opens them
    local drawWithPages = Pokedex.draw
    local function pill(text, x, y)
      local w = (type(FrlgFont.measure) == "function" and FrlgFont.measure(text, { small = true })) or (#text * 5)
      if x < 0 then x = 240 + x - w - 8 end
      love.graphics.setColor(0, 0, 0, 0.6)
      love.graphics.rectangle("fill", x, y, w + 8, 14, 3, 3)
      love.graphics.setColor(1, 1, 1, 1)
      pcall(FrlgFont.draw, text, x + 4, y + 1, { small = true, colors = { fg = { 1, 1, 1, 1 }, shadow = { 0.25, 0.25, 0.25, 1 } } })
    end
    local function drawPages(s)
      local dp = s.dexPages
      local pg = dp.pages[dp.at]
      if not pg then s.dexPages = nil; return end
      local lk = look()
      local function col(r, g, b)
        local R, G, B = core.recolour(lk, r, g, b)
        return R / 255, G / 255, B / 255, 1
      end
      love.graphics.setColor(col(248, 248, 248))
      love.graphics.rectangle("fill", 8, 18, 224, 126, 4, 4)
      love.graphics.setColor(col(98, 98, 98))
      love.graphics.rectangle("line", 8.5, 18.5, 223, 125, 4, 4)
      love.graphics.setColor(1, 1, 1, 1)
      local title = pg.title
      local tw = (type(FrlgFont.measure) == "function" and FrlgFont.measure(title)) or (#title * 6)
      pcall(FrlgFont.draw, title, math.floor((240 - tw) / 2), 21, { colors = PAGE_INK })
      drawPageLines(FrlgFont, pg, 16, 36)
      pill((dp.at < #dp.pages and "A: NEXT  " or "A: DONE  ") .. "B: BACK  " .. dp.at .. "/" .. #dp.pages, 2, 145)
    end
    if type(drawWithPages) == "function" and okF and type(FrlgFont) == "table" and type(FrlgFont.draw) == "function" then
      Pokedex.draw = function(s, ...)
        local res = { drawWithPages(s, ...) }
        if St.screen == "rse" and St.cur and type(s) == "table" and s.shown then
          love.graphics.push("all")
          if s.dexPages then
            pcall(drawPages, s)
          elseif s.fn == "infoInput" and s.page == PAGE.INFO and core.pagesOf(St.cur).on.hint then
            local sp = infoSpecies(s)
            if sp and #entryPages(St.cur, sp) > 0 then
              local words = core.pagesOf(St.cur).words
              pcall(pill, words.pagesHint or M.PAGE_WORDS.pagesHint, -1, 145)
            end
          end
          love.graphics.pop()
        end
        return (table.unpack or unpack)(res)
      end
    end
    if type(Pokedex.reset) == "function" then
      local reset = Pokedex.reset
      Pokedex.reset = function(...)
        St.dexSave = nil
        return reset(...)
      end
    end
    return true
  end

  -- ---- Rules and rewards: game actions, the professor, diplomas, the
  -- trainer card and the counts outside the Pokedex ------------------------
  M.SPECIALS = { rate = 0xE120, rewards = 0xE121, diploma = 0xE122, count = 0xE123 }
  local VAR_RESULT = 0x800D

  local function version()
    local okC, Constants = pcall(require, "src.core.game3.constants")
    if okC and type(Constants) == "table" and type(Constants.versionOf) == "function" then
      local ok, v = pcall(Constants.versionOf, session())
      if ok then return v end
    end
    return nil
  end
  local function setVar(ctx, var, value)
    local okF, Flags = pcall(require, "src.core.game3.scripting.flags")
    if okF and type(Flags) == "table" and type(Flags.setVar) == "function" then
      pcall(Flags.setVar, flagStore(), ctx, var, value)
    end
  end
  local function getVar(ctx, var)
    local okF, Flags = pcall(require, "src.core.game3.scripting.flags")
    if okF and type(Flags) == "table" and type(Flags.getVar) == "function" then
      local ok, v = pcall(Flags.getVar, flagStore(), ctx, var)
      if ok then return tonumber(v) or 0 end
    end
    return 0
  end
  local function setString(ctx, adapters, i, text)
    if ctx and ctx.stringVars then ctx.stringVars[i] = text end
    if adapters and adapters.setStringVar then pcall(adapters.setStringVar, i, text) end
  end
  local function rated()
    return core.rated(currentMap(), saved().last)
  end
  -- The rating as message text: the mod's own line, else the game's own line
  -- for the same share of the dex.
  local function ratingMessage(d, ctx)
    local rse = St.family == "rse"
    local r = core.rating(d, rse and 202 or 151)
    if r.text then return core.fill(r.text, d), r end
    local key
    if rse then
      local v = version()
      if v == "ruby" or v == "sapphire" then
        local okR, RsDex = pcall(require, "src.core.game3.scripting.natives_rs_pokedex")
        key = okR and type(RsDex) == "table" and RsDex.ratingText and RsDex.ratingText(session(), r.scaled) or nil
      end
      if not key then
        local okF, FieldRse = pcall(require, "src.core.game3.scripting.natives_field_rse")
        key = okF and type(FieldRse) == "table" and FieldRse.pokedexRatingText and FieldRse.pokedexRatingText(r.scaled) or nil
      end
    else
      local okP, Rating = pcall(require, "src.core.game3.pokedex_rating")
      key = okP and type(Rating) == "table" and Rating.getRatingMessage and (Rating.getRatingMessage(r.scaled, nil)) or nil
    end
    local okT, RomText = pcall(require, "src.core.game3.rom_text")
    if key and okT and type(RomText) == "table" and type(RomText.box) == "function" then
      local ok, text = pcall(RomText.box, key, ctx)
      if ok and text then return text, r end
    end
    return core.fill(r.complete and "Your {DEX} POKeDEX is complete!" or "{CAUGHT} of {TOTAL} so far. Keep going!", d), r
  end
  -- Messages one after another, each waiting for the player; then `after`.
  local function sayAll(Natives, ctx, adapters, list, after)
    return Natives.yieldHost(ctx, adapters, function(done)
      local i = 0
      local function nextOne()
        i = i + 1
        local item = list[i]
        if item == nil then
          if after then pcall(after) end
          done()
          return
        end
        if type(item) == "function" then
          local ok, text = pcall(item)
          if not ok or text == nil then return nextOne() end
          item = text
        end
        local open = adapters and adapters.openMessageAsync
        if open then open(item, nextOne) else nextOne() end
      end
      nextOne()
    end)
  end
  local function itemName(index)
    local okI, Items = pcall(require, "src.core.game3.items")
    if okI and type(Items) == "table" and type(Items.displayName) == "function" then
      local ok, name = pcall(Items.displayName, index)
      if ok and name and name ~= "" then return tostring(name) end
    end
    return "ITEM " .. tostring(index)
  end
  local function giveItem(index, qty)
    local okB, Bag = pcall(require, "src.core.game3.bag")
    local s = session()
    if not (okB and type(Bag) == "table" and s and s.bag) then return false end
    if type(Bag.canAdd) == "function" then
      local ok, room = pcall(Bag.canAdd, s.bag, index, qty)
      if ok and room == false then return false end
    end
    local ok, added = pcall(Bag.add, s.bag, index, qty)
    return ok and added ~= false
  end

  -- The diploma for dex `d`: the game's own screen with the dex's name, and
  -- the mod's own words where it has them.
  local function showDiploma(d, onDone)
    local name = upper(d.name)
    local v = version()
    if v == "ruby" or v == "sapphire" then
      local okD, Rs = pcall(require, "src.ui.game3.rs.diploma")
      local okP, RsDex = pcall(require, "src.core.game3.profiles.rs.pokedex")
      if not (okD and type(Rs) == "table") then return false end
      local completed = okP and type(RsDex) == "table" and RsDex.completedNational or nil
      local content = Rs.content
      if completed then RsDex.completedNational = function() return d.isNational end end
      if type(content) == "function" then
        Rs.content = function(man, sess, national)
          local okM, shown = pcall(function()
            local m = setmetatable({ hoenn = name, national = name }, { __index = man })
            return content(m, sess, national)
          end)
          if okM then return shown end
          return content(man, sess, national)
        end
      end
      local ok, shown = pcall(Rs.show, { onDone = onDone })
      if completed then RsDex.completedNational = completed end
      Rs.content = content
      return ok and shown ~= false
    end
    local okD, Diploma = pcall(require, "src.ui.game3.diploma")
    local okT, RomText = pcall(require, "src.core.game3.rom_text")
    if not (okD and type(Diploma) == "table") then return false end
    local plain = okT and type(RomText) == "table" and RomText.plain or nil
    if plain then
      RomText.plain = function(key, ...)
        if key == "gText_Diploma_Kanto" or key == "gText_Diploma_National" or key == "gText_DexHoenn" or key == "gText_DexNational" then
          return name
        end
        return plain(key, ...)
      end
    end
    local ok, shown = pcall(Diploma.show, { onDone = onDone })
    if plain then RomText.plain = plain end
    if not ok or shown == false then return false end
    Diploma._national = d.isNational
    if d.diploma then
      local s = session()
      local player = tostring((s and (s.name or s.playerName)) or "")
      local text = core.fill(d.diploma, d):gsub("{PLAYER}", (player:gsub("%%", "%%%%"))):gsub("\\n", "\n")
      if St.family == "rse" then
        Diploma._body = "PLAYER: " .. player .. "\n\n" .. text
      else
        Diploma._body = text
        local okF, FrlgFont = pcall(require, "src.ui.game3.frlg_font")
        if okF and type(FrlgFont) == "table" and FrlgFont.measure then
          local widest = 0
          for line in (text .. "\n"):gmatch("([^\n]*)\n") do widest = math.max(widest, FrlgFont.measure(line) or 0) end
          Diploma._bodyX = 120 - math.floor(widest / 2)
        end
      end
    end
    return true
  end
  -- The dex a diploma is for: the National one when it is finished, else the
  -- rated one when that is finished.
  local function diplomaDex()
    if core.unlocked(core.national) and select(3, core.progress(core.national)) then return core.national end
    local d = rated()
    if d and select(3, core.progress(d)) then return d end
    return nil
  end

  local function installRules()
    local okN, Natives = pcall(require, "src.core.game3.scripting.natives")
    if not (okN and type(Natives) == "table" and type(Natives.ALLOW) == "table" and Natives.yieldHost) then return end
    if type(Natives.ensureBound) == "function" then pcall(Natives.ensureBound) end
    local ALLOW = Natives.ALLOW

    -- Rate the Pokedex (any character can do it)
    ALLOW["special:" .. M.SPECIALS.rate] = function(ctx, adapters)
      local d = rated()
      local seen, caught = core.progress(d, "seen"), core.progress(d, "caught")
      local _, need, done = core.progress(d)
      setVar(ctx, 0x8005, seen); setVar(ctx, 0x8006, caught); setVar(ctx, 0x8007, need)
      setString(ctx, adapters, 1, upper(d.name))
      local text = ratingMessage(d, ctx)
      setVar(ctx, VAR_RESULT, done and 1 or 0)
      return sayAll(Natives, ctx, adapters, { text }), done and 1 or 0
    end
    -- Hand out Pokedex rewards: every reward reached and not given yet
    ALLOW["special:" .. M.SPECIALS.rewards] = function(ctx, adapters)
      local given = saved().given
      local list, count = {}, 0
      local all = {}
      for _, d in ipairs(core.dexes) do if core.unlocked(d) then all[#all + 1] = d end end
      if core.unlocked(core.national) then all[#all + 1] = core.national end
      local stopped = false
      for _, d in ipairs(all) do
        for _, m in ipairs(core.due(d, given)) do
          count = count + 1
          list[#list + 1] = function()
            if stopped then return nil end
            return core.fill(m.text or "Your {DEX} POKeDEX has come along nicely! Here's a reward.", d)
          end
          list[#list + 1] = function()
            if stopped then return nil end
            if not giveItem(m.item, m.qty) then
              stopped = true
              return "Your BAG is full. Come back for the rest."
            end
            given[m.key] = true
            local what = itemName(m.item)
            if m.qty > 1 then what = m.qty .. " " .. what end
            return "{PLAYER} received " .. what .. "!"
          end
        end
      end
      setVar(ctx, VAR_RESULT, count)
      if count == 0 then return false, 0 end
      return sayAll(Natives, ctx, adapters, list), count
    end
    -- Show the Pokedex diploma (only for a finished dex)
    ALLOW["special:" .. M.SPECIALS.diploma] = function(ctx, adapters)
      local d = diplomaDex()
      setVar(ctx, VAR_RESULT, d and 1 or 0)
      if not d then return false, 0 end
      return Natives.yieldHost(ctx, adapters, function(done)
        if not showDiploma(d, done) then done() end
      end), 1
    end
    -- Count the Pokedex (for the mod's own checks)
    ALLOW["special:" .. M.SPECIALS.count] = function(ctx, adapters)
      local d = rated()
      local _, need, done = core.progress(d)
      setVar(ctx, 0x8005, (core.progress(d, "seen")))
      setVar(ctx, 0x8006, (core.progress(d, "caught")))
      setVar(ctx, 0x8007, need)
      setString(ctx, adapters, 1, upper(d.name))
      setVar(ctx, VAR_RESULT, done and 1 or 0)
      return false, done and 1 or 0
    end

    -- The game's own professor, diploma and "has them all" checks follow the
    -- mod's dexes.
    if not core.rateGame then return end
    local okS, Std = pcall(require, "src.core.game3.scripting.stdscripts")
    if not (okS and type(Std) == "table" and Std.specialIds) then return end
    local ids = Std.specialIds(Natives.boundGame or "firered")
    local function replace(name, fn)
      for id, n in pairs(ids) do
        if n == name then
          local base = ALLOW["special:" .. id]
          ALLOW["special:" .. id] = function(ctx, adapters)
            local ok, a, b = pcall(fn, ctx, adapters, base)
            if ok then return a, b end
            if base then return base(ctx, adapters) end
            return false
          end
        end
      end
      if type(Natives.BY_NAME) == "table" and Natives.BY_NAME[name] then
        local base = Natives.BY_NAME[name]
        Natives.BY_NAME[name] = function(ctx, adapters)
          local ok, a, b = pcall(fn, ctx, adapters, base)
          if ok then return a, b end
          return base(ctx, adapters)
        end
      end
    end
    local function countsInto(ctx, national)
      local d = national and core.national or rated()
      if national and #core.national.list == 0 then d = rated() end
      setVar(ctx, 0x8005, (core.progress(d, "seen")))
      setVar(ctx, 0x8006, (core.progress(d, "caught")))
      return d
    end
    local function stayMessage(ctx, adapters, text)
      if ctx then ctx.messageOpen = true; ctx.printerDone = false end
      local open = adapters and (adapters.openMessageStay or adapters.openMessageAsync)
      if open then open(text, nil)
      elseif adapters and adapters.openMessage then adapters.openMessage(text) end
    end
    local function ratedDone() return select(3, core.progress(rated())) end
    local function nationalDone()
      if #core.national.list == 0 then return nil end
      return select(3, core.progress(core.national))
    end
    local function boolResult(on) return false, on and 1 or 0 end
    -- FireRed / LeafGreen: Oak and his aides
    replace("GetPokedexCount", function(ctx)
      countsInto(ctx, getVar(ctx, 0x8004) ~= 0)
      return false, core.unlocked(core.national) and 1 or 0
    end)
    replace("GetProfOaksRatingMessage", function(ctx, adapters)
      local text, r = ratingMessage(rated(), ctx)
      setVar(ctx, VAR_RESULT, r.complete and 1 or 0)
      stayMessage(ctx, adapters, text)
      return false
    end)
    replace("HasAllKantoMons", function() return boolResult(ratedDone()) end)
    replace("HasAllMons", function(ctx, adapters, base)
      local done = nationalDone()
      if done == nil then return base(ctx, adapters) end
      return boolResult(done)
    end)
    -- Ruby / Sapphire / Emerald: Birch and his PC
    replace("ScriptGetPokedexInfo", function(ctx)
      countsInto(ctx, getVar(ctx, 0x8004) ~= 0)
      return false, core.unlocked(core.national) and 1 or 0
    end)
    replace("ShowPokedexRatingMessage", function(ctx, adapters)
      stayMessage(ctx, adapters, (ratingMessage(rated(), ctx)))
      return false
    end)
    replace("HasAllHoennMons", function() return boolResult(ratedDone()) end)
    replace("CompletedHoennPokedex", function() return boolResult(ratedDone()) end)
    -- The game's diploma (Game Freak's office, Lilycove) shows the mod's dex
    for _, name in ipairs({ "ShowDiploma", "Special_ShowDiploma", "ScrSpecial_ShowDiploma" }) do
      replace(name, function(ctx, adapters, base)
        local d = diplomaDex() or rated()
        return Natives.yieldHost(ctx, adapters, function(done)
          if not showDiploma(d, done) then done() end
        end)
      end)
    end
  end

  -- Trainer card: the stars for finished dexes are the mod's ("star" dexes),
  -- and its Pokedex count is the National one.
  local function vanillaDexStars(c, sess)
    local dex = sess and sess.dex
    if not dex then return 0 end
    if c.cardType == "emerald" then
      local hoennMax = Dex.regionalMax and Dex.regionalMax(sess.version) or 0
      if hoennMax <= 0 then return 0 end
      for n = 1, hoennMax do
        local found = false
        for sp, on in pairs(dex.caught or dex.owned or {}) do
          if on and Dex.regionalNumber and Dex.regionalNumber(tonumber(sp) or 0, sess.version) == n then found = true break end
        end
        if not found then return 0 end
      end
      return 1
    end
    local stars = 0
    local function all(a, b)
      for sp = a, b do if not Dex.isCaught(dex, sp) then return false end end
      return true
    end
    if all(1, 150) then
      stars = stars + 1
      if all(152, 248) and all(252, 384) then stars = stars + 1 end
    end
    return stars
  end
  local function installCard()
    local okT, Card = pcall(require, "src.ui.game3.trainer_card")
    if not (okT and type(Card) == "table" and type(Card.show) == "function") or Card._dexListsCard then return end
    Card._dexListsCard = true
    local show = Card.show
    Card.show = function(opts, ...)
      local res = { show(opts, ...) }
      pcall(function()
        local c = Card._card
        local sess = (type(opts) == "table" and opts.session) or session()
        if type(c) ~= "table" or not sess then return end
        if sess.version and sess.version ~= (session() or {}).version then return end
        local ours, any = 0, false
        local all = { core.national }
        for _, d in ipairs(core.dexes) do all[#all + 1] = d end
        for _, d in ipairs(all) do
          if d.star and #d.list > 0 then
            any = true
            if select(3, core.progress(d)) then ours = ours + 1 end
          end
        end
        if any then
          c.stars = math.max(0, math.min(4, (tonumber(c.stars) or 0) - vanillaDexStars(c, sess) + ours))
        end
        if core.countsNational and #core.national.list > 0 then
          c.caughtMonsCount = (core.progress(core.national, "caught"))
        end
      end)
      return (table.unpack or unpack)(res)
    end
  end
  -- Save screen and the continue screen: the National count.
  local function nationalCaughtIn(dex)
    local n = 0
    for _, sp in ipairs(core.national.list) do
      if Dex.isCaught(dex, sp) then n = n + 1 end
    end
    return n
  end
  local function installCounts()
    if not (core.countsNational and #core.national.list > 0) then return end
    local okS, SaveMenu = pcall(require, "src.ui.game3.save_menu")
    if okS and type(SaveMenu) == "table" and type(SaveMenu.countDex) == "function" and not SaveMenu._dexListsCount then
      SaveMenu._dexListsCount = true
      local countDex = SaveMenu.countDex
      SaveMenu.countDex = function(sess, ...)
        if type(sess) == "table" and type(sess.dex) == "table" then return nationalCaughtIn(sess.dex) end
        return countDex(sess, ...)
      end
    end
    if type(Dex.summaryCount) == "function" and not Dex._dexListsSummary then
      Dex._dexListsSummary = true
      local summary = Dex.summaryCount
      Dex.summaryCount = function(save, ...)
        local dex = type(save) == "table" and (type(save.dex) == "table" and save.dex or type(save.pokedex) == "table" and save.pokedex) or nil
        if dex then
          local ok, n = pcall(nationalCaughtIn, dex)
          if ok then return n end
        end
        return summary(save, ...)
      end
    end
  end
  installCounts()

  -- The editor's Pokedex preview runs the screens only: no script actions,
  -- no trainer card, and a few tools for its test bench.
  local preview = type(mod.preview) == "table" and mod.preview or nil
  if preview then
    -- Hand out every reward reached and not given yet: the lines the player
    -- would read, in order (`give(item, qty)` false = the bag is full).
    local function handOut(give)
      local given, out = saved().given, {}
      local all = {}
      for _, d in ipairs(core.dexes) do if core.unlocked(d) then all[#all + 1] = d end end
      if core.unlocked(core.national) then all[#all + 1] = core.national end
      for _, d in ipairs(all) do
        for _, m in ipairs(core.due(d, given)) do
          out[#out + 1] = core.fill(m.text or "Your {DEX} POKeDEX has come along nicely! Here's a reward.", d)
          if give and give(m.item, m.qty) == false then
            out[#out + 1] = "Your BAG is full. Come back for the rest."
            return out
          end
          given[m.key] = true
          local what = itemName(m.item)
          if m.qty > 1 then what = m.qty .. " " .. what end
          out[#out + 1] = "{PLAYER} received " .. what .. "!"
        end
      end
      return out
    end
    preview.tools = { core = core, state = St, saved = saved, rated = rated, choose = choose,
      retune = function(new) core.retune(new); forgetPages() end,
      setStage = function(stage) core.setStage(stage); St.rseLook = nil; forgetPages() end,
      ratingMessage = ratingMessage, diplomaDex = diplomaDex, showDiploma = showDiploma,
      checkFlags = checkFlags, handOut = handOut, itemName = itemName }
  end

  mod.events:on("game.ready", function()
    if not preview then
      pcall(installRules)
      pcall(installCard)
    end
    pcall(checkFlags)
  end)

  mod.events:on("game.ready", function()
    local family = "frlg"
    local okPr, Profile = pcall(require, "src.core.game3.profile")
    if okPr and type(Profile) == "table" and type(Profile.forSession) == "function" then
      local okF, P = pcall(Profile.forSession, session())
      if okF and type(P) == "table" and P.family then family = P.family end
    end
    -- (the game's own family: its rating words, diploma and catch screen)
    St.family = family
    if St.installed then return end
    -- the other game's screens, when the mod uses them and the player has
    -- that game's import (the editor's preview reads that game itself)
    local style = (cfg.style == "frlg" or cfg.style == "rse") and cfg.style ~= family and cfg.style or nil
    if style and type(mod.preview) ~= "table" then
      local okO, on = pcall(M.otherScreens, style)
      if not (okO and on) then style = nil end
      if style then pcall(M.catchScreens, style) end
    end
    pcall(M.otherText)
    if style then pcall(M.otherTrainer, style, session) end
    local function install(f)
      if f == "frlg" then return installFrlg() end
      return installRse()
    end
    if style and type(mod.preview) == "table" then
      -- (the preview only shows the dex: just the screens it uses)
      St.installed = install(style)
    else
      St.installed = install(family)
      if style then St.installed = install(style) or St.installed end
    end
    St.style = style
  end)
end

return M
