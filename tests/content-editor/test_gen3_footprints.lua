-- Pokedex footprints (Gen3Footprints): the editor's own prints, the choice
-- per Pokemon and imported pictures. Plain LuaJIT. From the repository root:
--   luajit tests/content-editor/test_gen3_footprints.lua
package.path = "tools/content-editor/?.lua;" .. package.path
local files = {}
package.loaded["ModIO"] = {
  readText = function(path) return files[path] end,
  writeText = function(path, body) files[path] = body; return true end,
  ensureDirectory = function() return true end,
}
local FP = require("Gen3Footprints")
local pass, fail = 0, 0
local function run(name, fn)
  local ok, err = pcall(fn)
  if ok then pass = pass + 1; print("ok    " .. name) else fail = fail + 1; print("FAIL  " .. name .. "\n      " .. tostring(err)) end
end
local function fresh()
  return { path = "/mods/test", project = {}, data = { _gen3Read = function(path)
    if path == "data/generated/gba/pokemon/pokedex/footprints/1.rgba" then return string.rep("\0\0\0\255", 256) end
  end } }
end

run("library: every print is 16 rows of 16, with a unique key", function()
  local seen = {}
  assert(#FP.LIBRARY > 40)
  for _, rec in ipairs(FP.LIBRARY) do
    assert(not seen[rec.key], rec.key); seen[rec.key] = true
    assert(#rec.rows == 16, rec.key)
    for _, row in ipairs(rec.rows) do assert(#row == 16 and not row:find("[^#.]"), rec.key) end
    assert(#FP.bytes(rec.key) == 1024 and FP.bytes(rec.key):find("\0\0\0\255", 1, true), rec.key)
  end
  assert(FP.bytes("none") == string.rep("\0\0\0\0", 256))
end)

run("a Pokemon starts on the game's own print", function()
  local S = fresh()
  assert(FP.current(S, 1).kind == "game" and #FP.read(S, 1) == 1024)
  assert(FP.current(S, 500).kind == "game" and FP.read(S, 500) == nil)
end)

run("an editor print: both games' paths, the print written into the mod", function()
  local S = fresh()
  assert(FP.use(S, 500, "claw3_M"))
  local a = S.project.gen3Assets
  assert(a["data/generated/gba/pokemon/pokedex/footprints/500.rgba"].file == "assets/gen3/pokemon/footprints/claw3_M.rgba")
  assert(a["data/generated/gba/pokemon/footprints/500.rgba"].width == 16 and a["data/generated/gba/pokemon/footprints/500.rgba"].print == "claw3_M")
  assert(files["/mods/test/assets/gen3/pokemon/footprints/claw3_M.rgba"] == FP.bytes("claw3_M"))
  assert(FP.current(S, 500).key == "claw3_M" and FP.read(S, 500) == FP.bytes("claw3_M"))
end)

run("a print set before the editor knew of `print` is still recognised", function()
  local S = fresh()
  S.project.gen3Assets = { ["data/generated/gba/pokemon/pokedex/footprints/9.rgba"] = { file = "assets/gen3/pokemon/footprints/paw4_L.rgba", width = 16, height = 16 } }
  assert(FP.current(S, 9).kind == "library" and FP.current(S, 9).key == "paw4_L")
end)

run("no print, then back to the game's", function()
  local S = fresh()
  FP.use(S, 1, "none")
  assert(FP.current(S, 1).kind == "none" and FP.read(S, 1) == FP.bytes("none"))
  FP.revert(S, 1)
  assert(FP.current(S, 1).kind == "game" and next(S.project.gen3Assets) == nil)
end)

run("an imported picture: clear pixels stay clear; big pixels read once", function()
  local function img(w, h, fn) return { getWidth = function() return w end, getHeight = function() return h end,
    getPixel = function(_, x, y) return fn(x, y) end } end
  local b = assert(FP.fromImage(img(48, 48, function(x, y) if y < 3 then return 0.2, 0.5, 1, 1 end return 1, 1, 1, 0 end)))
  assert(b:sub(1, 64) == string.rep("\0\0\0\255", 16) and b:sub(65, 68) == "\0\0\0\0")
  b = assert(FP.fromImage(img(16, 16, function(x) if x < 8 then return 0, 0, 0, 1 end return 1, 1, 1, 1 end)))
  assert(b:sub(1, 4) == "\0\0\0\255" and b:sub(33, 36) == "\0\0\0\0")
  assert(FP.fromImage(img(16, 32, function() return 0, 0, 0, 1 end)) == nil)
end)

run("another Pokemon's print from the game: only a note, nothing copied", function()
  local S = fresh()
  FP.use(S, 500, "paw4_L")
  assert(FP.useGame(S, 500, 1))
  assert(FP.current(S, 500).kind == "from" and FP.current(S, 500).from == 1)
  assert(S.project.gen3FootprintFrom[500] == 1 and next(S.project.gen3Assets) == nil)
  assert(FP.read(S, 500) == string.rep("\0\0\0\255", 256))
  FP.use(S, 500, "web3_L")
  assert(S.project.gen3FootprintFrom == nil and FP.current(S, 500).key == "web3_L")
  FP.useGame(S, 500, 1)
  FP.revert(S, 500)
  assert(FP.current(S, 500).kind == "game" and S.project.gen3FootprintFrom == nil)
  FP.useGame(S, 1, 1)
  assert(FP.current(S, 1).kind == "game", "its own: the game's own")
  assert(not pcall(FP.useGame, S, 500, 600), "only the game's Pokemon")
end)

run("the game's prints: the game's Pokemon with a print, by name", function()
  local S = fresh()
  S.data.pokemon = { BULBASAUR = { index = 1, name = "Bulbasaur" } }
  local rows = FP.gamePrints(S)
  assert(#rows == 1 and rows[1].index == 1 and rows[1].name == "Bulbasaur")
end)

run("export: the game reads the other Pokemon's print, in both games", function()
  local out = {}
  FP.emit({ gen3FootprintFrom = { [500] = 7 } }, function(v)
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = "[" .. k .. "]=" .. x end
    return "{" .. table.concat(parts, ",") .. "}"
  end, out)
  assert(#out == 1)
  local wrapped
  local Cache = { readAt = function(path) return "READ " .. path end }
  local Runtime = { call = function(name, base, ...) return wrapped(base, ...) end }
  local env = setmetatable({ require = function(n) return n == "src.mods.Runtime" and Runtime or Cache end,
    mod = { hooks = { wrap = function(_, name, fn) assert(name == "editor.gen3.cache"); wrapped = fn end } } }, { __index = _G })
  local chunk = assert((loadstring or load)(out[1]))
  if setfenv then setfenv(chunk, env) else chunk = assert(load(out[1], "x", "t", env)) end
  chunk()
  assert(Cache.readAt("firered/data/generated/gba/pokemon/pokedex/footprints/500.rgba") == "READ firered/data/generated/gba/pokemon/pokedex/footprints/7.rgba")
  assert(Cache.readAt("emerald/data/generated/gba/pokemon/footprints/500.rgba") == "READ emerald/data/generated/gba/pokemon/footprints/7.rgba")
  assert(Cache.readAt("firered/data/generated/gba/pokemon/pokedex/footprints/8.rgba") == "READ firered/data/generated/gba/pokemon/pokedex/footprints/8.rgba")
  out = {}
  FP.emit({}, tostring, out)
  assert(#out == 0)
  assert(not pcall(FP.emit, { gen3FootprintFrom = { [500] = 900 } }, tostring, {}))
end)

run("the signature changes with any footprint choice", function()
  local S = fresh()
  local a = FP.signature(S.project)
  FP.use(S, 3, "web3_S")
  local b = FP.signature(S.project)
  FP.use(S, 3, "web3_M")
  local c = FP.signature(S.project)
  FP.useGame(S, 3, 4)
  assert(a ~= b and b ~= c and c ~= FP.signature(S.project))
end)

print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
