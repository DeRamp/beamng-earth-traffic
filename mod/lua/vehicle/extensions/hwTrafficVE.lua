-- hwTrafficVE: the vehicle-Lua half of hwTraffic. Loaded on every vehicle the mod takes over:
--   veh:queueLuaCommand('extensions.load("hwTrafficVE")')
-- prime(speed, gear, flip, spin, brake): make a just-teleported car drivable at speed in the same step, to stop
-- spin-outs: release the parking brake, pick a gear, spin each wheel up to rolling speed with a one-step tangential
-- force on its tread nodes (balanced so the body gets no second push). Idea from BeamNG.Earth spawnMotion.lua (MIT).
-- Several calls are UNVERIFIED and pcall'd; the result goes back to GE (hwTraffic_main.onPrime) for the swap log:
--   input.event('parkingbrake', 0, FILTER_DIRECT), controller.mainController.shiftToGearIndex(n)
-- The wheel-spin sign is the open question from the swap study: probe P1 compares flip = false / true via slip().
local M = {}

local primeLog = {}

local function finite(n)
  return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge
end

local function nodeIds(wid, w)
  local out, seen = {}, {}
  local function add(t)
    if type(t) ~= 'table' then return end
    for _, x in pairs(t) do
      local id = tonumber(type(x) == 'table' and (x.cid or x.id) or x)
      if id and not seen[id] then seen[id] = true; out[#out + 1] = id end
    end
  end
  add(w.treadNodes); add(w.nodes)
  local dw = v and v.data and v.data.wheels and v.data.wheels[wid]
  if dw then add(dw.treadNodes); add(dw.nodes) end
  return out
end

local function syncWheelAngularVelocity(speed)
  if not (wheels and type(wheels.wheels) == 'table') then return 0 end
  local synced = 0
  for _, w in pairs(wheels.wheels) do
    if type(w) == 'table' then
      local r = tonumber(w.radius)
      if finite(r) and r > 0.08 and w.angularVelocity ~= nil then
        local wdir = tonumber(w.wheelDir)
        if not finite(wdir) or wdir == 0 then wdir = 1 end
        local ok = pcall(function() w.angularVelocity = (speed / r) * wdir end)
        if ok then synced = synced + 1 end
      end
    end
  end
  return synced
end

local function spinWheels(speed, flip)
  local dt = 1 / ((tonumber(physicsFPS) or 2000))
  local dir, upv = obj:getDirectionVector(), obj:getDirectionVectorUp()
  local bv = obj:getVelocity()
  local done = 0
  for wid, w in pairs(wheels.wheels or {}) do
    local r, n1, n2 = tonumber(w.radius), tonumber(w.node1), tonumber(w.node2)
    if r and r > 0.08 and n1 and n2 then
      local p1, p2 = vec3(obj:getNodePosition(n1)), vec3(obj:getNodePosition(n2))
      local axis = (p2 - p1):normalized()
      local c = (p1 + p2) * 0.5
      local rows, bottom, bottomScore = {}, nil, math.huge
      for _, id in ipairs(nodeIds(wid, w)) do
        if id ~= n1 and id ~= n2 then
          local rel = vec3(obj:getNodePosition(id)) - c
          rel = rel - axis * rel:dot(axis)
          local rl = rel:length()
          if rl > r * 0.35 and rl < r * 1.6 then
            rows[#rows + 1] = { id = id, rel = rel, rl = rl }
            local sc = rel:dot(upv)
            if sc < bottomScore then bottom, bottomScore = rel, sc end
          end
        end
      end
      if #rows >= 6 and bottom then
        -- rolling without slip: the contact patch moves backwards relative to the body
        local sign = axis:cross(bottom):dot(dir) >= 0 and -1 or 1
        if flip then sign = -sign end
        local forces, mean = {}, vec3(0, 0, 0)
        for _, nd in ipairs(rows) do
          local t = axis:cross(nd.rel):normalized() * sign
          local nv = vec3(obj:getNodeVelocityVectorXYZ(nd.id))
          local cur = (nv - bv):dot(t)
          local want = speed * nd.rl / r
          local f = t * (obj:getNodeMass(nd.id) * (want - cur) / dt)
          forces[#forces + 1] = { id = nd.id, f = f }
          mean = mean + f
        end
        mean = mean / #forces
        for _, x in ipairs(forces) do
          local f = x.f - mean
          obj:applyForceVector(x.id, float3(f.x, f.y, f.z))
        end
        done = done + 1
      end
    end
  end
  syncWheelAngularVelocity(speed)
  return done
end

-- Highest forward gear whose engine angular velocity sits in [minAV, maxAV], or the gear
-- closest to that band when every gear is outside it. Index 0 and non-positive ratios are
-- neutral / reverse and are ignored.
function M.pickGear(gearRatios, diffRatio, wheelRadius, speedMps, minAV, maxAV)
  if type(gearRatios) ~= 'table' then return nil, nil end
  speedMps = tonumber(speedMps)
  if not finite(speedMps) or speedMps <= 0 then return nil, nil end
  diffRatio = tonumber(diffRatio)
  if not finite(diffRatio) or diffRatio <= 0 then diffRatio = 1 end
  minAV = tonumber(minAV) or 140
  maxAV = tonumber(maxAV) or 440
  if not (finite(minAV) and finite(maxAV)) then return nil, nil end
  if maxAV < minAV then minAV, maxAV = maxAV, minAV end
  local radius = math.max(tonumber(wheelRadius) or 0.2, 0.2)
  local wheelAV = speedMps / radius
  local bestIdx, bestAV, bestDist, maxI = nil, nil, math.huge, 0
  for k, ratioVal in pairs(gearRatios) do
    if type(k) == 'number' and k >= 1 and k > maxI and tonumber(ratioVal) and tonumber(ratioVal) > 0 then
      maxI = k
    end
  end
  for i = 1, maxI do
    local ratio = tonumber(gearRatios[i])
    if ratio and ratio > 0 then
      local engineAV = wheelAV * ratio * diffRatio
      local dist
      if engineAV < minAV then dist = minAV - engineAV
      elseif engineAV > maxAV then dist = engineAV - maxAV
      else dist = 0 end
      if dist < bestDist - 1e-6 or (math.abs(dist - bestDist) <= 1e-6 and (not bestIdx or i > bestIdx)) then
        bestDist = dist
        bestIdx = i
        bestAV = math.max(minAV, math.min(maxAV, engineAV))
      end
    end
  end
  if not bestIdx then return nil, nil end
  return bestIdx, bestAV
end

local function findGearbox()
  if not powertrain then return nil end
  if type(powertrain.getDevice) == 'function' then
    local gb = powertrain.getDevice('gearbox')
    if type(gb) == 'table' then return gb end
  end
  if type(powertrain.getDevicesByType) ~= 'function' then return nil end
  for _, kind in ipairs({ 'automaticGearbox', 'manualGearbox', 'dctGearbox', 'cvtGearbox' }) do
    local list = powertrain.getDevicesByType(kind)
    if type(list) == 'table' then
      local gb = list[1] or list[0]
      if type(gb) == 'table' then return gb end
    end
  end
end

local function findEngine()
  if not powertrain then return nil end
  if type(powertrain.getDevice) == 'function' then
    local eng = powertrain.getDevice('mainEngine')
    if type(eng) == 'table' then return eng end
  end
  if type(powertrain.getDevicesByType) ~= 'function' then return nil end
  for _, kind in ipairs({ 'combustionEngine', 'electricMotor' }) do
    local list = powertrain.getDevicesByType(kind)
    if type(list) == 'table' then
      local eng = list[1] or list[0]
      if type(eng) == 'table' then return eng end
    end
  end
end

local function downstreamRatio(gb)
  if type(gb) ~= 'table' then return nil end
  if type(gb.children) == 'table' then
    for _, child in pairs(gb.children) do
      if type(child) == 'table' then
        local c = tonumber(child.cumulativeGearRatio)
        if c and c > 0.05 then return c end
      end
    end
  end
  if powertrain and type(powertrain.getDevicesByType) == 'function' then
    local diffs = powertrain.getDevicesByType('differential')
    if type(diffs) == 'table' then
      local d = diffs[1] or diffs[0]
      if type(d) == 'table' then
        local g = tonumber(d.gearRatio)
        if g and g > 0 then return g end
      end
    end
  end
  local gr = tonumber(gb.gearRatio)
  local cum = tonumber(gb.cumulativeGearRatio)
  if gr and math.abs(gr) > 1e-3 and cum and cum > 0 then return math.abs(cum / gr) end
  return nil
end

local function meanWheelRadius()
  if not (wheels and type(wheels.wheels) == 'table') then return nil end
  local sum, n = 0, 0
  for _, w in pairs(wheels.wheels) do
    local r = type(w) == 'table' and tonumber(w.radius) or nil
    if r and r > 0.05 then sum, n = sum + r, n + 1 end
  end
  if n == 0 then return nil end
  return sum / n
end

local function maxForwardGearIndex(gb)
  local maxIdx = tonumber(gb.maxGearIndex) or 0
  if maxIdx < 1 and type(gb.gearRatios) == 'table' then
    for k, ratioVal in pairs(gb.gearRatios) do
      if type(k) == 'number' and k >= 1 and k > maxIdx and tonumber(ratioVal) and tonumber(ratioVal) > 0 then
        maxIdx = k
      end
    end
  end
  return maxIdx
end

local function syncShiftLogic(gb, modeStr)
  local mc = controller and controller.mainController or nil
  if type(mc) ~= 'table' then return false end
  if type(mc.setFreeze) == 'function' then
    pcall(mc.setFreeze, 0)
  end
  if type(mc.setState) ~= 'function' then return false end
  local gtype = type(gb) == 'table' and gb.type or nil
  local hasMode = gtype == 'dctGearbox' or gtype == 'automaticGearbox' or gtype == 'cvtGearbox'
  if not hasMode and type(mc.getState) == 'function' then
    local ok, st = pcall(mc.getState)
    hasMode = ok and type(st) == 'table' and st.grb_mde ~= nil
  end
  -- Update automaticHandling.mode directly via setState({ grb_mde = ... }) so arcade
  -- shiftLogic stays in Drive without switching into realistic mode via shiftToGearIndex.
  if hasMode and type(modeStr) == 'string' then
    return pcall(mc.setState, { grb_mde = modeStr })
  end
  return false
end

local function syncElectricMotors()
  local count = 0
  if powertrain and type(powertrain.getDevicesByType) == 'function' then
    local motors = powertrain.getDevicesByType('electricMotor')
    if type(motors) == 'table' then
      for _, motor in pairs(motors) do
        if type(motor) == 'table' and motor.motorDirection ~= nil then
          local ok = pcall(function() motor.motorDirection = 1 end)
          if ok then count = count + 1 end
        end
      end
    end
  end
  return count
end

local function shiftGear(gb, idx)
  idx = tonumber(idx) or 0
  if type(gb) ~= 'table' then
    local modeOk = syncShiftLogic(nil, idx <= 0 and 'N' or 'D')
    local evN = idx > 0 and syncElectricMotors() or 0
    if modeOk or evN > 0 then return true end
    local mc = controller and controller.mainController or nil
    if idx > 0 and type(mc) == 'table' and type(mc.shiftToGearIndex) == 'function' then
      return pcall(mc.shiftToGearIndex, idx)
    end
    return false
  end
  local isDct = gb.type == 'dctGearbox'
  local c1 = type(gb.electricsClutchRatio1Name) == 'string' and gb.electricsClutchRatio1Name or 'clutchRatio1'
  local c2 = type(gb.electricsClutchRatio2Name) == 'string' and gb.electricsClutchRatio2Name or 'clutchRatio2'
  local maxIdx = maxForwardGearIndex(gb)
  if idx <= 0 then
    syncShiftLogic(gb, 'N')
    if type(gb.setMode) == 'function' then pcall(gb.setMode, gb, 'neutral') end
    if isDct then
      if (tonumber(gb.gearIndex1) or 0) < 1 and type(gb.setGearIndex1) == 'function' then
        pcall(gb.setGearIndex1, gb, 1)
      end
      if (tonumber(gb.gearIndex2) or 0) < 1 and type(gb.setGearIndex2) == 'function' then
        pcall(gb.setGearIndex2, gb, math.min(2, math.max(1, maxIdx)))
      end
      pcall(function() gb.gearIndex = 0 end)
      if electrics and type(electrics.values) == 'table' then
        electrics.values[c1] = 0
        electrics.values[c2] = 0
      end
      return true
    end
    if type(gb.setGearIndex) == 'function' then return pcall(gb.setGearIndex, gb, 0, 0) end
    return true
  end

  syncShiftLogic(gb, 'D')
  if type(gb.setMode) == 'function' then pcall(gb.setMode, gb, 'drive') end
  if isDct and type(gb.setGearIndex1) == 'function' then
    -- BeamNG dctGearbox places odd forward gears on shaft 1 (clutchRatio1) and
    -- even forward gears on shaft 2 (clutchRatio2). Pre-engage the active shaft's
    -- clutch and stage a valid adjacent forward gear on the opposite shaft.
    if idx % 2 == 1 then
      local evenNeighbor = (idx + 1 <= maxIdx) and (idx + 1) or math.max(2, idx - 1)
      pcall(gb.setGearIndex1, gb, idx)
      if type(gb.setGearIndex2) == 'function' and evenNeighbor >= 2 and evenNeighbor % 2 == 0 and evenNeighbor <= maxIdx then
        pcall(gb.setGearIndex2, gb, evenNeighbor)
      end
      if electrics and type(electrics.values) == 'table' then
        electrics.values[c1] = 1
        electrics.values[c2] = 0
      end
    else
      local oddNeighbor = math.max(1, idx - 1)
      pcall(gb.setGearIndex1, gb, oddNeighbor)
      if type(gb.setGearIndex2) == 'function' then
        pcall(gb.setGearIndex2, gb, idx)
      end
      if electrics and type(electrics.values) == 'table' then
        electrics.values[c1] = 0
        electrics.values[c2] = 1
      end
    end
    pcall(function()
      gb.gearIndex = idx
      if type(gb.gearRatios) == 'table' and tonumber(gb.gearRatios[idx]) then
        gb.gearRatio = tonumber(gb.gearRatios[idx])
      end
    end)
    return true
  end
  if type(gb.setGearIndex) == 'function' then return pcall(gb.setGearIndex, gb, idx, 0) end
  if type(gb.setGearIndex1) == 'function' then return pcall(gb.setGearIndex1, gb, idx) end
  local mc = controller and controller.mainController or nil
  if type(mc) == 'table' and type(mc.shiftToGearIndex) == 'function' then
    return pcall(mc.shiftToGearIndex, idx)
  end
  return false
end

local function releaseBrakes()
  if input and type(input.event) == 'function' then
    pcall(input.event, 'parkingbrake', 0, FILTER_DIRECT)
    pcall(input.event, 'brake', 0, FILTER_DIRECT)
  end
  if electrics and type(electrics.values) == 'table' then
    electrics.values.parkingbrake = 0
    electrics.values.brake = 0
  end
  local mc = controller and controller.mainController or nil
  if type(mc) == 'table' and type(mc.setFreeze) == 'function' then
    pcall(mc.setFreeze, 0)
  end
end

-- Clear residual input/controller/AI locks before rebinding a recycled pool vehicle.
function M.scrubControls()
  releaseBrakes()
  if input and type(input.event) == 'function' then
    pcall(input.event, 'throttle', 0, FILTER_DIRECT)
    pcall(input.event, 'steering', 0, FILTER_DIRECT)
  end
  if electrics and type(electrics.values) == 'table' then
    electrics.values.throttle = 0
  end
  if ai then
    if type(ai.setMode) == 'function' then pcall(ai.setMode, 'disabled') end
    if type(ai.reset) == 'function' then pcall(ai.reset) end
  end
  return true
end

-- Gear for a car that lands rolling at `speed` m/s. v0.3 always asked for gear 1: at motorway speed that is far
-- over the rev limit and the engine braking locks the driven wheels; rear-drive cars then slide round 90 degrees
-- right after the swap (Aidan's video, 0.4.1). Pick a gear by speed out of the gearbox's forward gears instead
-- (top gear from 30 m/s), and let the car's own shifting take over from there. nil = leave the gear alone.
function M.gearFor(speed)
  local n
  local ok = pcall(function()
    local gb = findGearbox()
    if gb then n = maxForwardGearIndex(gb) end
  end)
  if not ok or not n or n < 1 then return nil end
  return M.gearIndexFor(speed, n)
end

function M.gearIndexFor(speed, nGears)
  speed = tonumber(speed) or 0   -- 2026-12-03 drives: logged "bad argument #2 to 'max' (number expected, got nil)"
  local g = math.ceil(nGears * math.max(0, speed) / 30)
  return math.max(1, math.min(nGears, g))
end

function M.prime(speed, gear, flip, spin, brake)
  speed = tonumber(speed) or 0
  primeLog = {}
  local function try(name, fn)
    local ok, res = pcall(fn)
    primeLog[#primeLog + 1] = name .. '=' .. (ok and tostring(res) or ('ERR ' .. tostring(res)))
  end
  if brake ~= false then
    try('parkingbrake', function() releaseBrakes(); return true end)
  end
  if gear then
    try('gear', function()
      local gb = findGearbox()
      local g, engAV = gear, nil
      if g == 'match' then
        g = nil
        local ds = gb and downstreamRatio(gb) or nil
        if gb and ds and type(gb.gearRatios) == 'table' and speed > 0 then
          g, engAV = M.pickGear(gb.gearRatios, ds, meanWheelRadius() or 0.2, speed, 140, 440)
        end
        if not g then g = M.gearFor(speed) end
      end
      if not g then
        local dMode = syncShiftLogic(gb, 'D')
        local evN = syncElectricMotors()
        if dMode or evN > 0 then return 'D' end
        return 'skip'
      end
      shiftGear(gb, g)
      local eng = findEngine()
      if eng and engAV then pcall(function() eng.outputAV1 = engAV end) end
      return g
    end)
  end
  if spin ~= false and speed > 0.5 then
    try('wheels', function() return spinWheels(speed, flip) end)
  end
  obj:queueGameEngineLua(string.format('if hwTraffic_main then hwTraffic_main.onPrime(%d, %q) end',
    obj:getId(), table.concat(primeLog, ' ')))
end

-- slip check that does not depend on any sign convention: the lowest node of each wheel should be nearly still in
-- the world when the wheel rolls. Reports the worst wheel's contact-node speed (m/s) to GE.
local function contactSlip()
  local worst = 0
  local upv = obj:getDirectionVectorUp()
  for wid, w in pairs(wheels.wheels or {}) do
    local best, bestScore = nil, math.huge
    for _, id in ipairs(nodeIds(wid, w)) do
      local sc = vec3(obj:getNodePosition(id)):dot(upv)
      if sc < bestScore then best, bestScore = id, sc end
    end
    if best then
      local s = vec3(obj:getNodeVelocityVectorXYZ(best)):length()
      if s > worst then worst = s end
    end
  end
  return worst
end

function M.slip(tag)
  local ok, s = pcall(contactSlip)
  obj:queueGameEngineLua(string.format('if hwTraffic_main then hwTraffic_main.onSlip(%d, %s, %.3f) end', obj:getId(),
    string.format('%q', tostring(tag or '')), ok and s or -1))
end

-- keepLights(state): the headlight state this car must keep (0 off, 1 low beams) until told otherwise (0.11.0,
-- Aidan 2026-12-05: "headlights seem to be unreliable at night" on soft bodies). One set at the bind was lost to a
-- physics reset after it, and the game's AI can switch them itself, so it is checked again every second here.
local wantLights, lightsT = nil, 0
local function lightsNow()
  local ev = electrics and electrics.values
  return ev and (ev.lights_state or ev.lightsState)
end
function M.keepLights(state)
  wantLights, lightsT = state, 0
  pcall(function() if lightsNow() ~= state then electrics.setLightsState(state) end end)
end
local function holdLights(dt)
  if not wantLights then return end
  lightsT = lightsT + dt
  if lightsT < 1 then return end
  lightsT = 0
  pcall(function() if lightsNow() ~= wantLights then electrics.setLightsState(wantLights) end end)
end

-- couple(on): hitch (true) or unhitch (false) a semi's trailer (our own pool, fleet.lua). UNVERIFIED function names,
-- each tried if it exists; what ran goes back to GE (hwTraffic_main.onCouple) for the swap log.
-- 0.9.3 (owner, again: "Semis still aren't attached"): the game's auto coupling catches only within the coupler's
-- own radius (us_semi fifth wheel: couplerRadius 0.1 m) and only on a vehicle with an active coupler, so a trailer
-- set down a few cm off never latched. Now every coupler node of this vehicle (fifth wheel / kingpin tags) is asked to
-- attach with a 1.5 m catch radius, and again for a few seconds (M.updateGFX), on the tractor and on the trailer.
M.CATCH_M = 1.5
local catchT = 0
local function attachWide()
  local nodes = v and v.data and v.data.nodes
  local n = 0
  if type(nodes) ~= 'table' then return 0 end
  for _, nd in pairs(nodes) do
    if type(nd) == 'table' and nd.cid and type(nd.couplerTag) == 'string' and nd.couplerTag:lower():find('fifth')
      and not nd.couplerWeld then
      local ok = pcall(obj.attachCoupler, obj, nd.cid, nd.couplerTag, nd.couplerStrength or 1000000, M.CATCH_M,
        nd.couplerLockRadius or 0.025, nd.couplerLatchSpeed or 0.3, nd.couplerTargets or 0)
      if ok then n = n + 1 end
    end
  end
  return n
end

-- ------------------------------------------------------------------ route kept across road-graph reloads
-- (#116 root cause) BeamNG.Earth rebuilds the game's road graph every 150 m the player moves; ai.lua then drops a
-- driveUsingPath route (its mapData is no longer mapmgr.mapData) and the car coasts on its last steering until GE plans
-- again. GE sends routes through drivePath, which keeps the arguments; when mapmgr.mapData changes, the same route goes
-- out again a moment later (RESEND_S, after ai.lua has seen the new graph), without nodes the new graph lacks or that
-- are already behind the car. Any other ai.setMode (stop, disabled, traffic, another mod) forgets it.
M.RESEND_S = 0.1
M.BEHIND_M = 15
local pathArgs, pathMap, resendT = nil, nil, nil
local function curMap() return mapmgr and mapmgr.mapData end

local function wrapSetMode()
  if not ai or type(ai.setMode) ~= 'function' or ai.hwTrafficWrapped then return end
  local orig = ai.setMode
  ai.setMode = function(...) pathArgs, resendT = nil, nil; return orig(...) end
  ai.hwTrafficWrapped = true
end

function M.drivePath(args)
  wrapSetMode()
  ai.driveUsingPath(args)                              -- first: should it call ai.setMode itself, the route is kept
  pathArgs, pathMap, resendT = args, curMap(), nil
end

-- the waypoints still worth sending on graph m: in it, and not behind the car (from the first one ahead on)
function M.keptWaypoints(wps, m, pos, dir)
  local out = {}
  local graph = m and m.graph
  local positions = m and m.positions
  for _, n in ipairs(wps) do
    local ok = not graph or graph[n] ~= nil
    local p = positions and positions[n]
    if ok and p and pos and dir and #out == 0 then
      local ahead = (p.x - pos.x) * dir.x + (p.y - pos.y) * dir.y
      ok = ahead > M.BEHIND_M
    end
    if ok then out[#out + 1] = n end
  end
  return out
end

local function resendPath()
  local args = pathArgs
  if not args then return end
  if type(ai.mode) == 'string' and ai.mode ~= 'manual' then pathArgs = nil; return end
  local pos, dir
  pcall(function() pos = obj:getPosition(); dir = obj:getDirectionVector() end)
  local kept = M.keptWaypoints(args.wpTargetList or {}, curMap(), pos, dir)
  if #kept == 0 then return end                        -- nothing left on this graph: GE plans a new route
  local a = {}
  for k, v in pairs(args) do a[k] = v end
  a.wpTargetList = kept
  ai.driveUsingPath(a)
  pathArgs = a
  M.resends = (M.resends or 0) + 1
end

local function watchMap(dt)
  if not pathArgs then return end
  local m = curMap()
  if m ~= pathMap then pathMap, resendT = m, M.RESEND_S end
  if resendT then
    resendT = resendT - dt
    if resendT <= 0 then resendT = nil; resendPath() end
  end
end

function M.updateGFX(dt)
  holdLights(dt)
  watchMap(dt)
  if catchT > 0 then
    catchT = catchT - dt
    if math.floor((catchT + dt) / 0.5) ~= math.floor(catchT / 0.5) then attachWide() end
  end
end

function M.couple(on)
  local did = {}
  if on then
    local n = attachWide()
    catchT = 4
    did[#did + 1] = 'attachCoupler x' .. n .. ' (' .. M.CATCH_M .. ' m)'
  else
    catchT = 0
  end
  local bs = rawget(_G, 'beamstate')
  local names = on and { 'activateAutoCoupling' } or { 'disableAutoCoupling', 'detachCouplers' }
  for _, n in ipairs(names) do
    if bs and type(bs[n]) == 'function' then
      local ok = pcall(bs[n])
      did[#did + 1] = n .. (ok and '' or ' (error)')
    end
  end
  local msg = #did > 0 and table.concat(did, ', ') or 'no coupling function'
  obj:queueGameEngineLua(string.format('if hwTraffic_main and hwTraffic_main.onCouple then hwTraffic_main.onCouple(%d, %q) end',
    obj:getId(), msg))
end

-- couplerInfo(): where this vehicle's hitch is, for a semi's trailer to be put exactly on the tractor's fifth wheel
-- (0.8.2, owner: "semi trucks not latched to trailer": the trailer was placed by a fixed overlap guess, often too far
-- for the auto coupling to catch). A tractor reports its coupler node (couplerTag, a fifth wheel first), a trailer
-- the node that couples to it (tag). Along / up offsets from the vehicle's position, in its own heading.
function M.couplerInfo()
  local best, bestKind, score = nil, nil, -1
  local nodes = v and v.data and v.data.nodes
  if type(nodes) == 'table' then
    for _, n in pairs(nodes) do
      if type(n) == 'table' and n.cid then
        local tag, ctag = n.tag, n.couplerTag
        local kind, sc = nil, -1
        if type(ctag) == 'string' then kind, sc = 'coupler', ctag:lower():find('fifth') and 3 or 1
        elseif type(tag) == 'string' then kind, sc = 'hitch', tag:lower():find('fifth') and 2 or 0 end
        if kind and sc > score then best, bestKind, score = n.cid, kind, sc end
      end
    end
  end
  local along, up, tagName = nil, nil, nil
  if best then
    local ok = pcall(function()
      local p = obj:getNodePosition(best)
      local d, u = obj:getDirectionVector(), obj:getDirectionVectorUp()
      along = p.x * d.x + p.y * d.y + p.z * d.z
      up = p.x * u.x + p.y * u.y + p.z * u.z
    end)
    if not ok then along = nil end
    local n = nodes[best] or {}
    tagName = n.couplerTag or n.tag
  end
  obj:queueGameEngineLua(string.format(
    'if hwTraffic_main and hwTraffic_main.onCouplerInfo then hwTraffic_main.onCouplerInfo(%d, %s, %s, %q, %q) end',
    obj:getId(), along and string.format('%.3f', along) or 'nil', up and string.format('%.3f', up) or 'nil',
    tostring(bestKind), tostring(tagName)))
end

return M
