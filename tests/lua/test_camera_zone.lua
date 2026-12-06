-- Issue #67 (player: "the soft-body zone is centred on the car, not the camera"). With an orbit, cinematic or free
-- camera far from the player's car, the cars right next to the CAMERA were models (and looked it), because the slots
-- were ranked by reach time to the player's car alone. tiers.cameraKey gives the camera its own claim: a camera more
-- than camApart_m from the player ranks the cars near it too, the nearer of the two wins.
local config = require('hwTraffic/config')
local tiers = require('hwTraffic/tiers')

local S = {}

local function car(id, s, lane, v)
  local w = config.v.laneWidth_m
  return { id = id, s = s, lane = lane, lat = -(lane - 1) * w, v = v, len = 4.7, width = 1.9, tier = 'micro', cwId = 'A' }
end

-- the carriageway runs north along x = 0: world y = s
local function setup()
  local pc = { id = 0, s = 1002.3, lane = 1, lat = 0, v = 30, len = 4.6, width = 1.9, tier = 'player', pinned = true }
  local p = { car = pc, cw = 'A', x = 0, y = 1000, dx = 0, dy = 1, onCorridor = true, lat = 0, vs = 30, vl = 0,
    omega = 0, omegaT = 0, headSign = 1 }
  local far = car(1, 1400, 1, 30)            -- 400 m ahead at the player's speed: never reaches him
  return p, pc, far, function(c) return 0, c.s - c.len / 2, 0, 0, 1 end
end

local function has(list, c) for _, x in ipairs(list or {}) do if x == c then return true end end return false end

function S.chase_camera_changes_nothing()
  local p, pc, far, pos = setup()
  local cam = { x = 0, y = 994, z = 2.5, fx = 0, fy = 1, fz = 0, cosHalfFov = 0.5 }      -- 6 m behind the car
  T.eq(tiers.cameraKey(far, { cam = cam, posOf = pos, player = p }, 'A'), nil, 'camera with the player: no camera key')
  local Tt = tiers.new()
  tiers.update(Tt, { now = 1, cam = cam, posOf = pos, player = p, lists = { A = { cars = { pc, far } } }, freeSlots = 4 })
  T.ok(not has(Tt.promote, far), 'a car 400 m ahead stays a model')
end

function S.far_camera_claims_the_cars_next_to_it()
  local p, pc, far, pos = setup()
  far.s = 1300                               -- 300 m ahead: inside the ground BeamNG.Earth builds round him
  -- a cinematic camera standing beside the road next to the far car
  local cam = { x = 8, y = 1290, z = 3, fx = -1, fy = 0, fz = 0, cosHalfFov = 0.5 }
  local k = tiers.cameraKey(far, { cam = cam, posOf = pos, player = p }, 'A')
  T.ok(k and k < 1, 'a car 8 m from the camera ranks like a 1 s reach: ' .. tostring(k))
  local Tt = tiers.new()
  local now = 1
  local promoted = false
  for _ = 1, 30 do
    now = now + 0.1
    tiers.update(Tt, { now = now, cam = cam, posOf = pos, player = p, lists = { A = { cars = { pc, far } } },
      freeSlots = 4 })
    if has(Tt.promote, far) then promoted = true end
  end
  T.ok(has(Tt.candidates, far), 'the car next to the camera wants a slot')
  T.ok(promoted, 'and is made a soft body')
  -- the camera key never beats a car about to reach the player in the ranking order
  T.ok(tiers.rankTime({ reachT = 0.2, pref = 1, camKey = 0.5 }) == 0.2, 'nearer of the two wins (player)')
  T.ok(tiers.rankTime({ reachT = 9, pref = 1, camKey = 0.5 }) == 0.5, 'nearer of the two wins (camera)')
end

-- owner 2026-12-06: with the camera far from his car, the cars by the camera faded out (soft bodies with no Earth
-- ground under them). Past camPhysMax_m from the player the camera claims no slots: those cars stay models.
function S.camera_past_the_built_ground_claims_nothing()
  local p, pc, far, pos = setup()
  far.s = 1500                               -- 500 m ahead: past the ground Earth builds round him
  local cam = { x = 8, y = far.s - 10, z = 3, fx = -1, fy = 0, fz = 0, cosHalfFov = 0.5 }
  T.eq(tiers.cameraKey(far, { cam = cam, posOf = pos, player = p }, 'A'), nil, 'no camera key past the built ground')
  local Tt = tiers.new()
  local now = 1
  for _ = 1, 30 do
    now = now + 0.1
    tiers.update(Tt, { now = now, cam = cam, posOf = pos, player = p, lists = { A = { cars = { pc, far } } }, freeSlots = 4 })
    T.ok(not has(Tt.promote, far), 'the car by the far camera stays a model')
  end
end

return S
