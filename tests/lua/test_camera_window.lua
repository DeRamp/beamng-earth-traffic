-- #67 follow-up (owner: "when you get far enough away from the player, its like the far off LOD models are still player
-- locked, and the nearby ones are the only ones that work with the camera"). The micro window (the model cars, LOD 0
-- and LOD 1) stayed round the player, so a camera 1 km off saw only LOD 2 boxes. A camera beyond CAM_FAR_M now takes
-- the window with it, and gives it back under CAM_BACK_M.
local S = {}

function S.far_camera_takes_the_model_window()
  local E = require('engine_stub')
  local config = require('hwTraffic/config')
  config.t.autoLoad = false
  config.t.worldTraffic = false
  local main = require('hwTraffic/main')
  main.onExtensionLoaded()
  E.player = E.newVehicle(vec3(1.8, 0, 0.5), vec3(0, 1, 0), 0)
  local camAt                                    -- nil: the stub's chase camera behind the player
  local getPos = core_camera.getPosition
  core_camera.getPosition = function() if camAt then return vec3(camAt.x, camAt.y, camAt.z) end return getPos() end
  local function frames(n)
    for _ = 1, n do
      E.frame = E.frame + 1
      main.onUpdate(E.dt, E.dt, E.dt)
    end
  end
  frames(30)
  T.ok(main.buildHere(8000, 3000), 'corridor built')
  frames(240)
  local S2 = main.S
  local ms = S2.W.mic.A
  T.ok(ms and #ms.cars > 3, 'model cars round the player')
  local function span()
    local lo, hi = math.huge, -math.huge
    for _, c in ipairs(ms.cars) do if not c.pinned then lo, hi = math.min(lo, c.s), math.max(hi, c.s) end end
    return lo, hi
  end
  local ps = S2.player.s
  local lo, hi = span()
  T.ok(lo > ps - 1000 and hi < ps + 1000, string.format('window round the player (s %.0f): cars s %.0f-%.0f', ps, lo, hi))
  -- a free camera 2 km up the road
  -- (#67 ring: the game's road graph exists only round the player, so the road checks stay with him; measured round
  -- the camera they found no road there and hid every car within 150 m of it)
  local lanefix = require('hwTraffic/lanefix')
  local luOld, farthest = lanefix.update, 0
  lanefix.update = function(cw, sC, ...)
    if cw.id == 'A' then farthest = math.max(farthest, math.abs(sC - S2.player.s)) end
    return luOld(cw, sC, ...)
  end
  camAt = { x = 0, y = 2500, z = 20 }
  frames(300)
  lanefix.update = luOld
  T.ok(farthest < 100, string.format('road checks stay round the player: farthest %.0f m from him', farthest))
  T.ok(S2.camAnchor, 'camera holds the window')
  local near = 0
  for _, c in ipairs(ms.cars) do if not c.pinned and math.abs(c.s - (ps + 2500)) < 500 then near = near + 1 end end
  T.ok(near > 3, 'model cars round the camera: ' .. near)
  T.ok(math.abs(S2.player.s - ps) < 50, 'the player is where he was')
  -- camera back: the window comes back
  camAt = nil
  frames(300)
  T.ok(not S2.camAnchor, 'window back with the player')
  core_camera.getPosition = getPos
end

return S
