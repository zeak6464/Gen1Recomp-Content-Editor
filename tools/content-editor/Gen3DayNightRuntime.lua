-- Day and night: the game side

-- The settings, written in pieces: one long table would make the mod's main function too long for LuaJIT
local function settings(data, encode)
  local out = { "  local daynight={}\n" }
  local keys = {}
  for k in pairs(data) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local function piece(target, value)
    out[#out + 1] = "  " .. target .. "=(function() return " .. encode(value) .. " end)()\n"
  end
  for _, k in ipairs(keys) do
    local v = data[k]
    local at = "daynight[" .. encode(k) .. "]"
    if type(v) ~= "table" then
      out[#out + 1] = "  " .. at .. "=" .. encode(v) .. "\n"
    elseif #v > 0 then
      -- a list (night looks, lit colours): a hundred entries at a time
      out[#out + 1] = "  " .. at .. "={}\n"
      for first = 1, #v, 100 do
        local part = {}
        for i = first, math.min(first + 99, #v) do part[#part + 1] = v[i] end
        out[#out + 1] = "  for _,e in ipairs((function() return " .. encode(part) .. " end)()) do "
          .. at .. "[#" .. at .. "+1]=e end\n"
      end
    elseif k == "encounters" or k == "crystal" then
      -- wild encounter lists: one map at a time
      out[#out + 1] = "  " .. at .. "={}\n"
      local ids = {}
      for id in pairs(v) do ids[#ids + 1] = id end
      table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
      for _, id in ipairs(ids) do piece(at .. "[" .. encode(id) .. "]", v[id]) end
    else
      piece(at, v)
    end
  end
  return table.concat(out)
end

return function(data, encode)
  return settings(data, encode)
    .. "  local dnCore=(function()\n"
    .. assert(love.filesystem.read("tools/content-editor/Gen3DayNightCore.lua"), "Gen3DayNightCore.lua missing")
    .. "\n  end)()\n"
    .. "  dnCore.now=" .. require("Gen3Clock").NOW .. "\n"
    .. "  local seCore=(function()\n"
    .. assert(love.filesystem.read("tools/content-editor/Gen3SeasonCore.lua"), "Gen3SeasonCore.lua missing")
    .. "\n  end)()\n"
    .. [=[
  -- TEMPORARY debug options, for testing
  pcall(function()
    mod.options:define({
      {key="debug_hour",type="choice",label="DEBUG TIME",default=-1,choices={{"REAL CLOCK",-1},{"0:00",0},{"1:00",1},{"2:00",2},{"3:00",3},{"4:00",4},{"5:00",5},{"6:00",6},{"7:00",7},{"8:00",8},{"9:00",9},{"10:00",10},{"11:00",11},{"12:00",12},{"13:00",13},{"14:00",14},{"15:00",15},{"16:00",16},{"17:00",17},{"18:00",18},{"19:00",19},{"20:00",20},{"21:00",21},{"22:00",22},{"23:00",23}}},
      {key="debug_weather",type="choice",label="DEBUG WEATHER",default="auto",choices={{"BY THE CLOCK","auto"},
        {"CLEAR","clear"},{"CLOUDS","clouds"},{"OVERCAST","overcast"},{"RAIN","rain"},{"THUNDERSTORM","storm"},
        {"DOWNPOUR","downpour"},{"FOG","fog"},{"DRIFTING FOG","mist"},{"SNOW","snow"},{"VOLCANIC ASH","ash"},
        {"SANDSTORM","sandstorm"},{"HARSH SUN","drought"}}},
      {key="debug_sound",type="toggle",label="DEBUG SOUND INFO",default=false},
      -- only when the mod has seasons
      daynight.season and {key="debug_season",type="choice",label="DEBUG SEASON",default="auto",choices={{"BY THE CLOCK","auto"},
        {"SPRING","spring"},{"SUMMER","summer"},{"AUTUMN","autumn"},{"WINTER","winter"}}} or nil,
    })
  end)
  mod.events:on("game.ready",function(ctx)
    local okR,Renderer=pcall(require,"src.render.Renderer")
    if not okR or type(Renderer)~="table" or not Renderer.endWorldPass then return end
    local Runtime=require("src.mods.Runtime")
    local T=require("src.core.game3.tileset_native")
    -- maps edited in the editor are drawn from their own copy of the tiles: tells that code
    -- (Gen3LayeredRuntime) to keep the game's atlases loaded and draw the copy again when they change
    T._editorDayNight=true
    if not Renderer["editor.gen3.daynight.world"] then
      Renderer["editor.gen3.daynight.world"]=true
      local original=Renderer.endWorldPass
      Renderer.endWorldPass=function(...) return Runtime.call("editor.gen3.daynight.world",original,...) end
    end

    local shader,failed,scratch
    -- Helpers for the tint pass
    local frameNo,tinting=0,false
    local litImage,litCount=nil,-1
    local litSeen=-1
    local pre,preFrame,mask,maskFrame=nil,-1,nil,-1
    local function sized(c,like)
      local w,h=like:getDimensions()
      if not c or c:getWidth()~=w or c:getHeight()~=h then
        if c and c.release then c:release() end
        c=love.graphics.newCanvas(w,h,{dpiscale=1})
        c:setFilter("nearest","nearest")
      end
      return c
    end
    local okFW,FieldWeather=pcall(require,"src.core.game3.field_weather")
    if okFW and type(FieldWeather)=="table" and type(FieldWeather.draw)=="function" then
      local key="editor.gen3.daynight.weather"
      if not FieldWeather[key] then
        FieldWeather[key]=true
        local original=FieldWeather.draw
        FieldWeather.draw=function(...) return Runtime.call(key,original,...) end
      end
      -- The field before the weather is drawn
      local function snapshot()
        if preFrame==frameNo then return end
        if not tinting then return end
        local cur=love.graphics.getCanvas()
        if not cur then return end
        local ok=pcall(function()
          pre=sized(pre,cur)
          love.graphics.push("all")
          love.graphics.origin()
          love.graphics.setScissor()
          love.graphics.setShader()
          love.graphics.setColor(1,1,1,1)
          love.graphics.setBlendMode("replace")
          love.graphics.setCanvas(pre)
          love.graphics.draw(cur,0,0)
          love.graphics.pop()
        end)
        if ok then preFrame=frameNo end
      end
      -- Fog and clouds go over the whole picture, roofs and tree tops too. Ruby, Sapphire and Emerald
      -- draw them under the map's top layer first; left out here, the game draws that pass with the
      -- rest of the weather, after the picture of the field has been taken.
      if type(FieldWeather.drawBelow)=="function" then
        local below="editor.gen3.daynight.below"
        if not FieldWeather[below] then
          FieldWeather[below]=true
          local originalBelow=FieldWeather.drawBelow
          FieldWeather.drawBelow=function(...) return Runtime.call(below,originalBelow,...) end
        end
        mod.hooks:wrap(below,function() return nil end)
      end
      -- for the dynamic weather code
      FieldWeather["editor.gen3.daynight.snapshot"]=snapshot
      mod.hooks:wrap(key,function(proceed,...)
        snapshot()
        return proceed(...)
      end)
    end
    -- Small trees that Cut takes down are drawn like people, but they are part of the scenery:
    -- with season colours on they are left out of the people mask, and their colours are added
    -- to the season's (cutColours; cutSig goes up when it grows)
    local cutColours,cutSig,cutSeen,cutIds={},0,{},nil
    local function isCutTree(id)
      id=tonumber(id)
      local se=daynight.season
      if not (id and type(se)=="table" and se.recolour) then return false end
      if not cutIds then
        cutIds={}
        pcall(function()
          local host=tonumber(require("src.core.game3.field_moves").GFX_IDS.CUT_TREE)
          if host then
            cutIds[host]=true
            -- the other game's, on maps brought in from it (FireRed's is 95, Emerald's 82)
            cutIds[1000+(host==95 and 82 or 95)]=true
          end
        end)
      end
      return cutIds[id]==true
    end
    local function learnCutTree(OwSprites,id)
      local spr=type(OwSprites.getDraw)=="function" and OwSprites.getDraw(id) or nil
      local img=type(spr)=="table" and spr.image
      if not img or cutSeen[img] then return end
      cutSeen[img]=true
      pcall(function()
        local w,h=img:getDimensions()
        local c=love.graphics.newCanvas(w,h,{dpiscale=1})
        love.graphics.push("all")
        love.graphics.origin()
        love.graphics.setScissor()
        love.graphics.setShader()
        love.graphics.setCanvas(c)
        love.graphics.clear(0,0,0,0)
        love.graphics.setColor(1,1,1,1)
        love.graphics.setBlendMode("replace","premultiplied")
        love.graphics.draw(img,0,0)
        love.graphics.pop()
        local data=c:newImageData()
        local grew=false
        data:mapPixel(function(x,y,r,g,b,a)
          if a>=0.5 then
            local k=math.floor(r*31+0.5)*1024+math.floor(g*31+0.5)*32+math.floor(b*31+0.5)
            if not cutColours[k] then cutColours[k]=true;grew=true end
          end
          return r,g,b,a
        end)
        if c.release then c:release() end
        if grew then cutSig=cutSig+1 end
      end)
    end
    local okOw,OwSprites=pcall(require,"src.core.game3.ow_sprites")
    if okOw and type(OwSprites)=="table" and type(OwSprites.draw)=="function" then
      local key="editor.gen3.daynight.people"
      if not OwSprites[key] then
        OwSprites[key]=true
        local original=OwSprites.draw
        OwSprites.draw=function(...) return Runtime.call(key,original,...) end
      end
      local busy=false
      mod.hooks:wrap(key,function(proceed,...)
        local args,n={...},select("#",...)
        local drew=proceed(...)
        local scenery=drew and isCutTree(args[1])
        if scenery and not busy then busy=true;learnCutTree(OwSprites,args[1]);busy=false end
        if tinting and drew and not busy and not scenery then
          local cur=love.graphics.getCanvas()
          if cur then
            busy=true
            pcall(function()
              mask=sized(mask,cur)
              if maskFrame~=frameNo then
                love.graphics.push("all")
                love.graphics.setScissor()
                love.graphics.setCanvas(mask)
                love.graphics.clear(0,0,0,0)
                love.graphics.pop()
                maskFrame=frameNo
              end
              love.graphics.push("all")
              love.graphics.setCanvas(mask)
              pcall(proceed,(table.unpack or unpack)(args,1,n))
              love.graphics.pop()
            end)
            busy=false
          end
        end
        return drew
      end)
    end
    local lit,litReady={},false
    local litVersion=0 -- goes up when the lit colours are chosen again
    -- Lit colours
    local function resolveLit()
      if litReady then return end
      litReady=true
      for _,e in ipairs(daynight.lit or {}) do
        local ok,ts=pcall(T.get,e[1])
        local row=ok and ts and ts.bgr and ts.bgr[e[2]]
        if row and row[e[3]] and #lit<dnCore.MAX_LIT then
          local r,g,b=dnCore.bgr5(row[e[3]])
          lit[#lit+1]={r,g,b}
        end
      end
    end

    -- Night colours, as unique 5-bit colours
    local DIGITS="123456789abcdefghijklmnopqrstuvwxyz"
    local paintColours
    local function resolvePaint()
      if paintColours then return end
      paintColours={}
      local used={}
      for _,ts in pairs(T._pairs or {}) do
        for p=0,15 do
          local row=type(ts)=="table" and ts.bgr and ts.bgr[p]
          if row then for c=0,15 do if row[c] then
            local r,g,b=dnCore.bgr5(row[c]);used[r*1024+g*32+b]=true
          end end end
        end
      end
      -- only the looks of tilesets in memory: the rest are chosen when theirs is loaded
      local loaded=type(T._pairs)=="table" and T._pairs or nil
      for _,e in ipairs(daynight.paint or {}) do
        for _,hex in ipairs((not loaded or loaded[e[1]]) and e[4] or {}) do
          if not paintColours[hex] then
            local r,g,b=dnCore.hex(hex)
            r,g,b=math.floor(r*31+0.5),math.floor(g*31+0.5),math.floor(b*31+0.5)
            local pick={r,g,b}
            for _,d in ipairs({{0,0,0},{0,0,1},{0,0,-1},{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{1,1,0},{-1,-1,0}}) do
              local q1,q2,q3=r+d[1],g+d[2],b+d[3]
              if q1>=0 and q1<=31 and q2>=0 and q2<=31 and q3>=0 and q3<=31 and not used[q1*1024+q2*32+q3] then
                pick={q1,q2,q3};break
              end
            end
            used[pick[1]*1024+pick[2]*32+pick[3]]=true
            paintColours[hex]=pick
            if #lit<dnCore.MAX_LIT then lit[#lit+1]=pick end
          end
        end
      end
    end
    local okV,View=pcall(require,"src.core.game3.field_view")
    -- Tile and palette animations write whole blocks back into the tileset picture (a wall block with
    -- animated water under it, say). The night pixels on those blocks go back on before the picture is sent.
    if type(T.flush)=="function" then
      local flushKey="editor.gen3.daynight.flush"
      if not T[flushKey] then
        T[flushKey]=true
        local originalFlush=T.flush
        T.flush=function(...) return Runtime.call(flushKey,originalFlush,...) end
      end
      mod.hooks:wrap(flushKey,function(proceed,ts,...)
        if type(ts)=="table" and ts._dnNight and ts._dnSlot then
          for _,set in ipairs({ts._dirtyUnder or false,ts._dirtyOver or false}) do
            for slot in pairs(set or {}) do
              local state=ts._dnNight[ts._dnSlot[slot]]
              for _,p in ipairs(state or {}) do
                if p[8] then p[1]:setPixel(p[2],p[3],p[8],p[9],p[10],1) end
              end
            end
          end
        end
        return proceed(ts,...)
      end)
    end
    -- Write (on) or take back (off) the night pixels in every loaded tileset
    local function nightPixels(on)
      local touched={}
      for _,e in ipairs(daynight.paint or {}) do
        -- only tilesets already in memory
        local ok,ts=true,nil
        if type(T._pairs)=="table" then ts=T._pairs[e[1]] else ok,ts=pcall(T.get,e[1]) end
        local slot=ok and ts and ts.imageData and ts.midToSlot and ts.midToSlot[e[2]]
        if slot then
          ts._dnNight=ts._dnNight or {}
          local state=ts._dnNight[e[2]]
          if (state~=nil)~=on then
            local cols=ts.cols or 16
            local ax,ay=slot%cols*16,math.floor(slot/cols)*16
            local over=false
            if on then
              state={}
              for i=1,256 do
                local k=DIGITS:find(e[3]:sub(i,i),1,true)
                local c=k and paintColours[e[4][k]]
                if c then
                  local x,y=ax+(i-1)%16,ay+math.floor((i-1)/16)
                  local target=ts.imageData
                  if ts.overImageData then
                    local _,_,_,a=ts.overImageData:getPixel(x,y)
                    if a>0 then target=ts.overImageData;over=true end
                  end
                  local r,g,b,a=target:getPixel(x,y)
                  state[#state+1]={target,x,y,r,g,b,a,c[1]/31,c[2]/31,c[3]/31}
                  target:setPixel(x,y,c[1]/31,c[2]/31,c[3]/31,1)
                end
              end
              ts._dnNight[e[2]]=state
              ts._dnSlot=ts._dnSlot or {}
              ts._dnSlot[slot]=e[2]
            else
              for _,p in ipairs(state) do
                p[1]:setPixel(p[2],p[3],p[4],p[5],p[6],p[7])
                if p[1]==ts.overImageData then over=true end
              end
              ts._dnNight[e[2]]=nil
            end
            touched[ts]=touched[ts] or {}
            if over then touched[ts].over=true end
            if okV and View then View._nativeDirty=true end
            -- maps built in the editor have their own atlas
            ts._editorLayerRevision=(ts._editorLayerRevision or 0)+1
          end
        end
      end
      -- both copies of the tileset picture
      for ts,t in pairs(touched) do
        for _,img in ipairs({ts.image,ts.imageAlt}) do
          if img and img.replacePixels and ts.imageData then pcall(img.replacePixels,img,ts.imageData) end
        end
        if t.over then
          for _,img in ipairs({ts.overImage,ts.overImageAlt}) do
            if img and img.replacePixels and ts.overImageData then pcall(img.replacePixels,img,ts.overImageData) end
          end
        end
      end
    end

    local function clock()
      local okD,dh=pcall(function() return mod.options:get("debug_hour") end)
      dh=okD and tonumber(dh)
      if dh and dh>=0 and dh<=23 then return math.floor(dh),0 end -- DEBUG TIME in the mod options menu
      if daynight.testHour then return daynight.testHour,0 end
      local t=dnCore.now()
      return t.hour,t.min
    end
    -- Is harsh sun on?
    local function harshSun()
      if not (FieldWeather and type(FieldWeather.getWeather)=="function") then return false end
      local okW,id=pcall(FieldWeather.getWeather)
      return okW and tonumber(id)==12
    end
    local last,tr,tg,tb,period,glare=-1,1,1,1,"day",1
    local function tint()
      local now=love.timer.getTime()
      if now-last>=1 then
        last=now
        local h,m=clock()
        local held=harshSun()
        tr,tg,tb,period=dnCore.tintAt(daynight,h,m,held)
        glare=held and dnCore.sunGlare(daynight,h,m) or 1
      end
      return tr,tg,tb
    end

    local okG,GameRuntime=pcall(require,"src.core.game3.runtime")
    local okM,Map=pcall(require,"src.core.game3.map")
    local okB,Battle=pcall(require,"src.core.game3.battle")
    if not okG then GameRuntime=nil end
    if not okM then Map=nil end
    if not okB then Battle=nil end
    local function outdoors()
      local game=GameRuntime and GameRuntime._game
      local id=(game and game.currentMap) or (Map and Map.current)
      local maps=game and game.data and game.data.maps
      local def=id and maps and maps[id]
      if not def then return false end
      local kind=tonumber(def.mapType)
      if kind then return dnCore.OUTDOOR[kind]==true end
      return def.outdoor==true
    end

    local currentSeason -- set under Seasons, below
    -- Wild encounters by time of day and by season
    local okE,E=pcall(require,"src.core.game3.encounters")
    if okE and type(E)=="table" and (next(daynight.encounters or {}) or next(daynight.crystal or {})) then
      local okP,Pokemon=pcall(require,"src.core.game3.pokemon")
      local originals=setmetatable({},{__mode="k"})
      local converted={}
      local KINDS={"land","water","rocks","fishing"}
      -- Species ids to the game's species numbers (custom species too)
      local function speciesNum(id)
        if type(id)=="number" then return id end
        local ok,rec=pcall(function() return mod.content.pokemon:get(id) end)
        if ok and type(rec)=="table" and tonumber(rec.index) then return tonumber(rec.index) end
        local n=okP and Pokemon and Pokemon.speciesFromName and Pokemon.speciesFromName(id)
        return n or tonumber(id)
      end
      local function areaFor(set,tag,id,period,kind,fallbackRate)
        local key=tag.."|"..id.."|"..period.."|"..kind
        if converted[key]==nil then
          local src=set[id][period][kind]
          local area={rate=src.rate or fallbackRate or 21,slots={}}
          for i,slot in ipairs(src.slots or {}) do
            area.slots[i]={species=speciesNum(slot.species) or 0,minLevel=slot.minLevel,maxLevel=slot.maxLevel}
          end
          converted[key]=area
        end
        return converted[key]
      end
      local function currentPeriod()
        local h,m=clock()
        return dnCore.period(daynight,h,m)
      end
      -- The game's encounter tables by name
      local function find(set,t,mapId)
        if set[mapId] then return mapId,set[mapId] end
        local g,n=t.mapGroup,t.mapNum
        for id,periods in pairs(set) do
          local ok2,other=pcall(E.tableFor,id)
          if ok2 and type(other)=="table" and (other==t
              or (g~=nil and n~=nil and other.mapGroup==g and other.mapNum==n)) then
            return id,periods
          end
        end
      end
      local function hasKind(periods,kind)
        for _,kinds in pairs(periods) do if kinds[kind] then return true end end
        return false
      end
      -- lists for parts of the day only (season lists stand apart)
      local function hasTimes(periods,kind)
        for _,p in ipairs(dnCore.PERIODS) do if (periods[p] or {})[kind] then return true end end
        return false
      end
      -- A season's own lists for a kind: its all-day list, and whether it has morning, day and night lists
      local function seasonKind(user,s,kind)
        if not s or not user then return nil,false end
        local timed=false
        for _,p in ipairs(dnCore.PERIODS) do if (user[s.."_"..p] or {})[kind] then timed=true end end
        return (user[s] or {})[kind],timed
      end
      -- Lists for the season and the time of day
      local function apply(mapId)
        if mapId==nil or not E.tableFor then return end
        local ok,t=pcall(E.tableFor,mapId)
        if not ok or type(t)~="table" then return end
        local uid,user=find(daynight.encounters or {},t,mapId)
        local cid,cry=find(daynight.crystal or {},t,mapId)
        if not user and not cry then return end
        -- kinds kept on their all-day list
        local _,pinned=find(daynight.allDay or {},t,mapId)
        pinned=pinned or {}
        local orig=originals[t]
        if not orig then
          orig={}
          for kind in pairs({land=1,grass=1,water=1,rocks=1,fishing=1}) do orig[kind]=t[kind] or false end
          originals[t]=orig
        end
        local period=currentPeriod()
        local seasonNow=currentSeason and currentSeason() or nil
        for _,kind in ipairs(KINDS) do
          local area
          local sAll,sTimed=seasonKind(user,seasonNow,kind)
          if sAll or sTimed then
            -- a season with lists of its own uses them and no others
            local key=seasonNow.."_"..period
            if sTimed and not pinned[kind] and (user[key] or {})[kind] then
              area=areaFor(daynight.encounters,"u",uid,key,kind)
            elseif sAll then
              area=areaFor(daynight.encounters,"u",uid,seasonNow,kind)
            end
          elseif pinned[kind] then
            area=nil
          elseif user and hasTimes(user,kind) then
            if (user[period] or {})[kind] then area=areaFor(daynight.encounters,"u",uid,period,kind) end
          elseif cry and hasKind(cry,kind) then
            if (cry[period] or {})[kind] then
              local base=orig[kind] or (kind=="land" and orig.grass) or nil
              area=areaFor(daynight.crystal,"c",cid,period,kind,base and base.rate)
            end
          end
          if area then
            t[kind]=area
            if kind=="land" then t.grass=nil end
          else
            t[kind]=orig[kind] or nil
            if kind=="land" then t.grass=orig.grass or nil end
          end
        end
      end
      -- what the Pokedex's "Where to find" page reads (Gen3PokedexRuntime)
      E._dayNightLists={encounters=daynight.encounters or {},crystal=daynight.crystal or {},allDay=daynight.allDay or {},
        speciesNum=speciesNum,original=function(t) return originals[t] end}
      for _,name in ipairs({"onStep","rollLand","rollWater","rollRocks","rollFishing","hasFishingMons","rollSweetScent"}) do
        local key="editor.gen3.daynight.encounters."..name
        if type(E[name])=="function" and not E[key] then
          E[key]=true
          local original=E[name]
          E[name]=function(...) return Runtime.call(key,original,...) end
        end
        mod.hooks:wrap(key,function(proceed,mapId,...)
          apply(mapId)
          return proceed(mapId,...)
        end)
      end
    end

    -- The bedroom clock opens on the device's time
    local okW,WallClock=pcall(require,"src.ui.game3.rse.wall_clock")
    local okRtc,Rtc=pcall(require,"src.core.game3.rtc")
    if not okRtc or type(Rtc)~="table" then Rtc=nil end
    if okW and type(WallClock)=="table" and type(WallClock.new)=="function" then
      local key="editor.gen3.daynight.wallclock"
      if not WallClock[key] then
        WallClock[key]=true
        local original=WallClock.new
        WallClock.new=function(...) return Runtime.call(key,original,...) end
      end
      mod.hooks:wrap(key,function(proceed,opts,...)
        local self=proceed(opts,...)
        local set=type(WallClock.MODE)=="table" and WallClock.MODE.SET or "set"
        if type(self)=="table" and type(self.t)=="table" and self.mode==set then
          local hour,minute
          local ok,info=pcall(function() return Rtc.getInfo(self.session) end)
          if ok and type(info)=="table" and tonumber(info.hour) and tonumber(info.minute) then
            hour,minute=tonumber(info.hour),tonumber(info.minute)
          else
            local now=os.date("*t");hour,minute=now.hour,now.min
          end
          local AM=type(WallClock.PERIOD)=="table" and WallClock.PERIOD.AM or 0
          local PM=type(WallClock.PERIOD)=="table" and WallClock.PERIOD.PM or 1
          local t=self.t
          t.hours,t.minutes=hour%24,minute%60
          t.minuteAngle=t.minutes*6
          t.hourAngle=(t.hours%12)*30+math.floor(t.minutes/10)*5
          t.period=t.hours<12 and AM or PM
          if type(self.pm)=="table" and type(self.am)=="table" then
            if t.period==AM then self.pm.angle,self.am.angle=45,90 else self.pm.angle,self.am.angle=90,135 end
          end
        end
        return self
      end)
    end

    -- Day / night friendship evolutions on games with a clock
    local okEv,Evolution=pcall(require,"src.core.game3.evolution")
    if okEv and type(Evolution)=="table" and type(Evolution.targetSpecies)=="function"
        and Rtc and type(Rtc.calcLocalTime)=="function" then
      local key="editor.gen3.daynight.evolution"
      if not Evolution[key] then
        Evolution[key]=true
        local original=Evolution.targetSpecies
        Evolution.targetSpecies=function(...) return Runtime.call(key,original,...) end
      end
      mod.hooks:wrap(key,function(proceed,...)
        local h,m=clock()
        local night=dnCore.period(daynight,h,m)=="night"
        local real=Rtc.calcLocalTime
        Rtc.calcLocalTime=function(session)
          local lt=real(session)
          if type(lt)=="table" then lt.hours=night and 0 or 12 end
          return lt
        end
        local ok,target,param=pcall(proceed,...)
        Rtc.calcLocalTime=real
        if not ok then error(target,0) end
        return target,param
      end)
    end

    -- Seasons
    local season=daynight.season
    local seasonNow,seasonCheck=nil,-10
    local seasonImage,seasonFor,seasonGen,seasonAny=nil,nil,-1,false
    function currentSeason()
      if not season then return nil end
      local now=love.timer.getTime()
      if now-seasonCheck>=1 then
        seasonCheck=now
        local okD,ds=pcall(function() return mod.options:get("debug_season") end)
        if okD and seCore.IS[ds] then seasonNow=ds -- DEBUG SEASON in the mod options menu
        elseif season.test then seasonNow=season.test
        else seasonNow=seCore.season(season,dnCore.now()) end
      end
      return seasonNow
    end
    -- A tileset's pixels: the game's own atlas, or for a map edited in the editor the picture of its own
    -- copy of the tiles (read back when that copy has been drawn again)
    local function tilePixels(ts)
      if type(ts)~="table" then return nil end
      if ts.imageData then return ts.imageData,ts.overImageData end
      if not (ts._editorRebuild and ts.image and ts.image.newImageData) then return nil end
      local stamp=ts._editorDrawn or 0
      if ts._dnStamp~=stamp or ts._dnImage~=ts.image then
        local okU,under=pcall(function() return ts.image:newImageData() end)
        local okO,over=pcall(function() return ts.overImage and ts.overImage:newImageData() or nil end)
        ts._dnUnder,ts._dnOver=okU and under or nil,okO and over or nil
        ts._dnStamp,ts._dnImage,ts._dnColours=stamp,ts.image,nil
      end
      return ts._dnUnder,ts._dnOver
    end
    -- The colours on an edited map's own copy of the tiles (its own tilesets have no palettes to ask)
    local function tileColours(ts)
      local under,over=tilePixels(ts)
      if not under then return {} end
      if not ts._dnColours then
        local set={}
        for _,data in ipairs({under,over or false}) do
          if data then
            local w,h=data:getDimensions()
            for y=0,h-1 do for x=0,w-1 do
              local r,g,b,a=data:getPixel(x,y)
              if a>=0.5 then
                set[math.floor(r*31+0.5)*1024+math.floor(g*31+0.5)*32+math.floor(b*31+0.5)]=true
              end
            end end
          end
        end
        ts._dnColours=set
      end
      return ts._dnColours
    end
    -- The edited maps being drawn: the one the player is on and the ones joined to it
    local function shownEdited()
      local out,sig={},""
      local game=GameRuntime and GameRuntime._game
      local data=game and game.data and game.data.maps
      local id=(game and game.currentMap) or (Map and Map.current)
      local function add(def)
        local pair=type(def)=="table" and (def.pair or (def.midLayout and def.midLayout.pair))
        local ts=pair and type(T._pairs)=="table" and T._pairs[pair]
        if type(ts)=="table" and ts._editorRebuild and not ts.bgr then
          out[#out+1]=ts
          sig=sig..tostring(pair)..":"..tostring(ts._editorDrawn or 0)..";"
        end
      end
      add(data and id and data[id])
      for _,n in ipairs(Map and Map.neighborList or {}) do
        add(type(n)=="table" and (n.def or (data and data[n.map or n.mapId])))
      end
      return out,sig
    end
    -- The ground that gets dusted with snow: the player's map and the edges of joined maps
    local maskFor,maskImg,maskW,maskH,maskS,maskEdge=nil,nil,0,0,16,0
    local voidFade
    local maskKept={}
    local EDGE=9
    -- `def` is the map the field was drawn from this frame; `reach` is how many cells of the
    -- joined maps the screen can show (a wide screen shows more than nine)
    local function floorMask(def,reach)
      local EDGE=math.max(EDGE,math.min(40,math.floor(tonumber(reach) or 0)))
      local game=GameRuntime and GameRuntime._game
      local data=game and game.data and game.data.maps
      local layout=def and def.midLayout
      local parts={}
      local key=tostring(def).."#"..tostring(T._gen or 0).."^"..EDGE
      do
        -- an edited map's copy of the tiles, drawn again
        local own=def and type(T._pairs)=="table" and T._pairs[def.pair or (layout and layout.pair) or false]
        if own and own._editorDrawn then key=key.."@"..tostring(own._editorDrawn) end
      end
      if layout and layout.width then
        parts[1]={x0=0,y0=0,L=layout,pair=def.pair or layout.pair}
        local joined={}
        local okC,Conn=pcall(require,"src.core.game3.connections")
        if okC and type(Conn)=="table" and type(Conn.each)=="function" and data then
          local okE,list=pcall(Conn.each,def)
          for _,c in ipairs(okE and list or {}) do
            local nd=data[c.map]
            if nd then joined[#joined+1]={dir=c.dir,offset=c.offset,def=nd,map=c.map} end
          end
        elseif Map and type(Map.currentDef)=="function" and Map.currentDef()==def then
          joined=Map.neighborList or {}
        end
        for _,n in ipairs(joined) do
          local L=type(n)=="table" and n.def and n.def.midLayout
          if L and L.width and L.height then
            local off=tonumber(n.offset) or 0
            local x0,y0
            if n.dir=="north" then x0,y0=off,-L.height
            elseif n.dir=="south" then x0,y0=off,layout.height
            elseif n.dir=="west" then x0,y0=-L.width,off
            elseif n.dir=="east" then x0,y0=layout.width,off end
            if x0 then
              local pair=L.pair or n.def.pair
              parts[#parts+1]={x0=x0,y0=y0,L=L,pair=pair}
              local ts=T._pairs and T._pairs[pair]
              key=key.."|"..tostring(n.map or n.mapId or n.dir)..":"..off..(ts and (ts.imageData or ts._editorRebuild) and "+" or "-")
                ..tostring(ts and ts._editorDrawn or "")
            end
          end
        end
      end
      if maskFor==key then return maskImg,maskW,maskH end
      for i,m in ipairs(maskKept) do
        if m.key==key then
          table.remove(maskKept,i); maskKept[#maskKept+1]=m
          maskFor,maskImg,maskW,maskH,maskS,maskEdge=key,m.img,m.w,m.h,m.s,m.edge
          return maskImg,maskW,maskH
        end
      end
      maskFor,maskImg,maskW,maskH=key,nil,0,0
      local function keep()
        maskKept[#maskKept+1]={key=key,img=maskImg,w=maskW,h=maskH,s=maskS,edge=maskEdge}
        while #maskKept>4 do
          local old=table.remove(maskKept,1)
          if old.img and old.img.release then old.img:release() end
        end
      end
      local okI,IS=pcall(require,"src.core.game3.scripting.interaction_scripts")
      local okM,MB=pcall(require,"src.core.game3.mb")
      if not (parts[1] and okI and okM) then keep() return nil,0,0 end
      if not (IS.behaviors and IS.behaviors[parts[1].pair]) then keep() return nil,0,0 end
      local sand={}
      for _,n in ipairs({"SAND","DEEP_SAND"}) do local b=MB.id(n) if b then sand[b]=true end end
      local edge=#parts>1 and EDGE or 0
      local w,h=layout.width+edge*2,layout.height+edge*2
      local limit=2048
      pcall(function() limit=love.graphics.getSystemLimits().texturesize end)
      local px=w*16<=limit and h*16<=limit
      for i,p in ipairs(parts) do
        p.beh=IS.behaviors[p.pair]
        p.ts=T._pairs and T._pairs[p.pair]
        -- how often each metatile is used on its own whole map
        p.count={}
        for y=0,p.L.height-1 do for x=0,p.L.width-1 do
          local ok,mid=pcall(p.L.midAt,p.L,x,y)
          if ok and mid then p.count[mid]=(p.count[mid] or 0)+1 end
        end end
      end
      -- a cell of the covered area
      local function at(x,y)
        x,y=x-edge,y-edge
        for i,p in ipairs(parts) do
          local lx,ly=x-p.x0,y-p.y0
          if lx>=0 and ly>=0 and lx<p.L.width and ly<p.L.height then return i,p,lx,ly end
        end
      end
      -- metatile numbers repeat between tilesets
      local BIG=65536
      local ts1=parts[1].ts
      local pixel=nil
      if px and ts1 and tilePixels(ts1) then
        pixel=function(cm,x,y)
          local ts=parts[math.floor(cm/BIG)+1].ts
          local under,over=tilePixels(ts)
          if not under then return false,false end
          local slot=T.slotFor(ts,cm%BIG)
          local sx,sy=(slot%ts.cols)*16+x,math.floor(slot/ts.cols)*16+y
          local r,g,b,a=0,0,0,0
          if over then r,g,b,a=over:getPixel(sx,sy) end
          local top=a>=0.5
          if not top then r,g,b=under:getPixel(sx,sy) end
          return seCore.isSandColour(math.floor(r*31+0.5),math.floor(g*31+0.5),math.floor(b*31+0.5)),top
        end
      end
      local tiles,pixels=seCore.floorMask(w,h,function(x,y)
        local i,p,lx,ly=at(x,y)
        if not i then return nil end
        local ok,mid=pcall(p.L.midAt,p.L,lx,ly)
        return ok and mid and (mid+(i-1)*BIG) or nil
      end,function(x,y,cm)
        local i,p,lx,ly=at(x,y)
        if not i then return false end
        if p.beh and sand[p.beh[cm%BIG]] then return true end
        local ok,coll=pcall(p.L.collAt,p.L,lx,ly)
        return ok and tonumber(coll)==0
      end,pixel,function(cm)
        return parts[math.floor(cm/BIG)+1].count[cm%BIG]
      end)
      local S=(pixel and next(pixels)) and 16 or 1 -- per pixel only when something needs it
      local data=love.image.newImageData(w*S,h*S)
      local block=love.image.newImageData(S,S)
      block:mapPixel(function() return 1,1,1,1 end)
      local any=false
      for c in pairs(tiles) do data:paste(block,(c%w)*S,math.floor(c/w)*S,0,0,S,S) any=true end
      for k in pairs(pixels) do data:setPixel(k%(w*16),math.floor(k/(w*16)),1,1,1,1) any=true end
      if not any then keep() return nil,0,0 end
      maskImg=love.graphics.newImage(data)
      maskImg:setFilter("nearest","nearest")
      maskW,maskH,maskS=w*S,h*S,S==16 and 1 or 16
      maskEdge=edge*16
      keep()
      return maskImg,maskW,maskH
    end

    local function seasonLook()
      local key=currentSeason()
      if not (season and season.recolour and key and seCore.LOOKS[key]) then return nil end
      local edited,sig=shownEdited()
      local gen=tostring(T._gen or 0).."/"..sig.."/"..cutSig
      if seasonFor~=key or seasonGen~=gen or not seasonImage then
        seasonFor,seasonGen=key,gen
        local data=love.image.newImageData(1024,32)
        local done,any={},false
        local function colour(r,g,b)
          local k=r*1024+g*32+b
          if done[k] then return end
          done[k]=true
          if key=="winter" then
            -- greens: the autumn colour under snow
            local ar,ag,ab,snow=seCore.winterParts(r,g,b)
            if ar then data:setPixel(r+g*32,b,ar,ag,ab,0.5+snow*0.5);any=true
            else
              -- ground: dusted with snow
              ar,ag,ab=seCore.dust(r,g,b)
              if ar then data:setPixel(r+g*32,b,ar,ag,ab,0.3);any=true end
            end
          else
            local nr,ng,nb=seCore.recolour(key,r,g,b)
            if nr then data:setPixel(r+g*32,b,nr/31,ng/31,nb/31,1);any=true end
          end
        end
        for _,ts in pairs(T._pairs or {}) do
          for p=0,15 do
            local row=type(ts)=="table" and ts.bgr and ts.bgr[p]
            if row then for c=0,15 do if row[c] then colour(dnCore.bgr5(row[c])) end end end
          end
        end
        -- the small trees Cut takes down
        for k in pairs(cutColours) do colour(math.floor(k/1024),math.floor(k/32)%32,k%32) end
        -- maps edited in the editor can use tilesets of the mod's own, which have no palettes:
        -- the colours are taken from the picture of the shown maps' tiles
        for _,ts in ipairs(edited) do
          for k in pairs(tileColours(ts)) do
            colour(math.floor(k/1024),math.floor(k/32)%32,k%32)
          end
        end
        if seasonImage and seasonImage.release then seasonImage:release() end
        seasonImage=love.graphics.newImage(data)
        seasonImage:setFilter("nearest","nearest")
        seasonAny=any
      end
      return seasonAny and seasonImage or nil
    end

    -- Footprints and tyre tracks in the snow, and on sand in a game that draws none itself
    -- (FireRed / LeafGreen have no footprint pictures of their own: Hoenn's beaches and desert,
    -- brought in from Emerald, get Emerald's)
    do
      local okFE,FieldEffects=pcall(require,"src.core.game3.field_effects")
      local okP,Player=pcall(require,"src.core.game3.player")
      local snowPrints=season and season.footprints and season.recolour
      if okFE and type(FieldEffects)=="table"
          and type(FieldEffects.groundEffects)=="function" and type(FieldEffects.drawBehind)=="function"
          and okP and type(Player)=="table" then
        local FX="/field_effects/"
        local function try(name) local ok,m=pcall(require,name) return ok and type(m)=="table" and m or nil end
        -- the footprint picture
        local function readPicture(name,frames)
          local size=16*16*frames*4
          local Paths=try("src.core.game3.cache_paths")
          local root=(Paths and Paths.CACHE_ROOT) or "data/generated/gba"
          local cache=FieldEffects._cache
          if cache and cache.read then
            local ok,raw=pcall(cache.read,cache,root..FX..name..".rgba")
            if ok and type(raw)=="string" and #raw==size then return raw end
          end
          local CacheFs,GV,Contract=try("src.import.CacheFs"),try("src.core.GameVersion"),try("src.import.CacheContract")
          if not (CacheFs and GV and Contract and CacheFs.readAt) then return nil end
          for _,game in ipairs({"emerald","ruby","sapphire"}) do
            local ok,raw=pcall(function()
              local prefix=GV.cachePrefix(game)
              local format=(Contract.VERSION_FORMAT or {})[game]
              local marker=CacheFs.readAt(prefix.."rom-cache.complete")
              if type(prefix)~="string" or type(format)~="string" or type(marker)~="string"
                  or marker:sub(1,#format)~=format then return nil end
              return CacheFs.readAt(prefix.."data/generated/gba"..FX..name..".rgba")
            end)
            if ok and type(raw)=="string" and #raw==size then return raw end
          end
          return nil
        end
        local sheets={} -- name -> {image, quads} or false
        -- `plain`: the picture in its own colours (sand); otherwise in the snow print's
        local function sheet(name,frames,plain)
          local key=plain and (name..":plain") or name
          local sh=sheets[key]
          if sh~=nil then return sh or nil end
          sheets[key]=false
          frames=frames or 2
          local raw=readPicture(name,frames)
          if not raw then return nil end
          local ok,made=pcall(function()
            local data=love.image.newImageData(16,16*frames,"rgba8",raw)
            if not plain then
              local lo,hi=2,-1
              data:mapPixel(function(_,_,r,g,b,a)
                if a>0.5 then local v=math.max(r,g,b) lo=math.min(lo,v) hi=math.max(hi,v) end
                return r,g,b,a
              end)
              data:mapPixel(function(_,_,r,g,b,a)
                if a<=0.5 then return 0,0,0,0 end
                local nr,ng,nb=seCore.printColour(hi>lo and (math.max(r,g,b)-lo)/(hi-lo) or 0)
                return nr,ng,nb,1
              end)
            end
            -- Each frame gets a clear row above and below it on the sheet. Prints are drawn mirrored
            -- for some directions, and a mirrored frame's edge could pick up the first row of the
            -- next frame: a stray light pixel beside the print.
            local spaced=love.image.newImageData(16,18*frames)
            for i=0,frames-1 do spaced:paste(data,0,18*i+1,0,16*i,16,16) end
            local image=love.graphics.newImage(spaced)
            image:setFilter("nearest","nearest")
            local quads={}
            for i=0,frames-1 do quads[i]=love.graphics.newQuad(0,18*i+1,16,16,16,18*frames) end
            return {image=image,quads=quads,data=spaced,frames=frames,thinned={}}
          end)
          if ok and made then sheets[key]=made end
          return sheets[key] or nil
        end
        -- is a metatile's ground snowy in winter?
        local memo,memoGen={},-1
        local function snowyTile(pair,mid)
          local own=T._pairs and T._pairs[pair]
          local gen=tostring(T._gen or 0).."/"..tostring(own and own._editorDrawn or "")
          if gen~=memoGen then memo,memoGen={},gen end
          local key=tostring(pair).."#"..tostring(mid)
          local v=memo[key]
          if v~=nil then return v end
          local ts=T._pairs and T._pairs[pair]
          local under,over=tilePixels(ts)
          if not under then return false end -- not loaded yet: asked again later
          local slot=T.slotFor(ts,mid)
          local bx,by=(slot%ts.cols)*16,math.floor(slot/ts.cols)*16
          local n=0
          for y=0,15 do for x=0,15 do
            local r,g,b,a=0,0,0,0
            if over then r,g,b,a=over:getPixel(bx+x,by+y) end
            if a<0.5 then r,g,b=under:getPixel(bx+x,by+y) end
            if seCore.snowsOver(math.floor(r*31+0.5),math.floor(g*31+0.5),math.floor(b*31+0.5)) then n=n+1 end
          end end
          v=n>=128
          memo[key]=v
          return v
        end
        local function snowOn()
          return snowPrints and currentSeason()=="winter" and outdoors()
        end
        -- Does the game draw sand footprints itself? (It needs its own footprint pictures.)
        local ownSand=nil
        local function gameDrawsSand()
          if ownSand==nil then
            local ok,o=pcall(function() return FieldEffects.manifestObject and FieldEffects.manifestObject("sand_footprints") end)
            ownSand=ok and o~=nil
          end
          return ownSand
        end
        -- which footprint a cell's ground leaves: "sand_footprints", "deep_sand_footprints" or nil
        local sandKinds=nil
        local function sandCell(cx,cy)
          local game=GameRuntime and GameRuntime._game
          local id=(game and game.currentMap) or (Map and Map.current)
          local def=id and game and game.data and game.data.maps and game.data.maps[id]
          if not (def and Map and Map.worldMidAt) then return nil end
          local ok,mid,pair=pcall(Map.worldMidAt,cx,cy,def)
          if not ok or not mid or not pair then return nil end
          if sandKinds==nil then
            sandKinds={}
            local MB=try("src.core.game3.mb")
            for n,kind in pairs({SAND="sand_footprints",FOOTPRINTS="sand_footprints",DEEP_SAND="deep_sand_footprints"}) do
              local okB,b=pcall(function() return MB and MB.id(n) end)
              if okB and b~=nil then sandKinds[b]=kind end
            end
          end
          local IS=try("src.core.game3.scripting.interaction_scripts")
          local beh=IS and IS.behaviors and IS.behaviors[pair]
          return beh and sandKinds[beh[mid]] or nil
        end
        local grassy=nil -- behaviours that are tall / long grass
        local function snowyCell(cx,cy)
          local game=GameRuntime and GameRuntime._game
          local id=(game and game.currentMap) or (Map and Map.current)
          local def=id and game and game.data and game.data.maps and game.data.maps[id]
          if not (def and Map and Map.worldMidAt) then return false end
          local ok,mid,pair=pcall(Map.worldMidAt,cx,cy,def)
          if not ok or not mid or not pair then return false end
          -- never in tall or long grass
          if grassy==nil then
            grassy={}
            local MB=try("src.core.game3.mb")
            for _,n in ipairs({"TALL_GRASS","LONG_GRASS","LONG_GRASS_SOUTH_EDGE","CYCLING_ROAD_PULL_DOWN_GRASS"}) do
              local okB,b=pcall(function() return MB and MB.id(n) end)
              if okB and b~=nil then grassy[b]=true end
            end
          end
          local IS=try("src.core.game3.scripting.interaction_scripts")
          local beh=IS and IS.behaviors and IS.behaviors[pair]
          if beh and grassy[beh[mid]] then return false end
          local Collision=try("src.core.game3.collision")
          if Collision and Collision.isGrass then
            local okG,grass=pcall(Collision.isGrass,cx,cy)
            if okG and grass then return false end
          end
          return snowyTile(pair,mid)
        end

        -- A print fades by losing pixels, not by going see-through. A see-through pixel makes a
        -- colour half way between the print and the ground, and the day/night and season colours
        -- go by exact colour: now and then such a half-way colour was one of theirs (a lit
        -- window's, say) and showed as a stray bright pixel as the print went.
        -- `eighths`: how much of the print is left, 1..8
        local BAYER={0,8,2,10, 12,4,14,6, 3,11,1,9, 15,7,13,5}
        local function thinned(sh,eighths)
          if eighths>=8 or not sh.data then return sh.image end
          local img=sh.thinned[eighths]
          if img~=nil then return img or sh.image end
          sh.thinned[eighths]=false
          pcall(function()
            local data=love.image.newImageData(16,18*sh.frames)
            data:paste(sh.data,0,0,0,0,16,18*sh.frames)
            data:mapPixel(function(x,y,r,g,b,a)
              if BAYER[(y%4)*4+(x%4)+1]>=eighths*2 then return 0,0,0,0 end
              return r,g,b,a
            end)
            local made=love.graphics.newImage(data)
            made:setFilter("nearest","nearest")
            sh.thinned[eighths]=made
          end)
          return sh.thinned[eighths] or sh.image
        end
        local prints={}
        local lastMap,lastCx,lastCy,lastMoving=nil,nil,nil,false
        local lastDir=nil -- the direction of the player's last step, for tyre tracks
        local walkers=setmetatable({},{__mode="k"}) -- other people: their last seen step
        local SAND={sand_footprints=true,deep_sand_footprints=true}
        local MAX_PRINTS=96
        local function addPrint(sh,cx,cy,frame,hflip,vflip)
          if #prints>=MAX_PRINTS then table.remove(prints,1) end
          prints[#prints+1]={sheet=sh,cx=cx,cy=cy,frame=frame,hflip=hflip,vflip=vflip,timer=0,alpha=1}
        end
        -- other people walking on snow
        local function walkerPrints(snow)
          local Objects=try("src.core.game3.objects")
          if not (Objects and type(Objects._order)=="table" and type(Objects._byId)=="table") then return end
          for _,lid in ipairs(Objects._order) do
            local eo=Objects._byId[lid]
            if type(eo)=="table" then
              local w=walkers[eo]
              if not w then w={} walkers[eo]=w end
              local moving=eo.moving==true
              local began=moving and (not w.moving or w.tx~=eo.targetX or w.ty~=eo.targetY)
              w.moving,w.tx,w.ty=moving,eo.targetX,eo.targetY
              if began and eo.visible and not eo.hidden and not eo.invisible
                  and eo.cellX and eo.cellY and (eo.targetX~=eo.cellX or eo.targetY~=eo.cellY) then
                local sh=nil
                if snow and snowyCell(eo.cellX,eo.cellY) then sh=sheet("sand_footprints")
                elseif not gameDrawsSand() then
                  local kind=sandCell(eo.cellX,eo.cellY)
                  if kind then sh=sheet(kind,2,true) or sheet("sand_footprints",2,true) end
                end
                if sh then
                  local f=seCore.PRINT_FRAMES[eo.facing] or seCore.PRINT_FRAMES.down
                  addPrint(sh,eo.cellX,eo.cellY,f[1],f[2],f[3])
                end
              end
            end
          end
        end
        local function wrapTable(tbl,name,key,fn)
          if not tbl[key] then
            tbl[key]=true
            local original=tbl[name]
            tbl[name]=function(...) return Runtime.call(key,original,...) end
          end
          mod.hooks:wrap(key,fn)
        end
        wrapTable(FieldEffects,"groundEffects","editor.gen3.season.steps",function(proceed,...)
          local before=#(FieldEffects._anims or {})
          local FxRse=try("src.core.game3.field_effects_rse")
          local beforeRse=FxRse and type(FxRse._list)=="table" and #FxRse._list or nil
          local out=proceed(...)
          pcall(function()
            local map=Map and Map.current
            if map~=lastMap then
              lastMap,prints,lastCx,lastCy,lastMoving,lastDir=map,{},nil,nil,false,nil
              walkers=setmetatable({},{__mode="k"})
            end
            for i=#prints,1,-1 do
              local p=prints[i]
              p.timer=p.timer+1
              -- shown for 41 frames, faded out by frame 57
              if p.timer>41 then p.alpha=math.max(0,(57-p.timer)/16) end
              if p.timer>=57 then table.remove(prints,i) end
            end
            local snow=snowOn()
            walkerPrints(snow)
            local g=FieldEffects._ground
            if not g or g.cx==nil then return end
            local moving=g.moving==true
            local began=moving and (not lastMoving or g.cx~=lastCx or g.cy~=lastCy)
            lastCx,lastCy,lastMoving=g.cx,g.cy,moving
            if not began then return end
            local from=lastDir or Player.facing
            lastDir=Player.facing
            if g.px==nil or (g.px==g.cx and g.py==g.cy) then return end
            if Player.surfing then return end
            -- sand, in a game that draws no footprints of its own
            local sand=(not gameDrawsSand()) and sandCell(g.px,g.py) or nil
            if sand and not (snow and snowyCell(g.px,g.py)) then
              if Player.biking then
                local sh=sheet("bike_tire_tracks",4,true)
                if sh then addPrint(sh,g.px,g.py,seCore.tireFrame(from,Player.facing)) end
              else
                local sh=sheet(sand,2,true) or sheet("sand_footprints",2,true)
                local f=seCore.PRINT_FRAMES[Player.facing] or seCore.PRINT_FRAMES.down
                if sh then addPrint(sh,g.px,g.py,f[1],f[2],f[3]) end
              end
              return
            end
            if not snow then return end
            -- on the bike: a tyre track
            if Player.biking then
              -- the game's own track on sand for this step, if it made one
              local own=nil
              if beforeRse then
                for i=#FxRse._list,beforeRse+1,-1 do
                  local e=FxRse._list[i]
                  if type(e)=="table" and e.name=="bike_tire_tracks" then own=i break end
                end
              end
              if not own and not snowyCell(g.px,g.py) then return end
              local sh=sheet("bike_tire_tracks",4)
              if not sh then return end
              if own then table.remove(FxRse._list,own) end
              addPrint(sh,g.px,g.py,seCore.tireFrame(from,Player.facing))
              return
            end
            -- the game's own sand footprint for this step, if it made one
            local name="sand_footprints"
            local anims=FieldEffects._anims or {}
            local own=nil
            for i=#anims,before+1,-1 do
              local a=anims[i]
              if type(a)=="table" and a.kind=="tracks" and SAND[a.sheet] and a.cx==g.px and a.cy==g.py then own=i name=a.sheet break end
            end
            if not own and not snowyCell(g.px,g.py) then return end
            local sh=sheet(name) or sheet("sand_footprints")
            if not sh then return end
            if own then table.remove(anims,own) end
            local f=seCore.PRINT_FRAMES[Player.facing] or seCore.PRINT_FRAMES.down
            addPrint(sh,g.px,g.py,f[1],f[2],f[3])
          end)
          return out
        end)
        wrapTable(FieldEffects,"drawBehind","editor.gen3.season.prints",function(proceed,camX,camY,...)
          local out=proceed(camX,camY,...)
          if #prints>0 then
            pcall(function()
              camX,camY=camX or 0,camY or 0
              love.graphics.push("all")
              love.graphics.setBlendMode("alpha")
              for _,p in ipairs(prints) do
                if p.alpha>0 then
                  love.graphics.setColor(1,1,1,1)
                  love.graphics.draw(thinned(p.sheet,math.max(1,math.ceil(p.alpha*8))),p.sheet.quads[p.frame],math.floor(p.cx*16-camX+0.5)+(p.hflip and 16 or 0),
                    math.floor(p.cy*16-camY+0.5)+(p.vflip and 16 or 0),0,p.hflip and -1 or 1,p.vflip and -1 or 1)
                end
              end
              love.graphics.pop()
            end)
          end
          return out
        end)
      end
    end

    -- FireRed / LeafGreen?
    local kantoKnown=nil
    local function kantoGame()
      if kantoKnown==nil then
        local okW,Weather=pcall(require,"src.core.game3.weather")
        local okE,E=pcall(function() return Weather.rseEngine and Weather.rseEngine() end)
        kantoKnown=okW and type(Weather)=="table" and not (okE and E~=nil)
      end
      return kantoKnown
    end

    local paintOn=false
    local paintGen=nil -- the game's count of tilesets loaded, when the night colours were last chosen
    mod.hooks:wrap("editor.gen3.daynight.world",function(proceed,self,...)
      local canvas=self and self.worldCanvas
      local wasTinting=false
      local battle=Battle and Battle.isActive and Battle.isActive()
      local out=not battle and outdoors()
      if daynight.paint and #daynight.paint>0 and not battle then
        tint()
        local want=out and period=="night"
        if want then
          -- Tilesets load as they are needed. A night colour must not be a colour any tileset in memory
          -- uses, or that tileset's own pixels would stay bright at night; so when another tileset has
          -- been loaded, the night pixels come off and the colours are chosen again.
          local gen=T._gen
          if paintColours and gen~=paintGen then
            nightPixels(false)
            paintColours,lit,litReady=nil,{},false
            litVersion=litVersion+1
            paintOn=false
          end
          resolveLit();resolvePaint()
          paintGen=gen
        end
        -- once a second, settle the night pixels
        if want~=paintOn or last~=(self._dnPaintCheck or 0) then
          self._dnPaintCheck=last
          nightPixels(want)
          paintOn=want
        end
      end
      -- Border tiles change over at once while a season look is on
      local function borderFade(snap)
        local okFV,FV=pcall(require,"src.core.game3.field_view")
        if not (okFV and type(FV)=="table" and tonumber(FV.VOID_FADE_FRAMES)) then return end
        if FV.VOID_FADE_FRAMES~=1 then voidFade=FV.VOID_FADE_FRAMES end
        local want=snap and 1 or voidFade
        if want and FV.VOID_FADE_FRAMES~=want then FV.VOID_FADE_FRAMES=want end
      end
      if canvas and not failed and out then
        local r,g,b=tint()
        local look=seasonLook()
        borderFade(look~=nil)
        -- harsh sun on FireRed / LeafGreen is softened
        local gain=1
        if kantoGame() and harshSun() then gain=seCore.KANTO_SUN end
        gain=gain*glare -- no glare from a sun that is down
        if r<0.999 or g<0.999 or b<0.999 or look or gain<1 then
          wasTinting=true
          if not shader then
            local ok,sh=pcall(love.graphics.newShader,dnCore.GAME_SHADER)
            if ok then shader=sh else failed=true end
          end
          if shader then
            resolveLit()
            local w,h=canvas:getDimensions()
            if not scratch or scratch:getWidth()~=w or scratch:getHeight()~=h then
              if scratch and scratch.release then scratch:release() end
              scratch=love.graphics.newCanvas(w,h,{dpiscale=1})
              scratch:setFilter("nearest","nearest")
            end
            love.graphics.push("all")
            love.graphics.origin()
            love.graphics.setScissor()
            love.graphics.setColor(1,1,1,1)
            love.graphics.setBlendMode("replace")
            love.graphics.setCanvas(scratch)
            shader:send("tint",{r,g,b})
            if litCount~=#lit or litSeen~=litVersion or not litImage then
              litSeen=litVersion
              -- the lit colours as a lookup picture
              local data=love.image.newImageData(1024,32)
              for _,c in ipairs(lit) do data:setPixel(c[1]+c[2]*32,c[3],1,1,1,1) end
              if litImage and litImage.release then litImage:release() end
              litImage=love.graphics.newImage(data)
              litImage:setFilter("nearest","nearest")
              litCount=#lit
            end
            shader:send("litTex",litImage)
            local useKey=pre and preFrame==frameNo and pre:getWidth()==w and pre:getHeight()==h
            local useMask=mask and maskFrame==frameNo and mask:getWidth()==w and mask:getHeight()==h
            pcall(function()
              shader:send("useKey",useKey and 1 or 0)
              shader:send("useMask",useMask and 1 or 0)
              shader:send("useSeason",look and 1 or 0)
              shader:send("weatherGain",gain)
              local snowy=look and seasonFor=="winter"
              shader:send("useSnow",snowy and 1 or 0)
              local okFV,FV=pcall(require,"src.core.game3.field_view")
              if not okFV or type(FV)~="table" then FV=nil end
              local cx,cy=FV and FV._lastCamX,FV and FV._lastCamY
              local mImg,mW,mH
              if snowy then
                local game=GameRuntime and GameRuntime._game
                local at=FV and FV._voidMapDef -- the map this frame was drawn from
                if type(at)~="table" then
                  local id=(game and game.currentMap) or (Map and Map.current)
                  at=game and game.data and game.data.maps and game.data.maps[id]
                end
                mImg,mW,mH=floorMask(at,math.ceil(math.max(w,h)/32)+1)
                local e=mImg and maskEdge or 0
                shader:send("camPos",{(tonumber(cx) or 0)+e,(tonumber(cy) or 0)+e})
              end
              if mImg then
                shader:send("floorMask",mImg)
                shader:send("floorSize",{mW,mH})
                shader:send("floorScale",maskS)
              else
                shader:send("floorSize",{0,0})
              end
              if useKey then shader:send("keyTex",pre) end
              if useMask then shader:send("maskTex",mask) end
              if look then shader:send("seasonTex",look) end
            end)
            love.graphics.setShader(shader)
            love.graphics.draw(canvas,0,0)
            love.graphics.setShader()
            love.graphics.setCanvas(canvas)
            love.graphics.draw(scratch,0,0)
            love.graphics.pop()
          end
        end
      end
      tinting=wasTinting
      frameNo=frameNo+1
      return proceed(self,...)
    end)
  end,-150)
]=]
end
