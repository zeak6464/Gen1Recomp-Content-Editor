-- Project-only blocks. Lower them to ordinary commands at the script boundary.
local M={}
local Generation=require("Generation")

function M.newSwitch(S,label)
  local p,gen=S.project,Generation.num(S)
  local names=p.eventSwitches or {}
  local used={}
  if gen==3 then used=require("Gen3Quests").usedFlags(S)
  elseif gen==2 then
    local function scan(t)
      if type(t)~="table" then return end
      for k,v in pairs(t) do
        if type(v)=="table" then scan(v)
        elseif (k=="event" or k=="eventFlag" or k=="flag") and tonumber(v) then used[tonumber(v)]=true end
      end
    end
    scan(p.scripts);scan(p.maps)
  else
    for id in pairs(p.eventFlags or {}) do used[id]=true end
  end
  local first,last=1,65535
  if gen==2 then first,last=0x4000,0x7fff elseif gen==3 then first,last=0x900,0xfff end
  for n=first,last do
    local id=gen==1 and require("State").modFlag(p,"STORY_"..n) or n
    if not used[id] and not names[tostring(id)] then
      local taken={}
      for _,name in pairs(names) do taken[name:lower()]=true end
      local name,i=label,2
      while taken[name:lower()] do name=label.." "..i;i=i+1 end
      names[tostring(id)]=name;p.eventSwitches=names
      return id
    end
  end
  S.status="No free switch is available."
end

function M.setSwitch(block,id)
  -- Keep the template's delivery/visit marker paired with its condition.
  if block.kind=="check" then
    for _,child in ipairs(block.no) do
      if child.linked then child.switch=id end
    end
  end
  block.switch=id
end

local function say(text) return {kind="text",text=text} end
function M.make(S,kind)
  if kind=="text" then return say("Hello!")
  elseif kind=="ask" then return {kind=kind,text="Want a tip?",yes={say("Try the path north.")},no={say("Maybe later!")}}
  elseif kind=="art" then return {kind=kind,path="",fit="fill",text="A long time ago..."}
  elseif kind=="item" then return {kind=kind,item="POTION",index=13,count=1}
  elseif kind=="set" or kind=="check" then
    local id=next(S.project.eventSwitches or {})
    id=tonumber(id) or id or M.newSwitch(S,"New switch")
    if not id then return end
    if kind=="set" then return {kind=kind,switch=id,on=true} end
    return {kind=kind,switch=id,yes={},no={}}
  end
end

function M.template(S,key)
  if key=="gift" or key=="visit" then
    local gift=key=="gift"
    local id=M.newSwitch(S,gift and "Gift received" or "Met this character")
    if not id then return end
    local first={say(gift and "Here, take this!" or "Nice to meet you!")}
    if gift then
      local item=M.make(S,"item")
      item.switch=id;item.linked=true
      first[#first+1]=item
    else first[#first+1]={kind="set",switch=id,on=true,linked=true} end
    return {{kind="check",switch=id,yes={say(gift and "Enjoy your gift!" or "Welcome back!")},no=first}}
  end
  return {M.make(S,key)}
end

function M.label(S,b)
  local name=(S.project.eventSwitches or {})[tostring(b.switch)] or tostring(b.switch)
  if b.kind=="check" then return "Check switch  /  "..name end
  if b.kind=="set" then return "Turn "..name..(b.on and " on" or " off") end
  if b.kind=="item" then
    local item=b.item:gsub("^ITEM_",""):gsub("_"," ")
    return "Give "..b.count.." x "..item..(b.switch and (" and turn on "..name) or "")
  end
  if b.kind=="art" then return "Show picture  "..(b.path or "") end
  return (b.kind=="ask" and 'Ask  "' or 'Say  "')..(b.text or "")..'"'
end
function M.summary(S,flow)
  return "Visual event  /  "..(flow[1] and M.label(S,flow[1]) or "Empty")
end

function M.gen1(p,flow,rows)
  local function emit(...) rows[#rows+1]={...} end
  local function walk(nodes)
    for _,b in ipairs(nodes) do
      if b.kind=="check" or b.kind=="ask" then
        local key="__visual_"..(#rows+1)
        if b.kind=="ask" then emit("ask",b.text) else emit("check_flag",b.switch) end
        emit("jump_if_false",key.."_no")
        walk(b.yes);emit("jump",key)
        emit("label",key.."_no");walk(b.no);emit("label",key)
      elseif b.kind=="set" then emit(b.on and "set_flag" or "clear_flag",b.switch)
      elseif b.kind=="item" then
        emit("give_item",b.item,b.count)
        -- Gen 1 stops the script when the bag is full.
        if b.switch then emit("set_flag",b.switch) end
      elseif b.kind=="art" then emit("show_text",require("EventArtwork").pack(p.id,b))
      elseif b.kind=="text" then emit("show_text",b.text)
      else error("Unknown visual block "..tostring(b.kind)) end
    end
  end
  walk(flow)
end

-- A conditional calls one dispatcher. A taken jump returns to the caller,
-- so editing a switch inside a branch cannot cause the other branch to run.
local function compile(p,flow,S,register)
  local gba=register~=nil
  local function message(rows,text,ask,art)
    if gba then
      local ir=art and {{t="text",s=text},{t="eos"}} or require("Gen3Dialog").encode(text)
      rows[#rows+1]={op="message",ptr=register("text",ir)}
      rows[#rows+1]={op="waitmessage"}
      rows[#rows+1]=ask and {op="yesnobox",x=20,y=8} or {op="waitbuttonpress"}
      rows[#rows+1]={op="closemessage"}
    else
      rows[#rows+1]={op="rawtext",text=text}
      if ask then rows[#rows+1]={op="yesorno"} end
    end
  end
  local function target(rows)
    if not gba then return rows end
    rows[#rows+1]={op="return"}
    return register("map_scripts",rows)
  end
  local function walk(nodes,rows)
    for _,b in ipairs(nodes) do
      if b.kind=="text" then message(rows,b.text)
      elseif b.kind=="art" then message(rows,require("EventArtwork").pack(p.id,b),false,true)
      elseif b.kind=="set" then
        rows[#rows+1]=gba and {op=b.on and "setflag" or "clearflag",flag=b.switch}
          or {op=b.on and "setevent" or "clearevent",event=b.switch}
      else
        local test,yes,no={},b.yes,b.no
        if b.kind=="check" then
          test[1]=gba and {op="checkflag",flag=b.switch} or {op="checkevent",event=b.switch}
        elseif b.kind=="ask" then message(test,b.text,true)
        elseif b.kind=="item" then
          test[1]=gba and {op="additem",item=b.index,quantity=b.count}
            or {op="giveitem",item=require("Gen2Talk").itemIndex(S,b.item) or b.item,quantity=b.count}
          yes={say("Received "..b.count.." x "..b.item:gsub("_"," ").."!")}
          if b.switch then yes[2]={kind="set",switch=b.switch,on=true} end
          no={say("Your bag is full.")}
        else error("Unknown visual block "..tostring(b.kind)) end
        local success=target(walk(yes,{}))
        if gba then
          if b.kind~="check" then test[#test+1]={op="compare_var_to_value",var=0x800D,value=1} end
          test[#test+1]={op="goto_if",cond=1,target=success}
        else test[#test+1]={op="iftrue",script=success} end
        local dispatch=target(walk(no,test))
        rows[#rows+1]=gba and {op="call",target=dispatch} or {op="scall",script=dispatch}
      end
    end
    return rows
  end
  return walk(flow,{})
end

function M.gen2(S,flow,rows) for _,cmd in ipairs(compile(S.project,flow,S)) do rows[#rows+1]=cmd end end

-- The storyboard can follow the same calls in memory, without registering
-- any temporary content or applying rewards to a save.
function M.preview(flow)
  local rows=compile({id="preview"},flow,nil,function(kind,value)
    if kind=="text" then return {visualText=require("Gen3Dialog").display(value)} end
    return {visualRows=value}
  end)
  rows[#rows+1]={op="return"}
  return {visualRows=rows}
end

function M.exportScript(p,id,steps,out,encode)
  local result
  local function token(s)
    return (tostring(s):gsub("[^%w]",function(c) return ("_%02x"):format(c:byte()) end))
  end
  local serial=0
  local function register(kind,value)
    serial=serial+1
    local key=("EditorFlow_%s_%s_%d"):format(token(p.id),token(id),serial)
    out[#out+1]=("  mod.content.%s:override(%q,%s)"):format(kind,key,encode(value))
    return key
  end
  for i,row in ipairs(steps) do
    if row.flow then
      if not result then
        result={}
        for k,v in pairs(steps) do result[k]=v end
      end
      local body=compile(p,row.flow,nil,register)
      body[#body+1]={op="return"}
      result[i]={op="call",target=register("map_scripts",body)}
    end
  end
  return result or steps
end
return M
