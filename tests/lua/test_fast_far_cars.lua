-- #109 (owner 2026-12-06, 200 mph on I-40: "I see far distance cars, but they go away before I get near them").
-- A macro cell entering the micro window at its far edge spawned round(n) cars; on a quiet road (under half a car per
-- 200 m cell) that is none, while LOD 2 draws the cell's cars with a per-cell offset. At 90 m/s the player only meets
-- cells that entered ahead of him, so the 700 m of road ahead were empty and the far cars vanished as he closed.
local S = {}
function S.far_cars_are_still_there_at_200_mph()
  local config = require('hwTraffic/config')
  local corridor = require('hwTraffic/corridor')
  local model = require('hwTraffic/model')
  local world = require('hwTraffic/world')
  local impostors = require('hwTraffic/impostors')
  config.v.cell_m = 200
  config.t.viewCull = false
  local cw = T.straightCorridor(40000, 2, {}, { demand = { aadt = 12000 } })
  local cor = corridor.new('ff', 'ff'); corridor.add(cor, cw)
  local W = model.new(cor, { hour = 14, seed = 3 })
  model.warmStart(W, 0.5)
  local pts
  local box, sph = world.drawBox, world.drawSphere
  local function rec(x, y) pts[#pts + 1] = { x, y } end
  world.drawBox, world.drawSphere = rec, rec
  local ps, vP, dt = 2000, 90, 1 / 30
  local bands, frames = {}, 0
  local t = 0
  for f = 1, 30 * 120 do
    t = t + dt
    ps = ps + vP * dt
    model.update(W, dt, { centre = { [cw.id] = ps }, playerS = { [cw.id] = ps } })
    pts = {}
    local cam = { x = ps - 8, y = 0, z = 3, fx = 1, fy = 0, fz = 0, cosHalfFov = 0.6 }
    impostors.update(W, cam, nil, false, {}, t)
    if f > 300 then
      frames = frames + 1
      for _, p in ipairs(pts) do
        local d = p[1] - ps
        if d > 0 and d < 3000 then local b = math.floor(d / 100); bands[b] = (bands[b] or 0) + 1 end
      end
    end
  end
  world.drawBox, world.drawSphere = box, sph
  local out = {}
  for b = 0, 29 do out[#out + 1] = string.format('%d:%.1f', b * 100, (bands[b] or 0) / frames) end
  print('      window ahead ' .. config.v.window_m .. ' m; draws per frame per 100 m band ahead: ' .. table.concat(out, ' '))
  local near, far = 0, 0
  for b = 1, 6 do near = near + (bands[b] or 0) end          -- 100-700 m: the window ahead of him
  for b = 10, 29 do far = far + (bands[b] or 0) end          -- 1-3 km: LOD 2 from the macro cells
  near, far = near / 6 / frames, far / 20 / frames
  T.ok(far > 0.3, string.format('control: LOD 2 shows cars 1-3 km ahead (%.2f per 100 m)', far))
  T.ok(near > 0.5 * far, string.format('the road he is about to reach keeps them: %.2f per 100 m vs %.2f far', near, far))
end
return S
