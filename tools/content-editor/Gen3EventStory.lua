-- A bounded, read-only expansion of control flow. Each text row retains its source.
local M={}
local A=require("Gen3EventActions")
local Inputs=require("Gen3ActionInputs")
local quiet={lock=true,lockall=true,release=true,releaseall=true,waitmessage=true,
  waitbuttonpress=true,closemessage=true,waitmovement=true}
local labels={faceplayer="Turn toward the player",playse="Play a sound",playfanfare="Play a fanfare",
  copyobjectxytoperm="Remember the character's new position"}
local relations={[0]="is less than",[1]="equals",[2]="is greater than",[3]="is at most",[4]="is at least",[5]="does not equal"}
local function speciesIdFor(S,index)
  for _,records in ipairs({(S.project or {}).pokemon or {},(S.data or {}).pokemon or {}}) do
    for id,record in pairs(records) do if type(record)=="table" and record.index==index then return id end end
  end
end
function M.itemAction(steps)
  if type(steps)~="table" then return end
  for i=1,#steps-2 do
    local a,b,c=steps[i],steps[i+1],steps[i+2]
    if a.op=="setorcopyvar" and (a[1] or a.var)==0x8000
      and b.op=="setorcopyvar" and (b[1] or b.var)==0x8001
      and c.op=="callstd" and ((c.std or c[1])==0 or (c.std or c[1])==1) then
      return {first=i,item=tonumber(a[2] or a.value),quantity=tonumber(b[2] or b.value) or 1,
        pickup=(c.std or c[1])==1}
    end
  end
end
function M.itemPickup(steps) local a=M.itemAction(steps);return a and a.pickup and a or nil end
function M.itemName(S,index)
  local id
  for _,bucket in ipairs({(S.project or {}).items or {},(S.data or {}).items or {}}) do
    for key,rec in pairs(bucket) do if type(rec)=="table" and rec.index==index then id=key;break end end
    if id then break end
  end
  if id then return id:gsub("^ITEM_",""):gsub("_"," "),id end
  return "Unknown item "..tostring(index),nil
end
function M.rows(S,id,catalog)
  local out,active={},{}
  local function switch(id)
    return (S.project.eventSwitches or {})[tostring(id)] or tostring(id)
  end
  if S.data._g3StoryMovements==nil then
    local bytes=S.data._gen3Read and S.data._gen3Read("data/generated/gba/scripts/movements.lua")
    S.data._g3StoryMovements=bytes and require("Gen3Decode").decode(bytes,{allowArray=true,allowComments=true,maxBytes=16777216,maxNodes=1000000}) or {}
  end
  local function add(label,depth,script,index,text,inputs)
    out[#out+1]={label=label,depth=depth,script=script,index=index,text=text,inputs=inputs}
  end
  local function walk(key,depth,state)
    if #out>=240 or depth>8 then state.vars={};state.pending=nil;add("More behavior is available in Advanced commands",depth);return end
    if active[key] then state.vars={};state.pending=nil;add("Repeat earlier behavior",depth);return end
    local steps=(((S.project.gen3 or {}).map_scripts or {})[key] or catalog[key])
    if not steps then state.vars={};state.pending=nil;add("Linked behavior is unavailable in this project",depth);return end
    active[key]=true
    local i=1
    while i<=#steps and #out<240 do
      local row,nextRow=steps[i],steps[i+1];local op=row.op
      local inputs=Inputs.observe(state,row,key,i)
      local pickup=M.itemAction({steps[i],steps[i+1],steps[i+2]})
      if row.flow then
        out[#out+1]={label=require("VisualEvent").summary(S,row.flow),depth=depth,script=key,index=i,kind="visual_event"}
        i=i+1
      elseif pickup and pickup.first==1 then
        local name,itemId=M.itemName(S,pickup.item)
        out[#out+1]={label=(pickup.pickup and "Pick up " or "Give the player ")..(pickup.quantity>1 and pickup.quantity.." × " or "")..name,
          depth=depth,script=key,index=i,kind="item",item=pickup.item,itemId=itemId,quantity=pickup.quantity,pickup=pickup.pickup}
        i=i+3
      elseif (op=="compare_var_to_value" or op=="checkflag") and nextRow and (nextRow.op=="goto_if" or nextRow.op=="call_if") then
        local cond=nextRow.cond or nextRow[1]
        local condition
        if op=="checkflag" and (cond==1 or cond==5) then
          condition="saved switch "..switch(row.flag or row[1])..(cond==1 and " is ON" or " is OFF")
        elseif op=="compare_var_to_value" and relations[cond] then
          condition="saved value "..tostring(row.var or row[1]).." "..relations[cond].." "..tostring(row.value or row[2])
        else condition="an unnamed game condition is met" end
        local clock=op=="compare_var_to_value" and nextRow.op=="goto_if"
          and require("Gen3ClockEvents").describe(row.var or row[1],cond,row.value or row[2])
        add("If "..(clock or condition),depth,key,i)
        out[#out].conditionIndex=i+1
        if clock then
          out[#out].kind="clock_check"
          out[#out].clockCheck=require("Gen3ClockEvents").checkId(tonumber(row.var or row[1]),tonumber(cond),tonumber(row.value or row[2]))
        end
        walk(nextRow.target or nextRow[2],depth+1,Inputs.clone(state))
        if nextRow.op=="call_if" then state.vars={};state.pending=nil end
        add(nextRow.op=="goto_if" and "Otherwise, continue below" or "Then continue below",depth)
        i=i+2
      elseif op=="loadword" and (row.dest or row[1])==0 and nextRow and (nextRow.op=="callstd" or nextRow.op=="gotostd")
        and (nextRow.std or nextRow[1] or -1)>=2 and (nextRow.std or nextRow[1] or 99)<=6 and A.text(S,row) then
        -- text() also returns its pointer. Keep that second result out of inputs.
        add((nextRow.std or nextRow[1])==5 and "Ask the player: Yes / No" or "Show dialogue",depth,key,i,(A.text(S,row)))
        i=i+2;if nextRow.op=="gotostd" then break end
      elseif op=="loadword" and (row.dest or row[1])==0 then
        local text=A.text(S,row)
        if text then add("Prepare dialogue",depth,key,i,text)
        else
          add("Use stored game data",depth,key,i)
          out[#out].kind="stored_data"
        end
        i=i+1
      elseif require("Gen3ClockEvents").isRead(row) then
        out[#out+1]={label="Read the clock (day, date and time)",depth=depth,script=key,index=i,kind="clock_read"};i=i+1
      elseif op=="message" and row.artwork then
        add("Show artwork",depth,key,i,row.artwork.text)
        out[#out].kind="artwork"
        i=i+1
      elseif op=="message" and A.text(S,row) then
        add("Show dialogue",depth,key,i,(A.text(S,row)));i=i+1
      elseif op=="setwildbattle" then
        local species=tonumber(row.species or row[1]);local speciesId=speciesIdFor(S,species)
        out[#out+1]={label="Start a wild battle: "..tostring(speciesId or "Pokémon "..species).." Lv. "..tostring(row.level or row[2] or 1),
          depth=depth,script=key,index=i,kind="wild_battle",species=species,speciesId=speciesId,level=tonumber(row.level or row[2]) or 1,inputs=inputs}
        if nextRow and nextRow.op=="dowildbattle" then state.pending=nil end
        i=i+((nextRow and nextRow.op=="dowildbattle") and 2 or 1)
      elseif op=="goto" or op=="call" then
        walk(row.target or row[1],depth,state);i=i+1;if op=="goto" then break end
      elseif op=="end" or op=="return" then break
      else
        if op=="applymovement" then
          local actor=row.localId or row[1]
          local who=actor==255 and "Player" or "Character "..tostring(actor)
          local route=row.movement or row[2]
          local bytes=type(route)=="table" and route or (S.data._g3StoryMovements or {})[route]
          local parts={}
          if bytes then
            local previous,count
            local function flush() if previous then parts[#parts+1]=previous..(count>1 and " x"..count or "") end end
            for _,byte in ipairs(bytes) do
              if byte==254 or byte==255 then break end
              local label=require("Gen3MovementLanguage").label(byte)
              if label==previous then count=count+1 else flush();previous=label;count=1 end
            end
            flush()
          end
          add(who..": "..(#parts>0 and table.concat(parts,", ") or "follow a movement route"),depth,key,i)
        elseif op=="delay" then
          local seconds=(row.frames or row[1] or 0)/60
          add(("Wait %.2f"):format(seconds):gsub("0+$",""):gsub("%.$","")..(seconds==1 and " second" or " seconds"),depth,key,i)
          out[#out].kind="wait"
        elseif op=="setflag" or op=="clearflag" then
          out[#out+1]={label="Remember: switch "..switch(row.flag or row[1])..(op=="setflag" and " is ON" or " is OFF"),
            depth=depth,script=key,index=i,kind="switch",flag=row.flag or row[1],enabled=op=="setflag"}
        elseif op=="trainerbattle" then
          local trainer=row.trainer or row[1];local rec=(S.project.trainers or {})[tostring(trainer)] or (S.data.trainers or {})[tostring(trainer)] or {}
          out[#out+1]={label="Battle "..tostring(rec.name or rec.trainerName or "trainer "..trainer),depth=depth,
            script=key,index=i,kind="trainer_battle",trainer=trainer}
        elseif op=="pokemart" then add("Open the shop",depth,key,i)
        elseif op=="yesnobox" then add("Ask the player: Yes / No",depth,key,i)
        elseif op=="multichoice" or op=="multichoicedefault" or op=="multichoicegrid" then add("Let the player choose from a list",depth,key,i)
        elseif op=="warp" then add("Move the player to another map",depth,key,i)
        elseif op=="additem" then add("Give an item to the player",depth,key,i)
        elseif op=="removeitem" then add("Take an item from the player",depth,key,i)
        elseif op=="removeobject" then add("Hide a map object",depth,key,i)
        elseif op=="addobject" then add("Show a map object",depth,key,i)
        elseif op=="fadescreen" then add("Fade the screen",depth,key,i)
        elseif op=="playbgm" then add("Change the background music",depth,key,i)
        elseif op=="setvar" then add("Remember saved value "..tostring(row.var or row[1]).." as "..tostring(row.value or row[2]),depth,key,i)
        elseif op=="addvar" then add("Increase saved value "..tostring(row.var or row[1]).." by "..tostring(row.value or row[2]),depth,key,i)
        elseif not quiet[op] then
          local label=require("Gen3ActionLanguage").label(row) or labels[op] or require("Gen3EventCommands").label(op)
          if inputs and inputs[1].choices=="species" and inputs[2] and inputs[2].label=="Level" then
            local name=speciesIdFor(S,inputs[1].value)
            label=label..": "..tostring(name or inputs[1].value or "chosen while playing").." Lv. "..tostring(inputs[2].value or "?")
          end
          add(label,depth,key,i,nil,inputs)
        end
        i=i+1
      end
    end
    active[key]=nil
  end
  walk(id,0,Inputs.new());return out
end
-- Only offer simple editing for complete, independent actions in this script.
-- Leave branches, shared scripts and unknown command sequences intact.
function M.actionRange(steps,row,id)
  if not row or row.script~=id or row.depth~=0 or not row.index then return end
  local i=row.index
  local function is(n,op) return steps[i+n] and steps[i+n].op==op end
  local last
  if row.kind=="item" and not row.pickup then last=i+2
  elseif is(0,"message") and is(1,"waitmessage") and is(2,"waitbuttonpress") and is(3,"closemessage") then last=i+3
  elseif is(0,"applymovement") and is(1,"waitmovement") then last=i+1
  elseif is(0,"setwildbattle") and is(1,"dowildbattle") then last=i+1
  elseif is(0,"trainerbattle") and steps[i].type==0 then last=i
  elseif is(0,"delay") or is(0,"faceplayer") or row.kind=="switch" or row.kind=="visual_event" then last=i end
  if last then return {first=i,last=last,step=steps[i]} end
end

function M.add(S,id,catalog,App,action)
  local CE=require("Gen3ClockEvents")
  S.project.gen3=S.project.gen3 or {}
  S.project.gen3.map_scripts=S.project.gen3.map_scripts or {}
  S.project.text=S.project.text or {}
  if action=="clock_read" then
    CE.addReadTo(S,id);S._g3ScriptSource=nil;App.markDirty()
    S.status="Read the clock is at the top of the event. "..CE.HINT
    return
  elseif action=="clock_check" then
    require("ChoicePicker").open(S,{ids=CE.IDS,labels=CE.LABELS,title="CHECK THE CLOCK",onPick=function(check)
      CE.addCheck(S,id,check);S._g3ScriptSource=nil;App.markDirty()
      S.status="Added: If "..CE.LABELS[check]:gsub("^It","it")..". Edit the line under it to change what's said."
    end})
    return
  end
  local source=((S.project.gen3 or {}).map_scripts or {})[id] or catalog[id]
  local result=require("src.mods.Merge").deepCopy(source or {{op="end"}});local sequence
  if type(action)=="table" and action.flow then sequence={action}
  elseif action=="give_item" or action=="gift_dialogue" then
    local index=require("ItemPicker").indexForId(S,"POTION") or 13
    sequence={{op="setorcopyvar",[1]=0x8000,[2]=index},{op="setorcopyvar",[1]=0x8001,[2]=1},{op="callstd",std=0}}
    if action=="gift_dialogue" then
      local greeting=A.create(S,"text")
      S.project.text[greeting[1].ptr]=require("Gen3Dialog").encode("Here, take this!")
      for _,step in ipairs(sequence) do greeting[#greeting+1]=step end
      sequence=greeting
    end
  elseif action=="wild_battle" then
    local species=require("SpeciesPicker").indexForId(S,"RATTATA") or 19
    sequence={{op="setwildbattle",[1]=species,[2]=5,[3]=0,species=species,level=5,item=0},{op="dowildbattle"}}
  elseif action=="trainer_battle" then
    local trainer=1
    for _,rec in pairs(S.data.trainers or {}) do if type(rec)=="table" and type(rec.index)=="number" then trainer=rec.index;break end end
    local base="EditorBattle_"..tostring(S.project.id):gsub("[^%w_]","_").."_";local n=1
    while S.project.text[base..n.."_Intro"] do n=n+1 end
    local intro,defeat=base..n.."_Intro",base..n.."_Defeat"
    S.project.text[intro]=require("Gen3Dialog").encode("Let's battle!")
    S.project.text[defeat]=require("Gen3Dialog").encode("You won!")
    sequence={{op="trainerbattle",[1]=trainer,[2]=0,trainer=trainer,type=0,localId=0,introText=intro,defeatText=defeat}}
  elseif action=="switch_on" or action=="switch_off" then
    local used=require("Gen3Quests").usedFlags(S);local flag
    for candidate=0x900,0xFFF do if not used[candidate] then flag=candidate;break end end
    if not flag then S.status="No unused event switch is available";return end
    sequence={{op=action=="switch_on" and "setflag" or "clearflag",flag=flag}}
  else sequence=require("Gen3EventActions").create(S,action) end
  -- Append before the first unconditional exit, including a jump to another script.
  local at=CE.insertIndex(result)
  for i,step in ipairs(result) do
    if step.op=="end" or step.op=="return" or step.op=="goto" or step.op=="gotostd" then
      at=i
      if step.op=="gotostd" and result[at-1] and result[at-1].op=="loadword" then at=at-1 end
      local prev=result[at-1]
      if prev and (prev.op=="release" or prev.op=="releaseall") then at=at-1 end
      break
    end
  end
  for n=#sequence,1,-1 do table.insert(result,at,sequence[n]) end
  S.project.gen3.map_scripts[id]=result;S._g3ScriptSource=nil;App.markDirty()
  return at
end

function M.openAddMenu(S,id,catalog,App,onAdded)
  local choices={"text","artwork","give_item","wild_battle","trainer_battle","face","move","wait","switch_on","switch_off","clock_read","clock_check"}
  local names={artwork="Show full-screen artwork",text="Show dialogue",face="Face the player",move="Move a character",wait="Wait",
    give_item="Give the player an item",trainer_battle="Battle a trainer",wild_battle="Battle a wild Pokémon",
    switch_on="Turn a switch ON",switch_off="Turn a switch OFF",clock_read="Read the clock (day, date and time)",
    clock_check="Check the time or day..."}
  require("ChoicePicker").open(S,{ids=choices,labels=names,title="WHAT SHOULD HAPPEN?",onPick=function(action)
    local at=M.add(S,id,catalog,App,action)
    if onAdded and at then onAdded(at) end
  end})
end
--- The check's picker and Remove button (story view and event window).
function M.drawClockCheck(S,row,x,y,w,App)
  local K=require("Kit");local s=K.scale;local CE=require("Gen3ClockEvents")
  K.caption(x,y,"CHECK");y=y+24*s
  require("ChoicePicker").field(S,{x=x,y=y,w=w,h=28*s,ids=CE.IDS,labels=CE.LABELS,current=row.clockCheck or "",
    emptyLabel=row.label,title="CHECK THE CLOCK",onPick=function(check)
      if CE.change(S,row.script,row.index,check) then S._g3ScriptSource=nil;App.markDirty() end
    end})
  y=y+36*s
  local font=K.fonts.small
  local _,lines=font:getWrap(CE.CHECK_HINT,math.max(80,w))
  for _,line in ipairs(lines) do K.text("small",line,x,y,require("Theme").PAL.faint);y=y+22*s end
  y=y+6*s
  if K.button(x,y,150*s,27*s,"Remove this check",{}) then
    if CE.remove(S,row.script,row.index) then S._g3ScriptSource=nil;S._g3StoryEdit=nil;App.markDirty();S.status="Check removed" end
  end
  return y+37*s
end
function M.draw(S,id,catalog,x,y,w,h,App)
  local K=require("Kit");local P=require("FormPane");local s=K.scale;local color=require("Theme").PAL.text
  K.caption(x,y,"WHAT HAPPENS")
  K.text("small","Read from top to bottom. Indented actions happen only inside that condition.",x,y+26*s,color)
  K.text("small","Saved values and switches have no story names in the imported game.",x,y+49*s,color)
  local rows=M.rows(S,id,catalog);local pane="g3Story/"..id
  local top,view=P.begin(S,pane,x,y+82*s,w,h-82*s);local yy=top
  local selected=S._g3StoryEdit
  for n,row in ipairs(rows) do
    local xx=x+math.min(row.depth,4)*18*s;local width=view.contentW-(xx-x)
    K.text("small",K.ellipsize("small",row.label,width),xx,yy,color);K.offerTooltip(xx,yy,width,24*s,row.label);yy=yy+28*s
    if row.kind=="switch" then
      K.text("small","Use the same switch in a condition to remember that something happened.",xx+8*s,yy,color);yy=yy+29*s
      K.caption(xx,yy,"SWITCH NUMBER");yy=yy+25*s
      local value=K.textfield(pane.."/switch/"..n,xx,yy,math.min(width,180*s),29*s,tostring(row.flag),"")
      local flag=tonumber(value)
      if flag and flag==math.floor(flag) and flag>=32 and flag<=4095 and flag~=row.flag then
        local source=((S.project.gen3 or {}).map_scripts or {})[row.script] or catalog[row.script]
        local copy=require("src.mods.Merge").deepCopy(source);local step=copy[row.index]
        if step.flag~=nil or step[1]==nil then step.flag=flag else step[1]=flag end
        S.project.gen3.map_scripts[row.script]=copy;S._g3ScriptSource=nil;App.markDirty()
      end
      yy=yy+42*s
    elseif row.kind=="item" then
      K.text("small",row.pickup and "The Poké Ball disappears after a successful pickup. If the Bag is full, it stays here."
        or "The item is added if the player has enough room in the Bag.",xx+8*s,yy,color);yy=yy+29*s
      K.caption(xx,yy,"ITEM");yy=yy+25*s
      require("ItemPicker").field(S,{x=xx,y=yy,w=width,h=29*s,current=row.itemId or "",emptyLabel="Unknown item "..tostring(row.item),title="CHOOSE PICKUP ITEM",onPick=function(itemId)
        local index=require("ItemPicker").indexForId(S,itemId);if not index then return end
        local source=((S.project.gen3 or {}).map_scripts or {})[row.script] or catalog[row.script]
        local copy=require("src.mods.Merge").deepCopy(source);local step=copy[row.index];step[2]=index;if step.value~=nil then step.value=index end
        S.project.gen3.map_scripts[row.script]=copy;S._g3ScriptSource=nil;App.markDirty()
      end});yy=yy+40*s
      K.caption(xx,yy,"QUANTITY");yy=yy+25*s
      local value=K.textfield(pane.."/item/"..n,xx,yy,math.min(width,180*s),29*s,tostring(row.quantity),"")
      local quantity=tonumber(value)
      if quantity and quantity==math.floor(quantity) and quantity>=1 and quantity<=999 and quantity~=row.quantity then
        local source=((S.project.gen3 or {}).map_scripts or {})[row.script] or catalog[row.script]
        local copy=require("src.mods.Merge").deepCopy(source);local step=copy[row.index+1];step[2]=quantity;if step.value~=nil then step.value=quantity end
        S.project.gen3.map_scripts[row.script]=copy;S._g3ScriptSource=nil;App.markDirty()
      end
      yy=yy+42*s
    elseif row.kind=="clock_read" then
      local font=K.fonts.small
      local _,lines=font:getWrap(require("Gen3ClockEvents").HINT,math.max(80,width-12*s))
      for _,line in ipairs(lines) do K.text("small",line,xx+8*s,yy,color);yy=yy+23*s end
      yy=yy+8*s
    elseif row.kind=="clock_check" then
      yy=M.drawClockCheck(S,row,xx,yy,math.min(width,420*s),App)
    elseif row.kind=="artwork" then
      local source=((S.project.gen3 or {}).map_scripts or {})[row.script] or catalog[row.script]
      local edits=require("src.mods.Merge").deepCopy(source)
      yy=require("EventArtwork").draw(S,pane.."/art/"..n,edits[row.index].artwork,xx,yy,width,function()
        S.project.gen3.map_scripts[row.script]=edits;S._g3ScriptSource=nil;App.markDirty()
      end)
    elseif row.text then
      local text=row.text:gsub("\n","  ")
      local font=K.fonts.small
      local _,lines=font:getWrap(text,math.max(80,width-12*s))
      for _,line in ipairs(lines) do K.text("small",line,xx+8*s,yy,color);yy=yy+23*s end
      if K.button(xx,yy,120*s,27*s,"Edit dialogue",{}) then
        S._g3MessageDraft=nil
        S._g3StoryEdit={root=id,script=row.script,index=row.index}
      end
      yy=yy+37*s
      if selected and selected.root==id and selected.script==row.script and selected.index==row.index then
        local source=S.project.gen3.map_scripts[row.script] or catalog[row.script]
        if S._g3ScriptSource~=source or S._g3ScriptId~=row.script then
          S._g3ScriptSource=source;S._g3ScriptId=row.script;S._g3ScriptDraft=require("src.mods.Merge").deepCopy(source)
        end
        local _,bottom=require("Gen3EventCommands").drawText(S,pane.."/"..n,S._g3ScriptDraft[row.index],xx,yy,width,function()
          S.project.gen3.map_scripts[row.script]=require("src.mods.Merge").deepCopy(S._g3ScriptDraft)
          S._g3ScriptSource=S.project.gen3.map_scripts[row.script];App.markDirty()
        end)
        yy=bottom or yy
      end
    end
    yy=yy+10*s
  end
  if #rows==0 then K.caption(x,yy,"This event has no visible actions yet.");yy=yy+30*s end
  P.finish(S,pane,top,yy,view)
  if K.button(x+w-190*s,y,190*s,28*s,"+ Add something",{kind="good"}) then
    M.openAddMenu(S,id,catalog,App)
  end
end
return M
