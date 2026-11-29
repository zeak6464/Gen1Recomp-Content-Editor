-- Dynamic weather: the game side

return function(data, encode)
  local function read(name)
    return assert(love.filesystem.read("tools/content-editor/" .. name), name .. " missing")
  end
  return "  local weather=" .. encode(data) .. "\n"
    .. "  local wxCore=(function()\n" .. read("Gen3WeatherCore.lua") .. "\n  end)()\n"
    .. "  wxCore.now=" .. require("Gen3Clock").NOW .. "\n"
    .. "  local seCore=(function()\n" .. read("Gen3SeasonCore.lua") .. "\n  end)()\n"
    .. [=[
  mod.events:on("game.ready",function()
    local okW,Weather=pcall(require,"src.core.game3.weather")
    local okF,FieldWeather=pcall(require,"src.core.game3.field_weather")
    if not (okW and okF and type(Weather)=="table" and type(FieldWeather)=="table"
        and type(Weather.apply)=="function" and type(FieldWeather.update)=="function") then return end
    local Runtime=require("src.mods.Runtime")
    local function try(name)
      local ok,m=pcall(require,name)
      return ok and type(m)=="table" and m or nil
    end
    local GameRuntime=try("src.core.game3.runtime")
    local Map=try("src.core.game3.map")
    local Battle=try("src.core.game3.battle")
    local Field=try("src.core.game3.field")
    local NOTICE_FILE="weather_notice_off.txt"
    local test=type(weather.test)=="table" and weather.test or {}
    if test.askAgain then pcall(function() mod.cache:delete(NOTICE_FILE) end) end
    local WX="data/generated/gba/weather/"

    -- Ruby, Sapphire, Emerald: the game's own weather engine
    local native=false
    do
      local ok,E=pcall(function() return Weather.rseEngine and Weather.rseEngine() end)
      native=ok and E~=nil
    end

    -- FireRed, LeafGreen: the player's Ruby / Sapphire / Emerald import
    local function findImport()
      local CacheFs,GV,Contract=try("src.import.CacheFs"),try("src.core.GameVersion"),try("src.import.CacheContract")
      if not (CacheFs and GV and Contract and CacheFs.readAt) then return nil end
      for _,game in ipairs({"emerald","ruby","sapphire"}) do
        local ok,prefix=pcall(function()
          local prefix=GV.cachePrefix(game)
          local format=(Contract.VERSION_FORMAT or {})[game]
          local marker=CacheFs.readAt(prefix.."rom-cache.complete")
          if type(prefix)~="string" or type(format)~="string" or type(marker)~="string"
              or marker:sub(1,#format)~=format then return nil end
          local sha=marker:sub(#format+1):match("^(%x+)")
          if not sha then return nil end
          for _,rev in ipairs(GV.revisions(game)) do
            if rev.sha1==sha:lower() then
              local manifest=CacheFs.readAt(prefix..WX.."manifest.lua")
              if type(manifest)=="string" and manifest:find("rse",1,true) then return prefix end
            end
          end
          return nil
        end)
        if ok and prefix then return prefix,game end
      end
    end

    local engine,importPrefix
    if not native and not test.noImport then
      importPrefix=findImport()
      if importPrefix then
        local E=try("src.core.game3.field_weather_rse")
        if E and E.update and E.draw and E.drawBelow and E.setNextWeather and E.setCurrentAndNextWeather
            and E.restart and E.isStarted and E.readyForInit and E.getCurrentWeather then engine=E end
      end
    end
    local active=native or engine~=nil

    local function wrapFn(tbl,name,key,fn)
      if type(tbl[name])~="function" then return false end
      if not tbl[key] then
        tbl[key]=true
        local original=tbl[name]
        tbl[name]=function(...) return Runtime.call(key,original,...) end
      end
      mod.hooks:wrap(key,fn)
      return true
    end

    -- Maps and groups ---------------------------------------------------------
    local OUTDOOR={[1]=true,[2]=true,[3]=true,[6]=true}
    local groupOf,everywhere={},nil
    for _,g in ipairs(weather.groups or {}) do
      if g.all then everywhere=everywhere or g end
      for _,id in ipairs(g.maps or {}) do groupOf[id]=groupOf[id] or g end
    end
    local function currentMapId()
      local game=GameRuntime and GameRuntime._game
      return (game and game.currentMap) or (Map and Map.current) or nil
    end
    local function defOf(map)
      local game=GameRuntime and GameRuntime._game
      local maps=game and game.data and game.data.maps
      return map~=nil and maps and maps[map] or nil
    end
    -- Story and underwater weather, never replaced
    local STORY={[10]=true,[12]=true,[13]=true,[14]=true,[15]=true}
    -- The weather number a map's group has now, or nil
    local function pickFor(map,header)
      if not active then return nil end
      local def=defOf(map)
      if not def then return nil end
      local kind=tonumber(def.mapType)
      if kind then
        if not OUTDOOR[kind] then return nil end
      elseif def.outdoor~=true then
        return nil
      end
      if STORY[tonumber(header) or 0] then return nil end
      local g=groupOf[map] or everywhere
      if not g then return nil end
      -- DEBUG WEATHER / DEBUG TIME in the game's mod options menu
      local force,hour=test.force,weather.testHour
      local okD,dv=pcall(function() return mod.options:get("debug_weather") end)
      if okD and type(dv)=="string" and dv~="auto" and wxCore.BY_KEY[dv] then force=dv end
      local okH,dh=pcall(function() return mod.options:get("debug_hour") end)
      dh=okH and tonumber(dh)
      if dh and dh>=0 and dh<=23 then hour=math.floor(dh) end
      if force then
        local kind=wxCore.BY_KEY[force]
        return kind and kind.id or nil
      end
      local t=wxCore.now()
      local season=nil
      local se=weather.season -- seasons (Gen3Season), nil when off
      if se then
        local okS,ds=pcall(function() return mod.options:get("debug_season") end)
        if okS and seCore.IS[ds] then season=ds -- DEBUG SEASON
        elseif se.test then season=se.test
        else season=seCore.season(se,t) end
        if se.weather and not weather.seasonNudge then
          weather.seasonNudge=function(odds,k,p) return seCore.weatherOdds(odds,k,se.snow,p) end
          if se.heat then weather.seasonAfter=function(key,k,p,at) return seCore.heatwave(key,k,p,at) end end
        end
      end
      if hour then t.hour,t.min=hour,0 end
      local _,id=wxCore.pick(weather,g,t,season)
      return id
    end
    -- The weather in force, as the game keeps it
    local function currentWeather()
      if native and type(Weather.getSaved)=="function" then
        local ok,w=pcall(Weather.getSaved)
        if ok then return tonumber(w) end
      end
      return tonumber(Weather.current)
    end

    -- Setting the weather -------------------------------------------------------
    local smooth=false -- how the weather being set should come in
    local applied={map=nil,id=nil,locked=false}
    wrapFn(Weather,"apply","editor.gen3.weather.apply",function(proceed,id,opts,...)
      local map=currentMapId()
      -- story weather set by a script stays
      local pinned,scripted=false,false
      if native then
        local p=Weather._scriptSaved
        scripted=type(p)=="table" and p.seq==Weather._applySeq and p.map==map
        pinned=scripted and STORY[currentWeather() or 0]==true -- what the script set
      end
      if not pinned then
        local ok,rolled=pcall(pickFor,map,id)
        if ok and rolled then
          id=rolled
          -- drop the script's saved weather
          if scripted then Weather._scriptSaved=nil end
        end
      end
      local seamless=type(opts)=="table" and opts.seamless or nil
      if seamless==nil then
        seamless=not (Field and Field.locked==true) and engine~=nil and engine.isStarted()
      end
      smooth=seamless==true
      local a,b=proceed(id,opts,...)
      smooth=false
      applied.map,applied.locked,applied.id=map,pinned,currentWeather()
      return a,b
    end)

    -- FireRed / LeafGreen
    local function withImport(fn,...)
      local Dataset=try("src.core.game3.dataset")
      local CacheFs=try("src.import.CacheFs")
      if not (Dataset and CacheFs and type(Dataset.cache)=="function") then return fn(...) end
      local real=Dataset.cache
      local proxy={read=function(_,rel)
        if type(rel)=="string" and rel:sub(1,#WX)==WX then return CacheFs.readAt(importPrefix..rel) end
        local cache=real()
        return cache and cache.read and cache:read(rel) or nil
      end}
      Dataset.cache=function() return proxy end
      local ok,a,b=pcall(fn,...)
      Dataset.cache=real
      if not ok then error(a,0) end
      return a,b
    end
    -- Run a piece of the weather engine
    local function run(fn,...)
      if not engine then return false end
      local ok,err=pcall(withImport,fn,...)
      if not ok then
        engine,active=nil,false
        pcall(function() mod.log:warn("dynamic weather stopped: %s",tostring(err)) end)
      end
      return ok
    end
    local function suspended()
      return type(Weather.isSuspended)=="function" and Weather.isSuspended()==true
    end
    if engine then
      local E=engine
      wrapFn(FieldWeather,"setWeather","editor.gen3.weather.set",function(proceed,id,...)
        local out=proceed(id,...)
        id=tonumber(id) or 0
        local gentle=smooth
        run(function()
          if gentle and E.isStarted() then
            E.setNextWeather(id)
          else
            E.restart()
            E.setCurrentAndNextWeather(id)
            E.readyForInit()
          end
        end)
        return out
      end)
      wrapFn(FieldWeather,"getWeather","editor.gen3.weather.get",function(proceed,...)
        if engine then
          local ok,w=pcall(E.getCurrentWeather)
          if ok and w~=nil then return w end
        end
        return proceed(...)
      end)
      wrapFn(FieldWeather,"drawBelow","editor.gen3.weather.below",function(proceed,camX,camY,w,h,...)
        -- No below-the-roofs weather pass on FireRed / LeafGreen
        if engine then return end
        return proceed(camX,camY,w,h,...)
      end)
      wrapFn(FieldWeather,"draw","editor.gen3.weather.draw",function(proceed,camX,camY,w,h,exchange,...)
        if engine and not suspended() then
          -- day and night's picture of the field before the weather
          local snap=FieldWeather["editor.gen3.daynight.snapshot"]
          if snap then pcall(snap) end
          if run(E.draw,camX or 0,camY or 0,w or 240,h or 160,exchange) then return end
        end
        if engine then return end
        return proceed(camX,camY,w,h,exchange,...)
      end)
    end

    -- Cloud shadows ---------------------------------------------------------------
    if active then
      local shadow,shadowQuad
      local function shadowImage()
        if shadow~=nil then return shadow end
        shadow=false
        local ok,img=pcall(function()
          local N=256
          local blobs={}
          local seed=12345
          local function rnd() seed=(seed*48271+11)%2147483647 return seed/2147483647 end
          for i=1,9 do blobs[i]={rnd()*N,rnd()*N,34+rnd()*38,16+rnd()*16} end
          local data=love.image.newImageData(N,N)
          data:mapPixel(function(x,y)
            local v=0
            for _,b in ipairs(blobs) do
              local dx=math.abs(x-b[1]); if dx>N/2 then dx=N-dx end
              local dy=math.abs(y-b[2]); if dy>N/2 then dy=N-dy end
              local d=(dx/b[3])^2+(dy/b[4])^2
              if d<1 then v=math.max(v,1-d) end
            end
            -- two flat steps
            local a=(v>0.45 and 0.24) or (v>0.12 and 0.13) or 0
            return 0.04,0.06,0.20,a
          end)
          local im=love.graphics.newImage(data)
          im:setFilter("nearest","nearest")
          im:setWrap("repeat","repeat")
          return im
        end)
        if ok and img then shadow=img end
        return shadow
      end
      wrapFn(FieldWeather,"draw","editor.gen3.weather.shadows",function(proceed,camX,camY,w,h,...)
        local out=proceed(camX,camY,w,h,...)
        if not active or suspended() then return out end
        local okW,id=pcall(FieldWeather.getWeather)
        if not okW or tonumber(id)~=1 then return out end
        local img=shadowImage()
        if not img then return out end
        pcall(function()
          w,h=w or 240,h or 160
          local t=love.timer.getTime()
          local ox=math.floor((camX or 0)+t*5)%256
          local oy=math.floor((camY or 0)+t*1.5)%256
          if not shadowQuad then shadowQuad=love.graphics.newQuad(0,0,w,h,256,256) end
          shadowQuad:setViewport(ox,oy,w,h,256,256)
          love.graphics.push("all")
          love.graphics.setShader()
          love.graphics.setBlendMode("alpha")
          love.graphics.setColor(1,1,1,1)
          love.graphics.draw(img,shadowQuad,0,0)
          love.graphics.pop()
        end)
        return out
      end)
    end

    -- The message for players without the art -----------------------------------
    local notice={pending=false,at=0}
    local function noticeOff()
      local ok,off=pcall(function() return mod.cache:exists(NOTICE_FILE) end)
      return ok and off==true
    end
    local function arm()
      notice.pending=not active and not native and weather.notice~=false and not notice.shown and not noticeOff()
      notice.at=love.timer.getTime()
    end
    mod.events:on("save.loaded",arm)
    mod.events:on("save.created",arm)
    local function showNotice()
      if love.timer.getTime()-notice.at<2 then return end
      local Message,Choice=try("src.ui.game3.message"),try("src.ui.game3.choice")
      if not (Message and Choice and Message.show and Message.close and Choice.yesNo) then notice.pending=false return end
      if Message.isOpen and Message.isOpen() then return end
      notice.pending,notice.shown=false,true
      local text=weather.noticeText or {}
      pcall(function()
        Message.show(tostring(text[1] or ""),function()
          Message.show(tostring(text[2] or ""),function()
            Message.show(tostring(text[3] or ""),function()
              Choice.yesNo(function(yes)
                if not yes then pcall(function() mod.cache:write(NOTICE_FILE,"1") end) end
                Message.close()
              end)
            end)
          end)
        end)
      end)
    end

    -- Once a second ---------------------------------------------------------------
    local function busy()
      if Battle and Battle.isActive and Battle.isActive() then return true end
      if Field and Field.locked==true then return true end
      local okB,b=pcall(function() return GameRuntime and GameRuntime.uiBusy and GameRuntime.uiBusy() end)
      if not okB or b then return true end
      local Space=try("src.core.game3.scripting.space")
      if Space and Space.vm and Space.vm.isRunning then
        local okR,r=pcall(function() return Space.vm:isRunning() end)
        if not okR or r then return true end
      end
      return false
    end
    -- Weather sounds ---------------------------------------------------------------
    -- Rain sound: keep the loop playing on FireRed / LeafGreen
    local Audio=try("src.core.game3.audio")
    local SEIDS=try("src.core.game3.se_ids")
    local RAIN_SE={[3]="SE_RAIN",[5]="SE_THUNDERSTORM",[13]="SE_DOWNPOUR"}
    local seen={count={},order={}}
    local function isWeatherSe(id)
      id=tonumber(id)
      if not (id and SEIDS) then return false end
      for _,n in ipairs({"SE_RAIN","SE_RAIN_STOP","SE_THUNDERSTORM","SE_THUNDERSTORM_STOP","SE_DOWNPOUR","SE_DOWNPOUR_STOP","SE_THUNDER","SE_THUNDER2"}) do
        if SEIDS[n]==id then return true end
      end
      return false
    end
    if Audio then
      wrapFn(Audio,"playSe","editor.gen3.weather.se",function(proceed,id,...)
        if not isWeatherSe(id) then return proceed(id,...) end
        local ok,res=pcall(proceed,id,...)
        local k=tostring(id)
        if not seen.count[k] then seen.count[k]=0;seen.order[#seen.order+1]=k end
        seen.count[k]=seen.count[k]+1
        seen.lastOk,seen.lastRes=ok,res
        if not ok then seen.err=tostring(res);error(res,0) end
        return res
      end)
    end
    -- Thunder: the rain loop doesn't count as a sound playing
    if Audio and engine then
      local loopIds={}
      for _,n in ipairs({"SE_RAIN","SE_THUNDERSTORM","SE_DOWNPOUR"}) do
        if SEIDS and SEIDS[n] then loopIds[tonumber(SEIDS[n])]=true end
      end
      wrapFn(Audio,"isSePlaying","editor.gen3.weather.seplaying",function(proceed,id,...)
        if id~=nil or type(Audio._seSources)~="table" then return proceed(id,...) end
        local any=false
        for _,src in ipairs(Audio._seSources) do
          local meta=Audio._seMeta and Audio._seMeta[src]
          local rain=meta and tonumber(meta.player)==3 and loopIds[tonumber(meta.id)]
          if not rain then
            local ok,p=pcall(function() return src:isPlaying() end)
            if ok and p then any=true break end
          end
        end
        if not any then return false end
        return proceed(id,...)
      end)
    end
    local function specialPlaying()
      if not (Audio and Audio.isSpecialSePlaying) then return nil end
      local ok,v=pcall(Audio.isSpecialSePlaying)
      if ok then return v==true end
      return nil
    end
    local function keepRainSound()
      if not (engine and Audio and SEIDS and Audio.playSe) then return end
      local id=tonumber(currentWeather())
      local name=id and RAIN_SE[id]
      if not name then return end
      local okE,now=pcall(engine.getCurrentWeather)
      if not okE or tonumber(now)~=id then return end -- still changing over
      if specialPlaying()~=false then return end
      local se=SEIDS[name]
      if se then seen.rearmed=(seen.rearmed or 0)+1;pcall(Audio.playSe,se) end
    end
    local soundInfoShown=false
    local function soundInfo()
      local okO,on=pcall(function() return mod.options:get("debug_sound") end)
      on=okO and on==true
      if not on then soundInfoShown=false return false end
      if soundInfoShown then return false end
      local Message=try("src.ui.game3.message")
      if not (Message and Message.show and Message.close) then return false end
      if Message.isOpen and Message.isOpen() then return true end
      soundInfoShown=true
      local asked={}
      for _,k in ipairs(seen.order) do asked[#asked+1]=k.."x"..seen.count[k] end
      local sp=specialPlaying()
      local lines={
        "WEATHER "..tostring(currentWeather()).." ENGINE "..tostring(engine and select(2,pcall(engine.getCurrentWeather)) or "OWN").."\nRAIN SE "..tostring(SEIDS and SEIDS.SE_RAIN).." STORM "..tostring(SEIDS and SEIDS.SE_THUNDERSTORM),
        "ASKED "..(#asked>0 and table.concat(asked," ") or "NOTHING").."\nPUT BACK "..tostring(seen.rearmed or 0),
        "LAST OK "..tostring(seen.lastOk).." RESULT "..tostring(seen.lastRes).."\nLOOP PLAYING "..tostring(sp).." SOUNDS "..tostring(Audio and Audio._seSources and #Audio._seSources),
      }
      if seen.err then
        local e=seen.err:gsub("[^%w%p ]"," ")
        lines[#lines+1]="ERROR "..e:sub(1,24).."\n"..e:sub(25,54)
        if #e>54 then lines[#lines+1]=e:sub(55,84).."\n"..e:sub(85,114) end
      end
      local i=0
      local function nextBox()
        i=i+1
        if lines[i] then Message.show(lines[i],nextBox) else Message.close() end
      end
      pcall(nextBox)
      return true
    end

    local lastCheck=-10
    local function tick()
      local now=love.timer.getTime()
      if now-lastCheck<1 then return end
      lastCheck=now
      if not (notice.pending or active) or busy() then return end
      if notice.pending then return showNotice() end
      if soundInfo() then return end
      pcall(keepRainSound)
      local map=currentMapId()
      if map==nil or map~=applied.map or applied.locked then return end
      local def=defOf(map)
      local header=def and def.weather
      if header==nil then return end
      local want=pickFor(map,header) or tonumber(header)
      if want==nil or want==applied.id then return end
      if currentWeather()~=applied.id then return end -- a script changed it: left alone
      pcall(Weather.apply,header,{seamless=true})
    end
    -- Snow: keep the flakes coming
    -- The game pins its snowflakes to the ground, so they slide across the screen as the view moves:
    -- running down pushed every flake off the top (none came back until you stopped), and running up or
    -- sideways dragged them along. Rain is drawn on the screen and never does this. While it snows the
    -- view's movement is kept from the flakes, so they fall the same whether you stand, walk or run.
    local heldEngine
    local function holdFlakes(E)
      if heldEngine==E then return end
      heldEngine=E
      wrapFn(E,"setCamera","editor.gen3.weather.snowcam",function(proceed,camX,camY,...)
        local st=E.state
        if type(st)=="table" and tonumber(st.currWeather)==4 and st.lastCamX~=nil then
          st.lastCamX,st.lastCamY=math.floor(tonumber(camX) or 0),math.floor(tonumber(camY) or 0)
          return
        end
        return proceed(camX,camY,...)
      end)
    end
    local function keepSnowing()
      local E=engine
      if not E and native then
        local ok,e=pcall(Weather.rseEngine)
        E=ok and e or nil
      end
      local st=E and E.state
      if type(st)~="table" then return end
      holdFlakes(E)
      if tonumber(st.currWeather)~=4 or suspended() then return end
      st.snowflakeTimer=(tonumber(st.snowflakeTimer) or 0)+1
    end
    wrapFn(FieldWeather,"update","editor.gen3.weather.update",function(proceed,dt,...)
      local out
      if engine then
        if not suspended() then run(engine.update) end
      else
        out=proceed(dt,...)
      end
      pcall(keepSnowing)
      pcall(tick)
      return out
    end)
  end,-140)
]=]
end
