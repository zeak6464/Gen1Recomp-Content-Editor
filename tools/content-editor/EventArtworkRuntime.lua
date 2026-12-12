-- Shared by the editor and generated mods. One illustration belongs to one
-- native dialogue, including all of its pages and its normal advance input.
local M={}
local function hex(s)
  return (s:gsub(".",function(c) return ("%02x"):format(c:byte()) end))
end
local function unhex(s)
  return (s:gsub("%x%x",function(pair) return string.char(tonumber(pair,16)) end))
end
function M.pack(owner,art)
  -- A single word survives both GBA line wrapping and GB text substitution.
  return table.concat({"CEArt1",hex(owner or ""),art.fit or "fill",art.fade and "1" or "0",
    hex(art.path or art.image or ""),hex(art.text or "")},"|")
end
function M.unpack(text)
  if type(text)~="string" or text:sub(1,7)~="CEArt1|" then return end
  local owner,fit,fade,path,caption=text:match("^CEArt1|(%x*)|(%a+)|([01])|(%x*)|(%x*)$")
  if not owner then return end
  return {kind="show_image",path=unhex(path),text=unhex(caption),fit=fit,fade=fade=="1"},unhex(owner)
end
function M.paint(image,fit,x,y,w,h,alpha)
  local g=love.graphics
  local iw,ih=image:getDimensions()
  local sx,sy=w/iw,h/ih
  if fit~="stretch" then
    sx=fit=="fit" and math.min(sx,sy) or math.max(sx,sy)
    sy=sx
  end
  g.push("all")
  g.intersectScissor(x,y,w,h)
  g.setColor(0,0,0,alpha or 1);g.rectangle("fill",x,y,w,h)
  g.setColor(1,1,1,alpha or 1)
  g.draw(image,x+(w-iw*sx)/2,y+(h-ih*sy)/2,0,sx,sy)
  g.pop()
end
function M.install(mod,owner,gba)
  local Runtime=require("src.mods.Runtime")
  local Box=require(gba and "src.ui.game3.message" or "src.render.TextBox")
  local prefix=gba and "editor.art.gba." or "editor.art.gb."
  local function hook(name,callback)
    local key=prefix..name
    if not Box[key] then
      local base=Box[name]
      Box[name]=function(...) return Runtime.call(key,base,...) end
      Box[key]=true
    end
    mod.hooks:wrap(key,callback)
  end
  local images=setmetatable({},{__mode="v"})
  local frame,last,leaving,dialogue
  local function open(text)
    frame,last,leaving=nil,nil,nil
    local art,id=M.unpack(text)
    if not art or owner~=id then return end
    local path=art.path
    local image=images[path]
    if not image and path:match("^assets/") and not path:find("..",1,true) then
      local ok,img=pcall(function() return mod.assets:image(path) end)
      if ok and img then image=img;images[path]=image end
    end
    local body=art.text:gsub("\\n","\n"):gsub("\\p","\f")
    if not image and body=="" then body="Picture unavailable." end
    art.silent=body==""
    art.image=image
    art.start=love.timer.getTime()
    return art,art.silent and " " or body
  end
  -- The native UI may be letterboxed, anchored or scaled independently of
  -- the map. Capture only its dialogue, then compose over the entire viewport.
  local width,height=gba and 240 or 160,gba and 160 or 144
  local function capture(art,nextFn,...)
    if not art or not art.image then return nextFn(...) end
    if not art.silent then
      local g=love.graphics
      if not dialogue then
        dialogue=g.newCanvas(width,height)
        dialogue:setFilter("nearest","nearest")
      end
      g.push("all")
      g.setCanvas(dialogue);g.origin();g.setScissor();g.setShader()
      g.setColor(1,1,1,1);g.clear(0,0,0,0)
      local ok,err=pcall(nextFn,...)
      g.pop()
      if not ok then error(err) end
    end
    frame=art
  end
  mod.hooks:wrap("render.hud",function(proceed,game,viewport)
    local art=frame
    frame=nil
    if art or last then
      local now=love.timer.getTime()
      if art then
        leaving=nil
        last=art.fade and art or nil
      else
        leaving=leaving or now
        if now-leaving>=0.25 then last=nil end
      end
      local visible=art or last
      if visible then
        local g=love.graphics
        local w,h=viewport.width,viewport.height
        local alpha=visible.fade and math.min(1,(now-visible.start)/0.25) or 1
        if leaving then alpha=alpha*(1-(now-leaving)/0.25) end
        g.push("all")
        g.origin();g.setScissor();g.setShader()
        M.paint(visible.image,visible.fit,0,0,w,h,alpha)
        if art and not art.silent then
          local scale=math.min(w/width,h/height)
          g.setBlendMode("alpha","premultiplied")
          g.setColor(1,1,1,1)
          g.draw(dialogue,math.floor((w-width*scale)/2),h-height*scale,0,scale,scale)
        end
        g.pop()
      end
    end
    return proceed(game,viewport)
  end)
  if gba then
    local current
    hook("show",function(nextFn,text,opts)
      local body
      current,body=open(text)
      return nextFn(body or text,opts)
    end)
    hook("draw",function(nextFn,...)
      return capture(Box.isOpen() and current,nextFn,...)
    end)
    hook("close",function(nextFn,...) current=nil;frame=nil;return nextFn(...) end)
    hook("reset",function(nextFn,...) current=nil;frame=nil;last=nil;return nextFn(...) end)
  else
    local active=setmetatable({},{__mode="k"})
    hook("new",function(nextFn,game,text,...)
      local art,body=open(text)
      local box=nextFn(game,body or text,...)
      if art then active[box]=art end
      return box
    end)
    hook("draw",function(nextFn,box,...)
      return capture(active[box],nextFn,box,...)
    end)
  end
end
return M
