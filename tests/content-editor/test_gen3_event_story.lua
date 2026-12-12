local runtime=assert(os.getenv("POKEPORT_RECOMP"))
package.path="tools/content-editor/?.lua;"..runtime.."/?.lua;"..package.path
require("src.core.GameVersion").set("firered")
local Story=require("Gen3EventStory")
local A=require("Gen3EventActions")
local D=require("Gen3Dialog")
local encode=require("ModWriter").encodeLua
local S={project={id="story",gen3={map_scripts={}},text={}},data={text={hello=D.encode("Hello there"),question=D.encode("Coming along?")}}}
local catalog={root={{op="checkflag",flag=2},{op="goto_if",cond=1,target="branch"},
  {op="message",ptr="hello"},{op="end"},{op="message",ptr="question"}},
  branch={{op="loadword",dest=0,value="question",[2]="question"},{op="callstd",std=5},{op="return"}},
  loop={{op="goto",target="loop"}},missing={{op="call",target="absent"}}}
local before=encode(catalog)
local rows=Story.rows(S,"root",catalog)
assert(rows[1].label=="If saved switch 2 is ON")
assert(rows[2].text=="Coming along?" and rows[2].depth==1 and rows[2].script=="branch")
assert(rows[2].label=="Ask the player: Yes / No")
assert(rows[3].label=="Otherwise, continue below" and rows[4].text=="Hello there" and #rows==4)
assert(rows[2].inputs==nil and rows[4].inputs==nil,"Dialogue pointers must not become action input lists")
-- Numeric ROM pointers and string mod IDs both return a second value from text().
S.data.text[0x8123456]=D.encode("Native dialogue")
catalog.numeric={{op="message",ptr=0x8123456},{op="loadword",dest=0,value=0x8123456},
  {op="callstd",std=2},{op="end"}}
local numeric=Story.rows(S,"numeric",catalog)
assert(#numeric==2)
for _,row in ipairs(numeric) do
  assert(row.text=="Native dialogue" and row.inputs==nil,"Numeric text pointers must stay out of action inputs")
end
catalog.numeric=nil
-- Exercise the same command creation used by Add action > Show dialogue.
catalog.added=A.create(S,"text")
local added=Story.rows(S,"added",catalog)
assert(#added==1 and added[1].label=="Show dialogue" and added[1].text~=nil)
assert(added[1].inputs==nil,"New dialogue must open the text editor, not action inputs")
catalog.added=nil
assert(Story.rows(S,"loop",catalog)[1].label=="Repeat earlier behavior")
assert(Story.rows(S,"missing",catalog)[1].label:find("unavailable"))
assert(encode(catalog)==before,"Reading must preserve native scripts")
S.project.gen3.map_scripts.branch=require("src.mods.Merge").deepCopy(catalog.branch)
A.setText(S,S.project.gen3.map_scripts.branch[1],"Changed question")
assert(Story.rows(S,"root",catalog)[2].text=="Changed question")
assert(encode(catalog)==before,"Editing a branch must preserve its original")
local pickup={{op="setorcopyvar",[1]=0x8000,[2]=85},{op="setorcopyvar",[1]=0x8001,[2]=1},{op="callstd",std=1},{op="end"}}
local found=assert(Story.itemPickup(pickup));assert(found.item==85 and found.quantity==1 and found.first==1)
S.data.items={ITEM_MAX_REPEL={index=85}}
catalog.pickup=pickup
local itemRows=Story.rows(S,"pickup",catalog)
assert(#itemRows==1 and itemRows[1].kind=="item" and itemRows[1].label=="Pick up MAX REPEL")
catalog.reward={{op="setorcopyvar",[1]=0x8000,[2]=85},{op="setorcopyvar",[1]=0x8001,[2]=2},{op="callstd",std=0},{op="setflag",flag=2304},{op="end"}}
local rewardRows=Story.rows(S,"reward",catalog)
assert(rewardRows[1].label=="Give the player 2 × MAX REPEL" and not rewardRows[1].pickup)
assert(rewardRows[2].kind=="switch" and rewardRows[2].enabled and rewardRows[2].flag==2304)
local app={markDirty=function() end}
catalog.guided={{op="lock"},{op="release"},{op="end"}}
assert(Story.add(S,"guided",catalog,app,"text")==2)
assert(Story.add(S,"guided",catalog,app,"wait")==6)
local guided=S.project.gen3.map_scripts.guided
local visible=Story.rows(S,"guided",catalog)
assert(#visible==2 and visible[2].label=="Wait 1 second")
local text=Story.actionRange(guided,visible[1],"guided")
local wait=Story.actionRange(guided,visible[2],"guided")
assert(text.first==2 and text.last==5 and wait.first==6)
A.edit(guided,{text,wait},2,"up")
assert(guided[2].op=="delay" and guided[3].op=="message" and guided[7].op=="release")
assert(#catalog.guided==3 and not Story.actionRange(guided,rows[2],"guided"))
catalog.link={{op="goto",target="branch"},{op="end"}}
assert(Story.add(S,"link",catalog,app,"wait")==1,"Don't append an unreachable action")
catalog.prepared={{op="loadword",dest=0,value="hello"},{op="clearflag",flag=2307}}
local prepared=Story.rows(S,"prepared",catalog)
assert(#prepared==2 and prepared[1].text=="Hello there" and prepared[2].kind=="switch")
catalog.prepared[1].value="unresolved"
assert(Story.rows(S,"prepared",catalog)[1].kind=="stored_data")
catalog.picture={{op="end"}}
assert(Story.add(S,"picture",catalog,app,"artwork")==1)
assert(Story.add(S,"picture",catalog,app,"text")==5)
local pictures=Story.rows(S,"picture",catalog)
assert(#pictures==2 and pictures[1].kind=="artwork" and pictures[2].text=="Hello!")
local steps=S.project.gen3.map_scripts.picture
assert(Story.actionRange(steps,pictures[1],"picture").last==4)
local preview=require("Gen3CutscenePreview")
local player=preview.new(steps,{},function(row) return A.text(S,row) end)
preview.step(player)
assert(player.artwork and player.artwork.fit=="fill")
preview.step(player);preview.step(player);preview.step(player)
assert(not player.artwork)
print("PASS: branch expansion, dialogue ownership, yes/no, terminal flow, cycles, missing links and read-only browsing")
