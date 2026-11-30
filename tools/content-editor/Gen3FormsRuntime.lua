local M={}
function M.savedMegaSource(f,species)
  for _,row in ipairs(f.forms) do
    local c=row.mechanic
    if row.index==species and c and c.kind=="mega" then
      local source=f.forms[c.from or 1]
      if source and source.index~=species then return source.index end
    end
  end
end
function M.choose(f,personality,mon,gender)
  local p=tonumber(personality) or 0
  if f.mode=="unown" then
    local bit=require("bit")
    local letter=bit.bor(bit.rshift(bit.band(p,0x03000000),18),bit.rshift(bit.band(p,0x00030000),12),bit.rshift(bit.band(p,0x00000300),6),bit.band(p,3))%28
    return letter%#f.forms+1
  elseif f.mode=="personality" then return p%#f.forms+1
  elseif f.mode=="held_item" then
    local held=mon and (mon.item or mon.heldItem)
    for i,row in ipairs(f.forms) do
      if i>1 and row.itemIndex and (tonumber(held)==row.itemIndex or held==row.item) then return i end
    end
    return 1
  elseif f.mode=="gender" then
    for i,row in ipairs(f.forms) do if i>1 and row.gender==gender then return i end end
    return 1
  end
  return math.max(1,math.min(#f.forms,f.default or 1))
end
function M.install(mod,configs,species,artwork)
  local Runtime=require("src.mods.Runtime");local P=require("src.core.game3.pokemon")
  local families,parents,records,pictures={},{},{},{}
  -- Standalone custom species need the same reload, identity, encounter and
  -- artwork support as alternate forms, without assigning them a form family.
  for _,id in ipairs(species or {}) do
    local rec=assert(mod.content.pokemon:get(id),"Missing species "..id)
    records[rec.index]=rec
  end
  for _,f in ipairs(configs) do
    local parent=assert(mod.content.pokemon:get(f.parent),"Missing form parent "..f.parent);f.index=parent.index;parents[parent.index]=f
    for _,row in ipairs(f.forms) do
      local rec=assert(mod.content.pokemon:get(row.species),"Missing form "..row.species)
      row.index=rec.index;families[rec.index]=f;records[rec.index]=rec
      if f.mode=="held_item" and row.item then
        local item=assert(mod.content.items:get(row.item),"Missing form item "..row.item);row.itemIndex=item.index
      end
    end
  end
  local function bridge(object,name,key)
    if object[key] then return end;object[key]=true;local original=object[name]
    object[name]=function(...) return Runtime.call(key,original,...) end
  end
  -- FireRed installs its ROM tables again when starting a game. Reapply the
  -- merged registry then, rather than leaving custom form IDs without data.
  local registry,encounterRegistry
  local E=require("src.core.game3.encounters")
  local function restoreEncounters()
    if not encounterRegistry then return end
    for id in pairs(encounterRegistry.ops) do
      local source=encounterRegistry:get(id)
      if source then
        for key,target in pairs(E._tables) do
          if key==id or (source.mapGroup~=nil and source.mapNum~=nil and target.mapGroup==source.mapGroup and target.mapNum==source.mapNum) then
            for _,kind in ipairs({"land","grass","water","rocks","fishing"}) do
              local from,to=source[kind],target[kind]
              if from and to then
                from=from.slots or from.mons or from;to=to.slots or to.mons or to
                for i,slot in ipairs(from) do
                  local rec=mod.content.pokemon:get(slot.species or slot[1])
                  if rec and records[rec.index] and to[i] then
                    if to[i].species~=nil then to[i].species=rec.index else to[i][1]=rec.index end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  local function restore()
    if registry and P._names then
      -- Rebuild the schema's cached name index on each write. Older runtimes
      -- cache a string instead of a numeric ID when adding a new species.
      local names={};for index,name in pairs(P._names) do names[index]=name end
      P._names=names
      registry.spec.write(P,registry)
    end
    pictures={}
  end
  mod.events:on("mods.loaded",function(ev)
    registry=ev.loader.content.pokemon
    encounterRegistry=ev.loader.content.encounters
    restore()
    restoreEncounters()
  end)
  bridge(E,"ensureLoaded","editor.gen3.forms.encounters")
  mod.hooks:wrap("editor.gen3.forms.encounters",function(proceed,...)
    local result=proceed(...);restoreEncounters();return result
  end)
  -- A caught form: the Pokedex marks its family's Pokemon as well (the list
  -- goes by the parent), and the new-entry page shows the form that was caught.
  local Dex=require("src.core.game3.dex")
  if not Dex._editorFormsRegister then
    Dex._editorFormsRegister=true
    local encounter,capture=Dex.registerEncounter,Dex.registerCapture
    local function parentOf(species)
      local sp=tonumber(species);local f=sp and families[sp]
      if f and f.index and f.index~=sp then return f.index,sp end
    end
    Dex.registerEncounter=function(dex,species,session,...)
      local parent,sp=parentOf(species)
      if not (dex and parent) then return encounter(dex,species,session,...) end
      encounter(dex,parent,session,...)
      if not Dex.isSeen(dex,parent) then return true end
      local was=Dex.isSeen(dex,sp);Dex.setSeen(dex,sp);return was
    end
    Dex.registerCapture=function(dex,species,session,personality,...)
      local parent,sp=parentOf(species)
      if not (dex and parent) then return capture(dex,species,session,personality,...) end
      capture(dex,parent,session,personality,...)
      if not Dex.isCaught(dex,parent) then return true end
      local was=Dex.isCaught(dex,sp);Dex.setCaught(dex,sp);return was
    end
  end
  local function caughtPage()
    local okR,RseDex=pcall(require,"src.ui.game3.rse.pokedex")
    if not okR or type(RseDex)~="table" or RseDex._editorFormsCaught or type(RseDex.showCaughtMon)~="function" then return end
    RseDex._editorFormsCaught=true
    local caught
    local show,speciesOf=RseDex.showCaughtMon,RseDex.speciesOf
    RseDex.showCaughtMon=function(species,opts)
      local sp=tonumber(species);local f=sp and families[sp]
      caught=(f and f.index~=sp) and {species=sp,nat=P.national(sp)} or nil
      return show(species,opts)
    end
    RseDex.speciesOf=function(nat)
      local s=RseDex.Host and RseDex.Host._s
      if caught and s and s.caught and tonumber(nat)==caught.nat then return caught.species end
      return speciesOf(nat)
    end
  end
  mod.events:on("game.ready",function()
    local family
    local okPr,Profile=pcall(require,"src.core.game3.profile")
    if okPr and type(Profile)=="table" and type(Profile.forSession)=="function" then
      local GR=package.loaded["src.core.game3.runtime"]
      local ok,pr=pcall(Profile.forSession,GR and GR.getSession and GR.getSession() or nil)
      family=ok and type(pr)=="table" and pr.family or nil
    end
    if family=="rse" or (family==nil and package.loaded["src.ui.game3.rse.pokedex"]) then caughtPage() end
  end)
  bridge(P,"keyName","editor.gen3.forms.key")
  mod.hooks:wrap("editor.gen3.forms.key",function(proceed,species)
    local rec=records[tonumber(species)];return rec and rec.id or proceed(species)
  end)
  bridge(P,"speciesFromName","editor.gen3.forms.lookup")
  mod.hooks:wrap("editor.gen3.forms.lookup",function(proceed,id)
    for index,rec in pairs(records) do if rec.id==id then return index end end
    return proceed(id)
  end)
  mod.hooks:wrap("editor.gen3.forms.reload",function(proceed,...) proceed(...);restore() end)
  P.onReload(function() Runtime.call("editor.gen3.forms.reload",function() end) end,"editor.gen3.forms")
  local function assign(mon)
    if type(mon)~="table" then return end
    local species=tonumber(mon.species or mon.speciesId);local f=families[species]
    -- Mega forms are battle appearances, not permanent party identities.
    -- Recover old saves and gifts that already contain the custom Mega species.
    local source=f and M.savedMegaSource(f,species)
    if source and not mon.isEgg and not mon.egg then
      mon.species=source;mon.speciesId=source;mon._editorFormAssigned=f.parent
      mon.ability=P.abilityId(source,mon.personality or 0);mon.abilityId=mon.ability
      return true
    end
    local dynamic=f and (f.mode=="held_item" or f.mode=="gender")
    if not f or f.fieldControlled or f.mode=="weather" or f.mode=="fusion" or f.mode=="rules" or mon._editorFusion or mon.isEgg or mon.egg then return end
    if not dynamic and (not parents[species] or mon._editorFormAssigned==f.parent) then return end
    local gender=f.mode=="gender" and (mon.gender or P.gender(f.index,mon.personality))
    local row=f.forms[M.choose(f,mon.personality,mon,gender)]
    if dynamic and row.index==species then return false end
    mon.species=row.index;mon.speciesId=row.index;mon._editorFormAssigned=f.parent
    mon.ability=P.abilityId(row.index,mon.personality or 0);mon.abilityId=mon.ability
    return row.index~=species
  end
  -- Imported shiny artwork for a species, or nil when it has none.
  local function shinyPicture(side,species)
    local rec=records[tonumber(species)]
    local customShiny=rec and artwork and artwork[rec.id] and artwork[rec.id][side]
    if not customShiny or customShiny=="" or customShiny:match("^gen3%-shiny/") then return end
    local key="shiny/"..customShiny
    if pictures[key]==nil then
      local ok,img=pcall(function()
        local i=love.graphics.newImage(love.filesystem.newFileData(assert(mod:read(customShiny)),"shiny.png"));i:setFilter("nearest","nearest");return i
      end)
      pictures[key]=ok and {image=img,w=img:getWidth(),h=img:getHeight()} or false
    end
    return pictures[key] or nil
  end
  for _,side in ipairs({"front","back"}) do
    local method=side.."Pic";local hook="editor.gen3.forms."..side
    bridge(P,method,hook)
    mod.hooks:wrap(hook,function(proceed,species,form,shiny,personality)
      local rec=records[tonumber(species)]
      local path=rec and rec[side=="front" and "spriteFront" or "spriteBack"]
      local custom=shiny and shinyPicture(side,species)
      if custom then return custom end
      if path and not path:match("^data/generated/") then
        if not pictures[path] then
          local img=love.graphics.newImage(path);img:setFilter("nearest","nearest")
          pictures[path]={image=img,w=img:getWidth(),h=img:getHeight()}
        end
        return pictures[path]
      end
      -- New Species starts with a native sprite path from its template.
      -- Resolve that source instead of looking for artwork at the new index.
      local source=path and tonumber(path:match("^data/generated/gba/pokemon/"..side.."/(%d+)%.rgba$"))
      if source and source~=tonumber(species) then return proceed(source,form,shiny,personality) end
      local entry=proceed(species,form,shiny,personality);local f=families[tonumber(species)]
      if not entry and f and tonumber(species)~=f.index then return proceed(f.index,0) end
      return entry
    end)
  end
  -- The game's own sprite override (Gen3Compat.applyMerged) wraps frontPic and
  -- backPic after mods load. For a species with an edited picture it returns
  -- that normal picture on every call, shiny or not, so the hook above never
  -- sees shiny requests. Keep a shiny check outside it.
  for _,side in ipairs({"front","back"}) do
    mod.hooks:wrap("editor.gen3.forms.shiny."..side,function(proceed,species,form,shiny,...)
      if shiny and (tonumber(form) or 0)==0 then
        local custom=shinyPicture(side,species)
        if custom then return custom end
      end
      return proceed(species,form,shiny,...)
    end)
  end
  local function keepShinyOutside()
    local Pk=require("src.core.game3.pokemon")
    -- Shared by every mod using this runtime: one outer layer is enough, as
    -- all of them dispatch to the same hook chain.
    Pk._editorShinyOuter=Pk._editorShinyOuter or setmetatable({},{__mode="k"})
    for _,side in ipairs({"front","back"}) do
      local method=side.."Pic";local current=Pk[method]
      if current and not Pk._editorShinyOuter[current] then
        local key="editor.gen3.forms.shiny."..side
        local outer=function(...) return Runtime.call(key,current,...) end
        Pk._editorShinyOuter[outer]=true;Pk[method]=outer
        if side=="front" then Pk.frontSprite=outer end
      end
    end
  end
  keepShinyOutside()
  -- Re-assert straight after the game re-wraps the pictures.
  local okCompat,Compat=pcall(require,"src.mods.Gen3Compat")
  if okCompat and type(Compat)=="table" and not Compat._editorShinyOuter then
    Compat._editorShinyOuter=keepShinyOutside
    for _,name in ipairs({"applyMerged","reseedSprites"}) do
      local original=Compat[name]
      if type(original)=="function" then
        local function after(...) pcall(Compat._editorShinyOuter);return ... end
        Compat[name]=function(...) return after(original(...)) end
      end
    end
  end
  mod.events:on("mods.loaded",keepShinyOutside)
  mod.events:on("game.ready",keepShinyOutside)
  P.onReload(keepShinyOutside,"editor.gen3.forms.shiny")
  local Party=require("src.core.game3.party")
  local Battle=require("src.core.game3.battle")
  bridge(Battle,"start","editor.gen3.forms.battleMoves")
  mod.hooks:wrap("editor.gen3.forms.battleMoves",function(proceed,opts)
    if not opts or not opts.foe then return proceed(opts) end
    local clone=require("src.mods.Merge").deepCopy
    local copy={};for k,v in pairs(opts) do copy[k]=v end
    copy.foe=clone(opts.foe)
    if opts.foeParty then copy.foeParty=clone(opts.foeParty) end
    local function prepare(foe)
      if type(foe)~="table" or (foe.moves and #foe.moves>0) then return end
      if foe.personality==nil then foe.personality=require("src.core.game3.rng").Random32() end
      assign(foe)
      local moves,pp,maxPp=P.movesAtLevel(foe.species or foe.id,foe.level or 5)
      if #moves>0 then foe.moves=moves;foe.pp=pp;foe.maxPp=maxPp end
    end
    prepare(copy.foe)
    for _,foe in ipairs(copy.foe.party or {}) do prepare(foe) end
    for _,foe in ipairs(copy.foeParty or {}) do prepare(foe) end
    return proceed(copy)
  end)
  bridge(P,"icon","editor.gen3.forms.icon")
  mod.hooks:wrap("editor.gen3.forms.icon",function(proceed,species)
    local entry=proceed(species);local f=families[tonumber(species)]
    if not entry and f and tonumber(species)~=f.index then
      if f.parent=="UNOWN" then
        for i,row in ipairs(f.forms) do
          if row.index==tonumber(species) and i<=28 then
            local letter=proceed(411+i);if letter then return letter end
          end
        end
      end
      return proceed(f.index)
    end
    return entry
  end)
  bridge(Party,"giveMon","editor.gen3.forms.gift")
  mod.hooks:wrap("editor.gen3.forms.gift",function(proceed,session,species,level,nickname,opts)
    local f=parents[tonumber(species)]
    if f and f.mode=="fixed" then species=f.forms[M.choose(f,0)].index end
    return proceed(session,species,level,nickname,opts)
  end)
  -- Forms share their parent's Pokedex entry: seeing or catching any form
  -- marks the parent species, and the parent's entry answers for each form.
  local Dex=require("src.core.game3.dex")
  for _,name in ipairs({"setSeen","setCaught","isSeen","isCaught"}) do
    local hook="editor.gen3.forms.dex."..name;bridge(Dex,name,hook)
    mod.hooks:wrap(hook,function(proceed,dex,species)
      local f=families[tonumber(species)]
      return proceed(dex,f and f.index or species)
    end)
  end
  bridge(P,"applyStats","editor.gen3.forms.stats")
  mod.hooks:wrap("editor.gen3.forms.stats",function(proceed,mon)
    local hp,maxHp=mon and mon.hp,mon and mon.maxHp
    local changed=assign(mon);local result=proceed(mon)
    if changed and hp and maxHp and mon.maxHp then
      mon.hp=hp==0 and 0 or math.max(1,math.min(mon.maxHp,hp+mon.maxHp-maxHp))
    end
    return result
  end)
  local ItemUse=require("src.core.game3.item_use")
  for _,name in ipairs({"giveToMon","takeFromMon"}) do
    local hook="editor.gen3.forms."..name;bridge(ItemUse,name,hook)
    mod.hooks:wrap(hook,function(proceed,session,bag,arg,slot)
      local ok,reason,message=proceed(session,bag,arg,slot)
      local mon=session and session.party and session.party[name=="giveToMon" and slot or arg]
      if ok and mon then P.applyStats(mon) end
      return ok,reason,message
    end)
  end
  local State=require("src.core.game3.battle.state")
  bridge(State,"makeBattler","editor.gen3.forms.battler")
  mod.hooks:wrap("editor.gen3.forms.battler",function(proceed,mon,...)
    local f=mon and families[tonumber(mon.species or mon.speciesId)]
    if f and f.mode~="weather" then P.applyStats(mon) end
    return proceed(mon,...)
  end)
  local Abilities=require("src.core.game3.battle.abilities")
  bridge(Abilities,"castformChange","editor.gen3.forms.weather")
  mod.hooks:wrap("editor.gen3.forms.weather",function(proceed,ad,b)
    local f=b and families[tonumber(b.species)]
    if not f or f.mode~="weather" then return proceed(ad,b) end
    if ad:hp(b)<=0 or ad:abilityOf(b)~="FORECAST" then return 0 end
    local weather=require("src.core.game3.battle.rules").weather.effective(ad._st,ad)
    local selected=f.forms[1]
    for i,row in ipairs(f.forms) do if i>1 and row.weather==weather then selected=row;break end end
    -- Battle appearance and typing are temporary. The saved Pokemon retains its identity and stats.
    if b._editorWeatherIndex~=selected.index then
      local types=P.types(selected.index);b.species=selected.index;b.type1=types[1];b.type2=types[2]~=types[1] and types[2] or nil;b._editorWeatherIndex=selected.index
    end
    return 0
  end)
end
return M
