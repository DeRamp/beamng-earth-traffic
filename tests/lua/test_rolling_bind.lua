-- Rolling-bind powertrain/wheelspin sync, pool scrub, camera sight shield, and corridor runway guard tests.
local S = {}

local function loadVEWithEnv(env)
  local src = T.readFile('mod/lua/vehicle/extensions/hwTrafficVE.lua')
  local keys = { 'obj', 'electrics', 'powertrain', 'controller', 'wheels', 'input', 'ai', 'drivetrain' }
  local saved = {}
  for _, k in ipairs(keys) do saved[k] = rawget(_G, k) end
  local function restore()
    for _, k in ipairs(keys) do rawset(_G, k, saved[k]) end
  end
  for _, k in ipairs(keys) do rawset(_G, k, env[k]) end
  local ok, modOrErr = pcall(function()
    local fn = assert(loadstring(src))
    return fn()
  end)
  return ok, modOrErr, restore
end

local function makeVec(x, y, z)
  local v = { x = x or 0, y = y or 0, z = z or 0 }
  function v:length() return math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z) end
  function v:dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
  return v
end

local function makeDctEnv()
  local calls = { gear1 = nil, gear2 = nil, freeze = nil, state = nil, events = {}, aiMode = nil }
  local gearRatios = { [-1] = -3.4, [0] = 0, [1] = 3.6, [2] = 2.2, [3] = 1.5, [4] = 1.1, [5] = 0.9, [6] = 0.75 }
  local gbox = {
    type = 'dctGearbox',
    gearRatios = gearRatios,
    diffRatio = 3.5,
    gearIndex1 = 1,
    gearIndex2 = 2,
    clutchRatio1 = 0,
    clutchRatio2 = 0,
    outputAV1 = 0,
    children = { { cumulativeGearRatio = 3.5 } },
    setGearIndex1 = function(_, idx) calls.gear1 = idx; return true end,
    setGearIndex2 = function(_, idx) calls.gear2 = idx; return true end,
  }
  local eng = {
    type = 'combustionEngine',
    idleRPM = 800,
    maxRPM = 6500,
    outputAV1 = 0,
    children = { gbox },
  }
  local w0 = { radius = 0.34, angularVelocity = 0 }
  local w1 = { radius = 0.34, angularVelocity = 0 }
  local env = {
    obj = {
      getId = function() return 101 end,
      queueGameEngineLua = function() end,
      getVelocity = function() return makeVec(28, 0, 0) end,
      getDirectionVector = function() return makeVec(1, 0, 0) end,
      getDirectionVectorUp = function() return makeVec(0, 0, 1) end,
      setVelocity = function() end,
      setAngularVelocity = function() end,
    },
    electrics = { values = { gearIndex = 0, throttle = 0.5, brake = 0.4, parkingbrake = 1, steering = 0.3 } },
    powertrain = {
      getDevicesByType = function(kind)
        if kind == gbox.type then return { gbox } end
        if kind == eng.type then return { eng } end
        return {}
      end,
    },
    controller = {
      mainController = {
        setFreeze = function(v) calls.freeze = v end,
        setState = function(st) calls.state = st end,
      },
      getControllerSafe = function() return nil end,
    },
    wheels = { wheels = { [0] = w0, [1] = w1 } },
    input = {
      event = function(k, v) calls.events[k] = v end,
    },
    ai = {
      setState = function(st) calls.aiMode = st and st.mode end,
    },
    drivetrain = {},
  }
  return env, calls, eng, gbox, w0, w1
end

function S.ve_pick_gear_and_syncs_dct_automatic_and_ev()
  local env, calls, eng, gbox, w0, w1 = makeDctEnv()
  local ok, VE, restore = loadVEWithEnv(env)
  local ran, err = pcall(function()
    assert(ok, VE)
    local hi = VE.pickGear(gbox.gearRatios, 3.5, 0.34, 30, 120, 500)
    local lo = VE.pickGear(gbox.gearRatios, 3.5, 0.34, 4, 120, 500)
    T.ok(hi >= 4, 'highway speed picks high gear: ' .. tostring(hi))
    T.ok(lo >= 1 and lo < hi, 'low speed picks lower gear: ' .. tostring(lo))

    VE.prime(28, 'match', false, true, false)
    T.ok(calls.gear1 and calls.gear1 >= 4, 'dct shaft 1 synced to high forward gear')
    T.ok(calls.gear2 ~= nil, 'dct preselect shaft 2 set')
    T.eq(calls.freeze, 0, 'powertrain unfrozen')
    T.eq(calls.state and calls.state.grb_mde, 'D', 'shift logic in Drive')
    T.ok(eng.outputAV1 > 80, 'engine outputAV1 spun up: ' .. tostring(eng.outputAV1))
    local expectedWheelAV = 28 / 0.34
    T.ok(math.abs(w0.angularVelocity - expectedWheelAV) < 5, 'wheel angular velocity matched: ' .. tostring(w0.angularVelocity))
    T.ok(math.abs(w1.angularVelocity - expectedWheelAV) < 5, 'second wheel matched')

    -- automatic gearbox
    gbox.type = 'automaticGearbox'
    calls.state = nil
    w0.angularVelocity = 0
    VE.prime(22, 'match', false, true, false)
    T.eq(calls.state and calls.state.grb_mde, 'D', 'automatic gearbox put in Drive')
    T.ok(w0.angularVelocity > 50, 'automatic wheelspin synced')

    -- electric motor only (no gearbox)
    local motor = { type = 'electricMotor', motorDirection = 0, outputAV1 = 0, maxRPM = 12000,
      children = { { cumulativeGearRatio = 8.0 } } }
    env.powertrain.getDevicesByType = function(kind)
      if kind == 'electricMotor' then return { motor } end
      return {}
    end
    w0.angularVelocity = 0
    VE.prime(25, 'match', false, true, false)
    T.eq(motor.motorDirection, 1, 'electric motor forced to Drive')
    T.ok(w0.angularVelocity > 60, 'ev wheelspin synced')

    VE.scrubControls()
    T.eq(calls.events.throttle, 0, 'throttle scrubbed')
    T.eq(calls.events.brake, 0, 'brake scrubbed')
    T.eq(calls.events.parkingbrake, 0, 'parking brake scrubbed')
  end)
  restore()
  assert(ran, err)
end

function S.real_scrub_pool_vehicle_resets_role_and_refreshes()
  local real = require('hwTraffic/real')
  local E = require('engine_stub')
  local savedTraffic = rawget(_G, 'gameplay_traffic')
  local refreshed = 0
  local tdRefreshed = 0
  local fakeRole = { state = 'follow', targetId = 77 }
  local fakeTd = {
    role = fakeRole,
    onRefresh = function() tdRefreshed = tdRefreshed + 1 end,
  }
  local veh = E.newVehicle(vec3(0, 0, 0), vec3(1, 0, 0), 0)
  veh.onRefresh = function() refreshed = refreshed + 1 end
  _G.gameplay_traffic = {
    getTrafficData = function() return { [veh.id] = fakeTd } end,
  }
  local ok, err = pcall(function()
    local e = { vid = veh.id, state = 'parked', car = nil }
    real.scrubPoolVehicle(e, veh)
    T.eq(refreshed, 1, 'veh:onRefresh called')
    T.eq(tdRefreshed, 1, 'traffic data onRefresh called')
    T.eq(fakeRole.state, 'none', 'stale follow/chase role reset')
    local sawScrub = false
    for _, c in ipairs(veh.cmds) do
      if c:find('scrubControls', 1, true) then sawScrub = true end
    end
    T.ok(sawScrub, 'hwTrafficVE.scrubControls queued on pool vehicle')
  end)
  _G.gameplay_traffic = savedTraffic
  assert(ok, err)
end

function S.tiers_sight_shield_guards_fov_bubble_and_grace()
  local config = require('hwTraffic/config')
  local corridor = require('hwTraffic/corridor')
  local model = require('hwTraffic/model')
  local micro = require('hwTraffic/micro')
  local cars = require('hwTraffic/cars')
  local tiers = require('hwTraffic/tiers')

  local savedSlots = config.v.realSlots
  config.v.realSlots = 4
  local ok, err = pcall(function()
    cars.resetIds()
    local cw = T.straightCorridor(6000, 3, {}, { demand = { aadt = 1000 } })
    local cor = corridor.new('sight', 'sight')
    corridor.add(cor, cw)
    local W = model.new(cor, { hour = 3, seed = 2 })
    local ms = W.mic[cw.id]
    ms.cars = {}
    local player = cars.newPinned('player')
    micro.addPinned(ms, player)
    micro.pin(ms, player, 2000, micro.laneLat(ms.cw, 1, 2000), 25, 0)

    local Tt = tiers.new()
    local cFov = cars.newPinned('real')
    local lat1 = micro.laneLat(ms.cw, 1, 2180)
    cFov.s, cFov.sPrev, cFov.v, cFov.lane, cFov.lat, cFov.latPrev = 2180, 2180, 25, 1, lat1, lat1
    cFov.len, cFov.width, cFov.cwId, cFov.wx, cFov.wy = 4.6, 1.9, cw.id, 2180 - 2.3, lat1
    micro.addPinned(ms, cFov)
    tiers.onPromoted(Tt, cFov, 90)

    local cBubble = cars.newPinned('real')
    local lat2 = micro.laneLat(ms.cw, 2, 1940)
    cBubble.s, cBubble.sPrev, cBubble.v, cBubble.lane, cBubble.lat, cBubble.latPrev = 1940, 1940, 25, 2, lat2, lat2
    cBubble.len, cBubble.width, cBubble.cwId, cBubble.wx, cBubble.wy = 4.6, 1.9, cw.id, 1940 - 2.3, lat2
    micro.addPinned(ms, cBubble)
    tiers.onPromoted(Tt, cBubble, 90)

    -- far behind (> 85m) and outside cone, should demote only after grace + farHold
    local cBehind = cars.newPinned('real')
    local lat0 = micro.laneLat(ms.cw, 0, 1750)
    cBehind.s, cBehind.sPrev, cBehind.v, cBehind.lane, cBehind.lat, cBehind.latPrev = 1750, 1750, 25, 0, lat0, lat0
    cBehind.len, cBehind.width, cBehind.cwId, cBehind.wx, cBehind.wy = 4.6, 1.9, cw.id, 1750 - 2.3, lat0
    micro.addPinned(ms, cBehind)
    tiers.onPromoted(Tt, cBehind, 90)

    local cam = { x = 2000, y = lat1, z = 2, fx = 1, fy = 0, fz = 0, cosHalfFov = 0.5 }
    T.ok(tiers.sightShielded(cFov, cam, 2180, lat1, 0, 100, 450, 85, 2.5), 'ahead in FOV is shielded')
    T.ok(tiers.sightShielded(cBubble, cam, 1940, lat2, 0, 100, 450, 85, 2.5), 'within 85m bubble is shielded')
    T.ok(not tiers.sightShielded(cBehind, cam, 1750, lat0, 0, 100, 450, 85, 2.5), '250m behind with no sightAt is unshielded')

    -- glance grace keeps cFov shielded for 2.5s after camera looks away
    local camAway = { x = 2000, y = lat1, z = 2, fx = -1, fy = 0, fz = 0, cosHalfFov = 0.5 }
    T.ok(tiers.sightShielded(cFov, camAway, 2180, lat1, 0, 101.0, 450, 85, 2.5), '1.0s after glance away still shielded')
    T.ok(not tiers.sightShielded(cFov, camAway, 2180, lat1, 0, 103.0, 450, 85, 2.5), '3.0s after glance away grace expired')
  end)
  config.v.realSlots = savedSlots
  assert(ok, err)
end

function S.navgap_connected_runway_rejects_short_dead_end_stub()
  local navgap = require('hwTraffic/navgap')
  local savedVec = rawget(_G, 'vec3')
  if not savedVec then vec3 = function(x, y, z) return { x = x, y = y, z = z } end end
  local ok, err = pcall(function()
    local eStub = { inNode = 'a', outNode = 'b' }
    local stubNodes = {
      a = { pos = vec3(0, 0, 0), links = { b = eStub } },
      b = { pos = vec3(60, 0, 0), links = {} },
    }
    local okStub, lenStub = navgap.hasConnectedRunway(stubNodes, eStub, 10, 0, 1, 200)
    T.ok(not okStub, '60m dead-end stub rejected (len=' .. tostring(lenStub) .. ')')

    local eH1 = { inNode = 'n1', outNode = 'n2' }
    local eH2 = { inNode = 'n2', outNode = 'n3' }
    local hwyNodes = {
      n1 = { pos = vec3(0, 0, 0), links = { n2 = eH1 } },
      n2 = { pos = vec3(150, 0, 0), links = { n3 = eH2 } },
      n3 = { pos = vec3(320, 0, 0), links = {} },
    }
    local okHwy = navgap.hasConnectedRunway(hwyNodes, eH1, 10, 0, 1, 200)
    T.ok(okHwy, '320m connected highway accepted')
  end)
  if not savedVec then vec3 = nil end
  assert(ok, err)
end

return S