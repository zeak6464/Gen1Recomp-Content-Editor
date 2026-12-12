local M={}
local V=require("VisualEvent")
local K=require("Kit")
local PAL=require("Theme").PAL
local Pane=require("FormPane")
local Choice=require("ChoicePicker")
local templates={"text","ask","visit","gift","art"}
local titles={text="NPC greeting",ask="Yes / No conversation",visit="First visit and return",
  gift="One-time item gift",art="Illustrated scene"}
local hints={text="Write a line for the player to read.",ask="Give each answer its own response.",
  visit="Change the greeting after the first visit.",gift="Give an item once, with a reply for return visits.",
  art="Import a picture and add an optional caption."}
local actions={text="Say something",ask="Ask a Yes / No question",check="Check a switch",
  set="Turn a switch on or off",item="Give an item",art="Show full-screen artwork"}

function M.switchPicker(S,id,x,y,w,onPick)
  local s=K.scale
  local names=S.project.eventSwitches or {}
  local ids={}
  for id in pairs(names) do ids[#ids+1]=id end
  table.sort(ids,function(a,c) return names[a]<names[c] end)
  Choice.field(S,{x=x,y=y,w=w,h=27*s,current=tostring(id),ids=ids,labels=names,title="CHOOSE A SWITCH",
    onPick=function(v) onPick(tonumber(v) or v) end})
end

local function switchFields(S,key,b,x,y,w,changed)
  local s=K.scale
  local names=S.project.eventSwitches or {}
  local id=tostring(b.switch)
  if not names[id] then
    if K.button(x,y,w,28*s,"Assign a new switch") then
      local v=V.newSwitch(S,"New switch")
      if v then V.setSwitch(b,v);changed() end
    end
    return y+34*s
  end
  if b.linked then
    local line="Uses "..names[id].." from the check above."
    K.text("small",K.ellipsize("small",line,w),x,y,PAL.text)
    K.offerTooltip(x,y,w,24*s,line)
    return y+32*s
  end
  K.caption(x,y,b.kind=="item" and "Turn on after delivery" or "Saved switch")
  y=y+22*s
  M.switchPicker(S,id,x,y,w-76*s,function(v) V.setSwitch(b,v);changed() end)
  if K.button(x+w-70*s,y,70*s,27*s,"New") then
    local v=V.newSwitch(S,"New switch")
    if v then V.setSwitch(b,v);changed() end
    return y+35*s
  end
  y=y+36*s
  K.caption(x,y,"Name in all events")
  y=y+22*s
  local field=key.."/name/"..id
  local draft=K.focus==field and S._visualSwitchDraft or nil
  local value=K.textfield(field,x,y,w,28*s,draft or names[id],"Switch name")
  S._visualSwitchDraft=K.focus==field and value or nil
  local valid=value:match("%S")
  for k,name in pairs(names) do if k~=id and value:lower()==name:lower() then valid=false end end
  if valid and names[id]~=value then names[id]=value;changed() end
  y=y+36*s
  if not valid then K.text("small","Choose a unique name.",x,y,PAL.yellow);y=y+25*s end
  return y
end

local function details(S,key,b,x,y,w,changed)
  local s=K.scale
  K.text("small",K.ellipsize("small",actions[b.kind],w),x,y,PAL.heading)
  y=y+30*s
  if b.kind=="art" then return require("EventArtwork").draw(S,key,b,x,y,w,changed) end
  if b.text then
    local value=K.textfield(key.."/text",x,y,w,30*s,b.text,"Type dialogue here")
    if value~=b.text then b.text=value;changed() end
    y=y+38*s
  elseif b.kind=="item" then
    local items=require("ItemPicker")
    items.field(S,{x=x,y=y,w=w,h=28*s,current=b.item,onPick=function(id)
      local index=items.indexForId(S,id)
      if not index and require("Generation").isGen3(S) then S.status="This item has no game number.";return end
      b.item=id;b.index=index;changed()
    end})
    y=y+36*s
    K.caption(x,y+4*s,"Quantity")
    local field=key.."/qty"
    local draft=K.focus==field and S._visualQtyDraft or nil
    local value=K.textfield(field,x+85*s,y,w-85*s,27*s,draft or tostring(b.count),"1-99")
    S._visualQtyDraft=K.focus==field and value or nil
    local n=tonumber(value)
    if n and n>=1 and n<=99 and n%1==0 and n~=b.count then b.count=n;changed() end
    y=y+36*s
  end
  if b.switch then y=switchFields(S,key,b,x,y,w,changed) end
  if b.kind=="set" then
    for i,label in ipairs({"On","Off"}) do
      local bw=(w-6*s)/2
      if K.button(x+(i-1)*(bw+6*s),y,bw,28*s,label,{kind=b.on==(i==1) and "accent" or "ghost"}) then
        b.on=i==1;changed()
      end
    end
    y=y+36*s
  end
  local help=({check="A new switch starts off. Use the On and Off paths to decide what happens on each visit.",
    set="Other events can check this switch by name. It stays this way until you change it.",
    ask="Use + under Yes or No to add actions for that answer. Both paths continue below the question.",
    item=b.switch and "Delivery turns the switch on. If the bag is full, the player can try again." or "Choose an item and how many to give.",
    text="Use + to add the next action."})[b.kind]
  local _,lines=K.fonts.small:getWrap(help,w)
  for _,line in ipairs(lines) do K.text("small",line,x,y,PAL.faint);y=y+22*s end
  return y
end

-- Paths survive project copies made by the history and event window.
function M.draw(S,ui,flow,x,y,w,h,changed,done)
  local s=K.scale
  local key="blocks/"..ui.key
  local function selectPath(path)
    ui.path=path;ui.reveal=true;ui.remove=nil;K.blur()
  end
  local function append(list,path,b)
    if not b then return end
    list[#list+1]=b;selectPath(path..#list);changed(flow)
  end
  local function template(id)
    local group=V.template(S,id)
    if group then
      local start=#flow+1
      for _,b in ipairs(group) do flow[#flow+1]=b end
      selectPath("/"..start);changed(flow)
    end
  end
  local function add(list,path,depth)
    local ids={"text","item","set","art"}
    if depth<6 then ids={"text","ask","check","set","item","art"} end
    Choice.open(S,{title="ADD AN ACTION",ids=ids,labels=actions,onPick=function(id)
      append(list,path,V.make(S,id))
    end})
  end
  if K.button(x,y,125*s,28*s,"Templates",{kind="accent"}) then
    Choice.open(S,{title="APPEND A TEMPLATE",ids=templates,labels=titles,onPick=template})
  end
  if K.button(x+132*s,y,120*s,28*s,"+ Action",{kind="good"}) then add(flow,"/",0) end
  if w>620*s then
    K.text("small",K.ellipsize("small","Actions run from top to bottom. Only one path runs per choice.",w-362*s),
      x+266*s,y+5*s,PAL.faint)
  end
  if K.button(x+w-80*s,y,80*s,28*s,"Done") then done();return end
  y=y+38*s;h=h-38*s
  if #flow==0 then
    local top,view=Pane.begin(S,key,x,y,w,h)
    local width=math.min(view.contentW,440*s)
    local xx=x+(view.contentW-width)/2
    K.caption(xx,top+6*s,"Start with a template")
    local yy=top+35*s
    for _,id in ipairs(templates) do
      if K.button(xx,yy,width,30*s,titles[id],{tooltip=hints[id]}) then template(id) end
      K.text("small",K.ellipsize("small",hints[id],width),xx+2*s,yy+34*s,PAL.faint)
      yy=yy+63*s
    end
    Pane.finish(S,key,top,yy,view)
    return
  end
  local rows,chosen={},nil
  local function walk(list,path,depth)
    for i,b in ipairs(list) do
      local row={list=list,index=i,block=b,path=path..i,depth=depth,label=V.label(S,b)}
      rows[#rows+1]=row
      if row.path==ui.path then chosen=#rows end
      if b.yes then
        for _,side in ipairs({"yes","no"}) do
          local label=side=="yes" and "Yes" or "No"
          if b.kind=="check" then
            label=side=="yes" and "If on" or "If off  /  Starting state"
            for _,child in ipairs(b.no) do
              if child.linked and child.kind=="item" then
                label=side=="yes" and "On  /  Gift already received" or "Off  /  Offer the gift"
              end
            end
          end
          rows[#rows+1]={depth=depth+1,label=label,side=side}
          walk(b[side],row.path..side.."/",depth+1)
        end
      end
    end
    rows[#rows+1]={depth=depth,list=list,path=path,label=depth==0 and "+ Next action" or "+ Add here"}
  end
  walk(flow,"/",0)
  chosen=chosen or 1
  local selected=rows[chosen]
  local lw=math.floor(w*.48)
  local lh=h-37*s
  local rh=28*s
  local page=math.max(1,math.floor(lh/rh))
  local sk=key.."/list"
  if ui.reveal then
    ui.offset=K.rememberScroll(sk,x,y,lw,lh,math.max(0,chosen-page),math.max(0,#rows-page),{kind="rows",perPage=page})
    ui.reveal=nil
  end
  ui.offset=K.scroll(x,y,lw,lh,ui.offset or 0,#rows,page,1,sk)
  K.pushClip(x,y,lw,lh)
  for i=ui.offset+1,math.min(#rows,ui.offset+page) do
    local r=rows[i]
    local xx=x+r.depth*math.min(16*s,lw/16)
    local yy=y+(i-ui.offset-1)*rh
    local width=K.scrollInnerWidth(lw)-(xx-x)
    if r.depth>0 then
      require("Theme").col(PAL.blue,.4)
      love.graphics.rectangle("fill",xx-7*s,yy,2*s,rh)
    end
    local color=r.side=="yes" and PAL.green or r.side and PAL.yellow or r.block and PAL.text or PAL.blue
    if not r.side and K.row(xx,yy,width,rh-2*s,i==chosen,PAL.blue,3) then
      if r.block then selectPath(r.path) else add(r.list,r.path,r.depth) end
    end
    K.text("small",K.ellipsize("small",r.label,width-14*s),xx+7*s,yy+4*s,i==chosen and PAL.heading or color)
    K.offerTooltip(xx,yy,width,rh-2*s,r.label)
  end
  K.popClip()
  ui.offset=K.scrollbar(x,y,lw,lh,ui.offset,#rows,page,sk)
  local list,i=selected.list,selected.index
  local bw=(lw-10*s)/3
  for j,label in ipairs({"Up","Down",ui.remove==selected.path and "Confirm" or "Remove"}) do
    local at=i+(j==1 and -1 or 1)
    local enabled=j==3 or list[at]~=nil
    if K.button(x+(j-1)*(bw+5*s),y+h-28*s,bw,28*s,label,{enabled=enabled}) and enabled then
      if j==3 then
        if ui.remove~=selected.path then ui.remove=selected.path;return end
        table.remove(list,i);selectPath(nil)
      else
        list[i],list[at]=list[at],list[i];selectPath(selected.path:gsub("%d+$",tostring(at)))
      end
      changed(flow);return
    end
  end
  local px=x+lw+14*s
  local pk=key.."/edit"
  Pane.track(S,pk,selected.path)
  local top,view=Pane.begin(S,pk,px,y,w-lw-14*s,h)
  local bottom=details(S,pk..selected.path,selected.block,px,top,view.contentW,function() changed(flow) end)
  Pane.finish(S,pk,top,bottom,view)
end
return M
