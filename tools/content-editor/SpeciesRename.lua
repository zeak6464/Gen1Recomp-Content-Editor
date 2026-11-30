-- Renaming a Pokemon's ID (POKEMON tab > Basics > ID): new species and custom
-- forms. Every place in the project that names the Pokemon by its ID follows:
-- its form family row, evolutions, trainers, wild tables, gifts, starters,
-- the Gen 3 export tables and so on. Applied once, when typing is finished.
local M = {}

-- Fields that hold words for people to read, not IDs.
local WORDS = { name = true, label = true, text = true, description = true, description2 = true,
  kind = true, category = true, title = true, message = true, nickname = true }

function M.clean(text)
  return (tostring(text or ""):upper():gsub("%s+", "_"):gsub("[^%w_]", ""))
end

--- nil when `new` can be used for `old`, else why not.
function M.problem(S, old, new)
  if new == "" then return "Type an ID" end
  if not new:match("^[A-Z_][A-Z0-9_]*$") then return "An ID uses letters, numbers and _ and can't start with a number" end
  if new == old then return nil end
  local function taken(bag) return type(bag) == "table" and bag[new] ~= nil end
  if taken(S.project and S.project.pokemon) or taken(S.data and S.data.pokemon) then
    return new .. " is already a Pokemon"
  end
  if taken(S.project and S.project.gen3Forms) then return new .. " is already a form family" end
  return nil
end

local function walk(t, old, new, seen, count)
  if seen[t] then return end
  seen[t] = true
  local moved = {}
  for k, v in pairs(t) do
    if type(v) == "string" then
      if v == old and not WORDS[k] then
        t[k] = new
        count.n = count.n + 1
      end
    elseif type(v) == "table" then
      walk(v, old, new, seen, count)
    end
    if k == old and t[new] == nil then moved[#moved + 1] = k end
  end
  for _, k in ipairs(moved) do
    t[new], t[k] = t[k], nil
    count.n = count.n + 1
  end
end

--- Rename `old` to `new` everywhere in the project. Returns true, or false and why.
function M.rename(S, old, new)
  new = M.clean(new)
  local why = M.problem(S, old, new)
  if why then return false, why end
  if new == old then return false end
  if not (S.project and S.project.pokemon and S.project.pokemon[old]) then return false, "Only the project's own Pokemon can be renamed" end
  local count = { n = 0 }
  walk(S.project, old, new, {}, count)
  -- editor-only state that is keyed by ID
  for _, key in ipairs({ "g3FormSelection" }) do
    if type(S[key]) == "table" and S[key][old] ~= nil and S[key][new] == nil then S[key][new], S[key][old] = S[key][old], nil end
  end
  if S.pokemonId == old then S.pokemonId = new end
  if S.data then S.data._g3IconImages = nil end
  pcall(function() require("Preview").invalidate() end)
  return true, count.n
end

return M
