-- 0.14 car pool (Aidan 2026-12-07): the pool can use an installed traffic pack's cars (vehicle group files, e.g.
-- Agent's Simplified Realistic Traffic: EU and JP groups) and can follow the region under the player. The game's own
-- simplified traffic configs carry a Region tag (simple_traffic 0.40.6: northAmerica / europe / asiaPacific / china).
local S = {}

local function fakeFs(files)
  return {
    find = function(dir, pattern)
      local out = {}
      for path in pairs(files) do
        if path:sub(1, #dir) == dir and path:match('%.vehGroup%.json$') then out[#out + 1] = path end
      end
      return out
    end,
    json = function(path) return files[path] end,
    exists = function(path) return files[path] ~= nil end,
  }
end

-- an Agent-style pack: an EU and a JP group, models with info.json Body Style and Country, configs with no Region
local PACK = {
  ['/vehicleGroups/agentTraffic/agent_eu.vehGroup.json'] = { type = 'custom', name = 'Agent Traffic - EU', data = {
    { model = 'at_golf', config = 'golf_traffic', paintName = 'Red' },
    { model = 'at_golf', config = 'golf_traffic', paintName = 'Blue' },   -- same car, another paint: listed once
    { model = 'at_passat', config = 'passat_traffic' },
    { model = 'at_ducato', config = 'ducato_traffic' },
    { model = 'at_bus', config = 'bus_traffic' },                          -- a coach: not a kind of ours
    { model = 'simple_traffic', config = 'pessima_standard' },             -- the game's own: not a pack car
    { model = 'missing_model', config = 'x' },                             -- not installed
  } },
  ['/vehicleGroups/agentTraffic/agent_jp_urban.vehGroup.json'] = { type = 'custom', name = 'Agent Traffic - JP Urban',
    data = { { model = 'at_hijet', config = 'hijet_traffic' }, { model = 'at_crown', config = 'crown_traffic' } } },
  -- a SimpleNG-style group: no region in the name, the model's Country decides
  ['/vehicleGroups/agentTraffic/sng_traffic.vehGroup.json'] = { type = 'custom', name = 'SimpleNG Traffic - (All)',
    data = { { model = 'SNG_forward', config = 'forward_traffic' }, { model = 'SNG_damas', config = 'damas_traffic' },
      { model = 'SNG_tagged', config = 'tagged_traffic' } } },
  ['/vehicles/at_golf/info.json'] = { ['Body Style'] = 'Hatchback', Type = 'Car', Country = 'Germany' },
  ['/vehicles/at_passat/info.json'] = { ['Body Style'] = 'Sedan', Type = 'Car', Country = 'Germany' },
  ['/vehicles/at_ducato/info.json'] = { ['Body Style'] = 'Van', Type = 'Car', Country = 'Italy' },
  ['/vehicles/at_bus/info.json'] = { ['Body Style'] = 'Bus', Type = 'Truck' },
  ['/vehicles/at_hijet/info.json'] = { ['Body Style'] = 'Kei Truck', Type = 'Truck', Country = 'Japan' },
  ['/vehicles/at_crown/info.json'] = { ['Body Style'] = 'Sedan', Type = 'Car', Country = 'Japan' },
  ['/vehicles/SNG_forward/info.json'] = { ['Body Style'] = 'Truck', Type = 'Truck', Country = 'Japan' },
  ['/vehicles/SNG_damas/info.json'] = { ['Body Style'] = 'Van', Type = 'Car', Country = 'South Korea' },
  ['/vehicles/SNG_tagged/info.json'] = { ['Body Style'] = 'Wagon', Type = 'Car', Country = 'Japan' },
  ['/vehicles/SNG_tagged/info_tagged_traffic.json'] = { Type = 'PropTraffic', Region = { 'europe' } },
}

local function freshCarpool(files)
  package.loaded['hwTraffic/carpool'] = nil
  local cp = require('hwTraffic/carpool')
  cp.fs = fakeFs(files or PACK)
  cp.packs = nil
  return cp
end

function S.region_at_places()
  local cp = freshCarpool({})
  T.eq(cp.regionAt(47.6, -122.3), 'northAmerica', 'Seattle')
  T.eq(cp.regionAt(19.4, -99.1), 'northAmerica', 'Mexico City')
  T.eq(cp.regionAt(21.3, -157.8), 'northAmerica', 'Honolulu')
  T.eq(cp.regionAt(51.5, -0.1), 'europe', 'London')
  T.eq(cp.regionAt(41.9, 12.5), 'europe', 'Rome')
  T.eq(cp.regionAt(55.8, 37.6), 'europe', 'Moscow')
  T.eq(cp.regionAt(35.7, 139.7), 'japan', 'Tokyo')
  T.eq(cp.regionAt(43.06, 141.35), 'japan', 'Sapporo')
  T.eq(cp.regionAt(37.6, 127.0), 'asiaPacific', 'Seoul (not China)')
  T.eq(cp.regionAt(25.0, 121.5), 'asiaPacific', 'Taipei')
  T.eq(cp.regionAt(39.9, 116.4), 'china', 'Beijing')
  T.eq(cp.regionAt(31.2, 121.5), 'china', 'Shanghai')
  T.eq(cp.regionAt(-33.9, 151.2), 'asiaPacific', 'Sydney')
  T.eq(cp.regionAt(-36.8, 174.8), 'asiaPacific', 'Auckland')
  T.eq(cp.regionAt(-23.5, -46.6), 'other', 'Sao Paulo')
  T.eq(cp.regionAt(-1.3, 36.8), 'other', 'Nairobi')
  T.eq(cp.regionAt(nil, nil), nil, 'no pose')
  T.eq(cp.stockTag('japan'), 'asiaPacific', 'the game tags Japan as asiaPacific')
  T.eq(cp.stockTag('other'), nil, 'no game tag: no filter')
end

function S.scan_finds_pack_cars()
  local cp = freshCarpool()
  local p = cp.scan()
  local by = {}
  for _, c in ipairs(p.cars) do by[c.model .. '/' .. c.config] = c end
  T.eq(#p.cars, 7, 'golf, passat, ducato, hijet, crown, damas, tagged (not forward, bus): ' .. #p.cars)
  T.eq(by['at_golf/golf_traffic'].kind, 'sedan_hatch', 'hatchback')
  T.eq(by['at_golf/golf_traffic'].paint, 'Red', 'first paint kept')
  T.ok(by['at_golf/golf_traffic'].regions.europe, 'EU group -> europe')
  T.eq(by['at_ducato/ducato_traffic'].kind, 'van', 'van')
  T.ok(by['at_hijet/hijet_traffic'].regions.japan, 'JP group -> japan')
  T.eq(by['at_hijet/hijet_traffic'].kind, 'pickup', 'kei truck -> pickup')
  T.ok(by['SNG_damas/damas_traffic'].regions.asiaPacific, 'no region in group: Country South Korea')
  T.ok(by['SNG_tagged/tagged_traffic'].regions.europe and not by['SNG_tagged/tagged_traffic'].regions.japan,
    'the config Region tag wins over Country')
  T.eq(by['SNG_forward/forward_traffic'], nil, 'truck body: not ours')
  T.eq(by['at_bus/bus_traffic'], nil, 'bus: not ours')
  T.eq(by['simple_traffic/pessima_standard'], nil, 'the game model is never a pack car')
  T.eq(p.names.agentTraffic, 7, 'pack named by its folder')
  T.ok(cp.installed(), 'installed')
  T.eq(#freshCarpool({}).scan().cars, 0, 'nothing installed')
  T.ok(not freshCarpool({}).installed(), 'not installed')
end

function S.kinds_of_body_styles()
  local cp = freshCarpool({})
  T.eq(cp.kindOf('Coupe', 'Car'), 'sedan', 'coupe')
  T.eq(cp.kindOf('Liftback', 'Car'), 'sedan_hatch', 'liftback')
  T.eq(cp.kindOf('Unusual', 'Car'), 'sedan', 'odd car: sedan')
  T.eq(cp.kindOf(nil, 'Car'), 'sedan', 'no style')
  T.eq(cp.kindOf('SUV', 'Truck'), 'suv', 'suv')
  T.eq(cp.kindOf('Truck', 'Truck'), nil, 'truck')
  T.eq(cp.kindOf('Bus', 'Car'), nil, 'bus')
  T.eq(cp.kindOf('Unusual', 'Truck'), nil, 'odd truck')
  T.eq(cp.COUNTRY_REGION.brazil, 'other', 'Brazil: rest of the world')
end

function S.pack_cars_by_region()
  local cp = freshCarpool()
  T.eq(#cp.packCars('sedan', 'europe'), 1, 'Europe: the passat')
  T.eq(cp.packCars('sedan', 'europe')[1].model, 'at_passat', 'passat')
  T.eq(cp.packCars('sedan', 'japan')[1].model, 'at_crown', 'Japan: the crown')
  T.eq(cp.packCars('sedan', 'asiaPacific')[1].model, 'at_crown', 'Asia-Pacific: Japanese cars stand in')
  T.eq(#cp.packCars('sedan', 'northAmerica'), 0, 'North America: none (the game fills it)')
  T.eq(#cp.packCars('sedan', nil), 2, 'region off: every sedan')
  T.eq(#cp.packCars('van', 'asiaPacific'), 1, 'Asia-Pacific van: the damas (exact before near)')
end

function S.pick_for_sources()
  local cp = freshCarpool()
  package.loaded['hwTraffic/fleet'] = nil
  local fleet = require('hwTraffic/fleet')
  local cat = { pessima = { 'pessima_a', 'pessima_b' }, covet_body = { 'covet_a' } }
  local euCat = { pessima = { 'pessima_eu' } }
  local sedan = { variant = 'sedan', bodies = { 'pessima' } }
  local function it(k) return { variant = sedan.variant, bodies = sedan.bodies, k = k } end
  -- game only, no region: as before
  local m, c, from = fleet.pickFor(it(1), nil, 'game', cat, false, cp.packCars)
  T.eq(m .. '/' .. c .. '/' .. from, 'simple_traffic/pessima_a/game', 'game')
  -- game, region with tagged configs
  m, c = fleet.pickFor(it(1), 'europe', 'game', cat, euCat, cp.packCars)
  T.eq(c, 'pessima_eu', 'Europe-tagged game config')
  -- region with none of this kind tagged: every config of the kind
  m, c = fleet.pickFor({ variant = 'sedan_hatch', bodies = { 'covet_body' }, k = 1 }, 'europe', 'game', cat, euCat,
    cp.packCars)
  T.eq(c, 'covet_a', 'no regional config: any')
  -- packs: the pack's car where it has the kind for the region
  m, c, from = fleet.pickFor(it(1), 'europe', 'packs', cat, euCat, cp.packCars)
  T.eq(m .. '/' .. from, 'at_passat/pack', 'pack sedan in Europe')
  m, c, from = fleet.pickFor(it(2), 'europe', 'packs', cat, euCat, cp.packCars)
  T.eq(m, 'at_passat', 'packs: every sedan from the pack')
  -- packs where the pack has no car for the region: the game's
  m, c, from = fleet.pickFor(it(1), 'northAmerica', 'packs', cat, false, cp.packCars)
  T.eq(m .. '/' .. from, 'simple_traffic/game', 'no pack car in North America')
  -- both: odd from the pack, even from the game
  local _, _, f1 = fleet.pickFor(it(1), 'europe', 'both', cat, euCat, cp.packCars)
  local _, _, f2 = fleet.pickFor(it(2), 'europe', 'both', cat, euCat, cp.packCars)
  T.eq(f1 .. ',' .. f2, 'pack,game', 'both alternates')
end

function S.region_catalogue_filters_tags()
  freshCarpool({})
  package.loaded['hwTraffic/fleet'] = nil
  local fleet = require('hwTraffic/fleet')
  local pcs = { p_na = 'simple_traffic_pessima', p_eu = 'simple_traffic_pessima', p_both = 'simple_traffic_pessima',
    p_none = 'simple_traffic_pessima' }
  local infos = { p_na = { Region = { 'northAmerica' } }, p_eu = { Region = { europe = true } },
    p_both = { Region = { 'northAmerica', 'asiaPacific' } }, p_none = {} }
  local names = { 'p_both', 'p_eu', 'p_na', 'p_none' }
  local function pc(n) return { parts = { simple_traffic_model = pcs[n] } } end
  local function info(n) return infos[n] end
  T.eq(table.concat(fleet.buildRegionCatalogue(names, pc, info, 'europe').pessima, ','), 'p_eu', 'Europe (set form)')
  T.eq(table.concat(fleet.buildRegionCatalogue(names, pc, info, 'northAmerica').pessima, ','), 'p_both,p_na', 'NA')
  T.eq(table.concat(fleet.buildRegionCatalogue(names, pc, info, 'asiaPacific').pessima, ','), 'p_both', 'AP')
  T.eq(#fleet.buildRegionCatalogue(names, pc, info, nil).pessima, 4, 'no tag: all')
end

function S.watch_respawns_on_region_change()
  local cp = freshCarpool({})
  local w = {}
  T.ok(not cp.watch(w, 'off', 'europe', 'japan'), 'off: never')
  T.ok(not cp.watch(w, 'auto', 'europe', 'europe'), 'same region')
  T.ok(not cp.watch(w, 'auto', 'europe', 'japan'), 'first check: wait')
  T.ok(cp.watch(w, 'auto', 'europe', 'japan'), 'second check: respawn')
  T.ok(not cp.watch(w, 'auto', 'europe', 'japan'), 'count restarts')
  T.ok(not cp.watch(w, 'auto', 'europe', 'europe'), 'back: reset')
  T.ok(not cp.watch(w, 'auto', 'europe', 'japan'), 'one miss again')
  T.ok(not cp.watch(w, 'auto', 'europe', nil), 'no pose: reset, never')
  T.eq(cp.wanted('off', nil), nil, 'off: any')
  T.eq(cp.wanted('japan', nil), 'japan', 'fixed')
  T.eq(cp.wanted('auto', function() return 48.1, 11.6 end), 'europe', 'Munich')
  T.eq(cp.wanted('auto', function() return nil end), nil, 'auto with no pose: any')
end

return S
