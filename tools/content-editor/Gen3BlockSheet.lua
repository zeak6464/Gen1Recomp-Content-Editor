-- GFX > Blocks > Sheet: a tileset's blocks as one PNG, out and back in.
--
-- Export writes the picture the Map Builder's "export tilesets" writes: one
-- 16x16 cell per block, cell N = block N, each block as it looks with both
-- of its layers drawn. Import reads that picture back after it has been
-- edited in an image editor and turns every cell that changed into an edit
-- of that block, the way painting it by hand in the block editor would:
--
--   * Only the pixels that changed are stored (as your tiles painted over
--     the game's tile). Unchanged pixels stay the game's own, so nothing
--     from the game goes into the mod and water / flowers keep animating.
--   * Colours: the GBA gives every 8x8 tile one palette of 15 colours. A
--     changed pixel takes a colour from the palette its tile already uses
--     (the top layer's or the bottom layer's, whichever has it); a colour
--     neither has becomes the nearest one. Nothing is added to a palette.
--   * A cell that was empty in the export (a block id from 640 the tileset
--     doesn't use) becomes a new block, each corner in the palette that
--     draws it best.
--   * A changed pixel made see-through is cleared on both layers. So is one
--     painted the backdrop colour the export shows behind see-through
--     pixels, unless its tile's palette has that very colour.
--
-- Everything but the PNG decoding / encoding is plain Lua, so the tests run
-- it under LuaJIT.
local Blocks = require("Gen3Blocks")

local M = {}

M.TOLERANCE = 3 -- per channel; GBA colours are 8 apart, so this is "the same"

local HEX = "0123456789abcdef"

-- Pictures --------------------------------------------------------------------

--- The sheet as PNG bytes (LOVE only). Returns bytes, info.
function M.png(S, pair)
  return Blocks.sheetPng(S, pair)
end

--- Write the sheet into the mod's exports folder (exports/tilesets/<pair>.png,
-- where the Map Builder puts them too). Returns the folder, or nil, message.
function M.export(S, pair)
  local result = require("TilesetExport").exportSources(S, { { id = pair, nativePair = pair } })
  if result.ok then return result.folder end
  return nil, table.concat(result.failures or {}, "; ")
end

--- Decode PNG bytes into a picture { w, h, px = r,g,b,a ... } (LOVE only).
function M.decode(bytes)
  return require("Gen3ImageImport").decode(bytes)
end

-- Colours -----------------------------------------------------------------------

local function close(r, g, b, c)
  local t = M.TOLERANCE
  return math.abs(r - c[1]) <= t and math.abs(g - c[2]) <= t and math.abs(b - c[3]) <= t
end

local function dist(r, g, b, c)
  local dr, dg, db = r - c[1], g - c[2], b - c[3]
  return 2 * dr * dr + 4 * dg * dg + 3 * db * db -- as the block importer weighs them
end

-- The colour number (1-15) of palette `rgb` nearest to r, g, b; whether it is
-- the same colour; and how far off it is.
local function nearest(r, g, b, rgb)
  local best, bestD = nil, math.huge
  for c = 1, 15 do
    local col = rgb and rgb[c]
    if col then
      local d = dist(r, g, b, col)
      if d < bestD then best, bestD = c, d end
    end
  end
  if not best then return nil, false, math.huge end
  return best, close(r, g, b, rgb[best]), bestD
end

-- Blocks ------------------------------------------------------------------------

-- A slot's tile as it shows (flips applied): 64 colour numbers.
local function shown(S, pair, slot)
  local out = {}
  local px = slot.tile and Blocks.tilePixels(S, pair, slot.tile)
  for y = 0, 7 do
    for x = 0, 7 do
      out[y * 8 + x + 1] = px and px[(slot.vflip and 7 - y or y) * 8 + (slot.hflip and 7 - x or x) + 1] or 0
    end
  end
  return out
end

-- Back from "as it shows" to the tile's own pixel order.
local function unshown(slot, disp)
  local out = {}
  for y = 0, 7 do
    for x = 0, 7 do
      out[(slot.vflip and 7 - y or y) * 8 + (slot.hflip and 7 - x or x) + 1] = disp[y * 8 + x + 1]
    end
  end
  return out
end

-- The palette for a corner that has no tile yet: the one that draws its new
-- pixels best, preferring (on a tie) one the block already uses.
local function cornerPalette(pack, def, wanted)
  local inBlock = {}
  for i = 1, 8 do if def.slots[i].tile then inBlock[def.slots[i].pal] = true end end
  local best, bestScore
  for p = 0, Blocks.PALETTES - 1 do
    local rgb = pack.rgb[p]
    local total, ok = 0, rgb ~= nil
    if ok then
      for _, w in ipairs(wanted) do
        local c, _, d = nearest(w[1], w[2], w[3], rgb)
        if not c then ok = false break end
        total = total + d
      end
    end
    if ok then
      local score = total * 2 + (inBlock[p] and 0 or 1)
      if not bestScore or score < bestScore then best, bestScore = p, score end
    end
  end
  return best or 0
end

-- Work out one block's new slots from its changed pixels.
-- changes[i] (i = 1..256, reading order) = { r, g, b, back = is the backdrop
-- colour } | false (see-through)
-- Returns { [slotIndex] = { pal = n, px = 64 colour numbers as shown } } for
-- the slots that change, how many pixels took a nearest colour, and how many
-- changed pixels there were.
local function planBlock(S, pair, pack, def, changes)
  local out, approx, count = {}, 0, 0
  for q = 0, 3 do
    local ox, oy = (q % 2) * 8, math.floor(q / 2) * 8
    local list = {}
    for y = 0, 7 do
      for x = 0, 7 do
        local ch = changes[(oy + y) * 16 + ox + x + 1]
        if ch ~= nil then list[#list + 1] = { y * 8 + x + 1, ch } end
      end
    end
    if #list > 0 then
      count = count + #list
      local bottom, top = def.slots[q + 1], def.slots[q + 5]
      local B, T = shown(S, pair, bottom), shown(S, pair, top)
      local palB, palT = bottom.tile and bottom.pal or nil, top.tile and top.pal or nil
      if not palB and not palT then
        -- an empty corner: goes on the bottom layer
        local wanted = {}
        for _, e in ipairs(list) do if e[2] and not e[2].back then wanted[#wanted + 1] = e[2] end end
        palB = cornerPalette(pack, def, wanted)
      end
      local touchedB, touchedT = false, false
      for _, e in ipairs(list) do
        local k, col = e[1], e[2]
        if not col then
          if T[k] ~= 0 then T[k] = 0; touchedT = true end
          if B[k] ~= 0 then B[k] = 0; touchedB = true end
        else
          -- The layer showing here first, then the other one.
          local order = (palT and (T[k] ~= 0 or not palB)) and { "t", "b" } or { "b", "t" }
          local pick, pickC, pickD
          for _, layer in ipairs(order) do
            local pal = layer == "t" and palT or palB
            if pal then
              local c, same, d = nearest(col[1], col[2], col[3], pack.rgb[pal])
              if c and same then pick, pickC, pickD = layer, c, 0 break end
              if c and (not pickD or d < pickD) then pick, pickC, pickD = layer, c, d end
            end
          end
          if col.back and not (pick and pickD == 0) then
            -- the backdrop colour, and no palette here has it: see-through
            if T[k] ~= 0 then T[k] = 0; touchedT = true end
            if B[k] ~= 0 then B[k] = 0; touchedB = true end
          elseif pick then
            if pickD > 0 then approx = approx + 1 end
            if pick == "t" then
              if T[k] ~= pickC then T[k] = pickC; touchedT = true end
            else
              if B[k] ~= pickC then B[k] = pickC; touchedB = true end
              if T[k] ~= 0 then T[k] = 0; touchedT = true end
            end
          end
        end
      end
      if touchedB then out[q + 1] = { pal = palB or bottom.pal, px = B } end
      if touchedT then out[q + 5] = { pal = palT or top.pal, px = T } end
    end
  end
  return out, approx, count
end

-- Your plain tiles (a game tile with paint on it, nothing merged or turned),
-- by what they are, so the same edit in two blocks shares one tile.
local function plainTiles(S, pair)
  local index = {}
  for _, n in ipairs(Blocks.customTiles(S.project, pair)) do
    local t = Blocks.customTile(S.project, pair, n)
    if not t.recolour and not t.rot and not t.over then
      index[tostring(t.base) .. "|" .. t.px] = n
    end
  end
  return index
end

-- What a slot's tile has to become to show `px` (tile order).
-- Returns { keep = true } when nothing changes, { tile = false } when it
-- empties, { reuse = key } / { base, px, key } for a tile painted over a game
-- tile (or from scratch), or { paint = n, copy = bool, key } for one of yours.
local function tileSpec(S, pair, slot, px)
  local any = false
  for i = 1, 64 do if px[i] ~= 0 then any = true break end end
  local cur = slot.tile
  local now = cur and Blocks.tilePixels(S, pair, cur)
  if now then
    local same = true
    for i = 1, 64 do if (now[i] or 0) ~= px[i] then same = false break end end
    if same then return { keep = true } end
  elseif not any then
    return { keep = true }
  end
  if not any then return { tile = false } end
  if Blocks.isCustom(cur) then
    local parts = {}
    for i = 1, 64 do parts[i] = HEX:sub(px[i] + 1, px[i] + 1) end
    return { paint = cur, copy = Blocks.tileUses(S.project, pair, cur) > 1,
      key = "c" .. cur .. "|" .. table.concat(parts) }
  end
  local base = type(cur) == "string" and cur or nil
  local chars = {}
  for i = 1, 64 do
    chars[i] = (now and now[i] == px[i]) and "." or HEX:sub(px[i] + 1, px[i] + 1)
  end
  local text = table.concat(chars)
  return { base = base, px = text, key = tostring(base) .. "|" .. text }
end

-- Plan ----------------------------------------------------------------------------

--- Compare an edited sheet with the tileset as it is now.
-- pic = { w, h, px = r, g, b, a ... } (0-255).
-- Returns plan = {
--   pair, blocks = { { mid, new = bool, slots, pixels, approx } ... },
--   changed, added (block counts), pixels, approx (pixel counts),
--   tiles (new tiles needed), skipped = { ids that can't become blocks } }
-- or nil and a message.
function M.plan(S, pair, pic)
  local pack, err = Blocks.pack(S, pair)
  if not pack then return nil, err end
  local rgba, info = Blocks.sheetRgba(S, pair)
  if not rgba then return nil, info end
  if type(pic) ~= "table" or not pic.px then return nil, "Choose a PNG first" end
  if pic.w ~= info.width then
    return nil, ("This picture is %d pixels wide; %s's sheet is %d. Export the sheet and edit that file.")
      :format(pic.w, pair, info.width)
  end
  if pic.h < 16 or pic.h % 16 ~= 0 then
    return nil, "The picture's height must be a multiple of 16 pixels (one row of blocks)"
  end
  local cols, rows = info.columns, pic.h / 16
  local backdrop = (pack.rgb[0] or {})[0] or { 0, 0, 0 }
  local plan = { pair = pair, blocks = {}, changed = 0, added = 0, pixels = 0, approx = 0,
    tiles = 0, skipped = {} }
  local plain, wanted = plainTiles(S, pair), {}
  local px = pic.px
  for mid = 0, math.min(cols * rows - 1, Blocks.MAX_MID) do
    local cx, cy = (mid % cols) * 16, math.floor(mid / cols) * 16
    local inRef = cy + 16 <= info.height
    local changes, any = {}, false
    for y = 0, 15 do
      local pi = ((cy + y) * pic.w + cx) * 4
      local ri = ((cy + y) * info.width + cx) * 4
      for x = 0, 15 do
        local r, g, b, a = px[pi + 1], px[pi + 2], px[pi + 3], px[pi + 4]
        local visible = (a or 0) >= 128
        local same
        if inRef and rgba:byte(ri + 4) ~= 0 then
          local rr, rg, rb = rgba:byte(ri + 1, ri + 3)
          same = visible and math.abs(r - rr) <= M.TOLERANCE and math.abs(g - rg) <= M.TOLERANCE
            and math.abs(b - rb) <= M.TOLERANCE
        else
          same = not visible
        end
        if not same then
          any = true
          changes[y * 16 + x + 1] = visible and { r, g, b, back = close(r, g, b, backdrop) } or false
        end
        pi, ri = pi + 4, ri + 4
      end
    end
    if any then
      local def = Blocks.definition(S, pair, mid)
      local isNew = def == nil
      if isNew and mid < Blocks.PRIMARY then
        plan.skipped[#plan.skipped + 1] = mid
      else
        def = def or Blocks.normalize({})
        local slots, approx, count = planBlock(S, pair, pack, def, changes)
        local specs, real = {}, false
        for si, change in pairs(slots) do
          local spec = tileSpec(S, pair, def.slots[si], unshown(def.slots[si], change.px))
          spec.pal = change.pal
          specs[si] = spec
          if not spec.keep then real = true end
          if spec.key and not wanted[spec.key] then
            wanted[spec.key] = true
            if spec.paint then
              -- one of yours: a new tile only when it has to be copied
              if spec.copy then plan.tiles = plan.tiles + 1 end
            elseif not plain[spec.key] then
              plan.tiles = plan.tiles + 1
            end
          end
        end
        if real then
          plan.blocks[#plan.blocks + 1] = { mid = mid, new = isNew, slots = specs, pixels = count, approx = approx }
          plan.pixels, plan.approx = plan.pixels + count, plan.approx + approx
          if isNew then plan.added = plan.added + 1 else plan.changed = plan.changed + 1 end
        end
      end
    end
  end
  return plan
end

--- One line saying what a plan will do.
function M.describe(plan)
  if #plan.blocks == 0 then
    return #plan.skipped > 0
      and ("Nothing to import: the only changes are in %d cell%s below block 640 that this tileset doesn't use")
        :format(#plan.skipped, #plan.skipped == 1 and "" or "s")
      or "Nothing changed: this picture matches the tileset as it is"
  end
  local parts = {}
  if plan.changed > 0 then parts[#parts + 1] = ("%d block%s changed"):format(plan.changed, plan.changed == 1 and "" or "s") end
  if plan.added > 0 then parts[#parts + 1] = ("%d new block%s"):format(plan.added, plan.added == 1 and "" or "s") end
  parts[#parts + 1] = ("%d new tile%s"):format(plan.tiles, plan.tiles == 1 and "" or "s")
  return table.concat(parts, ", ")
end

-- Apply ---------------------------------------------------------------------------

--- Write a plan into the project. Plans go stale when the project changes, so
-- this takes the picture and plans again. Returns the plan it applied (with
-- `applied` = blocks stored), or nil and a message; on failure nothing changes.
function M.import(S, pair, pic)
  local plan, err = M.plan(S, pair, pic)
  if not plan then return nil, err end
  if #plan.blocks == 0 then return nil, M.describe(plan) end
  local free = Blocks.MAX_CUSTOM + 1 - #Blocks.customTiles(S.project, pair)
  if plan.tiles > free then
    return nil, ("This needs %d new tiles but the tileset only has room for %d more -- import fewer changes at a time")
      :format(plan.tiles, free)
  end
  local plain, made, touched = plainTiles(S, pair), {}, {}
  plan.applied = 0
  for _, block in ipairs(plan.blocks) do
    local def = Blocks.definition(S, pair, block.mid) or Blocks.normalize({})
    for si, spec in pairs(block.slots) do
      local slot = def.slots[si]
      if spec.keep then
        -- nothing to do
      elseif spec.tile == false then
        def.slots[si] = { tile = false, pal = 0, hflip = false, vflip = false }
      elseif spec.paint then
        local n = made[spec.key]
        if not n then
          n = spec.paint
          if spec.copy then
            local old = Blocks.customTile(S.project, pair, spec.paint)
            n = assert(Blocks.newTile(S, pair, old.base))
            local t = Blocks.customTile(S.project, pair, n)
            t.px, t.recolour, t.rot = old.px, old.recolour, old.rot
            t.over, t.overH, t.overV, t.overMask, t.overRot = old.over, old.overH, old.overV, old.overMask, old.overRot
          end
          local text = spec.key:match("|(.*)$")
          for i = 1, 64 do
            Blocks.setPixel(S, pair, n, i, (HEX:find(text:sub(i, i), 1, true) or 1) - 1)
          end
          made[spec.key] = n
        end
        slot.tile = n
        touched[n], touched[spec.paint] = true, true
        -- Painted back to exactly its game tile: use the game's tile again.
        local t = Blocks.customTile(S.project, pair, n)
        if t and t.base and not t.recolour and not t.rot and not t.over and not t.px:find("[^%.]") then
          slot.tile = t.base
        end
      else
        local n = made[spec.key] or plain[spec.key]
        if not n then
          n = assert(Blocks.newTile(S, pair, spec.base))
          Blocks.customTile(S.project, pair, n).px = spec.px
        end
        made[spec.key] = n
        slot.tile, slot.pal = n, spec.pal
      end
    end
    if Blocks.store(S, pair, block.mid, def) then plan.applied = plan.applied + 1 end
  end
  -- Tiles of yours these edits left without a use.
  for n in pairs(touched) do
    if Blocks.customTile(S.project, pair, n) and Blocks.tileUses(S.project, pair, n) == 0 then
      Blocks.deleteTile(S, pair, n)
    end
  end
  Blocks.clearImages(S)
  return plan
end

return M
