-- GFX > Blocks > Sheet (Gen3BlockSheet): a tileset's blocks exported as one
-- picture, edited, and imported back. Against the game's own cache, no ROM.
-- Plain LuaJIT, no LOVE. Run from the repository root:
--   POKEPORT_RECOMP=<runtime checkout> POKEPORT_GEN3_CACHE=<folder holding
--   data/generated/gba, e.g. %APPDATA%/LOVE/pokemon-love2d/firered>
--   luajit tests/content-editor/test_gen3_block_sheet.lua
local RUNTIME = assert(os.getenv("POKEPORT_RECOMP"), "Set POKEPORT_RECOMP")
local CACHE = assert(os.getenv("POKEPORT_GEN3_CACHE"), "Set POKEPORT_GEN3_CACHE")
package.path = "tools/content-editor/?.lua;tools/save-editor/?.lua;" .. RUNTIME .. "/?.lua;"
  .. RUNTIME .. "/?/init.lua;" .. package.path

local Blocks = require("Gen3Blocks")
local Sheet = require("Gen3BlockSheet")

local function read(rel)
  local f = io.open(CACHE .. "/" .. rel, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local shared = {}
local function fresh()
  return { project = {}, data = { _gen3Read = read, _g3Packs = shared } }
end
local PAIR = "pallet_outdoor"

local pass, fail = 0, 0
local function run(name, fn)
  local ok, err = pcall(fn)
  if ok then pass = pass + 1; print("ok    " .. name)
  else fail = fail + 1; print("FAIL  " .. name .. "\n      " .. tostring(err)) end
end

-- The sheet as a picture an image editor would hand back, `extraRows` rows of
-- empty cells added underneath.
local function picture(S, pair, extraRows)
  local rgba, info = assert(Blocks.sheetRgba(S, pair))
  local px = { rgba:byte(1, 4096) }
  for i = 4097, #rgba, 4096 do
    local chunk = { rgba:byte(i, math.min(#rgba, i + 4095)) }
    for k = 1, #chunk do px[#px + 1] = chunk[k] end
  end
  local h = info.height + (extraRows or 0) * 16
  for i = #px + 1, info.width * h * 4 do px[i] = 0 end
  return { w = info.width, h = h, px = px }, info
end
local function set(pic, x, y, c)
  local i = (y * pic.w + x) * 4
  if c then pic.px[i + 1], pic.px[i + 2], pic.px[i + 3], pic.px[i + 4] = c[1], c[2], c[3], 255
  else pic.px[i + 1], pic.px[i + 2], pic.px[i + 3], pic.px[i + 4] = 0, 0, 0, 0 end
end
local function get(pic, x, y)
  local i = (y * pic.w + x) * 4
  return pic.px[i + 1], pic.px[i + 2], pic.px[i + 3], pic.px[i + 4]
end
local function cell(info, mid) return (mid % info.columns) * 16, math.floor(mid / info.columns) * 16 end
-- How many pixels of the tileset, as it is now, differ from a picture.
local function mismatches(S, pair, pic)
  local now = picture(S, pair)
  local n = 0
  for i = 0, math.min(now.w * now.h, pic.w * pic.h) - 1 do
    local a, b = now.px[i * 4 + 4], pic.px[i * 4 + 4]
    if (a >= 128) ~= (b >= 128) then
      -- see-through shows the backdrop colour once the cell is a block
      local back = Blocks.pack(S, pair).rgb[0][0]
      local j = a >= 128 and now.px or pic.px
      if math.abs(j[i * 4 + 1] - back[1]) > 3 or math.abs(j[i * 4 + 2] - back[2]) > 3
          or math.abs(j[i * 4 + 3] - back[3]) > 3 then n = n + 1 end
    elseif a >= 128 then
      for k = 1, 3 do
        if math.abs(now.px[i * 4 + k] - pic.px[i * 4 + k]) > Sheet.TOLERANCE then n = n + 1 break end
      end
    end
  end
  return n
end
local function count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end return n end
-- A game block whose corner `q` has a bottom tile only, and a colour of that
-- tile's palette the pixel at its top-left doesn't already show.
local function plainCorner(S, pair)
  local pack = Blocks.pack(S, pair)
  for _, mid in ipairs(pack.mids) do
    local def = Blocks.gameDefinition(S, pair, mid)
    if def.slots[1].tile and not def.slots[5].tile then
      local px = Blocks.tilePixels(S, pair, def.slots[1].tile)
      local s = def.slots[1]
      local at = px[(s.vflip and 7 or 0) * 8 + (s.hflip and 7 or 0) + 1]
      for c = 1, 15 do
        local col, was = pack.rgb[s.pal][c], pack.rgb[s.pal][at]
        if c ~= at and col and (at == 0 or math.abs(col[1] - was[1]) + math.abs(col[2] - was[2]) + math.abs(col[3] - was[3]) > 24) then
          local clash = false -- not the backdrop colour: that means see-through
          local back = pack.rgb[0][0]
          if math.abs(col[1] - back[1]) <= 3 and math.abs(col[2] - back[2]) <= 3 and math.abs(col[3] - back[3]) <= 3 then clash = true end
          if not clash then return mid, def, c, col end
        end
      end
    end
  end
  error("no plain corner found")
end

run("an untouched sheet imports as no change", function()
  for _, pair in ipairs({ "pallet_outdoor", "player_house" }) do
    local S = fresh()
    local pic = picture(S, pair)
    local plan = assert(Sheet.plan(S, pair, pic))
    assert(#plan.blocks == 0 and #plan.skipped == 0, pair .. ": " .. Sheet.describe(plan))
    local done, why = Sheet.import(S, pair, pic)
    assert(not done and why:find("Nothing changed"), tostring(why))
    assert(S.project.gen3Blocks == nil and S.project.gen3Tiles == nil)
  end
end)

run("a pixel repainted in the tile's own palette comes back exactly", function()
  local S = fresh()
  local pic, info = picture(S, PAIR)
  local mid, def, c, col = plainCorner(S, PAIR)
  local x, y = cell(info, mid)
  set(pic, x, y, col)
  local plan = assert(Sheet.import(S, PAIR, pic))
  assert(plan.changed == 1 and plan.added == 0 and plan.approx == 0 and plan.tiles == 1, Sheet.describe(plan))
  local now, edited, isNew = Blocks.definition(S, PAIR, mid)
  assert(edited and not isNew)
  assert(Blocks.isCustom(now.slots[1].tile) and now.slots[1].pal == def.slots[1].pal)
  local t = Blocks.customTile(S.project, PAIR, now.slots[1].tile)
  assert(t.base == def.slots[1].tile, "painted over the game's tile, not a copy of it")
  assert(Blocks.paintedCount(S.project, PAIR, now.slots[1].tile) == 1, "only the changed pixel is stored")
  for i = 2, 8 do assert(now.slots[i].tile == def.slots[i].tile, "other slots untouched") end
  assert(mismatches(S, PAIR, pic) == 0)
  assert(#Blocks.problems(S, PAIR, mid) == 0, "the game can draw it")
end)

run("a colour no palette of the block has takes the nearest one, and is counted", function()
  local S = fresh()
  local pic, info = picture(S, PAIR)
  local mid = plainCorner(S, PAIR)
  local x, y = cell(info, mid)
  -- a colour 40 away from every colour of every palette
  local pack, odd = Blocks.pack(S, PAIR), nil
  for v = 20, 235, 5 do
    local far = true
    for p = 0, 12 do
      for c = 0, 15 do
        local o = pack.rgb[p][c]
        if math.abs(o[1] - v) < 40 and math.abs(o[2] - (255 - v)) < 40 and math.abs(o[3] - 90) < 40 then far = false end
      end
    end
    if far then odd = { v, 255 - v, 90 } break end
  end
  assert(odd, "no odd colour found")
  set(pic, x + 1, y + 1, odd)
  set(pic, x + 2, y + 1, odd)
  local plan = assert(Sheet.plan(S, PAIR, pic))
  assert(plan.changed == 1 and plan.pixels == 2 and plan.approx == 2, Sheet.describe(plan) .. " approx " .. plan.approx)
  assert(Sheet.import(S, PAIR, pic))
  assert(mismatches(S, PAIR, pic) <= 2)
end)

run("the same edit to a tile two blocks share makes one tile", function()
  local S = fresh()
  local pack = Blocks.pack(S, PAIR)
  -- two blocks whose top-left bottom tile is the same tile, unflipped
  local first, pairOf = {}, nil
  for _, mid in ipairs(pack.mids) do
    local d = Blocks.gameDefinition(S, PAIR, mid)
    local s = d.slots[1]
    if s.tile and not d.slots[5].tile and not s.hflip and not s.vflip then
      local key = s.tile .. "|" .. s.pal
      if first[key] then pairOf = { first[key], mid, s } break end
      first[key] = mid
    end
  end
  assert(pairOf, "no shared tile found")
  local pic, info = picture(S, PAIR)
  local px = Blocks.tilePixels(S, PAIR, pairOf[3].tile)
  local c
  for k = 1, 15 do if k ~= px[1] and pack.rgb[pairOf[3].pal][k] then c = k end end
  local col, back = pack.rgb[pairOf[3].pal][c], pack.rgb[0][0]
  if col[1] == back[1] and col[2] == back[2] and col[3] == back[3] then return end
  for i = 1, 2 do
    local x, y = cell(info, pairOf[i])
    set(pic, x, y, col)
  end
  local plan = assert(Sheet.import(S, PAIR, pic))
  assert(plan.changed == 2, Sheet.describe(plan))
  assert(count(S.project.gen3Tiles[PAIR]) == 1, "one tile for both: " .. count(S.project.gen3Tiles[PAIR]))
  assert(mismatches(S, PAIR, pic) <= plan.approx)
end)

run("importing the original sheet again undoes every edit", function()
  local S = fresh()
  local original, info = picture(S, PAIR)
  local pic = picture(S, PAIR)
  local mid, _, _, col = plainCorner(S, PAIR)
  local x, y = cell(info, mid)
  for i = 0, 5 do set(pic, x + i, y + i, col) end
  assert(Sheet.import(S, PAIR, pic))
  assert(S.project.gen3Blocks and S.project.gen3Tiles)
  assert(Sheet.import(S, PAIR, original))
  assert(S.project.gen3Blocks == nil, "no edited blocks left")
  assert(S.project.gen3Tiles == nil, "no tiles left")
  assert(mismatches(S, PAIR, original) == 0)
end)

run("a second import paints on the tile the first one made", function()
  local S = fresh()
  local pic, info = picture(S, PAIR)
  local mid, _, _, col = plainCorner(S, PAIR)
  local x, y = cell(info, mid)
  set(pic, x, y, col)
  assert(Sheet.import(S, PAIR, pic))
  set(pic, x + 3, y + 3, col)
  local plan = assert(Sheet.import(S, PAIR, pic))
  assert(plan.tiles == 0 and count(S.project.gen3Tiles[PAIR]) == 1, "no second tile")
  assert(mismatches(S, PAIR, pic) == 0)
end)

run("pixels made see-through are cleared on both layers", function()
  local S = fresh()
  local pack = Blocks.pack(S, "player_house")
  local mid
  for _, m in ipairs(pack.mids) do
    local d = Blocks.gameDefinition(S, "player_house", m)
    if d.slots[1].tile and d.slots[5].tile then mid = m break end
  end
  assert(mid, "no two-layer block found")
  local pic, info = picture(S, "player_house")
  local x, y = cell(info, mid)
  for yy = 0, 7 do for xx = 0, 7 do set(pic, x + xx, y + yy, nil) end end
  local plan = assert(Sheet.import(S, "player_house", pic))
  assert(plan.changed == 1 and plan.approx == 0)
  local now = Blocks.definition(S, "player_house", mid)
  assert(now.slots[1].tile == false and now.slots[5].tile == false, "both corners emptied")
  local u, o = Blocks.composeBlock(S, "player_house", now)
  for yy = 0, 7 do for xx = 0, 7 do
    assert(u[yy * 16 + xx + 1] == 0 and o[yy * 16 + xx + 1] == 0)
  end end
end)

run("the backdrop colour clears a pixel unless the tile's palette has it", function()
  local S = fresh()
  local pack = Blocks.pack(S, PAIR)
  local back = pack.rgb[0][0]
  local function has(pal)
    for c = 1, 15 do
      local o = pack.rgb[pal][c]
      if math.abs(o[1] - back[1]) <= 3 and math.abs(o[2] - back[2]) <= 3 and math.abs(o[3] - back[3]) <= 3 then return c end
    end
  end
  local with, without
  for _, mid in ipairs(pack.mids) do
    local d = Blocks.gameDefinition(S, PAIR, mid)
    local s = d.slots[1]
    if s.tile and not d.slots[5].tile then
      local px = Blocks.tilePixels(S, PAIR, s.tile)
      local at = px[(s.vflip and 7 or 0) * 8 + (s.hflip and 7 or 0) + 1]
      local c = has(s.pal)
      if c and at ~= 0 and at ~= c and not with then with = { mid, c } end
      if not c and at ~= 0 and not without then without = mid end
    end
  end
  local pic, info = picture(S, PAIR)
  if with then local x, y = cell(info, with[1]); set(pic, x, y, back) end
  if without then local x, y = cell(info, without); set(pic, x, y, back) end
  assert(with or without, "no block to try")
  local plan = assert(Sheet.import(S, PAIR, pic))
  assert(plan.approx == 0)
  if with then
    local u = Blocks.composeBlock(S, PAIR, Blocks.definition(S, PAIR, with[1]))
    assert(u[1] % 16 == with[2], "painted with the palette's own colour")
  end
  if without then
    local u = Blocks.composeBlock(S, PAIR, Blocks.definition(S, PAIR, without))
    assert(u[1] == 0, "see-through")
  end
  assert(mismatches(S, PAIR, pic) == 0)
end)

run("a two-layer block keeps each layer's palette", function()
  local S = fresh()
  local pair = "player_house"
  local pack = Blocks.pack(S, pair)
  local hit
  for _, m in ipairs(pack.mids) do
    local d = Blocks.gameDefinition(S, pair, m)
    for q = 1, 4 do
      local b, t = d.slots[q], d.slots[q + 4]
      if b.tile and t.tile and b.pal ~= t.pal then
        -- a colour only the top palette has
        for c = 1, 15 do
          local col, only = pack.rgb[t.pal][c], true
          for k = 0, 15 do
            local o = pack.rgb[b.pal][k]
            if o and math.abs(o[1] - col[1]) <= 3 and math.abs(o[2] - col[2]) <= 3 and math.abs(o[3] - col[3]) <= 3 then only = false end
          end
          local back = pack.rgb[0][0]
          if math.abs(back[1] - col[1]) <= 3 and math.abs(back[2] - col[2]) <= 3 and math.abs(back[3] - col[3]) <= 3 then only = false end
          if only then hit = { m, q, col, b.pal, t.pal } break end
        end
      end
      if hit then break end
    end
    if hit then break end
  end
  assert(hit, "no two-palette corner found")
  local pic, info = picture(S, pair)
  local x, y = cell(info, hit[1])
  local q = hit[2] - 1
  x, y = x + (q % 2) * 8, y + math.floor(q / 2) * 8
  for i = 0, 7 do set(pic, x + i, y + 4, hit[3]) end
  local plan = assert(Sheet.import(S, pair, pic))
  assert(plan.approx == 0, "the top palette has the colour: " .. plan.approx)
  local now = Blocks.definition(S, pair, hit[1])
  assert(now.slots[hit[2]].pal == hit[4] and now.slots[hit[2] + 4].pal == hit[5], "palettes unchanged")
  assert(mismatches(S, pair, pic) == 0)
end)

run("a drawing in an empty cell from 640 becomes a new block", function()
  local S = fresh()
  local pack = Blocks.pack(S, PAIR)
  local pic, info = picture(S, PAIR, 2)
  local mid
  for m = Blocks.PRIMARY, Blocks.MAX_MID do
    if not pack.index[m] and m < info.columns * (pic.h / 16) then mid = m break end
  end
  assert(mid, "no free cell in the picture")
  local x, y = cell(info, mid)
  -- the palette with the most colours of its own
  local back, cols = pack.rgb[0][0], {}
  for p = 0, 12 do
    local list, seen = {}, {}
    for c = 1, 15 do
      local col = pack.rgb[p][c]
      local key = col[1] .. "," .. col[2] .. "," .. col[3]
      local isBack = math.abs(col[1] - back[1]) <= 3 and math.abs(col[2] - back[2]) <= 3 and math.abs(col[3] - back[3]) <= 3
      if not seen[key] and not isBack then seen[key] = true; list[#list + 1] = col end
    end
    if #list > #cols then cols = list end
  end
  assert(#cols >= 4, "no palette with colours")
  for yy = 0, 15 do for xx = 0, 15 do
    if (xx + yy) % 3 ~= 0 then set(pic, x + xx, y + yy, cols[(xx * 5 + yy) % #cols + 1]) end
  end end
  local plan = assert(Sheet.import(S, PAIR, pic))
  assert(plan.added == 1 and plan.changed == 0, Sheet.describe(plan))
  local def, edited, isNew = Blocks.definition(S, PAIR, mid)
  assert(def and edited and isNew)
  for q = 1, 4 do assert(Blocks.isCustom(def.slots[q].tile) and def.slots[q + 4].tile == false) end
  assert(mismatches(S, PAIR, pic) <= plan.approx, mismatches(S, PAIR, pic) .. " > " .. plan.approx)
  local ids, seen = Blocks.ids(S, PAIR), false
  for _, id in ipairs(ids) do if id == mid then seen = true end end
  assert(seen, "the new block is listed")
  Blocks.validate(S.project)
end)

run("an empty cell below 640 is left alone and reported", function()
  local S = fresh()
  local pack = Blocks.pack(S, PAIR)
  local pic, info = picture(S, PAIR)
  local mid
  for m = 0, Blocks.PRIMARY - 1 do if not pack.index[m] then mid = m break end end
  if not mid then print("      (every primary block is cached; skipped)") return end
  local x, y = cell(info, mid)
  set(pic, x, y, { 200, 40, 40 })
  local plan = assert(Sheet.plan(S, PAIR, pic))
  assert(#plan.blocks == 0 and plan.skipped[1] == mid)
  assert(not Sheet.import(S, PAIR, pic))
  assert(S.project.gen3Blocks == nil)
end)

run("a recolour across the whole sheet stays within the tile limit", function()
  local S = fresh()
  local pack = Blocks.pack(S, PAIR)
  local pic = picture(S, PAIR)
  -- every pixel of the most used colour becomes a colour of its own palette
  local hist = {}
  for i = 1, #pic.px, 4 do
    if pic.px[i + 3] >= 128 then
      local k = pic.px[i] * 65536 + pic.px[i + 1] * 256 + pic.px[i + 2]
      hist[k] = (hist[k] or 0) + 1
    end
  end
  local top, topN = nil, 0
  for k, n in pairs(hist) do if n > topN then top, topN = k, n end end
  local from = { math.floor(top / 65536), math.floor(top / 256) % 256, top % 256 }
  local to
  for p = 0, 12 do
    for c = 1, 15 do
      local col = pack.rgb[p][c]
      if col[1] == from[1] and col[2] == from[2] and col[3] == from[3] then
        to = pack.rgb[p][c % 15 + 1]
      end
    end
  end
  assert(to, "colour not found in a palette")
  for i = 1, #pic.px, 4 do
    if pic.px[i + 3] >= 128 and pic.px[i] == from[1] and pic.px[i + 1] == from[2] and pic.px[i + 2] == from[3] then
      pic.px[i], pic.px[i + 1], pic.px[i + 2] = to[1], to[2], to[3]
    end
  end
  local plan = assert(Sheet.import(S, PAIR, pic))
  print(("      %s; %d of %d pixels took a nearest colour"):format(Sheet.describe(plan), plan.approx, plan.pixels))
  assert(plan.tiles <= Blocks.MAX_CUSTOM + 1)
  assert(count(S.project.gen3Tiles[PAIR]) == plan.tiles)
  assert(mismatches(S, PAIR, pic) <= plan.approx, mismatches(S, PAIR, pic) .. " > " .. plan.approx)
  Blocks.validate(S.project)
  local data, warnings = Blocks.compileRuntime(S)
  assert(data and #warnings == 0, "the game can draw every imported block")
end)

run("a picture of the wrong size is refused with a reason", function()
  local S = fresh()
  local pic = picture(S, PAIR)
  local plan, why = Sheet.plan(S, PAIR, { w = pic.w + 16, h = pic.h, px = {} })
  assert(not plan and why:find("Export the sheet"), tostring(why))
  plan, why = Sheet.plan(S, PAIR, { w = pic.w, h = 24, px = {} })
  assert(not plan and why:find("multiple of 16"), tostring(why))
end)

print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
