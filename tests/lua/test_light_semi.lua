-- The light one-vehicle semi (semi prototype 2026-12-07, PR 135): pool planning and the earlier swap for semis.
local config = require('hwTraffic/config')
local fleet = require('hwTraffic/fleet')
local tiers = require('hwTraffic/tiers')
local E = require('engine_stub')

local S = {}

local function truckIndex()
  for i, k in ipairs(config.POOL) do if k.variant == 'truck' then return i, k end end
end

function S.pool_semi_is_the_light_one_vehicle_config()
  local _, k = truckIndex()
  T.ok(k ~= nil, 'the pool has a truck kind')
  T.eq(k.config, 'hwt_articulated', 'the light one-vehicle semi config')
  T.ok(k.semi and not k.trailer, 'one vehicle, no trailer to couple')
end

function S.semis_off_plans_none_semis_on_plans_two()
  local saved = config.t.semis
  local i = truckIndex()
  config.t.semis = false
  T.eq(fleet.counts(24)[i], 0, 'no semi in the pool while semis are off')
  config.t.semis = true
  T.ok(fleet.counts(24)[i] >= 2, 'at least two semis at the default pool size (one was yanked between model semis)')
  local found
  for _, it in ipairs(fleet.plan()) do if it.semi then found = it end end
  config.t.semis = saved
  T.ok(found and found.config == 'hwt_articulated', 'the spawn plan carries the semi config')
end

function S.semi_is_reached_sooner_than_a_car()
  local pm = { s = 0, len = 4.5, width = 1.9, lane = 0, vs = 30, sign = 1 }
  local car = { s = 120, len = 16.5, lane = 0, v = 20 }
  local semi = { s = 120, len = 16.5, lane = 0, v = 20, truck = true }
  local rc = tiers.reach(car, pm)
  local rs = tiers.reach(semi, pm)
  T.ok(math.abs((rc - rs) - config.v.semiLead_s) < 1e-6, string.format('semi lead %.2f s (car %.2f, semi %.2f)', rc - rs, rc, rs))
  local close = { s = 6, len = 16.5, lane = 0, v = 20, truck = true }
  T.ok(tiers.reach(close, pm) >= 0, 'never below zero')
end

-- fleet.semiConfig: the dry van unit when semiassets made its meshes and the game knows the config, else the plain one
local function withDv(fn)
  local m = E.models.us_semi
  m.configs.hwt_articulated_dv = { style = 'Semi Truck', half = { 1.3, 10.6, 2.0 } }
  local savedA, savedIO = fleet.semiAssets, fleet.assetsIO
  local ok, err = pcall(fn)
  m.configs.hwt_articulated_dv = nil
  fleet.semiAssets, fleet.assetsIO = savedA, savedIO
  if not ok then error(err, 0) end
end

function S.semi_config_prefers_the_dry_van_when_its_meshes_are_there()
  local _, k = truckIndex()
  T.eq(k.configDv, 'hwt_articulated_dv', 'the pool kind names the dry van config')
  withDv(function()
    fleet.semiAssets = { ok = true, copied = false }
    T.eq(fleet.semiConfig('us_semi', k), 'hwt_articulated_dv', 'meshes there + config known: the dry van one')
    fleet.semiAssets = { ok = false, err = 'no /vehicles/dryvan/dryvan.dae in this game' }
    T.eq(fleet.semiConfig('us_semi', k), 'hwt_articulated', 'no meshes: the plain one')
  end)
  fleet.semiAssets = { ok = true }
  T.eq(fleet.semiConfig('us_semi', k), 'hwt_articulated', 'meshes there but the game has no dv config: the plain one')
  T.eq(fleet.semiConfig('us_semi', { config = 'nope' }), nil, 'no known config: none (the kind is skipped)')
  fleet.semiAssets = nil
end

function S.ensure_semi_assets_runs_once_and_falls_back_on_failure()
  withDv(function()
    local n = 0
    fleet.semiAssets = nil
    -- a game without the stock dryvan: install says no, once; the plain semi is spawned
    fleet.assetsIO = { exists = function() n = n + 1; return false end }
    T.eq(fleet.ensureSemiAssets(), false, 'no source: not made')
    T.eq(fleet.ensureSemiAssets(), false, 'cached')
    T.eq(n, 1, 'install tried once a session')
    local _, k = truckIndex()
    T.eq(fleet.semiConfig('us_semi', k), 'hwt_articulated', 'falls back to the plain semi')
    -- an io that throws: caught, not made
    fleet.semiAssets = nil
    fleet.assetsIO = { exists = function() error('boom') end }
    T.eq(fleet.ensureSemiAssets(), false, 'an error in install is caught')
    T.ok(tostring(fleet.semiAssets.err):find('boom', 1, true) ~= nil, 'and recorded')
  end)
end

return S
