-- Issue #64 (player, 0.10: "soft bodies drop about 1 m at spawn"): a swap copied the model car's drawn height, which is
-- rate-limited (ground.limit) and can sit up to a metre above the road after a correction or on a downgrade; the
-- stand-in was set down there and fell. Now at most real.SWAP_LIFT_MAX_M above the road.
local S = {}

function S.stand_in_lands_on_the_road_not_the_models_float()
  local E = require('engine_stub')
  local config = require('hwTraffic/config')
  local real = require('hwTraffic/real')
  local model = require('hwTraffic/model')
  local corridor = require('hwTraffic/corridor')
  local micro = require('hwTraffic/micro')
  local fleet = require('hwTraffic/fleet')
  local world = require('hwTraffic/world')
  local cw = T.straightCorridor(8000, 3, {})
  local cor = corridor.new('sh', 'sh')
  corridor.add(cor, cw)
  local W = model.new(cor, { hour = 3, seed = 1 })
  local ms = W.mic[cw.id]
  E.player = E.newVehicle(vec3(500, 0, 0.5), vec3(1, 0, 0), 0)
  config.v.poolSpawnGap_s = 0
  config.v.poolSize = 6
  if #real.pool == 0 then for _ = 1, 40 do E.frame = E.frame + 1; fleet.update(E.frame) end end
  local poseOf = function(c) return micro.pose(ms, c, 1) end
  local function bindAt(s, zSmooth)
    local c = { id = 700 + s, s = s, sPrev = s, lat = 0, latPrev = 0, len = 4.6, lane = 1, v = 27, v0f = 1,
      zSmooth = zSmooth, zSmoothT = world.now() }
    micro.addPinned(ms, c); c.pinned = nil
    real.bind(c, cw, poseOf)
    -- a parked pool car wakes first (a physics reset, 2 frames), then is set down
    for _ = 1, 4 do
      E.frame = E.frame + 1
      for _, v in pairs(E.vehicles) do if v.resetAt and E.frame >= v.resetAt then v.resetAt = nil; real.onVehicleResetted(v.id) end end
    end
    T.ok(c.vid ~= nil, 'bound at ' .. s)
    local e = real.byVid[c.vid]
    return E.vehicles[c.vid].pos.z - real.clearOf(e, E.vehicles[c.vid])
  end
  -- the road is at z 0 in the stub
  local z = bindAt(3000, 1.0)
  T.ok(z <= real.SWAP_LIFT_MAX_M + 1e-6, string.format('model floating 1 m up: set down %.2f m above the road', z))
  z = bindAt(3400, 0.08)
  T.near(z, 0.08, 1e-6, 'a model a few cm up (its own smoothing on a crest): its height is kept, no jump')
end

return S
