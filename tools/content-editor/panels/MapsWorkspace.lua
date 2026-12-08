-- Maps workspace.

local Kit = require("Kit")
local Theme = require("Theme")
local MapBuilder = require("MapBuilder")
local Maps = require("Maps")
local LayeredMap = require("LayeredMap")
local Generation = require("Generation")
local ChoicePicker = require("ChoicePicker")

local MapsWorkspace = {}
local PAL = Theme.PAL

local function beginNewMap(S)
  local _, _, chosen = LayeredMap.mapStyleChoices(S)
  S.mapNewDraft = {
    id = "MY_FIRST_MAP", width = "20", height = "18",
    tileset = chosen,
    mapType = 1,
  }
  Kit.blur()
end

local function beginEditingMap(S, App, mapId)
  if not (S.project and mapId) then return false end
  local source, err = LayeredMap.convertMap(S, mapId)
  if not source then
    S.status = "Could not edit " .. tostring(mapId) .. ": " .. tostring(err)
    return false
  end
  S.mapId, S.builderMapId = source.id, source.id
  S.builderLayer = 1
  MapBuilder.useStartingBrush(S, source)
  S.builderSelections = {}
  S.builderPane = "layers"
  S.mapEditMode = "map"
  App.markDirty()
  S.status = "Editable copy created for " .. source.id
  return true
end

local function drawNewMapForm(S, x, y, w, App)
  local d, s = S.mapNewDraft, Kit.scale
  local gen3 = Generation.isGen3(S)
  Kit.card(x, y, w, (gen3 and 180 or 146) * s, 10 * s)
  local px, py = x + 14 * s, y + 10 * s
  Kit.text("caption", "CREATE A NEW MAP", px, py, PAL.heading)
  Kit.text("micro", "Size presets only. Change gameplay type in Map setup.",
    px + 142 * s, py + 2 * s, PAL.muted)
  py = py + 25 * s
  Kit.text("micro", "Map name", px, py + 5 * s, PAL.caption)
  Kit.offerTooltip(px, py, 68 * s, 26 * s,
    "Internal map id: letters, numbers, and underscores")
  d.id = Kit.textfield("maps_new_id", px + 68 * s, py, 190 * s, 26 * s,
    d.id, "MY_FIRST_MAP",
    "Internal map id: letters, numbers, and underscores")
  Kit.text("micro", "Letters, numbers, and underscores", px + 266 * s,
    py + 6 * s, PAL.muted)
  py = py + 32 * s
  Kit.text("micro", "Map size", px, py + 5 * s, PAL.caption)
  local presets = {
    { label = "Small room", w = 12, h = 10 },
    { label = "Town", w = 20, h = 18 },
    { label = "Large area", w = 32, h = 24 },
  }
  local bx = px + 68 * s
  for _, preset in ipairs(presets) do
    local active = tonumber(d.width) == preset.w and tonumber(d.height) == preset.h
    if Kit.chip(bx, py, 82 * s, 26 * s, preset.label, active,
        PAL.green, PAL.steel, string.format("%d x %d walkable cells", preset.w, preset.h)) then
      d.width, d.height = tostring(preset.w), tostring(preset.h)
    end
    bx = bx + 86 * s
  end
  Kit.text("micro", "Custom", bx + 2 * s, py + 5 * s, PAL.caption)
  d.width = Kit.textfield("maps_new_w", bx + 50 * s, py, 56 * s, 26 * s,
    d.width, "20", "Width in 16x16 cells. Must be even")
  Kit.text("micro", "x", bx + 110 * s, py + 6 * s, PAL.muted)
  d.height = Kit.textfield("maps_new_h", bx + 122 * s, py, 56 * s, 26 * s,
    d.height, "18", "Height in 16x16 cells. Must be even")
  py = py + 32 * s
  local ids, labels = LayeredMap.mapStyleChoices(S)
  Kit.text("micro", "Visual style", px, py + 5 * s, PAL.caption)
  ChoicePicker.field(S, {
    x = px + 68 * s, y = py, w = 240 * s, h = 26 * s,
    current = d.tileset, ids = ids, labels = labels, title = "VISUAL STYLE",
    tooltip = "Search game tilesets and imported PNGs for the starting tiles",
    onPick = function(id) d.tileset = id end,
  })
  local width, height = tonumber(d.width), tonumber(d.height)
  local valid = width and height and width >= 2 and height >= 2
    and width % 2 == 0 and height % 2 == 0
  if not valid then
    Kit.text("micro", "Size must use even numbers, 2 or larger.",
      px + 320 * s, py + 6 * s, PAL.red)
  end
  if Kit.button(x + w - 220 * s, py, 112 * s, 26 * s, "Create map", {
      kind = "good", enabled = valid,
      tooltip = "Dimensions must be even 16x16-cell values" }) then
    local created, err = LayeredMap.createMap(
      S, d.id, width, height, d.tileset)
    if created then
      if gen3 then require("Gen3MapProperties").apply(S.project.maps[created.id],d.mapType) end
      S.mapId, S.builderMapId = created.id, created.id
      S.builderLayer = 1
      MapBuilder.useStartingBrush(S, created)
      S.builderSelections = {}
      S._builderDoFit = true
      App.markDirty()
      S.mapNewDraft = nil
      S.builderPane = "layers"
      if S.mapEditMode == "events" then S.builderTool = "pencil" end
      S.mapViewMode, S.mapEditMode, S.mapBorderEditor = "editor", "map", false
      S.status = "Created layered map " .. created.id
      Kit.blur()
      return created.id
    else
      S.status = "Create map failed: " .. tostring(err)
    end
  end
  if Kit.button(x + w - 100 * s, py, 86 * s, 26 * s, "Cancel",
      { kind = "ghost", tooltip = "Close without creating a map" }) then S.mapNewDraft = nil; Kit.blur() end
  if gen3 then
    py=py+34*s
    Kit.text("micro","Map type",px,py+5*s,PAL.caption)
    require("Gen3MapProperties").picker(S,d,px+68*s,py,240*s,function(id) d.mapType=tonumber(id) end)
  end
end

function MapsWorkspace.activate(S,App)
  local mode=S.tab=='maps3d' and '3d' or '2d'
  if S._mapWorkspaceMode==mode then return end
  local previous=S._mapWorkspaceMode
  if previous then S[previous=='3d' and '_map3DTool' or '_map2DTool']=S.builderTool end
  if previous then
    S['_mapOptions_'..previous]={mapEditMode=S.mapEditMode,mapViewMode=S.mapViewMode,mapBorderEditor=S.mapBorderEditor}
  end
  local options=S['_mapOptions_'..mode]
  if options or previous or mode=='3d' then
    S.mapEditMode=options and options.mapEditMode or 'map'
    S.mapViewMode=options and options.mapViewMode or 'editor'
    S.mapBorderEditor=options and options.mapBorderEditor or false
  end
  if S._builderStroke and App.endEditBatch then App.endEditBatch() end
  S._builderStroke,S._builderDrag,S.builderRangeDraft=nil,nil,nil
  local tool=S[mode=='3d' and '_map3DTool' or '_map2DTool']
  if mode=='2d' and (tool=='visual_object' or tool=='visual_height') then tool=nil end
  S.builderTool=tool or (mode=='3d' and 'visual_object' or 'pencil')
  S._mapWorkspaceMode=mode
end

function MapsWorkspace.draw(S, x, y, w, h, App)
  MapsWorkspace.activate(S,App)
  S.mapWorkspace = true
  if S.mapSection == "warps" then
    S.mapSection = "basics"
    S.builderPane = "warps"
    S.builderTool = "warp"
  end
  S.builderPane = S.builderPane or "layers"
  local s = Kit.scale
  local moreH = S.mapMoreActions and 36 * s or 0
  local profileH=S.tab=='maps3d' and Generation.isGen3(S) and 36*s or 0
  local barH = 76 * s + moreH + profileH
  local selected = S.mapId or S.builderMapId
  local isLayered = selected and S.project and S.project.layeredMaps
    and S.project.layeredMaps[selected] ~= nil

  Kit.card(x, y, w, barH, 10 * s)
  Kit.text("caption", S.tab=='maps3d' and "3D MAP BUILDER" or "MAP BUILDER", x + 12 * s, y + 10 * s, PAL.heading)
  local steps = {
    { label = "1  Choose a map", done = selected ~= nil },
    { label = "2  Make it editable", done = isLayered },
    { label = S.tab=='maps3d' and "3  Shape terrain and objects" or "3  Paint or add events", done = isLayered },
    { label = "4  Save your mod", done = isLayered and not S.dirty },
  }
  local stepX = x + 118 * s
  for _, step in ipairs(steps) do
    local sw = Kit.textWidth("micro", step.label) + 18 * s
    Kit.chip(stepX, y + 6 * s, sw, 25 * s, step.label, step.done,
      PAL.green, PAL.steel, step.label)
    stepX = stepX + sw + 5 * s
  end
  local actionY = y + 40 * s
  local world = S.mapViewMode == "world"
  local worldLabel = world and "Back to Editor" or "World View"
  if Kit.button(x + 12 * s, actionY, 110 * s, 28 * s,
      worldLabel, { kind = world and "accent" or "ghost",
        enabled = selected ~= nil,
        tooltip = world
          and "Return to the map editor"
          or "Zoomed overview of this map and its neighbors. The editor already draws connected routes around the map." }) then
    S.mapViewMode = world and "editor" or "world"
    if S.mapViewMode == "world" then
      S._worldFitKey = nil
    else
      S._worldViewHit = false
    end
  end
  if Kit.button(x + 128 * s, actionY, 132 * s, 28 * s,
      isLayered and "Ready to edit" or "Edit this map", {
        kind = isLayered and "ghost" or "accent",
        enabled = selected ~= nil and not isLayered,
        tooltip = isLayered
          and "This map already has an editable project copy"
          or "Create an editable copy; viewing and World View never change maps",
      }) then
    isLayered = beginEditingMap(S, App, selected) or isLayered
  end
  if Kit.button(x + 266 * s, actionY, 126 * s, 28 * s,
      "Create new map", { kind = "good", enabled = S.project ~= nil,
        tooltip = "Start a new map with beginner-friendly defaults" }) then
    if S.mapNewDraft then S.mapNewDraft = nil else beginNewMap(S) end
  end
  if Kit.button(x + 398 * s, actionY, 104 * s, 28 * s,
      S.mapMoreActions and "Less actions" or "More actions", {
        kind = "ghost", tooltip = "Show or hide advanced map actions" }) then
    S.mapMoreActions = not S.mapMoreActions
  end
  if Generation.isGen3(S) and Kit.button(x+508*s,actionY,100*s,28*s,
      S.mapBorderEditor and "Back to map" or "Border",{kind="ghost",enabled=S.project~=nil}) then
    S.mapBorderEditor=not S.mapBorderEditor;S.g3MapId=selected;S.g3MapMode="border";S.g3Tool="Paint"
  end
  -- A FireRed map's layout under a new name, without its events or story
  -- (used by GAME PATCHES > Clean Project, handy in any Gen 3 mod).
  if Generation.isGen3(S) and Kit.button(x+614*s,actionY,150*s,28*s,"Import template map",{kind="ghost",
      enabled=S.project~=nil,tooltip="Copy a game map's layout into a new map: tiles, collision, heights and border -- no events, scripts or warps"}) then
    local Clean=require("Gen3Clean")
    local ids,labels=Clean.templateMaps(S)
    require("ChoicePicker").open(S,{ids=ids,labels=labels,title="IMPORT TEMPLATE MAP",onPick=function(id)
      local newId,err=Clean.importTemplate(S,id)
      if newId then
        S.mapId,S.builderMapId=newId,newId
        S.builderLayer=1
        S.builderSourceId=LayeredMap.runtimeSourceId(S.project.layeredMaps[newId].baseTileset)
        S.builderSelections={};S._builderDoFit=true;S.builderPane="layers"
        App.markDirty()
        S.status="Imported "..id.." as "..newId.." (layout only -- no events, scripts or warps)"
      else
        S.status="Import failed: "..tostring(err)
      end
    end})
  end
  local actionRight = x + w - 12 * s
  -- The map on a screen of its own, following this editor (MapPopout).
  do
    local Preview = require("MapPopout")
    local open = Preview.active(S)
    if (open or Preview.available(S)) and Kit.button(actionRight - 176 * s, y + 6 * s, 176 * s, 25 * s,
        open and "Close preview" or "Preview in fullscreen", { kind = open and "accent" or "ghost",
          tooltip = open and "Close the fullscreen map preview"
            or "Show this map fullscreen in a window of its own (on your second screen if you have one). It follows what you do here; drag to pan it, wheel to zoom, Esc closes it." }) then
      if open then Preview.close(S)
      else
        local ok, why = Preview.open(S, App)
        if not ok then S.status = tostring(why) end
      end
    end
  end
  if Kit.button(actionRight - 104 * s, actionY, 104 * s, 28 * s,
      S.dirty and "Save changes" or "Saved", {
        kind = S.dirty and "primary" or "ghost",
        enabled = S.dirty == true,
        tooltip = "Save this mod and all map changes" }) then
    App.save()
  end
  if S.mapMoreActions and Kit.button(x + 12 * s, y + 76 * s, 112 * s, 26 * s,
      "Clear Events", { kind = "ghost", enabled = isLayered,
        tooltip = "Remove objects, signs, transfers, and layered warp endpoints" }) then
    Maps.clearEvents(S, App)
  end
  local owned = selected and S.project and S.project.maps
    and S.project.maps[selected] ~= nil
  local rec = owned and S.project.maps[selected]
  local canReset = owned and rec and rec._isNew ~= true
    and (not S._vanillaMapIds or S._vanillaMapIds[selected] == true)
  if S.mapMoreActions and Kit.button(x + 130 * s, y + 76 * s, 118 * s, 26 * s,
      "Reset original", { kind = "ghost", enabled = canReset,
        tooltip = "Restore this game map's blocks, tileset, and events from the ROM" }) then
    Maps.resetToOriginal(S, App)
  end
  if S.mapMoreActions and Kit.button(x + 254 * s, y + 76 * s, 104 * s, 26 * s,
      "Delete map", { kind = "danger", enabled = owned,
        tooltip = "Delete this project-owned map (vanilla maps revert to source)" }) then
    Maps.deleteMap(S, App)
  end
  if S.mapMoreActions and Kit.button(x + 364 * s, y + 76 * s, 96 * s, 26 * s,
      "Export TMX", { kind = "good", enabled = selected ~= nil,
        tooltip = "Write this map as a Tiled .tmx (one tile = one block)" }) then
    Maps.exportTmx(S, App)
  end
  if S.mapMoreActions and Kit.button(x + 466 * s, y + 76 * s, 96 * s, 26 * s,
      "Import TMX", { kind = "accent", enabled = S.project ~= nil,
        tooltip = "Import engine TMX, or convert Pokemonium TMX to blocks" }) then
    App.pickFile("Tiled TMX", "Tiled map (*.tmx)|*.tmx|All (*.*)|*.*",
      function(path)
        Maps.importTmx(S, path, App)
      end)
  end
  if S.mapMoreActions and Kit.button(x + 568 * s, y + 76 * s, 118 * s, 26 * s,
      "TMX folder", { kind = "accent", enabled = S.project ~= nil,
        tooltip = "Convert a Pokemonium maps folder to engine blocks" }) then
    local picked = require("ModIO").chooseFolder("Pokemonium / Tiled maps folder", S.path)
    if picked then Maps.importTmx(S, picked, App) end
  end

  if profileH>0 then
    local py=y+76*s+moreH
    local profiles=require('NativeMapProfiles3D')
    if Kit.button(x+12*s,py,148*s,26*s,'Build all maps in 3D',{
        enabled=S.project~=nil and not S.nativeProfileJob,
        tooltip='Build native-art profiles for every loaded map, including interiors, caves and underwater. Keeps manual models, terrain, collision, events and entrances.'}) then profiles.start(S,App) end
    if Kit.button(x+166*s,py,136*s,26*s,'Build this map',{
        enabled=selected~=nil and not S.nativeProfileJob,
        tooltip='Generate or refresh this map using native textures and reusable shape profiles.'}) then
      local ok,err=pcall(profiles.build,S,selected,{})
      if ok then App.markDirty();S.status='Built native 3D profiles for '..selected else S.status='3D profile failed: '..tostring(err) end
    end
    if S.nativeProfileJob then
      if Kit.button(x+308*s,py,60*s,26*s,'Stop',{}) then S.nativeProfileJob.cancelled=true;profiles.finish(S) end
      local job=S.nativeProfileJob
      if job then Kit.text('micro',string.format('%d / %d maps',job.index-1,#job.ids),x+376*s,py+6*s,PAL.muted) end
    elseif S.nativeProfileReport then
      local r=S.nativeProfileReport
      Kit.text('micro',string.format('%d/%d maps; %d errors',r.built,r.total,#r.errors),x+310*s,py+6*s,PAL.muted)
    end
  end

  local formH = S.mapNewDraft and (Generation.isGen3(S) and 188 or 154) * s or 0
  if S.mapNewDraft then
    local created = drawNewMapForm(S, x, y + barH + 6 * s, w, App)
    if created then selected, isLayered, formH = created, true, 0 end
  end
  local bodyY = y + barH + 8 * s + formH
  local bodyH = h - barH - 8 * s - formH
  if (S.mapViewMode == "world" or S.mapBorderEditor)
      and S._builderDrag and S._builderDrag.tool == "select" then
    S._builderDrag, S.builderRangeDraft = nil, nil
  end
  if S.nativeProfileJob then
    Kit.card(x,bodyY,w,bodyH,10*s)
    Kit.text('caption','Building native 3D profiles...',x+16*s,bodyY+20*s,PAL.heading)
    Kit.text('small','Use Stop to keep the maps completed so far.',x+16*s,bodyY+52*s,PAL.muted)
    return
  end
  if selected then
    S.mapId = selected
    S.builderMapId = selected
  end
  if Generation.isGen3(S) and S.mapBorderEditor then
    require("Gen3Maps").draw(S,x,bodyY,w,bodyH,App)
    return
  end
  S.mapPreviewOnly = not isLayered
  MapBuilder.draw(S, x, bodyY, w, bodyH, App)
  S.mapPreviewOnly = nil
end

function MapsWorkspace.keypressed(S, key, App)
  if key == "escape" and S.mapNewDraft then
    S.mapNewDraft = nil
    Kit.blur()
    S.status = "New map cancelled"
    return true
  end
  if S.mapNewDraft or S.mapBorderEditor or S.mapViewMode == "world" then return false end
  local id = S.mapId or S.builderMapId
  local layered = id and S.project and S.project.layeredMaps
    and S.project.layeredMaps[id]
  if layered then
    return MapBuilder.keypressed and MapBuilder.keypressed(S, key, App)
  end
  -- Preview mode is deliberately navigation-only. Classic editor shortcuts can
  -- call ensureOwned and silently copy a vanilla map into the project.
  return false
end

function MapsWorkspace.update(S, dt)
  if Maps.update then Maps.update(S, dt) end
  if MapBuilder.update then MapBuilder.update(S, dt) end
end

function MapsWorkspace.wheelmoved(S, dy, dx)
  -- Border editor (Gen 3): its own view reads the wheel (Gen3Maps).
  if S and S.mapBorderEditor and Generation.isGen3(S) then return false end
  if MapBuilder.wheelmoved and MapBuilder.wheelmoved(S, dy, dx) then return true end
  return Maps.wheelmoved and Maps.wheelmoved(S, dy, dx) or false
end

return MapsWorkspace
