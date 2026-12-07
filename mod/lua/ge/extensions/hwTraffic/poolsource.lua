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
-- emergency vehicle, parked twin: the pool has no stand-in kind for those while semis are off).
local KIND_BY_STYLE = {
  { 'pickup', 'pickup' }, { 'minivan', 'van_mini' }, { 'mpv', 'van_mini' }, { 'kei van', 'van_mini' },
  { 'van', 'van' }, { 'crossover', 'suv_cross' }, { 'suv', 'suv' }, { 'off-road', 'suv' }, { 'offroad', 'suv' },
  { 'wagon', 'sedan_wagon' }, { 'estate', 'sedan_wagon' }, { 'hatch', 'sedan_hatch' }, { 'kei', 'sedan_hatch' },
  { 'coupe', 'sedan' }, { 'convertible', 'sedan' }, { 'roadster', 'sedan' }, { 'sedan', 'sedan' }, { 'saloon', 'sedan' },
}
local NOT_POOL = { 'truck', 'bus', 'coach', 'semi', 'tractor', 'trailer', 'prop', 'parked', 'police', 'ambulance',
  'fire', 'taxi', 'utility' }
function M.kindOf(style, typ, name)
  local s = tostring(style or ''):lower()
  local t = tostring(typ or ''):lower()
  local n = tostring(name or ''):lower()
  for _, w in ipairs(config.SIMPLE_SKIP) do if n:find(w, 1, true) then return nil end end
  if t ~= '' and t ~= 'car' and t ~= 'proptraffic' and t ~= 'traffic' then return nil end
  for _, w in ipairs(NOT_POOL) do if s:find(w, 1, true) then return nil end end
  local vn
  for _, r in ipairs(KIND_BY_STYLE) do if s:find(r[1], 1, true) then vn = r[2]; break end end
  if not vn then return nil end
  for i, k in ipairs(config.POOL) do if k.variant == vn then return i end end
  return nil
end

-- ------------------------------------------------------------------ groups
local function infoOf(model, cfg)
  local base = M.readJson('/vehicles/' .. model .. '/info.json') or {}
  local c = cfg and M.readJson('/vehicles/' .. model .. '/info_' .. cfg .. '.json') or {}
  return {
    style = c['Body Style'] or base['Body Style'], type = base.Type, configType = c.Type,
    country = c.Country or base.Country, region = c.Region or base.Region,
    population = tonumber(c.Population or base.Population),
  }
end

-- the region of a pack car: its group's when the group names one, else its config's Region (the game's keys), else
-- its model's Country
local function carRegion(groupRegion, info)
  if groupRegion then return groupRegion end
  local r = info.region
  if type(r) == 'table' then
    for k, v in pairs(r) do
      local key = type(k) == 'string' and k or v
      if type(key) == 'string' then
        local s = key:lower()
        if s == 'northamerica' then return 'NA' elseif s == 'europe' then return 'EU'
        elseif s == 'asiapacific' then return 'JP' elseif s == 'china' then return 'CN' end
      end
    end
  end
  return regions.countryRegion(info.country)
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
          if not info then info = infoOf(model, cfg); infoCache[key] = info end
          local kind = M.kindOf(info.style, info.type, cfg)
          if kind and info.configType and tostring(info.configType):lower():find('parked', 1, true) then kind = nil end
          if kind then
            gr.cars[#gr.cars + 1] = { model = model, config = cfg, paint = e.paintName, kind = kind,
              region = carRegion(gr.region, info), population = info.population }
          else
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

-- names of the groups found, for the settings card
function M.names()
  local out = {}
  for _, g in ipairs(M.list()) do
    out[#out + 1] = { name = g.name, region = g.region, cars = #g.cars }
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
    h.iso, h.region = iso, r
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
-- The pack cars for kind i in region r (nil = any), round-robin by model so a kind with several models shows them
-- all before any repeats: { car, ... } (may be empty).
function M.candidates(groups, i, r)
  local byModel, models = {}, {}
  local want = config.t.poolGroup
  if want and want ~= '' then
    local found = false
    for _, g in ipairs(groups or {}) do if g.name == want then found = true; break end end
    if not found then want = nil end     -- the chosen pack is gone: every group found
  end
  for _, g in ipairs(groups or {}) do
    if want == nil or want == '' or g.name == want then
      for _, c in ipairs(g.cars) do
        if c.kind == i and (r == nil or c.region == r) then
          local key = c.model .. '/' .. tostring(c.config)
          if not byModel[c.model] then byModel[c.model] = {}; models[#models + 1] = c.model end
          local l = byModel[c.model]
          local dup = false
          for _, x in ipairs(l) do if x.model .. '/' .. tostring(x.config) == key then dup = true; break end end
          if not dup then l[#l + 1] = c end
        end
      end
    end
  end
  table.sort(models)
  for _, m in ipairs(models) do table.sort(byModel[m], function(a, b) return tostring(a.config) < tostring(b.config) end) end
  local out, round = {}, 1
  while true do
    local any = false
    for _, m in ipairs(models) do
      local c = byModel[m][round]
      if c then out[#out + 1] = c; any = true end
    end
    if not any then break end
    round = round + 1
  end
  return out
end

-- The k-th pack car of kind i for region r, with the fallbacks above. Returns car, how ('region' | 'fallback' |
-- 'anyRegion') or nil (no pack car of this kind: the game's configs stand in).
function M.pick(groups, i, k, r)
  local tries = { { r, 'region' } }
  if r and regions.FALLBACK[r] then tries[#tries + 1] = { regions.FALLBACK[r], 'fallback' } end
  if r then tries[#tries + 1] = { nil, 'anyRegion' } end
  for _, t in ipairs(tries) do
    local l = M.candidates(groups, i, t[1])
    if #l > 0 then return l[(math.max(1, k or 1) - 1) % #l + 1], t[2] end
  end
  return nil
end

function M.reset() M.groups, M.why = nil, {} end

return M
