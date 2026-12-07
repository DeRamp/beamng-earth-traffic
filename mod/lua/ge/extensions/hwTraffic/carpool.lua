-- hwTraffic carpool: which cars our pool spawns (0.14, Aidan 2026-12-07: "user settings to adjust the pool of cars ...
-- that lite car mod to be compatible, the one that lets you choose different regional traffic ... our pool built
-- using those cars as an option if that is installed ... optionally change pools based on global location").
--
-- Two settings (config.t, ESC > Traffic > Advanced > Car pool):
--   poolCars    'game'  the game's simplified traffic cars (simple_traffic), as before
--               'packs' cars of installed traffic packs where a pack has that kind of car for the region, the game's
--                       cars for the rest
--               'both'  the two mixed
--   poolRegion  'off'   every car, wherever the player is (as before)
--               'auto'  the region under the player (BeamNG.Earth's pose); the pool is spawned again when it changes
--               <id>    always that region (one of M.REGIONS)
--
-- Regions. The game tags its own traffic configs: info_<config>.json "Region" = a list of northAmerica, europe,
-- asiaPacific, china (simple_traffic 0.40.6: 252 of 254 configs; game traffic filters on the level's info.json region
-- the same way, gameplay/traffic/trafficUtils.lua). Ours add japan (the traffic packs ship a Japan group) and other.
--
-- Traffic packs. A pack ships vehicle group files, /vehicleGroups/<pack>/<name>.vehGroup.json, the game's format
-- ({ type, name, tags, data = { { model, config, paintName }, ... } }; Agent's Simplified Realistic Traffic and
-- SimpleNG put theirs in vehicleGroups/agentTraffic/). Every model/config listed there that is not the game's own
-- simple_traffic is a pack car. Its look (our pool kind) comes from the config's or model's info "Body Style"; its
-- region from the config's "Region" if it has one, else words in the group's file or name ("EU", "JP", ...), else the
-- model's "Country". Nothing of any pack ships with or is copied into our mod: the player installs the pack.
-- Pure apart from the injectable file access (M.fs), so tests run offline.
local M = {}

M.REGIONS = { 'northAmerica', 'europe', 'japan', 'asiaPacific', 'china', 'other' }
M.LABELS = { northAmerica = 'North America', europe = 'Europe', japan = 'Japan', asiaPacific = 'Asia-Pacific',
  china = 'China', other = 'Rest of the world' }
local isRegion = {}
for _, r in ipairs(M.REGIONS) do isRegion[r] = true end
M.isRegion = isRegion

-- ------------------------------------------------------------------ where on Earth (pure)
-- Rough boxes, tested in order; enough to pick a car mix, not borders. lat, lon in degrees.
local BOXES = {
  { 'asiaPacific', 33, 43.5, 124, 129.6 },          -- Korea (before Japan's and China's boxes)
  { 'japan', 24, 46.5, 122.5, 146.5 },
  { 'asiaPacific', 21.5, 25.5, 119.5, 122.5 },      -- Taiwan
  { 'china', 18, 54, 73, 135 },
  { 'asiaPacific', -48, -9, 110, 180 },             -- Australia, New Zealand
  { 'asiaPacific', -11, 24, 92, 141 },              -- South-East Asia
  { 'asiaPacific', 5, 37, 60, 92 },                 -- India, Pakistan, Bangladesh
  { 'northAmerica', 14, 84, -170, -50 },            -- Canada, USA, Mexico
  { 'northAmerica', 18, 23, -161, -154 },           -- Hawaii
  { 'northAmerica', 7, 14, -93, -59 },              -- Central America, Caribbean
  { 'europe', 34, 72, -25, 45 },                    -- Europe, Turkey
  { 'europe', 45, 78, 45, 180 },                    -- Russia east of the Urals
}
function M.regionAt(lat, lon)
  if type(lat) ~= 'number' or type(lon) ~= 'number' then return nil end
  for _, b in ipairs(BOXES) do
    if lat >= b[2] and lat <= b[3] and lon >= b[4] and lon <= b[5] then return b[1] end
  end
  return 'other'
end

-- The game's own Region tag for one of ours (nil = the game has none: no filter).
local STOCK_TAG = { northAmerica = 'northAmerica', europe = 'europe', japan = 'asiaPacific', asiaPacific = 'asiaPacific',
  china = 'china' }
function M.stockTag(region) return region and STOCK_TAG[region] or nil end

-- A region close enough when a pack has none of the exact one (Japanese cars stand for Asia-Pacific and back).
local NEAR = { japan = 'asiaPacific', asiaPacific = 'japan' }

-- ------------------------------------------------------------------ looks and origins of pack cars (pure)
-- info "Body Style" (lowercase) -> our pool kind (config.POOL variant). nil = not a highway car of ours (bus, truck:
-- the pool's truck kind is the semi).
M.BODY_KIND = {
  sedan = 'sedan', coupe = 'sedan', convertible = 'sedan', roadster = 'sedan', ['sports car'] = 'sedan',
  hatchback = 'sedan_hatch', ['kei car'] = 'sedan_hatch', liftback = 'sedan_hatch',
  wagon = 'sedan_wagon', estate = 'sedan_wagon', ['station wagon'] = 'sedan_wagon', ['shooting brake'] = 'sedan_wagon',
  suv = 'suv', ['off-road'] = 'suv', offroad = 'suv',
  crossover = 'suv_cross', cuv = 'suv_cross',
  pickup = 'pickup', ute = 'pickup', ['kei truck'] = 'pickup', ['pickup truck'] = 'pickup',
  van = 'van', ['panel van'] = 'van', ['cargo van'] = 'van',
  minivan = 'van_mini', mpv = 'van_mini', ['kei van'] = 'van_mini', minibus = 'van_mini',
}
M.NOT_OURS = { bus = true, coach = true, truck = true, ['box truck'] = true, semi = true, trailer = true,
  tractor = true, motorcycle = true }
function M.kindOf(bodyStyle, vtype)
  local b = type(bodyStyle) == 'string' and bodyStyle:lower():gsub('^%s+', ''):gsub('%s+$', '') or ''
  if M.BODY_KIND[b] then return M.BODY_KIND[b] end
  if M.NOT_OURS[b] then return nil end
  -- any other body style ('Unusual', none) of a car drives as a sedan
  if type(vtype) == 'string' and vtype:lower() == 'car' then return 'sedan' end
  return nil
end

M.COUNTRY_REGION = {
  ['united states'] = 'northAmerica', usa = 'northAmerica', canada = 'northAmerica', mexico = 'northAmerica',
  germany = 'europe', france = 'europe', italy = 'europe', ['united kingdom'] = 'europe', uk = 'europe',
  england = 'europe', britain = 'europe', ['great britain'] = 'europe', sweden = 'europe', spain = 'europe',
  poland = 'europe', czechia = 'europe', ['czech republic'] = 'europe', czechoslovakia = 'europe', russia = 'europe',
  ['soviet union'] = 'europe', ussr = 'europe', netherlands = 'europe', belgium = 'europe', austria = 'europe',
  romania = 'europe', yugoslavia = 'europe', serbia = 'europe', ['east germany'] = 'europe', portugal = 'europe',
  finland = 'europe', norway = 'europe', denmark = 'europe', hungary = 'europe', ukraine = 'europe', turkey = 'europe',
  switzerland = 'europe', japan = 'japan', ['south korea'] = 'asiaPacific', korea = 'asiaPacific',
  australia = 'asiaPacific', ['new zealand'] = 'asiaPacific', india = 'asiaPacific', malaysia = 'asiaPacific',
  thailand = 'asiaPacific', indonesia = 'asiaPacific', china = 'china',
  brazil = 'other', argentina = 'other', chile = 'other', ['south africa'] = 'other', iran = 'other',
}
-- words in a group's file or name -> region
M.WORD_REGION = {
  eu = 'europe', europe = 'europe', european = 'europe', euro = 'europe',
  jp = 'japan', jpn = 'japan', japan = 'japan', japanese = 'japan',
  us = 'northAmerica', usa = 'northAmerica', na = 'northAmerica', america = 'northAmerica', american = 'northAmerica',
  cn = 'china', china = 'china', chinese = 'china',
  au = 'asiaPacific', aus = 'asiaPacific', australia = 'asiaPacific', asia = 'asiaPacific', kr = 'asiaPacific',
  korea = 'asiaPacific',
}
function M.regionOfText(s)
  if type(s) ~= 'string' then return nil end
  for w in s:lower():gmatch('%a+') do if M.WORD_REGION[w] then return M.WORD_REGION[w] end end
  return nil
end

-- the regions of a config's info "Region" (a list, a string or the game's { tag = true } set), ours from theirs
local FROM_STOCK = { northAmerica = 'northAmerica', europe = 'europe', asiaPacific = 'asiaPacific', china = 'china',
  japan = 'japan' }
function M.regionsOfTag(tag)
  local out = {}
  if type(tag) == 'string' then tag = { tag } end
  if type(tag) ~= 'table' then return out end
  for k, v in pairs(tag) do
    local name = type(k) == 'string' and v == true and k or (type(v) == 'string' and v) or nil
    if name and FROM_STOCK[name] then out[FROM_STOCK[name]] = true end
  end
  return out
end

-- ------------------------------------------------------------------ file access (injectable for tests)
M.fs = {
  find = function(dir, pattern)
    local ok, list = pcall(function() return FS:findFiles(dir, pattern, -1, true, false) end)
    return ok and list or {}
  end,
  json = function(path)
    local jr = rawget(_G, 'jsonReadFile')
    if not jr then return nil end
    local ok, t = pcall(jr, path)
    return ok and t or nil
  end,
  exists = function(path)
    local ok, r = pcall(function() return FS:fileExists(path) end)
    return ok and r and true or false
  end,
}

-- ------------------------------------------------------------------ installed packs
M.GROUP_DIR = '/vehicleGroups/'
M.SKIP_MODELS = { simple_traffic = true }
M.packs = nil        -- { cars = { { model, config, kind, regions = {set}, pack, paint } }, names = { pack -> n }, files }

local function packName(path)
  local rest = path:sub(#M.GROUP_DIR + 1)
  return rest:match('^([^/]+)/') or 'vehicleGroups'
end

-- Reads every vehicle group file once (per session; M.rescan() to read again).
function M.scan()
  if M.packs then return M.packs end
  local fs = M.fs
  local cars, seen, names, files, skipped = {}, {}, {}, 0, 0
  local modelInfo = {}
  local function minfo(model)
    if modelInfo[model] == nil then modelInfo[model] = fs.json('/vehicles/' .. model .. '/info.json') or false end
    return modelInfo[model] or nil
  end
  local list = fs.find(M.GROUP_DIR, '*.vehGroup.json')
  table.sort(list)
  for _, path in ipairs(list) do
    local g = fs.json(path)
    local data = type(g) == 'table' and (g.data or g)
    if type(data) == 'table' and data[1] then
      files = files + 1
      local pack = packName(path)
      local fileRegion = M.regionOfText(path:match('([^/]+)$')) or M.regionOfText(g.name)
      for _, e in ipairs(data) do
        local model, cfg = type(e) == 'table' and e.model, type(e) == 'table' and e.config
        if type(model) == 'string' and type(cfg) == 'string' and model ~= '' and cfg ~= ''
          and not M.SKIP_MODELS[model] then
          local key = model .. '/' .. cfg
          local car = seen[key]
          if not car then
            local mi = minfo(model)
            local ci = fs.json('/vehicles/' .. model .. '/info_' .. cfg .. '.json')
            if mi or ci or fs.exists('/vehicles/' .. model .. '/' .. cfg .. '.pc') then
              mi, ci = mi or {}, ci or {}
              local kind = M.kindOf(ci['Body Style'] or mi['Body Style'], ci.Type ~= 'PropTraffic' and ci.Type or mi.Type)
              if kind then
                car = { model = model, config = cfg, kind = kind, regions = M.regionsOfTag(ci.Region), pack = pack,
                  paint = type(e.paintName) == 'string' and e.paintName ~= '' and e.paintName or nil,
                  country = mi.Country }
                car.fromTag = next(car.regions) ~= nil   -- the config's own Region tag wins over group names
                if not car.fromTag then
                  local r = fileRegion or M.COUNTRY_REGION[(type(mi.Country) == 'string' and mi.Country or ''):lower()]
                  if r then car.regions[r] = true end
                end
                seen[key] = car
                cars[#cars + 1] = car
                names[pack] = (names[pack] or 0) + 1
              else
                skipped = skipped + 1
              end
            else
              skipped = skipped + 1
            end
          elseif fileRegion and not car.fromTag then
            car.regions[fileRegion] = true   -- listed again in another region's group
          end
        end
      end
    end
  end
  M.packs = { cars = cars, names = names, files = files, skipped = skipped }
  return M.packs
end
function M.rescan() M.packs = nil; return M.scan() end

function M.installed()
  local p = M.scan()
  return #p.cars > 0
end

-- Pack cars of a kind for a region (nil = any): the exact region first, then the near one (japan / asiaPacific).
-- A car with no region at all only counts when the region is off.
function M.packCars(kind, region)
  local p = M.scan()
  local exact, near, any = {}, {}, {}
  for _, c in ipairs(p.cars) do
    if c.kind == kind then
      any[#any + 1] = c
      if region and c.regions[region] then exact[#exact + 1] = c
      elseif region and NEAR[region] and c.regions[NEAR[region]] then near[#near + 1] = c end
    end
  end
  if not region then return any end
  if #exact > 0 then return exact end
  return near
end

-- ------------------------------------------------------------------ the region the pool is for
-- setting: config.t.poolRegion; latLon: function -> lat, lon (BeamNG.Earth's pose)
function M.wanted(setting, latLon)
  if setting == nil or setting == 'off' then return nil end
  if isRegion[setting] then return setting end
  if setting == 'auto' then
    local lat, lon
    if latLon then lat, lon = latLon() end
    return M.regionAt(lat, lon)    -- nil when there is no pose (not on BeamNG.Earth): no filter
  end
  return nil
end

-- Called every few seconds with the pool ready: true when the pool should be spawned again for a new region (setting
-- 'auto', the region under the player differs from the pool's on two checks in a row). w keeps the count.
function M.watch(w, setting, poolRegion, here)
  if setting ~= 'auto' or here == nil or here == poolRegion then w.regionMiss = 0; return false end
  w.regionMiss = (w.regionMiss or 0) + 1
  if w.regionMiss >= 2 then w.regionMiss = 0; return true end
  return false
end

-- BeamNG.Earth's pose, or nil
function M.earthLatLon()
  local api = rawget(_G, 'beamngEarth_api')
  if type(api) ~= 'table' or type(api.pose) ~= 'function' then return nil end
  local ok, p = pcall(api.pose)
  if ok and type(p) == 'table' and type(p.lat) == 'number' and type(p.lon) == 'number' then return p.lat, p.lon end
  return nil
end

-- For the settings card: packs found and the cars of each.
function M.summary()
  local p = M.scan()
  local out = {}
  for name, n in pairs(p.names) do out[#out + 1] = { name = name, cars = n } end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

return M
