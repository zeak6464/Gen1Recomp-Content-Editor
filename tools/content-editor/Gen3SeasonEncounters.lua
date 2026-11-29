-- Ready-made wild encounters for the routes of Kanto and Hoenn: seasonal guests, and Hoenn's morning and night guests.
-- A route keeps its own Pokemon; a few guests take set slots at those slots' levels.
-- Most guests are the region's own Pokemon from elsewhere in it; a few come from the other regions.

local M = {}

-- Slots and chances ------------------------------------------------------------

-- Grass slots a season's guests take: a common one (10%), an uncommon one (4%) and a rare one (1%).
-- Each slot is left alone in two seasons, so nothing a route has is lost for the whole year.
M.LAND_SLOTS = {
  spring = { 5, 9, 11 }, summer = { 6, 10, 12 }, autumn = { 5, 10, 12 }, winter = { 6, 9, 11 },
}
-- Surf slots: 5% or 4%, and in summer and winter a 1% one as well
M.WATER_SLOTS = { spring = { 4 }, summer = { 3, 5 }, autumn = { 4 }, winter = { 3, 5 } }
-- Hoenn's morning and night guests (10% and 5%); these slots are never a season's
M.TIME_SLOTS = { morning = { 3, 7 }, night = { 4, 8 } }

M.SEASONS = { "spring", "summer", "autumn", "winter" }
local SEASON_LETTER = { spring = "p", summer = "s", autumn = "a", winter = "w" }
local SEASON_INDEX = { spring = 1, summer = 2, autumn = 3, winter = 4 }

-- Routes -----------------------------------------------------------------------

-- What a route is like: f field, t trees, m mountain, c coast, d dry or volcanic, u by a city;
-- its water: s sea, p pond or river
M.ROUTES = {
  kanto = {
    [1] = "f", [2] = "ft", [3] = "mf", [4] = "mp", [5] = "fu", [6] = "fup", [7] = "fu", [8] = "fu",
    [9] = "m", [10] = "mup", [11] = "fcs", [12] = "cfs", [13] = "cfs", [14] = "ft", [15] = "ft",
    [16] = "fu", [17] = "f", [18] = "fc", [19] = "cs", [20] = "cs", [21] = "cfs", [22] = "fmp",
    [23] = "mp", [24] = "fp", [25] = "ftp",
  },
  hoenn = {
    [101] = "f", [102] = "fp", [103] = "fcs", [104] = "ftcs", [105] = "cs", [106] = "cs", [107] = "cs",
    [108] = "cs", [109] = "cs", [110] = "fucs", [111] = "dmp", [112] = "md", [113] = "md", [114] = "mp",
    [115] = "cms", [116] = "fm", [117] = "fp", [118] = "cfs", [119] = "tfp", [120] = "tfp", [121] = "ftcs",
    [122] = "cs", [123] = "tfp", [124] = "cs", [125] = "cs", [126] = "cs", [127] = "cs", [128] = "cs",
    [129] = "cs", [130] = "cs", [131] = "cs", [132] = "cs", [133] = "cs", [134] = "cs",
  },
}

-- The route an encounter table is for: region and number, or nil
function M.routeOf(id)
  local ok, name = pcall(function() return require("Gen3Labels").map(id) end)
  name = tostring(ok and name or id):upper()
  if name:find("UNDERWATER", 1, true) then return nil end
  local n = tonumber(name:match("ROUTE[ _]?(%d+)"))
  if not n then return nil end
  if M.ROUTES.kanto[n] then return "kanto", n end
  if M.ROUTES.hoenn[n] then return "hoenn", n end
  return nil
end

-- Pokemon ----------------------------------------------------------------------

-- A guest grows up with the slot's level: { later form, from level }
M.GROWS = {
  CATERPIE = { { "METAPOD", 7 }, { "BUTTERFREE", 10 } }, WEEDLE = { { "KAKUNA", 7 }, { "BEEDRILL", 10 } },
  PIDGEY = { { "PIDGEOTTO", 18 } }, RATTATA = { { "RATICATE", 20 } }, SPEAROW = { { "FEAROW", 20 } },
  EKANS = { { "ARBOK", 22 } }, SANDSHREW = { { "SANDSLASH", 22 } }, NIDORAN_F = { { "NIDORINA", 16 } },
  NIDORAN_M = { { "NIDORINO", 16 } }, ZUBAT = { { "GOLBAT", 22 } }, ODDISH = { { "GLOOM", 21 } },
  PARAS = { { "PARASECT", 24 } }, VENONAT = { { "VENOMOTH", 31 } }, DIGLETT = { { "DUGTRIO", 26 } },
  MEOWTH = { { "PERSIAN", 28 } }, PSYDUCK = { { "GOLDUCK", 33 } }, MANKEY = { { "PRIMEAPE", 28 } },
  POLIWAG = { { "POLIWHIRL", 25 } }, ABRA = { { "KADABRA", 16 } }, MACHOP = { { "MACHOKE", 28 } },
  BELLSPROUT = { { "WEEPINBELL", 21 } }, GEODUDE = { { "GRAVELER", 25 } }, PONYTA = { { "RAPIDASH", 40 } },
  SLOWPOKE = { { "SLOWBRO", 37 } }, MAGNEMITE = { { "MAGNETON", 30 } }, DODUO = { { "DODRIO", 31 } },
  SEEL = { { "DEWGONG", 34 } }, GRIMER = { { "MUK", 38 } }, GASTLY = { { "HAUNTER", 25 } },
  DROWZEE = { { "HYPNO", 26 } }, KRABBY = { { "KINGLER", 28 } }, VOLTORB = { { "ELECTRODE", 30 } },
  CUBONE = { { "MAROWAK", 28 } }, KOFFING = { { "WEEZING", 35 } }, RHYHORN = { { "RHYDON", 42 } },
  HORSEA = { { "SEADRA", 32 } }, GOLDEEN = { { "SEAKING", 33 } }, DRATINI = { { "DRAGONAIR", 30 } },
  SENTRET = { { "FURRET", 15 } }, HOOTHOOT = { { "NOCTOWL", 20 } }, LEDYBA = { { "LEDIAN", 18 } },
  SPINARAK = { { "ARIADOS", 22 } }, CHINCHOU = { { "LANTURN", 27 } }, MAREEP = { { "FLAAFFY", 15 } },
  MARILL = { { "AZUMARILL", 18 } }, HOPPIP = { { "SKIPLOOM", 18 } }, WOOPER = { { "QUAGSIRE", 20 } },
  PINECO = { { "FORRETRESS", 31 } }, SNUBBULL = { { "GRANBULL", 23 } }, TEDDIURSA = { { "URSARING", 30 } },
  SLUGMA = { { "MAGCARGO", 38 } }, SWINUB = { { "PILOSWINE", 33 } }, REMORAID = { { "OCTILLERY", 25 } },
  HOUNDOUR = { { "HOUNDOOM", 24 } }, PHANPY = { { "DONPHAN", 25 } }, SMOOCHUM = { { "JYNX", 30 } },
  LARVITAR = { { "PUPITAR", 30 } }, NATU = { { "XATU", 25 } },
  POOCHYENA = { { "MIGHTYENA", 18 } }, ZIGZAGOON = { { "LINOONE", 20 } }, LOTAD = { { "LOMBRE", 14 } },
  SEEDOT = { { "NUZLEAF", 14 } }, TAILLOW = { { "SWELLOW", 22 } }, WINGULL = { { "PELIPPER", 25 } },
  RALTS = { { "KIRLIA", 20 } }, SURSKIT = { { "MASQUERAIN", 22 } }, SHROOMISH = { { "BRELOOM", 23 } },
  SLAKOTH = { { "VIGOROTH", 18 } }, WHISMUR = { { "LOUDRED", 20 } }, MAKUHITA = { { "HARIYAMA", 24 } },
  ARON = { { "LAIRON", 32 } }, MEDITITE = { { "MEDICHAM", 37 } }, ELECTRIKE = { { "MANECTRIC", 26 } },
  GULPIN = { { "SWALOT", 26 } }, CARVANHA = { { "SHARPEDO", 30 } }, WAILMER = { { "WAILORD", 40 } },
  NUMEL = { { "CAMERUPT", 33 } }, SPOINK = { { "GRUMPIG", 32 } }, TRAPINCH = { { "VIBRAVA", 35 } },
  CACNEA = { { "CACTURNE", 32 } }, SWABLU = { { "ALTARIA", 35 } }, BARBOACH = { { "WHISCASH", 30 } },
  CORPHISH = { { "CRAWDAUNT", 30 } }, BALTOY = { { "CLAYDOL", 36 } }, SHUPPET = { { "BANETTE", 37 } },
  DUSKULL = { { "DUSCLOPS", 37 } }, SNORUNT = { { "GLALIE", 42 } }, SPHEAL = { { "SEALEO", 32 } },
  BAGON = { { "SHELGON", 30 } }, BELDUM = { { "METANG", 20 } }, WYNAUT = { { "WOBBUFFET", 15 } },
}

function M.grown(species, level)
  local out = species
  for _, step in ipairs(M.GROWS[species] or {}) do
    if (tonumber(level) or 0) >= step[2] then out = step[1] end
  end
  return out
end

-- Guests: "SPECIES seasons places". Seasons: p spring, s summer, a autumn, w winter. Places as for routes.
-- `own` are the region's own Pokemon, `far` come from the other regions; `rare` (far only) are for the 1% slot.
local function pool(text)
  local out = {}
  for species, seasons, places in text:gmatch("([%u_]+) (%l+) (%l+)") do
    out[#out + 1] = { species = species, seasons = seasons, places = places }
  end
  return out
end

M.GUESTS = {
  kanto = {
    land = {
      own = pool([[
        CATERPIE p ft  WEEDLE p ft  ODDISH p ft  BELLSPROUT p ftp  PIDGEY p f  NIDORAN_F p f  NIDORAN_M p f
        JIGGLYPUFF p fm  CLEFAIRY pw m  PARAS pa tm  EXEGGCUTE p t  FARFETCHD p fp
        GROWLITHE s fud  VULPIX s fu  PONYTA s fm  VENONAT s ft  SCYTHER s tf  PINSIR s t  MANKEY s fm
        EKANS s f  SANDSHREW s dmf  DODUO s f  TAUROS s f  MAGMAR s md  KRABBY s c
        GASTLY a ftu  DROWZEE a fu  MEOWTH a uf  RATTATA a fu  SPEAROW a fm  ABRA a fu  CUBONE a m
        VOLTORB a u  MAGNEMITE a um  KOFFING a u  GRIMER a u  LICKITUNG a f  TANGELA a ft  DITTO a fu
        SEEL w c  JYNX w mf  GEODUDE w mf  ONIX w m  MACHOP w mf  ZUBAT w m  RHYHORN w mf  EEVEE w fu
        MR_MIME w uf  KANGASKHAN w f  ELECTABUZZ w um
      ]]),
      far = pool([[
        HOPPIP p f  SUNKERN p f  LEDYBA p ft  SENTRET p f  MAREEP p f  WURMPLE p ft  LOTAD p pf  SEEDOT p tf
        TAILLOW p f  RALTS p fu  SURSKIT p pf  SHROOMISH p t  SKITTY p fu  ROSELIA p ft  SWABLU p mf
        MARILL p p  WOOPER p p  SLAKOTH p t  WHISMUR p m  PLUSLE p fu  MINUN p fu  MILTANK p f
        NUMEL s dmf  SLUGMA s dm  TORKOAL s dm  HOUNDOUR s fud  ELECTRIKE s fu  VOLBEAT s fp  ILLUMISE s fp
        HERACROSS s t  YANMA s pt  TRAPINCH s dmf  CACNEA s df  TROPIUS s tf  ZANGOOSE s f  SEVIPER s f
        NINCADA s ft  GULPIN s f  SPINDA s m  WINGULL s c  MAKUHITA s m  MEDITITE s m  PHANPY s fm
        GLIGAR s m  AIPOM s t  SPINARAK s tf  KECLEON s t  SOLROCK s m
        SHUPPET a uf  DUSKULL a ufm  MISDREAVUS a mu  MURKROW a uft  HOOTHOOT a ft  STANTLER a ft
        TEDDIURSA a tm  PINECO a t  POOCHYENA a f  ZIGZAGOON a f  SPOINK a mf  SABLEYE a m  MAWILE a m
        NATU a fu  GIRAFARIG a f  DUNSPARCE a mf  SUDOWOODO a tf  SHUCKLE a mc  SNUBBULL a uf  BALTOY a dmf
        LUNATONE a m  NOSEPASS a m  ARON a m  CHIMECHO a mf  WYNAUT a f
        SWINUB w fm  SNORUNT w fm  SPHEAL w cp  SNEASEL w mft  DELIBIRD w fmc
      ]]),
      rare = pool([[
        TOGEPI p fu  SMEARGLE p fu  CASTFORM ps f  SCIZOR s t  ABSOL aw mf  SKARMORY aw mf  LARVITAR a mf
        BAGON s mf  BELDUM w mf  SMOOCHUM w fmu
      ]]),
    },
    water = {
      own = pool([[
        POLIWAG p p  PSYDUCK p p  GOLDEEN p p  KRABBY s s  STARYU s s  HORSEA s s  SHELLDER s s
        SLOWPOKE a ps  MAGIKARP a ps  SEEL w sp
      ]]),
      far = pool([[
        MARILL p p  LOTAD p p  SURSKIT p p  WOOPER p p  WINGULL p s  CARVANHA s sp  WAILMER s s
        CORPHISH s p  REMORAID s s  CHINCHOU s s  MANTINE s s  LUVDISC s s  CORSOLA s s
        BARBOACH a p  QWILFISH a s  CLAMPERL a s  SPHEAL w sp
      ]]),
    },
  },
  hoenn = {
    land = {
      own = pool([[
        WURMPLE p ft  LOTAD p p  SEEDOT p t  SHROOMISH p t  SURSKIT p p  RALTS p fu  SKITTY p fu
        ROSELIA p ft  SWABLU p mf  MARILL p p  TAILLOW p f  ODDISH p ft  PLUSLE p fu  MINUN p fu
        JIGGLYPUFF p fm  SLAKOTH p t  PIKACHU p ft  WHISMUR p m  WINGULL p c
        NUMEL s dm  SLUGMA s dm  TORKOAL s dm  ELECTRIKE s fu  VOLBEAT s fp  ILLUMISE s fp  NINCADA s ft
        CACNEA s df  TRAPINCH s d  TROPIUS s t  ZANGOOSE s f  SEVIPER s f  HERACROSS s t  PINSIR s t
        VULPIX s mf  WINGULL s c  MAKUHITA s m  GULPIN s f  DODUO s f  SANDSHREW s d
        SHUPPET a fu  DUSKULL a mf  POOCHYENA a f  ZIGZAGOON a f  SPOINK a m  SABLEYE a m  MAWILE a m
        NATU a f  GIRAFARIG a f  KECLEON a t  WHISMUR a m  ABRA a fu  KOFFING a md  GRIMER a u
        MAGNEMITE a um  VOLTORB a u  BALTOY a d  SPINDA a m  WYNAUT a f  PHANPY a fm
        SNORUNT w mf  SPHEAL w cp  ARON w m  NOSEPASS w m  GEODUDE w mf  MACHOP w mf  ZUBAT w m
        MEDITITE w m  SKARMORY w m  RHYHORN w mf  LUNATONE w m  SOLROCK w m  CHIMECHO w m  ABSOL w mf
      ]]),
      far = pool([[
        CATERPIE p ft  WEEDLE p ft  PIDGEY p f  NIDORAN_F p f  NIDORAN_M p f  BELLSPROUT p tp  HOPPIP p f
        SUNKERN p f  LEDYBA p ft  SENTRET p f  MAREEP p f  CLEFAIRY p m  EXEGGCUTE p t  FARFETCHD p pf
        POLIWAG p p  WOOPER p p  MILTANK p f  KRABBY p c  SPEAROW p m
        GROWLITHE s fud  PONYTA s fm  HOUNDOUR s fud  MAGMAR s dm  VENONAT s ft  SCYTHER s t  PARAS s t
        MANKEY s mf  EKANS s f  SPEAROW s fm  TAUROS s f  DIGLETT s dm  CUBONE s md  YANMA s pt  AIPOM s t
        SPINARAK s tf  GLIGAR s m  KRABBY s c  SLOWPOKE s pc  ELECTABUZZ s um  TANGELA s ft
        GASTLY a fum  MISDREAVUS a mu  MURKROW a uft  HOOTHOOT a ft  DROWZEE a fu  MEOWTH a uf  RATTATA a fu
        STANTLER a ft  TEDDIURSA a tm  PINECO a t  SUDOWOODO a tf  DUNSPARCE a mf  SHUCKLE a mc
        SNUBBULL a uf  LICKITUNG a f  MR_MIME a uf  DITTO a fu  ONIX a m
        SWINUB w fm  SNEASEL w mft  DELIBIRD w fmc  SEEL w cp  SMOOCHUM w fmu
      ]]),
      rare = pool([[
        TOGEPI p fu  CHANSEY p fu  SMEARGLE p fu  KANGASKHAN s f  EEVEE a fu  LARVITAR a mf  DRATINI a p
        JYNX w mf  LAPRAS w c
      ]]),
    },
    water = {
      own = pool([[
        MARILL p p  LOTAD p p  SURSKIT p p  GOLDEEN p p  WINGULL p s  CARVANHA s sp  WAILMER s s
        STARYU s s  HORSEA s s  CORSOLA s s  LUVDISC s s  BARBOACH a p  PSYDUCK a p  CHINCHOU a s
        CLAMPERL a s  MAGIKARP a ps  SPHEAL w sp
      ]]),
      far = pool([[
        POLIWAG ps p  WOOPER ps p  SLOWPOKE p ps  KRABBY s s  SHELLDER s s  REMORAID s s  MANTINE s s
        QWILFISH a s  DRATINI a p  SEEL w sp  LAPRAS w s
      ]]),
    },
    -- Hoenn's own morning and night guests (Kanto has Crystal's lists)
    morning = {
      own = pool([[
        TAILLOW p f  WURMPLE p ft  SWABLU p mf  WINGULL p c  DODUO p f  SKITTY p fu  PLUSLE p fu
        MINUN p fu  SOLROCK p m  SEEDOT p t  LOTAD p p  NUMEL p d
      ]]),
      far = pool([[
        LEDYBA p ft  SUNKERN p f  PIDGEY p f  SPEAROW p mf  HOPPIP p f  SENTRET p f  KRABBY p c  DIGLETT p d
      ]]),
    },
    night = {
      own = pool([[
        ZUBAT p mf  SHUPPET p fu  DUSKULL p mf  VOLBEAT p fp  ILLUMISE p fp  SABLEYE p m  ODDISH p ft
        WHISMUR p m  POOCHYENA p f  KOFFING p md  LUNATONE p m  CHINCHOU p c
      ]]),
      far = pool([[
        HOOTHOOT p ft  MURKROW p ftu  SPINARAK p tf  GASTLY p fmu  MISDREAVUS p m  RATTATA p fu
        MEOWTH p uf  DROWZEE p fu  PARAS p td  KRABBY p c
      ]]),
    },
  },
}

-- Picking ----------------------------------------------------------------------

-- Seasons a region has too few of its own Pokemon for: the uncommon guest always comes from far away
M.SHORT = { kanto = { winter = true } }

local function shares(a, b)
  for ch in a:gmatch(".") do
    if b:find(ch, 1, true) then return true end
  end
  return false
end

-- Is the guest, in any of its forms, on the route already?
local function clashes(species, avoid)
  if avoid[species] then return true end
  for _, step in ipairs(M.GROWS[species] or {}) do
    if avoid[step[1]] then return true end
  end
  return false
end

-- Guests that fit the route and the season
local function fitting(list, places, letter)
  local out = {}
  for _, g in ipairs(list or {}) do
    if g.seasons:find(letter, 1, true) and shares(g.places, places) then out[#out + 1] = g.species end
  end
  return out
end

local function joined(a, b)
  local out = {}
  for _, s in ipairs(a) do out[#out + 1] = s end
  for _, s in ipairs(b) do out[#out + 1] = s end
  return out
end

-- The guest slots of a route's list, each with the guests to try first and then the ones to fall back on
local function roles(region, n, kind, when)
  local guests = (M.GUESTS[region] or {})[kind]
  local places = (M.ROUTES[region] or {})[n]
  if not guests or not places then return {} end
  if kind == "morning" or kind == "night" then
    local slots = M.TIME_SLOTS[kind]
    return {
      { slot = slots[1], tries = { fitting(guests.own, places, "p") } },
      { slot = slots[2], tries = { fitting(guests.far, places, "p") } },
    }
  end
  local letter, si = SEASON_LETTER[when], SEASON_INDEX[when]
  if not letter then return {} end
  local own, far = fitting(guests.own, places, letter), fitting(guests.far, places, letter)
  local farTurn = (n + si) % 2 == 0 or ((M.SHORT[region] or {})[when] == true)
  if kind == "land" then
    local slots = M.LAND_SLOTS[when]
    return {
      { slot = slots[1], tries = { own, far } },
      { slot = slots[2], tries = farTurn and { far, own } or { own, far } },
      { slot = slots[3], tries = { joined(fitting(guests.rare, places, letter), far), own } },
    }
  end
  local slots = M.WATER_SLOTS[when]
  if #slots == 1 then return { { slot = slots[1], tries = farTurn and { far, own } or { own, far } } } end
  return { { slot = slots[1], tries = { own, far } }, { slot = slots[2], tries = { far, own } } }
end

-- The guest used least so far, starting from a different one on each route
local function least(list, n, used, skip)
  local best
  for i = 1, #list do
    local s = list[(i - 1 + n) % #list + 1]
    if not skip(s) and (best == nil or (used[s] or 0) < (used[best] or 0)) then best = s end
  end
  return best
end

local function choose(role, n, used, skip)
  for _, list in ipairs(role.tries) do
    local s = least(list, n, used, skip)
    if s then return s end
  end
end

local WHENS = {
  land = M.SEASONS, water = M.SEASONS, morning = { "all" }, night = { "all" },
}

-- Every route's guests, shared out so each guest turns up somewhere in the region
local plans = {}
local function plan(region)
  if plans[region] then return plans[region] end
  local numbers = {}
  for n in pairs(M.ROUTES[region] or {}) do numbers[#numbers + 1] = n end
  table.sort(numbers)
  local used, picks = {}, {}
  for _, kind in ipairs({ "land", "water", "morning", "night" }) do
    for _, when in ipairs(WHENS[kind]) do
      for _, n in ipairs(numbers) do
        local taken = {}
        for _, role in ipairs(roles(region, n, kind, when)) do
          local s = choose(role, n, used, function(x) return taken[x] end)
          if s then
            taken[s] = true
            used[s] = (used[s] or 0) + 1
            picks[kind .. "|" .. when .. "|" .. n .. "|" .. role.slot] = s
          end
        end
      end
    end
  end
  plans[region] = { used = used, picks = picks }
  return plans[region]
end

-- A route's guests: { slot = species }. Guests already on the route give way to others.
local function guestsFor(region, n, kind, when, avoid)
  local p = plan(region)
  avoid = avoid or {}
  local out, taken = {}, {}
  local list = roles(region, n, kind, when)
  -- the planned guests first, so a stand-in never takes another slot's guest
  for _, role in ipairs(list) do
    local s = p.picks[kind .. "|" .. when .. "|" .. n .. "|" .. role.slot]
    if s and not clashes(s, avoid) then out[role.slot] = s; taken[s] = true end
  end
  for _, role in ipairs(list) do
    if not out[role.slot] then
      local s = choose(role, n, p.used, function(x) return taken[x] or clashes(x, avoid) end)
      if s then out[role.slot] = s; taken[s] = true end
    end
  end
  return out
end

function M.seasonGuests(region, n, kind, season, avoid)
  if kind ~= "land" and kind ~= "water" then return {} end
  return guestsFor(region, n, kind, season, avoid)
end

-- A Hoenn route's morning or night guests
function M.timeGuests(region, n, period, avoid)
  if period ~= "morning" and period ~= "night" then return {} end
  return guestsFor(region, n, period, "all", avoid)
end

-- Lists ------------------------------------------------------------------------

local function copy(area)
  local out = { rate = area.rate, slots = {} }
  for i, slot in ipairs(area.slots or {}) do
    out.slots[i] = { species = slot.species, minLevel = slot.minLevel, maxLevel = slot.maxLevel }
  end
  return out
end

-- The list with the guests put in at their slots' levels
function M.withGuests(area, guests)
  local out = copy(area)
  for slot, species in pairs(guests) do
    local s = out.slots[slot]
    if s then s.species = M.grown(species, s.minLevel) end
  end
  return out
end

-- Every species on some lists
function M.speciesOn(areas)
  local out = {}
  for _, area in pairs(areas) do
    for _, slot in ipairs((area or {}).slots or {}) do
      if type(slot.species) == "string" then out[slot.species] = true end
    end
  end
  return out
end

-- A route's ready-made season lists for one kind ("land" or "water").
-- `lists` are the table's usual ones: { all = area, morning = , day = , night = } (the times only if it has them).
-- Returns { winter = area, winter_night = area, ... }, or nil when the table isn't a route's.
function M.seasonLists(id, kind, lists)
  local region, n = M.routeOf(id)
  if not region or type(lists) ~= "table" or not lists.all then return nil end
  if kind ~= "land" and kind ~= "water" then return nil end
  local avoid = M.speciesOn(lists)
  local out, any = {}, false
  for _, season in ipairs(M.SEASONS) do
    local guests = M.seasonGuests(region, n, kind, season, avoid)
    if next(guests) then
      any = true
      out[season] = M.withGuests(lists.all, guests)
      for _, period in ipairs({ "morning", "day", "night" }) do
        if lists[period] then out[season .. "_" .. period] = M.withGuests(lists[period], guests) end
      end
    end
  end
  return any and out or nil
end

-- A Hoenn route's ready-made morning, day and night grass lists, or nil
function M.timeLists(id, area)
  local region, n = M.routeOf(id)
  if region ~= "hoenn" or type(area) ~= "table" or not area.slots then return nil end
  local avoid = M.speciesOn({ area })
  local morning = M.timeGuests(region, n, "morning", avoid)
  local night = M.timeGuests(region, n, "night", avoid)
  if not next(morning) and not next(night) then return nil end
  return { morning = M.withGuests(area, morning), day = copy(area), night = M.withGuests(area, night) }
end

return M
