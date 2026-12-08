-- Native 16x16 layered map authoring panel.

local Kit = require("Kit")
local Theme = require("Theme")
local Preview = require("Preview")
local LayeredMap = require("LayeredMap")
local TilesetExport = require("TilesetExport")
local Generation = require("Generation")
local FormPane = require("FormPane")
local EventScriptEditor = require("EventScriptEditor")
local Gen2Talk = require("Gen2Talk")
local SpeciesPicker = require("SpeciesPicker")
local MapSelection = require("MapSelection")
local ChoicePicker = require("ChoicePicker")

local MapBuilder = {}
local PAL = Theme.PAL
local CELL = LayeredMap.CELL_SIZE

local TOOLS = {
  { id = "pencil", key = "p", label = "Pencil", tip = "Paint the selected 16x16 tile" },
  { id = "eraser", key = "e", label = "Eraser", tip = "Erase cells; drag for a range" },
  { id = "fill", key = "f", label = "Fill", tip = "Flood-fill matching cells" },
  { id = "rectangle", key = "r", label = "Rectangle", tip = "Drag a filled rectangle" },
  { id = "picker", key = "i", label = "Picker", tip = "Pick a source tile from the map" },
  { id = "select", key = "v", label = "Select", tip = "Drag to select. Use the arrows or drag inside to move tiles. Hold Ctrl/Cmd to move the outline. Drag an edge to resize or Shift-drag to add a range." },
  { id = "collision", label = "Collision",
    tip = "Paint walk, wall, grass, water, ledges, and cliff faces" },
  { id = "exits", label = "Exit type",
    tip = "Paint door, stairs, cave, or pad so the warp uses the right kind" },
  { id = "bridge", label = "Bridge", tip = "Paint an elevated deck over existing ground, then mark its entrances" },
  { id = "visual_object", label = "3D Objects", tip = "Drag a tree or building footprint; Remove hides a raised object" },
  { id = "visual_height", label = "3D Height", tip = "Paint visual terrain height without changing passage elevations" },
  { id = "elevation", label = "Elevation", tip = "Paint a height from 0 to 15 on the selected map" },
  { id = "warp", label = "Warp", tip = "Place directed, two-way, or custom-return warps" },
  { id = "pan", key = "h", label = "Pan", tip = "Drag the map without painting" },
}
local TOOL_SHORTCUTS = {}
for _, tool in ipairs(TOOLS) do
  if tool.key then TOOL_SHORTCUTS[tool.key] = tool end
end
local SELECTION_ARROWS = {left = {-1, 0}, right = {1, 0}, up = {0, -1}, down = {0, 1}}
local NATIVE_CELL_FIELDS = {"gen3Collision", "gen3Elevation", "gen3Behavior", "gen3Bridges"}

local EVENT_TOOLS = {
  { id = "object", mapTool = "object", label = "Event",
    tip = "Place an NPC or scripted object on a 16x16 cell" },
  { id = "item", mapTool = "item", label = "Item",
    tip = "Place an item pickup, then choose its item in People & objects" },
  { id = "hidden_item", mapTool = "hidden_item", label = "Hidden item",
    tip = "Place a hidden item, then choose what the player finds. No script needed" },
  { id = "sign", mapTool = "sign", label = "Sign",
    tip = "Place a sign/background event on a 16x16 cell" },
  { id = "berry", mapTool = "berry", label = "Berry",
    tip = "Place a fruit tree the player can pick each day" },
  { id = "path", mapTool = "path", label = "Path",
    tip = "Click cells for a walk route, then bind it to an NPC or the player" },
  { id = "trigger", mapTool = "trigger", label = "Trigger",
    tip = "Step tile that stops the player and runs dialog" },
  { id = "trainer", mapTool = "trainer", label = "Trainer",
    tip = "Place a trainer. Pick the class from the dropdown, then click a cell" },
  { id = "wild", mapTool = "wild", label = "Wild",
    tip = "Place a static wild Pokémon. Pick the species from the dropdown, then click a cell" },
  { id = "event_select", mapTool = "select", label = "Select",
    tip = "Select the nearest object, sign, or transfer" },
}

local EVENT_TOOL_BY_ID = {}
for _, tool in ipairs(EVENT_TOOLS) do EVENT_TOOL_BY_ID[tool.id] = tool end

-- These shared tools author legacy engine data, not FR/LG map events.
local LEGACY_TOOLS = { berry = true, path = true }

function MapBuilder.supportsTool(S, id)
  if id=="hidden_item" then return Generation.isGen2(S) end
  if id=="visual_object" or id=="visual_height" then return Generation.isGen3(S) and S.tab~='maps' end
  if id=="bridge" or id=="elevation" then return Generation.isGen3(S) end
  return not (Generation.isGen3(S) and LEGACY_TOOLS[id])
end

local function resetUnsupportedTool(S)
  if MapBuilder.supportsTool(S, S.builderTool) then return end
  S.builderTool = S.mapEditMode == "events" and "object" or "pencil"
  S.builderRangeDraft = nil
  S.builderWarpDraft = nil
  S._builderDrag = nil
end

local function stencilFitScale(source, iw, ih)
  if iw < 1 or ih < 1 then return 1 end
  local mapW = (source.cellWidth or 1) * CELL
  local mapH = (source.cellHeight or 1) * CELL
  return math.min(mapW / iw, mapH / ih)
end

local function stencilScaleValue(source, iw, ih)
  local scale = tonumber(source.stencilScale)
  if scale and scale > 0 then return scale end
  return stencilFitScale(source, iw, ih)
end

local function drawMapStencil(S, source)
  if not source or source.stencilVisible == false then return end
  local path = source.stencilImage
  if type(path) ~= "string" or path == "" then return end
  local image = Preview.image(S, path)
  if not image then return end
  local iw, ih = image:getDimensions()
  if iw < 1 or ih < 1 then return end
  local scale = stencilScaleValue(source, iw, ih)
  if love.graphics.setShader then love.graphics.setShader() end
  love.graphics.setColor(1, 1, 1, math.max(0, math.min(1,
    tonumber(source.stencilOpacity) or 0.45)))
  love.graphics.draw(image,
    tonumber(source.stencilX) or 0, tonumber(source.stencilY) or 0,
    0, scale, scale)
  love.graphics.setColor(1, 1, 1, 1)
end

local BASIC_TERRAIN_TOOLS = {
  pencil = true, eraser = true, fill = true, rectangle = true, select = true, pan = true,
  exits = true, bridge = true, elevation = true, visual_height = true, visual_object = true,
}
local BASIC_EVENT_TOOLS = {
  object = true, item = true, hidden_item = true, sign = true, berry = true, path = true, trigger = true,
  event_select = true,
}

-- Shared panel helpers

local function clamp(value, low, high)
  value = tonumber(value) or low
  return math.max(low, math.min(high, value))
end

-- Selected NPC / sign → mapId + script id (Gold scriptKey or Gen1 TEXT_*).
local function selectedTalkTarget(S)
  local Maps = require("Maps")
  local map = Maps.resolveMap(S, S.mapId)
  if not map then return nil end
  local section = S.mapSection or ""
  if section == "objects" and S.mapObjectIndex then
    local obj = map.objects and map.objects[S.mapObjectIndex]
    if not obj then return nil end
    if Generation.isGen2(S) then
      return {
        map = map, kind = "object", index = S.mapObjectIndex,
        mapId = map.id or S.mapId, scriptId = obj.scriptKey,
      }
    end
    return {
      map = map, kind = "object", index = S.mapObjectIndex,
      mapId = map.id or S.mapId, scriptId = obj.text,
    }
  end
  if section == "signs" and S.mapSignIndex then
    if Generation.isGen2(S) then
      local ev = map.bgEvents and map.bgEvents[S.mapSignIndex]
      if not ev then return nil end
      return {
        map = map, kind = "sign", index = S.mapSignIndex,
        mapId = map.id or S.mapId, scriptId = ev.scriptKey,
      }
    end
    local sign = map.signs and map.signs[S.mapSignIndex]
    if not sign then return nil end
    return {
      map = map, kind = "sign", index = S.mapSignIndex,
      mapId = map.id or S.mapId, scriptId = sign.text,
    }
  end
  return nil
end

local function ownSelectedTalk(S, App)
  local target = selectedTalkTarget(S)
  if not target then return nil, "Select an NPC or sign" end
  local Maps = require("Maps")
  local Events = require("Events")
  local map = Maps.ensureOwnedMap(S, target.mapId)
  if not map then return nil, "Could not own map" end
  local scriptId = target.scriptId
  if type(scriptId) ~= "string" or scriptId == "" then
    if Generation.isGen2(S) then
      local kind = target.kind == "sign" and "SIGN" or "OBJ"
      scriptId = select(1, Gen2Talk.allocTalk(S, target.mapId, kind,
        target.index, target.kind ~= "sign"))
      if target.kind == "object" and map.objects and map.objects[target.index] then
        map.objects[target.index].scriptKey = scriptId
      elseif target.kind == "sign" and map.bgEvents and map.bgEvents[target.index] then
        map.bgEvents[target.index].scriptKey = scriptId
      end
    else
      scriptId = string.format("TEXT_%s_%s%d", target.mapId,
        target.kind == "sign" and "SIGN" or "OBJ", target.index)
      if target.kind == "object" and map.objects and map.objects[target.index] then
        map.objects[target.index].text = scriptId
      elseif target.kind == "sign" and map.signs and map.signs[target.index] then
        map.signs[target.index].text = scriptId
      end
    end
    if App and App.markDirty then App.markDirty() end
  end
  local steps = Events.ownTalkScript(S, target.mapId, scriptId)
  S.eventMapId = target.mapId
  S.eventScriptKey = target.mapId .. "/" .. scriptId
  return steps, scriptId, target.mapId
end

-- A map nobody has painted yet: one tile everywhere, upper layers empty.
local function mapIsBlank(source)
  local first
  for index, layer in ipairs(source.layers or {}) do
    for _, ref in pairs(layer.cells or {}) do
      if index > 1 then return false end
      if type(ref) == "table" then
        first = first or ref
        if ref.source ~= first.source or ref.tile ~= first.tile then return false end
      end
    end
  end
  return true
end

-- Stencil size as a map (pixel scale found in the image). Cached per path.
local function stencilMeasure(S, source)
  local path = source and source.stencilImage
  if type(path) ~= "string" or path == "" then return nil end
  S._stencilMeasure = S._stencilMeasure or {}
  local key = tostring(source.id) .. "|" .. path
  if S._stencilMeasure[key] == nil then
    S._stencilMeasure[key] = LayeredMap.measurePng(S, path, source.id) or false
  end
  return S._stencilMeasure[key] or nil
end

-- Resize the map to the stencil and lay the stencil 1:1 over the cells.
local function sizeMapToStencil(S, source, App, m)
  App.beginEditBatch()
  local ok, err = LayeredMap.resizeMap(S.project, source.id or S.builderMapId,
    m.cellWidth, m.cellHeight)
  App.endEditBatch()
  if not ok then
    S.status = "Could not resize the map: " .. tostring(err)
    return false
  end
  S._builderDoFit = true
  App.markDirty()
  return true
end

local function placeStencil(S, source, App, fitOld)
  local m = stencilMeasure(S, source)
  if not m then return fitOld() end
  source.stencilScale = 1 / m.scale
  source.stencilX = -m.phaseX / m.scale
  source.stencilY = -m.phaseY / m.scale
  local label = string.format("%dx%d cells", m.cellWidth, m.cellHeight)
    .. (m.scale > 1 and string.format(" (image is %dx size)", m.scale) or "")
  local w, h = source.cellWidth or 0, source.cellHeight or 0
  if m.cellWidth == w and m.cellHeight == h then
    S.status = "Stencil fits the map: " .. label
  elseif mapIsBlank(source) or (m.cellWidth >= w and m.cellHeight >= h) then
    if sizeMapToStencil(S, source, App, m) then
      S.status = "Map sized to the stencil: " .. label
    end
  else
    S.status = "Stencil is " .. label
      .. " — press Size to crop the map to it (painted cells outside are lost)"
  end
end

local function importStencil(S, source, App)
  if not (S.project and S.path and source and App and App.pickFile) then return end
  App.pickFile("Map stencil PNG", "PNG (*.png)|*.png|All files (*.*)|*.*",
    function(picked)
      local stem = tostring(source.id or "map"):lower() .. "_stencil.png"
      local base = App.assetBaseName(picked, stem)
      if not base:lower():match("%.png$") then base = base .. ".png" end
      local rel = "assets/mapbuilder/stencils/" .. base
      App.importToMod(picked, rel, function(imported)
        source.stencilImage = imported
        if source.stencilOpacity == nil then source.stencilOpacity = 0.45 end
        source.stencilVisible = true
        source.stencilX, source.stencilY = 0, 0
        App.markDirty()
        local image = Preview.image(S, imported)
        if image then
          local iw, ih = image:getDimensions()
          if S._stencilMeasure then
            S._stencilMeasure[tostring(source.id) .. "|" .. imported] = nil
          end
          placeStencil(S, source, App, function()
            source.stencilScale = stencilFitScale(source, iw, ih)
            S.status = "Stencil over the map — Scale it, or Fit to the map"
          end)
        else
          local err = Preview.lastError and Preview.lastError() or "unknown error"
          S.status = "Stencil copied but did not load: " .. tostring(err)
        end
      end)
    end)
end

local function applyImagePathAsMap(S, source, App, path, iw, ih)
  App.beginEditBatch()
  local tileSource, widthOrErr, height, scale, blockErr = LayeredMap.applyPngAsMap(
    S, source.id or S.builderMapId, path, iw, ih)
  if not tileSource then
    App.endEditBatch()
    S.status = "Could not use PNG as map: " .. tostring(widthOrErr)
    return
  end
  source.stencilVisible = false
  S.builderSourceId = tileSource.id
  S.builderTile = tileSource.blocks and tileSource.blocks.base or 0
  S.builderLayer = 1
  S.builderSelections = {}
  S._builderDoFit = true
  App.markDirty()
  App.endEditBatch()
  local shrunk = (scale or 1) > 1
    and string.format(" (image was %dx size, shrunk)", scale) or ""
  if tileSource.blocks then
    S.status = require("Gen3MapBlocks").describe(tileSource.plan, widthOrErr, height) .. shrunk
      .. ". Paint collision as needed."
  else
    S.status = string.format(
      "Map is the PNG — %dx%d cells%s, kept as a picture (%s). Paint collision as needed.",
      widthOrErr, height, shrunk, tostring(blockErr or "not FireRed"))
  end
  -- Gen 3 keeps the pixels in the project: the PNG copy in the mod goes now.
  -- (The picked original elsewhere on disk is never touched.)
  if Generation.isGen3(S) then
    local cleanup = LayeredMap.describeImageCleanup(
      pcall(LayeredMap.removeUnusedMapImages, S))
    if cleanup then S.status = S.status .. " " .. cleanup:gsub("^%l", string.upper) .. "." end
  end
end

-- A map made from a PNG before maps became blocks: turn its picture cells
-- into FireRed blocks in place (other cells and layers stay).
local function sheetToBlocks(S, source, App)
  local MapBlocks = require("Gen3MapBlocks")
  local mapId = source.id or S.builderMapId
  local img, cols, rows, sheetId, mask = MapBlocks.pictureOf(S, mapId)
  if not img then S.status = tostring(cols) return end
  App.beginEditBatch()
  local rec, plan = MapBlocks.convert(S, mapId, img, cols, rows, sheetId, mask)
  if not rec then
    App.endEditBatch()
    S.status = "Could not make blocks: " .. tostring(plan)
    return
  end
  LayeredMap.dropUnusedSource(S, sheetId)
  S.builderSourceId = LayeredMap.runtimeSourceId(plan.pair)
  S.builderTile = rec.base
  App.markDirty()
  App.endEditBatch()
  S.status = MapBlocks.describe(plan, cols, rows)
end

local function usePngAsMap(S, source, App)
  if not (S.project and source and App) then return end
  local path = source.stencilImage
  if type(path) == "string" and path ~= "" then
    local image = Preview.image(S, path)
    if not image then
      S.status = "PNG could not be loaded"
      return
    end
    local iw, ih = image:getDimensions()
    applyImagePathAsMap(S, source, App, path, iw, ih)
    return
  end
  if not (S.path and App.pickFile) then return end
  App.pickFile("Map PNG", "PNG (*.png)|*.png|All files (*.*)|*.*",
    function(picked)
      local stem = App.assetBaseName(picked, "map.png")
      if not stem:lower():match("%.png$") then stem = stem .. ".png" end
      local rel = "assets/mapbuilder/sources/" .. stem
      App.importToMod(picked, rel, function(imported)
        if Preview.invalidatePath then Preview.invalidatePath(imported) end
        local image = Preview.image(S, imported)
        if not image then
          S.status = "Imported PNG could not be decoded"
          return
        end
        local iw, ih = image:getDimensions()
        applyImagePathAsMap(S, source, App, imported, iw, ih)
      end)
    end)
end

local function sortedKeys(bucket)
  local out = {}
  for key in pairs(bucket or {}) do out[#out + 1] = key end
  table.sort(out)
  return out
end

local function field(App, id, x, y, w, h, value, placeholder, tooltip)
  local result = Kit.textfield(id, x, y, w, h, value, placeholder, tooltip)
  if result ~= tostring(value or "") then App.markDirty() end
  return result
end

local function mapSource(S)
  local source = S.project and S.project.layeredMaps
    and S.project.layeredMaps[S.builderMapId]
  if source then LayeredMap.internSourceCells(source) end
  return source
end

function MapBuilder.importModel(S,path,App,target)
  local source=target or mapSource(S)
  if not source then S.status='Make the map editable before importing a model';return false end
  local model,index=require('CustomModels3D').import(source,path)
  if not model then S.status='Model import failed: '..tostring(index);return false end
  S.builderModelIndex=index;S.builderObjectKind='model';S.builderTool='visual_object'
  S.tab='maps3d';S.builderPropMount=0;S.builderTreeLean=0
  S.status='Imported '..model.name..' ('..math.floor(model.vertexCount/3)..' triangles). Drag a footprint to place it.'
  App.markDirty();return true
end

local function drawSourceTile(S, source, tile, x, y, size, alpha)
  return LayeredMap.drawSourceTile(S, source, tile, x, y, size, alpha)
end

local function refEqual(left, right)
  if left == right then return true end
  if type(left) ~= "table" or type(right) ~= "table" then return false end
  return left.source == right.source and left.tile == right.tile
end

local function activeLayer(S, source)
  S.builderLayer = clamp(S.builderLayer or 1, 1, math.max(1, #source.layers))
  return source.layers[S.builderLayer], S.builderLayer
end

local function brushRef(S)
  if not S.builderSourceId then return nil end
  return { source = S.builderSourceId, tile = S.builderTile or 0 }
end

local function stampCells(S)
  local stamp = S.builderStamp
  if type(stamp) == "table" and type(stamp.cells) == "table" and stamp.cells[1] then
    return stamp.cells, stamp.source or S.builderSourceId
  end
  if not S.builderSourceId then return nil end
  return { { dx = 0, dy = 0, tile = S.builderTile or 0 } }, S.builderSourceId
end

local function setStamp(S, sourceId, cells, stampId)
  S.builderSourceId = sourceId
  S.builderStamp = { source = sourceId, cells = cells, id = stampId }
  S.builderTile = cells[1] and cells[1].tile or 0
end

local function assemblyKey(sourceId, cells)
  local parts = { tostring(sourceId) }
  for i, cell in ipairs(cells or {}) do
    parts[#parts + 1] = string.format("%s:%s:%s",
      tostring(cell.dx), tostring(cell.dy), tostring(cell.tile))
  end
  return table.concat(parts, ",")
end

local function keepAssembly(S, stamp)
  if not (S.project and stamp and type(stamp.cells) == "table"
      and #stamp.cells > 0) then
    return
  end
  S.project.mapAssemblies = S.project.mapAssemblies or {}
  local key = assemblyKey(stamp.source, stamp.cells)
  for _, saved in ipairs(S.project.mapAssemblies) do
    if assemblyKey(saved.source, saved.cells) == key then return end
  end
  local copy = {}
  for i, cell in ipairs(stamp.cells) do
    copy[i] = { dx = cell.dx, dy = cell.dy, tile = cell.tile }
  end
  S.project.mapAssemblies[#S.project.mapAssemblies + 1] = {
    source = stamp.source or S.builderSourceId,
    cells = copy,
    name = "Group " .. tostring(#S.project.mapAssemblies + 1),
  }
end

local function clearStamp(S)
  S.builderStamp = nil
end

function MapBuilder.useStartingBrush(S, source)
  S.builderSourceId = LayeredMap.startingSourceId(source)
  S.builderTile = source.startingTile and source.startingTile.tile or 0
  S._builderRevealTile = S.builderTile
  clearStamp(S)
end

local function sheetAssemblyCells(descriptor, tile0, tile1)
  local cols = math.max(1, descriptor.columns or 1)
  local count = math.max(0, descriptor.count or 0)
  local function xy(tile)
    tile = clamp(tile, 0, math.max(0, count - 1))
    return tile % cols, math.floor(tile / cols)
  end
  local x0, y0 = xy(tile0)
  local x1, y1 = xy(tile1)
  if x0 > x1 then x0, x1 = x1, x0 end
  if y0 > y1 then y0, y1 = y1, y0 end
  local cells = {}
  for y = y0, y1 do
    for x = x0, x1 do
      local tile = y * cols + x
      if tile < count then
        cells[#cells + 1] = { dx = x - x0, dy = y - y0, tile = tile }
      end
    end
  end
  return cells
end

local function runtimeAssemblyCells(block0, block1, columns, blockCount)
  columns = math.max(1, columns)
  blockCount = math.max(0, blockCount or 0)
  local function xy(block)
    block = clamp(block, 0, math.max(0, blockCount - 1))
    return block % columns, math.floor(block / columns)
  end
  local x0, y0 = xy(block0)
  local x1, y1 = xy(block1)
  if x0 > x1 then x0, x1 = x1, x0 end
  if y0 > y1 then y0, y1 = y1, y0 end
  local cells = {}
  for gy = y0, y1 do
    for gx = x0, x1 do
      local blockId = gy * columns + gx
      if blockId < blockCount then
        local ox, oy = (gx - x0) * 2, (gy - y0) * 2
        for dy = 0, 1 do
          for dx = 0, 1 do
            cells[#cells + 1] = {
              dx = ox + dx, dy = oy + dy,
              tile = blockId * 4 + dy * 2 + dx,
            }
          end
        end
      end
    end
  end
  return cells
end

-- Editing primitives

local function paintCell(S, source, x, y, App, erase, deferDirty, single)
  local layer, layerIndex = activeLayer(S, source)
  if not layer then return false end
  if erase or single or not S.builderStamp then
    local before = LayeredMap.getCell(source, layerIndex, x, y)
    local after = erase and nil or brushRef(S)
    if refEqual(before, after) then return false end
    LayeredMap.setCell(source, layerIndex, x, y, after)
    if after and layerIndex == 1 then
      local mode = LayeredMap.collisionForRef(S, after)
      if mode then LayeredMap.setCollision(source, x, y, mode) end
    end
    if not deferDirty then App.markDirty() end
    return true
  end
  local cells, srcId = stampCells(S)
  if not (cells and srcId) then return false end
  local changed = false
  for i = 1, #cells do
    local cell = cells[i]
    local px, py = x + cell.dx, y + cell.dy
    if px >= 0 and py >= 0
        and px < source.cellWidth and py < source.cellHeight then
      local after = { source = srcId, tile = cell.tile }
      local before = LayeredMap.getCell(source, layerIndex, px, py)
      if not refEqual(before, after) then
        LayeredMap.setCell(source, layerIndex, px, py, after)
        if layerIndex == 1 then
          local mode = LayeredMap.collisionForRef(S, after)
          if mode then LayeredMap.setCollision(source, px, py, mode) end
        end
        changed = true
      end
    end
  end
  if changed and not deferDirty then App.markDirty() end
  return changed
end

local EXIT_TYPES = {
  { id = "door", label = "Door", tip = "House / building door (COLL_DOOR)" },
  { id = "stairs", label = "Stairs", tip = "Indoor stairs (COLL_STAIRCASE)" },
  { id = "cave", label = "Cave", tip = "Cave mouth (COLL_CAVE)" },
  { id = "panel", label = "Pad", tip = "Warp panel / floor pad (COLL_WARP_PANEL)" },
  { id = "carpet", label = "Carpet", tip = "Walk in the chosen direction to warp (indoor exit mat)" },
}

local COLLISION_LABEL = {
  solid = "Wall", walk = "Land", grass = "Grass", water = "Water",
  shore = "Shore", ledge = "Ledge", face = "Cliff", cut = "Cut",
  door = "Door", stairs = "Stairs", cave = "Cave", panel = "Pad",
  carpet = "Carpet", whirlpool = "Whirlpool", waterfall = "Waterfall",
}

local COLLISION_TIP = {
  solid = "Wall — blocked from every direction",
  walk = "Land — walkable floor",
  grass = "Tall grass — can roll a wild encounter",
  water = "Water — surf only",
  shore = "Shore — land beside water",
  ledge = "Ledge — hop one-way in the chosen direction",
  face = "Cliff face. Paint N on the north side of a raised floor so you cannot walk through it from below",
  cut = "CUT tree — overlay on grass, or a tree on ground next to grass",
  door = "House / building door (COLL_DOOR)",
  stairs = "Indoor stairs (COLL_STAIRCASE)",
  cave = "Cave mouth (COLL_CAVE)",
  panel = "Warp panel / floor pad (COLL_WARP_PANEL)",
  carpet = "Carpet — walk in the chosen direction to take the warp",
  whirlpool = "Whirlpool — blocked; surf up and press A to cross with WHIRLPOOL",
  waterfall = "Waterfall — surf to the bottom, face up and use WATERFALL. Paint the full vertical climb; leave surfable water at both ends.",
}

local FACE_DIR_TIP = {
  up = "North face — blocks walking onto a raised floor from below",
  down = "South face — blocks walking south off a raised floor",
  left = "West face — blocks walking west onto a raised floor",
  right = "East face — blocks walking east onto a raised floor",
}

local LEDGE_DIR_TIP = {
  down = "Hop south over this ledge",
  left = "Hop west over this ledge",
  right = "Hop east over this ledge",
  up = "Hop north over this ledge",
}

local CARPET_DIR_TIP = {
  down = "Walk south to take this warp (indoor exit mat)",
  left = "Walk west to take this warp",
  right = "Walk east to take this warp",
  up = "Walk north to take this warp",
}

local WARP_DIRS = {
  { id = "down", label = "v" },
  { id = "left", label = "<" },
  { id = "right", label = ">" },
  { id = "up", label = "^" },
}

local function paintCollisionCell(S, source, x, y)
  local index = y * source.cellWidth + x + 1
  local mode
  if (S.builderTool or "") == "exits" then
    mode = S.builderExitType or "door"
    if mode == "carpet" then
      mode = "carpet_" .. (S.builderCarpetDir or "down")
    end
  else
    mode = S.builderCollision or "solid"
    if mode == "ledge" then
      mode = "ledge_" .. (S.builderLedgeDir or "down")
    elseif mode == "face" then
      mode = "face_" .. (S.builderFaceDir or "up")
    end
  end
  if source.collision[index] == mode then return false end
  return LayeredMap.setCollision(source, x, y, mode)
end

-- Visit every grid cell crossed by a quick mouse movement. Without this,
-- a fast drag only paints the cells sampled on rendered frames and leaves gaps.
local function visitCellLine(x0, y0, x1, y1, visit)
  local dx = math.abs(x1 - x0)
  local dy = math.abs(y1 - y0)
  local stepX = x0 < x1 and 1 or -1
  local stepY = y0 < y1 and 1 or -1
  local errorValue = dx - dy

  while true do
    visit(x0, y0)
    if x0 == x1 and y0 == y1 then break end
    local twiceError = 2 * errorValue
    if twiceError > -dy then
      errorValue = errorValue - dy
      x0 = x0 + stepX
    end
    if twiceError < dx then
      errorValue = errorValue + dx
      y0 = y0 + stepY
    end
  end
end

local function floodFill(S, source, x, y, App)
  local layer, layerIndex = activeLayer(S, source)
  if not layer then return end
  local replacement = brushRef(S)
  if not replacement then return end
  local target = LayeredMap.getCell(source, layerIndex, x, y)
  if refEqual(target, replacement) then return end
  local queue, cursor = { { x, y } }, 1
  local seen = {}
  local changed = false
  while cursor <= #queue do
    local point = queue[cursor]
    cursor = cursor + 1
    local px, py = point[1], point[2]
    local key = py * source.cellWidth + px + 1
    if not seen[key] and px >= 0 and py >= 0
        and px < source.cellWidth and py < source.cellHeight then
      seen[key] = true
      if refEqual(LayeredMap.getCell(source, layerIndex, px, py), target) then
        LayeredMap.setCell(source, layerIndex, px, py, replacement)
        changed = true
        queue[#queue + 1] = { px - 1, py }
        queue[#queue + 1] = { px + 1, py }
        queue[#queue + 1] = { px, py - 1 }
        queue[#queue + 1] = { px, py + 1 }
      end
    end
  end
  if changed then App.markDirty() end
end

local function normalizedRect(rect)
  if not rect then return nil end
  return math.min(rect.x0, rect.x1), math.min(rect.y0, rect.y1),
    math.max(rect.x0, rect.x1), math.max(rect.y0, rect.y1)
end

local function applyRectangle(S, source, rect, App, erase)
  local x0, y0, x1, y1 = normalizedRect(rect)
  if not x0 then return end
  local changed = false
  for y = y0, y1 do
    for x = x0, x1 do
      changed = paintCell(S, source, x, y, App, erase, false, true) or changed
    end
  end
  return changed
end

local function clearSelections(S, source, App, withinBatch)
  if not S.builderSelections or #S.builderSelections == 0 then return false end
  if not withinBatch then App.beginEditBatch() end
  local changed = false
  for _, rect in ipairs(S.builderSelections) do
    local x0, y0, x1, y1 = normalizedRect(rect)
    for y = math.max(0, y0), math.min(y1, source.cellHeight - 1) do
      for x = math.max(0, x0), math.min(x1, source.cellWidth - 1) do
        local index = y * source.cellWidth + x + 1
        for layerIndex, layer in ipairs(source.layers or {}) do
          if layer.cells[index] ~= nil then
            LayeredMap.setCell(source, layerIndex, x, y, nil)
            changed = true
          end
        end
        if source.collision[index] ~= "solid" then
          LayeredMap.setCollision(source, x, y, "solid")
          changed = true
        end
        for _, field in ipairs(NATIVE_CELL_FIELDS) do
          if source[field] and source[field][index] ~= nil then
            source[field][index] = nil
            changed = true
          end
        end
      end
    end
  end
  if changed then App.markDirty() end
  if not withinBatch then App.endEditBatch() end
  if changed then
    S.status = string.format("Cleared %d selected range(s)", #S.builderSelections)
  end
  return changed
end

local function selectionBounds(S)
  local minX, minY, maxX, maxY
  for _, rect in ipairs(S.builderSelections or {}) do
    local x0, y0, x1, y1 = normalizedRect(rect)
    minX, minY = math.min(minX or x0, x0), math.min(minY or y0, y0)
    maxX, maxY = math.max(maxX or x1, x1), math.max(maxY or y1, y1)
  end
  return minX, minY, maxX, maxY
end

local function captureSelection(S, source)
  local x0, y0, x1, y1 = selectionBounds(S)
  if not x0 then return nil end
  local clip = { width = x1 - x0 + 1, height = y1 - y0 + 1,
    layerCount = #source.layers, rects = {}, cells = {}, sources = {} }
  local copy = require("src.mods.Merge").deepCopy
  for _, rect in ipairs(S.builderSelections) do
    local left, top, right, bottom = normalizedRect(rect)
    left, top = math.max(0, left), math.max(0, top)
    right, bottom = math.min(right, source.cellWidth - 1), math.min(bottom, source.cellHeight - 1)
    if left <= right and top <= bottom then
      clip.rects[#clip.rects + 1] = {
        x0 = left - x0, y0 = top - y0, x1 = right - x0, y1 = bottom - y0,
      }
    end
    for y = top, bottom do
      for x = left, right do
        local dx, dy = x - x0, y - y0
        local ci = dy * clip.width + dx
        if not clip.cells[ci] then
          local index = y * source.cellWidth + x + 1
          local cell = { layers = {}, collision = source.collision[index] or "solid" }
          for layerIndex = 1, clip.layerCount do
            local ref = LayeredMap.getCell(source, layerIndex, x, y)
            if ref then
              cell.layers[layerIndex] = {source = ref.source, tile = ref.tile}
              clip.sources[ref.source] = math.max(clip.sources[ref.source] or 0, ref.tile)
            end
          end
          for _, field in ipairs(NATIVE_CELL_FIELDS) do
            cell[field] = copy(source[field] and source[field][index])
          end
          local bridgeTile = cell.gen3Bridges and cell.gen3Bridges.tile
          if bridgeTile then
            clip.sources[bridgeTile.source] = math.max(clip.sources[bridgeTile.source] or 0, bridgeTile.tile)
          end
          clip.cells[ci] = cell
        end
      end
    end
  end
  return next(clip.cells) and clip or nil
end

local function copySelection(S, source)
  local clip = captureSelection(S, source)
  if not clip then S.status = "Select cells to copy"; return false end
  S.builderClip = clip
  S.status = string.format("Copied %dx%d cells across all layers",
    clip.width, clip.height)
  return true
end

local function writeSelection(S, source, App, clip, destX, destY)
  local changed = false
  local copy = require("src.mods.Merge").deepCopy
  for ci, cell in pairs(clip.cells) do
    local px, py = destX + ci % clip.width, destY + math.floor(ci / clip.width)
    if px >= 0 and py >= 0 and px < source.cellWidth and py < source.cellHeight then
      for layerIndex = 1, math.min(#source.layers, clip.layerCount) do
        local ref = cell.layers[layerIndex]
        if not refEqual(LayeredMap.getCell(source, layerIndex, px, py), ref) then
          LayeredMap.setCell(source, layerIndex, px, py, ref)
          changed = true
        end
      end
      local index = py * source.cellWidth + px + 1
      if source.collision[index] ~= cell.collision then
        changed = LayeredMap.setCollision(source, px, py, cell.collision) or changed
      end
      if source.gen3Collision then
        for _, field in ipairs(NATIVE_CELL_FIELDS) do
          local value = cell[field]
          local bucket = source[field]
          if value ~= (bucket and bucket[index]) then
            bucket = bucket or {}
            source[field] = bucket
            bucket[index] = copy(value)
          changed = true
          end
        end
      end
    end
  end
  if changed then App.markDirty() end
  S.builderSelections = {}
  for _, rect in ipairs(clip.rects) do
    local x0, y0 = math.max(0, destX + rect.x0), math.max(0, destY + rect.y0)
    local x1 = math.min(source.cellWidth - 1, destX + rect.x1)
    local y1 = math.min(source.cellHeight - 1, destY + rect.y1)
    if x0 <= x1 and y0 <= y1 then
      S.builderSelections[#S.builderSelections + 1] = {x0 = x0, y0 = y0, x1 = x1, y1 = y1}
    end
  end
  return changed
end

local function pasteSelection(S, source, App, atPointer)
  local clip = S.builderClip
  if not clip then S.status = "Copy a selection first"; return false end
  for id, tile in pairs(clip.sources) do
    local desc = LayeredMap.sourceDescriptor(S, id)
    if not desc or tile >= (desc.count or 0) then
      S.status = "Paste needs the original tileset: " .. id
      return false
    end
  end
  local x, y = selectionBounds(S)
  if S.builderHoverMap == source.id and (not x or (atPointer and S._mapHoverCx ~= nil)) then
    x, y = S.builderHoverX, S.builderHoverY
  end
  App.beginEditBatch()
  local changed = writeSelection(S, source, App, clip,
    clamp(x or 0, 0, source.cellWidth - 1), clamp(y or 0, 0, source.cellHeight - 1))
  App.endEditBatch()
  S.status = changed and "Pasted cells" or "Paste made no changes"
  return changed
end

local function moveSelectedTiles(S, source, dx, dy, App)
  if dx == 0 and dy == 0 then return end
  local x0, y0, x1, y1 = selectionBounds(S)
  if not x0 then S.status = "Select a range first"; return end
  if x0 + dx < 0 or y0 + dy < 0
      or x1 + dx >= source.cellWidth or y1 + dy >= source.cellHeight then
    S.status = "Selection is at the map edge"
    return
  end
  local clip = captureSelection(S, source)
  if not clip then return end
  App.beginEditBatch()
  clearSelections(S, source, App, true)
  writeSelection(S, source, App, clip, x0 + dx, y0 + dy)
  App.endEditBatch()
  S.status = "Moved selected cells"
end

local function moveSelectionOutline(S, source, dx, dy)
  for i, rect in ipairs(S.builderSelections) do
    S.builderSelections[i] = MapSelection.adjust(rect, "move", dx, dy, source.cellWidth, source.cellHeight)
  end
end

local function sourceAtCell(S, source, x, y)
  for index = #source.layers, 1, -1 do
    local layer = source.layers[index]
    if layer.visible ~= false then
      local ref = LayeredMap.getCell(source, index, x, y)
      if ref then return ref, index end
    end
  end
  return nil
end

-- Warp placement workflow

-- Placement is a short state machine: source, destination, and optionally a
-- custom return point. Changing the selected map between clicks is expected.
local function ensureLayeredDestination(S, App)
  if mapSource(S) then return true end
  local source, err = LayeredMap.convertMap(S, S.builderMapId)
  if not source then
    S.status = "Convert failed: " .. tostring(err)
    return false
  end
  S.builderLayer = 1
  App.markDirty()
  S.status = "Converted " .. S.builderMapId .. " to editable layers"
  return true
end

local function completeWarp(S, App, point)
  local draft = S.builderWarpDraft
  local mode = S.builderWarpMode or "two_way"
  if not draft then
    S.builderWarpDraft = { phase = "destination", from = point, mode = mode }
    S.status = "Source placed — select a destination map and click its arrival cell"
    return
  end
  if draft.phase == "destination" then
    if mode == "custom_return" then
      draft.destination = point
      draft.phase = "return"
      S.status = "Arrival placed — select any map and click the return destination"
      return
    end
    local ok, err = LayeredMap.createWarpLink(
      S.project, mode, draft.from, point)
    if ok then
      S.builderWarpDraft = nil
      App.markDirty()
      S.status = mode == "two_way" and "Created two-way warp"
        or "Created one-way warp"
    else
      S.status = "Warp failed: " .. tostring(err)
    end
    return
  end
  local ok, err = LayeredMap.createWarpLink(
    S.project, "custom_return", draft.from, draft.destination, point)
  if ok then
    S.builderWarpDraft = nil
    App.markDirty()
    S.status = "Created warp with a custom return destination"
  else
    S.status = "Warp failed: " .. tostring(err)
  end
end

-- Canvas rendering and input

local function drawChecker(x, y, size)
  local half = size / 2
  love.graphics.setColor(0.16, 0.18, 0.22, 1)
  love.graphics.rectangle("fill", x, y, size, size)
  love.graphics.setColor(0.2, 0.22, 0.27, 1)
  love.graphics.rectangle("fill", x, y, half, half)
  love.graphics.rectangle("fill", x + half, y + half, half, half)
end

local function drawSelections(S, moveX, moveY)
  local adjusting=S._builderDrag and S._builderDrag.selectionIndex
  for index, rect in ipairs(S.builderSelections or {}) do
    if index==adjusting and S.builderRangeDraft then rect=S.builderRangeDraft end
    local x0, y0, x1, y1 = normalizedRect(rect)
    x0, y0, x1, y1 = x0 + moveX, y0 + moveY, x1 + moveX, y1 + moveY
    love.graphics.setColor(0.25, 0.65, 1, 0.18)
    love.graphics.rectangle("fill", x0 * CELL, y0 * CELL,
      (x1 - x0 + 1) * CELL, (y1 - y0 + 1) * CELL)
    love.graphics.setColor(0.35, 0.75, 1, 0.95)
    love.graphics.rectangle("line", x0 * CELL + 0.5, y0 * CELL + 0.5,
      (x1 - x0 + 1) * CELL - 1, (y1 - y0 + 1) * CELL - 1)
    if S.builderTool == "select" then
      local size = 6 * Kit.scale / (S.builderZoom or 1)
      for _,point in ipairs({{x0,y0},{(x0+x1+1)/2,y0},{x1+1,y0},
          {x0,(y0+y1+1)/2},{x1+1,(y0+y1+1)/2},
          {x0,y1+1},{(x0+x1+1)/2,y1+1},{x1+1,y1+1}}) do
        love.graphics.rectangle("fill",point[1]*CELL-size/2,point[2]*CELL-size/2,size,size)
      end
    end
  end
  if S.builderRangeDraft and not adjusting then
    local x0, y0, x1, y1 = normalizedRect(S.builderRangeDraft)
    love.graphics.setColor(1, 0.75, 0.25, 0.22)
    love.graphics.rectangle("fill", x0 * CELL, y0 * CELL,
      (x1 - x0 + 1) * CELL, (y1 - y0 + 1) * CELL)
  end
end

local function dragOffset(source, drag, x, y)
  local dx = math.floor(x - drag.mouseX + 0.5)
  local dy = math.floor(y - drag.mouseY + 0.5)
  if drag.moveBounds then
    local b = drag.moveBounds
    dx = clamp(dx, -b.x0, source.cellWidth - 1 - b.x1)
    dy = clamp(dy, -b.y0, source.cellHeight - 1 - b.y1)
  end
  return dx, dy
end

local function dragSelection(source, drag, x, y)
  if drag.selectionIndex then
    local dx, dy = dragOffset(source, drag, x, y)
    return MapSelection.adjust(drag.original, drag.handle, dx, dy, source.cellWidth, source.cellHeight)
  end
  return {x0 = drag.x0, y0 = drag.y0,
    x1 = clamp(math.floor(x), 0, source.cellWidth - 1),
    y1 = clamp(math.floor(y), 0, source.cellHeight - 1)}
end

local function copyPathCells(cells)
  local out = {}
  if type(cells) ~= "table" then return out end
  for i, cell in ipairs(cells) do
    out[i] = { x = cell.x or 0, y = cell.y or 0 }
  end
  return out
end

local function pathCellIndex(cells, cx, cy)
  if type(cells) ~= "table" then return nil end
  for i = #cells, 1, -1 do
    if (cells[i].x or 0) == cx and (cells[i].y or 0) == cy then
      return i
    end
  end
  return nil
end

local function drawWalkPath(cells, kind)
  if type(cells) ~= "table" or #cells == 0 then return end
  local draft = kind == "draft"
  local ghost = kind == "ghost"
  local fillA = ghost and 0.22 or (draft and 0.5 or 0.22)
  local lineA = ghost and 0.7 or (draft and 1 or 0.45)
  love.graphics.setLineWidth(draft and 2.5 or 1.5)
  for i, cell in ipairs(cells) do
    local px, py = (cell.x or 0) * CELL, (cell.y or 0) * CELL
    if draft and i == #cells then
      love.graphics.setColor(1, 0.85, 0.15, 0.55)
    elseif draft and i == 1 then
      love.graphics.setColor(0.15, 1, 0.45, 0.55)
    else
      love.graphics.setColor(0.1, 0.9, 1, fillA)
    end
    love.graphics.rectangle("fill", px, py, CELL, CELL)
    love.graphics.setColor(1, 1, 1, draft and 0.95 or lineA)
    love.graphics.rectangle("line", px + 0.5, py + 0.5, CELL - 1, CELL - 1)
    if i > 1 then
      local prev = cells[i - 1]
      love.graphics.setColor(0.1, 0.95, 1, lineA)
      love.graphics.line(
        (prev.x or 0) * CELL + CELL / 2, (prev.y or 0) * CELL + CELL / 2,
        px + CELL / 2, py + CELL / 2)
    end
    if draft then
      love.graphics.setColor(0.04, 0.1, 0.14, 0.9)
      love.graphics.circle("fill", px + CELL / 2, py + CELL / 2, 4.5)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.circle("line", px + CELL / 2, py + CELL / 2, 4.5)
    end
  end
  love.graphics.setLineWidth(1)
  love.graphics.setColor(1, 1, 1, 1)
end

local function seedBuilderPath(S)
  S.builderPath = S.builderPath or { cells = {}, target = "player" }
  if #(S.builderPath.cells or {}) > 0 then return end
  local Maps = require("Maps")
  local map = Maps.resolveMap(S, S.builderMapId or S.mapId)
  local obj = map and map.objects and map.objects[S.mapObjectIndex]
  local cells = Maps.walkPathCells(obj)
  if not cells then return end
  S.builderPath.cells = copyPathCells(cells)
  if type(obj.walkPath) == "table" and obj.walkPath.target then
    S.builderPath.target = obj.walkPath.target
  end
end

local function drawGhostPen(S, cx, cy)
  local tool = S.builderTool or "pencil"
  if tool ~= "pencil" then return end
  local cells, srcId = stampCells(S)
  if not (cells and srcId) then return end
  local desc = LayeredMap.sourceDescriptor(S, srcId)
  if not desc then return end
  local w, h = 1, 1
  for i = 1, #cells do
    w = math.max(w, cells[i].dx + 1)
    h = math.max(h, cells[i].dy + 1)
    drawSourceTile(S, desc, cells[i].tile,
      (cx + cells[i].dx) * CELL, (cy + cells[i].dy) * CELL, CELL, 0.45)
  end
  love.graphics.setColor(0.35, 0.85, 1, 0.55)
  love.graphics.rectangle("line", cx * CELL + 0.5, cy * CELL + 0.5,
    w * CELL - 1, h * CELL - 1)
  love.graphics.setColor(1, 1, 1, 1)
end

local function drawWarpNodes(S, source)
  for _, node in ipairs(LayeredMap.nodesForMap(S.project, S.builderMapId)) do
    local cx, cy = node.x * CELL + CELL / 2, node.y * CELL + CELL / 2
    local selected = S.builderWarpNodeId == node.id
    love.graphics.setColor(node.active and 1 or 0.25,
      node.active and 0.38 or 0.7, node.active and 0.18 or 1, 0.82)
    love.graphics.circle("fill", cx, cy, selected and 6 or 5)
    love.graphics.setColor(1, 1, 1, 0.95)
    love.graphics.circle("line", cx, cy, selected and 7 or 6)
  end
end

local function neighborsEnabled(S)
  return S.mapShowNeighbors == true
end

local function neighborExtents(S, source)
  local x0, y0 = 0, 0
  local x1 = source.cellWidth * CELL
  local y1 = source.cellHeight * CELL
  if not neighborsEnabled(S) then return x0, y0, x1, y1 end
  local mapRec = S.project and S.project.maps and S.project.maps[source.id]
  local Maps = require("Maps")
  if not (mapRec and Maps.directNeighbors) then return x0, y0, x1, y1 end
  for _, nb in ipairs(Maps.directNeighbors(S, mapRec)) do
    local nw = math.max(1, tonumber(nb.def.width) or 1) * 32
    local nh = math.max(1, tonumber(nb.def.height) or 1) * 32
    if nb.ox < x0 then x0 = nb.ox end
    if nb.oy < y0 then y0 = nb.oy end
    if nb.ox + nw > x1 then x1 = nb.ox + nw end
    if nb.oy + nh > y1 then y1 = nb.oy + nh end
  end
  return x0, y0, x1, y1
end

local function fitCanvas(S, source, viewW, viewH)
  local mapW = math.max(1, source.cellWidth * CELL)
  local mapH = math.max(1, source.cellHeight * CELL)
  local zoom = math.min(viewW / mapW, viewH / mapH)
  zoom = clamp(zoom, 0.25, 6)
  S.builderZoom = zoom
  S.builderCamX = (mapW - viewW / zoom) / 2
  S.builderCamY = (mapH - viewH / zoom) / 2
  S._builderCamMapId = source.id
end

local function clampBuilderCam(S, source, viewW, viewH, zoom)
  local x0, y0, x1, y1 = neighborExtents(S, source)
  local pad = CELL * 2
  x0, y0, x1, y1 = x0 - pad, y0 - pad, x1 + pad, y1 + pad
  local worldW, worldH = viewW / zoom, viewH / zoom
  local minX, maxX, minY, maxY
  local bw, bh = x1 - x0, y1 - y0
  if bw <= worldW then
    minX = x0 + (bw - worldW) / 2
    maxX = minX
  else
    minX, maxX = x0, x1 - worldW
  end
  if bh <= worldH then
    minY = y0 + (bh - worldH) / 2
    maxY = minY
  else
    minY, maxY = y0, y1 - worldH
  end
  local x = tonumber(S.builderCamX) or 0
  local y = tonumber(S.builderCamY) or 0
  if x < minX then x = minX elseif x > maxX then x = maxX end
  if y < minY then y = minY elseif y > maxY then y = maxY end
  S.builderCamX, S.builderCamY = x, y
end

local function drawConnectedNeighbors(S, source, camX, camY, viewW, viewH)
  if not neighborsEnabled(S) then return end
  local mapRec = S.project and S.project.maps and S.project.maps[source.id]
  local Maps = require("Maps")
  if not (mapRec and Maps.directNeighbors) then return end
  for _, nb in ipairs(Maps.directNeighbors(S, mapRec)) do
    local nw = math.max(1, tonumber(nb.def.width) or 1) * 32
    local nh = math.max(1, tonumber(nb.def.height) or 1) * 32
    if not (nb.ox + nw < camX or nb.oy + nh < camY
        or nb.ox > camX + viewW or nb.oy > camY + viewH) then
      local localCamX, localCamY = camX - nb.ox, camY - nb.oy
      love.graphics.push()
      love.graphics.translate(nb.ox, nb.oy)
      -- Undo the renderer's camera translate so tiles stay in local space,
      -- while still passing the visible rect for cell culling.
      love.graphics.push()
      love.graphics.translate(localCamX, localCamY)
      love.graphics.setColor(1, 1, 1, 0.82)
      local layered = S.project.layeredMaps and S.project.layeredMaps[nb.id]
      if layered and LayeredMap.previewRenderer then
        local okR, renderer = pcall(LayeredMap.previewRenderer, S, layered, nb.id)
        if okR and renderer then
          renderer:draw(localCamX, localCamY, viewW, viewH)
        end
      else
        local ok, loaded = Maps.loadEditorMap(S, nb.id)
        if ok and loaded and loaded.renderer then
          local draw = loaded.renderer.drawMapOnly or loaded.renderer.draw
          if draw then
            draw(loaded.renderer, localCamX, localCamY, viewW, viewH)
          end
        end
      end
      love.graphics.pop()
      require("MapElevations").draw(S, nb.id, localCamX, localCamY, viewW, viewH)
      love.graphics.setColor(0.27, 0.59, 1, 0.7)
      love.graphics.rectangle("line", 0.5, 0.5, nw - 1, nh - 1)
      love.graphics.pop()
    end
  end
end

local function drawCanvas(S, source, x, y, w, h, App)
  local resolveSource = LayeredMap.sourceResolver(S)
  local pad = 8 * Kit.scale
  local vx, vy = x + pad, y + pad
  local vw, vh = math.max(1, w - pad * 2 - 14 * Kit.scale), math.max(1, h - pad * 2 - 14 * Kit.scale)
  if S._builderDoFit or S.builderZoom == nil then
    S._builderDoFit = nil
    fitCanvas(S, source, vw, vh)
  end
  local zoom = clamp(S.builderZoom or 1, 0.25, 8)
  S.builderZoom = zoom
  if S._builderCamMapId ~= source.id then
    S._builderCamMapId = source.id
    S.builderCamX = (source.cellWidth * CELL - vw / zoom) / 2
    S.builderCamY = (source.cellHeight * CELL - vh / zoom) / 2
  end
  clampBuilderCam(S, source, vw, vh, zoom)

  S._builderZoomViewport = {x=vx,y=vy,w=vw,h=vh}
  local ex0,ey0,ex1,ey1=neighborExtents(S,source)
  ex0,ey0,ex1,ey1=ex0-CELL*2,ey0-CELL*2,ex1+CELL*2,ey1+CELL*2
  local function bar(axis,bx,by,length,low,high,visible,key)
    local thickness=10*Kit.scale
    local total=high-low
    local value=S[key] or low
    local extent=math.min(length,math.max(20*Kit.scale,length*visible/math.max(visible,total)))
    local travel=length-extent
    local range=math.max(0,total-visible)
    local offset=range>0 and clamp((value-low)/range,0,1)*travel or 0
    local bw,bh=axis=="x" and length or thickness,axis=="x" and thickness or length
    if Kit.mouseClicked and Kit.hit(bx,by,bw,bh) and not Kit.blockClicks then
      S._builderScrollDrag={axis=axis}
    end
    if S._builderScrollDrag and S._builderScrollDrag.axis==axis then
      if love.mouse.isDown(1) and not Kit.blockClicks then
        local pos=axis=="x" and Kit.mouseX-bx or Kit.mouseY-by
        S[key]=low+(travel>0 and clamp((pos-extent/2)/travel,0,1) or 0)*range
      else S._builderScrollDrag=nil end
    end
    love.graphics.setColor(.2,.24,.3,1)
    love.graphics.rectangle("fill",bx,by,bw,bh,4,4)
    love.graphics.setColor(.35,.6,.85,range>0 and .9 or .35)
    love.graphics.rectangle("fill",bx+(axis=="x" and offset or 0),by+(axis=="y" and offset or 0),axis=="x" and extent or thickness,axis=="y" and extent or thickness,4,4)
  end
  bar("x",vx,vy+vh+3*Kit.scale,vw,ex0,ex1,vw/zoom,"builderCamX")
  bar("y",vx+vw+3*Kit.scale,vy,vh,ey0,ey1,vh/zoom,"builderCamY")
  love.graphics.setScissor(math.floor(vx), math.floor(vy),
    math.ceil(vw), math.ceil(vh))
  love.graphics.push()
  love.graphics.translate(vx, vy)
  love.graphics.scale(zoom, zoom)
  love.graphics.translate(-(S.builderCamX or 0), -(S.builderCamY or 0))

  local camX, camY = S.builderCamX or 0, S.builderCamY or 0
  local cellX = ((Kit.mouseX - vx) / zoom + camX) / CELL
  local cellY = ((Kit.mouseY - vy) / zoom + camY) / CELL
  local selectionDrag = S._builderDrag
  if selectionDrag and selectionDrag.tool == "select"
      and (selectionDrag.source ~= source or S.builderTool ~= "select") then
    S._builderDrag, S.builderRangeDraft = nil, nil
    selectionDrag = nil
  end
  local moveX, moveY = 0, 0
  local previewIndex
  if selectionDrag and selectionDrag.moveBounds and not Kit.blockClicks then
    moveX, moveY = dragOffset(source, selectionDrag, cellX, cellY)
    if selectionDrag.moveTiles and (moveX ~= 0 or moveY ~= 0) then
      local ranges = S.builderSelections
      previewIndex = function(cx, cy)
        local sx, sy = cx - moveX, cy - moveY
        if MapSelection.contains(ranges, sx, sy) then return sy * source.cellWidth + sx + 1 end
        if MapSelection.contains(ranges, cx, cy) then return 0 end
        return cy * source.cellWidth + cx + 1
      end
    end
  end
  local viewW, viewH = vw / zoom, vh / zoom
  local viewX0 = math.floor(camX / CELL) - 1
  local viewY0 = math.floor(camY / CELL) - 1
  local viewX1 = math.floor((camX + viewW) / CELL) + 1
  local viewY1 = math.floor((camY + viewH) / CELL) + 1
  local x0 = math.max(0, viewX0)
  local y0 = math.max(0, viewY0)
  local x1 = math.min(source.cellWidth - 1, viewX1)
  local y1 = math.min(source.cellHeight - 1, viewY1)
  love.graphics.setColor(0.16, 0.18, 0.22, 1)
  love.graphics.rectangle("fill", viewX0 * CELL, viewY0 * CELL,
    math.max(0, viewX1 - viewX0 + 1) * CELL,
    math.max(0, viewY1 - viewY0 + 1) * CELL)

  -- GFX > Day & night preview: tiles as they look at that time (outdoor
  -- map types only; not while passage colours are shown).
  local dayNightPreview = Generation.isGen3(S)
    and (S.builderTool or "pencil") ~= "collision" and (S.builderTool or "") ~= "exits"
    and not S.mapShowCollision
    and require("Gen3DayNight").beginMapPreview(S, source.id)

  -- One 32x32 block of Gen 2 border around this map — not the whole camera.
  local BORDER = 2
  local mapRec = S.project.maps and S.project.maps[source.id]
  local borderTs = (mapRec and mapRec._gen3Border or {}).pair or source.baseTileset
    or (mapRec and mapRec.tileset)
  local borderSource = (mapRec and mapRec._borderExplicit and mapRec._borderSource)
    or LayeredMap.pngStyleSource(borderTs) or LayeredMap.runtimeSourceId(borderTs)
  local borderDesc = resolveSource(borderSource)
  if borderDesc then
    local bx0 = math.max(viewX0, -BORDER)
    local by0 = math.max(viewY0, -BORDER)
    local bx1 = math.min(viewX1, source.cellWidth - 1 + BORDER)
    local by1 = math.min(viewY1, source.cellHeight - 1 + BORDER)
    for cy = by0, by1 do
      for cx = bx0, bx1 do
        if cx < 0 or cy < 0
            or cx >= source.cellWidth or cy >= source.cellHeight then
          local tile = LayeredMap.borderCellTile(mapRec, cx, cy)
          drawSourceTile(S, borderDesc, tile, cx * CELL, cy * CELL, CELL, 1)
        end
      end
    end
  end

  drawConnectedNeighbors(S, source, camX, camY, viewW, viewH)

  for cy = y0, y1 do
    for cx = x0, x1 do
      local dx, dy = cx * CELL, cy * CELL
      local index = previewIndex and previewIndex(cx, cy) or cy * source.cellWidth + cx + 1
      for _, layer in ipairs(source.layers or {}) do
        if layer.visible ~= false then
          local ref = layer.cells[index]
          if ref then
            local tileSource = resolveSource(ref.source)
            drawSourceTile(S, tileSource, ref.tile, dx, dy, CELL,
              clamp(layer.opacity or 1, 0, 1))
          end
        end
      end
      local bridge=(source.gen3Bridges or {})[index]
      if bridge then
        if bridge.tile then drawSourceTile(S,resolveSource(bridge.tile.source),bridge.tile.tile,dx,dy,CELL,1) end
        if S.builderTool=="bridge" then
          love.graphics.setColor(bridge.kind=="entrance" and 0 or 1,1,bridge.kind=="entrance" and 0.4 or 0,0.9)
          love.graphics.rectangle("line",dx+1,dy+1,CELL-2,CELL-2)
        end
      end
      if (S.builderTool or "pencil") == "collision"
          or (S.builderTool or "") == "exits"
          or S.mapShowCollision then
        local mode = source.collision[index] or "solid"
        local colors = {
          solid = { 1, 0.2, 0.2 }, walk = { 0.2, 1, 0.4 },
          grass = { 1, 0.2, 0.9 }, water = { 0.15, 0.55, 1 },
          shore = { 0.95, 0.75, 0.25 }, cut = { 0.45, 0.7, 0.15 },
          door = { 1, 0.85, 0.15 }, stairs = { 0.7, 0.55, 1 },
          cave = { 0.55, 0.35, 0.15 }, panel = { 1, 0.45, 0.15 },
          carpet_down = { 0.2, 0.85, 0.75 }, carpet_up = { 0.2, 0.85, 0.75 },
          carpet_left = { 0.2, 0.85, 0.75 }, carpet_right = { 0.2, 0.85, 0.75 },
          carpet = { 0.2, 0.85, 0.75 },
          ledge_down = { 1, 0.55, 0.15 }, ledge_up = { 1, 0.55, 0.15 },
          ledge_left = { 1, 0.55, 0.15 }, ledge_right = { 1, 0.55, 0.15 },
          ledge = { 1, 0.55, 0.15 },
          face_up = { 0.95, 0.45, 0.2 }, face_down = { 0.95, 0.45, 0.2 },
          face_left = { 0.95, 0.45, 0.2 }, face_right = { 0.95, 0.45, 0.2 },
          face = { 0.95, 0.45, 0.2 },
          whirlpool = { 0.55, 0.35, 1 },
          waterfall = { 0.2, 0.75, 1 },
        }
        local color = colors[mode] or colors.solid
        love.graphics.setColor(color[1], color[2], color[3], 0.28)
        love.graphics.rectangle("fill", dx, dy, CELL, CELL)
      end
    end
  end
  if dayNightPreview then
    require("Gen3DayNight").endPreview()
    require("Gen3DayNight").drawMapNight(S, source, x0, y0, x1, y1, CELL, previewIndex)
  end
  drawMapStencil(S, source)
  require("MapElevations").draw(S, source.id, camX, camY, viewW, viewH)
  if S.mapShowGrid ~= false then
    love.graphics.setColor(1, 1, 1, 0.18)
    local mapW, mapH = source.cellWidth * CELL, source.cellHeight * CELL
    for gx = x0, x1 + 1 do
      local px = gx * CELL
      love.graphics.line(px, y0 * CELL, px, math.min(mapH, (y1 + 1) * CELL))
    end
    for gy = y0, y1 + 1 do
      local py = gy * CELL
      love.graphics.line(x0 * CELL, py, math.min(mapW, (x1 + 1) * CELL), py)
    end
  end
  local mapPx = source.cellWidth * CELL
  local mapPy = source.cellHeight * CELL
  love.graphics.setColor(0.12, 0.12, 0.14, 0.9)
  love.graphics.rectangle("line", -1, -1, mapPx + 2, mapPy + 2)
  love.graphics.setColor(0.35, 0.95, 0.5, 1)
  love.graphics.rectangle("line", 0, 0, mapPx, mapPy)
  if S.builderTool=="visual_object" then
    local objects=require("MapObjects3D")
    objects.draw2D(source)
    local map=require("Maps").resolveMap(S,source.id)
    require("MapNavigation3D").draw2D(source,map and map.warps,objects.objects(source))
  end
  if S.builderTool=="visual_height" then require("MapPreview3D").draw2D(source,x0,y0,x1,y1) end
  drawSelections(S, moveX, moveY)
  drawWarpNodes(S, source)
  if S.mapWorkspace then
    local Maps = require("Maps")
    Maps.drawEventOverlays(S)
    local hooks = S.project and S.project.mapHooks
      and S.project.mapHooks[S.builderMapId or S.mapId]
    if hooks and hooks.onStepCells then
      for i, cell in ipairs(hooks.onStepCells) do
        love.graphics.setColor(0.85, 0.25, 1, 0.32)
        love.graphics.rectangle("fill",
          (cell.x or 0) * CELL, (cell.y or 0) * CELL, CELL, CELL)
        if S.eventHookCellIdx == i then
          love.graphics.setColor(0.95, 0.45, 1, 0.95)
          love.graphics.rectangle("line",
            (cell.x or 0) * CELL + 0.5, (cell.y or 0) * CELL + 0.5,
            CELL - 1, CELL - 1)
        end
      end
    end
    local mapDef = Maps.resolveMap(S, S.builderMapId or S.mapId)
    if mapDef then
      for _, obj in ipairs(mapDef.objects or {}) do
        drawWalkPath(Maps.walkPathCells(obj), "bound")
      end
    end
    drawWalkPath(S.builderPath and S.builderPath.cells, "draft")
    love.graphics.setColor(1, 1, 1, 1)
  end
  do
    local hoverCx = math.floor(((Kit.mouseX - vx) / zoom + (S.builderCamX or 0)) / CELL)
    local hoverCy = math.floor(((Kit.mouseY - vy) / zoom + (S.builderCamY or 0)) / CELL)
    if Kit.hit(vx, vy, vw, vh)
        and hoverCx >= 0 and hoverCy >= 0
        and hoverCx < source.cellWidth and hoverCy < source.cellHeight then
      drawGhostPen(S, hoverCx, hoverCy)
      if (S.builderTool or "") == "path" then
        local cells = S.builderPath and S.builderPath.cells
        local last = cells and cells[#cells]
        if not last or last.x ~= hoverCx or last.y ~= hoverCy then
          drawWalkPath({
            last or { x = hoverCx, y = hoverCy },
            { x = hoverCx, y = hoverCy },
          }, "ghost")
        end
      end
    end
  end
  love.graphics.pop()
  love.graphics.setScissor()
  -- GFX > Day & night: preview the map at any time of day.
  S._g3DayNightBarRect = nil
  if Generation.isGen3(S) then
    require("Gen3DayNightPanel").mapTimeBar(S, App, vx, vy, vw, vh, source.id)
  end

  local over = Kit.hit(vx, vy, vw, vh) and not S._builderScrollDrag and not require("Gen3DayNightPanel").mapBarHit(S)
  S._builderViewHit = over
  S._builderSelectViewport = {x=vx,y=vy,w=vw,h=vh}
  local cx, cy = math.floor(cellX), math.floor(cellY)
  local inMap = cx >= 0 and cy >= 0
    and cx < source.cellWidth and cy < source.cellHeight
  if over and inMap then
    S.builderHoverX, S.builderHoverY = cx, cy
    S.builderHoverMap = source.id
    S._mapHoverCx, S._mapHoverCy = cx, cy
  else
    S._mapHoverCx, S._mapHoverCy = nil, nil
  end

  local middle = love.mouse and love.mouse.isDown and love.mouse.isDown(3)
  local rmb = love.mouse and love.mouse.isDown and love.mouse.isDown(2)
  local space = love.keyboard and love.keyboard.isDown
    and (love.keyboard.isDown("space") or love.keyboard.isDown("lalt"))
  local ctrl = love.keyboard and love.keyboard.isDown
    and (love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")
      or love.keyboard.isDown("lgui") or love.keyboard.isDown("rgui"))
  local tool = S.builderTool or "pencil"
  if tool == "elevation" and S.builderElevationMode == "fill" then tool = "elevation_fill"
  elseif tool == "elevation" and S.builderElevationMode == "rectangle" then tool = "elevation_rectangle" end
  local eventTool = EVENT_TOOL_BY_ID[tool]
  local panning = tool == "pan" or middle or space
  local stencilReady = type(source.stencilImage) == "string"
    and source.stencilImage ~= ""
    and source.stencilVisible ~= false
  local selectionHit = ctrl and tool == "select" and MapSelection.hit(S.builderSelections or {},
    cellX, cellY, 6 * Kit.scale / zoom / CELL)
  local movingStencil = stencilReady and not panning
    and (S.builderStencilMove or (ctrl and not selectionHit))
  local stencilDrag = S._builderDrag and S._builderDrag.stencil
  local stencilHandled = false
  if not Kit.blockClicks and (over or stencilDrag)
      and (stencilDrag or (Kit.mouseDown and movingStencil and not S._builderDrag)) then
    if Kit.mouseDown then
      if not stencilDrag then
        App.beginEditBatch()
        S._builderDrag = {
          stencil = true, mx = Kit.mouseX, my = Kit.mouseY,
          x = tonumber(source.stencilX) or 0,
          y = tonumber(source.stencilY) or 0,
        }
      else
        source.stencilX = S._builderDrag.x
          + (Kit.mouseX - S._builderDrag.mx) / zoom
        source.stencilY = S._builderDrag.y
          + (Kit.mouseY - S._builderDrag.my) / zoom
      end
    elseif stencilDrag then
      App.markDirty()
      App.endEditBatch()
      S._builderDrag = nil
    end
    stencilHandled = true
  end
  if over and inMap and rmb and not S._builderRmbWasDown
      and not Kit.blockClicks and not space then
    local ref, layerIndex = sourceAtCell(S, source, cx, cy)
    if ref then
      S.builderSourceId, S.builderTile = ref.source, ref.tile
      S._builderRevealTile = ref.tile
      S.builderLayer = layerIndex
      clearStamp(S)
      if LayeredMap.isRuntimeSource(ref.source) then
        S.mapPaletteTileset = LayeredMap.runtimeTilesetId(ref.source)
      end
      S.status = string.format("Copied 16x16 tile %s", tostring(ref.tile))
    end
  end
  S._builderRmbWasDown = rmb and true or false
  local eventHandled = false
  if stencilHandled then
    -- Stencil drag owns this pointer gesture.
  elseif eventTool and not Kit.blockClicks then
    local Maps = require("Maps")
    local drag = S._builderEvent
    local cellTool = eventTool.id == "path"
      or eventTool.id == "trigger"
      or eventTool.id == "berry"
    if over and inMap and Kit.mouseClicked and not drag then
      App.beginEditBatch()
      if eventTool.id == "path" then
        S.builderPath = S.builderPath or { cells = {}, target = "player" }
        local cells = S.builderPath.cells
        local hit = pathCellIndex(cells, cx, cy)
        if hit then
          S._builderEvent = { pathMove = true, index = hit,
            lastX = cx, lastY = cy }
          S.status = string.format("Path cell %d — drag to move", hit)
        else
          cells[#cells + 1] = { x = cx, y = cy }
          S._builderEvent = { pathAdded = true }
          S.status = string.format("Path %d cells — click more, then Bind", #cells)
        end
      else
        local shift = love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")
        local kind, index = nil, nil
        if not cellTool or require("Generation").isGen3(S) and eventTool.id=="trigger" then
          kind, index = Maps.pickEventAt(S, cx, cy)
        end
        if kind and not shift then
          Maps.selectEvent(S, kind, index)
          S._builderEvent = { move = true, kind = kind, index = index,
            lastX = cx, lastY = cy }
          S.status = string.format("Selected %s #%d - drag to move", kind, index)
        else
          S._builderEvent = { click = true, x = cx, y = cy,
            mx = Kit.mouseX, my = Kit.mouseY,
            camX = S.builderCamX or 0, camY = S.builderCamY or 0,
            moved = false }
        end
      end
      drag = S._builderEvent
      eventHandled = true
    elseif Kit.mouseDown and drag then
      if drag.pathMove and inMap and (cx ~= drag.lastX or cy ~= drag.lastY) then
        local cells = S.builderPath and S.builderPath.cells
        if cells and cells[drag.index] then
          cells[drag.index] = { x = cx, y = cy }
        end
        drag.lastX, drag.lastY = cx, cy
      elseif drag.pathAdded then
        -- Cell already recorded on press.
      elseif drag.move and inMap and (cx ~= drag.lastX or cy ~= drag.lastY) then
        drag.moved=true
        drag.lastX, drag.lastY = cx, cy
        Maps.moveEvent(S, drag.kind, drag.index, cx, cy, App)
      elseif drag.click then
        local dx, dy = Kit.mouseX - drag.mx, Kit.mouseY - drag.my
        if math.abs(dx) > 3 or math.abs(dy) > 3 then
          drag.moved = true
          S.builderCamX = drag.camX - dx / zoom
          S.builderCamY = drag.camY - dy / zoom
        end
      end
      eventHandled = true
    elseif drag and not Kit.mouseDown then
      if drag.pathMove or drag.pathAdded then
        -- Path cells stay visible after the click.
      elseif drag.move and not drag.moved then
        if Generation.isGen3(S) then
          S.builderPane="details";Maps.selectEvent(S,drag.kind,drag.index)
        end
      elseif drag.click and not drag.moved and eventTool.id == "trigger" then
        Maps.placeTriggerCell(S, drag.x, drag.y, App)
      elseif drag.click and not drag.moved and eventTool.id == "berry" then
        Maps.placeBerryTree(S, drag.x, drag.y, App)
      elseif drag.click and not drag.moved and eventTool.mapTool ~= "select" then
        Maps.applyEventAtCell(S, eventTool.mapTool, drag.x, drag.y, App)
      elseif drag.click and not drag.moved then
        Maps.applyEventAtCell(S, "select", drag.x, drag.y, App)
      end
      App.endEditBatch()
      S._builderEvent = nil
      eventHandled = true
    end
  elseif S._builderEvent then
    App.endEditBatch()
    S._builderEvent = nil
  end
  if stencilHandled then
    -- Stencil drag owns this pointer gesture.
  elseif eventHandled then
    -- Event interaction owns this pointer gesture.
  elseif over and inMap and Kit.mouseClicked and not Kit.blockClicks
      and not panning
      and (tool == "fill" or tool == "elevation_fill" or tool == "picker" or tool == "warp") then
    if tool == "elevation_fill" then
      App.beginEditBatch()
      if require("MapElevations").fill(source, cx, cy, S.builderElevation or 3) then App.markDirty() end
      App.endEditBatch()
    elseif tool == "fill" then
      App.beginEditBatch()
      floodFill(S, source, cx, cy, App)
      App.endEditBatch()
    elseif tool == "picker" then
      local ref, layerIndex = sourceAtCell(S, source, cx, cy)
      if ref then
        S.builderSourceId, S.builderTile = ref.source, ref.tile
        S._builderRevealTile = ref.tile
        S.builderLayer = layerIndex
        clearStamp(S)
        S.builderTool = "pencil"
        S.status = "Picked tile — Pencil armed"
      end
    else
      completeWarp(S, App, { map = S.builderMapId, x = cx, y = cy })
    end
  elseif (Kit.mouseDown or middle) and not Kit.blockClicks and not S._assemblyDrag
      and (over or S._builderDrag) then
    if panning or (S._builderDrag and S._builderDrag.pan) then
      if not S._builderDrag or not S._builderDrag.pan then
        -- Middle-drag works without a left click. Discard a pending rectangle
        -- rather than committing an object when a pan interrupts selection.
        S.builderRangeDraft=nil
        S._builderDrag = {
          pan = true, mx = Kit.mouseX, my = Kit.mouseY,
          camX = S.builderCamX or 0, camY = S.builderCamY or 0,
        }
      else
        S.builderCamX = S._builderDrag.camX
          - (Kit.mouseX - S._builderDrag.mx) / zoom
        S.builderCamY = S._builderDrag.camY
          - (Kit.mouseY - S._builderDrag.my) / zoom
      end
    elseif tool=="select" and (S._builderDrag or Kit.mouseClicked) then
      local drag=S._builderDrag
      if not drag then
        local shift=love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")
        local index,handle
        if not shift then
          index,handle=MapSelection.hit(S.builderSelections or {},cellX,cellY,6*Kit.scale/zoom/CELL)
        end
        if inMap or index then
          drag={range=true,tool="select",x0=cx,y0=cy,selectionIndex=index,
            mouseX=cellX,mouseY=cellY,handle=handle,source=source,
            original=index and S.builderSelections[index],add=shift}
          if handle == "move" then
            local x0, y0, x1, y1 = selectionBounds(S)
            drag.moveBounds = {x0 = x0, y0 = y0, x1 = x1, y1 = y1}
            drag.moveTiles = not ctrl
          end
          S._builderDrag=drag
        end
      end
      if drag and not drag.moveBounds then
        S.builderRangeDraft=dragSelection(source,drag,cellX,cellY)
        local x0,y0,x1,y1=MapSelection.bounds(S.builderRangeDraft)
        S.status=string.format("Selection: %d x %d cells at %d, %d",x1-x0+1,y1-y0+1,x0,y0)
      end
    elseif inMap and (tool == "rectangle" or tool == "elevation_rectangle" or tool == "eraser" or tool == "visual_object") then
      if not S._builderDrag then
        S._builderDrag = { range = true, x0 = cx, y0 = cy, tool = tool, elevation = S.builderElevation or 3, objectKind = S.builderObjectKind or "tree", objectSize = S.builderObjectSize or 3, rotation = S.builderObjectRotation or 0, lean = S.builderTreeLean or 0, mount=S.builderPropMount or 0, treatment=S.builderNativeTreatment, model=(source.visualModelLibrary or {})[S.builderModelIndex or 1] }
      end
      S.builderRangeDraft = {
        x0 = S._builderDrag.x0, y0 = S._builderDrag.y0, x1 = cx, y1 = cy,
      }
    elseif inMap and (tool == "pencil" or tool == "collision" or tool == "exits" or tool=="bridge" or tool=="elevation" or tool=="visual_height") then
      local stroke = S._builderStroke
      if not stroke or stroke.tool ~= tool then
        if stroke then App.endEditBatch() end
        App.beginEditBatch()
        stroke = { tool = tool, x = cx, y = cy }
        S._builderStroke = stroke
      end

      local changed = false
      visitCellLine(stroke.x, stroke.y, cx, cy, function(px, py)
        if px >= 0 and py >= 0
            and px < source.cellWidth and py < source.cellHeight then
          if tool == "pencil" then
            changed = paintCell(S, source, px, py, App, false, true) or changed
          elseif tool=="bridge" then
            changed=require("Gen3Bridges").paint(source,px,py,S.builderBridgeMode or "deck_horizontal",brushRef(S)) or changed
          elseif tool=="visual_height" then
            changed=require("MapPreview3D").paint(source,px,py,S.builderVisualHeight or 0,S.builderVisualShape or "flat") or changed
          elseif tool=="elevation" then
            changed=require("MapElevations").paint(source,px,py,S.builderElevation or 3) or changed
          else
            changed = paintCollisionCell(S, source, px, py) or changed
          end
        end
      end)
      stroke.x, stroke.y = cx, cy
      if changed then App.markDirty() end
    end
  elseif S._builderDrag then
    if S._builderDrag.moveBounds then
      if not Kit.blockClicks and not Kit.mouseDown then
        if S._builderDrag.moveTiles then
          moveSelectedTiles(S, source, moveX, moveY, App)
        else
          moveSelectionOutline(S, source, moveX, moveY)
        end
      end
    elseif S._builderDrag.range and S.builderRangeDraft then
      local rect = S.builderRangeDraft
      if S._builderDrag.tool == "select" then
        if not Kit.blockClicks then rect = dragSelection(source,S._builderDrag,cellX,cellY) end
        if S._builderDrag.selectionIndex then
          S.builderSelections[S._builderDrag.selectionIndex]=rect
        else
          if not S._builderDrag.add then S.builderSelections = {} end
          S.builderSelections = S.builderSelections or {}
          S.builderSelections[#S.builderSelections + 1] = rect
        end
      elseif S._builderDrag.tool == "visual_object" then
        App.beginEditBatch()
        if require("MapObjects3D").place(source,rect,S._builderDrag.objectKind,S._builderDrag.objectSize,S._builderDrag.rotation,S._builderDrag.lean,S._builderDrag.mount,S._builderDrag.model,S._builderDrag.treatment) then App.markDirty() end
        App.endEditBatch()
      elseif S._builderDrag.tool == "elevation_rectangle" then
        App.beginEditBatch()
        if require("MapElevations").rectangle(source, rect, S._builderDrag.elevation) then App.markDirty() end
        App.endEditBatch()
      elseif S._builderDrag.tool == "eraser" then
        App.beginEditBatch()
        applyRectangle(S, source, rect, App, true)
        App.endEditBatch()
      else
        App.beginEditBatch()
        applyRectangle(S, source, rect, App, false)
        App.endEditBatch()
      end
    end
    S._builderDrag = nil
    S.builderRangeDraft = nil
  end

  if not Kit.mouseDown and S._builderStroke then
    App.endEditBatch()
    S._builderStroke = nil
  end

  love.graphics.setColor(1, 1, 1, 1)
  local coord = inMap and string.format("cell %d, %d", cx, cy) or ""
  Kit.text("micro", coord, vx + 6 * Kit.scale, vy + vh - 18 * Kit.scale, PAL.heading)
end

local function filteredMapIds(S)
  local query = tostring(S.builderMapQuery or ""):upper()
  local ids = {}
  for _, id in ipairs(LayeredMap.allMapIds(S)) do
    if query == "" or id:upper():find(query, 1, true) then
      ids[#ids + 1] = id
    else
      local map = S.project.maps and S.project.maps[id]
      local label = map and map.label
      if type(label) == "string" and label:upper():find(query, 1, true) then
        ids[#ids + 1] = id
      end
    end
  end
  return ids
end

-- Map and tileset browsers

local function beginNewMap(S)
  local _, _, selected = LayeredMap.mapStyleChoices(S)
  S.builderNewMap = {
    id = "NEW_MAP", width = "20", height = "18", tileset = selected,
  }
  Kit.blur()
end

local function drawNewMapForm(S, x, y, w, App)
  local draft = S.builderNewMap
  if not draft then return end
  Kit.text("micro", "Map ID", x, y + 5 * Kit.scale, PAL.caption)
  Kit.offerTooltip(x, y, 52 * Kit.scale, 24 * Kit.scale,
    "Internal map id: letters, numbers, and underscores")
  draft.id = Kit.textfield("builder_new_map_id", x + 52 * Kit.scale, y,
    w - 52 * Kit.scale, 24 * Kit.scale, draft.id, "MY_NEW_MAP",
    "Internal map id: letters, numbers, and underscores")
  y = y + 30 * Kit.scale
  Kit.text("micro", "Size", x, y + 5 * Kit.scale, PAL.caption)
  Kit.offerTooltip(x, y, 52 * Kit.scale, 24 * Kit.scale,
    "Walkable cell count. Width and height must be even, 2 or larger")
  draft.width = Kit.textfield("builder_new_map_w", x + 52 * Kit.scale, y,
    64 * Kit.scale, 24 * Kit.scale, draft.width, "20",
    "Width in 16x16 cells. Must be even")
  Kit.text("micro", "x", x + 121 * Kit.scale, y + 5 * Kit.scale, PAL.muted)
  draft.height = Kit.textfield("builder_new_map_h", x + 134 * Kit.scale, y,
    64 * Kit.scale, 24 * Kit.scale, draft.height, "18",
    "Height in 16x16 cells. Must be even")
  Kit.text("micro", "cells", x + 203 * Kit.scale, y + 5 * Kit.scale, PAL.muted)
  y = y + 30 * Kit.scale

  local ids, labels = LayeredMap.mapStyleChoices(S)
  ChoicePicker.field(S, {
    x = x, y = y, w = w, h = 24 * Kit.scale, current = draft.tileset,
    ids = ids, labels = labels, title = "VISUAL STYLE",
    tooltip = "Search game tilesets and imported PNGs for the starting tiles",
    onPick = function(id) draft.tileset = id end,
  })
  y = y + 31 * Kit.scale

  local width, height = tonumber(draft.width), tonumber(draft.height)
  local validSize = width and height and width >= 2 and height >= 2
    and width % 2 == 0 and height % 2 == 0
  local half = (w - 4 * Kit.scale) / 2
  if Kit.button(x, y, half, 25 * Kit.scale, "Create", {
      kind = "good", enabled = validSize,
      tooltip = "Map dimensions must be even 16x16-cell values",
    }) then
    local source, err = LayeredMap.createMap(
      S, draft.id, width, height, draft.tileset)
    if not source then S.status = "Create map failed: " .. tostring(err); return end
    S.builderNewMap = nil
    S.builderMapId = source.id
    S.builderLayer = 1
    MapBuilder.useStartingBrush(S, source)
    S.builderSelections = {}
    S._builderDoFit = true
    App.markDirty()
    S.status = "Created custom map " .. source.id
  end
  if Kit.button(x + half + 4 * Kit.scale, y, half, 25 * Kit.scale,
      "Cancel", { kind = "ghost", tooltip = "Close without creating a map" }) then
    S.builderNewMap = nil
    Kit.blur()
  end
end

local function drawMapList(S, x, y, w, h, App)
  Kit.card(x, y, w, h, 10 * Kit.scale)
  Kit.text("caption", "MAPS", x + 10 * Kit.scale, y + 8 * Kit.scale, PAL.heading)
  S.builderMapQuery = Kit.textfield("builder_map_search",
    x + 10 * Kit.scale, y + 28 * Kit.scale, w - 20 * Kit.scale,
    26 * Kit.scale, S.builderMapQuery or "", "Filter map IDs",
    "Type part of a map id or name to filter the list")
  local ids = filteredMapIds(S)
  if not S.builderMapId then
    S.builderMapId = sortedKeys(S.project.layeredMaps)[1] or ids[1]
  end
  local rowH = 25 * Kit.scale
  local listY = y + 60 * Kit.scale
  local footerH = (S.mapWorkspace and 34
    or (S.builderNewMap and 154 or 66)) * Kit.scale
  local listH = math.max(rowH, h - (listY - y) - footerH)
  local perPage = math.max(1, math.floor(listH / rowH))
  local offset = clamp(S.builderMapOffset or 0, 0, math.max(0, #ids - perPage))
  local innerW = w - 28 * Kit.scale
  local scrollId = "builderMapOffset"
  offset = Kit.scroll(x + 8 * Kit.scale, listY, w - 16 * Kit.scale, listH,
    offset, #ids, perPage, 3, scrollId)
  Kit.pushClip(x + 8 * Kit.scale, listY, innerW, listH)
  for row = 1, perPage do
    local id = ids[offset + row]
    if not id then break end
    local ry = listY + (row - 1) * rowH
    local layered = S.project.layeredMaps[id] ~= nil
    if Kit.row(x + 8 * Kit.scale, ry, innerW, rowH - 2 * Kit.scale,
        id == S.builderMapId, PAL.blue, 5 * Kit.scale) then
      S.builderMapId = id
      S.mapId = id
      if not layered then S.builderPane = "details" end
      S.builderLayer = 1
      S.builderSelections = {}
      local src = S.project.layeredMaps[id]
      if src then MapBuilder.useStartingBrush(S, src) end
      if S.builderWarpDraft and not S.project.layeredMaps[id] then
        if S.mapWorkspace then
          S.builderWarpDraft = nil
          S.status = "Transfer cancelled; click Edit Map before changing this map"
        else
          ensureLayeredDestination(S, App)
        end
      end
    end
    local named=S.project.maps and S.project.maps[id]
    local shown=named and (named.label or named.name) or id
    Kit.offerTooltip(x+8*Kit.scale,ry,innerW,rowH,shown.." ("..id..")")
    Kit.text("micro", Kit.ellipsize("micro", shown, innerW - 42 * Kit.scale),
      x + 14 * Kit.scale, ry + 6 * Kit.scale,
      layered and PAL.heading or PAL.muted)
    if layered then
      Kit.textRight("micro", "EDIT", x + innerW, ry + 6 * Kit.scale, PAL.green)
    end
  end
  Kit.popClip()
  S.builderMapOffset = Kit.scrollbar(x + w - 18 * Kit.scale, listY,
    10 * Kit.scale, listH, offset, #ids, perPage, scrollId)

  local fy = y + h - footerH + 6 * Kit.scale
  if not S.mapWorkspace and S.builderNewMap then
    drawNewMapForm(S, x + 8 * Kit.scale, fy, w - 16 * Kit.scale, App)
    return
  end
  local half = (w - 24 * Kit.scale) / 2
  if not S.mapWorkspace and Kit.button(x + 8 * Kit.scale, fy, half, 26 * Kit.scale, "+ New", {
      kind = "good", tooltip = "Create a blank layered custom map",
    }) then
    beginNewMap(S)
  end
  if not S.mapWorkspace then
    local canConvert = S.builderMapId and not mapSource(S)
    if Kit.button(x + 12 * Kit.scale + half, fy, half, 26 * Kit.scale,
        "Convert", { kind = "accent", enabled = canConvert,
          tooltip = "Preserve this map and open it as editable 16x16 layers" }) then
      ensureLayeredDestination(S, App)
    end
  end
  local selected = S.builderMapId or "none"
  Kit.text("micro", Kit.ellipsize("micro", selected, w - 16 * Kit.scale),
    x + 8 * Kit.scale, fy + (S.mapWorkspace and 8 or 34) * Kit.scale, PAL.faint)
end

-- Gen 3 tile images are read like PNG maps (LayeredMap.importTileImage):
-- any size, blown-up images shrunk, pixels kept in the project.
local function gen3TileImage(S, App, stem, imported, existing)
  App.beginEditBatch()
  local source, info = LayeredMap.importTileImage(S, stem, imported, existing)
  if not source then
    App.endEditBatch()
    S.status = "Tile image import failed: " .. tostring(info)
    return
  end
  S.builderSourceId = source.id
  S.builderTile = existing and clamp(S.builderTile or 0, 0, source.count - 1) or 0
  S._builderRevealTile = S.builderTile
  clearStamp(S)
  App.markDirty()
  App.endEditBatch()
  S.status = string.format("%s %s — %d x %d tiles%s%s", existing and "Replaced" or "Imported", source.id,
    info.columns, info.rows,
    info.scale > 1 and string.format(" (image was %dx size, shrunk)", info.scale) or "",
    info.padded and " (last row / column filled out to whole tiles)" or "")
  local cleanup = LayeredMap.describeImageCleanup(pcall(LayeredMap.removeUnusedMapImages, S))
  if cleanup then S.status = S.status .. ". " .. cleanup:gsub("^%l", string.upper) .. "." end
end

local function importTileset(S, App)
  if not (S.project and S.path) then return end
  App.pickFile("Import 16x16 tileset PNG",
    "PNG (*.png)|*.png|All files (*.*)|*.*", function(picked)
      local base = App.assetBaseName(picked, "tiles.png")
      if not base:lower():match("%.png$") then base = base .. ".png" end
      local rel = "assets/mapbuilder/sources/" .. base
      App.importToMod(picked, rel, function(imported)
        Preview.invalidatePath(imported)
        local stem = base:gsub("%.[Pp][Nn][Gg]$", "")
        if Generation.isGen3(S) then return gen3TileImage(S, App, stem, imported) end
        local image = Preview.image(S, imported)
        if not image then
          S.status = "Imported PNG could not be decoded"
          return
        end
        local width, height = image:getDimensions()
        local source, err = LayeredMap.addTileSource(
          S.project, stem, imported, width, height)
        if not source then
          S.status = "Tileset import failed: " .. tostring(err)
          return
        end
        S.builderSourceId = source.id
        S.builderTile = 0
        S._builderRevealTile = 0
        clearStamp(S)
        App.markDirty()
        S.status = string.format("Imported %s — %d tiles", source.id, source.count)
      end)
    end)
end

local function replaceTileSource(S, App, source)
  if not (source and not source.runtimeTileset) then
    S.status = "Select a custom PNG source to replace"
    return
  end
  App.pickFile("Replace 16x16 tileset PNG",
    "PNG (*.png)|*.png|All files (*.*)|*.*", function(picked)
      local base = App.assetBaseName(picked, "tiles.png")
      if not base:lower():match("%.png$") then base = base .. ".png" end
      local rel = "assets/mapbuilder/sources/" .. base
      App.importToMod(picked, rel, function(imported)
        if Generation.isGen3(S) then
          Preview.invalidatePath(imported)
          return gen3TileImage(S, App, source.id, imported, S.project.mapTileSources[source.id] or source)
        end
        local image = Preview.image(S, imported)
        if not image then S.status = "Replacement PNG could not be decoded"; return end
        local width, height = image:getDimensions()
        if width < 16 or height < 16 or width % 16 ~= 0 or height % 16 ~= 0 then
          S.status = "Replacement dimensions must be multiples of 16 pixels"
          return
        end
        source.image = imported
        source.pixels, source.imageFile = nil, nil
        source.columns = width / 16
        source.count = (width / 16) * (height / 16)
        for tile in pairs(source.animations or {}) do
          if tile >= source.count then source.animations[tile] = nil end
        end
        S.builderTile = clamp(S.builderTile or 0, 0, source.count - 1)
        App.markDirty()
        S.status = "Replaced source " .. tostring(source.id)
      end)
    end)
end

local function exportSourcesToMod(S, sources)
  local result = TilesetExport.exportSources(S, sources)
  if result.ok then
    S.status = string.format("Exported %d tileset PNG%s to %s", result.count,
      result.count == 1 and "" or "s", result.folder)
  else
    S.status = string.format("Exported %d; %d failed (%s)", result.count,
      #result.failures, table.concat(result.failures, "; "))
  end
  return result.ok, result.count, result.failures
end

function MapBuilder.exportAllTilesets(S, mapId)
  local ids = LayeredMap.sourceIds(S, mapId or S.builderMapId)
  local sources = {}
  for _, id in ipairs(ids) do
    local item = LayeredMap.sourceDescriptor(S, id)
    if item then sources[#sources + 1] = item end
  end
  return exportSourcesToMod(S, sources)
end

local function drawTilePalette(S, source, x, y, w, h, App)
  Kit.card(x, y, w, h, 10 * Kit.scale)
  Kit.text("caption", "TILESETS", x + 10 * Kit.scale, y + 8 * Kit.scale, PAL.heading)
  if Kit.button(x + w - 90 * Kit.scale, y + 5 * Kit.scale,
      80 * Kit.scale, 24 * Kit.scale, "Import PNG", {
        kind = "good", tooltip = "Add a custom PNG arranged as 16x16 tiles",
      }) then importTileset(S, App) end

  local ids = source and LayeredMap.sourceIds(S, source.id) or sortedKeys(
    S.project.mapTileSources)
  local preferred = source and LayeredMap.startingSourceId(source)
  if not S.builderSourceId or not LayeredMap.sourceDescriptor(S, S.builderSourceId) then
    S.builderSourceId = (preferred and LayeredMap.sourceDescriptor(S, preferred)
      and preferred) or ids[1]
  end
  local sy = y + 34 * Kit.scale
  local labels = {}
  local gen3 = Generation.isGen3(S)
  for _, id in ipairs(ids) do
    local pair = LayeredMap.runtimeTilesetId(id)
    local sheet = S.project.mapTileSources[id]
    labels[id] = sheet and ((sheet.name or id) .. " (imported PNG)")
      or (pair and gen3 and require("Gen3Link").label(pair)) or pair or id
  end
  ChoicePicker.field(S, {
    x = x + 8 * Kit.scale, y = sy, w = w - 16 * Kit.scale, h = 24 * Kit.scale,
    current = S.builderSourceId, ids = ids, labels = labels, title = "TILESETS",
    emptyLabel = "No tileset", tooltip = "Search game tilesets and imported PNGs",
    onPick = function(id)
      if id == S.builderSourceId then return end
      S.builderSourceId, S.builderTile, S._builderRevealTile = id, 0, 0
      clearStamp(S)
    end,
  })

  local descriptor = LayeredMap.sourceDescriptor(S, S.builderSourceId)
  S.builderPalette = S.builderPalette or "tiles"
  local palY = sy + 30 * Kit.scale
  local chipW = (w - 20 * Kit.scale) / 2
  if Kit.chip(x + 8 * Kit.scale, palY, chipW - 2 * Kit.scale, 22 * Kit.scale, "Tiles",
      S.builderPalette == "tiles", PAL.blue, PAL.steel,
      "Pick a single 16x16 tile") then
    S.builderPalette = "tiles"
  end
  if Kit.chip(x + 10 * Kit.scale + chipW, palY, chipW - 2 * Kit.scale, 22 * Kit.scale,
      "Assembly", S.builderPalette == "assembly", PAL.blue, PAL.steel,
      "Stamp a house or decoration from its upper-left tile") then
    S.builderPalette = "assembly"
  end

  local gridY = palY + 26 * Kit.scale
  local groups = (S.project and S.project.mapAssemblies) or {}
  local groupH = (S.builderPalette == "assembly" and #groups > 0)
    and 30 * Kit.scale or 0
  local footerH = (S.builderSourceOptions and 146 or 34) * Kit.scale + groupH
  local gridH = math.max(20 * Kit.scale,
    h - (gridY - y) - footerH - 8 * Kit.scale)
  if not descriptor then
    Kit.emptyBox(x + 8 * Kit.scale, gridY, w - 16 * Kit.scale, gridH,
      "Import a 16x16 PNG tileset")
    return
  end

  local assembly = S.builderPalette == "assembly"
  local runtime = descriptor.runtimeTileset and true or false
  local uniqueTiles = (not assembly)
    and LayeredMap.uniqueTiles(S, descriptor) or nil
  local tileSize = (assembly and runtime) and 40 * Kit.scale or 34 * Kit.scale
  local columns = math.max(1, math.floor((w - 28 * Kit.scale) / tileSize))
  if assembly and not runtime then
    columns = math.max(1, descriptor.columns or 1)
    tileSize = math.max(12 * Kit.scale,
      math.floor((w - 28 * Kit.scale) / columns))
  end
  local rows = math.max(1, math.floor(gridH / tileSize))
  local perPage = columns * rows
  local blockCount = runtime and #(descriptor.tileset and descriptor.tileset.blocks or {}) or 0
  local count = assembly and runtime and blockCount
    or (uniqueTiles and #uniqueTiles or (descriptor.count or 0))
  local scrollKey = assembly and "builderAssemblyOffset" or "builderTileOffset"
  -- Scroll over whole rows: offsets snap to a row start, so
  -- with count - perPage not a multiple of `columns` the last, partial row
  -- was never reachable -- and new blocks sort last.
  local scrollCount = math.ceil(count / columns) * columns
  local offset = clamp(S[scrollKey] or 0, 0, math.max(0, scrollCount - perPage))
  offset = Kit.scroll(x + 8 * Kit.scale, gridY, w - 16 * Kit.scale, gridH,
    offset, scrollCount, perPage, columns, scrollKey)
  if S._builderRevealTile ~= nil then
    local index=S._builderRevealTile
    if assembly and runtime then index = math.floor(index / 4) end
    if uniqueTiles then
      for i,tile in ipairs(uniqueTiles) do if tile==S._builderRevealTile then index=i-1;break end end
    end
    if index<offset or index>=offset+perPage then offset=clamp(math.floor(index/columns)*columns,0,math.max(0,scrollCount-perPage)) end
    S._builderRevealTile=nil
    if Kit._scrollState then Kit._scrollState[scrollKey]=nil end
  end
  offset = math.floor(offset / columns) * columns

  local function stampHasTile(tile)
    local cells = S.builderStamp and S.builderStamp.cells
    if not cells then return (S.builderTile or 0) == tile end
    for i = 1, #cells do
      if cells[i].tile == tile then return true end
    end
    return false
  end
  local function stampHasBlock(blockId)
    local cells = S.builderStamp and S.builderStamp.cells
    if not cells then return math.floor((S.builderTile or 0) / 4) == blockId end
    for i = 1, #cells do
      if math.floor(cells[i].tile / 4) == blockId then return true end
    end
    return false
  end

  local drag = S._assemblyDrag
  if assembly and Kit.mouseDown and not Kit.blockClicks
      and Kit.hit(x + 8 * Kit.scale, gridY, w - 28 * Kit.scale, gridH) then
    local col = math.floor((Kit.mouseX - (x + 8 * Kit.scale)) / tileSize)
    local row = math.floor((Kit.mouseY - gridY) / tileSize)
    if col >= 0 and row >= 0 and col < columns then
      local index = offset + row * columns + col
      if index >= 0 and index < count then
        if not drag or drag.source ~= S.builderSourceId then
          drag = { source = S.builderSourceId, runtime = runtime,
            columns = columns, first = index }
          S._assemblyDrag = drag
        end
        drag.last = index
        if runtime then
          setStamp(S, S.builderSourceId,
            runtimeAssemblyCells(drag.first, drag.last, columns, blockCount))
        else
          setStamp(S, S.builderSourceId,
            sheetAssemblyCells(descriptor, drag.first, drag.last))
        end
      end
    end
  elseif drag and not Kit.mouseDown then
    if S.builderStamp and S.builderStamp.cells
        and #S.builderStamp.cells > 1 then
      keepAssembly(S, S.builderStamp)
    end
    S._assemblyDrag = nil
  end

  Kit.pushClip(x + 8 * Kit.scale, gridY, w - 28 * Kit.scale, gridH)
  for slot = 0, perPage - 1 do
    local index = offset + slot
    if index >= count then break end
    local tileIndex = (not assembly and uniqueTiles) and uniqueTiles[index + 1] or index
    local col, row = slot % columns, math.floor(slot / columns)
    local tx, ty = x + 8 * Kit.scale + col * tileSize, gridY + row * tileSize
    local selected
    if assembly and runtime then
      selected = stampHasBlock(index)
    else
      selected = stampHasTile(tileIndex)
    end
    if selected then
      love.graphics.setColor(0.2, 0.65, 1, 0.35)
      love.graphics.rectangle("fill", tx, ty, tileSize - 2, tileSize - 2, 4, 4)
    end
    local inner = tileSize - 6 * Kit.scale
    drawChecker(tx + 3 * Kit.scale, ty + 3 * Kit.scale, inner)
    if assembly and runtime then
      local half = inner / 2
      for dy = 0, 1 do
        for dx = 0, 1 do
          drawSourceTile(S, descriptor, index * 4 + dy * 2 + dx,
            tx + 3 * Kit.scale + dx * half,
            ty + 3 * Kit.scale + dy * half, half, 1)
        end
      end
    else
      drawSourceTile(S, descriptor, tileIndex,
        tx + 3 * Kit.scale, ty + 3 * Kit.scale, inner, 1)
      if descriptor.animations and descriptor.animations[tileIndex] then
        love.graphics.setColor(PAL.green)
        love.graphics.circle("fill", tx + tileSize - 8 * Kit.scale,
          ty + 7 * Kit.scale, 5 * Kit.scale)
        Kit.textCenter("micro", "A", tx + tileSize - 13 * Kit.scale,
          ty + 1 * Kit.scale, 10 * Kit.scale, PAL.greenInk)
      end
    end
    if not assembly and Kit.press(tx, ty, tileSize - 2, tileSize - 2) then
      S.builderTile = tileIndex
      clearStamp(S)
    end
  end
  Kit.popClip()
  S[scrollKey] = Kit.scrollbar(x + w - 18 * Kit.scale, gridY,
    10 * Kit.scale, gridH, offset, scrollCount, perPage, scrollKey)

  local fy = y + h - footerH + 4 * Kit.scale
  if S.builderSourceOptions then
    if Kit.button(x+8*Kit.scale,fy,w-20*Kit.scale,24*Kit.scale,"Use selection as border",{tooltip="Use selected tiles, including imported PNG tiles, as the repeating map border"}) then
      local map=S.project.maps[S.builderMapId]
      if map then
        if Generation.isGen3(S) then
          local cells, id = stampCells(S)
          require("Gen3Map").setBorderFromBrush(S.project, S.builderMapId, id, cells)
        elseif S.builderStamp and S.builderStamp.cells then LayeredMap.setBorderFromStamp(map,S.builderSourceId,S.builderStamp.cells)
        else LayeredMap.setExplicitBorder(map,S.builderSourceId,S.builderTile) end
        App.markDirty();S.status="Map border updated"
      end
    end
    fy=fy+28*Kit.scale
  end
  local bw = (w - 20 * Kit.scale) / 2
  local custom = descriptor and not descriptor.runtimeTileset
  if assembly and custom then
    if Kit.button(x + 8 * Kit.scale, fy, bw, 24 * Kit.scale,
        "Full image", { kind = "accent",
          tooltip = "Stamp this whole PNG from its upper-left tile" }) then
      local last = math.max(0, (descriptor.count or 1) - 1)
      setStamp(S, S.builderSourceId, sheetAssemblyCells(descriptor, 0, last))
      S.status = "Assembly: full image"
    end
  elseif Kit.button(x + 8 * Kit.scale, fy, bw, 24 * Kit.scale,
      "Animate selected", { kind = "accent",
        tooltip = "Create or edit an animation for the selected tile" }) then
    S.builderPane = "tileset"
  end
  if Kit.button(x + 12 * Kit.scale + bw, fy, bw, 24 * Kit.scale,
      S.builderSourceOptions and "Hide options" or "More options", {
        kind = "ghost", tooltip = "Show import, replace, and export tools" }) then
    S.builderSourceOptions = not S.builderSourceOptions
  end
  if assembly and #groups > 0 then
    fy = fy + 28 * Kit.scale
    local gx = x + 8 * Kit.scale
    Kit.text("micro", "Kept", gx, fy + 5 * Kit.scale, PAL.caption)
    gx = gx + 36 * Kit.scale
    for i, group in ipairs(groups) do
      local label = tostring(i)
      local gw = 22 * Kit.scale
      if gx + gw > x + w - 8 * Kit.scale then break end
      local on = S.builderStamp and S.builderStamp.id == ("asm_" .. i)
      if Kit.chip(gx, fy, gw, 24 * Kit.scale, label, on, PAL.green, PAL.steel,
          string.format("%d tiles from %s", #(group.cells or {}),
            tostring(group.source or ""))) then
        setStamp(S, group.source, group.cells, "asm_" .. i)
        S.status = "Assembly group " .. i
      end
      gx = gx + gw + 3 * Kit.scale
    end
  end
  if S.builderSourceOptions then
    fy = fy + 28 * Kit.scale
    if Kit.button(x + 8 * Kit.scale, fy, bw, 24 * Kit.scale,
        custom and "Replace image" or "Import tile image", { kind = "good",
          tooltip = custom and "Replace this source without changing painted cells"
            or "Add your own 16x16 tile image" }) then
      if custom then replaceTileSource(S, App, descriptor)
      else importTileset(S, App) end
    end
    if Kit.button(x + 12 * Kit.scale + bw, fy, bw, 24 * Kit.scale,
        "Import TMX", { kind = "accent",
          tooltip = "Import engine TMX, or convert Pokemonium TMX to blocks" }) then
      App.pickFile("Tiled TMX",
        "Tiled map (*.tmx)|*.tmx|All (*.*)|*.*", function(path)
          local Maps = require("Maps")
          Maps.importTmx(S, path, App)
        end)
    end
    fy = fy + 28 * Kit.scale
    if Kit.button(x + 8 * Kit.scale, fy, bw, 24 * Kit.scale,
        "Export TMX", { kind = "good",
          tooltip = "Export this map as a Tiled .tmx (32x32 blocks)" }) then
      local Maps = require("Maps")
      Maps.exportTmx(S, App)
    end
    if Kit.button(x + 12 * Kit.scale + bw, fy, bw, 24 * Kit.scale,
        "Combine tiles", { kind = "accent",
          tooltip = "Preview and merge identical tiles from image-based maps" }) then
      require("TileDedupPanel").open(S)
    end
    fy = fy + 28 * Kit.scale
    if Kit.button(x + 8 * Kit.scale, fy, bw, 24 * Kit.scale,
        "Export selected", { kind = "ghost", enabled = descriptor ~= nil,
          tooltip = "Export this source to the mod's workspace folder" }) then
      exportSourcesToMod(S, { descriptor })
    end
    if Kit.button(x + 12 * Kit.scale + bw, fy, bw, 24 * Kit.scale,
        "Export all", { kind = "ghost", enabled = #ids > 0,
          tooltip = "Export every source to the mod's workspace folder" }) then
      MapBuilder.exportAllTilesets(S, source.id)
    end
  end
end

-- Toolbars and property panes

local function useTool(S, tool)
  S.builderTool = tool.id
  if tool.id == "elevation" then
    S.mapShowElevations = true
    S.mapShowNeighbors = true
  end
  S.builderRangeDraft = nil
  if tool.id ~= "warp" then S.builderWarpDraft = nil end
  if tool.mapTool == "warp" then S.builderPane = "warps" end
  if tool.mapTool == "hidden_item" then S.mapSection = "hidden"
  elseif tool.mapTool == "sign" then S.mapSection = "signs"
  elseif tool.mapTool then S.mapSection = "objects" end
  if tool.mapTool and tool.mapTool ~= "warp" then
    S.builderPane = "details"
  end
  if tool.id == "trigger" then S.builderShowScript = true end
  if tool.id == "path" then seedBuilderPath(S) end
end

local function selectAll(S, source)
  S.builderSelections = {{x0 = 0, y0 = 0, x1 = source.cellWidth - 1, y1 = source.cellHeight - 1}}
end

local function drawToolbar(S, source, x, y, w, App)
  local s = Kit.scale
  local workspace = S.mapWorkspace
  local headerX, headerY = x, y
  -- Reserve each whole control/group before drawing it. The previous fixed
  -- right alignment could place Grid/Passage over the edit-mode buttons.
  local function headerSlot(width)
    width = width * s
    if headerX + width > x + w and headerX > x then
      headerX, headerY = x, headerY + 32 * s
    end
    local sx, sy = headerX, headerY
    headerX = headerX + width + 4 * s
    return sx, sy
  end
  if workspace then
    S.mapEditMode = S.mapEditMode or "map"
    local modeX, modeY = headerSlot(205)
    Kit.text("micro", "EDIT", modeX, modeY + 7 * s, PAL.caption)
    Kit.offerTooltip(modeX, modeY, 34 * s, 26 * s,
      "Paint tiles, or switch to events to place NPCs and triggers")
    modeX = modeX + 34 * s
    if Kit.chip(modeX, modeY, 82 * s, 26 * s, "Paint map",
        S.mapEditMode == "map", PAL.green, PAL.steel,
        "Paint tiles, collision, exits, and warps") then
      S.mapEditMode = "map"
      if EVENT_TOOL_BY_ID[S.builderTool] then S.builderTool = "pencil" end
    end
    if Kit.chip(modeX + 85 * s, modeY, 86 * s, 26 * s, "Add events",
        S.mapEditMode == "events", PAL.yellow, PAL.steel,
        "Place NPCs, signs, trainers, wild Pokémon, paths, and step triggers") then
      S.mapEditMode = "events"
      if not EVENT_TOOL_BY_ID[S.builderTool] then S.builderTool = "object" end
    end
  end
  local gx, gy = headerSlot(52)
  if Kit.chip(gx, gy, 52 * s, 26 * s, "Grid",
      S.mapShowGrid ~= false, PAL.steel, PAL.steel,
      "Show the 16x16 cell grid over the map") then
    S.mapShowGrid = S.mapShowGrid == false and true or false
  end
  local px, py = headerSlot(68)
  if Kit.chip(px, py, 68 * s, 26 * s, "Passage",
      S.mapShowCollision == true, PAL.red, PAL.steel,
      "Show collision without changing tools") then
    S.mapShowCollision = not S.mapShowCollision
  end
  local nx, ny = headerSlot(88)
  if Kit.chip(nx, ny, 88 * s, 26 * s, "Neighbors",
      neighborsEnabled(S), PAL.blue, PAL.steel,
      "Show directly connected maps around this one") then
    S.mapShowNeighbors = not neighborsEnabled(S)
  end
  if Generation.isGen3(S) then
    local ex, ey = headerSlot(88)
    if Kit.chip(ex, ey, 88 * s, 26 * s, "Elevations",
        S.mapShowElevations == true, PAL.blue, PAL.steel,
        "Show elevation numbers on this map and connected neighbors. Compare values across map edges; 0 is a wildcard height.") then
      S.mapShowElevations = not S.mapShowElevations
      if S.mapShowElevations then S.mapShowNeighbors = true end
    end
  end
  local zc, viewY = headerSlot(180)
  if Kit.stepper(zc, viewY, 26 * s, 26 * s, "-",
      { tooltip = "Zoom out" }) then
    S.builderZoom = clamp((S.builderZoom or 1) - 0.25, 0.25, 8)
  end
  Kit.textCenter("mono", string.format("%.2fx", S.builderZoom or 1),
    zc + 28 * s, viewY + 6 * s, 52 * s, PAL.muted)
  Kit.offerTooltip(zc + 28 * s, viewY, 52 * s, 26 * s, "Current map zoom")
  if Kit.stepper(zc + 82 * s, viewY, 26 * s, 26 * s, "+",
      { tooltip = "Zoom in" }) then
    S.builderZoom = clamp((S.builderZoom or 1) + 0.25, 0.25, 8)
  end
  if Kit.button(zc + 112 * s, viewY, 68 * s, 26 * s,
      "Fit", { kind = "ghost",
        tooltip = "Fit this map in the canvas" }) then
    S._builderDoFit = true
  end
  local tx, toolY = x, headerY + 32 * s

  local allTools = workspace and S.mapEditMode == "events" and EVENT_TOOLS or TOOLS
  local basicTools = workspace and S.mapEditMode == "events"
    and BASIC_EVENT_TOOLS or BASIC_TERRAIN_TOOLS
  local visibleTools = {}
  for _, tool in ipairs(allTools) do
    if MapBuilder.supportsTool(S, tool.id) and (S.builderAdvancedTools
        or basicTools[tool.id] or S.builderTool == tool.id) then
      visibleTools[#visibleTools + 1] = tool
    end
  end
  Kit.text("micro", "ACTION", x, toolY + 7 * s, PAL.caption)
  Kit.offerTooltip(x, toolY, 50 * s, 26 * s,
    "Choose what clicking the map does")
  tx = x + 50 * s
  for _, tool in ipairs(visibleTools) do
    local bw = math.max(48 * s, Kit.textWidth("micro", tool.label) + 14 * s)
    if tx + bw > x + w and tx > x + 50 * s then
      toolY = toolY + 29 * s
      tx = x + 50 * s
    end
    local tip = tool.key and (tool.label .. " (" .. tool.key:upper() .. ") — " .. tool.tip) or tool.tip
    if Kit.chip(tx, toolY, bw, 26 * s, tool.label,
        (S.builderTool or "pencil") == tool.id, PAL.blue, PAL.steel, tip) then
      useTool(S, tool)
    end
    tx = tx + bw + 3 * s
  end
  local moreLabel = S.builderAdvancedTools and "Fewer tools" or "More tools"
  local moreW = Kit.textWidth("micro", moreLabel) + 18 * s
  if tx + moreW > x + w and tx > x + 50 * s then
    toolY = toolY + 29 * s
    tx = x + 50 * s
  end
  if Kit.chip(tx, toolY, moreW, 26 * s, moreLabel,
      S.builderAdvancedTools == true, PAL.yellow, PAL.steel,
      "Show selection, collision, warp, trainer, and other advanced tools") then
    S.builderAdvancedTools = not S.builderAdvancedTools
  end

  local barY = toolY + 31 * s
  local barBottom = barY + 24 * s
  if Generation.isGen3(S) and (S.builderTool=="object" or S.builderTool=="item") then
    barBottom=require("Gen3MapTemplates").drawPlacement(S,x,barY+29*s,w,S.builderTool=="item" and "pickup" or nil)
  end
  if EVENT_TOOL_BY_ID[S.builderTool] then
    local ownBar = S.builderTool == "path"
      or S.builderTool == "trigger"
      or S.builderTool == "berry"
    if not ownBar then
      if Kit.button(x, barY, 62 * s, 24 * s, "Dialog",
          { kind = "ghost", tooltip = "Open dialog for this map or selected event" }) then
        local Dialog = require("Dialog")
        Dialog.openMap(S, S.mapId)
      end
      if Kit.chip(x + 66 * s, barY, 58 * s, 24 * s, "Script",
          S.builderShowScript == true, PAL.yellow, PAL.steel,
          "Edit the selected NPC/sign command list") then
        if Generation.isGen3(S) then
          local key=({objects="mapObjectIndex",signs="mapSignIndex",coordEvents="g3CoordIndex",warps="mapWarpIndex"})[S.mapSection]
          if not (key and require("Gen3EventWindow").request(S,S.mapId,S.mapSection,S[key])) then S.status="Click an event on the map to edit it." end
        else
          S.builderShowScript = not S.builderShowScript
          if S.builderShowScript then
            S._builderScriptFor = nil
            ownSelectedTalk(S, App)
          end
        end
      end
      Kit.text("micro", Kit.ellipsize("micro",
        Generation.isGen3(S) and "Click an event to edit; drag to move" or "Click a cell to place; drag an existing marker to move it", w - 140 * s),
        x + 130 * s, barY + 5 * s, PAL.muted)
    end
    local bx = x
    if S.builderTool == "trainer" then
      local Maps = require("Maps")
      local fieldY = barY + 29 * s
      Kit.text("micro", "Class", bx, fieldY + 5 * s, PAL.caption)
      Kit.offerTooltip(bx, fieldY, 42 * s, 24 * s,
        "Trainer class from the game, such as YOUNGSTER")
      Maps.drawTrainerClassPicker(S, {
        x = bx + 42 * s, y = fieldY, w = 160 * s, h = 24 * s,
        current = S.trainerId,
        tooltip = "Trainer class from the game. Click to pick from the list",
        onPick = function(id)
          S.trainerId = Maps.normalizeTrainerClass(S, id)
        end,
      })
      Kit.text("micro", "Party", bx + 212 * s, fieldY + 5 * s, PAL.caption)
      Kit.offerTooltip(bx + 212 * s, fieldY, 40 * s, 24 * s,
        "Which party this trainer uses (1 is the first team)")
      local party = Kit.textfield("builder_trainer_party", bx + 252 * s,
        fieldY, 48 * s, 24 * s,
        tostring(S.placeTrainerParty or 1), "1",
        "Party number this trainer uses (1 is the first team)")
      S.placeTrainerParty = math.max(1, math.floor(tonumber(party) or 1))
      barBottom = fieldY + 24 * s
    elseif S.builderTool == "wild" then
      local fieldY = barY + 29 * s
      local defaultSp = Generation.isGen2(S) and "SUDOWOODO" or "ARTICUNO"
      Kit.text("micro", "Species", bx, fieldY + 5 * s, PAL.caption)
      Kit.offerTooltip(bx, fieldY, 52 * s, 24 * s,
        "Which Pokémon appears as this static encounter")
      SpeciesPicker.field(S, {
        x = bx + 52 * s, y = fieldY, w = 160 * s, h = 24 * s,
        current = S.placeWildSpecies or defaultSp,
        title = "PLACE WILD SPECIES",
        tooltip = "Pick the Pokémon for this static wild encounter",
        onPick = function(id)
          S.placeWildSpecies = id
        end,
      })
      Kit.text("micro", "Level", bx + 222 * s, fieldY + 5 * s, PAL.caption)
      Kit.offerTooltip(bx + 222 * s, fieldY, 42 * s, 24 * s,
        "Level of the placed wild Pokémon (1–100)")
      local level = Kit.textfield("builder_wild_level", bx + 264 * s,
        fieldY, 48 * s, 24 * s,
        tostring(S.placeWildLevel or 50), "50",
        "Level of the placed wild Pokémon (1–100)")
      S.placeWildLevel = math.max(1, math.min(100,
        math.floor(tonumber(level) or 50)))
      barBottom = fieldY + 24 * s
    elseif S.builderTool == "berry" then
      local Maps = require("Maps")
      Kit.text("micro", "FRUIT", x, barY + 5 * s, PAL.caption)
      Kit.offerTooltip(x, barY, 48 * s, 24 * s,
        "Fruit the tree gives when picked. Daily pick is shared by fruit type")
      local bx, by = x + 48 * s, barY
      S.builderBerryItem = S.builderBerryItem or "BERRY"
      for _, rec in ipairs(Maps.BERRY_TYPES or {}) do
        local bw = Kit.textWidth("micro", rec.label) + 14 * s
        if bx + bw > x + w and bx > x + 48 * s then
          by, bx = by + 26 * s, x + 48 * s
          barBottom = by + 24 * s
        end
        if Kit.chip(bx, by, bw, 24 * s, rec.label,
            S.builderBerryItem == rec.id, PAL.green, PAL.steel,
            string.format("%s — plant a %s tree", rec.label, rec.id)) then
          S.builderBerryItem = rec.id
        end
        bx = bx + bw + 3 * s
      end
      Kit.text("micro", "Click a cell to plant. Daily pick is shared with that fruit type.",
        x, barBottom + 4 * s, PAL.muted)
      barBottom = barBottom + 18 * s
    elseif S.builderTool == "path" then
      S.builderPath = S.builderPath or { cells = {}, target = "player" }
      Kit.text("micro", "WALK", x, barY + 5 * s, PAL.caption)
      Kit.offerTooltip(x, barY, 46 * s, 24 * s,
        "Who follows this route after you Bind it")
      local bx = x + 46 * s
      for _, rec in ipairs({
        { id = "player", label = "Player",
          tip = "Bind this walk route to the player" },
        { id = "npc", label = "NPC",
          tip = "Bind this walk route to the selected NPC" },
      }) do
        if Kit.chip(bx, barY, 58 * s, 24 * s, rec.label,
            S.builderPath.target == rec.id, PAL.blue, PAL.steel, rec.tip) then
          S.builderPath.target = rec.id
        end
        bx = bx + 62 * s
      end
      if Kit.button(bx, barY, 70 * s, 24 * s, "Bind", {
          kind = "good", enabled = #(S.builderPath.cells or {}) >= 2,
          tooltip = "Attach this route to the selected event" }) then
        require("Maps").bindWalkPath(S, App)
      end
      if Kit.button(bx + 74 * s, barY, 56 * s, 24 * s, "Clear",
          { kind = "ghost", tooltip = "Clear the unfinished path" }) then
        S.builderPath.cells = {}
        S.status = "Path cleared"
      end
      if Kit.button(bx + 134 * s, barY, 62 * s, 24 * s, "Delete", {
          kind = "danger",
          tooltip = "Remove this route from the selected event (Delete key)",
        }) then
        require("Maps").removeWalkPath(S, App)
      end
      Kit.text("micro", string.format(
        "%d cells — click the map in order, then Bind. Delete removes the route.",
        #(S.builderPath.cells or {})),
        x, barY + 28 * s, PAL.muted)
      barBottom = barY + 42 * s
    elseif S.builderTool == "trigger" then
      Kit.text("micro", "STEP", x, barY + 5 * s, PAL.caption)
      Kit.offerTooltip(x, barY, 42 * s, 24 * s,
        "Step tiles stop the player and run dialog")
      if Kit.button(x + 42 * s, barY, 70 * s, 24 * s, "Delete", {
          kind = "danger",
          enabled = S.eventHookCellIdx ~= nil,
          tooltip = "Remove the selected trigger (Delete key)",
        }) then
        require("Maps").removeTriggerCell(S, App)
      end
      Kit.text("micro",
        "Click a cell to stop the player. Select one, then Delete.",
        x + 118 * s, barY + 5 * s, PAL.muted)
      barBottom = barY + 24 * s
    end
  elseif S.builderTool=="visual_height" then
    Kit.text("micro", "3D HEIGHT", x, barY + 5 * s, PAL.caption)
    local bx, by = x + 76 * s, barY
    for value = 0, 15 do
      if bx + 30 * s > x + w then bx, by = x + 76 * s, by + 29 * s end
      if Kit.chip(bx, by, 30 * s, 26 * s, tostring(value),
          (S.builderVisualHeight or 0) == value, PAL.blue, PAL.steel,
          "Editor visual height; passage and runtime rendering stay unchanged") then
        S.builderVisualHeight = value
      end
      bx = bx + 33 * s
    end
    by = by + 30 * s
    bx = x
    for _, shape in ipairs(require("MapPreview3D").shapes) do
      local bw = (shape.id:match("corner") and 92 or 68) * s
      if bx + bw > x + w and bx > x then bx, by = x, by + 29 * s end
      if Kit.chip(bx, by, bw, 26 * s, shape.label,
          (S.builderVisualShape or "flat") == shape.id, PAL.blue, PAL.steel,
          "Ramps rise one height level toward this edge; corners raise one vertex") then
        S.builderVisualShape = shape.id
      end
      bx = bx + bw + 3 * s
    end
    barBottom = by + 28 * s
  elseif S.builderTool=="visual_object" then
    local bx, by = x, barY
    for _, mode in ipairs({{"tree","Tree"},{"building","Building"},{"furniture","Furniture"},{"wall_decor","Wall prop"},{"potted_plant","Plant"},{"sign","Sign"},{"fence","Fence"},{"none","Remove"}}) do
      if bx+82*s>x+w and bx>x then bx,by=x,by+29*s end
      if Kit.chip(bx,by,82*s,26*s,mode[2],(S.builderObjectKind or "tree")==mode[1],PAL.green,PAL.steel,
          "Drag the complete object artwork in the 2D map. Wall props stand upright at the mounting height.") then
        S.builderObjectKind=mode[1]
        local d=require('MapObjects3D').propDefaults[mode[1]]
        S.builderPropMount=d and d.mount or 0
        S.builderObjectSize=d and d.size or 3
      end
      bx=bx+85*s
    end
    by=by+30*s
    if Kit.button(x,by,150*s,26*s,'Import 3D model',{
        tooltip='Import a static OBJ (+ MTL), glTF or GLB, including PNG/JPEG textures. Assets are embedded in the mod.'}) then
      App.pickFile('Import custom 3D model','3D models (*.obj;*.gltf;*.glb)|*.obj;*.gltf;*.glb',function(path)
        MapBuilder.importModel(S,path,App,source)
      end)
    end
    local library=source.visualModelLibrary or {}
    if not library[S.builderModelIndex or 1] then S.builderModelIndex=1 end
    if #library>0 then
      local pickerX=x+154*s
      if pickerX+150*s>x+w then pickerX,by=x,by+30*s end
      local ids,labels={},{}
      for i,m in ipairs(library) do ids[#ids+1]=tostring(i);labels[tostring(i)]=m.name end
      require('ChoicePicker').field(S,{x=pickerX,y=by,w=math.min(x+w-pickerX,230*s),h=26*s,
        current=tostring(S.builderModelIndex or 1),ids=ids,labels=labels,title='CUSTOM MODEL',
        tooltip='Choose an imported model, then drag its anchor footprint on the map. Height scales the model uniformly.',
        onPick=function(id) S.builderModelIndex=tonumber(id);S.builderObjectKind='model';S.builderPropMount=0 end})
      local placeX=pickerX+math.min(x+w-pickerX,230*s)+4*s
      if placeX+130*s>x+w then placeX,by=x,by+30*s end
      if Kit.chip(placeX,by,130*s,26*s,'Place model',S.builderObjectKind=='model',PAL.green,PAL.steel,
          'Drag a footprint to position the model. Use Collision to set passage separately.') then S.builderObjectKind='model' end
    end
    by=by+30*s
    if S.builderObjectKind~='model' then
      local fx,fy=x,by
      for _,entry in ipairs({{'auto','Default'},{'cutout','Artwork'},{'voxel','Thin solid'},{'box','Box'},{'flat','Flat'}}) do
        if fx+76*s>x+w and fx>x then fx,fy=x,fy+29*s end
        if Kit.chip(fx,fy,76*s,26*s,entry[2],(S.builderNativeTreatment or 'auto')==entry[1],PAL.blue,PAL.steel,
            'Override the native-art shape; redraw its footprint to apply. Rebuilding profiles preserves your correction.') then S.builderNativeTreatment=entry[1] end
        fx=fx+79*s
      end
      by=fy+30*s
    end
    Kit.text("micro","MODEL HEIGHT",x,by+5*s,PAL.caption)
    bx=x+104*s
    for _,size in ipairs({.5,1,2,3,4,5,6}) do
      if bx+32*s>x+w then bx,by=x+104*s,by+29*s end
      if Kit.chip(bx,by,32*s,26*s,tostring(size),(S.builderObjectSize or 3)==size,PAL.blue,PAL.steel,
          "Height of newly placed models in map cells") then S.builderObjectSize=size end
      bx=bx+35*s
    end
    by=by+30*s
    if S.builderObjectKind=='model' or require('MapObjects3D').propDefaults[S.builderObjectKind] then
      Kit.text('micro','MOUNT Z',x,by+5*s,PAL.caption)
      bx=x+74*s
      for _,z in ipairs({0,.5,1,1.5,2}) do
        if bx+32*s>x+w then bx,by=x+74*s,by+29*s end
        if Kit.chip(bx,by,32*s,26*s,tostring(z),S.builderPropMount==z,PAL.blue,PAL.steel,
            'Raise the object above the floor without changing terrain or collision') then S.builderPropMount=z end
        bx=bx+35*s
      end
      by=by+30*s
    end
    if Kit.button(x,by,150*s,26*s,"Rotate "..tostring(S.builderObjectRotation or 0).." deg",{}) then
      S.builderObjectRotation=((S.builderObjectRotation or 0)+45)%360
    end
    local leanX=x+154*s
    if leanX+118*s>x+w then leanX,by=x,by+29*s end
    if Kit.chip(leanX,by,118*s,26*s,"Lean 45 deg",S.builderTreeLean==45,PAL.green,PAL.steel,
        "Lean any object back 45 degrees; redraw its footprint to apply") then S.builderTreeLean=S.builderTreeLean==45 and 0 or 45 end
    by=by+30*s
    if Kit.chip(x,by,160*s,26*s,"Auto native objects",source.visualAutoObjects~=false,PAL.green,PAL.steel,
        "Recognize supported native tree and building tile patterns") then
      source.visualAutoObjects=source.visualAutoObjects==false
      App.markDirty()
    end
    local playX=x+164*s
    if (Generation.id(S)=="emerald" or Generation.id(S)=="firered" or Generation.id(S)=="leafgreen") and playX+118*s>x+w then playX,by=x,by+29*s end
    if (Generation.id(S)=="emerald" or Generation.id(S)=="firered" or Generation.id(S)=="leafgreen") and Kit.chip(playX,by,118*s,26*s,"Play in 3D",source.visualPlayable==true,PAL.green,PAL.steel,
        "Export this map with playable 3D terrain in the selected game") then
      source.visualPlayable=source.visualPlayable~=true
      App.markDirty()
    end
    by=by+30*s
    local environment=require('Environment3D').kind(source)
    local buildLabel=source.visualNativeProfile and "Rebuild native 3D" or "Build native 3D"
    if Kit.button(x,by,154*s,26*s,buildLabel,{
        tooltip=environment and "Raise native cave walls or underwater reefs; keep paths, exits, Dive data and manual edits."
          or "Create a roofless room with raised native furniture. Keeps collision, events, warps and manual objects."}) then
      local ok,err=pcall(require('NativeMapProfiles3D').build,S,source.id,{})
      if ok then App.markDirty() else S.status='3D profile failed: '..tostring(err) end
    end
    if source.visualNativeProfile then
      local profile=source.visualNativeProfile
      Kit.text('micro',Kit.ellipsize('micro',profile.category..' / '..tostring(profile.fallbackCells or 0)..' fallback cells',math.max(1,w-160*s)),x+160*s,by+7*s,PAL.muted)
    end
    Kit.text("micro",Kit.ellipsize("micro","Drag artwork; middle-drag or Space+drag to pan",w),x,by+33*s,PAL.muted)
    barBottom=by+54*s
  elseif S.builderTool=="elevation" then
    local modeX = x
    for _, mode in ipairs({{"pencil", "Pencil"}, {"fill", "Fill"}, {"rectangle", "Square"}}) do
      if Kit.chip(modeX, barY, 72 * s, 26 * s, mode[2],
          (S.builderElevationMode or "pencil") == mode[1], PAL.blue, PAL.steel,
          mode[1] == "fill" and "Fill connected cells with the same elevation"
            or mode[1] == "rectangle" and "Drag a filled rectangle of elevation cells"
            or "Paint elevation by clicking or dragging") then
        S.builderElevationMode = mode[1]
      end
      modeX = modeX + 75 * s
    end
    barY = barY + 30 * s
    Kit.text("micro", "HEIGHT", x, barY + 5 * s, PAL.caption)
    local bx, by = x + 56 * s, barY
    for value = 0, 15 do
      if bx + 30 * s > x + w then bx, by = x + 56 * s, by + 29 * s end
      if Kit.chip(bx, by, 30 * s, 26 * s, tostring(value),
          (S.builderElevation or 3) == value, PAL.blue, PAL.steel,
          "Paint elevation " .. value .. ". Click or drag on the selected map; select a neighbor to edit its side.") then
        S.builderElevation = value
      end
      bx = bx + 33 * s
    end
    barBottom = by + 28 * s
  elseif S.builderTool=="bridge" then
    local B=require("Gen3Bridges")
    require("ChoicePicker").field(S,{x=x,y=barY,w=240*s,h=26*s,current=S.builderBridgeMode or "deck_horizontal",ids=B.modes,labels=B.labels,title="BRIDGE PART",
      tooltip="First paint the lower ground and its collision. Deck adds the selected tile above it. Mark an entrance just beyond each end, aligned with the bridge. Remove restores the untouched lower ground.",
      onPick=function(id) S.builderBridgeMode=id end})
    Kit.text("micro",Kit.ellipsize("micro","Entrances go beyond each end.",math.max(1,w-250*s)),x+250*s,barY+5*s,PAL.muted)
    barBottom=barY+30*s
  elseif (S.builderTool or "pencil") == "collision" then
    Kit.text("micro", "PASSAGE", x, barY + 5 * s, PAL.caption)
    Kit.offerTooltip(x, barY, 56 * s, 24 * s,
      "What happens when the player walks onto a cell")
    local bx, modeY = x + 56 * s, barY
    for _, mode in ipairs(LayeredMap.COLLISION_MODES) do
      if not LayeredMap.WARP_COLLISION[mode] then
      local label = COLLISION_LABEL[mode] or mode
      local bw = Kit.textWidth("micro", label) + 16 * s
      if bx + bw > x + w and bx > x + 56 * s then
        modeY, bx = modeY + 27 * s, x + 56 * s
        barBottom = modeY + 24 * s
      end
      if Kit.chip(bx, modeY, bw, 24 * s, label,
          LayeredMap.collisionBase(S.builderCollision or "solid") == mode,
          PAL.green, PAL.steel, COLLISION_TIP[mode]) then
        S.builderCollision = mode
        if mode == "ledge" then
          S.builderLedgeDir = S.builderLedgeDir or "down"
        elseif mode == "face" then
          S.builderFaceDir = S.builderFaceDir or "up"
        end
      end
      bx = bx + bw + 3 * s
      end
    end
    -- FireRed only: whirlpools (Gen3Whirlpool), crossed with WHIRLPOOL.
    if Generation.isGen3(S) then
      for _, mode in ipairs({"waterfall", "whirlpool"}) do
      local label = COLLISION_LABEL[mode]
      local bw = Kit.textWidth("micro", label) + 16 * s
      if bx + bw > x + w and bx > x + 56 * s then
        modeY, bx = modeY + 27 * s, x + 56 * s
        barBottom = modeY + 24 * s
      end
      if Kit.chip(bx, modeY, bw, 24 * s, label, S.builderCollision == mode,
          PAL.green, PAL.steel, COLLISION_TIP[mode]) then
        S.builderCollision = mode
      end
      bx = bx + bw + 3 * s
      end
      if S.builderCollision == "whirlpool" then
        local sw = Kit.textWidth("micro", "Crossing settings") + 16 * s
        if bx + sw > x + w and bx > x + 56 * s then
          modeY, bx = modeY + 27 * s, x + 56 * s
          barBottom = modeY + 24 * s
        end
        if Kit.chip(bx, modeY, sw, 24 * s, "Crossing settings", S.builderWhirlSettings == true,
            PAL.blue, PAL.steel, "Move, badge, messages and sound for every whirlpool") then
          S.builderWhirlSettings = not S.builderWhirlSettings
        end
        bx = bx + sw + 3 * s
        if S.builderWhirlSettings then
          barBottom = require("Gen3WhirlpoolPanel").settings(S, App, x, math.max(barBottom, modeY + 24 * s) + 8 * s,
            math.min(w, 720 * s))
        end
      end
    end
    if LayeredMap.collisionBase(S.builderCollision or "solid") == "ledge" then
      if bx + 120 * s > x + w and bx > x + 56 * s then
        modeY, bx = modeY + 27 * s, x + 56 * s
        barBottom = modeY + 24 * s
      end
      for _, d in ipairs({
        { id = "down", label = "v" },
        { id = "left", label = "<" },
        { id = "right", label = ">" },
        { id = "up", label = "^" },
      }) do
        if Kit.chip(bx, modeY, 24 * s, 24 * s, d.label,
            (S.builderLedgeDir or "down") == d.id,
            { 255, 140, 40 }, PAL.steel,
            LEDGE_DIR_TIP[d.id]) then
          S.builderLedgeDir = d.id
          S.builderCollision = "ledge"
        end
        bx = bx + 27 * s
      end
    end
    if LayeredMap.collisionBase(S.builderCollision or "solid") == "face" then
      if bx + 120 * s > x + w and bx > x + 56 * s then
        modeY, bx = modeY + 27 * s, x + 56 * s
        barBottom = modeY + 24 * s
      end
      for _, d in ipairs({
        { id = "up", label = "N" },
        { id = "down", label = "S" },
        { id = "left", label = "W" },
        { id = "right", label = "E" },
      }) do
        if Kit.chip(bx, modeY, 24 * s, 24 * s, d.label,
            (S.builderFaceDir or "up") == d.id,
            { 240, 110, 50 }, PAL.steel,
            FACE_DIR_TIP[d.id]) then
          S.builderFaceDir = d.id
          S.builderCollision = "face"
        end
        bx = bx + 27 * s
      end
    end
  elseif (S.builderTool or "pencil") == "exits" then
    local gen3 = Generation.isGen3(S)
    Kit.text("micro", "EXIT", x, barY + 5 * s, PAL.caption)
    Kit.offerTooltip(x, barY, 42 * s, 24 * s,
      gen3 and "Paint the native FR/LG exit behavior, then set its destination with Warp"
        or "Paint the exit kind so a Gold warp uses the right animation")
    local bx = x + 42 * s
    S.builderExitType = S.builderExitType or "door"
    local modeY = barY
    local exitTypes = gen3 and require("Gen3Collision").exitTypes or EXIT_TYPES
    local validExit = false
    for _, mode in ipairs(exitTypes) do
      if mode.id == S.builderExitType then validExit = true end
    end
    if not validExit then S.builderExitType = "door" end
    for _, mode in ipairs(exitTypes) do
      local bw = Kit.textWidth("micro", mode.label) + 16 * s
      if bx + bw > x + w and bx > x + 42 * s then
        modeY, bx = modeY + 27 * s, x + 42 * s
        barBottom = modeY + 24 * s
      end
      if Kit.chip(bx, modeY, bw, 24 * s, mode.label,
          S.builderExitType == mode.id, PAL.yellow, PAL.steel, mode.tip) then
        S.builderExitType = mode.id
        if mode.id == "carpet" then
          S.builderCarpetDir = S.builderCarpetDir or "down"
        end
      end
      bx = bx + bw + 3 * s
    end
    if S.builderExitType == "carpet" then
      if bx + 120 * s > x + w and bx > x + 42 * s then
        modeY, bx = modeY + 27 * s, x + 42 * s
        barBottom = modeY + 24 * s
      end
      for _, d in ipairs(WARP_DIRS) do
        if Kit.chip(bx, modeY, 24 * s, 24 * s, d.label,
            (S.builderCarpetDir or "down") == d.id,
            { 50, 200, 180 }, PAL.steel, CARPET_DIR_TIP[d.id]) then
          S.builderCarpetDir = d.id
          S.builderExitType = "carpet"
        end
        bx = bx + 27 * s
      end
    end
    Kit.text("micro", gen3 and "Paint the cell, then use Warp to set its destination."
        or "Paint the cell, then place a Warp. Gold uses this kind.",
      x, modeY + 28 * s, PAL.muted)
    barBottom = modeY + 42 * s
  elseif (S.builderTool or "pencil") == "select" then
    local count = #(S.builderSelections or {})
    Kit.text("micro", count == 0 and "Drag to select, or press an arrow key over the map"
      or string.format("%d selected range(s) · arrows move tiles", count),
      x, barY + 5 * Kit.scale, PAL.muted)
    local actionX, actionY = x, barY + 27 * s
    local function slot(width)
      if actionX + width > x + w and actionX > x then
        actionX, actionY = x, actionY + 27 * s
      end
      local sx, sy = actionX, actionY
      actionX = actionX + width + 4 * s
      barBottom = math.max(barBottom, actionY + 24 * s)
      return sx, sy
    end
    local bx, by = slot(34 * s)
    if Kit.button(bx, by, 34 * s, 24 * s,
         "All", { kind = "accent", tooltip = "Select every cell on this map (Ctrl+A)" }) then
      selectAll(S, source)
    end
    bx, by = slot(48 * s)
    if Kit.button(bx, by, 48 * s, 24 * s,
        "Copy", { kind = "accent", enabled = count > 0,
           tooltip = "Copy the selected cells (Ctrl+C)" }) then
      copySelection(S, source)
    end
    bx, by = slot(50 * s)
    if Kit.button(bx, by, 50 * s, 24 * s,
        "Paste", { kind = "good", enabled = S.builderClip ~= nil,
           tooltip = "Paste at the selection origin, or at the pointer with Ctrl+V" }) then
      pasteSelection(S, source, App, false)
    end
    for _, move in ipairs({ { "<", -1, 0 }, { ">", 1, 0 },
        { "^", 0, -1 }, { "v", 0, 1 } }) do
      bx, by = slot(24 * s)
      if Kit.button(bx, by, 24 * s, 24 * s, move[1],
          { kind = "ghost", enabled = count > 0,
             tooltip = "Move the selected cells one tile" }) then
        moveSelectedTiles(S, source, move[2], move[3], App)
      end
    end
    for _,direction in ipairs({-1,1}) do
      bx,by=slot(100*s)
      if Kit.button(bx,by,100*s,24*s,direction==-1 and "Rotate left" or "Rotate right",{enabled=count>0,
          tooltip="Turn each selected tile on the active map layer by 90 degrees"}) then
        local ok,err=pcall(require("TileRotation").rotateSelection,S,source,direction,App)
        if not ok then S.status=tostring(err) end
      end
    end
    for _,axis in ipairs({"horizontal","vertical"}) do
      bx,by=slot(100*s)
      if Kit.button(bx,by,100*s,24*s,axis=="horizontal" and "Mirror H" or "Mirror V",{enabled=count>0,
          tooltip=axis=="horizontal" and "Mirror each selected tile left to right" or "Mirror each selected tile top to bottom"}) then
        local ok,err=pcall(require("TileRotation").mirrorSelection,S,source,axis,App)
        if not ok then S.status=tostring(err) end
      end
    end
    bx, by = slot(78 * s)
    if Kit.button(bx, by, 78 * s, 24 * s,
        "Clear tiles", { kind = "danger", enabled = count > 0,
           tooltip = "Erase tiles across all layers inside the selected ranges" }) then
      clearSelections(S, source, App)
    end
    bx, by = slot(68 * s)
    if Kit.button(bx, by, 68 * s, 24 * s,
        "Deselect", { kind = "ghost", enabled = count > 0,
          tooltip = "Clear the current selection" }) then
      S.builderSelections = {}
    end
  elseif (S.builderTool or "pencil") == "warp" then
    local draft = S.builderWarpDraft
    local instruction = not draft and "Click the source cell"
      or draft.phase == "destination" and "Select a map, then click the arrival cell"
      or "Select a map, then click the return destination"
    Kit.text("micro", instruction, x, barY + 5 * Kit.scale, PAL.yellow)
    if draft and Kit.button(x + 330 * Kit.scale, barY,
        70 * Kit.scale, 24 * Kit.scale, "Cancel", {
          kind = "ghost", tooltip = "Stop placing this warp" }) then
      S.builderWarpDraft = nil
      S.status = "Warp placement cancelled"
    end
  else
    local layer = activeLayer(S, source)
    local label = layer and layer.name or "No layer"
    Kit.text("micro", "Active layer: " .. label,
      x, barY + 5 * Kit.scale, PAL.muted)
  end
  return barBottom + 5 * s
end

local function drawStencilSection(S, source, x, y, w, App)
  Kit.text("micro", "STENCIL", x, y, PAL.caption)
  if type(source.stencilImage) == "string" and source.stencilImage ~= "" then
    if Kit.chip(x + w - 84 * Kit.scale, y - 3 * Kit.scale,
        40 * Kit.scale, 20 * Kit.scale, "Move",
        S.builderStencilMove == true, PAL.blue, PAL.steel,
        "Drag the stencil on the canvas. Ctrl-drag also works.") then
      S.builderStencilMove = not S.builderStencilMove
      S.status = S.builderStencilMove
        and "Drag on the canvas to move the stencil"
        or "Pencil paints tiles again"
    end
    if Kit.chip(x + w - 40 * Kit.scale, y - 3 * Kit.scale,
        40 * Kit.scale, 20 * Kit.scale, "Eye",
        source.stencilVisible ~= false, PAL.green, PAL.steel,
        "Show or hide the stencil") then
      source.stencilVisible = source.stencilVisible == false
      App.markDirty()
    end
  else
    Kit.textRight("micro", "Editor only", x + w, y, PAL.muted)
  end
  y = y + 16 * Kit.scale
  local half = (w - 4 * Kit.scale) / 2
  if Kit.button(x, y, half, 25 * Kit.scale, "Use PNG", {
      kind = "accent",
      tooltip = "Trace a screenshot over the tiles. Scale it to match." }) then
    importStencil(S, source, App)
  end
  if Kit.button(x + half + 4 * Kit.scale, y, half, 25 * Kit.scale, "Clear", {
      kind = "ghost",
      enabled = type(source.stencilImage) == "string" and source.stencilImage ~= "",
      tooltip = "Remove the stencil image" }) then
    source.stencilImage = nil
    App.markDirty()
  end
  y = y + 30 * Kit.scale
  if Kit.button(x, y, w, 25 * Kit.scale, "Use as map", {
      kind = "good",
      tooltip = "Resize this map to the PNG and paint Ground as 16x16 tiles" }) then
    usePngAsMap(S, source, App)
  end
  y = y + 30 * Kit.scale
  if Generation.isGen3(S) and require("Gen3MapBlocks").hasSheet(S, source) then
    if Kit.button(x, y, w, 25 * Kit.scale, "Make FireRed blocks", {
        kind = "accent",
        tooltip = "Turn this map's PNG picture into blocks you can edit in GFX > Blocks" }) then
      sheetToBlocks(S, source, App)
    end
    y = y + 30 * Kit.scale
  end
  local stencilName = source.stencilImage
  if type(stencilName) == "string" and stencilName ~= "" then
    stencilName = stencilName:match("[^/\\]+$") or stencilName
    Kit.text("micro", Kit.ellipsize("micro", stencilName, w), x, y, PAL.faint)
    y = y + 16 * Kit.scale
    local m = stencilMeasure(S, source)
    if m then
      local fits = m.cellWidth == source.cellWidth and m.cellHeight == source.cellHeight
      Kit.text("micro", string.format("%dx%d cells%s", m.cellWidth, m.cellHeight,
          m.scale > 1 and string.format(" · %dx image", m.scale) or ""),
        x, y + 3 * Kit.scale, fits and PAL.muted or PAL.heading)
      if Kit.chip(x + w - 40 * Kit.scale, y, 40 * Kit.scale, 20 * Kit.scale,
          "Size", false, PAL.green, PAL.steel,
          "Resize the map to the stencil and line the stencil up 1:1") then
        if fits or sizeMapToStencil(S, source, App, m) then
          source.stencilScale = 1 / m.scale
          source.stencilX = -m.phaseX / m.scale
          source.stencilY = -m.phaseY / m.scale
          App.markDirty()
          S.status = string.format("Map is %dx%d cells, stencil 1:1",
            m.cellWidth, m.cellHeight)
        end
      end
      y = y + 24 * Kit.scale
    end
    Kit.text("micro", "Opacity", x, y + 5 * Kit.scale, PAL.caption)
    Kit.offerTooltip(x, y, 70 * Kit.scale, 24 * Kit.scale,
      "How strongly the stencil shows over the tiles")
    if Kit.stepper(x + 70 * Kit.scale, y, 26 * Kit.scale, 24 * Kit.scale, "-",
        { tooltip = "Make the stencil more transparent" }) then
      source.stencilOpacity = clamp((source.stencilOpacity or 0.45) - 0.1, 0, 1)
      App.markDirty()
    end
    Kit.text("mono", string.format("%.0f%%",
        (source.stencilOpacity or 0.45) * 100),
      x + 102 * Kit.scale, y + 5 * Kit.scale, PAL.heading)
    if Kit.stepper(x + 154 * Kit.scale, y, 26 * Kit.scale, 24 * Kit.scale, "+",
        { tooltip = "Make the stencil more opaque" }) then
      source.stencilOpacity = clamp((source.stencilOpacity or 0.45) + 0.1, 0, 1)
      App.markDirty()
    end
    y = y + 32 * Kit.scale
    local stencilImage = Preview.image(S, source.stencilImage)
    local iw, ih = 1, 1
    if stencilImage then iw, ih = stencilImage:getDimensions() end
    local scale = stencilScaleValue(source, iw, ih)
    Kit.text("micro", "Scale", x, y + 5 * Kit.scale, PAL.caption)
    Kit.offerTooltip(x, y, 70 * Kit.scale, 24 * Kit.scale,
      "Resize the stencil to match the map")
    if Kit.stepper(x + 70 * Kit.scale, y, 26 * Kit.scale, 24 * Kit.scale, "-",
        { tooltip = "Shrink the stencil" }) then
      source.stencilScale = clamp(scale * 0.9, 0.05, 8)
      App.markDirty()
    end
    Kit.text("mono", string.format("%.0f%%", scale * 100),
      x + 102 * Kit.scale, y + 5 * Kit.scale, PAL.heading)
    if Kit.stepper(x + 154 * Kit.scale, y, 26 * Kit.scale, 24 * Kit.scale, "+",
        { tooltip = "Enlarge the stencil" }) then
      source.stencilScale = clamp(scale * 1.1, 0.05, 8)
      App.markDirty()
    end
    if Kit.chip(x + w - 40 * Kit.scale, y + 2 * Kit.scale,
        40 * Kit.scale, 20 * Kit.scale, "Fit",
        false, PAL.green, PAL.steel,
        "Fit the stencil inside the map") then
      source.stencilScale = stencilFitScale(source, iw, ih)
      source.stencilX, source.stencilY = 0, 0
      App.markDirty()
    end
    y = y + 32 * Kit.scale
  else
    Kit.text("micro", "Optional trace image over the tiles", x, y, PAL.muted)
    y = y + 18 * Kit.scale
  end
  return y + 10 * Kit.scale
end

local function drawLayersPane(S, source, x, y, w, h, App)
  FormPane.track(S, "builderLayersScroll", source.id)
  local contentY, view = FormPane.begin(S, "builderLayersScroll", x, y, w, h)
  w = view.contentW
  local by = drawStencilSection(S, source, x, contentY, w, App)
  local rowH = 28 * Kit.scale
  for index, layer in ipairs(source.layers) do
    local ry = by + (index - 1) * rowH
    if Kit.row(x, ry, w, rowH - 2 * Kit.scale,
        S.builderLayer == index, PAL.blue, 5 * Kit.scale) then
      S.builderLayer = index
    end
    Kit.text("micro", Kit.ellipsize("micro", layer.name, w - 88 * Kit.scale),
      x + 7 * Kit.scale, ry + 7 * Kit.scale,
      layer.visible == false and PAL.faint or PAL.heading)
    if Kit.chip(x + w - 80 * Kit.scale, ry + 2 * Kit.scale,
        34 * Kit.scale, 22 * Kit.scale, "Eye", layer.visible ~= false,
        PAL.green, PAL.steel, "Show or hide this layer in the editor") then
      layer.visible = layer.visible == false and true or false
      App.markDirty()
    end
    if Kit.chip(x + w - 42 * Kit.scale, ry + 2 * Kit.scale,
        40 * Kit.scale, 22 * Kit.scale, "Out", layer.export ~= false,
        PAL.blue, PAL.steel, "Included in the saved game map by default") then
      layer.export = layer.export == false and true or false
      App.markDirty()
    end
  end
  by = by + math.max(1, #source.layers) * rowH + 5 * Kit.scale
  local bw = (w - 4 * Kit.scale) / 2
  if Kit.button(x, by, bw, 25 * Kit.scale, "Add layer", {
      kind = "good", tooltip = "Add a decoration layer above the current one" }) then
    local _, index = LayeredMap.addLayer(source, "Decoration")
    S.builderLayer = index
    App.markDirty()
  end
  if Kit.button(x + bw + 4 * Kit.scale, by, bw, 25 * Kit.scale, "Delete layer",
      { kind = "danger", enabled = (S.builderLayer or 1) > 1,
        tooltip = "Remove the selected layer" }) then
    local ok, err = LayeredMap.removeLayer(source, S.builderLayer or 1)
    if ok then
      S.builderLayer = clamp((S.builderLayer or 1) - 1, 1, #source.layers)
      App.markDirty()
    else S.status = err end
  end
  by = by + 30 * Kit.scale
  if Kit.button(x, by, bw, 25 * Kit.scale, "Move layer up",
      { kind = "accent", tooltip = "Draw this layer above the next layer" }) then
    S.builderLayer = LayeredMap.moveLayer(source, S.builderLayer or 1, 1)
    App.markDirty()
  end
  if Kit.button(x + bw + 4 * Kit.scale, by, bw, 25 * Kit.scale, "Move layer down",
      { kind = "accent", tooltip = "Draw this layer below the previous layer" }) then
    S.builderLayer = LayeredMap.moveLayer(source, S.builderLayer or 1, -1)
    App.markDirty()
  end
  local layer = activeLayer(S, source)
  if layer then
    by = by + 34 * Kit.scale
    Kit.text("micro", "Name", x, by + 5 * Kit.scale, PAL.caption)
    Kit.offerTooltip(x, by, 54 * Kit.scale, 24 * Kit.scale,
      "Editor-only name for this layer")
    local name = field(App, "builder_layer_name", x + 54 * Kit.scale, by,
      w - 54 * Kit.scale, 24 * Kit.scale, layer.name or layer.id, "Layer name",
      "Editor-only name for this layer")
    if name ~= (layer.name or layer.id) then layer.name = name end
    by = by + 32 * Kit.scale
    Kit.text("micro", "Opacity", x, by + 5 * Kit.scale, PAL.caption)
    Kit.offerTooltip(x, by, 70 * Kit.scale, 24 * Kit.scale,
      "How strongly this layer draws in the editor")
    if Kit.stepper(x + 70 * Kit.scale, by, 26 * Kit.scale, 24 * Kit.scale, "-",
        { tooltip = "Make this layer more transparent" }) then
      layer.opacity = clamp((layer.opacity or 1) - 0.1, 0, 1)
      App.markDirty()
    end
    Kit.text("mono", string.format("%.0f%%", (layer.opacity or 1) * 100),
      x + 102 * Kit.scale, by + 5 * Kit.scale, PAL.heading)
    if Kit.stepper(x + 154 * Kit.scale, by, 26 * Kit.scale, 24 * Kit.scale, "+",
        { tooltip = "Make this layer more opaque" }) then
      layer.opacity = clamp((layer.opacity or 1) + 0.1, 0, 1)
      App.markDirty()
    end
    by = by + 32 * Kit.scale
  end
  FormPane.finish(S, "builderLayersScroll", contentY, by, view)
end

local function drawTilesetPane(S, x, y, w, h, App)
  local source = LayeredMap.sourceDescriptor(S, S.builderSourceId)
  if not source then
    Kit.emptyBox(x, y, w, math.min(h, 100 * Kit.scale), "Import a tileset PNG")
    return
  end
  Kit.text("small", "Tile animation", x, y, PAL.heading)
  Kit.textRight("micro", source.name or source.id, x + w, y + 2 * Kit.scale,
    PAL.muted)
  y = y + 24 * Kit.scale
  if source.runtimeTileset then
    Kit.text("micro", "Pick the starting tile, then set frames. Plays on the map.",
      x, y, PAL.muted)
    y = y + 22 * Kit.scale
  else
  Kit.text("micro", "Color mode", x, y + 5 * Kit.scale, PAL.caption)
  local cx = x + 82 * Kit.scale
  for _, option in ipairs({
    { id = "palette", label = "Day/night",
      tip = "Remap this tileset with the map palette so time of day can recolor it" },
    { id = "true_color", label = "Fixed",
      tip = "Keep PNG colors. Night only shifts colors that already match the map palette" },
  }) do
    local bw = Kit.textWidth("micro", option.label) + 16 * Kit.scale
    if Kit.chip(cx, y, bw, 24 * Kit.scale, option.label,
        (source.colorMode or "palette") == option.id,
        PAL.blue, PAL.steel, option.tip) then
      source.colorMode = option.id
      App.markDirty()
    end
    cx = cx + bw + 4 * Kit.scale
  end
  y = y + 28 * Kit.scale
  Kit.text("micro", (source.colorMode or "palette") == "palette"
      and "Uses this map's palette — day, night, and morning follow the game."
      or "PNG colors stay put. Switch to Day/night if this tileset should follow time of day.",
    x, y, PAL.muted)
  y = y + 16 * Kit.scale
  end
  local tile = S.builderTile or 0
  local frames = source.animations and source.animations[tile]
  local count = frames and #frames or 1
  local duration = frames and frames[1] and frames[1].duration or 200
  local function copyFrames(value)
    local copy = {}
    for index, frame in ipairs(value or {}) do
      copy[index] = { tile = frame.tile, duration = frame.duration }
    end
    return copy
  end
  local available = math.max(1, (source.count or 1) - tile)
  Kit.text("micro", "1. Selected tile: " .. tostring(tile), x, y, PAL.caption)
  Kit.textRight("micro", string.format("%d consecutive tile%s available",
    available, available == 1 and "" or "s"), x + w, y, PAL.faint)
  y = y + 18 * Kit.scale
  local ax = x
  for _, frameCount in ipairs({ 1, 2, 3, 4, 6, 8 }) do
    local possible = frameCount <= available
    local label = frameCount == 1 and "Static" or tostring(frameCount)
    local bw = frameCount == 1 and 58 * Kit.scale or 32 * Kit.scale
    if Kit.chip(ax, y, bw, 24 * Kit.scale, label, count == frameCount,
        possible and PAL.green or PAL.steel, PAL.steel,
        possible and "Use this many consecutive tiles as animation frames"
          or "Not enough tiles remain after the selected tile") and possible then
      local ok, err = LayeredMap.setSourceAnimation(
        source, tile, frameCount, duration)
      if ok then
        App.markDirty()
        S.status = frameCount == 1
          and string.format("Tile %d is now static", tile)
          or string.format("Created %d-frame animation on tile %d", frameCount, tile)
      else
        S.status = err
      end
    end
    ax = ax + bw + 3 * Kit.scale
  end
  y = y + 34 * Kit.scale
  if frames then
    Kit.text("micro", "2. Edit frames", x, y, PAL.caption)
    y = y + 18 * Kit.scale
    local function saveFrames(nextFrames, message)
      local ok, err = LayeredMap.setAnimationFrames(source, tile, nextFrames)
      if ok then
        App.markDirty()
        S.status = message
      else
        S.status = err
      end
    end
    for index, frame in ipairs(frames) do
      local rowY = y + (index - 1) * 29 * Kit.scale
      Kit.text("micro", tostring(index), x, rowY + 5 * Kit.scale, PAL.faint)
      Kit.text("micro", "Tile", x + 18 * Kit.scale, rowY + 5 * Kit.scale,
        PAL.caption)
      local fieldKey = tostring(source.id) .. "_" .. tostring(tile)
        .. "_" .. tostring(index)
      local tileId = "builder_anim_tile_" .. fieldKey
      local tileValue = field(App, tileId, x + 46 * Kit.scale, rowY,
        44 * Kit.scale, 24 * Kit.scale, tostring(frame.tile), "0",
        "Source tile index shown in this animation frame")
      Kit.text("micro", "ms", x + 96 * Kit.scale, rowY + 5 * Kit.scale,
        PAL.caption)
      Kit.offerTooltip(x + 96 * Kit.scale, rowY, 18 * Kit.scale, 24 * Kit.scale,
        "How long this frame stays on screen")
      local timeId = "builder_anim_ms_" .. fieldKey
      local timeValue = field(App, timeId, x + 114 * Kit.scale, rowY,
        48 * Kit.scale, 24 * Kit.scale, tostring(frame.duration), "200",
        "Frame duration in milliseconds (minimum 16)")
      if Kit.focus ~= tileId and Kit.focus ~= timeId then
        local nextTile = clamp(math.floor(tonumber(tileValue) or frame.tile),
          0, math.max(0, (source.count or 1) - 1))
        local nextDuration = math.max(16,
          math.floor(tonumber(timeValue) or frame.duration))
        if nextTile ~= frame.tile or nextDuration ~= frame.duration then
          local nextFrames = copyFrames(frames)
          nextFrames[index].tile = nextTile
          nextFrames[index].duration = nextDuration
          saveFrames(nextFrames, string.format("Updated animation frame %d", index))
          frames = source.animations and source.animations[tile] or frames
        end
      end
      local bx = x + w - 94 * Kit.scale
      if Kit.stepper(bx, rowY, 22 * Kit.scale, 24 * Kit.scale, "^",
          { tooltip = "Move this frame earlier" })
          and index > 1 then
        local nextFrames = copyFrames(frames)
        nextFrames[index - 1], nextFrames[index] = nextFrames[index], nextFrames[index - 1]
        saveFrames(nextFrames, "Moved animation frame up")
        break
      end
      if Kit.stepper(bx + 24 * Kit.scale, rowY, 22 * Kit.scale, 24 * Kit.scale, "v",
          { tooltip = "Move this frame later" })
          and index < #frames then
        local nextFrames = copyFrames(frames)
        nextFrames[index + 1], nextFrames[index] = nextFrames[index], nextFrames[index + 1]
        saveFrames(nextFrames, "Moved animation frame down")
        break
      end
      if Kit.button(bx + 50 * Kit.scale, rowY, 44 * Kit.scale, 24 * Kit.scale,
          "Delete", { kind = "danger", enabled = #frames > 2,
            tooltip = "Remove this animation frame" }) then
        local nextFrames = copyFrames(frames)
        table.remove(nextFrames, index)
        saveFrames(nextFrames, "Deleted animation frame")
        break
      end
    end
    y = y + #frames * 29 * Kit.scale + 4 * Kit.scale
    if Kit.button(x, y, 92 * Kit.scale, 24 * Kit.scale, "+ Add frame", {
        kind = "good", enabled = #frames < 16,
        tooltip = "Append a frame; its tile and duration can be edited above" }) then
      local nextFrames = copyFrames(frames)
      local last = nextFrames[#nextFrames]
      nextFrames[#nextFrames + 1] = {
        tile = math.min((source.count or 1) - 1, (last.tile or tile) + 1),
        duration = last.duration or 200,
      }
      saveFrames(nextFrames, "Added animation frame")
    end
    Kit.text("micro", "Each frame can use any tile and timing (minimum 16 ms).",
      x, y + 31 * Kit.scale, PAL.muted)
  else
    Kit.text("micro", "Choose 2 or more frames to create the animation.",
      x, y, PAL.muted)
  end
end

local function nodeTargetText(project, node)
  local target = node.targetNode and project.mapWarpNodes[node.targetNode]
  if target then
    return string.format("%s (%d,%d)", target.map, target.x, target.y)
  end
  if node.targetMap and node.targetIndex then
    return string.format("%s warp %d", node.targetMap, node.targetIndex)
  end
  return "arrival only"
end

local function drawWarpsPane(S, source, x, y, w, h, App)
  local bottom = y + h
  Kit.text("micro", "New warp", x, y, PAL.caption)
  y = y + 18 * Kit.scale
  local wx = x
  for _, mode in ipairs({
    { id = "two_way", label = "Two-way",
      tip = "Click source, then destination. Both cells warp to each other" },
    { id = "one_way", label = "One-way",
      tip = "Click source, then destination. Arrival is one-way" },
    { id = "custom_return", label = "Custom return",
      tip = "Click source, destination, then a third cell for the return" },
  }) do
    local bw = Kit.textWidth("micro", mode.label) + 16 * Kit.scale
    if Kit.chip(wx, y, bw, 24 * Kit.scale, mode.label,
        (S.builderWarpMode or "two_way") == mode.id, PAL.blue, PAL.steel,
        mode.tip) then
      S.builderWarpMode = mode.id
      S.builderWarpDraft = nil
      S.builderTool = "warp"
    end
    wx = wx + bw + 3 * Kit.scale
  end
  y = y + 34 * Kit.scale
  local nodes = LayeredMap.nodesForMap(S.project, S.builderMapId)
  Kit.text("micro", string.format("Endpoints on this map (%d)", #nodes), x, y, PAL.caption)
  y = y + 18 * Kit.scale
  local rowH = 30 * Kit.scale
  local listH = math.max(rowH, bottom - y - 68 * Kit.scale)
  local perPage = math.max(1, math.floor(listH / rowH))
  local offset = clamp(S.builderWarpOffset or 0, 0,
    math.max(0, #nodes - perPage))
  local scrollId = "builderWarpOffset"
  offset = Kit.scroll(x, y, w, listH, offset, #nodes, perPage, 2, scrollId)
  local rowW = w - (#nodes > perPage and 14 * Kit.scale or 0)
  Kit.pushClip(x, y, w, listH)
  for row = 1, perPage do
    local index = offset + row
    local node = nodes[index]
    if not node then break end
    local label = string.format("%s (%d,%d) -> %s",
      node.active and "Warp" or "Arrival", node.x, node.y,
      nodeTargetText(S.project, node))
    local ry = y + (row - 1) * rowH
    if Kit.row(x, ry, rowW, 27 * Kit.scale,
        S.builderWarpNodeId == node.id, PAL.blue, 5 * Kit.scale) then
      S.builderWarpNodeId = node.id
    end
    Kit.text("micro", Kit.ellipsize("micro", label, rowW - 12 * Kit.scale),
      x + 6 * Kit.scale, ry + 7 * Kit.scale,
      node.active and PAL.heading or PAL.muted)
  end
  Kit.popClip()
  if #nodes > perPage then
    S.builderWarpOffset = Kit.scrollbar(x + w - 11 * Kit.scale, y,
      10 * Kit.scale, listH, offset, #nodes, perPage, scrollId)
  else
    S.builderWarpOffset = 0
  end
  y = y + listH
  local selected = S.builderWarpNodeId
    and S.project.mapWarpNodes[S.builderWarpNodeId]
  if selected and selected.map ~= source.id then
    selected = nil
  end
  if selected then
    local index = selected.y * source.cellWidth + selected.x + 1
    local mode = source.collision and source.collision[index]
    local base, dir = LayeredMap.collisionBase(mode)
    local cur = base == "carpet" and dir or nil
    Kit.text("micro", "Walk to enter", x, y + 2 * Kit.scale, PAL.caption)
    local dx = x + Kit.textWidth("micro", "Walk to enter") + 10 * Kit.scale
    local dy = y
    if Kit.chip(dx, dy, 36 * Kit.scale, 22 * Kit.scale, "Any",
        cur == nil, PAL.yellow, PAL.steel,
        "Warp as soon as the player steps on this cell") then
      if base == "carpet" then
        LayeredMap.setCollision(source, selected.x, selected.y, "door")
        App.markDirty()
      end
    end
    dx = dx + 40 * Kit.scale
    for _, d in ipairs(WARP_DIRS) do
      if Kit.chip(dx, dy, 22 * Kit.scale, 22 * Kit.scale, d.label,
          cur == d.id, { 50, 200, 180 }, PAL.steel, CARPET_DIR_TIP[d.id]) then
        LayeredMap.setCollision(source, selected.x, selected.y,
          "carpet_" .. d.id)
        App.markDirty()
      end
      dx = dx + 25 * Kit.scale
    end
    y = y + 26 * Kit.scale
  end
  if Kit.button(x, y + 4 * Kit.scale, w, 26 * Kit.scale,
      "Delete selected endpoint", { kind = "danger", enabled = selected ~= nil,
        tooltip = "Targets pointing here become inactive arrival records" }) then
    LayeredMap.removeWarpNode(S.project, selected.id)
    S.builderWarpNodeId = nil
    App.markDirty()
    S.status = "Deleted warp endpoint"
  end
end

local function copyStampCells(cells)
  local copy = {}
  for i, cell in ipairs(cells or {}) do
    copy[i] = { dx = cell.dx, dy = cell.dy, tile = cell.tile }
  end
  return copy
end

local function drawStampsPane(S, x, y, w, h, App)
  local bottom = y + h
  S.project.mapStamps = S.project.mapStamps or {}
  local stamps = S.project.mapStamps
  local cells, sourceId = stampCells(S)
  Kit.text("small", "Custom stamps", x, y, PAL.heading)
  y = y + 22 * Kit.scale
  Kit.text("micro", "Saved brushes keep their tileset, so they work from any sheet.",
    x, y, PAL.muted)
  y = y + 20 * Kit.scale
  S._stampNameDraft = S._stampNameDraft or "House"
  S._stampNameDraft = Kit.textfield("builder_stamp_name", x, y,
    w - 88 * Kit.scale, 26 * Kit.scale, S._stampNameDraft, "name",
    "Name for the saved multi-tile brush")
  if Kit.button(x + w - 84 * Kit.scale, y, 84 * Kit.scale, 26 * Kit.scale,
      "Save", { kind = "good", enabled = type(cells) == "table" and #cells > 0,
        tooltip = "Save the current multi-tile brush" }) then
    local id = "stamp_" .. tostring((S.project.nextStamp or 1))
    S.project.nextStamp = (S.project.nextStamp or 1) + 1
    stamps[#stamps + 1] = {
      id = id,
      name = (S._stampNameDraft ~= "" and S._stampNameDraft) or id,
      source = sourceId or S.builderSourceId,
      cells = copyStampCells(cells),
    }
    App.markDirty()
    S.status = "Saved stamp " .. stamps[#stamps].name
  end
  y = y + 34 * Kit.scale
  if #stamps == 0 then
    Kit.text("micro", "No saved stamps yet. Drag a range in Assembly, then Save.",
      x, y, PAL.faint)
    return
  end
  local rowH = 30 * Kit.scale
  local listH = math.max(rowH, bottom - y)
  local perPage = math.max(1, math.floor(listH / rowH))
  local offset = clamp(S.builderStampOffset or 0, 0,
    math.max(0, #stamps - perPage))
  offset = Kit.scroll(x, y, w, listH, offset, #stamps, perPage, 1,
    "builderStampOffset")
  local rowW = w - (#stamps > perPage and 14 * Kit.scale or 0)
  Kit.pushClip(x, y, w, listH)
  for row = 1, perPage do
    local index = offset + row
    local stamp = stamps[index]
    if not stamp then break end
    local ry = y + (row - 1) * rowH
    local on = S.builderStamp and S.builderStamp.id == stamp.id
    if Kit.row(x, ry, rowW - 52 * Kit.scale, 27 * Kit.scale, on, PAL.blue,
        5 * Kit.scale) then
      setStamp(S, stamp.source, copyStampCells(stamp.cells), stamp.id)
      S.status = "Using stamp " .. tostring(stamp.name)
    end
    Kit.text("micro", Kit.ellipsize("micro",
        string.format("%s  (%d tiles)", stamp.name or stamp.id,
          #(stamp.cells or {})),
        rowW - 64 * Kit.scale),
      x + 6 * Kit.scale, ry + 7 * Kit.scale, PAL.heading)
    if Kit.button(x + rowW - 48 * Kit.scale, ry + 2 * Kit.scale,
        48 * Kit.scale, 23 * Kit.scale, "Del", {
          kind = "danger", tooltip = "Delete this saved stamp" }) then
      table.remove(stamps, index)
      App.markDirty()
      break
    end
  end
  Kit.popClip()
  if #stamps > perPage then
    S.builderStampOffset = Kit.scrollbar(x + w - 11 * Kit.scale, y,
      10 * Kit.scale, listH, offset, #stamps, perPage, "builderStampOffset")
  else
    S.builderStampOffset = 0
  end
end

local PANE_INFO = {
  details = { label = "Map setup", help = "Name, size, encounters, and map behavior" },
  layers = { label = "Layers", help = "Choose what you paint on and arrange draw order" },
  tileset = { label = "Tile animation", help = "Animate individual source tiles" },
  stamps = { label = "Custom stamps", help = "Save and reuse multi-tile brushes" },
  warps = { label = "Doors & exits", help = "Connect this map to another location" },
}

local function drawPaneNavigation(S, x, y, w)
  local s = Kit.scale
  local tabs = { "details", "layers", "tileset", "stamps", "warps" }
  local bw = (w - 4 * s) / 2
  for index, id in ipairs(tabs) do
    local col, row = (index - 1) % 2, math.floor((index - 1) / 2)
    local tx, ty = x + col * (bw + 4 * s), y + row * 30 * s
    local info = PANE_INFO[id]
    if Kit.chip(tx, ty, bw, 27 * s, info.label,
        S.builderPane == id, PAL.blue, PAL.steel, info.help) then
      S.builderPane = id
      if id == "warps" then S.builderTool = "warp" end
    end
  end
  local info = PANE_INFO[S.builderPane] or PANE_INFO.layers
  local rows = math.ceil(#tabs / 2)
  Kit.text("micro", Kit.ellipsize("micro", info.help, w),
    x, y + (rows * 30 + 3) * s, PAL.muted)
  return y + (rows * 30 + 22) * s
end

local function drawProperties(S, source, x, y, w, h, App)
  if S.builderPane == "details" then
    Kit.card(x, y, w, h, 10 * Kit.scale)
    local s = Kit.scale
    local contentY = drawPaneNavigation(S, x + 10 * s, y + 8 * s, w - 20 * s)
    local Maps = require("Maps")
    Maps.drawDetails(S, x, contentY, w, h - (contentY - y), App)
    return
  end
  Kit.card(x, y, w, h, 10 * Kit.scale)
  local px, py = x + 10 * Kit.scale, y + 9 * Kit.scale
  local innerW = w - 20 * Kit.scale
  S.builderPane = S.builderPane or "layers"
  py = drawPaneNavigation(S, px, py, innerW)
  if S.builderPane == "layers" then
    Kit.text("micro", "MAP SIZE", px, py, PAL.caption)
    Kit.textRight("micro", string.format("Current: %d x %d cells",
      source.cellWidth, source.cellHeight), px + innerW, py, PAL.muted)
    py = py + 18 * Kit.scale
    local draft = S._builderSizeDraft
    if not draft or draft.map ~= source.id then
      draft = { map = source.id, w = tostring(source.cellWidth),
        h = tostring(source.cellHeight) }
      S._builderSizeDraft = draft
    end
    local function stepSize(key, delta)
      local value = math.floor(tonumber(draft[key]) or source[
        key == "w" and "cellWidth" or "cellHeight"])
      draft[key] = tostring(math.max(2, value + delta))
    end
    Kit.text("micro", "Width", px, py + 5 * Kit.scale, PAL.heading)
    Kit.offerTooltip(px, py, 48 * Kit.scale, 25 * Kit.scale,
      "Walkable width in 16x16 cells. Must stay even")
    if Kit.stepper(px + 48 * Kit.scale, py, 24 * Kit.scale, 25 * Kit.scale, "-",
        { tooltip = "Decrease width by 2 cells" }) then
      stepSize("w", -2)
    end
    draft.w = Kit.textfield("builder_map_w", px + 76 * Kit.scale, py,
      72 * Kit.scale, 25 * Kit.scale, draft.w, "20",
      "Width in 16x16 cells. Must be even, 2 or larger")
    if Kit.stepper(px + 152 * Kit.scale, py, 24 * Kit.scale, 25 * Kit.scale, "+",
        { tooltip = "Increase width by 2 cells" }) then
      stepSize("w", 2)
    end
    py = py + 31 * Kit.scale
    Kit.text("micro", "Height", px, py + 5 * Kit.scale, PAL.heading)
    Kit.offerTooltip(px, py, 48 * Kit.scale, 25 * Kit.scale,
      "Walkable height in 16x16 cells. Must stay even")
    if Kit.stepper(px + 48 * Kit.scale, py, 24 * Kit.scale, 25 * Kit.scale, "-",
        { tooltip = "Decrease height by 2 cells" }) then
      stepSize("h", -2)
    end
    draft.h = Kit.textfield("builder_map_h", px + 76 * Kit.scale, py,
      72 * Kit.scale, 25 * Kit.scale, draft.h, "18",
      "Height in 16x16 cells. Must be even, 2 or larger")
    if Kit.stepper(px + 152 * Kit.scale, py, 24 * Kit.scale, 25 * Kit.scale, "+",
        { tooltip = "Increase height by 2 cells" }) then
      stepSize("h", 2)
    end

    py=py+31*Kit.scale
    local anchors={"top-left","top-right","bottom-left","bottom-right"}
    local anchor=S.builderResizeAnchor or "top-left"
    if Kit.button(px,py,innerW,25*Kit.scale,"Keep "..anchor,{tooltip="Choose the corner that stays fixed when resizing"}) then
      for i,a in ipairs(anchors) do if a==anchor then S.builderResizeAnchor=anchors[i%#anchors+1];break end end
    end
    local newWidth, newHeight = tonumber(draft.w), tonumber(draft.h)
    local whole = newWidth and newHeight
      and newWidth == math.floor(newWidth) and newHeight == math.floor(newHeight)
    local valid = whole and newWidth >= 2 and newHeight >= 2
      and newWidth % 2 == 0 and newHeight % 2 == 0
    local changed = valid and (newWidth ~= source.cellWidth
      or newHeight ~= source.cellHeight)
    local shrinking = valid and (newWidth < source.cellWidth
      or newHeight < source.cellHeight)
    local cropped = 0
    local fixed=S.builderResizeAnchor or "top-left"
    local dx=valid and fixed:find("right") and newWidth-source.cellWidth or 0
    local dy=valid and fixed:find("bottom") and newHeight-source.cellHeight or 0
    local function outside(e)
      return e.x+dx<0 or e.y+dy<0 or e.x+dx>=newWidth or e.y+dy>=newHeight
    end
    if shrinking then
      for _, node in pairs(S.project.mapWarpNodes or {}) do
        if node.map == source.id and outside(node) then
          cropped = cropped + 1
        end
      end
      local map = S.project.maps and S.project.maps[source.id]
      local function countCropped(list)
        for _, event in ipairs(list or {}) do
          if outside(event) then cropped = cropped + 1 end
        end
      end
      if map then
        countCropped(map.objects)
        countCropped(map.warps)
        countCropped(map.signs)
        countCropped(map.bgEvents)
        countCropped(map.coordEvents)
      end
    end
    py = py + 33 * Kit.scale
    if not valid then
      Kit.text("micro", "Use whole, even values of at least 2 cells.",
        px, py, PAL.red)
    elseif shrinking then
      local warning = cropped > 0
        and string.format("Shrinking crops terrain and removes %d event(s).", cropped)
        or "Shrinking crops terrain opposite the fixed corner."
      Kit.text("micro", Kit.ellipsize("micro", warning, innerW),
        px, py, PAL.yellow)
    else
      Kit.text("micro", "Fixed corner: "..(S.builderResizeAnchor or "top-left"),
        px, py, PAL.muted)
    end
    py = py + 20 * Kit.scale
    local half = (innerW - 4 * Kit.scale) / 2
    if Kit.button(px, py, half, 26 * Kit.scale, "Reset", {
        kind = "ghost", enabled = changed or not valid,
        tooltip = "Restore the current map size" }) then
      draft.w, draft.h = tostring(source.cellWidth), tostring(source.cellHeight)
      Kit.blur()
    end
    if Kit.button(px + half + 4 * Kit.scale, py, half, 26 * Kit.scale,
        shrinking and "Resize & Crop" or "Apply Resize", {
          kind = shrinking and "danger" or "good", enabled = changed,
          tooltip = "Resize from the selected fixed corner" }) then
      App.beginEditBatch()
      local ok, result = LayeredMap.resizeMap(
        S.project, source.id, newWidth, newHeight, S.builderResizeAnchor)
      if ok then
        S.builderSelections = {}
        App.markDirty()
        App.endEditBatch()
        draft.w, draft.h = tostring(source.cellWidth), tostring(source.cellHeight)
        S.status = result > 0
          and string.format("Resized map; removed %d out-of-bounds event(s)", result)
          or string.format("Resized map to %d x %d cells", newWidth, newHeight)
      else
        App.endEditBatch()
        S.status = "Resize rejected: " .. tostring(result)
      end
      Kit.blur()
    end
    py = py + 36 * Kit.scale
  end
  local remaining = y + h - py - 8 * Kit.scale
  if S.builderPane == "tileset" then
    drawTilesetPane(S, px, py, innerW, remaining, App)
  elseif S.builderPane == "warps" then
    drawWarpsPane(S, source, px, py, innerW, remaining, App)
  elseif S.builderPane == "stamps" then
    drawStampsPane(S, px, py, innerW, remaining, App)
  else
    drawLayersPane(S, source, px, py, innerW, remaining, App)
  end
end

-- Public panel API

function MapBuilder.keypressed(S, key, App)
  if not S or not S.project then return false end
  resetUnsupportedTool(S)
  if S.tileDedup then
    if key=="escape" then S.tileDedup=nil end
    return true
  end
  if key == "escape" and S.builderNewMap then
    S.builderNewMap = nil
    Kit.blur()
    S.status = "New map cancelled"
    return true
  end
  local source = mapSource(S)
  if not source then return false end
  if Kit.focus then return false end
  if S._builderDrag and S._builderDrag.tool == "select" then
    if key == "escape" then
      S._builderDrag, S.builderRangeDraft = nil, nil
      S.status = "Selection drag cancelled"
    end
    return true
  end
  local ctrl = love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")
    or love.keyboard.isDown("lgui") or love.keyboard.isDown("rgui")
  local selecting = S.mapEditMode ~= "events" and S.builderTool == "select"
  local move = SELECTION_ARROWS[key]
  if selecting and move then
    if S._builderDrag then return true end
    local x0, y0, x1, y1 = selectionBounds(S)
    if not x0 then
      if S.builderHoverMap ~= source.id or S._mapHoverCx == nil then return false end
      S.builderSelections = {{x0 = S.builderHoverX, y0 = S.builderHoverY,
        x1 = S.builderHoverX, y1 = S.builderHoverY}}
      return true
    end
    if ctrl then
      local dx = clamp(move[1], -x0, source.cellWidth - 1 - x1)
      local dy = clamp(move[2], -y0, source.cellHeight - 1 - y1)
      moveSelectionOutline(S, source, dx, dy)
    else
      moveSelectedTiles(S, source, move[1], move[2], App)
    end
    return true
  end
  if not ctrl and S.mapEditMode ~= "events" and not love.keyboard.isDown("lalt", "ralt") then
    local tool = TOOL_SHORTCUTS[key]
    if tool and not S._builderDrag and not S._builderStroke and not S._assemblyDrag then
      useTool(S, tool)
      return true
    end
  end
  if selecting and ctrl and key == "a" then
    selectAll(S, source)
    return true
  end
  if ctrl and (key == "c" or key == "v") then
    if S.mapEditMode == "events" then
      local Maps = require("Maps")
      local ok, msg
      if key == "c" then
        ok, msg = Maps.copySelectedEvent(S)
      else
        ok, msg = Maps.pasteEvent(S, App)
      end
      S.status = msg or (ok and (key == "c" and "Copied event" or "Pasted event")
        or "Event copy/paste failed")
    elseif key == "c" then
      copySelection(S, source)
    else
      pasteSelection(S, source, App, true)
    end
    return true
  end
  if key == "delete" or key == "backspace" then
    if S.mapEditMode == "events" and Kit.focus == nil then
      return require("Maps").deleteSelectedEvent(S, App)
    elseif #(S.builderSelections or {}) > 0 and Kit.focus == nil then
      clearSelections(S, source, App)
      return true
    end
  elseif key == "escape" and S.builderWarpDraft then
    S.builderWarpDraft = nil
    S.status = "Warp placement cancelled"
    return true
  elseif key == "escape" and selecting and #(S.builderSelections or {}) > 0 then
    S.builderSelections = {}
    return true
  end
  return false
end

function MapBuilder.update(S, dt)
  local drag=S and S._builderDrag
  local view=S and S._builderSelectViewport
  if drag and drag.tool=="select" and view and love.mouse.isDown(1) and not Kit.blockClicks then
    local mx,my=love.mouse.getPosition()
    local edge=24*Kit.scale
    local function speed(pos,low,high)
      if pos<low+edge then return -clamp((low+edge-pos)/edge,0,1) end
      if pos>high-edge then return clamp((pos-high+edge)/edge,0,1) end
      return 0
    end
    local step=400*math.min(tonumber(dt) or 0,0.05)/math.max(0.25,S.builderZoom or 1)
    S.builderCamX=(S.builderCamX or 0)+speed(mx,view.x,view.x+view.w)*step
    S.builderCamY=(S.builderCamY or 0)+speed(my,view.y,view.y+view.h)*step
  end
  if not (S and S._builderViewHit and not Kit.focus and love.keyboard) then return end
  local dx, dy = 0, 0
  if love.keyboard.isDown("a") then dx = dx - 1 end
  if love.keyboard.isDown("d") then dx = dx + 1 end
  if love.keyboard.isDown("w") then dy = dy - 1 end
  if love.keyboard.isDown("s") then dy = dy + 1 end
  if dx ~= 0 or dy ~= 0 then
    local step = 360 * (tonumber(dt) or 0) / math.max(0.25, S.builderZoom or 1)
    S.builderCamX = (S.builderCamX or 0) + dx * step
    S.builderCamY = (S.builderCamY or 0) + dy * step
  end
end

function MapBuilder.wheelmoved(S, dy, dx)
  if S and S.tileDedup then return false end
  if not (S and S._builderViewHit) then return false end
  dy, dx = tonumber(dy) or 0, tonumber(dx) or 0
  local shift = love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")
  local ctrl = love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")
  if dx ~= 0 or shift or ctrl then
    local amount = dx ~= 0 and -dx or -dy
    if shift then
      S.builderCamY = (S.builderCamY or 0) + amount * 48
    else
      S.builderCamX = (S.builderCamX or 0) + amount * 48
    end
  elseif dy ~= 0 then
    local oldZoom=S.builderZoom or 1
    local newZoom=clamp(oldZoom+(dy>0 and .25 or -.25),.25,8)
    local view=S._builderZoomViewport
    if view then
      local mx,my=love.mouse.getPosition()
      S.builderCamX=(S.builderCamX or 0)+(mx-view.x)*(1/oldZoom-1/newZoom)
      S.builderCamY=(S.builderCamY or 0)+(my-view.y)*(1/oldZoom-1/newZoom)
    end
    S.builderZoom=newZoom
  end
  return dy ~= 0 or dx ~= 0
end

-- The map view on its own, for the fullscreen preview window (MapPopout).
function MapBuilder.drawView(S, x, y, w, h, App)
  if not (S and S.project) then return end
  LayeredMap.ensureProject(S.project)
  S.builderTile = S.builderTile or 0
  local source = mapSource(S)
  if source then
    Kit.card(x, y, w, h, 10 * Kit.scale)
    drawCanvas(S, source, x, y, w, h, App)
  else
    require("Maps").drawPreview(S, x, y, w, h, App)
  end
end

function MapBuilder.draw(S, x, y, w, h, App)
  if not (S and S.project) then
    Kit.emptyBox(x, y, w, h, "Open or create a mod first")
    return
  end
  LayeredMap.ensureProject(S.project)
  if S.tileDedup then
    require("TileDedupPanel").draw(S,x,y,w,h,App)
    return
  end
  S.builderTool = S.builderTool or "pencil"
  resetUnsupportedTool(S)
  S.builderTile = S.builderTile or 0
  S.builderCollision = S.builderCollision or "solid"
  S.builderLedgeDir = S.builderLedgeDir or "down"
  S.builderWarpMode = S.builderWarpMode or "two_way"

  local s = Kit.scale
  local leftW = math.min(270 * s, math.max(220 * s, w * 0.22))
  local gap = 9 * s
  local centerX = x + leftW + gap
  local available = math.max(0, w - leftW - gap * 2)
  local rightMax = math.max(0, available - math.min(220 * s, available * 0.45))
  local rightMin = math.min(270 * s, rightMax)
  local rightW = clamp((S.builderPropertiesWidth or 320) * s, rightMin, rightMax)
  local dividerX = x + w - rightW - gap
  if not Kit.mouseDown then S._builderResizeProperties = nil end
  if Kit.mouseClicked and not Kit.blockClicks and Kit.hit(dividerX, y, gap, h) then
    S._builderResizeProperties = true
  end
  if S._builderResizeProperties and Kit.mouseDown and not Kit.blockClicks then
    rightW = clamp(x + w - Kit.mouseX - gap / 2, rightMin, rightMax)
    S.builderPropertiesWidth = rightW / s
    Kit.mouseClicked = false
  end
  local centerW = available - rightW
  local rightX = centerX + centerW + gap
  Kit.offerTooltip(rightX-gap,y,gap,h,"Drag to resize the map and properties panels")
  Theme.col(PAL.steel)
  love.graphics.rectangle("fill",rightX-gap/2-s,y+h/2-18*s,2*s,36*s, s,s)

  local mapListMin = S.builderNewMap and 244 * s or 210 * s
  local mapListH = math.min(290 * s, math.max(mapListMin, h * 0.43))
  drawMapList(S, x, y, leftW, mapListH, App)
  local source = mapSource(S)
  if source then
    drawTilePalette(S, source, x, y + mapListH + gap,
      leftW, h - mapListH - gap, App)
  elseif S.mapPreviewOnly then
    Kit.card(x, y + mapListH + gap, leftW, h - mapListH - gap, 10 * s)
    Kit.emptyBox(x + 10 * s, y + mapListH + gap + 10 * s,
      leftW - 20 * s, h - mapListH - gap - 20 * s,
      "Click Edit Map to unlock tiles and tools")
  else
    local Maps = require("Maps")
    Maps.drawClassicTileset(S, x, y + mapListH + gap,
      leftW, h - mapListH - gap, App)
  end

  if S.mapViewMode == "world" then
    S._builderViewHit = false
    local Maps = require("Maps")
    Maps.drawWorld(S, App, centerX, y, centerW + gap + rightW, h)
    return
  end

  if not source then
    if S.mapPreviewOnly then
      local Maps = require("Maps")
      Maps.drawPreview(S, centerX, y, centerW + gap + rightW, h, App)
    else
      Kit.card(centerX, y, centerW, h, 10 * s)
      local Maps = require("Maps")
      Maps.drawClassicTerrain(S, centerX, y, centerW, h, App)
      Maps.drawDetails(S, rightX, y, rightW, h, App)
    end
    return
  end

  local canvasY = drawToolbar(S, source, centerX, y, centerW, App)
  local scriptH = 0
  if S.mapEditMode == "events" and S.builderShowScript and not Generation.isGen3(S) then
    scriptH = math.min(280 * s, math.max(180 * s, (y + h - canvasY) * 0.42))
  end
  local canvasH = y + h - canvasY - (scriptH > 0 and (scriptH + 6 * s) or 0)
  Kit.card(centerX, canvasY, centerW, canvasH, 10 * s)
  drawCanvas(S, source, centerX, canvasY, centerW, canvasH, App)
  if scriptH > 0 then
    local sy = canvasY + canvasH + 6 * s
    Kit.card(centerX, sy, centerW, scriptH, 10 * s)
    local pad = 8 * s
    local target = selectedTalkTarget(S)
    local selKey = target
      and (tostring(target.mapId) .. "/" .. tostring(target.kind)
        .. "/" .. tostring(target.index))
      or nil
    if selKey and S._builderScriptFor ~= selKey then
      S._builderScriptFor = selKey
      ownSelectedTalk(S, App)
    end
    local hookCell
    if S.builderTool == "trigger" and S.eventHookCellIdx then
      local hooks = S.project.mapHooks and S.project.mapHooks[S.mapId]
      hookCell = hooks and hooks.onStepCells
        and hooks.onStepCells[S.eventHookCellIdx]
    end
    local steps, scriptId, mapId
    if hookCell and type(hookCell.steps) == "table" then
      steps, scriptId, mapId = hookCell.steps, "trigger", S.mapId
      S.eventMapId = mapId
    elseif target and type(target.scriptId) == "string" and target.scriptId ~= "" then
      local Events = require("Events")
      steps = Events.ownTalkScript(S, target.mapId, target.scriptId)
      scriptId, mapId = target.scriptId, target.mapId
      S.eventMapId = mapId
      S.eventScriptKey = mapId .. "/" .. scriptId
    elseif target then
      steps, scriptId, mapId = ownSelectedTalk(S, App)
    end
    if not steps then
      Kit.emptyBox(centerX + pad, sy + pad, centerW - 2 * pad, scriptH - 2 * pad,
        hookCell == nil and S.builderTool == "trigger"
          and "Click a trigger cell"
          or "Select an NPC or sign")
    else
      EventScriptEditor.draw(S, App, {
        x = centerX + pad, y = sy + pad,
        w = centerW - 2 * pad, h = scriptH - 2 * pad,
        steps = steps,
        scriptId = scriptId,
        listKey = "builder:" .. tostring(mapId) .. "/" .. tostring(scriptId),
        readOnly = false,
        onChange = function()
          if Generation.isGen2(S) then
            Gen2Talk.commitSteps(S, scriptId)
          end
        end,
      })
    end
  end
  if Generation.isGen3(S) and S.tab=='maps3d' then
    -- Keep the existing editor at full width; the right drawer holds live 3D.
    local previewH = S.mapHide3D and 32 * s or math.min(h * 0.55, 430 * s)
    require("MapPreview3D").draw(S, source, rightX, y, rightW, previewH, App)
    drawProperties(S, source, rightX, y + previewH + gap, rightW,
      math.max(40 * s, h - previewH - gap), App)
  else
    drawProperties(S, source, rightX, y, rightW, h, App)
  end
end

return MapBuilder
