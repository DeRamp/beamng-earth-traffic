-- motionlab.lua: the Gridmap motion lab (Aidan 2026-12-11: "the LOD cars look like a lower FPS ... build a system for
-- gridmap that compares movement so we can quickly iterate"). Harness only, never in the player zip.
-- Plan doc: https://claude.ai/artifact/VoUPJGeaQcZXWDxsWCb7YR
--
-- Sent as a harness `lua` chunk; installs the global __motionLab (ML). Re-sending it is the reload: the old lab's
-- objects are deleted first, so a changed lab runs without a game restart. Suites call `return __motionLab.<fn>(args)`.
--
-- Scene: a straight line on a flat stretch of Gridmap. Lane A: a soft-body car (simple_traffic) driven at a set speed
-- by a lane keeper + speed PI (the same controller as hwTrafficDev/autopilot 'pursuit'). Lanes B and C: test meshes
-- (TSStatic, the mesh kind the mod draws its model cars with) moved every frame on the physics clock, each with
-- per-lane switches (dynamic flag, hook, every-Nth-frame), and an optional debug-drawer marker beside it at the same
-- position along the line (a debug shape is drawn the frame it is queued: the same-frame reference).
-- A static top-down free camera over the middle of the line. Nothing follows the cars.
--
-- Output in the run folder (copied to runs/<run>/ by run.py): ml_frames.jsonl, one row per rendered frame of a pass
-- (column list in COLS), and ml.jsonl (setup, case and pass records). tools/harness/motionlab_report.py reads them
-- with the screen capture (run.py 'capture' steps) and writes the metrics and the clip.
local ML_VERSION = 1
local old = rawget(_G, '__motionLab')
if type(old) == 'table' and old.clearAll then pcall(old.clearAll) end

local H = package.loaded['hwTrafficDev/harness']
local clock = os.clockhp or os.clock
local ML = { version = ML_VERSION, lanes = {}, rows = {}, nRows = 0 }
rawset(_G, '__motionLab', ML)

ML.SPEED = 26.8224          -- m/s, 60 mph
ML.HALF = 150               -- m: a pass runs from 150 m before the camera's centre to 150 m after it
ML.LANE_W = 8               -- m between lanes A (0), B (8), C (16); markers at +4 beside B and C
ML.CAM_H = 55               -- m above the road (contrarian 2026-12-11: 80 m left a frame's step ~2.6 px)
ML.CAM_FOV = 60
ML.SETTLE_S = 1.0           -- s after the launch kick before a pass is recorded
local COLS

-- ------------------------------------------------------------------ output
local function runPath(name)
  local key = H and H.st and H.st.key or 'nokey'
  return H.path('runs/' .. key .. '/' .. name)
end

local function r3(v) return v and math.floor(v * 1000 + 0.5) / 1000 or nil end

function ML.out(rec)
  rec.wall = os.time()
  rec.t = clock()
  local f = H.openAny(runPath('ml.jsonl'), 'a')
  if f then f:write(jsonEncode(rec), '\n'); f:close() end
  return rec
end

local function flushRows()
  if ML.nRows == 0 then return end
  local f = H.openAny(runPath('ml_frames.jsonl'), 'a')
  if f then f:write(table.concat(ML.rows, '\n', 1, ML.nRows), '\n'); f:close() end
  ML.rows, ML.nRows = {}, 0
end

-- ------------------------------------------------------------------ scene
local function vehObj() return ML.vid and be:getObjectByID(ML.vid) or nil end

local function groundZ(x, y, zRef)
  local ok, z = pcall(function() return be:getSurfaceHeightBelow(vec3(x, y, (zRef or 0) + 5)) end)
  if ok and type(z) == 'number' and z > -1e5 then return z end
  return nil
end

-- A free stretch: the line from p0 along u is flat (every 10 m within 0.3 m of the start) and has nothing standing on
-- it (a ray 1 m above the ground along the line, and 3 m either side, hits nothing within the length).
local function lineFree(p0, u, len)
  local z0 = groundZ(p0.x, p0.y, p0.z)
  if not z0 then return false, 'no ground' end
  for d = -len / 2, len / 2, 10 do
    for _, off in ipairs({ -3, 0, ML.LANE_W, 2 * ML.LANE_W, 2 * ML.LANE_W + ML.LANE_W / 2 }) do
      local x, y = p0.x + u.x * d - u.y * off, p0.y + u.y * d + u.x * off
      local z = groundZ(x, y, z0)
      if not z or math.abs(z - z0) > 0.3 then return false, string.format('not flat at %d m, lane %d', d, off) end
    end
  end
  for _, off in ipairs({ 0, ML.LANE_W, 2 * ML.LANE_W }) do
    local a = vec3(p0.x - u.x * len / 2 - u.y * off, p0.y - u.y * len / 2 + u.x * off, z0 + 1)
    local hit = castRayStatic(a, vec3(u.x, u.y, 0), len)
    if hit and hit < len - 0.5 then return false, string.format('something on lane %d at %.0f m', off, hit) end
  end
  return true, z0
end

-- setup { model, config, len }: finds a free straight on the current level near the player's spot, spawns the lane A
-- car, sets the static camera. Run once per launch (a reload of the lab keeps the car: setup finds it again).
function ML.setup(a)
  a = a or {}
  local len = a.len or (2 * ML.HALF + 120)
  local pv = be:getPlayerVehicle(0)
  local base = pv and pv:getPosition() or vec3(0, 0, 0)
  local found, why = nil, {}
  -- the four directions from the player's spot, then the same 300 m further on each side
  for _, shift in ipairs({ 0, 300, -300, 600, -600 }) do
    for _, ang in ipairs({ 0, 90, 180, 270 }) do
      local r = math.rad(ang)
      local u = vec3(math.cos(r), math.sin(r), 0)
      local p0 = vec3(base.x + u.y * shift, base.y - u.x * shift, base.z)
      local ok, z = lineFree(p0, u, len)
      if ok then found = { p0 = vec3(p0.x, p0.y, z), u = u, ang = ang, shift = shift }; break end
      why[#why + 1] = string.format('%d/%d: %s', ang, shift, tostring(z))
    end
    if found then break end
  end
  if not found then return { ok = false, err = 'no free straight found', tried = why } end
  ML.p0, ML.u = found.p0, found.u
  ML.n = vec3(-found.u.y, found.u.x, 0)
  -- the lane A car: the player's car is moved out of the way (it stays the player: the camera is free anyway)
  if ML.vid and not vehObj() then ML.vid = nil end
  if not ML.vid then
    local model, config = a.model or 'simple_traffic', a.config or 'vehicles/simple_traffic/pessima_standard.pc'
    local okS, veh = pcall(function()
      return core_vehicles.spawnNewVehicle(model, { config = config, pos = ML.at(-ML.HALF - 40, 0, 0.5),
        rot = quatFromDir(ML.u, vec3(0, 0, 1)), autoEnterVehicle = false })
    end)
    if not (okS and veh) then return { ok = false, err = 'spawn failed: ' .. tostring(veh) } end
    ML.vid = veh:getID()
    pcall(function() veh:queueLuaCommand('ai.setMode("disabled")') end)
  end
  if pv and ML.vid ~= pv:getID() then
    -- park the player's own car 60 m behind the line's start, off the lanes
    pcall(function()
      local p = ML.at(-ML.HALF - 120, -20, 0.5)
      pv:setPositionRotation(p.x, p.y, p.z, 0, 0, 0, 1)
    end)
  end
  ML.camera()
  return ML.out({ k = 'setup', ok = true, version = ML_VERSION, x = found.p0.x, y = found.p0.y, z = found.p0.z,
    ang = found.ang, shift = found.shift, vid = ML.vid, tried = #why })
end

-- a point s m along the line (0 = the camera's centre), lat m to the side (+ = toward lanes B, C), h m up
function ML.at(s, lat, h)
  return vec3(ML.p0.x + ML.u.x * s + ML.n.x * lat, ML.p0.y + ML.u.y * s + ML.n.y * lat, ML.p0.z + (h or 0))
end

-- the static camera: straight down over the middle of the lanes (lateral 1.25 lanes); screen right = the driving direction, screen up = lanes
-- B, C. Set again before every pass (a stray input cannot leave it moved).
function ML.camera()
  local c = ML.at(0, 1.25 * ML.LANE_W, ML.CAM_H)
  local q = quatFromDir(vec3(0, 0, -1), ML.n)
  pcall(function() commands.setFreeCamera() end)
  pcall(function() core_camera.setByName(0, 'free') end)
  local ok, err = pcall(function() core_camera.setPosRot(0, c.x, c.y, c.z, q.x, q.y, q.z, q.w) end)
  pcall(function() core_camera.setFOV(0, ML.CAM_FOV) end)
  pcall(function() core_camera.setSpeed(0, 0) end)
  ML.cam = c
  return ok, err
end

-- ------------------------------------------------------------------ test meshes
local function meshPath(a)
  if a and a.shape then return a.shape end
  -- an LOD 0 model the mod built on this PC (the mesh the near model cars use), else the shipped sedan puppet
  local ok, files = pcall(function() return FS:findFiles('/settings/hwTraffic/near/', '*.dae', 0, false, false) end)
  if ok and files then
    table.sort(files)
    for _, f in ipairs(files) do
      if not f:find('_l1v', 1, true) and f:find('pessima', 1, true) then return f end
    end
    for _, f in ipairs(files) do if not f:find('_l1v', 1, true) then return f end end
  end
  return '/art/shapes/hwTraffic/sedan.dae'
end

local function fileThere(p)
  local ok, r = pcall(function() return FS:fileExists(p) end)
  return ok and r
end

local function newMesh(shape, dynamic)
  local o = createObject('TSStatic')
  o:setField('shapeName', 0, shape)
  o:setField('collisionType', 0, 'None')
  o:setField('decalType', 0, 'None')
  o:setField('castShadows', 0, 'true')
  o.useInstanceRenderData, o.canSave = true, false
  -- the switch under test: the game sets dynamic on the TSStatics it moves every frame (arrowGPS, traffic signals)
  local how = {}
  how.field = pcall(function() o:setField('dynamic', 0, dynamic and '1' or '0') end)
  how.prop = pcall(function() o.dynamic = dynamic and true or false end)
  o:registerObject('')
  local back = nil
  pcall(function() back = o:getField('dynamic', 0) end)
  return o, { set = how, readBack = back }
end

-- the default lane: a mesh moved in onPreRender on every frame, no dynamic flag, with a marker beside it
local LANE_DEFAULT = { kind = 'mesh', dynamic = false, hook = 'pre', every = 1, marker = true }

local function laneCfg(c)
  local o = {}
  for k, v in pairs(LANE_DEFAULT) do o[k] = v end
  for k, v in pairs(c or {}) do o[k] = v end
  return o
end

local function clearLanes()
  for _, L in pairs(ML.lanes) do
    if L.id then local o = scenetree.findObjectById(L.id); if o then pcall(function() o:delete() end) end end
  end
  ML.lanes = {}
end

function ML.clearAll()
  ML.state = nil
  if H then H.hooks.motionlab = nil; H.preHooks.motionlab = nil end
  flushRows()
  clearLanes()
end

-- ------------------------------------------------------------------ a case
-- case { name, passes, B = {...}, C = {...}, speed }: lanes B and C get the given switches (laneCfg); kind 'none'
-- leaves a lane empty, 'marker' draws only the marker. Starts pass 1; poll ML.done() until it is true.
function ML.case(a)
  if not ML.p0 then return { ok = false, err = 'setup first' } end
  if not vehObj() then return { ok = false, err = 'the lane A car is gone' } end
  ML.clearAll()
  local shape = meshPath(a)
  if not fileThere(shape) then return { ok = false, err = 'mesh file not found: ' .. tostring(shape) } end
  ML.caseName, ML.passes, ML.pass = a.name or 'case', a.passes or 3, 0
  ML.speed = a.speed or ML.SPEED
  local rec = { k = 'case', name = ML.caseName, passes = ML.passes, speed = ML.speed, shape = shape, lanes = {} }
  for i, key in ipairs({ 'B', 'C' }) do
    local L = laneCfg(a[key])
    L.key, L.lat = key, i * ML.LANE_W
    if L.kind == 'mesh' then
      local okM, o, info = pcall(newMesh, shape, L.dynamic)
      if not okM then return { ok = false, err = 'mesh ' .. key .. ': ' .. tostring(o) } end
      L.id, L.dynInfo = o:getID(), info
    end
    ML.lanes[key] = L
    rec.lanes[key] = { kind = L.kind, dynamic = L.dynamic, hook = L.hook, every = L.every, marker = L.marker,
      dynReadBack = L.dynInfo and L.dynInfo.readBack, dynSet = L.dynInfo and L.dynInfo.set }
  end
  ML.out(rec)
  H.hooks.motionlab = ML.update
  H.preHooks.motionlab = ML.preRender
  ML.startPass()
  return rec
end

local function refNode(veh)
  local ok, x, y, z = pcall(function() return veh:getRefNodeAbsPositionXYZ() end)
  if ok and type(x) == 'number' then return x, y, z end
  local p = veh:getPosition()
  return p.x, p.y, p.z
end

-- s along the line and lateral offset of a world point
local function lineCoords(x, y)
  local dx, dy = x - ML.p0.x, y - ML.p0.y
  return dx * ML.u.x + dy * ML.u.y, dx * ML.n.x + dy * ML.n.y
end

-- launch: lane A car to the start at speed (the swap fast path's teleport + velocity: real.teleVel)
function ML.startPass()
  ML.pass = ML.pass + 1
  ML.camera()
  local veh = vehObj()
  local p = ML.at(-ML.HALF - ML.speed * ML.SETTLE_S - 10, 0, 0)
  local up = vec3(0, 0, 1)
  -- the ref node's own height above the ground where the car stands now, kept at the start (no wheels in the ground)
  local rx, ry, rz = refNode(veh)
  local gz = groundZ(rx, ry, rz)
  local hRef = gz and math.max(0.2, math.min(1.5, rz - gz)) or 0.6
  local okT, err = pcall(function()
    local curRot = quatFromDir(veh:getDirectionVector(), veh:getDirectionVectorUp())
    local tgtRot = quatFromDir(ML.u, up)
    local d = curRot:inversed() * tgtRot
    veh:setClusterPosRelRot(-1, p.x, p.y, p.z + hRef + 0.05, d.x, d.y, d.z, d.w)
    -- scale 0: the velocity it had is dropped, the set speed along the line is given (as real.teleVel)
    veh:applyClusterVelocityScaleAdd(-1, 0, ML.u.x * ML.speed, ML.u.y * ML.speed, 0)
  end)
  ML.integ = 0
  ML.state = { phase = 'settle', t = 0, frame = 0, tDraw = 0, launched = okT, launchErr = not okT and tostring(err) }
  for _, L in pairs(ML.lanes) do L.s, L.calls, L.drawn = nil, 0, nil end
end

-- the lane keeper + speed PI (hwTrafficDev/autopilot pursuit), toward a point ahead on lane A
local function drive(veh, dt)
  local px, py = refNode(veh)
  local s, lat = lineCoords(px, py)
  local vel = veh:getVelocity()
  local v = vel.x * ML.u.x + vel.y * ML.u.y
  local look = math.max(18, v * 1.3)
  local t = ML.at(s + look, 0, 0)
  local d = veh:getDirectionVector()
  local tx, ty = t.x - px, t.y - py
  local ang = math.atan2(d.x * ty - d.y * tx, d.x * tx + d.y * ty)
  local steer = math.max(-1, math.min(1, -2.0 * ang))
  local err = ML.speed - v
  ML.integ = math.max(-5, math.min(5, (ML.integ or 0) + err * (dt or 0)))
  local u = 0.15 * err + 0.03 * ML.integ
  local thr, brk = math.max(0, math.min(1, u)), math.max(0, math.min(1, -u * 0.6))
  veh:queueLuaCommand(string.format('input.event("steering", %.4f, 2); input.event("throttle", %.3f, 2); '
    .. 'input.event("brake", %.3f, 2)', steer, thr, brk))
  return s, lat, v
end

local function stopCar(veh)
  pcall(function() veh:queueLuaCommand('input.event("throttle", 0, 2); input.event("brake", 1, 2); input.event("steering", 0, 2)') end)
end

local function placeMesh(L, s)
  local o = scenetree.findObjectById(L.id)
  if not o then return false end
  -- the box's centre on the lane: the mesh's own origin is close enough for a straight line (the same offset every
  -- frame; only frame-to-frame motion is measured)
  local p = ML.at(s, L.lat, 0)
  local q = quatFromDir(vec3(-ML.u.x, -ML.u.y, 0), vec3(0, 0, 1))
  o:setPosRot(p.x, p.y, p.z, q.x, q.y, q.z, q.w)
  L.drawnX, L.drawnY = p.x, p.y
  return true
end

-- onUpdate (before this frame's physics): steering and speed; the 'upd' lanes move here (on onUpdate's dtSim, the
-- timing the mod had before 0.12); last frame's read-backs
function ML.update(dtReal, dtSim)
  local st = ML.state
  if not st then return end
  local veh = vehObj()
  if not veh then ML.state = nil; return end
  local s, lat, v = drive(veh, dtSim)
  st.updDt, st.updS, st.updV = dtSim, s, v
  if st.phase == 'settle' then
    st.t = st.t + (dtSim or 0)
    if st.t >= ML.SETTLE_S then
      -- the meshes start level with the car, then run at exactly the set speed on the draw clock
      st.phase, st.s0, st.tDraw = 'run', s, 0
      for _, L in pairs(ML.lanes) do L.s = s end
    end
    return
  end
  if st.phase ~= 'run' then return end
  -- read-back of what the meshes were given last frame (the scene object's own position now)
  for _, L in pairs(ML.lanes) do
    L.rb = nil
    if L.id and L.drawnX then
      local o = scenetree.findObjectById(L.id)
      if o then local p = o:getPosition(); L.rb = (p.x - L.drawnX) * ML.u.x + (p.y - L.drawnY) * ML.u.y end
    end
    L.calledThis = 0
  end
  -- the 'upd' lanes: moved here, before physics, by onUpdate's dtSim (the mod's timing before PR 86)
  for _, L in pairs(ML.lanes) do
    if L.hook == 'upd' and L.s then
      L.s = L.s + ML.speed * (dtSim or 0)
      if L.kind == 'mesh' and ((st.frame + 1) % (L.every or 1) == 0) and placeMesh(L, L.s) then
        L.calledThis, L.calls = 1, L.calls + 1
      end
    end
  end
  if s > ML.HALF + 10 then
    st.phase = 'done'
    flushRows()
    ML.out({ k = 'pass', name = ML.caseName, pass = ML.pass, frames = st.frame, launched = st.launched,
      launchErr = st.launchErr, endS = r3(s), endV = r3(v) })
    if ML.pass < ML.passes then ML.startPass()
    else
      stopCar(veh)
      H.hooks.motionlab, H.preHooks.motionlab = nil, nil
      ML.state = nil
      ML.finished = ML.caseName
    end
  end
end

local MARK_C = nil
-- onPreRender (after this frame's physics, as the mod draws its model cars): the 'pre' lanes move by this frame's
-- dtSim (= the time physics just moved the car), meshes are placed, markers drawn, one row written
function ML.preRender(dtReal, dtSim, dtRaw)
  local st = ML.state
  if not st or st.phase ~= 'run' then return end
  local veh = vehObj()
  if not veh then return end
  st.frame = st.frame + 1
  st.tDraw = st.tDraw + (dtSim or 0)
  local px, py = refNode(veh)
  local sA, latA = lineCoords(px, py)
  local row = { ML.pass, st.frame, r3(clock()), r3((dtReal or 0) * 1000), r3((st.updDt or 0) * 1000),
    r3((dtSim or 0) * 1000), r3((dtRaw or 0) * 1000), r3(sA), r3(latA) }
  MARK_C = MARK_C or ColorF(1, 1, 1, 1)     -- white: far from Gridmap's grey in every channel
  for _, key in ipairs({ 'B', 'C' }) do
    local L = ML.lanes[key]
    local called = L and L.calledThis or 0
    if L and L.s then
      if L.hook == 'pre' then
        L.s = L.s + ML.speed * (dtSim or 0)
        if L.kind == 'mesh' and (st.frame % (L.every or 1) == 0) and placeMesh(L, L.s) then
          called = 1; L.calls = L.calls + 1
        end
      end
      if L.marker or L.kind == 'marker' then
        pcall(function() debugDrawer:drawSphere(ML.at(L.s, L.lat + ML.LANE_W / 2, 1.0), 0.7, MARK_C) end)
      end
    end
    row[#row + 1] = L and r3(L.s) or 0
    row[#row + 1] = called
    row[#row + 1] = L and r3(L.rb) or 0
  end
  ML.nRows = ML.nRows + 1
  ML.rows[ML.nRows] = jsonEncode(row)
  if ML.nRows >= 600 then flushRows() end
end
COLS = { 'pass', 'frame', 'clock', 'dtRealMs', 'updDtSimMs', 'preDtSimMs', 'dtRawMs', 'sA', 'latA',
  'sB', 'calledB', 'rbB', 'sC', 'calledC', 'rbC' }
ML.COLS = COLS

function ML.done()
  return { done = ML.state == nil and ML.finished == ML.caseName, pass = ML.pass, phase = ML.state and ML.state.phase,
    frame = ML.state and ML.state.frame, hookErr = H and H.hookErr and (H.hookErr.motionlab) or nil }
end

-- a settings switch for the render A/B cases (motion blur, AA); read back what the game has now
function ML.setting(a)
  local ok, err = pcall(function() settings.setValue(a.key, a.value) end)
  local back = nil
  pcall(function() back = settings.getValue(a.key) end)
  return ML.out({ k = 'setting', key = a.key, value = a.value, ok = ok, err = not ok and tostring(err) or nil, back = back })
end

ML.out({ k = 'install', version = ML_VERSION, cols = COLS })
return { installed = true, version = ML_VERSION, cols = COLS, pre = H and H.preHooks ~= nil or false }
