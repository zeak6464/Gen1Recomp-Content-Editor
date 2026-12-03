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

-- The last National number the game's own Pokedex shows.
M.GAME_DEX_MAX = 386

-- species id -> { id, index, nat, name }, worked out again about once a second
-- (other tabs can add, rename or delete Pokemon)
local cache = { at = -10 }
local FormPane = require("FormPane")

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

-- A group of settings that folds: its title and a one-line summary, and,
-- open, the settings (`body(x, y, w)` returns its bottom). Returns where to
-- carry on from.
local function group(S, key, x, y, w, title, summary, opened, body)
  local s = K.scale
  local mark = "g3Fold_" .. key
  local open = S[mark]
  if open == nil then open = opened == true end
  local hh = 34 * s
  if K.row(x, y, w, hh, false, nil, 8 * s) then open = not open; S[mark] = open end
  K.text("small", (open and "-  " or "+  ") .. title, x + 10 * s, y + 8 * s, PAL.heading)
  if summary and summary ~= "" then
    local tw = (K.textWidth("small", "+  " .. title) or 120 * s) + 24 * s
    K.text("micro", K.ellipsize("micro", summary, math.max(20 * s, w - tw - 16 * s)), x + tw, y + 11 * s, PAL.muted)
  end
  local bottom = y + hh
  if open then bottom = (body(x + 12 * s, y + hh + 6 * s, w - 24 * s) or (y + hh)) + 10 * s end
  love.graphics.setColor(PAL.muted[1], PAL.muted[2], PAL.muted[3], 0.35)
  love.graphics.setLineWidth(1)
  love.graphics.rectangle("line", x, y, w, bottom - y, 8 * s, 8 * s)
  love.graphics.setColor(1, 1, 1, 1)
  return bottom + 10 * s
end
M.group = group

function M.draw(S, x, y, w, h, App)
  local s = K.scale
  local p = S.project
  if not p then K.caption(x, y, "Create or open a mod first"); return end
  if not require("Generation").isGen3(S) then K.caption(x, y, "The Pokedex tab is for Gen 3 games"); return end
  local Regions = require("Gen3Regions")
  local dex = Dex.ensure(p)
  Dex.seed(S)
  Dex.defaultRules(S)
  local function dirty(status)
    Dex.touched(p)
    Dex.sync(S)
    Dex.syncItems(S)
    App.markDirty()
    if status then S.status = status end
  end

  -- the dexes, on the left: Add dex under them, and at the bottom whether
  -- the game uses them and a dex per region
  local regions = Regions.list(p)
  local without = 0
  do
    local have = {}
    for _, d in ipairs(dex.dexes) do if d.regionId then have[d.regionId] = true end end
    for _, r in ipairs(regions) do if not have[r.id] then without = without + 1 end end
  end
  local ids, labels = { "national" }, { national = (dex.nationalName or "National") .. " (" .. #dex.national .. ")" }
  for _, d in ipairs(dex.dexes) do
    ids[#ids + 1] = d.id
    labels[d.id] = d.name .. " (" .. #(d.list or {}) .. ")"
  end
  if S.g3DexId ~= "national" and not Dex.find(p, S.g3DexId) then S.g3DexId = "national" end
  local sideW = 200 * s
  local bottomH = 76 * s
  local fx, fw = RegList.drawList(S, App, x, y, w, h - bottomH, "Dexes", ids, {
    selKey = "g3DexId", queryKey = "g3DexQuery", offsetKey = "g3DexOffset", listW = sideW,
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
  do
    local on = dex.enabled ~= false
    if toggle(x, y + h - 70 * s, sideW, 30 * s, on and "Used in the game: yes" or "Used in the game: no", on,
        "Off: the game keeps its own Pokedex and these lists stay in the project") then
      dex.pristine = nil
      dex.enabled = not on
      dirty(dex.enabled and "The game will use these lists" or "The game keeps its own Pokedex")
    end
    if K.button(x, y + h - 34 * s, sideW, 30 * s, "Make a dex for each region" .. (without > 0 and (" (" .. without .. ")") or ""),
        { kind = "ghost", font = "micro", enabled = without > 0,
          tooltip = "One dex per region from UI > Town Map > Regions. Kanto, Johto and Hoenn come filled in" }) then
      local made = Dex.addForRegions(S)
      if #made > 0 then S.g3DexId = made[1].id; dirty(#made .. (#made == 1 and " dex made" or " dexes made")) end
    end
  end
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

  -- which dex, in a line
  local fy = y
  do
    local title = national and (dex.nationalName or "National") or cur.name
    K.text("small", tostring(title), fx, fy + 2 * s, PAL.heading)
    local kinds = national and Dex.NATIONAL_LABELS or Dex.UNLOCK_LABELS
    local unlock = national and (dex.nationalUnlock or "game") or (cur.unlock or "always")
    local tw = (K.textWidth("small", tostring(title)) or 80 * s) + 14 * s
    local line = #list .. " Pokemon  ·  " .. tostring(kinds[unlock] or unlock)
    if dex.enabled == false or dex.pristine then line = line .. "  ·  not used in the game yet" end
    K.text("micro", line, fx + tw, fy + 5 * s, PAL.muted)
  end
  fy = fy + 28 * s

  -- something to do first: new Pokemon not in the Pokedex, an empty National list
  -- (the game's own Pokedex stops at No. 386, so new Pokemon are only in it
  -- once these lists are used in the game)
  local newOnes, newMissing = 0, 0
  do
    local onNat = {}
    for _, sid in ipairs(dex.national) do onNat[sid] = true end
    local _, rows = names(S)
    for _, row in ipairs(rows or {}) do
      if tonumber(row.nat) and row.nat > M.GAME_DEX_MAX then
        newOnes = newOnes + 1
        if not onNat[row.id] then newMissing = newMissing + 1 end
      end
    end
  end
  local callout
  if newOnes > 0 and (dex.pristine or dex.enabled == false) then
    callout = { text = "The game's own Pokedex stops at No. " .. M.GAME_DEX_MAX .. ": your new Pokemon aren't in it yet.",
      label = "Put your " .. newOnes .. " new Pokemon in the Pokedex",
      tip = "Uses these lists in the game, with every Pokemon on the National dex",
      run = function()
        dex.pristine, dex.enabled = nil, true
        Dex.addMissing(S, dex.national)
        S.g3DexId = "national"
        dirty("Every Pokemon is in the Pokedex now")
      end }
  elseif newMissing > 0 and #dex.national > 0 then
    callout = { text = newMissing .. " new Pokemon aren't on the National dex.",
      label = "Add " .. newMissing .. " new Pokemon to the National dex", tip = "In National order, among the ones already on it",
      run = function()
        Dex.addMissing(S, dex.national)
        dirty(newMissing .. " Pokemon added to the National dex")
      end }
  elseif not dex.pristine and #dex.national == 0 then
    callout = { text = "The National list is empty: the game keeps its own National order.",
      label = "Fill National with every Pokemon", tip = "Every Pokemon of the project, in the game's National order",
      run = function()
        local n = Dex.fill(S, dex.national, "all")
        S.g3DexId = "national"
        dirty(n .. " Pokemon on the National list")
      end }
  end
  if callout then
    local cw = fw
    K.card(fx, fy, cw, 40 * s, 8 * s)
    love.graphics.setColor(PAL.yellow[1], PAL.yellow[2], PAL.yellow[3], 1)
    love.graphics.rectangle("fill", fx, fy, 4 * s, 40 * s)
    love.graphics.setColor(1, 1, 1, 1)
    local bw = (K.textWidth("micro", callout.label) or 200 * s) + 30 * s
    K.text("micro", K.ellipsize("micro", callout.text, math.max(60 * s, cw - bw - 36 * s)), fx + 14 * s, fy + 13 * s, PAL.text)
    if K.button(fx + cw - bw - 8 * s, fy + 7 * s, bw, 26 * s, callout.label, { kind = "primary", font = "micro", tooltip = callout.tip }) then
      callout.run()
    end
    fy = fy + 48 * s
  elseif dex.pristine then
    K.text("micro", "These are the game's own dexes. The game changes once you edit them.", fx, fy, PAL.muted)
    fy = fy + 20 * s
  end

  -- the tabs
  local page = S.g3DexPage or "list"
  if page == "try" then page = "look"; S.g3DexPage = page end
  do
    local px = fx
    for _, pg in ipairs({ { "list", "Pokemon" }, { "entries", "Entries" }, { "rules", "Rules" }, { "rewards", "Rewards" },
        { "pages", "Pages" }, { "look", "UI" } }) do
      local bw = (K.textWidth("small", pg[2]) or 60 * s) + 36 * s
      if K.button(px, fy, bw, 28 * s, pg[2], { kind = page == pg[1] and "primary" or "ghost", font = "small" }) then
        S.g3DexPage = pg[1]
        page = pg[1]
      end
      px = px + bw + 8 * s
    end
  end
  local Preview = require("Gen3PokedexPreview")
  local dexKey = national and "national" or id
  if page ~= "list" then
    -- the page's settings on the left; on the right the game's own screen,
    -- changing as you go: on Rules and Rewards a test save (starts empty)
    -- with what the game would do; elsewhere every Pokemon caught.
    local top = fy + 40 * s
    local ph = (y + h) - top
    local bench = page == "rules" or page == "rewards"
    local pw = bench and math.min(math.floor(fw * 0.36), 420 * s) or math.min(math.floor(fw * 0.42), 484 * s)
    local sw = fw
    local pv
    if pw >= 250 * s then
      local px = fx + fw - pw
      K.card(px - 10 * s, top - 10 * s, pw + 10 * s, ph + 10 * s, 10 * s)
      if bench then
        local key = "g3BenchScroll"
        local by, v = FormPane.begin(S, key, px, top, pw - 4 * s, ph - 4 * s)
        local bottom, _right
        pv, _right, bottom = Preview.drawScreen(S, App, px, by, v.contentW, ph, { maxScale = 1, title = "TEST SAVE" })
        bottom = Preview.drawBench(S, App, pv, px, bottom + 8 * s, v.contentW) or bottom
        FormPane.finish(S, key, by, bottom, v)
      else
        pv = Preview.drawScreen(S, App, px, top, pw - 4 * s, ph, { maxScale = 2, views = page == "entries", title = "PREVIEW" })
      end
      sw = fw - pw - 30 * s
    end
    if page == "entries" then
      M.drawEntries(S, App, fx, top, sw, ph, list, national)
      return
    end
    local key = "g3DexSettingsScroll"
    FormPane.track(S, key, page .. "|" .. tostring(S.g3LookScope) .. "|" .. id)
    local cy, view = FormPane.begin(S, key, fx, top, sw, ph)
    local bottom
    if page == "look" then
      bottom = M.drawLook(S, App, fx, cy, view.contentW, ph, id, national, dirty)
    elseif page == "pages" then
      bottom = M.drawPages(S, App, fx, cy, view.contentW, ph, id, national, dirty)
    elseif page == "rules" then
      local cw = view.contentW
      -- at a glance
      local r = Dex.rules(p, id) or {}
      local kinds = national and Dex.NATIONAL_LABELS or Dex.UNLOCK_LABELS
      local unlock = national and (dex.nationalUnlock or "game") or (cur.unlock or "always")
      local ms = r.milestones or {}
      local tiles = {
        { tostring(#list), "Pokemon on it" },
        { tostring(kinds[unlock] or unlock), "when the player gets it" },
        { #ms == 0 and "No rewards" or (#ms .. (#ms == 1 and " reward" or " rewards")), "on the way to finishing it" },
      }
      local tw = math.floor((cw - 2 * 10 * s) / 3)
      for i, t in ipairs(tiles) do
        local tx = fx + (i - 1) * (tw + 10 * s)
        K.card(tx, cy, tw, 52 * s, 8 * s)
        K.text("small", K.ellipsize("small", t[1], tw - 20 * s), tx + 10 * s, cy + 8 * s, PAL.text)
        K.text("micro", K.ellipsize("micro", t[2], tw - 20 * s), tx + 10 * s, cy + 30 * s, PAL.muted)
      end
      bottom = cy + 64 * s
      bottom = group(S, "rules.dex", fx, bottom, cw, "Name, region and when the player gets it",
        (national and "" or ((cur.regionId and "has a region" or "no region") .. "  ·  ")) .. tostring(kinds[unlock] or unlock), true,
        function(gx, gy, gw) return M.drawDexSettings(S, App, gx, gy, gw, id, national, cur, dirty) end)
      local bands = #(r.bands or {})
      bottom = group(S, "rules.rating", fx, bottom, cw, "Rating and finishing",
        "counts " .. (r.basis or "caught") .. (r.star and "  ·  trainer card star" or "") .. "  ·  "
          .. (bands > 0 and (bands .. " lines of the professor's") or "the game's own lines"), true,
        function(gx, gy, gw) return M.drawRules(S, App, gx, gy, gw, 100000 * s, id, national, dirty) end)
    else
      bottom = M.drawRewards(S, App, fx, cy, view.contentW, 100000 * s, id, national, dirty)
    end
    FormPane.finish(S, key, cy, bottom or cy, view)
    -- the preview shows what the page is about
    if type(pv) == "table" and pv.ready then
      if page == "look" then
        Preview.followDex(pv, dexKey)
      elseif page == "pages" then
        local sid = (S.g3EntrySp and Dex.position(list, S.g3EntrySp)) and S.g3EntrySp or list[1]
        local row = sid and names(S)[sid]
        if row and row.index then Preview.followEntry(pv, tonumber(row.index), dexKey) end
      end
    end
    return
  end

  -- ready-made lists
  fy = fy + 40 * s
  K.text("small", "Add Pokemon", fx, fy, PAL.heading)
  local bx = fx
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
      local n = Dex.addMissing(S, list)
      dirty(n .. " Pokemon added in National order")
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
  -- the dex itself beside the list (when there's room), changing as Pokemon
  -- are added, moved and taken out
  local pvTake = 0
  do
    local room = fw - (520 * s + 16 * s + sideW) - 30 * s
    if room >= 250 * s then
      local pw = math.min(room, 484 * s)
      local px = fx + fw - pw
      local ph = (y + h) - listY
      K.card(px - 10 * s, listY, pw + 10 * s, ph, 10 * s)
      local pv = Preview.drawScreen(S, App, px, listY + 10 * s, pw - 4 * s, ph - 10 * s, { maxScale = 2, title = "PREVIEW" })
      if type(pv) == "table" and pv.ready then Preview.followDex(pv, dexKey) end
      pvTake = pw + 30 * s
    end
  end
  local listW = math.max(260 * s, math.min(fw - pvTake - sideW - 16 * s, 520 * s))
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
    if K.button(sx, sy, 208 * s, 28 * s, "Its entry", { kind = "ghost", font = "micro", enabled = row ~= nil,
        tooltip = "Its Pokedex text, category, height, weight and footprint (the Entries tab)" }) then
      S.g3EntrySp = sid
      S.g3DexPage = "entries"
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

-- The dex's own settings: its name, region, place in the order and how the
-- player gets it (top of the Rules tab). Returns the bottom.
function M.drawDexSettings(S, App, fx, fy, fw, id, national, cur, dirty)
  local s = K.scale
  local p = S.project
  local dex = Dex.ensure(p)
  local Regions = require("Gen3Regions")
  local regions = Regions.list(p)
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

  return fy + 58 * s
end

-- Rules ---------------------------------------------------------------------

local function speciesName(S, sid)
  local byId = names(S)
  local row = byId[sid]
  return row and tostring(row.name) or sid
end

local function textRow(id, x, y, w, h, value, placeholder, tooltip)
  -- one line; \n in the field is a new line in the game
  local shown = tostring(value or ""):gsub("\n", "\\n")
  local typed = K.textfield(id, x, y, w, h, shown, placeholder, tooltip)
  if typed == shown then return nil end
  return (typed:gsub("\\n", "\n"))
end

function M.drawRules(S, App, x, y, w, h, id, national, dirty)
  local s = K.scale
  local p = S.project
  local dex = Dex.ensure(p)
  local r = Dex.rules(p, id)
  if not r then return end
  local fy = y

  -- what counts
  K.text("small", "Counts as done", x, fy + 6 * s, PAL.heading)
  local bx = x + 150 * s
  for _, opt in ipairs({ { "caught", "Caught" }, { "seen", "Seen" } }) do
    local on = (r.basis or "caught") == opt[1]
    if K.button(bx, fy, 90 * s, 26 * s, opt[2], { kind = on and "primary" or "ghost", font = "micro",
        tooltip = "What finishes this dex, rates it and (unless a reward says otherwise) counts for rewards" }) then
      r.basis = opt[1] ~= "caught" and opt[1] or nil
      dirty()
    end
    bx = bx + 98 * s
  end
  local starOn = r.star == true
  if K.button(bx + 20 * s, fy, 230 * s, 26 * s, starOn and "Trainer card star: yes" or "Trainer card star: no",
      { kind = starOn and "primary" or "ghost", font = "micro",
        tooltip = "Finishing this dex earns a star. The game's own Pokedex stars are replaced by these" }) then
    r.star = not starOn or nil
    dirty()
  end
  fy = fy + 38 * s

  -- not needed
  K.text("small", "Not needed to finish (they still count when caught)", x, fy, PAL.heading)
  fy = fy + 22 * s
  local cx = x
  for i, sid in ipairs(r.skip) do
    local label = speciesName(S, sid) .. "  x"
    local bw = (K.textWidth("micro", label) or 80 * s) + 20 * s
    if cx + bw > x + w - 200 * s then cx = x; fy = fy + 30 * s end
    if K.button(cx, fy, bw, 26 * s, label, { kind = "ghost", font = "micro", tooltip = "Take off this list" }) then
      table.remove(r.skip, i)
      dirty()
      break
    end
    cx = cx + bw + 6 * s
  end
  SpeciesPicker.field(S, { x = cx, y = fy, w = 180 * s, h = 26 * s, current = "", emptyLabel = "Add one...",
    onPick = function(pick)
      for _, v in ipairs(r.skip) do if v == pick then return end end
      r.skip[#r.skip + 1] = pick
      dirty()
    end })
  fy = fy + 40 * s

  -- diploma
  K.text("small", "Diploma words (empty: the game's own, with this dex's name)", x, fy, PAL.heading)
  local dv = textRow("g3_dex_diploma", x, fy + 20 * s, math.min(w - 10 * s, 640 * s), 28 * s, r.diploma, "",
    "{PLAYER} and {DEX} work here. \\n is a new line. Ruby and Sapphire show the dex name only")
  if dv then r.diploma = dv ~= "" and dv or nil; dirty() end
  fy = fy + 62 * s

  -- rating
  K.text("small", "Rating", x, fy, PAL.heading)
  fy = fy + 22 * s
  local rated = dex.rateDex or "here"
  local label = "The dex of the region the player is in"
  if rated == "national" then label = (dex.nationalName or "National") .. " dex"
  elseif rated ~= "here" then
    local d = Dex.find(p, rated)
    label = d and (d.name .. " dex") or label
  end
  K.text("micro", "Rated (all dexes):", x, fy + 7 * s, PAL.muted)
  if K.button(x + 120 * s, fy, 300 * s, 26 * s, label, { kind = "ghost", font = "micro",
      tooltip = "Click to change. Used by the professor, the Rate action and the diploma" }) then
    local order = { "here" }
    for _, d in ipairs(dex.dexes) do order[#order + 1] = d.id end
    order[#order + 1] = "national"
    local at = 1
    for i, v in ipairs(order) do if v == rated then at = i end end
    local nextOne = order[at % #order + 1]
    dex.rateDex = nextOne ~= "here" and nextOne or nil
    dirty()
  end
  local game = dex.rateGame ~= false
  if K.button(x + 430 * s, fy, 300 * s, 26 * s, game and "The game's professor uses these: yes" or "The game's professor uses these: no",
      { kind = game and "primary" or "ghost", font = "micro",
        tooltip = "Oak and his PC (FireRed / LeafGreen), Birch and his PC (Ruby / Sapphire / Emerald), the diploma and the game's 'has them all' checks" }) then
    if game then dex.rateGame = false else dex.rateGame = nil end
    dirty()
  end
  fy = fy + 34 * s
  local byPct = r.bandsBy == "percent"
  K.text("micro", "This dex's lines, from:", x, fy + 7 * s, PAL.muted)
  if K.button(x + 150 * s, fy, 130 * s, 26 * s, byPct and "% of the dex" or "Number caught", { kind = "ghost", font = "micro",
      tooltip = "What the 'from' numbers below are" }) then
    r.bandsBy = not byPct and "percent" or nil
    dirty()
  end
  if K.button(x + 290 * s, fy, 100 * s, 26 * s, "Add line", { kind = "ghost", font = "micro" }) then
    Dex.addBand(S, id)
    dirty()
  end
  fy = fy + 32 * s
  if #r.bands == 0 then
    K.text("micro", "No lines: the game's own lines, fitted to this dex's size.", x, fy + 4 * s, PAL.muted)
    fy = fy + 24 * s
  end
  local rowW = math.min(w - 10 * s, 720 * s)
  for i, band in ipairs(r.bands) do
    if fy > y + h - 80 * s then
      K.text("micro", "(more lines below: make the window taller)", x, fy, PAL.yellow)
      fy = fy + 20 * s
      break
    end
    local at = K.textfield("g3_band_at_" .. i, x, fy, 60 * s, 26 * s, tostring(band.at or ""), byPct and "%" or "no.")
    if at ~= tostring(band.at or "") then band.at = tonumber(at) or band.at; dirty() end
    local tv = textRow("g3_band_text_" .. i, x + 68 * s, fy, rowW - 150 * s, 26 * s, band.text, "What the professor says",
      Dex.PLACEHOLDERS)
    if tv then band.text = tv; dirty() end
    if K.button(x + rowW - 76 * s, fy, 70 * s, 26 * s, "Remove", { kind = "ghost", font = "micro" }) then
      table.remove(r.bands, i)
      dirty()
      break
    end
    fy = fy + 30 * s
  end
  local cv = textRow("g3_band_done", x + 68 * s, fy, rowW - 150 * s, 26 * s, r.completeText, "When it's finished (optional)",
    Dex.PLACEHOLDERS)
  K.text("micro", "Done:", x, fy + 7 * s, PAL.muted)
  if cv then r.completeText = cv ~= "" and cv or nil; dirty() end
  fy = fy + 36 * s
  K.text("micro", ("Any character: EVENTS > Add action > Rate the Pokedex (0x%X), Show the Pokedex diploma (0x%X), Count the Pokedex (0x%X).")
    :format(Dex.SPECIALS.rate, Dex.SPECIALS.diploma, Dex.SPECIALS.count), x, fy, PAL.muted)
  return fy + 24 * s
end

-- Rewards -------------------------------------------------------------------

local function itemLabel(S, idv)
  if not idv then return "Item..." end
  local rec = (S.project.items and S.project.items[idv]) or (S.data and S.data.items and S.data.items[idv])
  return tostring(type(rec) == "table" and rec.name or idv)
end

function M.drawRewards(S, App, x, y, w, h, id, national, dirty)
  local s = K.scale
  local r = Dex.rules(S.project, id)
  if not r then return end
  local fy = y
  K.text("small", "Rewards on the way to finishing this dex", x, fy, PAL.heading)
  if K.button(x + 330 * s, fy - 4 * s, 110 * s, 26 * s, "Add reward", { kind = "primary", font = "micro" }) then
    Dex.addMilestone(S, id)
    dirty()
  end
  fy = fy + 30 * s
  K.text("micro", "At", x, fy, PAL.muted)
  K.text("micro", "Counting", x + 150 * s, fy, PAL.muted)
  K.text("micro", "Item and how many", x + 236 * s, fy, PAL.muted)
  K.text("micro", "Flag", x + 450 * s, fy, PAL.muted)
  K.text("micro", "What the helper says first", x + 540 * s, fy, PAL.muted)
  fy = fy + 18 * s
  if #r.milestones == 0 then
    K.text("small", "None yet.", x, fy + 6 * s, PAL.muted)
    fy = fy + 30 * s
  end
  local textW = math.max(120 * s, math.min(w - 640 * s, 360 * s))
  for i, m in ipairs(r.milestones) do
    if fy > y + h - 90 * s then
      K.text("micro", "(more below: make the window taller)", x, fy, PAL.yellow)
      fy = fy + 20 * s
      break
    end
    local at = K.textfield("g3_ms_at_" .. i, x, fy, 56 * s, 26 * s, tostring(m.at or ""), "no.")
    if at ~= tostring(m.at or "") then m.at = tonumber(at) or m.at; dirty() end
    local pct = m.unit == "percent"
    if K.button(x + 62 * s, fy, 80 * s, 26 * s, pct and "% of dex" or "caught/seen", { kind = "ghost", font = "micro",
        tooltip = "A number of Pokemon, or a share of the ones needed" }) then
      m.unit = not pct and "percent" or nil
      dirty()
    end
    local by = m.by or (r.basis or "caught")
    if K.button(x + 150 * s, fy, 78 * s, 26 * s, by == "seen" and "Seen" or "Caught", { kind = "ghost", font = "micro" }) then
      m.by = by == "seen" and "caught" or "seen"
      dirty()
    end
    if K.button(x + 236 * s, fy, 150 * s, 26 * s, itemLabel(S, m.item), { kind = "ghost", font = "micro",
        tooltip = "No item: only the flag is set" }) then
      require("ItemPicker").open(S, { current = m.item, title = "REWARD ITEM", allowClear = true, clearLabel = "(no item)",
        onPick = function(pick)
          m.item = pick ~= "" and pick or nil
          m.itemIndex = m.item and require("ItemPicker").indexForId(S, m.item) or nil
          dirty()
        end })
    end
    local q = K.textfield("g3_ms_qty_" .. i, x + 392 * s, fy, 50 * s, 26 * s, tostring(m.qty or 1), "1")
    if q ~= tostring(m.qty or 1) then m.qty = math.max(1, math.min(999, math.floor(tonumber(q) or 1))); dirty() end
    local fv = K.textfield("g3_ms_flag_" .. i, x + 450 * s, fy, 82 * s, 26 * s, m.flag and string.format("0x%X", m.flag) or "", "none",
      "Set the moment this is reached, for your own events")
    if fv ~= (m.flag and string.format("0x%X", m.flag) or "") then m.flag = tonumber(fv); dirty() end
    local tv = textRow("g3_ms_text_" .. i, x + 540 * s, fy, textW, 26 * s, m.text, "Your {DEX} POKeDEX has come along nicely!",
      Dex.PLACEHOLDERS)
    if tv then m.text = tv ~= "" and tv or nil; dirty() end
    if K.button(x + 548 * s + textW, fy, 70 * s, 26 * s, "Remove", { kind = "ghost", font = "micro" }) then
      table.remove(r.milestones, i)
      dirty()
      break
    end
    fy = fy + 30 * s
  end
  fy = fy + 10 * s
  K.text("micro", ("Items are handed out by any character with EVENTS > Add action > Hand out Pokedex rewards (0x%X):")
    :format(Dex.SPECIALS.rewards), x, fy, PAL.muted)
  K.text("micro", "every reward reached and not yet given, from every dex the player has. Flags are set as soon as they're reached.",
    x, fy + 16 * s, PAL.muted)
  return fy + 40 * s
end

-- Look ----------------------------------------------------------------------

local colourPick, slider
local function swatch(x, y, size, rgb)
  if not (love and love.graphics and rgb) then return end
  love.graphics.setColor(rgb[1] / 255, rgb[2] / 255, rgb[3] / 255, 1)
  love.graphics.rectangle("fill", x, y, size, size, 4, 4)
  love.graphics.setColor(1, 1, 1, 1)
end

-- A colour to click: the colour wheel opens on it, and the preview follows
-- as you drag. Cancel puts the old one back. `set(hex)` gets "#RRGGBB".
local function hexOf(c)
  return string.format("#%02X%02X%02X", math.floor(c[1] + 0.5), math.floor(c[2] + 0.5), math.floor(c[3] + 0.5))
end
function colourPick(S, x, y, rgb, title, set, tip)
  local s = K.scale
  local size = 28 * s
  if K.button(x, y - 1 * s, size, size, "", { kind = "ghost", tooltip = tip }) then
    local before = rgb and hexOf(rgb) or nil
    require("ColorWheel").open(S, { color = rgb or { 255, 255, 255 }, title = title,
      onChange = function(c) set(hexOf(c)) end,
      onApply = function(c) set(hexOf(c)) end,
      onCancel = function() set(before) end })
  end
  if rgb then
    swatch(x + 4 * s, y + 3 * s, size - 8 * s, rgb)
  else
    K.text("micro", "?", x + 10 * s, y + 6 * s, PAL.muted)
  end
end

-- A bar to drag for 0-100.
function slider(S, key, x, y, w, value, set)
  local s = K.scale
  local t = math.max(0, math.min(1, (tonumber(value) or 0) / 100))
  love.graphics.setColor(PAL.muted[1], PAL.muted[2], PAL.muted[3], 0.45)
  love.graphics.rectangle("fill", x, y + 11 * s, w, 4 * s, 2 * s, 2 * s)
  love.graphics.setColor(PAL.blue and PAL.blue[1] or 0.4, PAL.blue and PAL.blue[2] or 0.6, PAL.blue and PAL.blue[3] or 1, 1)
  love.graphics.rectangle("fill", x, y + 11 * s, w * t, 4 * s, 2 * s, 2 * s)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.circle("fill", x + w * t, y + 13 * s, 7 * s)
  if K.blockClicks then return end
  if K.mouseDown and (S._g3Drag == key or (not S._g3Drag and K.mouseClicked and K.hit(x - 8 * s, y, w + 16 * s, 26 * s))) then
    S._g3Drag = key
    local n = math.floor(math.max(0, math.min(1, ((K.mouseX or x) - x) / math.max(1, w))) * 100 + 0.5)
    set(n)
  elseif not K.mouseDown and S._g3Drag == key then
    S._g3Drag = nil
  end
end

-- Which dex a UI / Pages setting is for: every dex, or just this one.
-- Returns the scope key, whether it's this dex's own, and the bottom.
local function scopeRow(S, x, y, w, id, national, name, changed)
  local s = K.scale
  local scope = S.g3LookScope == "default" and "default" or (national and "national" or id)
  local own = scope ~= "default"
  K.text("small", "Applies to", x, y + 6 * s, PAL.heading)
  local bx = x + 100 * s
  for _, opt in ipairs({ { "default", "Every dex" }, { "dex", "Just " .. tostring(name) } }) do
    local on = (opt[1] == "default") == not own
    local bw = (K.textWidth("micro", opt[2]) or 90 * s) + 28 * s
    if K.button(bx, y, bw, 26 * s, opt[2], { kind = on and "primary" or "ghost", font = "micro",
        tooltip = opt[1] == "dex" and "Only what this dex changes; the rest comes from \"Every dex\"" or "Every dex starts from this" }) then
      S.g3LookScope = opt[1] == "default" and "default" or nil
      own = opt[1] ~= "default"
    end
    bx = bx + bw + 4 * s
  end
  local note = own and (changed > 0 and (tostring(name) .. " changes " .. changed .. (changed == 1 and " thing" or " things")) or "nothing of its own yet")
    or "changes here show in every dex"
  K.text("micro", K.ellipsize("micro", note, math.max(20 * s, x + w - bx - 12 * s)), bx + 12 * s, y + 7 * s, PAL.muted)
  return scope, own, y + 40 * s
end

-- How many things a look / pages setting sets of its own.
local function countSet(t)
  local n = 0
  for k, v in pairs(t or {}) do
    if type(v) == "table" then n = n + countSet(v) elseif v ~= nil then n = n + 1 end
  end
  return n
end

-- With the other game's region loaded: which game's Pokedex screens to use.
-- Returns the bottom.
local function styleRow(S, x, y, w, dirty)
  local s = K.scale
  local p = S.project
  if not Dex.otherLoaded(p) then return y end
  local fam = Dex.family(p)
  K.text("small", "Screens", x, y + 6 * s, PAL.heading)
  local bx = x + 100 * s
  for _, opt in ipairs({ { "frlg", "FireRed / LeafGreen" }, { "rse", "Ruby / Sapphire / Emerald" } }) do
    local bw = (K.textWidth("micro", opt[2]) or 120 * s) + 28 * s
    if K.button(bx, y, bw, 26 * s, opt[2], { kind = fam == opt[1] and "primary" or "ghost", font = "micro",
        tooltip = opt[1] == Dex.hostFamily(p) and "This game's own Pokedex screens"
          or "The other game's screens, drawn from its files on the player's machine (its region is loaded)" }) then
      if fam ~= opt[1] then Dex.setStyle(p, opt[1]); dirty("Pokedex screens: " .. opt[2]) end
      fam = opt[1]
    end
    bx = bx + bw + 4 * s
  end
  if fam ~= Dex.hostFamily(p) then
    K.text("micro", K.ellipsize("micro", "In the game: when the player has " .. (fam == "rse" and "Emerald" or "FireRed or LeafGreen")
      .. " imported (as the region needs); otherwise the game's own.", math.max(20 * s, x + w - bx - 12 * s)), bx + 12 * s, y + 7 * s, PAL.muted)
  end
  return y + 40 * s
end
M.styleRow = styleRow

function M.drawLook(S, App, x, y, w, h, id, national, dirty)
  local s = K.scale
  local p = S.project
  local fam = Dex.family(p)
  y = styleRow(S, x, y, w, dirty)
  local dname = national and (Dex.ensure(p).nationalName or "National") or ((Dex.find(p, id) or {}).name or id)
  local ownScope = national and "national" or id
  local mine = Dex.look(p, ownScope)
  local scope, own, fy = scopeRow(S, x, y, w, id, national, dname, countSet(mine))
  local lk = Dex.look(p, scope)
  local def = Dex.look(p, "default")
  if not lk then return fy end

  -- before / after the National dex: the colours and pictures of each
  local stage = national and "after" or (S.g3DexStage == "before" and "before" or "after")
  K.text("small", "Stage", x, fy + 6 * s, PAL.heading)
  local bx = x + 100 * s
  for _, opt in ipairs({ { "before", "Before National" }, { "after", "After National" } }) do
    local bw = (K.textWidth("micro", opt[2]) or 100 * s) + 28 * s
    local can = not (national and opt[1] == "before")
    if K.button(bx, fy, bw, 26 * s, opt[2], { kind = stage == opt[1] and "primary" or "ghost", font = "micro", enabled = can,
        tooltip = not can and "The National dex only opens once the player has it"
          or (opt[1] == "before" and "Colours and pictures before the player has the National dex"
          or "Colours and pictures once the player has it (the game switches to its National colours then)") }) then
      S.g3DexStage = opt[1]
      stage = opt[1]
    end
    bx = bx + bw + 4 * s
  end
  K.text("micro", K.ellipsize("micro", "Colours and pictures are set for each. The preview shows the one picked.",
    math.max(20 * s, x + w - bx - 12 * s)), bx + 12 * s, fy + 7 * s, PAL.muted)
  fy = fy + 40 * s
  if stage == "after" then
    -- what it looks like underneath: the game's National colours, or a dex's own
    local st = Dex.lookStage(p, scope, "after")
    local dexes = Dex.ensure(p).dexes or {}
    -- which look it starts from: the game's National one, or a regional dex's
    local ids, labels = { "game" }, { game = "Game's National look" }
    for _, d in ipairs(dexes) do
      ids[#ids + 1] = "dex:" .. tostring(d.id)
      labels["dex:" .. tostring(d.id)] = tostring(d.name) .. " dex"
    end
    local cur = (st.regional and st.from and labels["dex:" .. tostring(st.from)]) and ("dex:" .. tostring(st.from)) or "game"
    K.text("small", "National Dex Template", x, fy + 6 * s, PAL.heading)
    require("ChoicePicker").field(S, { x = x + 200 * s, y = fy, w = math.min(300 * s, math.max(160 * s, w - 200 * s)), h = 26 * s,
      ids = ids, labels = labels, current = cur, title = "NATIONAL DEX TEMPLATE",
      tooltip = "What it looks like once the player has the National dex: the game's National look, or a regional dex's (its colours underneath, its tint, swaps and pictures). Change it after as you like",
      onPick = function(id)
        if id == "game" then
          Dex.clearStage(p, scope)
          dirty("After National: the game's National look")
        else
          local fromId = id:sub(5)
          local d = Dex.find(p, fromId)
          Dex.copyStage(p, scope, fromId)
          dirty("After National: copied from the " .. tostring(d and d.name or fromId) .. " dex")
        end
      end })
    fy = fy + 40 * s
  end
  local defLk = def
  lk = Dex.lookStage(p, scope, stage)
  def = (scope == "default") and lk or Dex.lookStage(p, "default", stage)
  lk.swaps = type(lk.swaps) == "table" and lk.swaps or {}

  -- colours
  local swaps = #lk.swaps
  fy = group(S, "look.colour", x, fy, w, "Colours",
    ((lk.tint and (lk.tint .. " at " .. tostring(lk.tintAmount or 0) .. "%")) or (own and def.tint and "the default's tint") or "no tint")
      .. "  ·  " .. (swaps == 0 and "no swaps" or (swaps .. (swaps == 1 and " swap" or " swaps"))), true,
    function(gx, gy, gw)
      -- the tint: click the colour to pick it, drag for how strong
      K.text("micro", "Tint", gx, gy + 7 * s, PAL.text)
      local tintShown = lk.tint or (own and def.tint) or nil
      colourPick(S, gx + 60 * s, gy, Dex.hex(tintShown), "TINT", function(hex) lk.tint = hex; dirty() end,
        "Click to choose the colour")
      local tv = K.textfield("g3_look_tint", gx + 98 * s, gy, 96 * s, 26 * s, lk.tint or "", own and (def.tint or "default") or "#RRGGBB",
        "Or type it, as #RRGGBB")
      if tv ~= (lk.tint or "") then lk.tint = tv ~= "" and tv or nil; dirty() end
      if Dex.hex(lk.tint) == nil and (lk.tint or "") ~= "" then K.text("micro", "Use #RRGGBB", gx + 200 * s, gy + 7 * s, PAL.yellow) end
      gy = gy + 34 * s
      K.text("micro", "Strength", gx, gy + 7 * s, PAL.text)
      local amount = lk.tintAmount or (own and def.tintAmount) or 0
      local sw2 = math.max(120 * s, math.min(gw - 150 * s, 360 * s))
      slider(S, "g3_look_amount_drag", gx + 60 * s, gy, sw2, amount, function(n)
        if n ~= lk.tintAmount then lk.tintAmount = n; dirty() end
      end)
      local amt = K.textfield("g3_look_amount", gx + 70 * s + sw2, gy, 54 * s, 26 * s, lk.tintAmount and tostring(lk.tintAmount) or "",
        own and tostring(def.tintAmount or 0) or "0", "0 = the game's colours, 100 = fully this colour")
      if amt ~= (lk.tintAmount and tostring(lk.tintAmount) or "") then
        local n = tonumber(amt)
        lk.tintAmount = n and math.max(0, math.min(100, math.floor(n))) or nil
        dirty()
      end
      K.text("micro", "%", gx + 128 * s + sw2, gy + 7 * s, PAL.muted)
      gy = gy + 40 * s
      -- colour swaps: an exact colour of the game's art becomes another
      K.text("micro", "Swap a colour of the game's art for another (up to 8)", gx, gy + 6 * s, PAL.text)
      if K.button(gx + gw - 90 * s, gy, 90 * s, 24 * s, "Add swap", { kind = "ghost", font = "micro", enabled = #lk.swaps < 8,
          tooltip = "Up to 8. An exact colour of the art becomes another" }) then
        lk.swaps[#lk.swaps + 1] = { from = "#FFFFFF", to = "#FFFFFF" }
        dirty()
      end
      gy = gy + 30 * s
      if #lk.swaps == 0 then
        K.text("micro", own and (#(def.swaps or {}) > 0 and "None of its own: the default's swaps." or "None.") or "None.", gx, gy, PAL.muted)
        gy = gy + 20 * s
      end
      for i, sw in ipairs(lk.swaps) do
        colourPick(S, gx, gy, Dex.hex(sw.from), "SWAP THIS COLOUR", function(hex) sw.from = hex; dirty() end,
          "The colour in the game's art (export the art to see its exact colours)")
        local f = K.textfield("g3_look_from_" .. i, gx + 36 * s, gy, 86 * s, 26 * s, sw.from or "", "#from")
        if f ~= (sw.from or "") then sw.from = f; dirty() end
        K.text("small", "->", gx + 130 * s, gy + 4 * s, PAL.muted)
        colourPick(S, gx + 154 * s, gy, Dex.hex(sw.to), "FOR THIS ONE", function(hex) sw.to = hex; dirty() end, "Click to choose the new colour")
        local t = K.textfield("g3_look_to_" .. i, gx + 190 * s, gy, 86 * s, 26 * s, sw.to or "", "#to")
        if t ~= (sw.to or "") then sw.to = t; dirty() end
        if K.button(gx + 286 * s, gy, 70 * s, 26 * s, "Remove", { kind = "ghost", font = "micro" }) then
          table.remove(lk.swaps, i)
          dirty()
          break
        end
        gy = gy + 30 * s
      end
      return gy
    end)
  if #lk.swaps == 0 then lk.swaps = nil end
  local stageLk, stageDef = lk, def
  lk, def = Dex.look(p, scope), defLk

  -- words
  local words = countSet(lk.words)
  fy = group(S, "look.words", x, fy, w, "Words", words == 0 and ("what the screens say: " .. (own and "the default's" or "the game's"))
    or (words .. " changed"), false,
    function(gx, gy, gw)
      K.text("micro", "Blank: " .. (own and "the default" or "the game's") .. ".", gx, gy, PAL.muted)
      gy = gy + 20 * s
      for _, wd in ipairs(Dex.WORDS) do
        if Dex.shown(p, wd.games) then
        K.text("micro", wd.label, gx, gy + 2 * s, PAL.text)
        local hint = own and def.words[wd.key] or wd.hint
        local v = K.textfield("g3_look_word_" .. wd.key, gx + 170 * s, gy, math.max(120 * s, gw - 170 * s), 26 * s, lk.words[wd.key] or "", hint)
        if v ~= (lk.words[wd.key] or "") then lk.words[wd.key] = v ~= "" and v or nil; dirty() end
        gy = gy + 32 * s
        end
      end
      return gy
    end)

  -- numbers, the list and the entry card
  local toggles = 0
  for _, t in ipairs(Dex.TOGGLES) do if lk[t.key] ~= nil then toggles = toggles + 1 end end
  fy = group(S, "look.list", x, fy, w, "Numbers, list and entry card", toggles == 0 and "as usual" or (toggles .. " changed"), false,
    function(gx, gy, gw)
      for _, t in ipairs(Dex.TOGGLES) do
        if Dex.shown(p, t.games) then
        K.text("micro", (t.label:gsub("%s*%(FR/LG%)", "")), gx, gy + 7 * s, PAL.text)
        local v = lk[t.key]
        local label
        if v == nil then
          local fallback
          if own then fallback = def[t.key] end
          if fallback == nil then fallback = Dex.TOGGLE_DEFAULTS[t.key] end
          label = (own and "Default: " or "") .. tostring(t.labels[fallback])
        else
          label = tostring(t.labels[v])
        end
        if K.button(gx + 200 * s, gy, 180 * s, 26 * s, label, { kind = v == nil and "ghost" or "primary", font = "micro",
            tooltip = "Click to change" }) then
          -- cycle: (default) -> each value -> (default)
          local order = {}
          if own then order[#order + 1] = "nil" end
          for _, val in ipairs(t.values) do order[#order + 1] = val end
          local at = 0
          for i, val in ipairs(order) do
            if (val == "nil" and v == nil) or val == v then at = i end
          end
          if not own and v == nil then
            for i, val in ipairs(order) do if val == Dex.TOGGLE_DEFAULTS[t.key] then at = i end end
          end
          local nextOne = order[at % #order + 1]
          if nextOne == "nil" then lk[t.key] = nil else lk[t.key] = nextOne end
          if not own and lk[t.key] == Dex.TOGGLE_DEFAULTS[t.key] then lk[t.key] = nil end
          dirty()
        end
        gy = gy + 32 * s
        end
      end
      return gy
    end)

  -- pictures of your own (for the stage picked)
  lk, def = stageLk, stageDef
  local arts = 0
  for k in pairs(lk.art) do if (Dex.ART_FAMILY[k] or fam) == fam then arts = arts + 1 end end
  fy = group(S, "look.art", x, fy, w, "Pictures", arts == 0 and "the game's art" or (arts .. " of your own"), false,
    function(gx, gy, gw)
      K.text("micro", "Export the game's picture to draw over it, then Pick PNG to use yours.", gx, gy, PAL.muted)
      gy = gy + 22 * s
      for _, piece in ipairs(Dex.ART) do
        if (Dex.ART_FAMILY[piece.key] or fam) == fam then
        local cur = lk.art[piece.key]
        local inherited = own and not cur and def.art[piece.key]
        K.text("micro", piece.label, gx, gy + 2 * s, PAL.text)
        K.text("micro", cur and cur:match("[^/]+$") or (inherited and ("default: " .. inherited:match("[^/]+$"))) or "The game's art", gx, gy + 16 * s,
          cur and PAL.heading or PAL.muted)
        local src = (require("Gen3PokedexPreview").ART_SOURCE or {})[piece.key]
        local pv = S.g3DexPreview
        local here = type(pv) == "table" and pv.ready and src and pv.family == src.family
        if K.button(gx + gw - 300 * s, gy + 2 * s, 124 * s, 26 * s, "Export game art", { kind = "ghost", font = "micro", enabled = here,
            tooltip = here and "Saves the game's picture as a PNG in the mod's gen3-export folder, to draw over. Pick PNG brings it back"
              or ("That picture is " .. ((src and src.family == "rse") and "Ruby / Sapphire / Emerald's" or "FireRed / LeafGreen's")) }) then
          local dest, err = require("Gen3PokedexPreview").exportArt(S, piece.key)
          S.status = dest and ("Saved the game's picture: " .. dest) or ("Couldn't export it: " .. tostring(err))
        end
        if K.button(gx + gw - 170 * s, gy + 2 * s, 80 * s, 26 * s, "Pick PNG", { kind = "ghost", font = "micro", tooltip = piece.size }) then
          App.pickFile(piece.label .. " (" .. piece.size .. ")", "PNG (*.png)|*.png", function(picked)
            local rel, err = Dex.importArt(S, scope, piece.key, picked, stage)
            if rel then dirty("Art added: " .. rel) else S.status = tostring(err) end
          end)
        end
        if K.button(gx + gw - 84 * s, gy + 2 * s, 80 * s, 26 * s, "Clear", { kind = "ghost", font = "micro", enabled = cur ~= nil,
            tooltip = own and "Back to the default" or "Back to the game's art" }) then
          lk.art[piece.key] = nil
          dirty()
        end
        gy = gy + 36 * s
        end
      end
      return gy
    end)
  return fy
end

-- Entry pages ----------------------------------------------------------------

function M.drawPages(S, App, x, y, w, h, id, national, dirty)
  local s = K.scale
  local p = S.project
  local dname = national and (Dex.ensure(p).nationalName or "National") or ((Dex.find(p, id) or {}).name or id)
  local mine = Dex.pages(p, national and "national" or id)
  local fam = Dex.family(p)
  local scope, own, fy = scopeRow(S, x, y, w, id, national, dname, mine and (countSet(mine.show) + countSet(mine.on) + countSet(mine.words)) or 0)
  local pg = Dex.pages(p, scope)
  local def = Dex.pages(p, "default")
  if not pg then return fy end
  K.text("micro", fam == "rse" and "Extra pages after the entry: Select on the INFO page opens them."
    or "Extra pages after the entry: A goes on from the game's two pages.", x, fy - 8 * s, PAL.muted)
  fy = fy + 14 * s

  -- a setting's value here, or what it falls back to
  local function showOf(item)
    local v = pg.show[item.key]
    if v then return v, false end
    if own and def.show[item.key] then return def.show[item.key], true end
    return item.default, true
  end
  local function pageOn(key)
    local v = pg.on[key]
    if v ~= nil then return v, false end
    if own and def.on[key] ~= nil then return def.on[key], true end
    return true, true
  end
  local function flip(key, on, inherited)
    -- this dex: its own opposite of the default, then back to the default
    if own then
      if inherited then pg.on[key] = not on else pg.on[key] = nil end
    elseif on then
      pg.on[key] = false
    else
      pg.on[key] = nil
    end
    dirty()
  end

  for _, page in ipairs(Dex.PAGES) do
    local on, inherited = pageOn(page.key)
    local summary = on and "shown" or "off"
    if on then
      local n = {}
      for _, item in ipairs(page.items) do
        if Dex.shown(p, item.games) then
          local v = showOf(item)
          n[v] = (n[v] or 0) + 1
        end
      end
      for _, mode in ipairs(Dex.SHOWS) do
        if n[mode] then summary = summary .. "  ·  " .. n[mode] .. " " .. tostring(Dex.SHOW_LABELS[mode]):lower() end
      end
    end
    if own and inherited then summary = summary .. "  (default)" end
    fy = group(S, "pages." .. page.key, x, fy, w, page.label, summary, false,
      function(gx, gy, gw)
        K.text("micro", "This page", gx, gy + 6 * s, PAL.text)
        local label = (on and "Shown" or "Off") .. (own and inherited and " (default)" or "")
        if K.button(gx + 200 * s, gy, 150 * s, 26 * s, label, { kind = inherited and "ghost" or "primary", font = "micro",
            tooltip = own and "Click: this dex's own setting; again: back to the default" or "Click to change" }) then
          flip(page.key, on, inherited)
        end
        gy = gy + 34 * s
        if on then
          K.text("micro", "When each part shows:", gx, gy, PAL.muted)
          gy = gy + 20 * s
          for _, item in ipairs(page.items) do
            if Dex.shown(p, item.games) then
            local v, fallback = showOf(item)
            K.text("micro", item.label, gx, gy + 6 * s, PAL.text)
            local hx = gx + 200 * s
            for _, mode in ipairs(Dex.SHOWS) do
              local bw = (K.textWidth("micro", Dex.SHOW_LABELS[mode]) or 70 * s) + 18 * s
              local picked = v == mode
              if K.button(hx, gy, bw, 24 * s, Dex.SHOW_LABELS[mode], { kind = picked and (fallback and "ghost" or "primary") or "ghost",
                  font = "micro", glow = picked and fallback and 0.4 or nil,
                  tooltip = picked and fallback and (own and "From the default" or "The usual setting") or nil }) then
                if own and pg.show[item.key] == mode then pg.show[item.key] = nil
                else pg.show[item.key] = mode end
                if not own and pg.show[item.key] == item.default then pg.show[item.key] = nil end
                dirty()
              end
              hx = hx + bw + 4 * s
            end
            gy = gy + 28 * s
            end
          end
        end
        return gy
      end)
  end

  -- wording and the R/S/E hint
  local words = countSet(pg.words)
  fy = group(S, "pages.words", x, fy, w, "Words", words == 0 and (own and "the default's" or "as usual") or (words .. " changed"), false,
    function(gx, gy, gw)
      K.text("micro", "Blank: " .. (own and "the default" or "the usual") .. ".", gx, gy, PAL.muted)
      gy = gy + 20 * s
      for _, wd in ipairs(Dex.PAGE_WORDS) do
        if Dex.shown(p, wd.games) then
          K.text("micro", wd.label, gx, gy + 6 * s, PAL.text)
          local hint = own and def.words[wd.key] or wd.hint
          local v = K.textfield("g3_pages_word_" .. wd.key, gx + 170 * s, gy, math.max(120 * s, gw - 170 * s), 26 * s, pg.words[wd.key] or "", hint)
          if v ~= (pg.words[wd.key] or "") then pg.words[wd.key] = v ~= "" and v or nil; dirty() end
          gy = gy + 30 * s
        end
      end
      if fam == "rse" then
        local hintOn, hintInherited = pageOn("hint")
        K.text("micro", "The hint on the INFO page", gx, gy + 6 * s, PAL.text)
        if K.button(gx + 250 * s, gy, 150 * s, 26 * s, (hintOn and "Shown" or "Off") .. (own and hintInherited and " (default)" or ""),
            { kind = hintInherited and "ghost" or "primary", font = "micro" }) then
          flip("hint", hintOn, hintInherited)
        end
        gy = gy + 30 * s
      end
      return gy
    end)
  return fy
end

-- Entries: each Pokemon's category, height, weight and description ----------
-- (the game's entry page; moved here from the Pokemon tab)

function M.drawEntries(S, App, x, y, w, h, list, national)
  local s = K.scale
  local Prints = require("Gen3Footprints")
  local byId = names(S)
  local listW = math.min(250 * s, math.floor(w * 0.4))
  local find = K.textfield("g3_entry_find", x, y, listW, 26 * s, S.g3EntryFind or "", "find a Pokemon")
  if find ~= S.g3EntryFind then S.g3EntryFind = find; S.g3EntryOffset = 0 end
  local q = (S.g3EntryFind or ""):lower()
  -- which ones: all, the new ones, or the ones without a footprint yet
  local show = S.g3EntryShow == "new" and "new" or S.g3EntryShow == "noprint" and "noprint" or "all"
  do
    local bx = x
    for _, opt in ipairs({ { "all", "All" }, { "new", "New only" }, { "noprint", "No footprint" } }) do
      local bw = (K.textWidth("micro", opt[2]) or 50 * s) + 16 * s
      if K.button(bx, y + 32 * s, bw, 22 * s, opt[2], { kind = show == opt[1] and "primary" or "ghost", font = "micro",
          tooltip = opt[1] == "new" and ("Pokemon past No. " .. M.GAME_DEX_MAX)
            or opt[1] == "noprint" and "New Pokemon with no print chosen yet (they have none of their own)" or nil }) then
        S.g3EntryShow = opt[1]; show = opt[1]; S.g3EntryOffset = 0
      end
      bx = bx + bw + 4 * s
    end
  end
  local rows = {}
  for i, sid in ipairs(list) do
    local row = byId[sid]
    local keep = row and (q == "" or (sid .. " " .. tostring(row.name)):lower():find(q, 1, true))
    if keep and show == "new" then keep = tonumber(row.nat) and row.nat > M.GAME_DEX_MAX end
    if keep and show == "noprint" then
      local index = tonumber(row.index)
      local cur = index and Prints.current(S, index)
      keep = cur and cur.kind == "game" and index > Prints.GAME_LAST
    end
    if keep then rows[#rows + 1] = i end
  end
  local listY = y + 62 * s
  local listH = math.max(80 * s, (y + h) - listY)
  K.card(x, listY, listW, listH, 10 * s)
  local rowH = 26 * s
  local perPage = math.max(1, math.floor((listH - 12 * s) / rowH))
  S.g3EntryOffset = K.scroll(x + 6 * s, listY + 6 * s, listW - 12 * s, listH - 12 * s, S.g3EntryOffset or 0, #rows, perPage, nil, "g3EntryOffset")
  local rowW = K.scrollInnerWidth(listW - 12 * s)
  local first = math.floor(S.g3EntryOffset or 0)
  local Pokemon = require("Pokemon")
  if not (S.g3EntrySp and byId[S.g3EntrySp]) then S.g3EntrySp = list[rows[1] or 1] end
  for r = 1, perPage do
    local i = rows[first + r]
    if not i then break end
    local sid = list[i]
    local ry = listY + 6 * s + (r - 1) * rowH
    if K.row(x + 6 * s, ry, rowW, rowH - 2 * s, S.g3EntrySp == sid, nil, 5 * s) then
      if S.g3EntrySp ~= sid then S.g3FootprintOpen = nil end
      S.g3EntrySp = sid
    end
    K.text("mono", string.format("%03d", i), x + 14 * s, ry + 5 * s, PAL.muted)
    K.text("small", K.ellipsize("small", tostring(byId[sid].name), rowW - 90 * s), x + 56 * s, ry + 4 * s, PAL.text)
    -- its footprint, at a glance
    local index = tonumber(byId[sid].index)
    if index then Prints.thumb(S, index, x + 6 * s + rowW - 26 * s, ry + 2 * s, 20 * s) end
  end
  if #list == 0 then K.text("micro", "No Pokemon on this dex yet.", x + 14 * s, listY + 12 * s, PAL.muted) end

  -- the entry: everything about one Pokemon on one card
  local fx = x + listW + 16 * s
  local fw = math.max(200 * s, (x + w) - fx)
  local sid = S.g3EntrySp
  local mon = sid and Pokemon.resolveMon and Pokemon.resolveMon(S, sid) or nil
  if not mon then
    K.text("small", "Pick a Pokemon on the left.", fx, y + 4 * s, PAL.muted)
    return
  end
  local paneKey = "g3EntryScroll"
  FormPane.track(S, paneKey, tostring(sid))
  local ey, pane = FormPane.begin(S, paneKey, fx, y, fw, h)
  fw = pane.contentW
  local at = 0
  for i, v in ipairs(list) do if v == sid then at = i end end
  K.text("small", tostring(byId[sid] and byId[sid].name or sid), fx, ey + 2 * s, PAL.heading)
  K.text("micro", (national and "National" or "This dex's") .. " No. " .. at .. "  ·  the same entry on every dex", fx, ey + 24 * s, PAL.muted)
  local function mutate()
    local rec = Pokemon.ensureOwned(S, sid)
    mon = rec or mon
    return mon
  end
  local before = mon.dexEntry
  local fy = require("Gen3ContentForms").dex(S, mon, function() App.markDirty(); return mutate() end, App, fx, ey + 48 * s, fw, 30 * s, s)
  if mon.dexEntry ~= before then App.markDirty() end
  local index = tonumber(mon.index)
  -- the preview follows the Pokemon picked here (Seen / Caught are on the preview)
  local p = S.g3DexPreview
  local view = S.g3EntryView == "seen" and "seen" or "caught"
  local dexKey = national and "national" or S.g3DexId
  local want = tostring(sid) .. "|" .. view .. "|" .. tostring(dexKey)
  if type(p) == "table" and p.ready and index and p.entryFor ~= want then
    p.entryFor = want
    require("Gen3PokedexPreview").showEntry(p, index, view, dexKey)
  end
  -- the footprint: one line, or the picker when it's being changed
  local by = (fy or (ey + 200 * s)) + 16 * s
  local bottom
  if S.g3FootprintOpen == sid then
    bottom = Prints.drawPicker(S, App, index, fx, by, fw, s, function() S.g3FootprintOpen = nil end)
  else
    bottom = Prints.drawRow(S, App, index, fx, by, fw, s, function() S.g3FootprintOpen = sid end)
  end
  FormPane.finish(S, paneKey, ey, bottom, pane)
end

return M
