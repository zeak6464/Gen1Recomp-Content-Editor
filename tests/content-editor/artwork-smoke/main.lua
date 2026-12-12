-- Run with EDITOR_TEST_ROOT and POKEPORT_RECOMP set to absolute paths.
local root=assert(os.getenv("EDITOR_TEST_ROOT")):gsub("\\","/")
local runtime=assert(os.getenv("POKEPORT_RECOMP")):gsub("\\","/")
package.path=root.."/tools/content-editor/?.lua;"..root.."/tools/content-editor/panels/?.lua;"..
  root.."/tools/save-editor/?.lua;"..runtime.."/?.lua;"..package.path
love.errorhandler=function(err) print(debug.traceback(err));return function() return 1 end end
function love.load()
  local ffi=require("ffi")
  ffi.cdef("int PHYSFS_mount(const char*, const char*, int);")
  local lib=ffi.os=="Windows" and ffi.load(root.."/love/love.dll") or ffi.C
  assert(lib.PHYSFS_mount(root,"",1)~=0)
  assert(lib.PHYSFS_mount(runtime,"",1)~=0)
  local cache=os.getenv("ARTWORK_TEST_CACHE")
  if cache then assert(lib.PHYSFS_mount(cache:gsub("\\","/"),"",1)~=0) end
  local Version=require("src.core.GameVersion")
  local Runtime=require("src.mods.Runtime")
  local Writer=require("ModWriter")
  local image=love.image.newImageData(12,4)
  image:mapPixel(function() return 1,0,0,1 end)
  image:encode("png","sample.png")
  local function import(version)
    Version.set(version)
    local K,IO=require("Kit"),require("ModIO")
    local S={project={id="illustrated",game=version},version=version,data={},path=love.filesystem.getSaveDirectory()}
    local spec={kind="show_image",text="",path=""}
    local button,choose=K.button,IO.chooseFile
    K.button=function(_,_,_,_,label) return label=="Import PNG" end
    IO.chooseFile=function() return S.path.."/sample.png" end
    K.layout(1360,860);K.beginFrame(0,0,false,0)
    local dirty=false
    require("EventArtwork").draw(S,"art",spec,20,20,680,function() dirty=true end)
    K.endFrame()
    K.button,IO.chooseFile=button,choose
    assert(dirty and spec.path:match("^assets/") and love.filesystem.getInfo(spec.path),S.status)
    return spec.path
  end
  local paths={import("red"),import("gold"),import("firered")}
  local function run(version,caption,fit,visual)
    Version.set(version)
    require("src.import.CacheFs").prefix=Version.cachePrefix()
    local gen=Version.generation()
    if gen<3 then
      local font=require("src.import.CacheFs").loadActive("data/generated/font.lua")
      if font then require("src.render.Font").load({font=font}) end
    end
    if gen==3 then
      local chrome=require("src.ui.game3.chrome")
      chrome._originalFrame=chrome._originalFrame or chrome.dialogueFrame
      -- The artwork test can also run without extracted frame graphics.
      chrome.dialogueFrame=chrome._originalFrame
      if not require("src.import.CacheFs").readActive("data/generated/gba/chrome/manifest.lua") then
        chrome.dialogueFrame=function() end
      end
    end
    local art={kind="show_image",path=paths[gen],fit=fit,text=caption,fade=fit=="stretch"}
    local clock=love.timer.getTime
    local now=1
    love.timer.getTime=function() return now end
    local p={id="illustrated",game=version}
    local hooks=require("src.mods.Hooks").new()
    Runtime.hooks=hooks
    local mod={id=p.id,hooks=hooks,generation=gen,assets={image=function(_,path)
      assert(path==art.path);return love.graphics.newImage(path)
    end}}
    local game={data={text={}},save={generation=gen,version=version,player={name="TEST"}}}
    local box
    game.stack={push=function(_,b) box=b end}
    local scripts,texts,loaded={},{},{}
    local function registry(records)
      local function put(_,key,value) records[key]=value end
      return {register=put,override=put,get=function(_,key) return records[key] end}
    end
    mod.content={map_scripts=registry(scripts),text=registry(texts)}
    mod.events={on=function(_,event,callback)
      if event=="mods.loaded" then loaded[#loaded+1]=callback end
    end}
    local function init()
      local source=Writer.emitMain(p,{})
      assert(source:find("CEArt1|",1,true))
      assert(loadstring(source))()(mod)
      for _,callback in ipairs(loaded) do callback({data=game.data}) end
    end
    local blocks={{kind="art",path=art.path,text=caption,fit=fit,fade=art.fade}}
    local step=visual and {kind="visual_event",flow=blocks} or art
    if gen==1 then
      p.talkScripts={["TEST/NPC"]={steps={step}}}
      init()
      local rows=scripts.TEST.talk.NPC
      assert(Writer.rowsToSteps(rows)[1].path==art.path)
      local Runner=require("src.script.ScriptRunner")
      assert(#Runner.validate(rows)==0)
      Runner.new(game):run(rows)
    elseif gen==2 then
      local Talk=require("Gen2Talk")
      local greeting=Talk.stepsToCmds({project={id=p.id},data=game.data},"NPC",
        {{kind="show_text",text="Welcome",jumptext=true},art})
      assert(greeting[1].op=="faceplayer" and greeting[2].op=="writetext" and greeting[4].op=="rawtext")
      local rows=Talk.stepsToCmds({project=p,data=game.data},"NPC",{step})
      assert(Talk.cmdsToSteps(rows)[1].path==art.path)
      p.scripts={NPC=rows}
      init()
      local vm=require("src.script.gen2.Vm").new(game.data.gen2Scripts,{},nil,{showText=function(text)
        box=require("src.render.TextBox").new(game,text)
      end})
      assert(vm:start("NPC"))
    else
      local rows=require("Gen3EventActions").create({project=p},"artwork")
      rows[1].artwork=art
      if visual then rows={{op="nop",flow=blocks}} end
      rows[#rows+1]={op="end"}
      p.gen3={map_scripts={NPC=rows}}
      init()
      local script=assert(scripts.NPC)
      assert(not script[1].artwork and (visual or rows[1].artwork==art))
      local msg=require("src.ui.game3.message")
      local vm=require("src.core.game3.scripting.vm").new({
        store=require("src.core.game3.scripting.flags").newStore(),scripts=scripts,text=texts,
        adapters=require("src.core.game3.scripting.adapters").stub({openMessageStay=function(text)
          msg.showStay(text,{speed=0});box=msg
        end})})
      assert(vm:startTalk("NPC",1,1))
      for _=1,10 do vm:tick();if box then break end end
      assert(box and not msg.currentPage():find("CEArt1",1,true))
      if caption~="" then assert(msg.currentPage()==caption,msg.currentPage()) end
    end
    assert(box,"no dialogue")
    local w,h=640,360
    local canvas=love.graphics.newCanvas(w,h)
    local function render(b)
      love.graphics.setCanvas(canvas);love.graphics.clear(0,0,1,1)
      if b then b:draw() end
      Runtime.call("render.hud",function() end,game,{width=w,height=h})
      love.graphics.setCanvas()
      return canvas:newImageData()
    end
    if art.fade then assert(render(box):getPixel(0,0)<.01) end
    now=now+0.3
    local pixels=render(box)
    assert(pixels:getPixel(w/2,h/3)>.95,"missing artwork")
    assert((pixels:getPixel(0,0)>.95)==(fit~="fit"),"scaling")
    if gen==3 then box.close() end
    if art.fade then
      render()
      now=now+.125
      local half=render():getPixel(0,0)
      assert(half>.4 and half<.6,"fade out")
      now=now+.2
      assert(render():getPixel(0,0)<.01,"picture should be gone")
    end
    if gen==3 then box.show("Normal",{speed=0})
    else box=require("src.render.TextBox").new(game,"Normal") end
    local _,_,blue=render(box):getPixel(0,0)
    assert(blue>.95,"artwork leaked")
    if gen==3 then box.close() end
    love.timer.getTime=clock
  end
  for _,version in ipairs({"red","blue","yellow","gold","silver","crystal","firered","leafgreen","emerald","ruby","sapphire"}) do
    print("Testing "..version)
    run(version,"Hello!","fill")
    run(version,"Story","fill",true)
    run(version,"","fit")
    run(version,"","stretch")
  end
  for _,path in ipairs(paths) do love.filesystem.remove(path) end
  love.filesystem.remove("sample.png")
  print("PASS: all versions")
  love.event.quit()
end
