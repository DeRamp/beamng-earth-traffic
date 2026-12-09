-- 2026-12-07 (Aidan): "user settings to adjust the pool of cars ... that lite car mod ... that lets you chose different
-- regional traffic. I want our pool to be built using those cars as an option if that is installed. And have it
-- optional change pools based on global location". poolsource.lua, regions.lua, fleet.item / counts / pickSimple.
-- The pack files here are made up in the layout Station68 found (SimpleNG v1.1, 2026-12-07): own model folders,
-- vehicleGroups/agentTraffic/*.vehGroup.json with { type, name, tags, data = { { model, config, paintName } } }, a
-- traffic config's info with Type PropTraffic + Population only, Body Style and Country in the model's info.json.
local config = require('hwTraffic/config')
local regions = require('hwTraffic/regions')
local poolsource = require('hwTraffic/poolsource')
local fleet = require('hwTraffic/fleet')

local S = {}

local function idx(variant)
  for i, k in ipairs(config.POOL) do if k.variant == variant then return i end end
end

local FILES = {
  ['/vehicleGroups/agentTraffic/eu.vehGroup.json'] = { type = 'custom', name = "Agent's Traffic - EU", tags = { 'agent' },
    data = { { model = 'X_golf', config = 'golf_traffic', paintName = 'Red' },
             { model = 'X_passat', config = 'passat_traffic' },
             { model = 'X_passat', config = 'passatb_traffic' },
             { model = 'X_truck', config = 'truck_traffic' },
             { model = 'X_golf', config = 'golf_parked' } } },
  ['/vehicleGroups/agentTraffic/jp.vehGroup.json'] = { type = 'custom', name = "Agent's Traffic - JP (Urban)",
    data = { { model = 'X_kei', config = 'kei_traffic' }, { model = 'X_crown', config = 'crown_traffic' } } },
  ['/vehicleGroups/agentTraffic/sng.vehGroup.json'] = { type = 'custom', name = 'SimpleNG Traffic - (All)',
    tags = { 'sng_traffic' }, data = { { model = 'X_damas', config = 'damas_traffic' },
      { model = 'X_bigsedan', config = 'big_traffic' } } },
  ['/vehicleGroups/empty.vehGroup.json'] = { type = 'custom', name = 'nothing', data = {} },
  ['/vehicles/X_golf/info.json'] = { Type = 'Car', ['Body Style'] = 'Hatchback', Country = 'Germany' },
  ['/vehicles/X_passat/info.json'] = { Type = 'Car', ['Body Style'] = 'Wagon', Country = 'Germany' },
  ['/vehicles/X_truck/info.json'] = { Type = 'Truck', ['Body Style'] = 'Truck', Country = 'Japan' },
  ['/vehicles/X_kei/info.json'] = { Type = 'Car', ['Body Style'] = 'Kei Van', Country = 'Japan' },
  ['/vehicles/X_crown/info.json'] = { Type = 'Car', ['Body Style'] = 'Sedan', Country = 'Japan' },
  ['/vehicles/X_damas/info.json'] = { Type = 'Car', ['Body Style'] = 'Van', Country = 'South Korea' },
  ['/vehicles/X_bigsedan/info.json'] = { Type = 'Car', ['Body Style'] = 'Sedan', Country = 'United States' },
  ['/vehicles/X_golf/info_golf_traffic.json'] = { Type = 'PropTraffic', Population = 9000 },
  -- the configs that exist (a group may name one that does not: Agent's JP groups name 2, Station68 2026-12-07)
  ['/vehicles/X_golf/golf_traffic.pc'] = { parts = {} }, ['/vehicles/X_passat/passat_traffic.pc'] = { parts = {} },
  ['/vehicles/X_passat/passatb_traffic.pc'] = { parts = {} }, ['/vehicles/X_truck/truck_traffic.pc'] = { parts = {} },
  ['/vehicles/X_golf/golf_parked.pc'] = { parts = {} }, ['/vehicles/X_kei/kei_traffic.pc'] = { parts = {} },
  ['/vehicles/X_crown/crown_traffic.pc'] = { parts = {} }, ['/vehicles/X_damas/damas_traffic.pc'] = { parts = {} },
  ['/vehicles/X_bigsedan/big_traffic.pc'] = { parts = {} },
  ['/vehicles/X_golf/info_golf_parked.json'] = { Type = 'PropParked', Population = 9000 },
}

local function install(files)
  poolsource.reset()
  poolsource.readJson = function(p) return files[p] end
  poolsource.findGroups = function()
    local out = {}
    for p in pairs(files) do if p:find('%.vehGroup%.json$') then out[#out + 1] = p end end
    table.sort(out)
    return out
  end
end

-- the shipped defaults (Aidan 2026-12-07: "make defaults that make sense"), read before any test changes them
local DEFAULT_CARS, DEFAULT_REGION = config.t.poolCars, config.t.poolRegion
function S.defaults_follow_the_player_and_use_a_pack()
  T.eq(DEFAULT_CARS, 'auto', 'car models: a pack when one is installed')
  T.eq(DEFAULT_REGION, 'auto', 'match local cars: on')
end

local function reset()
  config.t.poolCars, config.t.poolRegion, config.t.poolGroup = 'game', 'any', ''
  config.t.poolGroupMix, config.t.poolPicks = '', ''
  poolsource.here = { t = -1e9 }
end

function S.regions_from_lat_lon()
  T.eq(select(2, regions.at(47.6, -122.2)), 'NA', 'Seattle')
  T.eq(select(2, regions.at(64.8, -147.7)), 'NA', 'Fairbanks (Alaska box)')
  T.eq(select(1, regions.at(52.5, 13.4)), 'DE', 'Berlin is Germany')
  T.eq(select(2, regions.at(52.5, 13.4)), 'EU', 'Berlin is Europe')
  T.eq(select(1, regions.at(51.5, -0.1)), 'GB', 'London')
  T.eq(select(2, regions.at(35.7, 139.7)), 'JP', 'Tokyo')
  T.eq(select(2, regions.at(-33.9, 151.2)), 'OC', 'Sydney')
  T.eq(select(2, regions.at(60.2, 24.9)), 'EU', 'Helsinki')
  T.eq(select(2, regions.at(46.8, -71.2)), 'NA', 'Quebec City: NA (the US box covers southern Canada; same region)')
  T.eq(regions.at(nil, nil), nil, 'no position')
  T.eq(regions.at(0, -30), nil, 'mid Atlantic')
  T.eq(select(2, regions.fromPack('DEU')), 'EU', 'DEU pack')
  T.eq(select(2, regions.fromPack('WA')), 'NA', 'a US state pack')
  T.eq(select(2, regions.fromPack('AU-NSW')), 'OC', 'NSW')
  T.eq(select(1, regions.fromPack('CAN-QC')), 'CA', 'Quebec pack')
end

function S.region_words_in_group_names()
  T.eq(regions.regionOfText("Agent's Traffic - EU"), 'EU', 'EU')
  T.eq(regions.regionOfText('JP (Rural)'), 'JP', 'JP')
  T.eq(regions.regionOfText('USDM modern'), 'NA', 'USDM')
  T.eq(regions.regionOfText('Bus pack'), nil, '"bus" does not say US')
  T.eq(regions.regionOfText('SimpleNG Traffic - (All)'), nil, 'no region')
  T.eq(regions.countryRegion('Germany'), 'EU', 'Germany')
  T.eq(regions.countryRegion('South Korea'), 'KR', 'Korea')
  T.eq(regions.countryRegion('United States'), 'NA', 'US')
  T.eq(regions.countryRegion('Narnia'), nil, 'unknown')
end

function S.pack_cars_get_a_kind_and_a_region()
  install(FILES); reset()
  local g = poolsource.scan()
  T.eq(#g, 3, 'three groups with pool cars (the empty one left out)')
  local eu
  for _, x in ipairs(g) do if x.name == "Agent's Traffic - EU" then eu = x end end
  T.ok(eu, 'EU group found')
  T.eq(eu.region, 'EU', 'region from the group name')
  T.eq(#eu.cars, 3, 'golf + 2 passats; the truck and the parked golf left out')
  T.eq(eu.cars[1].kind, idx('sedan_hatch'), 'hatchback -> sedan_hatch')
  T.eq(eu.cars[2].kind, idx('sedan_wagon'), 'wagon -> sedan_wagon')
  T.ok(poolsource.why['X_truck/truck_traffic'], 'the truck says why it is out')
  local sng
  for _, x in ipairs(g) do if x.name:find('SimpleNG') then sng = x end end
  T.eq(sng.region, nil, 'SimpleNG names no region')
  T.eq(sng.cars[2].region, 'NA', 'a car of no named group: its model Country (United States)')
  T.eq(sng.cars[1].region, 'KR', 'Damas: South Korea')
  T.eq(sng.cars[1].kind, idx('van'), 'van')
end

function S.pick_follows_the_region_with_fallbacks()
  install(FILES); reset()
  local g = poolsource.scan()
  local car, how = poolsource.pick(g, idx('sedan_wagon'), 1, 'EU')
  T.eq(car.model, 'X_passat', 'EU wagon')
  T.eq(how, 'region', 'from its region')
  local c2 = poolsource.pick(g, idx('sedan_wagon'), 2, 'EU')
  T.ok(c2.config ~= car.config, 'the 2nd wagon is the other passat config')
  local jp = poolsource.pick(g, idx('sedan'), 1, 'JP')
  T.eq(jp.model, 'X_crown', 'JP sedan')
  -- OC has no group: falls back to EU, then any region
  local oc, how2 = poolsource.pick(g, idx('sedan_hatch'), 1, 'OC')
  T.eq(oc.model, 'X_golf', 'Oceania hatch: the EU one (fallback region)')
  T.eq(how2, 'fallback', 'fallback')
  local any, how3 = poolsource.pick(g, idx('sedan'), 1, 'EU')
  T.ok(any and how3 == 'anyRegion', 'EU has no sedan: any region')
  T.eq(poolsource.pick(g, idx('pickup'), 1, 'EU'), nil, 'no pack pickup: game configs stand in')
  -- one group chosen
  config.t.poolGroup = 'SimpleNG Traffic - (All)'
  T.eq(poolsource.pick(g, idx('sedan_wagon'), 1, nil), nil, 'SimpleNG has no wagon')
  T.eq(poolsource.pick(g, idx('sedan'), 1, nil).model, 'X_bigsedan', 'its sedan')
  config.t.poolGroup = 'uninstalled pack'
  T.ok(poolsource.pick(g, idx('sedan_wagon'), 1, nil), 'a chosen pack that is gone: every group')
  reset()
end

-- Agent's Simplified Realistic Traffic as Station68 read it (2026-12-07): three models holding many configs each, no
-- Body Style (the coach says "Saloon" with isLarge), the kind only in the Configuration text and japanType, every
-- config tagged with the game's Region (Japanese cars asiaPacific), and 2 group entries that name missing configs.
local AGENT = {
  ['/vehicleGroups/agentTraffic/jp_urban.vehGroup.json'] = { type = 'custom', name = 'JP Urban', tags = { 'agent' },
    data = { { model = 'A_jp', config = 'every_pa' }, { model = 'A_jp', config = 'every_nissan_gl' },
      { model = 'A_jp', config = 'carry_stock' }, { model = 'A_jp', config = 'cx5_base' },
      { model = 'A_jp', config = 'alto_stock' }, { model = 'A_jp', config = 'jpntaxi_km' },
      { model = 'A_jp', config = 'crown_base' }, { model = 'A_jp', config = 'crew_base' },
      { model = 'A_jp', config = 'alphard_x' } } },
  ['/vehicleGroups/agentTraffic/eu.vehGroup.json'] = { type = 'custom', name = 'EU', data = {
    { model = 'A_eu', config = 'futura_lhd' }, { model = 'A_eu', config = 'qashqai' }, { model = 'A_eu', config = 'panda' },
    { model = 'A_eu', config = 'corolla_ts' }, { model = 'A_eu', config = 'transit' }, { model = 'A_eu', config = 'ducato' },
    { model = 'A_eu', config = 'saab' } } },
  ['/vehicles/A_jp/info.json'] = { Type = 'Car', Country = 'Japan' },
  ['/vehicles/A_eu/info.json'] = { Type = 'Car', Country = 'Italy' },
}
local function agentCfg(model, cfg, conf, extra)
  AGENT['/vehicles/' .. model .. '/' .. cfg .. '.pc'] = { parts = {} }
  local info = { Type = 'PropTraffic', ['Config Type'] = 'Traffic', Configuration = conf, Description = 'XX1',
    Population = 5000, Region = (model == 'A_jp') and { asiaPacific = true } or { europe = true } }
  for k, v in pairs(extra or {}) do info[k] = v end
  AGENT['/vehicles/' .. model .. '/info_' .. cfg .. '.json'] = info
end
agentCfg('A_jp', 'every_pa', 'Suzuki Every PA', { japanType = 'kei' })
agentCfg('A_jp', 'carry_stock', 'Suzuki Carry Truck 4WD', { japanType = 'kei' })
agentCfg('A_jp', 'cx5_base', 'Mazda CX-5 20S Smart Edition', { Region = { asiaPacific = true, europe = true, northAmerica = true } })
agentCfg('A_jp', 'alto_stock', 'Suzuki Alto S', { japanType = 'kei' })
agentCfg('A_jp', 'jpntaxi_km', 'Toyota JPN Taxi Kokusai Motorcars Taxi', { japanType = 'commercial' })
agentCfg('A_jp', 'crown_base', 'Toyota Crown Hybrid G Four')
agentCfg('A_jp', 'crew_base', 'Nissan Crew CL', { japanType = 'commercial' })
agentCfg('A_jp', 'alphard_x', 'Toyota Alphard X')
agentCfg('A_eu', 'futura_lhd', 'VDL Futura FDH2-129', { ['Body Style'] = 'Saloon', isLarge = true })
agentCfg('A_eu', 'qashqai', 'Nissan Qashqai+2 dCi')
agentCfg('A_eu', 'panda', 'Fiat Panda 1.2 Easy')
agentCfg('A_eu', 'corolla_ts', 'Toyota Corolla Touring Sports Hybrid Icon')
agentCfg('A_eu', 'transit', 'Ford Transit Diesel')
agentCfg('A_eu', 'ducato', 'Fiat Ducato Elddis Autoquest 270')
agentCfg('A_eu', 'saab', 'Saab 9-3 Vector', { Region = { europe = true, northAmerica = true } })

function S.agent_pack_kinds_and_regions()
  install(AGENT); reset()
  local g = poolsource.scan()
  local by = {}
  for _, gr in ipairs(g) do for _, c in ipairs(gr.cars) do by[c.config] = c end end
  T.ok(not by.every_nissan_gl, 'a config the pack does not have is left out')
  T.ok(poolsource.why['A_jp/every_nissan_gl'], '... and says why')
  T.eq(by.every_pa and by.every_pa.kind, idx('van_mini'), 'Every: kei van')
  T.ok(not by.carry_stock, 'kei truck out')
  T.eq(by.cx5_base and by.cx5_base.kind, idx('suv_cross'), 'CX-5: crossover')
  T.eq(by.alto_stock and by.alto_stock.kind, idx('sedan_hatch'), 'Alto: small car')
  T.ok(not by.jpntaxi_km, 'taxi out (livery)')
  T.eq(by.crown_base and by.crown_base.kind, idx('sedan_full'), 'Crown: full-size')
  T.ok(not by.crew_base, 'commercial with no other word: out')
  T.eq(by.alphard_x and by.alphard_x.kind, idx('van_mini'), 'Alphard: minivan')
  T.ok(not by.futura_lhd, 'the coach (isLarge) out')
  T.eq(by.qashqai and by.qashqai.kind, idx('suv_cross'), 'Qashqai')
  T.eq(by.panda and by.panda.kind, idx('sedan_hatch'), 'Panda')
  T.eq(by.corolla_ts and by.corolla_ts.kind, idx('sedan_wagon'), 'Corolla Touring Sports: wagon')
  T.eq(by.transit and by.transit.kind, idx('van'), 'Transit: van')
  T.ok(not by.ducato, 'campervan out')
  T.eq(by.saab and by.saab.kind, idx('sedan'), 'Saab 9-3: sedan')
  -- regions: JP group + asiaPacific; the CX-5 serves Europe and North America too, the Saab North America
  T.ok(by.every_pa.regions.JP, 'Every: JP')
  T.ok(by.cx5_base.regions.EU and by.cx5_base.regions.NA, 'CX-5 tagged europe + northAmerica too')
  T.ok(by.saab.regions.NA and by.saab.regions.EU, 'Saab: EU group + northAmerica tag')
  T.ok(not by.panda.regions.NA, 'Panda: Europe only')
  local jp = poolsource.pick(g, idx('sedan_hatch'), 1, 'JP')
  T.eq(jp and jp.config, 'alto_stock', 'Japan small car: the Alto (not blocked by the missing configs)')
  local na = poolsource.pick(g, idx('suv_cross'), 1, 'NA')
  T.eq(na and na.config, 'cx5_base', 'North America crossover: the CX-5 by its Region tag')
  reset()
end

local function counts(list, n)
  local c = {}
  for k = 1, n do
    local car = poolsource.draw(list, k)
    c[car.config] = (c[car.config] or 0) + 1
  end
  return c
end

function S.each_car_family_shows_up_equally()
  local cars = {}
  for _, c in ipairs({ { 'A', 'a_1' }, { 'A', 'a_2' }, { 'A', 'a_3' }, { 'B', 'b_1' } }) do
    cars[#cars + 1] = { model = c[1], config = c[2], kind = 1, region = 'EU' }
  end
  reset()
  local l = poolsource.candidates({ { name = 'g', cars = cars } }, 1, 'EU')
  T.eq(#l, 4, 'four configs')
  local c = counts(l, 12)
  T.eq(c.b_1, 6, 'car B (one trim) as common as car A (three trims together)')
  T.eq((c.a_1 or 0) + (c.a_2 or 0) + (c.a_3 or 0), 6, 'car A: 6 of 12')
  T.eq(c.a_1, 2, 'each A trim twice')
  local first = {}
  for k = 1, 2 do first[#first + 1] = poolsource.draw(l, k).model end
  T.eq(table.concat(first, ','), 'B,A', 'a car just drawn waits its turn')
end

function S.weights_parse_format_and_set()
  T.eq(poolsource.formatWeights(poolsource.parseWeights('b=0.1;a=0;c=1;bad;=3')), 'a=0;b=0.1', 'Common dropped, sorted')
  T.eq(poolsource.setWeight('a=0', 'z/x', 0.5), 'a=0;z/x=0.5', 'add one')
  T.eq(poolsource.setWeight('a=0;z/x=0.5', 'a', 1), 'z/x=0.5', 'back to Common removes it')
  T.eq(poolsource.parseWeights('a=7').a, 1, 'clamped')
  T.eq(poolsource.family('agent_traffic_jp2', 'am5crown220_rs'), 'agent_traffic_jp2/am5crown220', 'family')
end

function S.player_picks_and_group_weights()
  local g1 = { name = 'EU', cars = { { model = 'M', config = 'golf_a', kind = 1, region = 'EU' },
    { model = 'M', config = 'polo_a', kind = 1, region = 'EU' } } }
  local g2 = { name = 'JP', cars = { { model = 'N', config = 'crown_a', kind = 1, region = 'EU' } } }
  reset()
  config.t.poolPicks = 'M/golf=0'
  local l = poolsource.candidates({ g1, g2 }, 1, 'EU')
  local keys = {}
  for _, e in ipairs(l) do keys[#keys + 1] = e.car.config end
  T.eq(table.concat(keys, ','), 'polo_a,crown_a', 'Off removes the car')
  config.t.poolPicks = 'M/golf=0.1'
  local c = counts(poolsource.candidates({ g1, g2 }, 1, 'EU'), 210)
  T.eq(c.golf_a, 10, 'Rare: 1 in 10 of Common')
  T.eq(c.polo_a, 100, 'Common')
  config.t.poolPicks = ''
  config.t.poolGroupMix = 'JP=0.5'
  c = counts(poolsource.candidates({ g1, g2 }, 1, 'EU'), 50)
  T.eq(c.crown_a, 10, 'Medium group: half as often')
  config.t.poolGroupMix = 'JP=0;EU=0'
  T.eq(#poolsource.candidates({ g1, g2 }, 1, 'EU'), 0, 'every list Off: no pack cars (game cars stand in)')
  config.t.poolGroupMix = ''
  config.t.poolGroup = 'JP'
  T.eq(#poolsource.candidates({ g1, g2 }, 1, 'EU'), 1, 'old single-group setting still works')
  reset()
end

-- the Advanced card's pack list (main.poolSourceState calls names() in a pcall, so an error there only showed as no
-- packs installed: luacheck found names() calling groupWeights before it was declared, 0.14 release prep)
function S.names_lists_groups_with_weights()
  reset()
  local saved = poolsource.groups
  poolsource.groups = { { name = 'EU', region = 'EU', cars = { {}, {} } }, { name = 'JP', region = 'JP', cars = { {} } } }
  config.t.poolGroupMix = 'JP=0.5'
  local n = poolsource.names()
  T.eq(#n, 2, 'both groups listed')
  T.eq(n[1].name .. '/' .. n[1].cars .. '/' .. n[1].w, 'EU/2/1', 'EU: two cars, default weight')
  T.eq(n[2].name .. '/' .. n[2].w, 'JP/0.5', 'JP: its weight')
  poolsource.groups = saved
  reset()
end

function S.region_must_hold_before_the_pool_changes()
  reset()
  config.t.poolRegion = 'auto'
  T.eq(poolsource.observe(-5, 52.5, 13.4), false, 'a stale first reading (France at level start): wait')
  T.eq(poolsource.observe(0, 47.6, -122.2), false, 'a different one: still wait')
  T.eq(poolsource.observe(5, 47.6, -122.2), true, 'read twice: retarget')
  T.eq(poolsource.activeRegion(), 'NA', 'NA')
  T.eq(poolsource.observe(8, 49.5, -123), false, 'still NA (Canada is NA too)')
  T.eq(poolsource.observe(10, 52.5, 13.4), false, 'Europe seen once: wait')
  T.eq(poolsource.observe(20, 47.6, -122.2), false, 'back in NA: the pending change is dropped')
  T.eq(poolsource.observe(25, 52.5, 13.4), false, 'Europe again: wait')
  T.eq(poolsource.observe(25 + config.v.poolRegionHold_s, 52.5, 13.4), true, 'held: retarget')
  T.eq(poolsource.activeRegion(), 'EU', 'EU now')
  T.eq(poolsource.observe(100, nil, nil), false, 'no position: no change')
  config.t.poolRegion = 'any'
  T.eq(poolsource.activeRegion(), nil, "'any': no filter")
  config.t.poolRegion = 'JP'
  T.eq(poolsource.activeRegion(), 'JP', 'fixed region')
  reset()
end

function S.game_configs_by_region()
  reset()
  T.ok(poolsource.gameServes({ europe = true }, 'EU'), 'europe serves EU')
  T.ok(not poolsource.gameServes({ northAmerica = true }, 'EU'), 'northAmerica does not serve EU')
  T.ok(poolsource.gameServes({ 'northAmerica', 'asiaPacific' }, 'JP'), 'a list form too')
  T.ok(poolsource.gameServes(nil, 'EU'), 'no Region: everywhere')
  T.ok(poolsource.gameServes({ northAmerica = true }, nil), 'no filter')
  local pcs = { pessima_a = 'pessima', pessima_eu = 'pessima', bastion_a = 'bastion' }
  local info = { pessima_a = { Region = { northAmerica = true } }, pessima_eu = { Region = { europe = true } },
    bastion_a = { Region = { northAmerica = true } } }
  local names = { 'bastion_a', 'pessima_a', 'pessima_eu' }
  fleet.regionOf = {}
  local cat = fleet.buildCatalogue(names, function(n) return { parts = { simple_traffic_model = pcs[n] } } end,
    function(n) return info[n] end)
  local bodies = { 'pessima', 'bastion' }
  T.eq(fleet.pickSimple(bodies, 1, cat), 'pessima_a', 'no region: as before')
  T.eq(fleet.pickSimple(bodies, 1, cat, 'EU'), 'pessima_eu', 'EU: the european pessima')
  T.eq(fleet.pickSimple(bodies, 2, cat, 'EU'), 'pessima_eu', 'EU: bastion is NA only, the EU one repeats')
  T.eq(fleet.pickSimple({ 'bastion' }, 1, cat, 'EU'), 'bastion_a', 'nothing for EU: every config')
end

function S.mix_changes_counts_but_every_kind_keeps_one()
  reset()
  local base = fleet.counts(24)
  config.v.poolMixSuvs = 3
  config.v.poolMixVans = 0
  local n = fleet.counts(24)
  local tot = 0
  for i, k in ipairs(config.POOL) do
    tot = tot + n[i]
    if not k.trailer and not (k.semi and not config.t.semis) then T.ok(n[i] >= 1, k.variant .. ' keeps one') end
  end
  T.eq(tot, 24, 'pool size kept')
  T.ok(n[idx('suv')] > base[idx('suv')], 'more SUVs')
  T.eq(n[idx('van')], 1, 'vans at 0: the one-of-each floor')
  config.v.poolMixSuvs, config.v.poolMixVans = 1, 1
end

function S.plan_uses_pack_cars_when_chosen()
  install(FILES); reset()
  local cat = { pessima = { 'pessima_a' }, roamer = { 'roamer_a' }, pickup_crew = { 'crew_a' }, van = { 'van_a' },
    lansdale = { 'lansdale_a' }, covet_body = { 'covet_a' }, etk800_wagon = { 'wagon_a' }, fullsize_body = { 'full_a' },
    pickup_single = { 'pickup_a' } }
  local p = fleet.plan(cat)
  for _, it in ipairs(p) do T.ok(not it.pack, 'game source: no pack cars') end
  config.t.poolCars = 'pack'
  config.t.poolRegion = 'EU'
  p = fleet.plan(cat)
  local pack, game = 0, 0
  for _, it in ipairs(p) do
    if it.pack then
      pack = pack + 1
      T.ok(it.model:sub(1, 2) == 'X_', 'a pack model')
    elseif it.model == config.SIMPLE_MODEL then game = game + 1 end
  end
  T.ok(pack > 0, 'pack cars in the plan')
  T.ok(game > 0, 'kinds the pack lacks keep the game configs')
  T.eq(#p, config.v.poolSize, 'pool size')
  local fb = 0
  for _, it in ipairs(p) do if it.fallback then fb = fb + 1 end end
  T.ok(fb > 0, 'kinds with no European car are marked (the card says how many)')
  -- the default: 'auto' = packs when one is installed, the game's cars when none is
  config.t.poolCars = 'auto'
  T.ok(fleet.usesPacks(), "auto with a pack installed: uses it")
  install({}); poolsource.reset()
  T.ok(not fleet.usesPacks(), 'auto with none: the game cars')
  for _, it in ipairs(fleet.plan(cat)) do T.ok(not it.pack, 'no pack cars') end
  reset()
end


return S
