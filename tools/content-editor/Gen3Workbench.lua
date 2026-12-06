local M={}
function M.prepare(S)
  require("Gen3ContentAdapter").prepare(S)
  S.project.gen3Workbench=true
  local T=require("src.core.game3.battle.types")
  if not S.data._g3TypeChart then
    local chart={types={},matchups={}}
    for name,index in pairs(T.ID) do
      chart.types[name]={id=name,name=name,index=index,category=T.isPhysical(index) and "physical" or "special"}
      for defender,di in pairs(T.ID) do
        chart.matchups[#chart.matchups+1]={attacker=name,defender=defender,multiplier=T.effectiveness(index,di)*10}
      end
    end
    S.data._g3TypeChart=chart
  end
  S.data.type_chart=S.data._g3TypeChart
end
function M.decorationCatalog(S)
  if S.data._g3DecorCatalog then return S.data._g3DecorCatalog end
  local C=require("src.core.game3.constants").of(require("Generation").id(S))
  local rev=C.decorations.byId.DECOR_ or {}
  local byId,ids={},{}
  for id,name in pairs(rev) do
    if name~="DECOR_NONE" then byId[id]=name;ids[#ids+1]=name end
  end
  table.sort(ids,function(a,b) return (C.decorations.byName[a] or 0)<(C.decorations.byName[b] or 0) end)
  local labels={};for _,name in ipairs(ids) do labels[name]=name:gsub("^DECOR_",""):gsub("_"," ") end
  S.data._g3DecorCatalog={byId=byId,ids=ids,labels=labels}
  return S.data._g3DecorCatalog
end
local function decorMart(rec)
  return rec.kind=="decorations" or rec.martType=="DECOR" or rec.martType=="DECOR2"
end
function M.shops(S)
  M.prepare(S)
  local pack=require("Gen3Resources").readTable(S.data,"data/generated/gba/scripts/marts.lua")
  local items={};for id,item in pairs(S.data.items or {}) do items[item.index]=id end
  local rse=require("Generation").isRse(S)
  if not S.data._g3ShopLocations then
    local usage={};local maps=require("Gen3Labels").scriptMaps(S)
    for script,rows in pairs(require("Gen3").catalog(S.data,"map_scripts")) do
      for _,row in ipairs(rows) do
        if row.op=="pokemart" or (rse and (row.op=="pokemartdecoration" or row.op=="pokemartdecoration2")) then
          local key=row.items or row.ptr or row[1];usage[key]=usage[key] or {}
          for map in pairs(maps[script] or {}) do usage[key][require("Gen3Labels").map(map)]=true end
        end
      end
    end
    S.data._g3ShopLocations=usage
  end
  local keys,rows={},{}
  for _,rec in pairs(pack.marts or {}) do
    local decor=decorMart(rec)
    local key=rec.key or tostring(rec.ptr)
    if not (decor and not rse) and not rows[key] then
      local stock={}
      if decor then
        local cat=M.decorationCatalog(S)
        for i,id in ipairs(rec.items or {}) do stock[i]=cat.byId[id] or tostring(id) end
      else
        for i,id in ipairs(rec.items or {}) do stock[i]=items[id] or tostring(id) end
      end
      local edit=(S.project.marts or {})[key]
      if type(edit)=="table" and edit.items then edit=edit.items end
      local locations=require("RegList").sortedKeys(S.data._g3ShopLocations[key] or {})
      local label=#locations>0 and table.concat(locations," / ") or key
      if decor then label="Decorations · "..label end
      rows[key]={key=key,label=label,textId=key,mart=edit or stock,base=stock,ptr=rec.ptr,owned=edit~=nil,kind=decor and "decorations" or "list",martType=rec.martType}
      keys[#keys+1]=key
    end
  end
  table.sort(keys);return keys,rows
end
function M.used(p)
  return p.gen3Workbench and (next(p.boot or {}) or next(p.marts or {}) or next(p.types or {}) or next(p.type_matchups or {}))
end
-- A start / heal map typed as a name ("NEW_BARK_TOWN") instead of the map's
-- id ("EM_JOHTO_NEW_BARK_TOWN"): the game would start the player on a map
-- that doesn't exist (nothing drawn, only footsteps). The project's own map
-- whose label or id ending matches, when there is exactly one, is meant.
function M.mapId(p,name)
  if type(name)~="string" or name=="" then return name end
  local known=function(id)
    return (p.maps or {})[id]~=nil or (p.layeredMaps or {})[id]~=nil or (((p.gen3 or {}).maps) or {})[id]~=nil
  end
  if known(name) then return name end
  local hit,count={},0
  for _,bag in ipairs({p.layeredMaps or {},p.maps or {}}) do
    for id,rec in pairs(bag) do
      if not hit[id] and type(id)=="string" and (id:sub(-#name-1)=="_"..name or (type(rec)=="table" and rec.label==name)) then
        hit[id]=true;count=count+1
      end
    end
  end
  if count==1 then return next(hit) end
  return name
end
local function bootFor(p)
  local b={}
  for k,v in pairs(p.boot or {}) do b[k]=v end
  b.startMap=M.mapId(p,b.startMap)
  if type(b.lastHeal)=="table" then
    local h={};for k,v in pairs(b.lastHeal) do h[k]=v end
    h.map=M.mapId(p,h.map);b.lastHeal=h
  end
  return b
end
M.bootFor=bootFor
function M.emit(p,encode,out)
  if not M.used(p) then return end
  local T=require("src.core.game3.battle.types")
  local typeIds=require("Gen3Types").ids(p)
  for id,rec in pairs(p.types or {}) do
    assert(rec.category=="physical" or rec.category=="special","Invalid type category")
  end
  for key,mult in pairs(p.type_matchups or {}) do
    local a,d=key:match("^([^>]+)>([^>]+)$")
    assert(typeIds[a] and typeIds[d] and (mult==0 or mult==5 or mult==10 or mult==20),"Invalid type matchup")
  end
  out[#out+1]="  local workbench="..encode({boot=bootFor(p),shops=p.marts or {},types=p.types or {},matchups=p.type_matchups or {},typeIds=typeIds})
  out[#out+1]="  local DecorMart=(function()\n"..assert(love.filesystem.read("tools/content-editor/Gen3DecorMart.lua")).."\nend)()"
  out[#out+1]=M.source
end
M.source=[=[
  local Runtime=require("src.mods.Runtime")
  mod.hooks:wrap("save.new_game",function(proceed,session)
    session=proceed(session)
    local b=workbench.boot
    for from,to in pairs({startMap="map",startX="x",startY="y",startFacing="facing",startMoney="money",playerName="name",rivalName="rivalName"}) do
      if b[from]~=nil then session[to]=b[from] end
    end
    for from,to in pairs({map="healMap",x="healX",y="healY"}) do
      if b.lastHeal and b.lastHeal[from]~=nil then session[to]=b.lastHeal[from] end
    end
    local function itemId(id)
      local rec=mod.content.items:get(id)
      return assert((rec and rec.index) or tonumber(id),"Unknown starting item "..id)
    end
    if b.startItems then
      local Bag=require("src.core.game3.bag");session.bag=Bag.new()
      for _,row in ipairs(b.startItems) do Bag.add(session.bag,itemId(row.id),row.count or 1) end
    end
    if b.startPcItems then
      session.storage.items={}
      for i,row in ipairs(b.startPcItems) do session.storage.items[i]={id=itemId(row.id),qty=row.count or 1} end
    end
    return session
  end)
  local Marts=require("src.core.game3.marts")
  local Types=require("src.core.game3.battle.types")
  local typeNames={};for name,index in pairs(workbench.typeIds or Types.ID) do typeNames[index]=name end
  local typeIds=workbench.typeIds or Types.ID
  local Chrome=require("src.ui.game3.summary_chrome")
  if not Chrome._editorCustomTypes then
    Chrome._editorCustomTypes=true;local base=Chrome.drawTypeBadge
    Chrome.drawTypeBadge=function(...) return Runtime.call("editor.gen3.types.badge",base,...) end
  end
  -- (FireRed / LeafGreen's Pokedex draws its own badges: the same for those)
  local okDex,DexChrome=pcall(require,"src.ui.game3.pokedex_chrome")
  if okDex and type(DexChrome)=="table" and type(DexChrome.drawTypeBadge)=="function" and not DexChrome._editorCustomTypes then
    DexChrome._editorCustomTypes=true;local base=DexChrome.drawTypeBadge
    DexChrome.drawTypeBadge=function(...) return Runtime.call("editor.gen3.types.badge",base,...) end
  end
  -- Ruby / Sapphire / Emerald draw type icons off sheets where the frames after
  -- the 18 types are something else (the contest categories on the summary
  -- screen: a mod's 19th type came out as COOL). Those screens' icon code can't
  -- be reached from a mod, so the mod's own types are drawn over the icons once
  -- the screen has drawn them.
  local function ownType(id)
    local index=tonumber(id) or typeIds[id]
    local rec=index and workbench.types[typeNames[index]]
    if rec and (rec.image or index>=18) then return rec,index end
  end
  -- (h: the game's icon height there; shade: 0..1 of the screen's fade to black)
  local function ownIcon(id,x,y,h,shade)
    local rec,index=ownType(id)
    if not rec then return false end
    love.graphics.push("all");love.graphics.setColor(1,1,1,1)
    local drawn=false
    if rec.image then
      local ok,image=pcall(mod.assets.image,mod.assets,rec.image)
      if ok and image then
        image:setFilter("nearest","nearest")
        love.graphics.draw(image,x,y,0,32/image:getWidth(),h/image:getHeight());drawn=true
      end
    end
    if not drawn then
      local Font=require("src.ui.game3.frlg_font");local label=(rec.name or typeNames[index]):upper()
      local width=Font.measure(label,{small=true});local scale=math.min(.75,28/math.max(1,width))
      love.graphics.setColor(.64,.35,.65,1);love.graphics.rectangle("fill",x,y,32,h,2,2)
      love.graphics.push();love.graphics.translate(x+(32-width*scale)/2,y+(h-10)/2);love.graphics.scale(scale,scale)
      Font.draw(label,0,0,{small=true,colors=Font.COLOR.WHITE});love.graphics.pop()
    end
    if shade and shade>0 then love.graphics.setColor(0,0,0,math.min(1,shade));love.graphics.rectangle("fill",x,y,32,h) end
    love.graphics.pop()
    return true
  end
  local function moveType(e)
    local Pokemon=require("src.core.game3.pokemon")
    local id=type(e)=="table" and (e.id or e.move or e.moveId) or e
    if type(id)=="string" and not tonumber(id) and Pokemon.battleMoveId then id=Pokemon.battleMoveId(id) end
    id=tonumber(id)
    local def=id and id>0 and Pokemon.battleMove(id)
    return type(def)=="table" and def.type or nil
  end
  -- Emerald's summary screen (icons 32 x 14 in a 32 x 16 frame): the Pokemon's
  -- types on the INFO page, each move's on the BATTLE MOVES page.
  local okRs,RseSummary=pcall(require,"src.ui.game3.rse.summary_menu")
  if okRs and type(RseSummary)=="table" and type(RseSummary.draw)=="function" and not RseSummary._editorCustomTypes then
    RseSummary._editorCustomTypes=true;local rseDraw=RseSummary.draw
    local function ownTypes(Sm)
      Sm=Sm or require("src.ui.game3.summary_menu")
      if not Sm.open then return end
      local mon=Sm._party and Sm._party[Sm._cursor]
      if not mon then return end
      local page,egg=RseSummary.page(Sm)
      if page==RseSummary.PAGE.INFO and not egg then
        local Pokemon=require("src.core.game3.pokemon")
        local types=Pokemon.types(Pokemon.speciesOf(mon)) or {}
        local t1,t2=types[1] or types.type1,types[2] or types.type2
        if t1 then ownIcon(t1,120,49,14) end
        if t2 and t2~=t1 then ownIcon(t2,160,49,14) end
      elseif page==RseSummary.PAGE.BATTLE_MOVES then
        for i=1,4 do
          local t=mon.moves and mon.moves[i] and moveType(mon.moves[i])
          if t then ownIcon(t,85,33+(i-1)*16,14) end
        end
        if Sm._mode=="select_move" and Sm._moveToLearn then
          local t=moveType(Sm._moveToLearn)
          if t then ownIcon(t,85,33+4*16,14) end
        end
      end
    end
    RseSummary.draw=function(Sm,...)
      local res={rseDraw(Sm,...)}
      pcall(ownTypes,Sm)
      return unpack(res)
    end
  end
  -- Ruby / Sapphire have a summary screen of their own (the same sheet; the
  -- screen fades itself, so the icons take the fade too).
  local okRuby,RubySummary=pcall(require,"src.ui.game3.rs.summary_menu")
  if okRuby and type(RubySummary)=="table" and type(RubySummary.draw)=="function" and not RubySummary._editorCustomTypes then
    RubySummary._editorCustomTypes=true;local rubyDraw=RubySummary.draw
    local function ownTypes()
      local S=RubySummary
      if not (S.open and S._bodyReady) then return end
      local mon=S._loaded or (S._party and S._party[S._cursor])
      if not mon then return end
      local Pokemon=require("src.core.game3.pokemon")
      local shade=0
      if S._hardwareY then shade=S._hardwareY/16
      elseif S._pal then
        local okK,Kit=pcall(require,"src.ui.game3.rse.scene_kit")
        local okY,y=pcall(function() return Kit.fadeY(S._pal) end)
        if okK and okY and tonumber(y) then shade=y/16 end
      end
      if S._page==0 then
        if Pokemon.isEgg(mon) then return end
        local types=Pokemon.types(Pokemon.speciesOf(mon)) or {}
        if types[1] then ownIcon(types[1],120,49,14,shade) end
        if types[2] and types[1]~=types[2] then ownIcon(types[2],160,49,14,shade) end
      elseif S._page==2 then
        for i=0,(S._state~="normal") and 4 or 3 do
          local id=i==4 and S._moveToLearn or Pokemon.moveIdAt(mon,i+1) or 0
          local t=moveType(id)
          if t then ownIcon(t,87,33+i*16,14,shade) end
        end
      end
    end
    RubySummary.draw=function(...)
      local res={rubyDraw(...)}
      pcall(ownTypes)
      return unpack(res)
    end
  end
  -- Emerald's bag, a TM's or HM's info: the move's type is icon "type + 1" of a
  -- sheet where the icons after the 18 types are the TYPE / POWER / ACCURACY /
  -- PP labels (a mod's 19th type came out as the word TYPE).
  local okBag,BagChrome=pcall(require,"src.ui.game3.rse.bag_chrome")
  if okBag and type(BagChrome)=="table" and type(BagChrome.drawMenuInfoIcon)=="function" and not BagChrome._editorCustomTypes then
    BagChrome._editorCustomTypes=true;local bagIcon=BagChrome.drawMenuInfoIcon
    BagChrome.drawMenuInfoIcon=function(iconId,x,y,...)
      -- (the type's place on that page: the labels are drawn at x 8)
      if x==56 and y==104 and tonumber(iconId) and ownType(iconId-1) then
        -- (32 x 12, the size of the game's own icons on this page)
        local ok,did=pcall(ownIcon,iconId-1,x,y,12)
        if ok and did then return true end
      end
      return bagIcon(iconId,x,y,...)
    end
  end
  -- Ruby / Sapphire's move relearner reads type names straight from the
  -- game's own list and stops on a type that isn't in it.
  local okKit,SceneKit=pcall(require,"src.ui.game3.rse.scene_kit")
  if okKit and type(SceneKit)=="table" and type(SceneKit.loadLua)=="function" and not SceneKit._editorCustomTypes then
    SceneKit._editorCustomTypes=true;local loadLua=SceneKit.loadLua
    SceneKit.loadLua=function(path,...)
      local pack,why=loadLua(path,...)
      if path=="data/generated/gba/pokemon/type_names.lua" and type(pack)=="table" then
        local names=setmetatable({},{__index=pack})
        for index,name in pairs(typeNames) do
          local rec=workbench.types[name]
          if rec and (rec.name or pack[index]==nil) then names[index]=tostring(rec.name or name):upper() end
        end
        return names
      end
      return pack,why
    end
  end
  mod.hooks:wrap("editor.gen3.types.badge",function(proceed,id,x,y)
    local index=tonumber(id) or typeIds[id]
    local rec=index and workbench.types[typeNames[index]]
    if not rec then return proceed(id,x,y) end
    if rec.image then
      local ok,image=pcall(mod.assets.image,mod.assets,rec.image)
      if ok and image then
        love.graphics.push("all");love.graphics.setColor(1,1,1,1)
        image:setFilter("nearest","nearest")
        love.graphics.draw(image,x,y,0,32/image:getWidth(),12/image:getHeight())
        love.graphics.pop();return
      end
    end
    if index<18 then return proceed(id,x,y) end
    local Font=require("src.ui.game3.frlg_font");local label=(rec.name or typeNames[index]):upper()
    local width=Font.measure(label,{small=true});local scale=math.min(.75,28/math.max(1,width))
    love.graphics.push("all");love.graphics.setColor(.64,.35,.65,1);love.graphics.rectangle("fill",x,y,32,12,2,2)
    love.graphics.translate(x+(32-width*scale)/2,y+1);love.graphics.scale(scale,scale)
    Font.draw(label,0,0,{small=true,colors=Font.COLOR.WHITE});love.graphics.pop()
  end)
  if not Marts._editorWorkbench then
    Marts._editorWorkbench=true
    local base=Marts.itemsFor
    Marts.itemsFor=function(...) return Runtime.call("editor.gen3.mart",base,...) end
  end
  mod.hooks:wrap("editor.gen3.mart",function(proceed,key)
    local items,rec=proceed(key)
    local stock=workbench.shops[tostring(key)] or (rec and workbench.shops[rec.key])
    if not stock then return items,rec end
    local output,nextRec=DecorMart.apply(stock,rec,function(id)
      local item=mod.content.items:get(id)
      return item and item.index
    end,function(id)
      local names=require("src.core.game3.constants").active():raw("decorations").byName
      return names and names[id]
    end)
    return output,nextRec or rec
  end)
  if not Types._editorWorkbench then
    Types._editorWorkbench=true
    for _,method in ipairs({"name","isPhysical","typeCalc","effectiveness"}) do
      local base=Types[method]
      Types[method]=function(...) return Runtime.call("editor.gen3.types."..method,base,...) end
    end
  end
  for _,method in ipairs({"name","isPhysical"}) do
    mod.hooks:wrap("editor.gen3.types."..method,function(proceed,id)
      local rec=workbench.types[typeNames[tonumber(id)]]
      if rec then
        if method=="name" then return rec.name end
        return rec.category=="physical"
      end
      return proceed(id)
    end)
  end
  mod.hooks:wrap("editor.gen3.types.typeCalc",function(proceed,...)
    if not next(workbench.matchups) then return proceed(...) end
    local original=Types.TABLE
    local chart,seen={},{}
    local function append(a,d,m) chart[#chart+1]=a;chart[#chart+1]=d;chart[#chart+1]=m end
    -- Keep the Foresight sentinel and immunity rows in their original order.
    local tail={};local after=false
    for i=1,#original,3 do
      local a,d,m=original[i],original[i+1],original[i+2]
      if a==-1 then after=true end
      if after then tail[#tail+1]={a,d,m}
      else
        local key=typeNames[a]..">"..typeNames[d]
        append(a,d,workbench.matchups[key] or m);seen[key]=true
      end
    end
    local tailKeys={}
    for _,row in ipairs(tail) do
      if row[1]~=-1 then tailKeys[typeNames[row[1]]..">"..typeNames[row[2]]]=true end
    end
    for key,m in pairs(workbench.matchups) do
      if not seen[key] and not tailKeys[key] then
        local a,d=key:match("^([^>]+)>([^>]+)$");append(typeIds[a],typeIds[d],m)
      end
    end
    for _,row in ipairs(tail) do
      local key=row[1]~=-1 and (typeNames[row[1]]..">"..typeNames[row[2]])
      append(row[1],row[2],(key and workbench.matchups[key]) or row[3])
    end
    Types.TABLE=chart
    local result={pcall(proceed,...)}
    Types.TABLE=original
    if not result[1] then error(result[2]) end
    return result[2],result[3],result[4]
  end)
  mod.hooks:wrap("editor.gen3.types.effectiveness",function(proceed,a,d1,d2)
    if not next(workbench.matchups) then return proceed(a,d1,d2) end
    local _,_,product=Types.typeCalc(a,d1,d2)
    return product
  end)
]=]
return M
