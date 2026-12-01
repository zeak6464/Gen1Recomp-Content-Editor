-- Gen 3 Pokedex footprints: the 16 x 16 print on a Pokemon's entry page.
--
-- Each Pokemon can use one of the editor's own prints (drawn for the
-- editor, in the Gen 3 style), a PNG the user imports, no print at all, its
-- own print from the game (the default) or another Pokemon's print from the
-- game.
--
-- The editor's prints, imports and "none" are a pair of gen3Assets entries,
-- one for FireRed/LeafGreen's path and one for Ruby/Sapphire/Emerald's, so
-- they reach the game through the usual asset bridge. Another Pokemon's
-- game print is only a note (project.gen3FootprintFrom[index] = that
-- Pokemon's index): the game reads it from the player's own copy, and the
-- mod never carries the game's picture.

local IO = require("ModIO")

local M = {}

M.DIR = "assets/gen3/pokemon/footprints/"
M.SIZE = 16

-- The editor's own prints: "#" = print, "." = clear.
M.LIBRARY = {
  { key = "paw3_L", label = "Paw, 3 toes (large)", rows = {
    "................",
    ".......##.......",
    "..##..####..##..",
    ".####.####.####.",
    ".####..##..####.",
    "..##........##..",
    ".....######.....",
    "...##########...",
    "..############..",
    "..############..",
    "..############..",
    "...###....###...",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "paw3_M", label = "Paw, 3 toes (medium)", rows = {
    "................",
    "................",
    "................",
    ".......##.......",
    "...##.####.##...",
    "..###.####.###..",
    "...#...##...#...",
    ".....######.....",
    "....########....",
    "...##########...",
    "...##########...",
    "....###..###....",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "paw3_S", label = "Paw, 3 toes (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    ".......#........",
    "....#.###.#.....",
    "...##..#..##....",
    ".....#####......",
    "....#######.....",
    "....#######.....",
    ".....##.##......",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "paw4_L", label = "Paw, 4 toes (large)", rows = {
    "................",
    "....##....##....",
    "...####..####...",
    "...####..####...",
    "....##....##....",
    ".##..........##.",
    "####..####..####",
    "####.######.####",
    ".##.########.##.",
    "...##########...",
    "..############..",
    "..############..",
    "..#####..#####..",
    "...###....###...",
    "................",
    "................",
  } },
  { key = "paw4_M", label = "Paw, 4 toes (medium)", rows = {
    "................",
    "................",
    ".....#....#.....",
    "....###..###....",
    "....###..###....",
    "..#..#....#..#..",
    ".###........###.",
    ".###.######.###.",
    "..#.########.#..",
    "...##########...",
    "...##########...",
    "...####..####...",
    "....##....##....",
    "................",
    "................",
    "................",
  } },
  { key = "paw4_S", label = "Paw, 4 toes (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "......#..#......",
    ".....##..##.....",
    "....#......#....",
    "...##.####.##...",
    "....#######.#...",
    "....########....",
    "....###..###....",
    ".....#....#.....",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "paw5_L", label = "Paw, 5 toes (large)", rows = {
    "................",
    "....##.##.##....",
    "....##.##.##....",
    "..##........##..",
    "..##........##..",
    "................",
    "....########....",
    "...##########...",
    "..############..",
    "..############..",
    "..############..",
    "...####..####...",
    "....##....##....",
    "................",
    "................",
    "................",
  } },
  { key = "paw5_M", label = "Paw, 5 toes (medium)", rows = {
    "................",
    "................",
    "................",
    ".....#.##.#.....",
    "...#.#.##.#.#...",
    "..##........##..",
    ".....######.....",
    "...##########...",
    "..############..",
    "..############..",
    "..############..",
    "...####..####...",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "claw2_L", label = "Claws, 2 toes (large)", rows = {
    "................",
    "....#......#....",
    "....##....##....",
    "....##....##....",
    "...###....###...",
    "...###....###...",
    "...####..####...",
    "....###..###....",
    "....########....",
    "...##########...",
    "...##########...",
    "...##########...",
    "....########....",
    ".....######.....",
    "................",
    "................",
  } },
  { key = "claw2_M", label = "Claws, 2 toes (medium)", rows = {
    "................",
    "................",
    "................",
    "................",
    ".....#....#.....",
    ".....##..##.....",
    "....###..###....",
    "....###..###....",
    ".....######.....",
    "....########....",
    "....########....",
    ".....######.....",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "claw2_S", label = "Claws, 2 toes (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "......#..#......",
    "......#..#......",
    ".....##..##.....",
    "......####......",
    ".....######.....",
    "......####......",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "claw3_L", label = "Claws, 3 toes (large)", rows = {
    "................",
    ".......#........",
    ".......#........",
    "..#...###...#...",
    "..##..###..##...",
    "...##.###.##....",
    "...###.#.###....",
    "....##.#.##.....",
    ".....#####......",
    "....#######.....",
    "...#########....",
    "...#########....",
    "...#########....",
    "....#######.....",
    ".....#####......",
    "................",
  } },
  { key = "claw3_M", label = "Claws, 3 toes (medium)", rows = {
    "................",
    "................",
    "................",
    "................",
    ".......#........",
    "...#..###..#....",
    "...##.###.##....",
    "....##.#.##.....",
    ".....#####......",
    "....#######.....",
    "....#######.....",
    "....#######.....",
    ".....#####......",
    "................",
    "................",
    "................",
  } },
  { key = "claw3_S", label = "Claws, 3 toes (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    ".......#........",
    "....#.###.#.....",
    ".....#.#.#......",
    ".....#####......",
    "....#######.....",
    ".....#####......",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "talon_L", label = "Talons (large)", rows = {
    "................",
    "..#....#....#...",
    "..##...#...##...",
    "...#..###..#....",
    "...##.###.##....",
    "....#.###.#.....",
    "....##.#.##.....",
    ".....#####......",
    "......###.......",
    "......###.......",
    "......###.......",
    ".......#........",
    ".......#........",
    "......###.......",
    ".......#........",
    "................",
  } },
  { key = "talon_M", label = "Talons (medium)", rows = {
    "................",
    "................",
    "................",
    "................",
    "...#...#...#....",
    "...##..#..##....",
    "....#.###.#.....",
    "....##.#.##.....",
    ".....#####......",
    "......###.......",
    ".......#........",
    ".......#........",
    "......###.......",
    "................",
    "................",
    "................",
  } },
  { key = "bird_L", label = "Bird (large)", rows = {
    "................",
    ".......#........",
    ".##....#....##..",
    "..##...#...##...",
    "...##..#..##....",
    "....##.#.##.....",
    ".....#####......",
    "......###.......",
    ".......#........",
    ".......#........",
    ".......#........",
    ".......#........",
    ".......#........",
    "................",
    "................",
    "................",
  } },
  { key = "bird_M", label = "Bird (medium)", rows = {
    "................",
    "................",
    "................",
    ".......#........",
    "...#...#...#....",
    "....#..#..#.....",
    ".....#.#.#......",
    "......###.......",
    ".......#........",
    ".......#........",
    ".......#........",
    ".......#........",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "bird_S", label = "Bird (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    ".......#........",
    "....#..#..#.....",
    ".....#.#.#......",
    "......###.......",
    ".......#........",
    ".......#........",
    ".......#........",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "web3_L", label = "Webbed (large)", rows = {
    "................",
    ".......##.......",
    "..##..####..##..",
    "..##..####..##..",
    "..###.####.###..",
    "..############..",
    "..############..",
    "...##########...",
    "...##########...",
    "....########....",
    ".....######.....",
    "......####......",
    "......####......",
    ".......##.......",
    "................",
    "................",
  } },
  { key = "web3_M", label = "Webbed (medium)", rows = {
    "................",
    "................",
    "................",
    ".......#........",
    "...#..###..#....",
    "...##.###.##....",
    "...#########....",
    "....#######.....",
    "....#######.....",
    ".....#####......",
    "......###.......",
    "......###.......",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "web3_S", label = "Webbed (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "....#..#..#.....",
    "....#######.....",
    ".....#####......",
    "......###.......",
    "......###.......",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "hoof1_L", label = "Hoof (large)", rows = {
    "................",
    ".....######.....",
    "...##########...",
    "..############..",
    ".##############.",
    ".##############.",
    ".######..######.",
    ".#####....#####.",
    ".#####....#####.",
    ".#####....#####.",
    ".#####....#####.",
    "..####....####..",
    "..####....####..",
    "...##......##...",
    "................",
    "................",
  } },
  { key = "hoof1_M", label = "Hoof (medium)", rows = {
    "................",
    "................",
    "................",
    ".....######.....",
    "....########....",
    "...##########...",
    "...####..####...",
    "...###....###...",
    "...###....###...",
    "...###....###...",
    "....##....##....",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "hoof1_S", label = "Hoof (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    "......####......",
    ".....######.....",
    ".....##..##.....",
    ".....##..##.....",
    "......#..#......",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "hoof2_L", label = "Split hoof (large)", rows = {
    "................",
    "................",
    "....###..###....",
    "...####..####...",
    "...####..####...",
    "..#####..#####..",
    "..#####..#####..",
    "..#####..#####..",
    "..#####..#####..",
    "..#####..#####..",
    "..#####..#####..",
    "...####..####...",
    "...####..####...",
    "....###..###....",
    "................",
    "................",
  } },
  { key = "hoof2_M", label = "Split hoof (medium)", rows = {
    "................",
    "................",
    "................",
    ".....##..##.....",
    "....###..###....",
    "....###..###....",
    "...####..####...",
    "...####..####...",
    "...####..####...",
    "....###..###....",
    "....###..###....",
    ".....##..##.....",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "hoof2_S", label = "Split hoof (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    "......#..#......",
    ".....##..##.....",
    ".....##..##.....",
    ".....##..##.....",
    ".....##..##.....",
    "......#..#......",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "stomp_L", label = "Heavy foot (large)", rows = {
    "................",
    "................",
    "...##..##..##...",
    "...##..##..##...",
    "................",
    "..############..",
    ".##############.",
    ".##############.",
    ".##############.",
    ".##############.",
    ".##############.",
    ".##############.",
    "..############..",
    "...##########...",
    ".....######.....",
    "................",
  } },
  { key = "stomp_M", label = "Heavy foot (medium)", rows = {
    "................",
    "................",
    "................",
    "................",
    "....#..##..#....",
    "....#..##..#....",
    "................",
    "...##########...",
    "..############..",
    "..############..",
    "..############..",
    "..############..",
    "...##########...",
    ".....######.....",
    "................",
    "................",
  } },
  { key = "stomp_S", label = "Heavy foot (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    ".....#.#.#......",
    "................",
    "....#######.....",
    "...#########....",
    "...#########....",
    "....#######.....",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "bare_L", label = "Bare foot (large)", rows = {
    "................",
    "........##.###..",
    ".....##.##.###..",
    "..##.##.........",
    "..##............",
    "....#########...",
    "...###########..",
    "...###########..",
    "....#########...",
    ".....#######....",
    "......######....",
    "......######....",
    ".....#######....",
    ".....#######....",
    "......#####.....",
    "................",
  } },
  { key = "bare_M", label = "Bare foot (medium)", rows = {
    "................",
    "................",
    "................",
    "........#.##....",
    "......#.#.##....",
    "....#...........",
    ".....########...",
    ".....########...",
    "......######....",
    ".......#####....",
    ".......#####....",
    "......######....",
    ".......####.....",
    "................",
    "................",
    "................",
  } },
  { key = "bare_S", label = "Bare foot (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    ".......#.##.....",
    ".....#..........",
    "......######....",
    ".......####.....",
    ".......####.....",
    "......#####.....",
    ".......###......",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "shoe_L", label = "Sole (large)", rows = {
    "................",
    "......####......",
    ".....######.....",
    "....########....",
    "....########....",
    "....########....",
    "....########....",
    ".....######.....",
    "......#####.....",
    "......#####.....",
    ".....######.....",
    ".....#######....",
    ".....#######....",
    "......#####.....",
    "................",
    "................",
  } },
  { key = "shoe_M", label = "Sole (medium)", rows = {
    "................",
    "................",
    "................",
    ".......##.......",
    "......####......",
    ".....######.....",
    ".....######.....",
    ".....######.....",
    "......####......",
    "......####......",
    "......#####.....",
    "......#####.....",
    ".......###......",
    "................",
    "................",
    "................",
  } },
  { key = "shoe_S", label = "Sole (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    ".......##.......",
    "......####......",
    "......####......",
    ".......##.......",
    ".......###......",
    ".......##.......",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "rabbit_L", label = "Long foot (large)", rows = {
    "................",
    ".....#..#..#....",
    "....##.###.##...",
    "....##.###.##...",
    ".....#######....",
    "....#########...",
    "....#########...",
    "....#########...",
    "....#########...",
    "....#########...",
    ".....#######....",
    ".....#######....",
    ".....#######....",
    "......#####.....",
    "................",
    "................",
  } },
  { key = "rabbit_M", label = "Long foot (medium)", rows = {
    "................",
    "................",
    "................",
    ".......#........",
    ".....#.#.#......",
    ".....#####......",
    "....#######.....",
    "....#######.....",
    "....#######.....",
    "....#######.....",
    ".....#####......",
    ".....#####......",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "frog_L", label = "Frog (large)", rows = {
    "................",
    ".#............#.",
    ".##..#....#..##.",
    "..#..#....#..#..",
    "...#.#....#.#...",
    "....#.#..#.#....",
    ".....######.....",
    ".....######.....",
    "....########....",
    "....########....",
    ".....######.....",
    "......####......",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "frog_M", label = "Frog (medium)", rows = {
    "................",
    "................",
    "................",
    "..#..#....#..#..",
    "...#.#....#.#...",
    "....#.#..#.#....",
    ".....######.....",
    ".....######.....",
    "....########....",
    ".....######.....",
    "......####......",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "frog_S", label = "Frog (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    ".....#....#.....",
    "......#..#......",
    "......####......",
    "......####......",
    ".......##.......",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "root_L", label = "Roots (large)", rows = {
    "................",
    "................",
    "....##....##....",
    "....###..###....",
    ".##.########.##.",
    ".##############.",
    "..############..",
    "..############..",
    ".##############.",
    ".##############.",
    "..############..",
    "..####.##.####..",
    ".###...##...###.",
    ".##.........##..",
    "................",
    "................",
  } },
  { key = "root_M", label = "Roots (medium)", rows = {
    "................",
    "................",
    "................",
    "................",
    ".....#....#.....",
    "...#.######.#...",
    "...##########...",
    "....########....",
    "...##########...",
    "...##########...",
    "....###..###....",
    "...##......##...",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "spike_L", label = "Rock (large)", rows = {
    "................",
    "..#......#......",
    "..##....###.....",
    "..###..#####....",
    "..###########...",
    "..############..",
    "...###########..",
    "...##########...",
    "...###########..",
    "..############..",
    "..###########...",
    "...####..###....",
    "....##....#.....",
    "................",
    "................",
    "................",
  } },
  { key = "spike_M", label = "Rock (medium)", rows = {
    "................",
    "................",
    "................",
    "...#.....#......",
    "...##...###.....",
    "...###.#####....",
    "...##########...",
    "...##########...",
    "....#########...",
    "....########....",
    "...#########....",
    "...#########....",
    "....###..##.....",
    "................",
    "................",
    "................",
  } },
  { key = "spike_S", label = "Rock (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    ".....#...#......",
    ".....##.###.....",
    ".....#######....",
    "......######....",
    ".....#######....",
    "......##.##.....",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "nub_M", label = "Round nub (medium)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    ".....######.....",
    "....########....",
    "...##########...",
    "...##########...",
    "...##########...",
    "...##########...",
    "....########....",
    ".....######.....",
    "................",
    "................",
    "................",
  } },
  { key = "nub_S", label = "Round nub (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "......####......",
    ".....######.....",
    ".....######.....",
    ".....######.....",
    "......####......",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "dots_M", label = "Insect legs (medium)", rows = {
    "................",
    "................",
    "................",
    "....##....##....",
    "....##....##....",
    "................",
    "...##......##...",
    "...##......##...",
    "................",
    "....##....##....",
    "....##....##....",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
  { key = "dots_S", label = "Insect legs (small)", rows = {
    "................",
    "................",
    "................",
    "................",
    "................",
    ".....#....#.....",
    "................",
    "....#......#....",
    "................",
    ".....#....#.....",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
  } },
}
M.BY_KEY = {}
for _, rec in ipairs(M.LIBRARY) do M.BY_KEY[rec.key] = rec end
M.NONE = "none"
-- The game's own Pokemon (with prints of their own): FireRed's numbering.
M.GAME_FIRST, M.GAME_LAST = 1, 411

function M.paths(index)
  assert(type(index) == "number" and index >= 0 and index % 1 == 0, "Invalid species index")
  return {
    "data/generated/gba/pokemon/pokedex/footprints/" .. index .. ".rgba", -- FireRed / LeafGreen
    "data/generated/gba/pokemon/footprints/" .. index .. ".rgba",         -- Ruby / Sapphire / Emerald
  }
end

-- 16 x 16 rgba bytes: black print on clear, as the game keeps them.
local ON, OFF = string.char(0, 0, 0, 255), string.char(0, 0, 0, 0)
function M.bytes(key)
  if key == M.NONE then return string.rep(OFF, M.SIZE * M.SIZE) end
  local rec = M.BY_KEY[key]
  if not rec then return nil end
  local out = {}
  for y = 1, M.SIZE do
    local row = rec.rows[y]
    for x = 1, M.SIZE do out[#out + 1] = row:sub(x, x) == "#" and ON or OFF end
  end
  return table.concat(out)
end

local function assetFor(S, index)
  local assets = (S.project or {}).gen3Assets or {}
  for _, path in ipairs(M.paths(index)) do
    if assets[path] then return assets[path], path end
  end
end

local function fromOf(S, index)
  local from = ((S.project or {}).gen3FootprintFrom or {})[index]
  return type(from) == "number" and from or nil
end

-- The game's own print for a Pokemon (from the player's copy of the game).
function M.gameBytes(S, index)
  local read = S.data and S.data._gen3Read
  if not read then return nil end
  for _, path in ipairs(M.paths(index)) do
    local ok, bytes = pcall(read, path)
    if ok and type(bytes) == "string" and #bytes == M.SIZE * M.SIZE * 4 then return bytes end
  end
end

-- What this Pokemon uses: kind = "library" (key), "none", "custom", "from"
-- (another Pokemon's game print: from) or "game".
function M.current(S, index)
  local from = fromOf(S, index)
  if from then return { kind = "from", from = from } end
  local asset = assetFor(S, index)
  if not asset then return { kind = "game" } end
  local key = asset.print or tostring(asset.file):match("^" .. M.DIR:gsub("%p", "%%%0") .. "([%w_]+)%.rgba$")
  if key == M.NONE then return { kind = "none", key = key } end
  if key and M.BY_KEY[key] then return { kind = "library", key = key } end
  return { kind = "custom", file = asset.file }
end

-- The print's bytes as the game would show it (nil: none to show).
function M.read(S, index)
  local cur = M.current(S, index)
  if cur.kind == "from" then return M.gameBytes(S, cur.from) end
  if cur.kind == "library" or cur.kind == "none" then return M.bytes(cur.key) end
  if cur.kind == "custom" then
    if S.path then return IO.readText(S.path .. "/" .. cur.file) end
    return nil
  end
  return M.gameBytes(S, index)
end

local function clear(S, index)
  if S.project.gen3Assets then
    for _, path in ipairs(M.paths(index)) do S.project.gen3Assets[path] = nil end
  end
  if S.project.gen3FootprintFrom then
    S.project.gen3FootprintFrom[index] = nil
    if next(S.project.gen3FootprintFrom) == nil then S.project.gen3FootprintFrom = nil end
  end
  S.data._g3FootprintImages = nil
end

local function point(S, index, rel, extra)
  clear(S, index)
  S.project.gen3Assets = S.project.gen3Assets or {}
  for _, path in ipairs(M.paths(index)) do
    local rec = { file = rel, width = M.SIZE, height = M.SIZE }
    for k, v in pairs(extra or {}) do rec[k] = v end
    S.project.gen3Assets[path] = rec
  end
end

-- Use one of the editor's prints (or "none"). The print is written into the
-- mod's folder the first time a Pokemon uses it.
function M.use(S, index, key)
  if not S.path then return nil, "Save the project before choosing a footprint" end
  local bytes = M.bytes(key)
  if not bytes then return nil, "Unknown footprint " .. tostring(key) end
  local rel = M.DIR .. key .. ".rgba"
  if IO.readText(S.path .. "/" .. rel) ~= bytes then
    IO.ensureDirectory(S.path .. "/" .. M.DIR)
    local ok, err = IO.writeText(S.path .. "/" .. rel, bytes)
    if not ok then return nil, err end
  end
  point(S, index, rel, { print = key })
  return true
end

-- Use another Pokemon's print from the game (its own index: back to the
-- game's own print).
function M.useGame(S, index, from)
  assert(type(from) == "number" and from >= M.GAME_FIRST and from <= M.GAME_LAST and from % 1 == 0, "Invalid game Pokemon")
  clear(S, index)
  if from == index then return true end
  S.project.gen3FootprintFrom = S.project.gen3FootprintFrom or {}
  S.project.gen3FootprintFrom[index] = from
  return true
end

-- A PNG of the user's own: 16 x 16 (or a square multiple of it, read as
-- big pixels). Any clear pixel stays clear; on a picture with no clear
-- pixels the dark ones are the print. It is stored black on clear, like the
-- game's, so every game colours it its own way.
function M.fromImage(img)
  local w, h = img:getWidth(), img:getHeight()
  if w ~= h or w % M.SIZE ~= 0 or w < M.SIZE then
    return nil, "Footprints must be 16 x 16 PNGs (or 32 x 32, 48 x 48 ... drawn with big pixels)"
  end
  local step = w / M.SIZE
  local clearPx = false
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local _, _, _, a = img:getPixel(x, y)
      if a < 0.5 then clearPx = true break end
    end
    if clearPx then break end
  end
  local out = {}
  for y = 0, M.SIZE - 1 do
    for x = 0, M.SIZE - 1 do
      local r, g, b, a = img:getPixel(x * step + math.floor(step / 2), y * step + math.floor(step / 2))
      local on
      if clearPx then on = a >= 0.5 else on = (r * 0.3 + g * 0.59 + b * 0.11) < 0.5 end
      out[#out + 1] = on and ON or OFF
    end
  end
  return table.concat(out)
end

function M.import(S, index, picked)
  if not S.path then return nil, "Save the project before importing a footprint" end
  local ok, img = pcall(function()
    return love.image.newImageData(love.filesystem.newFileData(assert(IO.readText(picked)), "footprint.png"))
  end)
  if not ok then return nil, "Could not read that PNG" end
  local bytes, err = M.fromImage(img)
  if not bytes then return nil, err end
  local rel = M.DIR .. "own_" .. index .. ".rgba"
  IO.ensureDirectory(S.path .. "/" .. M.DIR)
  local saved, werr = IO.writeText(S.path .. "/" .. rel, bytes)
  if not saved then return nil, werr end
  -- (stamp: the preview notices a new picture under the same name)
  point(S, index, rel, { stamp = os.time() })
  return true
end

function M.export(S, index)
  if not S.path then return nil, "Save the project before exporting a footprint" end
  local bytes = M.read(S, index)
  if not bytes then return nil, "This Pokemon has no footprint to export" end
  local img = love.image.newImageData(M.SIZE, M.SIZE, "rgba8", bytes)
  local dest = S.path .. "/assets/gen3-export/pokemon/footprints/" .. index .. ".png"
  IO.ensureDirectory(dest:match("^(.*)/"))
  local saved, err = IO.writeText(dest, img:encode("png"):getString())
  if not saved then return nil, err end
  return dest
end

-- Back to the game's own print.
function M.revert(S, index)
  clear(S, index)
end

-- A signature of every footprint choice (the preview reloads on a change).
function M.signature(project)
  local parts = {}
  for path, rec in pairs((project or {}).gen3Assets or {}) do
    if path:find("/footprints/", 1, true) then
      parts[#parts + 1] = path .. "=" .. tostring(rec.file) .. "#" .. tostring(rec.stamp or "")
    end
  end
  for index, from in pairs((project or {}).gen3FootprintFrom or {}) do
    parts[#parts + 1] = "from:" .. tostring(index) .. "=" .. tostring(from)
  end
  table.sort(parts)
  return table.concat(parts, ";")
end

-- The path the game should read in place of `path` (another Pokemon's game
-- print), or nil. `path` may carry the game's cache prefix.
function M.redirect(from, path)
  local head, index = tostring(path):match("^(.-pokemon/pokedex/footprints/)(%d+)%.rgba$")
  if not head then head, index = tostring(path):match("^(.-pokemon/footprints/)(%d+)%.rgba$") end
  local src = index and from[tonumber(index)]
  if src then return head .. src .. ".rgba" end
end

-- ---------------------------------------------------------------- export

-- Another Pokemon's game print, in the game: the read of this Pokemon's
-- print becomes a read of that one's, from the player's own game files.
M.source = [=[
do
  local from = __FROM__
  local Runtime = require("src.mods.Runtime")
  local Cache = require("src.import.CacheFs")
  -- the same one cache dispatcher the editor's other pictures use
  if type(Cache.readAt) == "function" then
    if not Cache._contentEditorBridgeAt then
      Cache._contentEditorBridgeAt = true
      local readAt = Cache.readAt
      Cache.readAt = function(path) return Runtime.call("editor.gen3.cache", readAt, path) end
    end
  elseif not Cache._contentEditorBridge then
    Cache._contentEditorBridge = true
    local read = Cache.read
    Cache.read = function(path) return Runtime.call("editor.gen3.cache", read, path) end
  end
  local function redirect(path)
    local head, index = tostring(path):match("^(.-pokemon/pokedex/footprints/)(%d+)%.rgba$")
    if not head then head, index = tostring(path):match("^(.-pokemon/footprints/)(%d+)%.rgba$") end
    local src = index and from[tonumber(index)]
    if src then return head .. src .. ".rgba" end
  end
  mod.hooks:wrap("editor.gen3.cache", function(proceed, path)
    return proceed(redirect(path) or path)
  end)
end
]=]

function M.emit(p, encode, out)
  local from = p.gen3FootprintFrom
  if type(from) ~= "table" or next(from) == nil then return end
  for index, src in pairs(from) do
    assert(type(index) == "number" and index >= 0 and index % 1 == 0, "Invalid footprint Pokemon")
    assert(type(src) == "number" and src >= M.GAME_FIRST and src <= M.GAME_LAST and src % 1 == 0,
      "A footprint from the game must name one of the game's Pokemon")
  end
  out[#out + 1] = (M.source:gsub("__FROM__", function() return encode(from) end))
end

-- ---------------------------------------------------------------- drawing

-- (bytes: the bytes, or a function giving them, read only when not cached)
local function image(S, cacheKey, bytes)
  S.data._g3FootprintImages = S.data._g3FootprintImages or {}
  local cache = S.data._g3FootprintImages
  if cache[cacheKey] == nil then
    if type(bytes) == "function" then bytes = bytes() end
    local img = false
    if type(bytes) == "string" and #bytes == M.SIZE * M.SIZE * 4 then
      local ok, made = pcall(function()
        local i = love.graphics.newImage(love.image.newImageData(M.SIZE, M.SIZE, "rgba8", bytes))
        i:setFilter("nearest", "nearest")
        return i
      end)
      if ok then img = made end
    end
    cache[cacheKey] = img
  end
  return cache[cacheKey] or nil
end

-- The game's Pokemon that have a print, in index order: { index, name, bytes }.
function M.gamePrints(S)
  if S.data._g3GamePrints then return S.data._g3GamePrints end
  local names = {}
  for id, rec in pairs(S.data.pokemon or {}) do
    local i = tonumber(type(rec) == "table" and rec.index)
    if i and not names[i] then names[i] = tostring(rec.name or id) end
  end
  local blank = M.bytes(M.NONE)
  local out = {}
  for i = M.GAME_FIRST, M.GAME_LAST do
    local bytes = M.gameBytes(S, i)
    if bytes and bytes ~= blank then out[#out + 1] = { index = i, name = names[i] or ("#" .. i), bytes = bytes } end
  end
  S.data._g3GamePrints = out
  return out
end

local function gameName(S, index)
  for _, row in ipairs(M.gamePrints(S)) do if row.index == index then return row.name end end
  return "#" .. tostring(index)
end

-- What a Pokemon's print is, in words.
function M.describe(S, index)
  local cur = M.current(S, index)
  if cur.kind == "game" then return "Its own print from the game", "game" end
  if cur.kind == "none" then return "No print (no feet)", "none" end
  if cur.kind == "custom" then return "Your own picture", "PNG" end
  if cur.kind == "from" then return gameName(S, cur.from) .. "'s print", "from the game" end
  return (M.BY_KEY[cur.key] and M.BY_KEY[cur.key].label or tostring(cur.key)), "editor print"
end

local PAPER = { 248 / 255, 240 / 255, 216 / 255, 1 }
local function tile(img, x, y, size)
  love.graphics.setColor(PAPER)
  love.graphics.rectangle("fill", x, y, size, size, 3, 3)
  if img then
    local scale = math.floor(size / M.SIZE)
    if scale < 1 then scale = size / M.SIZE end
    local off = math.floor((size - M.SIZE * scale) / 2)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(img, x + off, y + off, 0, scale, scale)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

local function printOf(S, index)
  local cur = M.current(S, index)
  local key = "pick:" .. index .. ":" .. cur.kind .. ":" .. tostring(cur.key or cur.file or cur.from) .. ":" .. M.signature(S.project)
  return image(S, key, function() return M.read(S, index) end)
end

-- A Pokemon's print, small (the Entries list).
function M.thumb(S, index, x, y, size)
  tile(printOf(S, index), x, y, size)
end

-- The footprint on a Pokemon's entry, as one line: the print, what it is,
-- Change... and No print. Returns the bottom.
function M.drawRow(S, App, index, x, y, w, s, open)
  local K = require("Kit")
  local PAL = require("Theme").PAL
  if type(index) ~= "number" then return y end
  K.text("small", "Footprint", x, y, PAL.heading)
  y = y + 24 * s
  local big = 48 * s
  tile(printOf(S, index), x, y, big)
  local tx = x + big + 12 * s
  local what, from = M.describe(S, index)
  K.text("small", what, tx, y, PAL.text)
  K.text("micro", from, tx + (K.textWidth("small", what) or 100 * s) + 10 * s, y + 3 * s, PAL.muted)
  if K.button(tx, y + 22 * s, 110 * s, 26 * s, "Change...", { kind = "primary", font = "micro",
      tooltip = "Pick one of the editor's prints, another Pokemon's from the game, or your own PNG" }) then
    open()
  end
  local cur = M.current(S, index)
  if K.button(tx + 118 * s, y + 22 * s, 100 * s, 26 * s, "No print", { kind = "ghost", font = "micro",
      enabled = cur.kind ~= "none", tooltip = "For Pokemon with no feet" }) then
    local ok, err = M.use(S, index, M.NONE)
    if ok then App.markDirty() else S.status = tostring(err) end
  end
  return y + big + 8 * s
end

local SIZES = { { "S", "Small" }, { "M", "Medium" }, { "L", "Large" } }

-- Changing the footprint: where the print comes from, then the prints to
-- click. `close` is called by Done. Returns the bottom.
function M.drawPicker(S, App, index, x, y, w, s, close)
  local K = require("Kit")
  local PAL = require("Theme").PAL
  if type(index) ~= "number" then return y end
  local function seg(sx, sy, opts, current, onPick, tips)
    for i, o in ipairs(opts) do
      local lw = (K.textWidth("micro", o[2]) or 80 * s) + 22 * s
      if K.button(sx, sy, lw, 26 * s, o[2], { kind = current == o[1] and "primary" or "ghost", font = "micro",
          tooltip = tips and tips[i] or nil }) then onPick(o[1]) end
      sx = sx + lw + 4 * s
    end
    return sx
  end
  K.text("small", "Footprint", x, y, PAL.heading)
  if K.button(x + w - 90 * s, y - 4 * s, 90 * s, 26 * s, "Done", { kind = "primary", font = "micro" }) then close() end
  y = y + 26 * s
  local big = 56 * s
  tile(printOf(S, index), x, y, big)
  local what, from = M.describe(S, index)
  K.text("small", "Now: " .. what, x + big + 12 * s, y + 6 * s, PAL.text)
  K.text("micro", from .. " · click a print below to use it; the preview changes straight away", x + big + 12 * s, y + 28 * s, PAL.muted)
  y = y + big + 12 * s

  local cur = M.current(S, index)
  local source = S.g3FootprintTab
  if source ~= "editor" and source ~= "game" and source ~= "png" then
    source = (cur.kind == "from" or cur.kind == "game") and "game" or cur.kind == "custom" and "png" or "editor"
  end
  local rx = seg(x, y, { { "editor", "The editor's prints" }, { "game", "From a game Pokemon" }, { "png", "Your own PNG" } }, source,
    function(v) S.g3FootprintTab = v; source = v end,
    { "Drawn for the editor in the game's style; saved into the mod",
      "Another Pokemon's print, read from the player's own game: the mod carries no copy",
      "A 16 x 16 picture of your own" })
  local size = S.g3FootprintSize
  if size ~= "S" and size ~= "M" and size ~= "L" then
    size = cur.kind == "library" and cur.key:match("_(%a)$") or "L"
  end
  if source == "editor" then
    seg(math.max(rx + 12 * s, x + w - 3 * 76 * s), y, SIZES, size, function(v) S.g3FootprintSize = v; size = v end)
  end
  y = y + 36 * s

  local cell = 38 * s
  local gap = 5 * s
  local perRow = math.max(1, math.floor((w + gap) / (cell + gap)))
  local items = {}
  if source == "editor" then
    for _, rec in ipairs(M.LIBRARY) do
      if rec.key:match("_(%a)$") == size then
        items[#items + 1] = { key = "lib:" .. rec.key, bytes = function() return M.bytes(rec.key) end, tip = rec.label,
          on = cur.kind == "library" and cur.key == rec.key,
          pick = function()
            local ok, err = M.use(S, index, rec.key)
            if ok then App.markDirty() else S.status = tostring(err) end
          end }
      end
    end
  elseif source == "game" then
    local find = K.textfield("g3_footprint_find", x, y, math.min(w, 240 * s), 26 * s, S.g3FootprintFind or "", "find a Pokemon")
    if find ~= S.g3FootprintFind then S.g3FootprintFind = find; S.g3FootprintPage = 0 end
    y = y + 34 * s
    local q = (S.g3FootprintFind or ""):lower()
    local found = {}
    for _, row in ipairs(M.gamePrints(S)) do
      if q == "" or row.name:lower():find(q, 1, true) or tostring(row.index) == q then found[#found + 1] = row end
    end
    if #found == 0 then
      K.text("micro", next(M.gamePrints(S)) and "No game Pokemon by that name." or "No prints found in your game files.", x, y, PAL.muted)
      y = y + 24 * s
    else
      local perPage = perRow * 4
      local pages = math.max(1, math.ceil(#found / perPage))
      local page = math.max(0, math.min(S.g3FootprintPage or 0, pages - 1))
      S.g3FootprintPage = page
      for i = page * perPage + 1, math.min(#found, (page + 1) * perPage) do
        local row = found[i]
        local own = row.index == index
        items[#items + 1] = { key = "game:" .. row.index, bytes = function() return row.bytes end, tip = row.name .. (own and " (its own)" or ""),
          on = (cur.kind == "from" and cur.from == row.index) or (own and cur.kind == "game"),
          pick = function() M.useGame(S, index, row.index); App.markDirty() end }
      end
      if pages > 1 then
        local rows = math.ceil(#items / perRow)
        local py = y + rows * (cell + gap) + 2 * s
        if K.button(x, py, 70 * s, 24 * s, "< Back", { kind = "ghost", font = "micro", enabled = page > 0 }) then S.g3FootprintPage = page - 1 end
        K.text("micro", (page + 1) .. " / " .. pages, x + 80 * s, py + 5 * s, PAL.muted)
        if K.button(x + 130 * s, py, 70 * s, 24 * s, "Next >", { kind = "ghost", font = "micro", enabled = page < pages - 1 }) then S.g3FootprintPage = page + 1 end
      end
    end
  else
    K.text("micro", "16 x 16 PNG (or 32 x 32, 48 x 48 ... drawn with big pixels). Clear pixels stay clear; the rest is the print.", x, y, PAL.muted)
    K.text("micro", "It's kept black on clear like the game's own, so each game colours it its own way.", x, y + 16 * s, PAL.muted)
    y = y + 40 * s
    if K.button(x, y, 150 * s, 28 * s, "Choose a PNG...", { kind = "primary", font = "micro" }) then
      App.pickFile("Import a footprint (16 x 16 PNG)", "PNG (*.png)|*.png", function(picked)
        if not picked then return end
        local ok, err = M.import(S, index, picked)
        if ok then App.markDirty(); S.status = "Imported the footprint; Save to keep it" else S.status = tostring(err) end
      end)
    end
    if K.button(x + 158 * s, y, 170 * s, 28 * s, "Save this print as PNG", { kind = "ghost", font = "micro",
        tooltip = "To draw over it: it goes in the mod's gen3-export folder" }) then
      local dest, err = M.export(S, index)
      S.status = dest and ("Saved " .. dest) or tostring(err)
    end
    y = y + 40 * s
  end
  for i, it in ipairs(items) do
    local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
    local cx, cy = x + col * (cell + gap), y + row * (cell + gap)
    if K.button(cx, cy, cell, cell, "", { kind = it.on and "primary" or "ghost", tooltip = it.tip }) then it.pick() end
    tile(image(S, it.key, it.bytes), cx + 3 * s, cy + 3 * s, cell - 6 * s)
  end
  if #items > 0 then
    local rows = math.ceil(#items / perRow)
    y = y + rows * (cell + gap) + (source == "game" and 30 * s or 0) + 6 * s
  end
  -- the two plain choices
  if K.button(x, y, 150 * s, 28 * s, "No print (no feet)", { kind = cur.kind == "none" and "primary" or "ghost", font = "micro" }) then
    local ok, err = M.use(S, index, M.NONE)
    if ok then App.markDirty() else S.status = tostring(err) end
  end
  if K.button(x + 158 * s, y, 210 * s, 28 * s, "Its own print from the game", { kind = cur.kind == "game" and "primary" or "ghost",
      font = "micro", tooltip = "New Pokemon have none of their own" }) then
    M.revert(S, index); App.markDirty()
  end
  return y + 40 * s
end

return M
