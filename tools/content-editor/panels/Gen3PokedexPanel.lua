-- POKEDEX tab (Gen 3): the National list and the regional dexes (Gen3Pokedex).
-- Dexes on the left; the chosen one's settings, ready-made lists and its
-- Pokemon in order on the right.

local K = require("Kit")
local Theme = require("Theme")
local RegList = require("RegList")
local SpeciesPicker = require("SpeciesPicker")
local Dex = require("Gen3Pokedex")
local PAL = Theme.PAL

local M = {}

-- species id -> { id, index, nat, name }, worked out again about once a second
-- (other tabs can add, rename or delete Pokemon)
local cache = { at = -10 }
local function names(S)
  local now = love.timer and love.timer.getTime() or 0
  if cache.project ~= S.project or now - cache.at > 1 or now < cache.at then
    local rows = Dex.species(S)
    local byId = {}
    for _, row in ipairs(rows) do byId[row.id] = row end
    cache.project, cache.at, cache.byId, cache.rows = S.project, now, byId, rows
  end
  return cache.byId, cache.rows
end

local function toggle(x, y, w, h, label, on, tip)
  return K.button(x, y, w, h, label, { kind = on and "primary" or "ghost", font = "micro", tooltip = tip })
end

function M.draw(S, x, y, w, h, App)
  local s = K.scale
  local p = S.project
  if not p then K.caption(x, y, "Create or open a mod first"); return end
  if not require("Generation").isGen3(S) then K.caption(x, y, "The Pokedex tab is for Gen 3 games"); return end
  local Regions = require("Gen3Regions")
  local dex = Dex.ensure(p)
  Dex.seed(S)
  local function dirty(status)
    Dex.touched(p)
    Dex.sync(S)
    App.markDirty()
    if status then S.status = status end
  end

  -- top row
  K.caption(x, y + 4 * s, "POKEDEX")
  local on = dex.enabled ~= false
  if toggle(x + 110 * s, y, 190 * s, 28 * s, on and "Used in the game: yes" or "Used in the game: no", on,
      "Off: the game keeps its own Pokedex and these lists stay in the project") then
    dex.pristine = nil
    dex.enabled = not on
    dirty(dex.enabled and "The game will use these lists" or "The game keeps its own Pokedex")
  end
  local regions = Regions.list(p)
  local without = 0
  do
    local have = {}
    for _, d in ipairs(dex.dexes) do if d.regionId then have[d.regionId] = true end end
    for _, r in ipairs(regions) do if not have[r.id] then without = without + 1 end end
  end
  if K.button(x + 310 * s, y, 250 * s, 28 * s, "Make a dex for each region" .. (without > 0 and (" (" .. without .. ")") or ""),
      { kind = "ghost", font = "micro", enabled = without > 0,
        tooltip = "One dex per region from UI > Town Map > Regions. Kanto, Johto and Hoenn come filled in" }) then
    local made = Dex.addForRegions(S)
    if #made > 0 then S.g3DexId = made[1].id; dirty(#made .. (#made == 1 and " dex made" or " dexes made")) end
  end
  if dex.pristine then
    K.text("micro", "These are the game's own dexes. The game changes once you edit them.", x + 570 * s, y + 8 * s, PAL.muted)
  elseif #dex.national == 0 then
    if K.button(x + 570 * s, y, 250 * s, 28 * s, "Fill National with every Pokemon", { kind = "primary", font = "micro",
        tooltip = "Every Pokemon of the project, in the game's National order" }) then
      local n = Dex.fill(S, dex.national, "all")
      S.g3DexId = "national"
      dirty(n .. " Pokemon on the National list")
    end
  end

  -- the dexes
  local top = y + 36 * s
  local ids, labels = { "national" }, { national = (dex.nationalName or "National") .. " (" .. #dex.national .. ")" }
  for _, d in ipairs(dex.dexes) do
    ids[#ids + 1] = d.id
    labels[d.id] = d.name .. " (" .. #(d.list or {}) .. ")"
  end
  if S.g3DexId ~= "national" and not Dex.find(p, S.g3DexId) then S.g3DexId = "national" end
  local fx, fw, ly = RegList.drawList(S, App, x, top, w, h - (top - y), "Dexes", ids, {
    selKey = "g3DexId", queryKey = "g3DexQuery", offsetKey = "g3DexOffset", listW = 200 * s,
    label = function(id) return labels[id] or id end,
    marker = function(id)
      local d = Dex.find(p, id)
      local r = d and d.regionId and Regions.find(p, d.regionId)
      if not r then return nil end
      local a, b, c = Regions.rgb(r.color)
      return { a, b, c }
    end,
    footerLabel = "Add dex",
    onFooter = function()
      local n = #dex.dexes + 1
      local d = Dex.addDex(S, "Dex " .. n)
      if d then S.g3DexId = d.id; dirty("Dex added") end
    end,
  })
  local id = S.g3DexId or "national"
  local national = id == "national"
  local cur = not national and Dex.find(p, id) or nil
  local list = national and dex.national or (cur and cur.list)
  if not list then return end

  if S._g3DexFor ~= id then
    S._g3DexFor = id
    S.g3DexName = national and dex.nationalName or cur.name
    S.g3DexFlag = tostring((national and dex.nationalFlag or (cur and cur.flag)) or "")
    S.g3DexRow, S.g3DexListOffset, S.g3DexFind, S.g3DexMoveTo = nil, 0, "", ""
    S.g3DexFrom, S.g3DexTo, S.g3DexDelete = "", "", nil
  end

  -- name, region, unlock
  local fy = ly
  K.text("small", "Name in the game (up to " .. Dex.NAME_MAX .. " letters)", fx, fy, PAL.heading)
  local nv = K.textfield("g3_dex_name", fx, fy + 20 * s, 220 * s, 28 * s, S.g3DexName or "", "Dex name")
  if nv ~= S.g3DexName then
    S.g3DexName = nv
    if Dex.setName(S, id, nv) then dirty() end
  end
  if not national then
    K.text("small", "Region", fx + 240 * s, fy, PAL.heading)
    local region = cur.regionId and Regions.find(p, cur.regionId) or nil
    if K.button(fx + 240 * s, fy + 20 * s, 200 * s, 28 * s, region and region.name or "No region",
        { kind = "ghost", font = "micro", enabled = #regions > 0,
          tooltip = #regions > 0 and "Click to change. On this region's maps the Pokedex opens on this dex"
            or "Make regions in UI > Town Map > Regions first" }) then
      local at = 0
      for i, r in ipairs(regions) do if r.id == cur.regionId then at = i end end
      local nextRegion = regions[at + 1]
      cur.regionId = nextRegion and nextRegion.id or nil
      dirty()
    end
    for i, d in ipairs(dex.dexes) do
      if d == cur then
        if K.button(fx + 450 * s, fy + 20 * s, 110 * s, 28 * s, "Dex earlier", { kind = "ghost", font = "micro", enabled = i > 1,
            tooltip = "The order the player flips through the dexes in" }) then
          if Dex.moveDex(S, id, -1) then dirty() end
        end
        if K.button(fx + 566 * s, fy + 20 * s, 110 * s, 28 * s, "Dex later", { kind = "ghost", font = "micro", enabled = i < #dex.dexes,
            tooltip = "The order the player flips through the dexes in" }) then
          if Dex.moveDex(S, id, 1) then dirty() end
        end
        break
      end
    end
  end

  fy = fy + 58 * s
  K.text("small", "The player gets it", fx, fy, PAL.heading)
  local kinds = national and Dex.NATIONAL_UNLOCKS or Dex.UNLOCKS
  local kindLabels = national and Dex.NATIONAL_LABELS or Dex.UNLOCK_LABELS
  local unlock = national and (dex.nationalUnlock or "game") or (cur.unlock or "always")
  local bx = fx
  for _, kind in ipairs(kinds) do
    local bw = (K.textWidth("micro", kindLabels[kind]) or 120 * s) + 28 * s
    local usable = not (kind == "visit" and not cur.regionId)
    if K.button(bx, fy + 20 * s, bw, 26 * s, kindLabels[kind], { kind = unlock == kind and "primary" or "ghost",
        font = "micro", enabled = usable, tooltip = not usable and "Give the dex a region first" or nil }) then
      if national then dex.nationalUnlock = kind else cur.unlock = kind end
      dirty()
    end
    bx = bx + bw + 8 * s
  end
  if unlock == "flag" then
    local fv = K.textfield("g3_dex_flag", bx, fy + 20 * s, 110 * s, 26 * s, S.g3DexFlag or "", "flag number")
    if fv ~= S.g3DexFlag then
      S.g3DexFlag = fv
      local n = tonumber(fv)
      if national then dex.nationalFlag = n else cur.flag = n end
      dirty()
    end
    if not tonumber(S.g3DexFlag) then
      K.text("micro", "A flag number (0x.. works too). Set it from an event", bx + 120 * s, fy + 26 * s, PAL.yellow)
    end
  end

  -- ready-made lists
  fy = fy + 58 * s
  K.text("small", "Add Pokemon", fx, fy, PAL.heading)
  bx = fx
  local fills = national and { { "all", "Every Pokemon" } }
    or { { "kanto", "Kanto 1-151" }, { "johto", "Johto 152-251" }, { "hoenn", "Hoenn" }, { "national", "The National list" } }
  for _, f in ipairs(fills) do
    local bw = (K.textWidth("micro", f[2]) or 100 * s) + 28 * s
    if K.button(bx, fy + 20 * s, bw, 26 * s, f[2], { kind = "ghost", font = "micro",
        tooltip = "Adds the ones not on the list yet, at the end" }) then
      local n = Dex.fill(S, list, f[1])
      dirty(n .. " Pokemon added")
    end
    bx = bx + bw + 8 * s
  end
  local from = K.textfield("g3_dex_from", bx, fy + 20 * s, 64 * s, 26 * s, S.g3DexFrom or "", "from")
  local to = K.textfield("g3_dex_to", bx + 70 * s, fy + 20 * s, 64 * s, 26 * s, S.g3DexTo or "", "to")
  S.g3DexFrom, S.g3DexTo = from, to
  if K.button(bx + 140 * s, fy + 20 * s, 110 * s, 26 * s, "Add range", { kind = "ghost", font = "micro",
      enabled = tonumber(from) ~= nil and tonumber(to) ~= nil,
      tooltip = "By the game's own National numbers" }) then
    local n = Dex.addRange(S, list, from, to)
    dirty(n .. " Pokemon added")
  end
  SpeciesPicker.field(S, { x = bx + 260 * s, y = fy + 20 * s, w = 190 * s, h = 26 * s, current = "", emptyLabel = "One Pokemon...",
    tooltip = "Goes after the selected row, or at the end",
    onPick = function(pick)
      local at = S.g3DexRow and (S.g3DexRow + 1) or nil
      if Dex.insert(list, pick, at) then
        S.g3DexRow = Dex.position(list, pick)
        dirty(pick .. " is No. " .. tostring(S.g3DexRow))
      end
    end })

  -- the list
  fy = fy + 58 * s
  local byId, known = names(S)
  local stale, missing = {}, {}
  do
    local on = {}
    for _, sid in ipairs(list) do
      on[sid] = true
      if not byId[sid] then stale[#stale + 1] = sid end
    end
    if national then
      for _, row in ipairs(known) do
        if not on[row.id] then missing[#missing + 1] = row.id end
      end
    end
  end
  K.text("small", (#list == 1 and "1 Pokemon" or (#list .. " Pokemon")) .. ", in dex order", fx, fy, PAL.heading)
  local find = K.textfield("g3_dex_find", fx + 220 * s, fy - 4 * s, 180 * s, 26 * s, S.g3DexFind or "", "find a Pokemon")
  if find ~= S.g3DexFind then S.g3DexFind = find; S.g3DexListOffset = 0 end
  local notes = fx + 410 * s
  if #missing > 0 then
    if K.button(notes, fy - 4 * s, 200 * s, 26 * s, "Add the " .. #missing .. " not on it", { kind = "ghost", font = "micro",
        tooltip = "Pokemon of the project that have no National number yet" }) then
      for _, mid in ipairs(missing) do list[#list + 1] = mid end
      dirty(#missing .. " Pokemon added")
    end
    notes = notes + 210 * s
  end
  if #stale > 0 then
    if K.button(notes, fy - 4 * s, 220 * s, 26 * s, "Take out " .. #stale .. " deleted Pokemon", { kind = "ghost", font = "micro" }) then
      for _, sid in ipairs(stale) do Dex.remove(list, sid) end
      S.g3DexRow = nil
      dirty(#stale .. " taken out")
    end
  end

  local rows = {}
  local q = (S.g3DexFind or ""):lower()
  for i, sid in ipairs(list) do
    local row = byId[sid]
    local label = row and tostring(row.name) or sid
    if q == "" or (sid .. " " .. label):lower():find(q, 1, true) then rows[#rows + 1] = i end
  end
  local listY = fy + 28 * s
  local sideW = 230 * s
  local listW = math.max(260 * s, math.min(fw - sideW - 16 * s, 520 * s))
  local listH = math.max(80 * s, (y + h) - listY - 8 * s)
  K.card(fx, listY, listW, listH, 12 * s)
  local rowH = 26 * s
  local perPage = math.max(1, math.floor((listH - 16 * s) / rowH))
  S.g3DexListOffset = K.scroll(fx + 8 * s, listY + 8 * s, listW - 16 * s, listH - 16 * s,
    S.g3DexListOffset or 0, #rows, perPage, nil, "g3DexListOffset")
  local rowW = K.scrollInnerWidth(listW - 16 * s)
  local first = math.floor(S.g3DexListOffset or 0)
  for r = 1, perPage do
    local i = rows[first + r]
    if not i then break end
    local sid = list[i]
    local row = byId[sid]
    local ry = listY + 8 * s + (r - 1) * rowH
    local selected = S.g3DexRow == i
    if K.row(fx + 8 * s, ry, rowW, rowH - 2 * s, selected, nil, 6 * s) then S.g3DexRow = i; S.g3DexMoveTo = "" end
    K.text("mono", string.format("%03d", i), fx + 18 * s, ry + 5 * s, PAL.muted)
    local label = row and tostring(row.name) or (sid .. " (deleted)")
    K.text("small", K.ellipsize("small", label, rowW - 190 * s), fx + 64 * s, ry + 4 * s, row and PAL.text or PAL.yellow)
    if row then K.textRight("micro", "game No. " .. row.nat, fx + 8 * s + rowW - 10 * s, ry + 6 * s, PAL.faint) end
  end
  if #list == 0 then
    K.text("small", national and "Empty: the game keeps its own National order." or "Empty: this dex is left out of the game.",
      fx + 20 * s, listY + 16 * s, PAL.muted)
  end

  -- the selected row
  local sx = fx + listW + 16 * s
  local sel = S.g3DexRow
  if sel and not list[sel] then sel = nil; S.g3DexRow = nil end
  local sy = listY
  if not sel then
    K.text("small", "Click a Pokemon to move it", sx, sy + 4 * s, PAL.muted)
    K.text("micro", "or to choose where the next one goes.", sx, sy + 26 * s, PAL.muted)
  else
    local sid = list[sel]
    local row = byId[sid]
    K.text("small", "No. " .. sel .. "  " .. (row and tostring(row.name) or sid), sx, sy + 4 * s, PAL.heading)
    sy = sy + 30 * s
    if K.button(sx, sy, 100 * s, 28 * s, "Up", { kind = "ghost", font = "micro", enabled = sel > 1 }) then
      if Dex.move(list, sel, sel - 1) then S.g3DexRow = sel - 1; dirty() end
    end
    if K.button(sx + 108 * s, sy, 100 * s, 28 * s, "Down", { kind = "ghost", font = "micro", enabled = sel < #list }) then
      if Dex.move(list, sel, sel + 1) then S.g3DexRow = sel + 1; dirty() end
    end
    sy = sy + 36 * s
    local mv = K.textfield("g3_dex_moveto", sx, sy, 100 * s, 28 * s, S.g3DexMoveTo or "", "number")
    S.g3DexMoveTo = mv
    if K.button(sx + 108 * s, sy, 100 * s, 28 * s, "Move to No.", { kind = "ghost", font = "micro", enabled = tonumber(mv) ~= nil,
        tooltip = "The ones between shift along by one" }) then
      local target = math.max(1, math.min(#list, math.floor(tonumber(mv))))
      if Dex.move(list, sel, target) then S.g3DexRow = target; S.g3DexMoveTo = ""; dirty(sid .. " is No. " .. target) end
    end
    sy = sy + 36 * s
    if K.button(sx, sy, 208 * s, 28 * s, "Take off this dex", { kind = "ghost", font = "micro",
        tooltip = national and "It keeps its place in the regional dexes, with the game's own number as its National one"
          or "It stays on the National list and the other dexes" }) then
      if Dex.remove(list, sid) then
        S.g3DexRow = list[sel] and sel or (#list > 0 and #list or nil)
        dirty(sid .. " taken off")
      end
    end
    sy = sy + 36 * s
    if K.button(sx, sy, 208 * s, 28 * s, "Edit this Pokemon", { kind = "ghost", font = "micro", enabled = row ~= nil,
        tooltip = "Its Pokedex text, category, height and weight are on the POKEMON tab" }) then
      S.pokemonId = sid
      S.tab = "pokemon"
    end
    sy = sy + 44 * s
  end

  -- deleting a regional dex
  if not national then
    local dy = math.max(sy + 8 * s, listY + listH - 64 * s)
    local want = S.g3DexDelete == id
    if K.button(sx, dy, 208 * s, 28 * s, want and "Click again to delete" or "Delete this dex",
        { kind = want and "danger" or "ghost", font = "micro", tooltip = "The Pokemon stay; only this dex goes" }) then
      if want then
        Dex.removeDex(S, id)
        S.g3DexDelete, S.g3DexId, S._g3DexFor = nil, "national", nil
        dirty("Dex deleted")
      else
        S.g3DexDelete = id
      end
    end
  end
  K.text("micro", "In the game: L / R on the Pokedex list swaps between the dexes the player has.",
    sx, listY + listH - 26 * s, PAL.muted)
end

return M
