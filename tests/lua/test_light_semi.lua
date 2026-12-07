-- The light one-vehicle semi (semi prototype 2026-12-07, PR 135): pool planning and the earlier swap for semis.
local config = require('hwTraffic/config')
local fleet = require('hwTraffic/fleet')
local tiers = require('hwTraffic/tiers')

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

return S
