-- ROM imports for Playtest: copies imports made in the game's launcher to the
-- editor's own save folder, the only place a playtest reads them from.

local M = {}

local SEP = package.config:sub(1, 1)

local function trim(path)
  return (tostring(path or ""):gsub("[/\\]+$", ""))
end

local function same(a, b)
  a, b = trim(a):gsub("\\", "/"), trim(b):gsub("\\", "/")
  if SEP == "\\" then a, b = a:lower(), b:lower() end
  return a == b
end

local function folder(root, prefix)
  return trim(root) .. SEP .. (trim(prefix):gsub("/", SEP))
end

M.MARKER = "rom-cache.complete"

-- Does `root` hold a finished import under `prefix` ("emerald/")?
function M.has(root, prefix, exists)
  if trim(root) == "" or trim(prefix) == "" then return false end
  local base = folder(root, prefix) .. SEP
  return exists(base .. M.MARKER)
    and exists(base .. "data" .. SEP .. "generated" .. SEP .. "maps.lua") and true or false
end

-- The games a playtest of this project reads: a list of groups, any one game
-- of a group is enough. `links`: fr / em / hoenn = the project reads a
-- FireRed or LeafGreen, an Emerald, or any Ruby / Sapphire / Emerald import.
function M.groups(version, links)
  local out = { { version } }
  links = links or {}
  if links.fr then out[#out + 1] = { "firered", "leafgreen" } end
  if links.em then out[#out + 1] = { "emerald" } end
  if links.hoenn then out[#out + 1] = { "emerald", "ruby", "sapphire" } end
  return out
end

-- What to copy: a list of { version =, from =, to = } (folders).
-- opts: saveDir, roots (folders to look in), groups, prefixOf(version), exists(path).
function M.plan(opts)
  local out, planned = {}, {}
  for _, group in ipairs(opts.groups or {}) do
    local have = false
    for _, version in ipairs(group) do
      if planned[version] or M.has(opts.saveDir, opts.prefixOf(version), opts.exists) then have = true end
    end
    if not have then
      for _, version in ipairs(group) do
        local prefix = opts.prefixOf(version)
        local found
        for _, root in ipairs(opts.roots or {}) do
          if not same(root, opts.saveDir) and M.has(root, prefix, opts.exists) then found = root; break end
        end
        if found then
          out[#out + 1] = { version = version, from = folder(found, prefix), to = folder(opts.saveDir, prefix) }
          planned[version] = true
          break
        end
      end
    end
  end
  return out
end

-- The command that copies one import, without its marker file.
-- Returns the command and the highest exit code that still means success.
function M.command(entry, windows)
  if windows then
    return string.format('robocopy "%s" "%s" /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP /XF %s',
      entry.from, entry.to, M.MARKER), 7
  end
  return string.format('mkdir -p "%s" && (cd "%s" && tar cf - --exclude %s .) | (cd "%s" && tar xf -)',
    entry.to, entry.from, M.MARKER, entry.to), 0
end

local function copyFile(from, to)
  local input = io.open(from, "rb")
  if not input then return false, "cannot read " .. from end
  local data = input:read("*a")
  input:close()
  local output = io.open(to, "wb")
  if not output then return false, "cannot write " .. to end
  local ok = output:write(data or "")
  output:close()
  return ok and true or false, ok and nil or ("cannot write " .. to)
end

-- Copy every import in `plan`. The marker goes last, so a copy that stops
-- halfway is not taken for a whole import. `run(command)` = ProcessRunner.run.
function M.copy(plan, run, windows)
  for _, entry in ipairs(plan) do
    local command, limit = M.command(entry, windows)
    local ok, output, code = run(command)
    code = tonumber(code) or (ok and 0 or 1)
    if code > limit then
      return false, "could not copy the " .. tostring(entry.version) .. " import: "
        .. tostring(output or ""):gsub("%s+$", "")
    end
    local done, err = copyFile(entry.from .. SEP .. M.MARKER, entry.to .. SEP .. M.MARKER)
    if not done then return false, err end
  end
  return true
end

return M
