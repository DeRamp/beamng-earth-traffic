-- hwTraffic poolsource: where the cars of our pool come from (2026-12-07, Aidan: "user settings to adjust the pool of
-- cars ... that lite car mod ... that lets you chose different regional traffic. I want our pool to be built using
-- those cars as an option if that is installed. And have it optional change pools based on global location").
--
-- Two sources (config.t.poolCars):
--   'game'  the game's own simplified traffic configs (simple_traffic, fleet.pickSimple), as before. Each of them
--           carries a Region list in its info file (Station68 0.40.6: northAmerica 125, europe 72, northAmerica +
--           asiaPacific 52, northAmerica + china 3), which the region filter below uses.
--   'pack'  cars from installed traffic packs: any mod that ships BeamNG vehicle groups (/vehicleGroups/**/
--           *.vehGroup.json: { type, name, tags, data = { { model, config, paintName }, ... } }). Agent's Simplified
--           Realistic Traffic (EU, JP; its region tool reads vehicleGroups/agentTraffic/) and SimpleNG (four groups
--           there) both do. config.t.poolGroup = one group's name, or '' for every group found. We only read the
--           groups and spawn the cars by name: nothing of another mod is copied.
-- A region filter (config.t.poolRegion): 'any' (no filter, the default), a region code (regions.REGIONS), or 'auto'
-- (the region under the player on BeamNG.Earth, regions.at). A pack car's region is its group's (a name or tag such
-- as "EU" or "JP"), else its model's Country (info.json). A kind of car the filter leaves empty falls back: the
-- region's fallback region, then the pack's cars of any region, then the game's configs, so every kind keeps a
-- stand-in (match.lua needs one per look).
-- Engine calls (all through world.lua, pcall'd): FS:findFiles('/vehicleGroups/', '*.vehGroup.json', -1, ...),
-- jsonReadFile (accepts the trailing commas these files have).
local config = require('hwTraffic/config')
local diag = require('hwTraffic/diag')
local regions = require('hwTraffic/regions')
local world = require('hwTraffic/world')

local M = {}

M.GROUP_DIR = '/vehicleGroups/'
-- the game's Region keys (case as in the files, compared lower case) -> our region codes they serve
M.GAME_REGION = {
  northamerica = { NA = true, LA = true },
  europe = { EU = true, RU = true, ME = true, AF = true },
  asiapacific = { JP = true, KR = true, OC = true, SEA = true, IN = true, CN = true },
  china = { CN = true },
}

-- injectable for tests: readJson(path) -> table, findGroups() -> { paths }
M.readJson = function(path) return world.readJson(path) end
M.findGroups = function()
  local ok, list = pcall(function() return FS:findFiles(M.GROUP_DIR, '*.vehGroup.json', -1, true, true) end)
  if ok and type(list) == 'table' then return list end
  return {}
end

M.groups = nil        -- scanned groups: { name, tags, path, region, cars = { { model, config, paint, kind, region } } }
M.why = {}            -- model/config -> why a pack car was left out (debug window)

-- ------------------------------------------------------------------ kinds (pure)
-- A car's kind of our pool (config.POOL index) from the game's info strings. nil = not a pool car (a truck, bus,
-- camper, taxi or liveried fleet car, emergency vehicle, parked twin: the pool has no stand-in kind for those while
-- semis are off, and a livery clashes with the plain model car it replaces, issue #82).
-- Packs often give no Body Style (Agent's pack, Station68 2026-12-07: only its coach has one, and it says "Saloon"),
-- so the config's own name and its Configuration text ("Mazda CX-5 20S Touring", "Suzuki Every PA") are read too:
-- first words that say the kind outright, then the Body Style, then car names we know, else a sedan.
local KIND_BY_STYLE = {
  { 'pickup', 'pickup' }, { 'minivan', 'van_mini' }, { 'mpv', 'van_mini' }, { 'kei van', 'van_mini' },
  { 'van', 'van' }, { 'crossover', 'suv_cross' }, { 'suv', 'suv' }, { 'off-road', 'suv' }, { 'offroad', 'suv' },
  { 'wagon', 'sedan_wagon' }, { 'estate', 'sedan_wagon' }, { 'hatch', 'sedan_hatch' }, { 'kei', 'sedan_hatch' },
  { 'coupe', 'sedan' }, { 'convertible', 'sedan' }, { 'roadster', 'sedan' }, { 'sedan', 'sedan' }, { 'saloon', 'sedan' },
}
local NOT_POOL = { 'truck', 'bus', 'coach', 'semi', 'tractor', 'trailer', 'prop', 'parked', 'police', 'ambulance',
  'fire', 'taxi', 'utility' }
-- words in a config's name / Configuration that rule it out (whole words)
M.NOT_POOL_WORDS = { 'truck', 'bus', 'coach', 'camper', 'campervan', 'autoquest', 'box', 'bed', 'packer', 'platform',
  'refrigerator', 'taxi', 'cab', 'police', 'ambulance', 'fire', 'fedex', 'yamato', 'seino', 'post', 'alsok', 'panasonic',
  'jashin', 'honpo', 'street view', 'roadwork', 'road work', 'futura', 'dyna', 'toyoace', 'dutro', 'scrapheap', 'hire' }
-- words that say the kind outright (whole words, first match wins)
M.KIND_WORDS = {
  { 'pickup', 'pickup' }, { 'pick up', 'pickup' },
  { 'transit', 'van' }, { 'caravan', 'van' }, { 'nv350', 'van' }, { 'sprinter', 'van' }, { 'ducato', 'van' },
  { 'van', 'van_mini' }, { 'cargo', 'van_mini' }, { 'minivan', 'van_mini' }, { 'mpv', 'van_mini' },
  { 'suv', 'suv' }, { 'crossover', 'suv_cross' },
  { 'wagon', 'sedan_wagon' }, { 'estate', 'sedan_wagon' }, { 'touring sports', 'sedan_wagon' }, { 'avant', 'sedan_wagon' },
  { 'variant', 'sedan_wagon' }, { 'swace', 'sedan_wagon' },
  { 'hatchback', 'sedan_hatch' }, { 'hatch', 'sedan_hatch' },
}
-- car names (model families, lower case, whole words) -> kind. Plain knowledge of the cars, nothing read from a pack.
M.CAR_KIND = {
  -- minivans / MPVs
  alphard = 'van_mini', vellfire = 'van_mini', stepwgn = 'van_mini', freed = 'van_mini', solio = 'van_mini',
  ['delica'] = 'van_mini', scenic = 'van_mini', ['grand scenic'] = 'van_mini', ix20 = 'van_mini', every = 'van_mini',
  minicab = 'van_mini', scrum = 'van_mini', clipper = 'van_mini', ['nv100'] = 'van_mini', como = 'van_mini',
  ['ad van'] = 'van_mini', ['nv150'] = 'van_mini', sienna = 'van_mini', odyssey = 'van_mini', sharan = 'van_mini',
  touran = 'van_mini', zafira = 'van_mini', ['b-max'] = 'van_mini', ['c-max'] = 'van_mini', berlingo = 'van_mini',
  kangoo = 'van_mini',
  -- SUVs and crossovers
  ['range rover'] = 'suv', q7 = 'suv', jimny = 'suv', ['land cruiser'] = 'suv', x5 = 'suv', touareg = 'suv',
  qashqai = 'suv_cross', kadjar = 'suv_cross', yeti = 'suv_cross', x1 = 'suv_cross', countryman = 'suv_cross',
  ['cx-5'] = 'suv_cross', ['cx-30'] = 'suv_cross', ['cx-3'] = 'suv_cross', xbee = 'suv_cross', taft = 'suv_cross',
  tiguan = 'suv_cross', ['rav4'] = 'suv_cross', ['cr-v'] = 'suv_cross', juke = 'suv_cross', ['x-trail'] = 'suv_cross',
  -- full-size sedans
  crown = 'sedan_full', ['5-series'] = 'sedan_full', ['s-class'] = 'sedan_full', ['e-class'] = 'sedan_full',
  a6 = 'sedan_full', a8 = 'sedan_full',
  -- small cars and kei cars
  panda = 'sedan_hatch', ypsilon = 'sedan_hatch', seicento = 'sedan_hatch', ['600'] = 'sedan_hatch',
  picanto = 'sedan_hatch', ['107'] = 'sedan_hatch', aygo = 'sedan_hatch', c1 = 'sedan_hatch', agila = 'sedan_hatch',
  aveo5 = 'sedan_hatch', aveo = 'sedan_hatch', fiesta = 'sedan_hatch', fortwo = 'sedan_hatch', fox = 'sedan_hatch',
  ['mazda 2'] = 'sedan_hatch', ibiza = 'sedan_hatch', ka = 'sedan_hatch', leaf = 'sedan_hatch', leon = 'sedan_hatch',
  demio = 'sedan_hatch', micra = 'sedan_hatch', march = 'sedan_hatch', mini = 'sedan_hatch', cooper = 'sedan_hatch',
  mito = 'sedan_hatch', polo = 'sedan_hatch', twingo = 'sedan_hatch', ['147'] = 'sedan_hatch', ['500'] = 'sedan_hatch',
  golf = 'sedan_hatch', yaris = 'sedan_hatch', vitz = 'sedan_hatch', ['1-series'] = 'sedan_hatch',
  a200 = 'sedan_hatch', ['a-class'] = 'sedan_hatch', clio = 'sedan_hatch', ds3 = 'sedan_hatch', ['308'] = 'sedan_hatch',
  aqua = 'sedan_hatch', alto = 'sedan_hatch', carol = 'sedan_hatch', lapin = 'sedan_hatch', mira = 'sedan_hatch',
  pleo = 'sedan_hatch', pixis = 'sedan_hatch', move = 'sedan_hatch', latte = 'sedan_hatch', canbus = 'sedan_hatch',
  ['n-wgn'] = 'sedan_hatch', otti = 'sedan_hatch', ek = 'sedan_hatch', spark = 'sedan_hatch', swift = 'sedan_hatch',
  jazz = 'sedan_hatch', fit = 'sedan_hatch', corsa = 'sedan_hatch', ['208'] = 'sedan_hatch', ['207'] = 'sedan_hatch',
  -- sedans and coupes
  ['3-series'] = 'sedan', ['330i'] = 'sedan', a4 = 'sedan', ['9-3'] = 'sedan', is250 = 'sedan', corolla = 'sedan',
  rcz = 'sedan', ['307'] = 'sedan', civic = 'sedan', camry = 'sedan', accord = 'sedan', passat = 'sedan',
  ['c-class'] = 'sedan', mazda3 = 'sedan', ['mazda 6'] = 'sedan',
}
local function words(s) return ' ' .. tostring(s or ''):lower():gsub('[^%w%-]+', ' ') .. ' ' end
local function hasWord(w, word) return w:find(' ' .. word .. ' ', 1, true) ~= nil end

function M.kindOf(style, typ, name, text, extra)
  local s = tostring(style or ''):lower()
  local t = tostring(typ or ''):lower()
  local n = tostring(name or ''):lower()
  -- the game's skip list as whole words here ('fire' must not rule out a Toyota Vellfire)
  local nw = words(n:gsub('_', ' '))
  for _, x in ipairs(config.SIMPLE_SKIP) do if hasWord(nw, (x:gsub('_', ''))) then return nil end end
  if t ~= '' and t ~= 'car' and t ~= 'proptraffic' and t ~= 'traffic' then return nil end
  if extra and extra.large then return nil end           -- isLarge: a coach or bus
  local w = words(n:gsub('_', ' ') .. ' ' .. tostring(text or ''))
  for _, x in ipairs(M.NOT_POOL_WORDS) do if hasWord(w, x) then return nil end end
  local vn
  local kei = extra and tostring(extra.japanType or ''):lower() == 'kei'
  for _, r in ipairs(M.KIND_WORDS) do
    -- a kei "wagon" (eK Wagon, N-WGN) is a tall small car, not an estate
    if hasWord(w, r[1]) and not (kei and r[2] == 'sedan_wagon') then vn = r[2]; break end
  end
  -- the game's Body Style when the pack gives one (it knows its own car best)
  if not vn and s ~= '' then
    for _, x in ipairs(NOT_POOL) do if s:find(x, 1, true) then return nil end end
    for _, r in ipairs(KIND_BY_STYLE) do if s:find(r[1], 1, true) then vn = r[2]; break end end
  end
  if not vn then
    -- the longest car name that matches (so 'grand scenic' beats 'scenic')
    local best = 0
    for name2, k in pairs(M.CAR_KIND) do
      if k and #name2 > best and hasWord(w, name2) then vn, best = k, #name2 end
    end
  end
  if not vn and extra and extra.japanType then
    local j = tostring(extra.japanType):lower()
    if j:find('commercial', 1, true) then return nil end   -- trucks, taxis and fleet vans
    if j == 'kei' then vn = 'sedan_hatch' end
  end
  vn = vn or (text and 'sedan')   -- a car we know nothing more of: a sedan (only for packs that say what it is)
  if not vn then return nil end
  for i, k in ipairs(config.POOL) do if k.variant == vn then return i end end
  return nil
end

-- ------------------------------------------------------------------ groups
local function infoOf(model, cfg)
  local base = M.readJson('/vehicles/' .. model .. '/info.json') or {}
  local c = cfg and M.readJson('/vehicles/' .. model .. '/info_' .. cfg .. '.json') or {}
  return {
    style = c['Body Style'] or base['Body Style'], type = base.Type, configType = c['Config Type'] or c.Type,
    text = tostring(c.Configuration or '') .. ' ' .. tostring(c.Description or ''),
    name = c.Configuration or base.Name,
    extra = { large = c.isLarge and true or nil, japanType = c.japanType },
    country = c.Country or base.Country, region = c.Region or base.Region,
    population = tonumber(c.Population or base.Population),
  }
end

-- the regions a pack car serves: its group's when the group names one, plus every region its config's Region tag
-- serves (the game's keys: Agent's pack tags its Japanese cars asiaPacific, some EU cars northAmerica too; Station68
-- 2026-12-07), else its model's Country. Returns a set { [region] = true } and the first one (for the debug window).
local function carRegions(groupRegion, info)
  local set, first = {}, groupRegion
  if groupRegion then set[groupRegion] = true end
  local r = info.region
  if type(r) == 'table' then
    for k, v in pairs(r) do
      local key = type(k) == 'string' and k or v
      local m = type(key) == 'string' and M.GAME_REGION[key:lower()]
      if m then
        for code in pairs(m) do set[code] = true end
        if not first then
          local s = key:lower()
          first = (s == 'northamerica' and 'NA') or (s == 'europe' and 'EU') or (s == 'china' and 'CN') or 'JP'
        end
      end
    end
  end
  if not first then
    first = regions.countryRegion(info.country)
    if first then set[first] = true end
  end
  return set, first
end

function M.scan()
  local groups, why, nCars = {}, {}, 0
  local infoCache = {}
  for _, path in ipairs(M.findGroups()) do
    local g = M.readJson(path)
    if type(g) == 'table' and type(g.data) == 'table' and #g.data > 0 then
      local name = tostring(g.name or path:match('([^/]+)%.vehGroup%.json$') or path)
      local tags = type(g.tags) == 'table' and g.tags or {}
      local gr = { name = name, tags = tags, path = path, cars = {},
        region = regions.regionOfText(name .. ' ' .. table.concat(tags, ' ')) }
      for _, e in ipairs(g.data) do
        local model, cfg = e.model, e.config
        if type(model) == 'string' and model ~= '' and model ~= config.SIMPLE_MODEL then
          local key = model .. '/' .. tostring(cfg)
          local info = infoCache[key]
          if info == nil then
            -- a group may name a config the pack does not have (Agent's JP groups name 2): leave it out, it would
            -- fail to spawn and, being the only car of its region, block the real ones
            info = type(cfg) == 'string' and M.readJson('/vehicles/' .. model .. '/' .. cfg .. '.pc') and infoOf(model, cfg)
              or false
            infoCache[key] = info
          end
          local kind = info and M.kindOf(info.style, info.type, cfg, info.text, info.extra)
          if not info then
            why[key] = 'no such config in the installed files'
          elseif kind and info.configType and tostring(info.configType):lower():find('parked', 1, true) then kind = nil end
          if kind then
            local set, first = carRegions(gr.region, info)
            gr.cars[#gr.cars + 1] = { model = model, config = cfg, paint = e.paintName, kind = kind,
              region = first, regions = set, population = info.population, fam = M.family(model, cfg),
              name = info.name }
          elseif info then
            why[key] = 'no pool kind for body style ' .. tostring(info.style) .. ' / type ' .. tostring(info.type)
          end
        end
      end
      if #gr.cars > 0 then
        groups[#groups + 1] = gr
        nCars = nCars + #gr.cars
      end
    end
  end
  table.sort(groups, function(a, b) return a.name < b.name end)
  M.groups, M.why = groups, why
  diag.log('I', 'pool', 'traffic packs: %d vehicle groups with %d pool cars', #groups, nCars)
  return groups
end

function M.list()
  return M.groups or M.scan()
end

function M.installed() return #M.list() > 0 end

local groupWeights     -- below (the pack groups' weights)

-- names of the groups found, for the settings card
function M.names()
  local out = {}
  local gw = groupWeights(M.list())
  for _, g in ipairs(M.list()) do
    out[#out + 1] = { name = g.name, region = g.region, cars = #g.cars, w = gw[g.name] or 1 }
  end
  return out
end

-- ------------------------------------------------------------------ region
M.here = { iso = nil, region = nil, t = -1e9, since = nil, pending = nil }
-- the region the filter uses now: nil = no filter
function M.activeRegion()
  local r = config.t.poolRegion
  if r == 'any' or r == nil or r == '' then return nil end
  if r == 'auto' then return M.here.region end
  return r
end

-- Called by main every few seconds with the player's lat / lon (nil off Earth). A new region counts only after it
-- held for config.v.poolRegionHold_s (a drive along a border must not flip the pool back and forth). Returns true
-- when the region the pool should use changed.
function M.observe(now, lat, lon)
  local iso, r = regions.at(lat, lon)
  if not r then return false end
  local h = M.here
  if r == h.region then h.pending, h.since = nil, nil; return false end
  if h.region == nil then
    -- the first region too must be read twice in a row (a level start can report a stale position once)
    if h.pending ~= r then h.pending, h.since = r, now; return false end
    h.iso, h.region, h.pending, h.since = iso, r, nil, nil
    diag.log('I', 'pool', 'player region: %s (%s)', r, tostring(iso))
    return config.t.poolRegion == 'auto'
  end
  if h.pending ~= r then h.pending, h.since = r, now; return false end
  if now - h.since < (config.v.poolRegionHold_s or 30) then return false end
  diag.log('I', 'pool', 'player region: %s -> %s (%s)', tostring(h.region), r, tostring(iso))
  h.iso, h.region, h.pending, h.since = iso, r, nil, nil
  return config.t.poolRegion == 'auto'
end

-- does a game config (its Region set, lower-cased keys) serve region r?
function M.gameServes(regionSet, r)
  if not r then return true end
  if type(regionSet) ~= 'table' or next(regionSet) == nil then return true end   -- no Region: everywhere
  for k, v in pairs(regionSet) do
    local key = type(k) == 'string' and k or v
    local m = type(key) == 'string' and M.GAME_REGION[key:lower()]
    if m and m[r] then return true end
  end
  return false
end

-- ------------------------------------------------------------------ choosing pack cars (pure)
-- ------------------------------------------------------------------ the player's picks (2026-12-07)
-- Aidan: "look at traffic pack UI and let users select what cars they want similar to how it works". Agent's tool
-- (Station68 read of agentTrafficTool.lua) has no per-car list: a base group plus extra groups at Rare (10 %) /
-- Medium (50 %) / Common (100 %), and each draw makes a config less likely so the mix spreads. Ours keeps that
-- (a weight per group, same three steps plus Off) and adds what it lacks: a weight per car (Off / Rare / Medium /
-- Common), shown with the game's own preview picture of the car from the player's install.
--   config.t.poolGroupMix  'group name=w;...'   only groups not at Common are listed
--   config.t.poolPicks     'model/family=w;...' only cars not at Common are listed
-- A "car" is a family: the model, or for a pack with many cars in one model the config name's first part
-- ('am5crown220_rs' -> am5crown220): its trims share the car's weight.
M.STEPS = { off = 0, rare = 0.1, medium = 0.5, common = 1 }
function M.family(model, cfg)
  return tostring(model) .. '/' .. (tostring(cfg):match('^([^_]+)_') or '')
end
function M.parseWeights(str)
  local out = {}
  for item in tostring(str or ''):gmatch('[^;]+') do
    local k, w = item:match('^(.-)=([%d%.]+)$')
    if k and k ~= '' then out[k] = math.max(0, math.min(1, tonumber(w) or 1)) end
  end
  return out
end
function M.formatWeights(t)
  local keys = {}
  for k, w in pairs(t) do if w ~= 1 then keys[#keys + 1] = k end end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = k .. '=' .. tostring(t[k]) end
  return table.concat(parts, ';')
end
-- one entry changed ('key=w'), the rest kept: the card sends single changes
function M.setWeight(str, key, w)
  local t = M.parseWeights(str)
  t[key] = math.max(0, math.min(1, tonumber(w) or 1))
  return M.formatWeights(t)
end

-- a group's weight: poolGroupMix, or the older single-group choice (poolGroup: that group only)
function groupWeights(groups)   -- the local declared above M.names
  local gw = M.parseWeights(config.t.poolGroupMix)
  local want = config.t.poolGroup
  if want and want ~= '' then
    local found = false
    for _, g in ipairs(groups or {}) do if g.name == want then found = true; break end end
    if found then
      for _, g in ipairs(groups or {}) do gw[g.name] = (g.name == want) and 1 or 0 end
    end
  end
  return gw
end

-- The pack cars for kind i in region r (nil = any) with their weights: { { car, w }, ... } sorted by key (may be
-- empty). w = the group's weight x the car's weight / the number of its trims here, so a car with 8 trims is as
-- common as a car with one; a car in two groups takes the larger group weight.
function M.candidates(groups, i, r)
  local gw = groupWeights(groups)
  local pw = M.parseWeights(config.t.poolPicks)
  local by, famN = {}, {}
  for _, g in ipairs(groups or {}) do
    local gwt = gw[g.name] or 1
    for _, c in ipairs(g.cars) do
      if c.kind == i and (r == nil or c.region == r or (c.regions and c.regions[r])) then
        local key = c.model .. '/' .. tostring(c.config)
        local e = by[key]
        if not e then
          e = { car = c, g = 0 }
          by[key] = e
          local fam = c.fam or M.family(c.model, c.config)
          famN[fam] = (famN[fam] or 0) + 1
        end
        if gwt > e.g then e.g = gwt end
      end
    end
  end
  local out = {}
  for key, e in pairs(by) do
    local fam = e.car.fam or M.family(e.car.model, e.car.config)
    local w = e.g * (pw[fam] or 1) / famN[fam]
    if w > 0 then out[#out + 1] = { car = e.car, w = w, key = key } end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- the k-th draw from weighted candidates: smooth weighted round robin (each car comes up in proportion to its weight,
-- and a car just drawn waits its turn: the "less likely each time" of Agent's tool, without randomness, so a pool
-- of the same settings is the same pool)
function M.draw(list, k)
  if #list == 0 then return nil end
  local total, cur = 0, {}
  for j, e in ipairs(list) do total = total + e.w; cur[j] = 0 end
  local pick
  for _ = 1, math.max(1, k or 1) do
    pick = nil
    for j, e in ipairs(list) do
      cur[j] = cur[j] + e.w
      if not pick or cur[j] > cur[pick] + 1e-9 then pick = j end
    end
    cur[pick] = cur[pick] - total
  end
  return list[pick].car
end

-- The pack's cars for the card's "Choose cars" list: one row per car (family) with its name, type, regions, preview
-- picture (the game's own <config>.jpg next to the config, from the player's install) and the player's weight.
function M.carList()
  local pw = M.parseWeights(config.t.poolPicks)
  local rows, byFam = {}, {}
  for _, g in ipairs(M.list()) do
    for _, c in ipairs(g.cars) do
      local fam = c.fam or M.family(c.model, c.config)
      local row = byFam[fam]
      if not row then
        row = { key = fam, name = c.name or c.config, kind = config.POOL[c.kind] and config.POOL[c.kind].variant,
          preview = '/vehicles/' .. c.model .. '/' .. tostring(c.config) .. '.jpg', w = pw[fam] or 1, trims = 0,
          regions = {} }
        byFam[fam] = row
        rows[#rows + 1] = row
      end
      row.trims = row.trims + 1
      for rg in pairs(c.regions or {}) do row.regions[rg] = true end
    end
  end
  for _, row in ipairs(rows) do
    local l = {}
    for rg in pairs(row.regions) do l[#l + 1] = rg end
    table.sort(l)
    row.regions = table.concat(l, ' ')
  end
  table.sort(rows, function(a, b)
    if a.kind ~= b.kind then return tostring(a.kind) < tostring(b.kind) end
    return tostring(a.name) < tostring(b.name)
  end)
  return rows
end

-- The k-th pack car of kind i for region r, with the fallbacks above. Returns car, how ('region' | 'fallback' |
-- 'anyRegion') or nil (no pack car of this kind: the game's configs stand in).
function M.pick(groups, i, k, r)
  local tries = { { r, 'region' } }
  if r and regions.FALLBACK[r] then tries[#tries + 1] = { regions.FALLBACK[r], 'fallback' } end
  if r then tries[#tries + 1] = { nil, 'anyRegion' } end
  for _, t in ipairs(tries) do
    local l = M.candidates(groups, i, t[1])
    if #l > 0 then return M.draw(l, k), t[2] end
  end
  return nil
end

function M.reset() M.groups, M.why = nil, {} end

return M
