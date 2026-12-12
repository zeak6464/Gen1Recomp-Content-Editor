local root=assert(os.getenv("POKEPORT_RECOMP"))
package.path="tools/content-editor/?.lua;tools/save-editor/?.lua;"..root.."/?.lua;"..package.path
love=love or {filesystem={getDirectoryItems=function() return {} end,read=function(path) local f=io.open(path,"rb");if not f then return end;local s=f:read("*a");f:close();return s end}}
-- Text wrapping normally needs extracted ROM fonts.
package.loaded["src.ui.game3.frlg_font"]={measure=function(str) return #str*6 end}
local V,Writer=require("VisualEvent"),require("ModWriter")
local Version=require("src.core.GameVersion")
for _,version in ipairs({"red","blue","yellow","gold","silver","crystal","firered","leafgreen","ruby","sapphire","emerald"}) do
  Version.set(version)
  local gen=Version.generation()
  local p={id="story",game=version}
  local S={version=version,project=p,data={items={POTION={index=13}}}}
  local gift=V.template(S,"gift")[1]
  local flag=gift.switch
  local question=V.make(S,"ask")
  question.yes={gift}
  local flow={question,{kind="text",text="Bye!"}}
  local steps={{kind="visual_event",flow=flow}}
  local other=assert(V.newSwitch(S,"Gift received"))
  assert(other~=flag and p.eventSwitches[tostring(other)]=="Gift received 2")
  V.setSwitch(gift,other);assert(gift.no[2].switch==other)
  V.setSwitch(gift,flag);assert(gift.no[2].switch==flag)
  p.eventSwitches[tostring(flag)]="Received potion"
  assert(V.label(S,gift):find("Received potion",1,true))
  local answer,accept,attempts,shown=false,false,0,{}
  local function give() attempts=attempts+1;return accept end
  local run,has
  if gen==1 then
    p.talkScripts={NPC={steps=steps}}
    require("State").rebuildEventFlags(p);assert(p.eventFlags[flag])
    local rows=Writer.stepsToRows(p,steps)
    local Runner=require("src.script.ScriptRunner")
    assert(#Runner.validate(rows)==0)
    local game={save={flags={}},data={commands={
      show_text=function(_,text) shown[#shown+1]=text end,
      ask=function(ctx) ctx.lastCheck=answer end,
      give_item=function() if not give() then return math.huge end end}}}
    run=function() Runner.new(game):run(rows) end
    has=function() return game.save.flags[flag] end
  elseif gen==2 then
    local talk=require("Gen2Talk")
    local cloned=talk.copySteps(steps)
    assert(cloned[1].flow[1].yes[1]~=gift)
    p.scriptSteps={NPC={steps=steps}}
    local source=Writer.emitMain(p,S.data)
    local data={}
    assert(loadstring(source))()({generation=2,events={on=function(_,event,fn)
      if event=="mods.loaded" then fn({data=data}) end
    end}})
    local rows=assert(data.gen2Scripts.NPC)
    local events=require("src.world.gen2.Events").new()
    local vm=require("src.script.gen2.Vm").new({NPC=rows},{},events,{
      giveItem=give,yesorno=function(done) done(answer) end,
      showText=function(text,done) shown[#shown+1]=text;done() end})
    run=function() assert(vm:start("NPC")) end
    has=function() return events:get(flag) end
  else
    local scripts,text={},{}
    local function registry(t) return {override=function(_,k,v) t[k]=v end} end
    p.gen3={map_scripts={NPC={{op="nop",flow=flow},{op="end"}}}}
    local saved=assert(loadstring(Writer.serializeProject(p)))()
    assert(saved.eventSwitches[tostring(flag)]=="Received potion")
    local preview=require("Gen3CutscenePreview")
    local player=preview.new(saved.gen3.map_scripts.NPC,{})
    for i=1,100 do
      preview.step(player)
      if player.prompt then preview.answer(player,player.prompt.kind=="choice") end
      if player.done then break end
    end
    assert(player.done and player.flags[flag] and #player.warnings==0)
    local source=require("Gen3").emit(saved,Writer.encodeLua)
    assert(p.gen3.map_scripts.NPC[1].flow==flow)
    assert(loadstring(source))()({generation=3,content={map_scripts=registry(scripts),text=registry(text)},
      hooks={wrap=function() end},events={on=function() end}})
    local Flags=require("src.core.game3.scripting.flags")
    local store=Flags.newStore()
    local function message(t) shown[#shown+1]=t end
    local a=require("src.core.game3.scripting.adapters").stub({onMessage=message,openMessageStay=message})
    a.modifyItem=give;a.askYesNo=function(done) done(answer) end
    local vm=require("src.core.game3.scripting.vm").new({store=store,scripts=scripts,text=text,adapters=a})
    run=function()
      assert(vm:startTalk("NPC",1,1))
      for i=1,200 do vm:tick();if not vm:isRunning() then return end end
      error("script did not return")
    end
    has=function() return Flags.getFlag(store,nil,flag) end
  end
  run();assert(attempts==0 and not has(),version)
  answer=true;run();assert(attempts==1 and not has(),version)
  accept=true;run();assert(attempts==2 and has(),version)
  shown={};run();assert(attempts==2 and has() and #shown>=2,version)
end
print("PASS visual events across 11 versions")
