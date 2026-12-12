local M=require("EventArtworkRuntime")
function M.emit(out,project,gba)
  for _,line in ipairs(out) do
    if line:find("CEArt1|",1,true) then
      local source=assert(love.filesystem.read("tools/content-editor/EventArtworkRuntime.lua"))
      out[#out+1]="do local art=(function()\n"..source.."\nend)()\nart.install(mod,"..
        string.format("%q",project.id or "")..","..tostring(gba)..") end"
      return
    end
  end
end

-- Keep the editor fields out of native GBA commands. Supply a private text
-- record for each illustration without changing the saved project.
function M.exportScript(project,id,steps,out,encode)
  local result=steps
  for i,row in ipairs(steps) do
    if row.op=="message" and row.artwork then
      if result==steps then
        result={}
        for k,v in pairs(steps) do result[k]=v end
      end
      local function token(s)
        return (tostring(s):gsub("[^%w]",function(c) return ("_%02x"):format(c:byte()) end))
      end
      local key=("EditorArt_%s_%s_%d"):format(token(project.id),token(id),i)
      local text={{t="text",s=M.pack(project.id,row.artwork)},{t="eos"}}
      out[#out+1]=("  mod.content.text:override(%q,%s)"):format(key,encode(text))
      result[i]={op="message",ptr=key}
    end
  end
  return result
end

function M.preview(S,art,x,y,w,h)
  local path=art.path or art.image
  if not path or not path:match("^assets/") or path:find("..",1,true) then return false end
  local image=require("Preview").image(S,path)
  if not image then return false end
  M.paint(image,art.fit,x,y,w,h)
  return true
end
local function browse(S,art,changed)
  if not S.path then S.status="Save your mod before importing artwork.";return end
  local IO=require("ModIO")
  local file=IO.chooseFile("Choose cutscene artwork","PNG (*.png)|*.png")
  if not file then return end
  local f=io.open(file,"rb")
  local bytes=f and f:read("*a")
  if f then f:close() end
  if not bytes or bytes:sub(1,8)~="\137PNG\r\n\26\n" or not pcall(function()
    return love.image.newImageData(love.filesystem.newFileData(bytes,"picture.png"))
  end) then S.status="Choose a valid PNG image.";return end
  local name=file:match("[^/\\]+$"):gsub("[^%w_.%-]","_")
  local path=IO.uniqueAssetPath(S.path,"assets/"..name)
  local ok,err=IO.copyFile(file,S.path.."/"..path)
  if not ok then S.status="Could not import the picture. "..tostring(err);return end
  art.path=path;changed()
  S.status="Imported "..path
end
function M.draw(S,key,art,x,y,w,changed)
  local K=require("Kit")
  local s=K.scale
  local wide=w>=560*s
  local width=math.min(w,228*s)
  local px,py=x,y
  if wide then w=w-width-16*s;px=x+w+16*s end
  local function field(name,placeholder)
    local old=art[name] or (name=="path" and art.image) or ""
    local value=K.textfield(key.."/"..name,x,y,w,28*s,old,placeholder)
    if value~=old then art[name]=value;changed() end
    y=y+34*s
  end
  if K.button(x,y,120*s,28*s,"Import PNG",{kind="good"}) then browse(S,art,changed) end
  K.text("small",K.ellipsize("small",require("Generation").isGen3(S) and "240 x 160  (3:2)" or "160 x 144  (10:9)",w-130*s),x+128*s,y+5*s,require("Theme").PAL.faint)
  y=y+34*s
  field("path","assets/picture.png")
  local bw=(w-12*s)/3
  for i,opt in ipairs({{"fill","Fill","Crop edges to fill the screen"},{"fit","Fit","Keep the whole picture with black bars"},{"stretch","Stretch","Resize to the screen"}}) do
    if K.button(x+(i-1)*(bw+6*s),y,bw,26*s,opt[2],{kind=(art.fit or "fill")==opt[1] and "accent" or "ghost",tooltip=opt[3]}) then
      art.fit=opt[1];changed()
    end
  end
  y=y+32*s
  local fade,toggled=K.checkbox(x,y,w,26*s,art.fade==true,"Fade in and out")
  if toggled then art.fade=fade;changed() end
  y=y+32*s
  field("text","Optional dialogue over the picture")
  local ratio=require("Generation").isGen3(S) and 1.5 or 160/144
  if not wide then py=y end
  if M.preview(S,art,px,py,width,width/ratio) then
    y=math.max(y,py+width/ratio+6*s)
  else
    K.text("small",(art.path or "")=="" and "Choose a PNG to begin." or "Image not found in assets.",px,py,require("Theme").PAL.faint)
    y=math.max(y,py+24*s)
  end
  local _,lines=K.fonts.small:getWrap("Advance to dismiss. Add another artwork step to change pictures.",w)
  for _,line in ipairs(lines) do K.text("small",line,x,y,require("Theme").PAL.faint);y=y+21*s end
  return y
end
return M
