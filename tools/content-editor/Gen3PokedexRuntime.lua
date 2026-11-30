-- Export source (not bytecode): the Pokedex lists a mod defines (Gen3Pokedex,
-- the POKEDEX tab). One National list with a number for every Pokemon, and
-- any number of regional dexes with their own numbering; the player swaps
-- between the ones that are unlocked with L / R on the Pokedex list.
-- Only numbers and names are carried in the mod; the screens stay the game's.
local M = {}

-- the numero sign the game prints before a dex number (UTF-8 bytes, so this
-- file stays plain ASCII inside the exported mod)
local NUMERO = "\226\132\150"

local function has(list, v)
  for _, x in ipairs(list or {}) do if x == v then return true end end
  return false
end

--- The lists, worked out with no game behind them (also used by the tests).
-- cfg = { national = {species...}, nationalName, nationalUnlock, nationalFlag,
--   dexes = { {key, name, list = {species...}, unlock, flag, prefixes, include, exclude} } }
-- env = { seen(species), caught(species), flag(n), visited(key), nationalGame() }
function M.core(cfg, env)
  local C = { dexes = {} }
  local function make(key, name, list, isNational)
    local d = { key = key, name = name, list = {}, number = {}, isNational = isNational }
    for _, sp in ipairs(list or {}) do
      sp = tonumber(sp)
      if sp and sp > 0 and not d.number[sp] then
        d.list[#d.list + 1] = sp
        d.number[sp] = #d.list
      end
    end
    return d
  end
  for i, raw in ipairs(cfg.dexes or {}) do
    local d = make(raw.key or ("dex" .. i), raw.name or ("Dex " .. i), raw.list, false)
    d.unlock, d.flag = raw.unlock or "always", tonumber(raw.flag)
    d.prefixes, d.include, d.exclude = raw.prefixes or {}, raw.include or {}, raw.exclude or {}
    C.dexes[#C.dexes + 1] = d
  end
  C.national = make("national", cfg.nationalName or "National", cfg.national, true)
  C.national.unlock, C.national.flag = cfg.nationalUnlock or "game", tonumber(cfg.nationalFlag)

  --- The dex whose region a map is in: an explicit add, else the longest prefix.
  function C.ownerOf(mapId)
    if type(mapId) ~= "string" then return nil end
    for _, d in ipairs(C.dexes) do
      if has(d.include, mapId) then return d end
    end
    local best, bestLen
    for _, d in ipairs(C.dexes) do
      if not has(d.exclude, mapId) then
        for _, p in ipairs(d.prefixes) do
          if #p > 0 and mapId:sub(1, #p) == p and (not bestLen or #p > bestLen) then best, bestLen = d, #p end
        end
      end
    end
    return best
  end

  function C.unlocked(d)
    if d.isNational then
      if #d.list == 0 then return false end
      if d.unlock == "always" then return true end
      if d.unlock == "flag" then return d.flag ~= nil and env.flag(d.flag) == true end
      return env.nationalGame() == true
    end
    if #d.list == 0 then return false end
    if d.unlock == "flag" then return d.flag ~= nil and env.flag(d.flag) == true end
    if d.unlock == "visit" then return env.visited(d.key) == true end
    return true
  end

  --- Regional dexes in the mod's order, then the National one.
  function C.available()
    local out = {}
    for _, d in ipairs(C.dexes) do
      if C.unlocked(d) then out[#out + 1] = d end
    end
    if C.unlocked(C.national) then out[#out + 1] = C.national end
    return out
  end

  function C.find(key)
    if key == "national" then return C.national end
    for _, d in ipairs(C.dexes) do if d.key == key then return d end end
    return nil
  end

  --- The dex to open on: the region the player stands in, else the last one
  -- they looked at, else the first one they have.
  function C.home(mapId, lastKey)
    local avail = C.available()
    if #avail == 0 then return nil, avail end
    local own = C.ownerOf(mapId)
    for _, d in ipairs(avail) do if d == own then return d, avail end end
    for _, d in ipairs(avail) do if d.key == lastKey then return d, avail end end
    return avail[1], avail
  end

  function C.step(avail, cur, delta)
    if #avail == 0 then return cur end
    local at = 1
    for i, d in ipairs(avail) do if d == cur then at = i end end
    return avail[((at - 1 + delta) % #avail) + 1]
  end

  --- The list as the game shows it: up to the last Pokemon seen.
  function C.shown(d)
    local last = 0
    for i, sp in ipairs(d.list) do
      if env.seen(sp) then last = i end
    end
    local out = {}
    for i = 1, last do out[i] = d.list[i] end
    return out
  end

  function C.counts(d)
    local seen, own = 0, 0
    for _, sp in ipairs(d.list) do
      if env.seen(sp) then seen = seen + 1 end
      if env.caught(sp) then own = own + 1 end
    end
    return seen, own, #d.list
  end

  --- The number to print for a Pokemon: its number in `d`, else its National
  -- number, else nothing (the caller keeps the game's).
  function C.numberFor(d, species)
    species = tonumber(species)
    if not species then return nil end
    return (d and d.number[species]) or C.national.number[species]
  end

  function C.listed(species)
    species = tonumber(species)
    if not species then return false end
    if C.national.number[species] then return true end
    for _, d in ipairs(C.dexes) do if d.number[species] then return true end end
    return false
  end

  return C
end

function M.install(mod, cfg)
  if type(cfg) ~= "table" then return end
  local okD, Dex = pcall(require, "src.core.game3.dex")
  local okP, Pokemon = pcall(require, "src.core.game3.pokemon")
  local okX, PokedexData = pcall(require, "src.core.game3.pokedex_data")
  if not (okD and okP and type(Dex) == "table" and type(Pokemon) == "table") then return end
  if not (okX and type(PokedexData) == "table") then PokedexData = nil end

  local St = { mapId = nil, cur = nil, avail = {}, drawing = false, gateOpen = false }
  local baseNational = PokedexData and PokedexData.isNationalUnlocked or nil

  local function session()
    local okF, Field = pcall(require, "src.core.game3.field")
    if okF and type(Field) == "table" and type(Field.getSession) == "function" then
      local okS, s = pcall(Field.getSession)
      if okS and type(s) == "table" then return s end
    end
    local Runtime = package.loaded["src.core.game3.runtime"]
    if type(Runtime) == "table" and type(Runtime.getSession) == "function" then
      local okS, s = pcall(Runtime.getSession)
      if okS and type(s) == "table" then return s end
    end
    return nil
  end
  local function saved()
    local s = session()
    if not s then return {} end
    s.modData = s.modData or {}
    local d = s.modData[mod.id] or {}
    s.modData[mod.id] = d
    d.pokedex = d.pokedex or {}
    d.pokedex.visited = d.pokedex.visited or {}
    return d.pokedex
  end
  local function dexSave()
    local s = session()
    return (St.dexSave) or (s and s.dex) or nil
  end
  local function flagSet(id)
    local okF, Flags = pcall(require, "src.core.game3.scripting.flags")
    if not (okF and type(Flags) == "table" and type(Flags.getFlag) == "function") then return false end
    local s = session()
    local Space = package.loaded["src.core.game3.scripting.space"]
    local store = (s and s.store) or (type(Space) == "table" and Space.store) or s
    if not store then return false end
    local ok, on = pcall(Flags.getFlag, store, nil, id)
    return ok and on == true
  end
  local function currentMap()
    if St.mapId then return St.mapId end
    local Map = package.loaded["src.core.game3.map"]
    return type(Map) == "table" and Map.current or nil
  end

  local core = M.core(cfg, {
    seen = function(sp)
      local d = dexSave()
      return d ~= nil and Dex.isSeen(d, sp) == true
    end,
    caught = function(sp)
      local d = dexSave()
      return d ~= nil and Dex.isCaught(d, sp) == true
    end,
    flag = flagSet,
    visited = function(key) return saved().visited[key] == true end,
    nationalGame = function()
      if not baseNational then return false end
      local ok, on = pcall(baseNational, session(), dexSave())
      return ok and on == true
    end,
  })
  if #core.dexes == 0 and #core.national.list == 0 then return end
  M.active = core

  local function pick()
    local sv = saved()
    St.cur, St.avail = core.home(currentMap(), sv.last)
    return St.cur
  end
  local function choose(d)
    St.cur = d
    if d then saved().last = d.key end
  end
  local function upper(text)
    return (tostring(text or ""):upper())
  end
  local function se(name)
    pcall(function()
      local Audio = require("src.core.game3.audio")
      local SE = require("src.core.game3.se_ids")
      if SE and SE[name] and Audio and Audio.playSe then Audio.playSe(SE[name]) end
    end)
  end

  mod.events:on("map.entered", function(e)
    local mapId = e and e.mapId
    if type(mapId) ~= "string" then return end
    St.mapId = mapId
    local d = core.ownerOf(mapId)
    if d then saved().visited[d.key] = true end
  end)

  -- A Pokemon on any of the mod's lists is recorded when met or caught, with
  -- or without the National Pokedex (FireRed / LeafGreen hold back everything
  -- past Kanto's 151 until then).
  for _, name in ipairs({ "registerEncounter", "registerCapture" }) do
    local base = Dex[name]
    if type(base) == "function" then
      Dex[name] = function(dex, species, ...)
        if core.listed(species) then
          St.gateOpen = true
          local res = { pcall(base, dex, species, ...) }
          St.gateOpen = false
          if not res[1] then error(res[2], 0) end
          return res[2]
        end
        return base(dex, species, ...)
      end
    end
  end
  if PokedexData and baseNational then
    PokedexData.isNationalUnlocked = function(sess, dex)
      if St.gateOpen then return true end
      -- the mod's own rule for the National list, when it has one
      if #core.national.list > 0 then return core.unlocked(core.national) end
      return baseNational(sess, dex)
    end
  end

  -- ---- FireRed / LeafGreen screen -----------------------------------------
  local function installFrlg()
    local okU, Pokedex = pcall(require, "src.ui.game3.pokedex")
    local okF, FrlgFont = pcall(require, "src.ui.game3.frlg_font")
    local okC, Chrome = pcall(require, "src.ui.game3.pokedex_chrome")
    local okR, RomText = pcall(require, "src.core.game3.rom_text")
    if not (okU and okF and PokedexData and type(Pokedex) == "table" and type(FrlgFont) == "table"
        and type(Pokedex.show) == "function" and type(Pokedex.handleInput) == "function"
        and type(Pokedex.draw) == "function" and type(PokedexData.getOrderList) == "function") then return false end

    local function numerical()
      return Pokedex.currentOrder == "numerical_kanto" or Pokedex.currentOrder == "numerical_national"
    end
    local function orderOf(d) return d.isNational and "numerical_national" or "numerical_kanto" end
    local function regionalHome()
      -- the dex the "regional" figures are for when the National one is open
      if St.cur and not St.cur.isNational then return St.cur end
      for _, d in ipairs(St.avail) do if not d.isNational then return d end end
      return St.cur
    end
    local function setCurrent(d)
      choose(d)
      Pokedex.currentOrder = orderOf(d)
      Pokedex.mode = d.isNational and "national" or "kanto"
    end

    local function rebuildModes()
      local rows = Pokedex.MODES
      if type(rows) ~= "table" then return end
      local out, placed = {}, false
      for _, row in ipairs(rows) do
        if row.id == "numerical_kanto" or row.id == "numerical_national" then
          if not placed then
            placed = true
            for _, d in ipairs(St.avail) do
              out[#out + 1] = { id = orderOf(d), type = "order", icon = "numerical", unlocked = true,
                label = "NUMERICAL: " .. upper(d.name), _dex = d }
            end
          end
        else
          out[#out + 1] = row
        end
      end
      Pokedex.MODES = out
    end

    local show = Pokedex.show
    Pokedex.show = function(dex, opts)
      St.screen = "frlg"
      St.dexSave = dex or (type(opts) == "table" and opts.session and opts.session.dex) or nil
      pick()
      local res = show(dex, opts)
      St.dexSave = Pokedex._dex or St.dexSave
      if St.cur then
        rebuildModes()
        if Pokedex.screen == "ordered_list" then
          local want = St.cur
          if Pokedex.currentOrder == "numerical_national" and core.unlocked(core.national) then want = core.national end
          if Pokedex.currentOrder == "numerical_kanto" then want = regionalHome() or want end
          setCurrent(want)
        end
        -- open with the cursor on the dex of the region the player is in
        for i, row in ipairs(Pokedex.MODES) do
          if row._dex == St.cur and Pokedex.screen == "mode_select" then
            Pokedex.modeCursor = i
            break
          end
        end
      end
      return res
    end
    if type(Pokedex.showRegistration) == "function" then
      local reg = Pokedex.showRegistration
      Pokedex.showRegistration = function(species, opts)
        St.screen = "frlg"
        St.dexSave = type(opts) == "table" and opts.session and opts.session.dex or nil
        pick()
        return reg(species, opts)
      end
    end
    if type(Pokedex.close) == "function" then
      local close = Pokedex.close
      Pokedex.close = function(...)
        St.screen, St.dexSave = nil, nil
        return close(...)
      end
    end

    local getOrderList = PokedexData.getOrderList
    PokedexData.getOrderList = function(orderKey, dex)
      if St.screen == "frlg" and St.cur and (orderKey == "numerical_kanto" or orderKey == "numerical_national") then
        local d = St.cur
        if orderKey == "numerical_national" then d = core.national
        elseif d.isNational then d = regionalHome() or d end
        if not dex then
          local all = {}
          for i, sp in ipairs(d.list) do all[i] = sp end
          return all
        end
        return core.shown(d)
      end
      return getOrderList(orderKey, dex)
    end

    local LIST_VISIBLE = 9
    local function clampList()
      local total = #core.shown(St.cur)
      Pokedex.listCursor = math.max(1, math.min(math.max(total, 1), Pokedex.listCursor or 1))
      Pokedex.cursor = Pokedex.listCursor
      if Pokedex.listCursor <= (Pokedex.listScroll or 0) then Pokedex.listScroll = Pokedex.listCursor - 1 end
      if Pokedex.listCursor > (Pokedex.listScroll or 0) + LIST_VISIBLE then
        Pokedex.listScroll = Pokedex.listCursor - LIST_VISIBLE
      end
      Pokedex.listScroll = math.max(0, Pokedex.listScroll or 0)
    end

    local handleInput = Pokedex.handleInput
    Pokedex.handleInput = function(input)
      if not (input and St.screen == "frlg" and St.cur) then return handleInput(input) end
      if Pokedex.screen == "mode_select" then
        local row = Pokedex.MODES and Pokedex.MODES[Pokedex.modeCursor]
        handleInput(input)
        if Pokedex.screen == "ordered_list" and row and row._dex then setCurrent(row._dex) end
        return
      end
      if Pokedex.screen == "ordered_list" and numerical() then
        local l, r = input:wasPressed("l"), input:wasPressed("r")
        if (l or r) and #St.avail > 1 then
          setCurrent(core.step(St.avail, St.cur, l and -1 or 1))
          Pokedex.listCursor, Pokedex.listScroll = 1, 0
          clampList()
          se("SE_SELECT")
          return
        end
        local left, right = input:wasPressed("left"), input:wasPressed("right")
        if left or right or l or r then
          -- (the game's own Kanto <-> National flip on left / right is replaced by L / R)
          Pokedex.listCursor = (Pokedex.listCursor or 1) + ((left or l) and -10 or 10)
          clampList()
          se("SE_PAGE")
          return
        end
      end
      return handleInput(input)
    end

    -- numbers, names and counts while the screen draws
    local draw = Pokedex.draw
    Pokedex.draw = function(...)
      if not (St.screen == "frlg" and St.cur) then return draw(...) end
      St.drawing = true
      local res = { pcall(draw, ...) }
      St.drawing = false
      if not res[1] then error(res[2], 0) end
      return res[2]
    end
    local fontDraw = FrlgFont.draw
    if type(fontDraw) == "function" then
      FrlgFont.draw = function(text, ...)
        if St.drawing and type(text) == "string" and text:find(NUMERO .. "%d") then
          -- (the game prints the species number on the regional list and the
          -- National number everywhere else)
          local regional = Pokedex.currentOrder == "numerical_kanto"
          text = text:gsub(NUMERO .. "(%d+)", function(digits)
            local n = tonumber(digits)
            local sp = n
            if not regional then sp = Pokemon.speciesFromNational(n) end
            local num = sp and core.numberFor(regional and regionalHome() or core.national, sp)
            if not num then return nil end
            return NUMERO .. string.format("%03d", num)
          end)
        end
        return fontDraw(text, ...)
      end
    end
    if okC and type(Chrome) == "table" and type(Chrome.drawHeader) == "function" then
      local header = Chrome.drawHeader
      Chrome.drawHeader = function(title, ...)
        if St.drawing and Pokedex.screen == "ordered_list" and numerical() and type(title) == "string" then
          title = upper(St.cur.name) .. " " .. title
          if #St.avail > 1 then title = "L< " .. title .. " >R" end
        end
        return header(title, ...)
      end
    end
    for _, name in ipairs({ "countSeen", "countCaught" }) do
      local base = Dex[name]
      if type(base) == "function" then
        Dex[name] = function(dex, mode)
          if St.drawing and St.screen == "frlg" and St.cur then
            local d = mode == "national" and core.national or regionalHome()
            if d then
              local seen, own = core.counts(d)
              return name == "countSeen" and seen or own
            end
          end
          return base(dex, mode)
        end
      end
    end
    if okR and type(RomText) == "table" and type(RomText.plain) == "function" then
      local plain = RomText.plain
      RomText.plain = function(key, ...)
        if St.drawing and St.screen == "frlg" and Pokedex.screen == "mode_select" then
          local d = regionalHome()
          if key == "gText_Kanto" and d then return upper(d.name) end
          if key == "gText_National" then return upper(core.national.name) end
        end
        return plain(key, ...)
      end
    end
    return true
  end

  -- ---- Ruby / Sapphire / Emerald screen -----------------------------------
  local function installRse()
    local okU, Pokedex = pcall(require, "src.ui.game3.rse.pokedex")
    local okL, List = pcall(require, "src.ui.game3.rse.pokedex_list")
    if not (okU and okL and type(Pokedex) == "table" and type(List) == "table"
        and type(Pokedex.show) == "function" and type(Pokedex.frame) == "function"
        and type(List.create) == "function" and type(List.counts) == "function") then return false end
    local okF, FrlgFont = pcall(require, "src.ui.game3.frlg_font")
    local okPal, Pal = pcall(require, "src.core.game3.pal_fade")

    local function natOf(sp) return Pokemon.national(sp) end
    local function speciesOf(nat)
      if type(Pokedex.speciesOf) == "function" then
        local sp = Pokedex.speciesOf(nat)
        if sp and sp ~= 0 then return sp end
        return nil
      end
      return Pokemon.speciesFromNational(nat)
    end
    local function counts(ctx, d)
      local seen, own = 0, 0
      for _, sp in ipairs(d.list) do
        local nat = natOf(sp)
        if nat then
          if ctx.seen(nat) then seen = seen + 1 end
          if ctx.owned(nat) then own = own + 1 end
        end
      end
      return { hoennSeen = seen, hoennOwned = own, nationalSeen = seen, nationalOwned = own }
    end

    local listCounts = List.counts
    List.counts = function(ctx)
      if St.screen == "rse" and St.cur then return counts(ctx, St.cur) end
      return listCounts(ctx)
    end

    local create = List.create
    List.create = function(ctx, dexMode, order)
      if not (St.screen == "rse" and St.cur) then return create(ctx, dexMode, order) end
      local d = St.cur
      local items, count = {}, 0
      if order == List.ORDER_NUMERICAL then
        local at, last = 0, 0
        for _, sp in ipairs(d.list) do
          local nat = natOf(sp)
          if nat then
            local seen = ctx.seen(nat)
            items[at] = { dexNum = nat, seen = seen, owned = ctx.owned(nat) }
            at = at + 1
            if seen then last = at end
          end
        end
        for i = last, at - 1 do items[i] = nil end
        count = last
      else
        local inDex = {}
        for _, sp in ipairs(d.list) do
          local nat = natOf(sp)
          if nat then inDex[nat] = true end
        end
        local function push(nat, seen, owned)
          items[count] = { dexNum = nat, seen = seen, owned = owned }
          count = count + 1
        end
        if order == List.ORDER_ALPHABETICAL then
          for _, nat in ipairs(ctx.orders.atoz or {}) do
            if inDex[nat] and ctx.seen(nat) then push(nat, true, ctx.owned(nat)) end
          end
        else
          local byWeight = order == List.ORDER_HEAVIEST or order == List.ORDER_LIGHTEST
          local src = (byWeight and ctx.orders.lightest or ctx.orders.smallest) or {}
          local reverse = order == List.ORDER_HEAVIEST or order == List.ORDER_TALLEST
          local n = #src
          for k = 1, n do
            local nat = src[reverse and (n - k + 1) or k]
            if inDex[nat] and ctx.owned(nat) then push(nat, true, true) end
          end
        end
      end
      return { items = items, count = count }
    end

    if type(Pokedex.hoennNumber) == "function" then
      local hoennNumber = Pokedex.hoennNumber
      Pokedex.hoennNumber = function(nat)
        if St.screen == "rse" and St.cur then
          local sp = speciesOf(nat)
          local num = sp and core.numberFor(St.cur, sp)
          if num then return num end
        end
        return hoennNumber(nat)
      end
    end

    local lastKey
    local function adopt(s, fresh)
      if type(s) ~= "table" then return s end
      St.dexSave = s.dex
      pick()
      if not St.cur then return s end
      -- one list at a time: the game's own Hoenn / National switch is replaced
      -- by L / R, and every number goes through the open dex
      s.nationalEnabled = false
      if type(s.ctx) == "table" then s.ctx.nationalEnabled = false end
      s.dexMode, s.dexModeBackup = List.DEX_MODE_HOENN or 0, List.DEX_MODE_HOENN or 0
      if type(s.ctx) == "table" then
        s.counts = counts(s.ctx, St.cur)
        s.seenCount, s.ownCount = s.counts.hoennSeen, s.counts.hoennOwned
      end
      if fresh and lastKey ~= St.cur.key then
        s.selected, s.pokeBallRotation = 0, 64
      end
      lastKey = St.cur.key
      return s
    end

    local show = Pokedex.show
    Pokedex.show = function(dex, opts)
      St.screen = "rse"
      St.dexSave = dex or (type(opts) == "table" and (opts.dex or (opts.session and opts.session.dex))) or nil
      pick()
      return adopt(show(dex, opts), true)
    end
    if type(Pokedex.showCaughtMon) == "function" then
      local caught = Pokedex.showCaughtMon
      Pokedex.showCaughtMon = function(species, opts)
        St.screen = "rse"
        St.dexSave = type(opts) == "table" and (opts.dex or (opts.session and opts.session.dex)) or nil
        pick()
        return adopt(caught(species, opts), false)
      end
    end

    local frame = Pokedex.frame
    Pokedex.frame = function(s, inp)
      if St.screen == "rse" and St.cur and type(s) == "table" and not s.detached then
        local new = type(inp) == "table" and inp.new or nil
        if s.fn == "mainInput" and not s.isSearchResults and not s.caught and (s.menuY or 0) == 0
            and new and (new.l or new.r) and #St.avail > 1 and okPal and type(s.pal) == "table" then
          choose(core.step(St.avail, St.cur, new.l and -1 or 1))
          lastKey = St.cur.key
          s.selected, s.pokeBallRotation = 0, 64
          s.monSprites = {}
          s.counts = counts(s.ctx, St.cur)
          s.seenCount, s.ownCount = s.counts.hoennSeen, s.counts.hoennOwned
          s.pal:beginFade(Pal.ALL, 0, 0, 16, Pal.BLACK)
          s.state = 0
          s.fn = "openMain"
          se("SE_DEX_PAGE")
          return frame(s, { new = {}, held = {}, rep = {} })
        end
      end
      return frame(s, inp)
    end

    -- which dex is open (the game's screen has no room of its own for it)
    if type(Pokedex.draw) == "function" and okF and type(FrlgFont) == "table" and type(FrlgFont.draw) == "function" then
      local draw = Pokedex.draw
      Pokedex.draw = function(s, ...)
        draw(s, ...)
        if not (St.screen == "rse" and St.cur and type(s) == "table" and s.shown and not s.isSearchResults and not s.caught
            and (s.fn == "mainInput" or s.fn == "waitScroll" or s.fn == "startMenu")) then return end
        local text = upper(St.cur.name)
        if #St.avail > 1 then text = "L< " .. text .. " >R" end
        local w = (type(FrlgFont.measure) == "function" and FrlgFont.measure(text)) or (#text * 6)
        love.graphics.push("all")
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 2, 145, w + 8, 14, 3, 3)
        love.graphics.setColor(1, 1, 1, 1)
        pcall(FrlgFont.draw, text, 6, 146, { colors = { fg = { 1, 1, 1, 1 }, shadow = { 0.25, 0.25, 0.25, 1 } } })
        love.graphics.pop()
      end
    end
    if type(Pokedex.reset) == "function" then
      local reset = Pokedex.reset
      Pokedex.reset = function(...)
        St.dexSave = nil
        return reset(...)
      end
    end
    return true
  end

  mod.events:on("game.ready", function()
    local family = "frlg"
    local okPr, Profile = pcall(require, "src.core.game3.profile")
    if okPr and type(Profile) == "table" and type(Profile.forSession) == "function" then
      local okF, P = pcall(Profile.forSession, session())
      if okF and type(P) == "table" and P.family then family = P.family end
    end
    if St.installed then return end
    if family == "frlg" then St.installed = installFrlg() else St.installed = installRse() end
  end)
end

return M
