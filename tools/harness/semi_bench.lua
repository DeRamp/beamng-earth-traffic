-- semi_bench.lua: stock semi benchmark and trailer spike for the light traffic semi plan (semi-companion,
-- contrarian-semi-plan.md "What I'd do instead" steps 1 and 2). Harness only, on the VANILLA game: the suites run with
-- 'no_mod' (hwTraffic_main never loads). Nothing here touches files outside the run folder.
--
-- Sent once per suite as a harness `lua` chunk; it installs the global __semiBench (SB) and the suites then call
-- `return __semiBench.<fn>(args)`. Output in the run folder (copied to runs/<run>/ by run.py):
--   semi.jsonl         one JSON object per event / phase summary (k = 'setup' | 'phase' | 'spawn' | 'crash' | ...)
--   semi_frames.jsonl  every frame of every measured phase (ph, t, ms and the engine's own phase split)
-- tools/harness/semi_report.py turns both into tables.
--
-- Engine read-backs used (all from the game's own Lua, BeamNG.drive 0.40.x; none invented):
--   Engine.Debug.getLastPerformanceMetrics(t)  frame phases in ms (ge/extensions/telemetry/performanceSpatialSnapshot
--     .lua:15-37 lists them: Physics* incl. PhysicsAndVLUA = physics + vehicle Lua, LuaPre/Lua = GE Lua, Render*,
--     FramePresent = GPU wait (editor/mainMenu.lua:690 "GpuWait"))
--   VariableRegistry '$fps::gpuTime' / '$fps::cpuTime' (telemetry/trackers/performance.lua:48-49, core/metrics.lua:32)
--   VariableRegistry '$GFXDeviceStatistics::polyCount' / '::drawCalls', '$ShadowStats::polyCount' (performanceSpatial
--     Snapshot.lua:127-130)
--   spawn.spawnVehicle, spawn.placeTrailer + core_vehicles.vehsCouplerOffset (ge/spawn.lua:821, 1088;
--     core/vehicles.lua:2604-2622); core_trailerRespawn.getTrailerData (registered on onCouplerAttached)
--   gameplay_traffic.activate / getTrafficData / setFocus / setTrafficVars / deleteVehicles (gameplay/traffic.lua)
local SB_VERSION = 1
local old = rawget(_G, '__semiBench')
if type(old) == 'table' and old.clearAll then pcall(old.clearAll) end

local SB = { version = SB_VERSION, veh = {}, trailers = {}, mon = {}, track = {}, watch = {}, events = 0 }
rawset(_G, '__semiBench', SB)

local H = package.loaded['hwTrafficDev/harness']
local clock = os.clockhp or os.clock
local up = vec3(0, 0, 1)

SB.MODELS = {
  pair = { model = 'us_semi', config = 'vehicles/us_semi/t82_base.pc',
           trailer = { model = 'dryvan', config = 'vehicles/dryvan/53ft.pc' } },
  bobtail = { model = 'us_semi', config = 'vehicles/us_semi/t82_base.pc' },
  van = { model = 'simple_traffic', config = 'vehicles/simple_traffic/van_cargobox.pc' },
  car = { model = 'simple_traffic', config = 'vehicles/simple_traffic/pessima_standard.pc' },
  -- the light prototype (tools/semi_proto, installed as a test mod by the semi-proto suites only)
  lpair = { model = 'us_semi', config = 'vehicles/us_semi/hwt_light.pc',
            trailer = { model = 'dryvan', config = 'vehicles/dryvan/hwt_light53.pc' } },
  lbob = { model = 'us_semi', config = 'vehicles/us_semi/hwt_light.pc' },
  art = { model = 'us_semi', config = 'vehicles/us_semi/hwt_articulated.pc' },
  -- render A/B (semi-proto-bench-ab): the same rigs with every mesh (gen.py HIDDEN_MESHES not dropped)
  lpairF = { model = 'us_semi', config = 'vehicles/us_semi/hwt_light_full.pc',
             trailer = { model = 'dryvan', config = 'vehicles/dryvan/hwt_light53_full.pc' } },
  artF = { model = 'us_semi', config = 'vehicles/us_semi/hwt_articulated_full.pc' },
  -- render floor (semi-proto-bench-ab): body shell, glass, lights, wheels only (gen.py BARE_MESHES); not a shippable look
  lpairB = { model = 'us_semi', config = 'vehicles/us_semi/hwt_light_bare.pc',
             trailer = { model = 'dryvan', config = 'vehicles/dryvan/hwt_light53_bare.pc' } },
  artB = { model = 'us_semi', config = 'vehicles/us_semi/hwt_articulated_bare.pc' },
  -- look test only (semi-proto-shots): the articulated unit with the common box-truck body instead of the container
  artv = { model = 'us_semi', config = 'vehicles/us_semi/hwt_articulated_vbox.pc' },
  -- 2026-12-07 day: the articulated unit with the stock dryvan meshes copied at runtime into vehicles/us_semi/
  -- (tools/semi_proto/semiassets.lua; the suite runs the copy first)
  artdv = { model = 'us_semi', config = 'vehicles/us_semi/hwt_articulated_dv.pc' },
  -- light pair with the stop-shake / jump-pitch changes (gen.py LPAIR2), against lpair in the same launch
  lpair2 = { model = 'us_semi', config = 'vehicles/us_semi/hwt_light2.pc',
             trailer = { model = 'dryvan', config = 'vehicles/dryvan/hwt_light53_2.pc' } },
}
for k, m in pairs(SB.MODELS) do
  if m.config:find('/hwt_', 1, true) then m.proto = true end
end

-- ------------------------------------------------------------------ output
local function runPath(name)
  local key = H and H.st and H.st.key or 'nokey'
  return H.path('runs/' .. key .. '/' .. name)
end

local function clean(v, depth)
  depth = depth or 0
  local t = type(v)
  if t == 'number' then
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    return math.floor(v * 1000 + 0.5) / 1000
  elseif t == 'table' and depth < 6 then
    local o = {}
    for k, x in pairs(v) do o[k] = clean(x, depth + 1) end
    return o
  elseif t == 'string' or t == 'boolean' then
    return v
  end
  return nil
end
SB.clean = clean

function SB.out(rec)
  SB.events = SB.events + 1
  rec.wall = os.time()
  rec.t = clock()
  local f = H.openAny(runPath('semi.jsonl'), 'a')
  if f then f:write(jsonEncode(clean(rec)), '\n'); f:close() end
  return rec
end

local frameBuf, frameN = {}, 0
local function flushFrames()
  if frameN == 0 then return end
  local f = H.openAny(runPath('semi_frames.jsonl'), 'a')
  if f then f:write(table.concat(frameBuf, '\n', 1, frameN), '\n'); f:close() end
  frameBuf, frameN = {}, 0
end

-- ------------------------------------------------------------------ engine metrics
local PHASES = {
  phys = { 'PhysicsOther', 'PhysicsState', 'PhysicsAndVLUA', 'PhysicsNodes', 'PhysicsBeams', 'PhysicsLights' },
  lua = { 'LuaPre', 'Lua' },
  render = { 'PreRender', 'Render', 'RenderShadows', 'RenderReflections', 'RenderMisc', 'FramePresent',
             'FrameSecondary', 'PostRender', 'OtherRender' },
  ui = { 'UImsgLoop', 'UIpixelsToGPU', 'UIframeJSmain', 'UIframeJSvehicles', 'UImenuCompositor', 'UIimgui' },
}
local pm = {}
local vr
-- a render counter as performanceSpatialSnapshot.lua:111-122 reads it: the registry, else Engine.Render's getter
-- (the registry can read 0 / -1 without the stats overlay)
function SB.renderStat(name, getter)
  local v = vr(name)
  if (not v or v <= 0) and Engine and Engine.Render and Engine.Render[getter] then
    local ok, x = pcall(Engine.Render[getter])
    if ok and type(x) == 'number' and x >= 0 then return x end
  end
  return v
end
vr = function(name)
  local ok, v = pcall(function() return tonumber(VariableRegistry.get(name, -1)) end)
  return ok and v or -1
end
local function sum(names)
  local s, found = 0, false
  for _, n in ipairs(names) do
    local v = pm[n]
    if type(v) == 'number' and v >= 0 and v == v then s = s + v; found = true end
  end
  return found and s or -1
end
local function pmv(k)
  local v = pm[k]
  return (type(v) == 'number' and v == v and v >= 0) and v or -1
end
local function readMetrics()
  for k in pairs(pm) do pm[k] = nil end
  if Engine and Engine.Debug and Engine.Debug.getLastPerformanceMetrics then
    pcall(Engine.Debug.getLastPerformanceMetrics, pm)
  end
  local rend = sum(PHASES.render)
  local fp = pmv('FramePresent')
  return {
    -- render split (2026-12-07 day, render-CPU question): the engine's own render sub-phases, and render CPU
    -- without FramePresent (= GPU wait; contrarian bench-ab 6: 'rend' double-counts the GPU stall)
    rMain = pmv('Render'), rShadow = pmv('RenderShadows'), rRefl = pmv('RenderReflections'), rMisc = pmv('RenderMisc'),
    rPre = pmv('PreRender'), rOther = pmv('OtherRender'), rPost = pmv('PostRender'),
    rendCpu = (rend >= 0 and fp >= 0) and (rend - fp) or rend,
    phys = sum(PHASES.phys), pvl = type(pm.PhysicsAndVLUA) == 'number' and pm.PhysicsAndVLUA or -1,
    lua = sum(PHASES.lua), gc = type(pm.LuaGC) == 'number' and pm.LuaGC or -1, rend = rend,
    ui = sum(PHASES.ui), gpuW = type(pm.FramePresent) == 'number' and pm.FramePresent or -1,
    gpu = vr('$fps::gpuTime'), cpu = vr('$fps::cpuTime'),
    poly = SB.renderStat('$GFXDeviceStatistics::polyCount', 'getTriangleCount'),
    dc = SB.renderStat('$GFXDeviceStatistics::drawCalls', 'getDrawCallCount'),
    spoly = vr('$ShadowStats::polyCount'),
  }
end

-- the engine's metric names as this build reports them (the next agent reads which split exists)
function SB.metricKeys()
  for k in pairs(pm) do pm[k] = nil end
  local ok = Engine and Engine.Debug and Engine.Debug.getLastPerformanceMetrics
    and pcall(Engine.Debug.getLastPerformanceMetrics, pm)
  local keys = {}
  for k, v in pairs(pm) do keys[#keys + 1] = k .. '=' .. tostring(v) end
  table.sort(keys)
  return { ok = ok and true or false, keys = keys, gpuTime = vr('$fps::gpuTime'), cpuTime = vr('$fps::cpuTime'),
    poly = SB.renderStat('$GFXDeviceStatistics::polyCount', 'getTriangleCount'),
    draws = SB.renderStat('$GFXDeviceStatistics::drawCalls', 'getDrawCallCount'),
    hasPhysics = pm.PhysicsAndVLUA ~= nil or pm.PhysicsBeams ~= nil }
end

-- ------------------------------------------------------------------ stats
local function pct(sorted, p)
  local n = #sorted
  if n == 0 then return nil end
  local i = math.max(1, math.min(n, math.ceil(p * n)))
  return sorted[i]
end
function SB.stats(xs)
  local s, n, ys = 0, 0, {}
  for _, x in ipairs(xs) do
    if type(x) == 'number' and x >= 0 and x == x then s = s + x; n = n + 1; ys[n] = x end
  end
  if n == 0 then return { n = 0 } end
  table.sort(ys)
  local m, v = s / n, 0
  for i = 1, n do v = v + (ys[i] - m) ^ 2 end
  return { n = n, mean = m, sd = math.sqrt(v / n), p50 = pct(ys, 0.5), p95 = pct(ys, 0.95), p99 = pct(ys, 0.99), max = ys[n] }
end

-- ------------------------------------------------------------------ the road: a fixed route on the level's fastest road
-- one-way links as a directed adjacency: inNode -> outNode. The game's final graph is single-sided
-- (map.lua convertToSingleSided keeps nodes[n].links[l] only when inNode == l), so a link is never found under its
-- inNode; read both sides and key by inNode/outNode, whichever way the table is stored.
local adjCache = setmetatable({}, { __mode = 'k' })
local function oneWayAdj(nodes)
  local adj = adjCache[nodes]
  if adj then return adj end
  adj = {}
  local seen = {}
  for _, n in pairs(nodes) do
    for _, l in pairs(n.links or {}) do
      if l.oneWay and not seen[l] and l.inNode and l.outNode and nodes[l.inNode] and nodes[l.outNode] then
        seen[l] = true
        adj[l.inNode] = adj[l.inNode] or {}
        adj[l.inNode][l.outNode] = l
      end
    end
  end
  adjCache[nodes] = adj
  return adj
end
SB.oneWayAdj = oneWayAdj

local function linkOut(nodes, from, to)
  local a = oneWayAdj(nodes)[from]
  return a and a[to] or nil
end

-- outgoing one-way links of node `name` (a one-way link runs inNode -> outNode)
local function outgoing(nodes, name)
  local res = {}
  for other, l in pairs(oneWayAdj(nodes)[name] or {}) do res[#res + 1] = { to = other, l = l } end
  table.sort(res, function(a, b) return a.to < b.to end)   -- deterministic order
  return res
end

local function turnCos(nodes, a, b, c)
  local d1 = (nodes[b].pos - nodes[a].pos):normalized()
  local d2 = (nodes[c].pos - nodes[b].pos):normalized()
  return d1:dot(d2)
end

-- Greedy walk ahead from link a -> b: at each node the outgoing link with the highest speed limit, then the straightest.
-- Every lower-speed branch that turns off is kept as a ramp candidate.
local function walk(nodes, a, b, minLen, maxNodes)
  local names, len, ramps = { a, b }, nodes[a].pos:distance(nodes[b].pos), {}
  local seen = { [a] = true, [b] = true }
  while len < minLen and #names < (maxNodes or 2000) do
    local prev, cur = names[#names - 1], names[#names]
    local outs = outgoing(nodes, cur)
    local best, bestKey
    for _, o in ipairs(outs) do
      if o.to ~= prev and not seen[o.to] then
        local key = (o.l.speedLimit or 0) * 10 + turnCos(nodes, prev, cur, o.to)
        if not bestKey or key > bestKey then best, bestKey = o, key end
      end
    end
    if not best then break end
    for _, o in ipairs(outs) do
      if o ~= best and o.to ~= prev and (o.l.speedLimit or 0) < (best.l.speedLimit or 0) then
        ramps[#ramps + 1] = { i = #names, from = cur, to = o.to, speed = o.l.speedLimit }
      end
    end
    names[#names + 1] = best.to
    seen[best.to] = true
    len = len + nodes[cur].pos:distance(nodes[best.to].pos)
  end
  return names, len, ramps
end

local function polyline(nodes, names)
  local r = { names = names, pos = {}, s = {}, radius = {} }
  local s = 0
  for i, nm in ipairs(names) do
    if i > 1 then s = s + nodes[names[i - 1]].pos:distance(nodes[nm].pos) end
    r.pos[i] = vec3(nodes[nm].pos)
    r.s[i] = s
    r.radius[i] = nodes[nm].radius or 4
  end
  r.len = s
  return r
end

-- start: the one-way link with the highest speed limit (then longest, then name: no tie left to pairs() order)
-- whose walk ahead reaches minLen
function SB.buildRoute(minLen)
  minLen = minLen or 3000
  local m = map.getMap()
  local nodes = m.nodes
  local cands = {}
  for name, outs in pairs(oneWayAdj(nodes)) do
    for other, l in pairs(outs) do
      local d = nodes[name].pos:distance(nodes[other].pos)
      if d > 40 then cands[#cands + 1] = { a = name, b = other, v = l.speedLimit or 0, d = d } end
    end
  end
  table.sort(cands, function(x, y)
    if x.v ~= y.v then return x.v > y.v end
    if math.abs(x.d - y.d) > 1e-3 then return x.d > y.d end
    return x.a < y.a
  end)
  for k = 1, math.min(#cands, 40) do
    local c = cands[k]
    local names, len, ramps = walk(nodes, c.a, c.b, minLen)
    if len >= minLen then
      local r = polyline(nodes, names)
      r.ramps, r.speedLimit, r.tried = ramps, c.v, k
      SB.route = r
      return r
    end
  end
  return nil
end

-- pose on the route at arc length s, `lat` m to the right of the centre line
function SB.pose(s, lat, r)
  r = r or SB.route
  local i = 1
  while i < #r.s - 1 and r.s[i + 1] < s do i = i + 1 end
  local a, b = r.pos[i], r.pos[i + 1]
  local seg = math.max(1e-3, r.s[i + 1] - r.s[i])
  local f = math.max(0, math.min(1, (s - r.s[i]) / seg))
  local p = a + (b - a) * f
  local dir = (b - a)
  dir.z = 0
  dir = dir:normalized()
  local right = vec3(dir.y, -dir.x, 0)
  p = p + right * (lat or 0)
  local rad = r.radius[i] + (r.radius[i + 1] - r.radius[i]) * f
  return p, dir, i, rad
end

-- projection of p onto the route polyline: arc length s, signed lateral offset (right +), half width there.
-- sNear: only the segments from sNear - 150 to sNear + 400 (a long route can pass its own other carriageway: run
-- 2026-12-07 02:45, the 9 km route's nearest point jumped 1 km ahead)
function SB.project(p, r, sNear)
  r = r or SB.route
  local best, bs, blat, brad
  for i = 1, #r.pos - 1 do
    if sNear and (r.s[i + 1] < sNear - 150 or r.s[i] > sNear + 400) then goto continue end
    local a, b = r.pos[i], r.pos[i + 1]
    local ab = vec3(b.x - a.x, b.y - a.y, 0)
    local L2 = math.max(1e-6, ab.x * ab.x + ab.y * ab.y)
    local f = math.max(0, math.min(1, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / L2))
    local qx, qy = a.x + ab.x * f, a.y + ab.y * f
    local d2 = (p.x - qx) ^ 2 + (p.y - qy) ^ 2
    if not best or d2 < best then
      local L = math.sqrt(L2)
      local rx, ry = ab.y / L, -ab.x / L       -- right of the direction of travel
      best, bs = d2, r.s[i] + f * L
      blat = (p.x - qx) * rx + (p.y - qy) * ry
      brad = r.radius[i] + (r.radius[i + 1] - r.radius[i]) * f
    end
    ::continue::
  end
  if not bs and sNear then return SB.project(p, r) end
  return bs, blat, brad
end

-- centre of a lane: lane 1 = rightmost, on a carriageway of half width rad (3.5 m lanes)
function SB.laneLat(rad, lane)
  rad = rad or 4
  local n = math.max(1, math.floor(2 * rad / 3.5 + 0.5))
  local w = 2 * rad / n
  lane = math.min(n, lane or (n >= 3 and 2 or 1))
  return rad - (lane - 0.5) * w
end

local function groundZ(x, y, zGuess)
  local ok, hit = pcall(castRayStatic, vec3(x, y, zGuess + 4), vec3(0, 0, -1), 12)
  if ok and type(hit) == 'number' and hit < 12 then return zGuess + 4 - hit end
  return nil
end
SB.groundZ = groundZ

-- the route index nearest to s
local function idxAt(s, r)
  r = r or SB.route
  local i = 1
  while i < #r.s and r.s[i] < s do i = i + 1 end
  return i
end

local function pathFrom(i, r, maxN)
  r = r or SB.route
  local out = {}
  for k = i, math.min(#r.names, i + (maxN or 400)) do out[#out + 1] = string.format('%q', r.names[k]) end
  return '{' .. table.concat(out, ',') .. '}'
end

-- ------------------------------------------------------------------ setup: level state, camera, player out of the way
function SB.setup(a)
  a = a or {}
  math.randomseed(a.seed or 4242)
  local r = SB.buildRoute(a.minLen or 3200)
  if not r then return { ok = false, err = 'no one-way road long enough on this level' } end
  -- the freeroam player car: kept, but inactive (no physics, not drawn) so N = 0 is the empty road
  local pv = be:getPlayerVehicle(0)
  SB.playerId = pv and pv:getId() or nil
  if pv then pcall(function() pv:setActive(0) end) end
  -- anything else on the level (freeroam traffic or parked cars) would be in every phase: counted, and removed
  local others = {}
  for _, v in ipairs(getAllVehicles and getAllVehicles() or {}) do
    if v:getId() ~= SB.playerId then others[#others + 1] = v:getId() end
  end
  pcall(function() if gameplay_traffic then gameplay_traffic.deleteVehicles() end end)
  pcall(function() if gameplay_parking and gameplay_parking.deleteVehicles then gameplay_parking.deleteVehicles() end end)
  pcall(function() if not ui_visibility then extensions.load('ui_visibility') end; ui_visibility.set(false) end)
  local lim = {}
  pcall(function() lim.vsync = settings.getValue('vsync'); lim.fpsLimitEnabled = settings.getValue('fpsLimitEnabled')
    lim.fpsLimitBackgroundEnabled = settings.getValue('fpsLimitBackgroundEnabled') end)
  pcall(function() lim.reason = Engine.getCurrentFpsLimitReason and Engine.getCurrentFpsLimitReason() end)
  local mods = {}
  pcall(function()
    for name, m in pairs(core_modmanager.getMods and core_modmanager.getMods() or {}) do
      if m.active then mods[#mods + 1] = name end
    end
    table.sort(mods)
  end)
  SB.s0 = a.s0 or 150
  local rec = SB.out({ k = 'setup', level = getMissionFilename and getMissionFilename() or nil,
    route = { len = r.len, nodes = #r.names, speedLimit = r.speedLimit, ramps = #r.ramps, startNode = r.names[1],
      tried = r.tried },
    player = SB.playerId, othersAtStart = #others, limits = lim, mods = mods,
    hwTrafficMain = rawget(_G, 'hwTraffic_main') ~= nil, metrics = SB.metricKeys(),
    game = beamng_versiond or beamng_version })
  SB.camAt('bench')
  return { ok = true, route = rec.route, hwTrafficMain = rec.hwTrafficMain, others = #others, limits = lim }
end

-- fixed cameras: 'bench' looks along the road at the spawn slots; 'static' looks across at the static row
function SB.camAt(which, a)
  if type(which) == 'table' then a, which = which, which.which end
  a = a or {}
  local camPos, tgt, fov
  if which == 'static' then
    local mid = (SB.staticS or (SB.s0 + 600)) + 52
    local p, dir = SB.pose(mid, 0)
    local right = vec3(dir.y, -dir.x, 0)
    camPos = p + right * 70 + up * 30
    tgt = p
    fov = 80
  elseif which == 'static_near' then
    -- render probe (2026-12-07 day): 25 m behind the static row's first slot, 5 m up, looking along the row, so the
    -- nearest rigs are at chase-camera distance (the 'static' camera is 70-110 m from them)
    local s0 = SB.staticS or (SB.s0 + 600)
    local p, dir = SB.pose(s0 - 25, 0)
    local right = vec3(dir.y, -dir.x, 0)
    camPos = p + right * 5 + up * 5
    tgt = SB.pose(s0 + 40, 0) + up * 1.5
    fov = 65
  elseif which == 'far' then
    -- far from the bench slots and looking away (the traffic respawn tests need the focus away from the trucks)
    local p, dir = SB.pose(math.min(SB.route.len - 50, (a.s or 2800)), 0)
    camPos = p + up * 6
    tgt = p + dir * 50 + up * 4
    fov = 65
  else
    local p, dir = SB.pose(SB.s0 - 40, 0)
    local right = vec3(dir.y, -dir.x, 0)
    camPos = p + right * 10 + up * 8
    local p2 = SB.pose(SB.s0 + 150, 0)
    tgt = p2 + up * 1
    fov = 65
  end
  local q = quatFromDir((tgt - camPos):normalized(), up)
  pcall(function() commands.setFreeCamera() end)
  pcall(function() core_camera.setByName(0, 'free') end)
  core_camera.setPosRot(0, camPos.x, camPos.y, camPos.z, q.x, q.y, q.z, q.w)
  pcall(function() core_camera.setFOV(0, fov) end)
  pcall(function() core_camera.setSpeed(0) end)
  SB.cam = { pos = camPos, fwd = (tgt - camPos):normalized(), fov = fov, which = which }
  return { ok = true, cam = { camPos.x, camPos.y, camPos.z }, which = which }
end

-- in the camera's view: the engine's own frustum test on the object's world box (as dof.lua / photoSafari.lua do),
-- else a cone round the camera's forward
local function inView(o)
  local okF, outside = pcall(function() return Engine.sceneGetCameraFrustum():isBoxOutside(o:getWorldBox()) end)
  if okF and type(outside) == 'boolean' then return not outside end
  local c = SB.cam
  if not c then return false end
  local d = vec3(o:getPosition()) - c.pos
  local dist = d:length()
  if dist < 1 then return true end
  return d:normalized():dot(c.fwd) > math.cos(math.rad(c.fov * 0.5 * 0.9)), dist
end

-- ------------------------------------------------------------------ spawning
local function spawnVeh(model, config, pos, dir, safe)
  local veh = spawn.spawnVehicle(model, config, pos, quatFromDir(dir, up),
    { autoEnterVehicle = false, safeSpawn = safe and true or false, vehicleName = 'semibench' })
  return veh and veh:getId() or nil
end

local function nodeName(vid, cid)
  local ok, nm = pcall(function() return core_vehicle_manager.getVehicleData(vid).vdata.nodes[cid].name end)
  return ok and nm or nil
end

local function couplerCid(vid, wantName, tagName)
  local cache = core_vehicles.vehsCouplerCache and core_vehicles.vehsCouplerCache[vid] or {}
  local best
  for cid, c in pairs(cache) do
    if nodeName(vid, cid) == wantName then return cid end
    if not best and (c.couplerTag == tagName or c.tag == tagName) then best = cid end
  end
  return best
end

local function nodePos(vid, cid)
  if not (vid and cid) then return nil end
  local o = getObjectByID(vid)
  if not (o and cid) then return nil end
  local ok, p = pcall(function() return vec3(o:getNodeAbsPosition(cid)) end)
  return ok and p or nil
end

local function cidByName(vid, name)
  local ok, nodes = pcall(function() return core_vehicle_manager.getVehicleData(vid).vdata.nodes end)
  if not (ok and type(nodes) == 'table') then return nil end
  for cid, nd in pairs(nodes) do if type(nd) == 'table' and nd.name == name then return cid end end
  return nil
end

-- what actually spawned: node count and node mass per body (a missing .pc falls back to a stock config: the light
-- prototype has < 500 nodes per body with its hub nodes, the stock tractor > 800), and the part config field
local function bodyInfo(id)
  if not id then return nil end
  local ok, vd = pcall(function() return core_vehicle_manager.getVehicleData(id).vdata end)
  if not (ok and type(vd) == 'table' and type(vd.nodes) == 'table') then return { err = 'no vdata' } end
  local n, m = 0, 0
  for _, nd in pairs(vd.nodes) do
    if type(nd) == 'table' then n = n + 1; m = m + (tonumber(nd.nodeWeight) or 0) end
  end
  local o = getObjectByID(id)
  local pc
  if o then pcall(function() pc = o:getField('partConfig', '0') end) end
  -- flexbody / prop counts (contrarian bench-ab 4: the mesh variants share physics, so nodes alone cannot tell them apart)
  local nf, np, nl = 0, 0, 0
  local hwtNot = {}
  if type(vd.flexbodies) == 'table' then
    for _, fb in pairs(vd.flexbodies) do
      nf = nf + 1
      -- meshLoaded / fid: set by the game when the mesh was found (common/jbeam/sections/meshs.lua:247-308)
      if type(fb) == 'table' and fb.meshLoaded then nl = nl + 1
      elseif type(fb) == 'table' and type(fb.mesh) == 'string' and fb.mesh:find('hwt_', 1, true) == 1 and #hwtNot < 20 then
        hwtNot[#hwtNot + 1] = fb.mesh
      end
    end
  end
  if type(vd.props) == 'table' then for _ in pairs(vd.props) do np = np + 1 end end
  -- the config variables the vehicle was built with (lpair2 must differ from lpair only by these)
  local vars
  pcall(function()
    local cv = core_vehicle_manager.getVehicleData(id).config.vars
    if type(cv) == 'table' then
      vars = {}
      for k, v in pairs(cv) do if tostring(k):find('hwt_', 1, true) then vars[k] = v end end
    end
  end)
  return { nodes = n, mass = m, flexbodies = nf, flexLoaded = nl, hwtMeshNotLoaded = hwtNot, props = np, vars = vars,
    partConfig = type(pc) == 'string' and pc:sub(1, 120) or nil }
end

-- the rig is the config asked for: the part config field names the .pc (a missing .pc spawns a default config)
local function pcMatches(info, cfg)
  if not (info and info.partConfig and cfg) then return nil end
  local base = cfg:match('([^/]+)$')
  return info.partConfig:find(base, 1, true) ~= nil
end

function SB.verifyRig(e)
  local v = { tractor = bodyInfo(e.id), trailer = bodyInfo(e.trailer) }
  local M = SB.MODELS[e.kind]
  if M then
    local okT = pcMatches(v.tractor, M.config)
    local okR = M.trailer and pcMatches(v.trailer, M.trailer.config) or nil
    v.pcOk = { okT, okR }
    if okT == false or okR == false then
      v.mismatch = true
      e.err = e.err or ('part config is not ' .. M.config .. ' (' .. tostring(v.tractor and v.tractor.partConfig) .. ')')
    end
  end
  if M and M.proto then
    local nt = v.tractor and v.tractor.nodes or 0
    local nr = v.trailer and v.trailer.nodes or 0
    if nt == 0 or nt >= 500 or (M.trailer and (nr == 0 or nr >= 500)) then
      v.mismatch = true
      e.err = e.err or ('not the prototype (nodes ' .. nt .. '/' .. nr .. ')')
    end
  end
  return v
end

-- how far the body reaches behind the ref point p along heading d (m), for the crash run-up: the corners of the
-- object's world box (node ids read from vdata gave nothing usable in runs 02:37 / 03:01, so the box it is; on a
-- diagonal heading it overstates by up to a few metres, which only lengthens the run-up)
function SB.rearMost(id, p, d)
  local o = getObjectByID(id)
  if not o then return nil end
  local ok, box = pcall(function() return o:getWorldBox() end)
  if not (ok and box) then return nil end
  local mn, mx = box.minExtents, box.maxExtents
  local best
  for _, x in ipairs({ mn.x, mx.x }) do
    for _, y in ipairs({ mn.y, mx.y }) do
      local back = -((vec3(x, y, p.z) - p):dot(d))
      if not best or back > best then best = back end
    end
  end
  return best
end

-- articulated unit: the fifth-wheel pin fwk2 against the box's front floor node tflo0c (m, change from the first
-- reading); a growing value is the hinge tearing
function SB.hingeStretch(e)
  if e.trailer or not e.id then return nil end
  if not e.hinge then
    local a, b = cidByName(e.id, 'fwk2'), cidByName(e.id, 'tflo0c')
    if not (a and b) then e.hinge = false; return nil end
    local pa, pb = nodePos(e.id, a), nodePos(e.id, b)
    if not (pa and pb) then return nil end
    e.hinge = { a = a, b = b, d0 = pa:distance(pb) }
  end
  if e.hinge == false then return nil end
  local pa, pb = nodePos(e.id, e.hinge.a), nodePos(e.id, e.hinge.b)
  if not (pa and pb) then return nil end
  return pa:distance(pb) - e.hinge.d0
end

-- kingpin minus fifth wheel in the tractor's frame: { forward, right, up } (m), to see why a pair does not latch
function SB.hitchVec(e)
  local a, b = nodePos(e.id, e.fw), nodePos(e.trailer, e.kp)
  local o = getObjectByID(e.id)
  if not (a and b and o) then return nil end
  local f, u = vec3(o:getDirectionVector()):normalized(), vec3(o:getDirectionVectorUp()):normalized()
  local r = f:cross(u)
  local d = b - a
  return { d:dot(f), d:dot(r), d:dot(u) }
end

function SB.hitchDist(e)
  local a, b = nodePos(e.id, e.fw), nodePos(e.trailer, e.kp)
  return a and b and a:distance(b) or -1
end

-- coupled = the engine's coupler link (core_vehicles.vehsCouplings, cleared on any detach: core/vehicles.lua:2717)
-- AND the kingpin within 0.15 m of the fifth wheel. trailerRespawn's registry (SB.registered) is kept apart: it is
-- not cleared when a coupler breaks with force (core/trailerRespawn.lua:148).
function SB.coupled(e)
  local ok, c = pcall(function() return core_vehicles.vehsCouplings[e.id][e.trailer] end)
  if not (ok and c) then return false end
  local d = SB.hitchDist(e)
  return d >= 0 and d < 0.15
end

function SB.registered(e)
  local ok, d = pcall(function() return core_trailerRespawn.getTrailerData()[e.id] end)
  return ok and type(d) == 'table' and d.trailerId == e.trailer or false
end

function SB.place(e)
  local offT = core_vehicles.vehsCouplerOffset[e.id]
  local offR = core_vehicles.vehsCouplerOffset[e.trailer]
  if not (offT and offR and e.fw and e.kp and offT[e.fw] and offR[e.kp]) then return false end
  spawn.placeTrailer(e.id, offT[e.fw], e.trailer, offR[e.kp], 'fifthwheel_v2')
  e.placedT = clock()
  e.places = (e.places or 0) + 1
  return true
end

-- one vehicle (and, for a pair, its trailer placed on the fifth wheel) at route arc length s, lane offset lat
function SB.spawnOne(kind, s, lat, a)
  a = a or {}
  local M = SB.MODELS[kind]
  local p, dir = SB.pose(s, lat or 0)
  if a.reverse then dir = dir * -1 end
  local z = groundZ(p.x, p.y, p.z) or p.z
  local t0 = clock()
  local id = spawnVeh(M.model, M.config, vec3(p.x, p.y, z + 0.3), dir, true)
  local e = { kind = kind, id = id, s = s, lat = lat or 0, spawnMs = (clock() - t0) * 1000, tag = a.tag }
  if not id then e.err = 'spawn failed'; return e end
  SB.veh[#SB.veh + 1] = e
  if M.trailer then
    local back = p - dir * 14
    local t1 = clock()
    e.trailer = spawnVeh(M.trailer.model, M.trailer.config, vec3(back.x, back.y, z + 0.5), dir, false)
    e.trailerSpawnMs = (clock() - t1) * 1000
    if not e.trailer then e.err = 'trailer spawn failed'; return e end
    SB.trailers[e.trailer] = e
    e.fw = couplerCid(id, 'fwk2', 'fifthwheel_v2')
    e.kp = couplerCid(e.trailer, 'kingp3', 'fifthwheel_v2')
    e.fwName, e.kpName = nodeName(id, e.fw), nodeName(e.trailer, e.kp)
    if a.beforeCouple then a.beforeCouple(e) end
    if not SB.place(e) then e.err = 'no coupler offsets (fw ' .. tostring(e.fw) .. ', kp ' .. tostring(e.kp) .. ')' end
  end
  if a.beforeCouple and not M.trailer then a.beforeCouple(e) end
  e.verify = SB.verifyRig(e)
  return e
end

local function park(e)
  local cmd = "ai.setMode('disabled'); input.event('parkingbrake', 1, 2); input.event('throttle', 0, 2)"
  pcall(function() getObjectByID(e.id):queueLuaCommand(cmd) end)
end

local function del(id)
  if not id then return end
  local o = getObjectByID(id)
  if o then pcall(function() o:delete() end) end
end

function SB.clearAll()
  if SB.toggles and SB.toggles.shadows and SB.toggle then SB.toggle({ shadows = true }) end
  SB.toggles = nil
  SB.readyLogged = false
  SB.chase = nil
  SB.track, SB.mon, SB.watch = {}, {}, {}
  for _, e in ipairs(SB.veh) do del(e.trailer); del(e.id) end
  for tid in pairs(SB.trailers) do del(tid) end
  SB.veh, SB.trailers = {}, {}
  if be and be.setPhysicsRunning then pcall(function() be:setPhysicsRunning(true) end) end
  return { ok = true }
end

-- N vehicles of one kind in the bench slots: every SLOT m along the road from s0, alternate lanes where the road is
-- wide enough. Same slots for every kind, so the kinds see the same road.
SB.SLOT = 55
function SB.benchSpawn(a)
  SB.clearAll()
  local out = { kind = a.kind, n = a.n, ids = {} }
  for k = 1, a.n or 0 do
    local s = SB.s0 + (k - 1) * SB.SLOT
    local _, _, _, rad = SB.pose(s, 0)
    local e = SB.spawnOne(a.kind, s, SB.laneLat(rad))
    out.ids[#out.ids + 1] = { id = e.id, trailer = e.trailer, err = e.err, ms = e.spawnMs, trMs = e.trailerSpawnMs,
      fw = e.fwName, kp = e.kpName, verify = e.verify }
    if e.err then out.err = e.err end
  end
  SB.spawnedT = clock()
  SB.out({ k = 'spawn', kind = a.kind, n = a.n, ids = out.ids, err = out.err })
  return out
end

-- poll target: every pair coupled (trailerRespawn registered it AND the kingpin is on the fifth wheel), or 10 s.
-- A pair not coupled after 3 s is placed once more. Never fails the poll itself: done with allCoupled false instead.
function SB.ready()
  local all, n, info = true, 0, {}
  for _, e in ipairs(SB.veh) do
    if e.trailer then
      n = n + 1
      local c, d = SB.coupled(e), SB.hitchDist(e)
      e.isCoupled, e.hitch = c, d
      if not c then
        all = false
        -- placed again (at most 3 times) when the kingpin is off the fifth wheel 3 s after a place (it often lands
        -- ~0.48 m off and the second place latches); the kingpin can also sit on the fifth wheel (< 0.2 m) with no
        -- coupler link because the auto-coupling window that placeTrailer opens closed first (run 20261207_010337,
        -- pair_2: hitch 0.108 m after two places): then that window is opened again every second
        local since = clock() - (e.placedT or 0)
        if (e.places or 0) < 3 and since > 3 and not (d >= 0 and d < 0.15) then
          SB.place(e)
        elseif d >= 0 and d < 0.2 and since > 1 and clock() - (e.recoupleT or 0) > 1 then
          e.recoupleT = clock()
          e.recouples = (e.recouples or 0) + 1
          pcall(function()
            getObjectByID(e.id):queueLuaCommand('beamstate.activateAutoCoupling("fifthwheel_v2")')
          end)
        end
      end
      info[#info + 1] = { id = e.id, coupled = c, registered = SB.registered(e), hitch = d, places = e.places,
        recouples = e.recouples, hv = SB.hitchVec(e) }
    end
  end
  local waited = clock() - (SB.spawnedT or clock())
  local done = all or waited > 15
  if done and not SB.readyLogged then
    SB.readyLogged = true
    SB.out({ k = 'coupled', pairs = n, allCoupled = all, waited = waited, info = info })
  end
  if not done then SB.readyLogged = false end
  return { done = done, allCoupled = all, pairs = n, waited = waited, info = info }
end

-- AI drives every bench vehicle along the fixed route (same path, same speed cap for every kind)
function SB.drive(a)
  a = a or {}
  local v = a.speed or 22.2
  -- the camera follows the convoy at a fixed offset (behind, right, up), so every kind stays in view the same way;
  -- with no vehicles a virtual convoy moves along the route at the speed cap (same scenery for the empty phases)
  SB.chase = { t0 = clock(), v = v, s = SB.s0 + 2 * SB.SLOT }
  for _, e in ipairs(SB.veh) do
    local i = idxAt(e.s)
    local cmd = string.format("ai.driveUsingPath({path = %s, avoidCars = 'on', driveInLane = 'on', routeSpeed = %f, "
      .. "routeSpeedMode = 'limit', aggression = 0.3})", pathFrom(i), v)
    pcall(function() getObjectByID(e.id):queueLuaCommand(cmd) end)
  end
  return { ok = true, n = #SB.veh, speed = v }
end

function SB.parkAll()
  for _, e in ipairs(SB.veh) do park(e) end
  return { ok = true }
end

function SB.pause(on)
  if type(on) == 'table' then on = on.on end
  pcall(function() be:setPhysicsRunning(not on) end)
  return { ok = true, running = be:getPhysicsRunning() }
end

-- ------------------------------------------------------------------ measured phases
local function chaseUpdate()
  local c = SB.chase
  if not c then return end
  local ss, n = 0, 0
  for _, e in ipairs(SB.veh) do
    local o = getObjectByID(e.id)
    if o then ss = ss + SB.project(vec3(o:getPosition())); n = n + 1 end
  end
  local s = n > 0 and ss / n or (SB.s0 + 2 * SB.SLOT + c.v * (clock() - c.t0))
  s = math.min(s, SB.route.len - 60)
  local p, dir = SB.pose(s, 0)
  local right = vec3(dir.y, -dir.x, 0)
  local camPos = SB.pose(math.max(0, s - 45), 0) + right * 12 + up * 14
  local q = quatFromDir((p - camPos):normalized(), up)
  core_camera.setPosRot(0, camPos.x, camPos.y, camPos.z, q.x, q.y, q.z, q.w)
  SB.cam = { pos = camPos, fwd = (p - camPos):normalized(), fov = 65, which = 'chase' }
end

local ph
-- trailer wheels: rolling speed (angular velocity x radius) against ground speed, and brake / parking brake inputs
-- (the stock dryvan's air brakes are fed by the tractor over fwk2: a trailer without air drags locked wheels)
local TRAILER_STATE = [[
local sum, n = 0, 0
for _, wd in pairs(wheels.wheelRotators or {}) do
  if wd.radius and wd.angularVelocity then sum = sum + math.abs(wd.angularVelocity * wd.radius); n = n + 1 end
end
local gs = obj:getVelocity():length()
local roll = n > 0 and sum / n or -1
local e = electrics.values or {}
obj:queueGameEngineLua(string.format('if __semiBench then __semiBench.onTrailer(%d,%.3f,%.3f,%.3f,%.3f) end',
  objectId, gs, roll, tonumber(e.parkingbrake) or -1, tonumber(e.brake) or -1))
]]

function SB.onTrailer(id, gs, roll, pbrake, brake)
  local d = SB.dyn
  if d and d.phase == 'event' and d.ev and d.e and d.e.trailer == id then
    -- brake test: does the trailer brake too (contrarian brake 5)? record only: the stock dryvan's air brakes and the
    -- light trailer's may not show in electrics.brake the same way
    local ev = d.ev
    ev.trlBrakeMax = math.max(ev.trlBrakeMax or -1, brake)
    if gs > 3 then
      ev.trlN = ev.trlN + 1
      if roll >= 0 and roll < 0.8 * gs then ev.trlLocked = ev.trlLocked + 1 end
    end
  end
  if not ph then return end
  ph.trl = ph.trl or { n = 0, locked = 0, pbrake = 0, brake = 0 }
  local t = ph.trl
  if gs > 3 then
    t.n = t.n + 1
    if roll >= 0 and roll < 0.8 * gs then t.locked = t.locked + 1 end
    if pbrake > 0.5 then t.pbrake = t.pbrake + 1 end
    if brake > 0.3 then t.brake = t.brake + 1 end
  end
end

function SB.phaseStart(a)
  flushFrames()
  -- an earlier phase's sampling must not carry over
  ph = { name = a.name, meta = a, t0 = clock(), rows = {}, speeds = {}, view = {}, lastV = 0,
    physRunning = be:getPhysicsRunning() }
  return { ok = true, name = a.name }
end

local function phaseFrame(dt, dtSim)
  local m = readMetrics()
  m.ms = dt * 1000
  -- BeamNG slows the simulation (dtSim < dtReal) when physics cannot keep up, instead of dropping frames
  m.sim = (dt > 0 and dtSim) and dtSim / dt or -1
  local row = ph.rows
  row[#row + 1] = m
  frameN = frameN + 1
  frameBuf[frameN] = jsonEncode(clean({ ph = ph.name, t = clock() - ph.t0, ms = m.ms, sim = m.sim, phys = m.phys, pvl = m.pvl,
    lua = m.lua, gc = m.gc, rend = m.rend, gpuW = m.gpuW, gpu = m.gpu, cpu = m.cpu, poly = m.poly, dc = m.dc,
    rendCpu = m.rendCpu, rMain = m.rMain, rShadow = m.rShadow, rRefl = m.rRefl, rMisc = m.rMisc, rPre = m.rPre,
    rOther = m.rOther }))
  -- physics per simulated second (contrarian bench-ab 7: physics ms per frame grows with the frame length)
  if m.phys >= 0 and dtSim and dtSim > 0 then ph.physSum = (ph.physSum or 0) + m.phys; ph.simSum = (ph.simSum or 0) + dtSim end
  if frameN >= 300 then flushFrames() end
  -- once a second: speeds of the bench vehicles, how many are in view of the fixed camera
  if clock() - ph.lastV >= 1 then
    ph.lastV = clock()
    local nv, nAct = 0, 0
    for _, e in ipairs(SB.veh) do
      local o = getObjectByID(e.id)
      if o then
        local vel = vec3(o:getVelocity())
        ph.speeds[#ph.speeds + 1] = vel:length()
        if o:getActive() then nAct = nAct + 1 end
        if inView(o) then nv = nv + 1 end
      end
    end
    ph.view[#ph.view + 1] = nv
    ph.nActive = nAct
    for _, e in ipairs(SB.veh) do
      local ot = e.trailer and getObjectByID(e.trailer)
      if ot then pcall(function() ot:queueLuaCommand(TRAILER_STATE) end) end
    end
  end
end

function SB.phaseEnd()
  if not ph then return { ok = false, err = 'no phase' } end
  local p = ph
  ph = nil
  flushFrames()
  local cols = {}
  for _, k in ipairs({ 'ms', 'sim', 'phys', 'pvl', 'lua', 'gc', 'rend', 'gpuW', 'gpu', 'cpu', 'poly', 'dc', 'spoly', 'ui',
      'rendCpu', 'rMain', 'rShadow', 'rRefl', 'rMisc', 'rPre', 'rOther', 'rPost' }) do
    local xs = {}
    for i, r in ipairs(p.rows) do xs[i] = r[k] end
    cols[k] = SB.stats(xs)
  end
  local coupledNow, hitchMax, regNow = 0, 0, 0
  for _, e in ipairs(SB.veh) do
    if e.trailer then
      if SB.coupled(e) then coupledNow = coupledNow + 1 end
      if SB.registered(e) then regNow = regNow + 1 end
      hitchMax = math.max(hitchMax, SB.hitchDist(e))
    end
  end
  local nPairs = 0
  for _, e in ipairs(SB.veh) do if e.trailer then nPairs = nPairs + 1 end end
  local rec = SB.out({ k = 'phase', name = p.name, meta = p.meta, dur = clock() - p.t0, frames = #p.rows,
    physRunning = p.physRunning, nVeh = #SB.veh, nPairs = nPairs, coupledAtEnd = coupledNow, registeredAtEnd = regNow,
    hitchMax = hitchMax,
    speed = SB.stats(p.speeds), inView = SB.stats(p.view), nActive = p.nActive, cols = cols, trailerWheels = p.trl,
    cam = SB.cam and SB.cam.which,
    physPerSimS = (p.simSum or 0) > 0 and p.physSum / p.simSum or nil, quick = SB.quick, toggles = SB.toggles })
  return { ok = true, name = rec.name, frames = rec.frames, ms = cols.ms, phys = cols.phys, coupledAtEnd = coupledNow,
    nPairs = nPairs }
end

-- ------------------------------------------------------------------ runtime dry van meshes (semi-proto-assets)
-- tools/semi_proto/semiassets.lua, sent by the suite as the global __semiAssets. op = 'install' | 'force' | 'cleanup'
-- | 'state' (which of its files exist). The written files are in the TEST user folder only.
function SB.assets(a)
  a = a or {}
  local A = rawget(_G, '__semiAssets')
  if not A then return { ok = false, err = 'semiassets not loaded' } end
  local r
  if a.op == 'cleanup' then r = A.cleanup()
  elseif a.op == 'install' or a.op == 'force' then r = A.install(nil, { force = a.op == 'force' })
  else r = { ok = true } end
  if a.want == 'copied' and r.ok and not r.copied then r.ok, r.err = false, 'expected a copy: ' .. tostring(r.reason) end
  if a.want == 'uptodate' and r.ok and r.copied then r.ok, r.err = false, 'copied again: ' .. tostring(r.reason) end
  local st = {}
  for _, p in ipairs({ A.DST_DAE, A.DST_MATS, A.STAMP }) do
    local ok, ex = pcall(function() return FS:fileExists(p) end)
    st[p] = ok and ex or false
  end
  r.files = st
  pcall(function() r.dstSize = FS:fileSize(A.DST_DAE) end)
  -- whatever the engine made next to it (compiled .cdae) in the user folder and in temp
  local extra = {}
  for _, dir in ipairs({ A.DST_DIR, '/temp' .. A.DST_DIR }) do
    pcall(function()
      for _, f in ipairs(FS:findFiles(dir, 'hwt_dryvan*', 0, false, false) or {}) do extra[#extra + 1] = f end
    end)
  end
  r.found = extra
  local okM, mat = pcall(function() return scenetree.findObject(A.target(A.SRC_MAT)) end)
  r.material = okM and mat ~= nil and (mat.getClassName and mat:getClassName() or true) or false
  r.sigOk = r.sig == nil or not tostring(r.sig):find('?', 1, true)
  SB.out({ k = 'assets', op = a.op, res = r })
  return r
end

-- the game log after a mark: lines holding `pat` (plain find), to see whether a spawn logged missing meshes
function SB.logMark()
  SB.markN = (SB.markN or 0) + 1
  local m = 'HWT_SEMI_MARK_' .. SB.markN .. '_END'
  pcall(function() log('I', 'semibench', m) end)
  SB.mark = m
  return { ok = true, mark = m }
end

function SB.logScan(a)
  a = a or {}
  local txt
  for _, p in ipairs({ '/beamng.log', 'beamng.log' }) do
    local ok, t = pcall(readFile, p)
    if ok and type(t) == 'string' and #t > 0 then txt = t; break end
  end
  if not txt then return { ok = false, err = 'cannot read beamng.log' } end
  local from = 1
  if SB.mark then
    local i = 1
    while true do
      local j = txt:find(SB.mark, i, true)
      if not j then break end
      from, i = j, j + 1
    end
  end
  local hits, n = {}, 0
  local pats = {}
  for x in (a.pat or 'hwt_dryvan_'):gmatch('[^,]+') do pats[#pats + 1] = x end
  for line in txt:sub(from):gmatch('[^\n]+') do
    for _, pt in ipairs(pats) do
      if line:find(pt, 1, true) then
        n = n + 1
        if #hits < 12 then hits[#hits + 1] = line:sub(1, 240) end
        break
      end
    end
  end
  local rec = SB.out({ k = 'logscan', mark = SB.mark, pat = a.pat, tag = a.tag, n = n, hits = hits, markFound = from > 1 })
  return { ok = true, n = n, hits = hits, markFound = rec.markFound, tag = a.tag }
end

-- ------------------------------------------------------------------ render CPU split (semi-proto-render)
-- 2026-12-07 day: what is the 0.15-0.19 ms render CPU per rig that no mesh cut removed? Toggles for the parked rigs of
-- a static phase, each recorded in the phase (SB.toggles):
--   hidden  o:setHidden(true): the vehicle is not drawn at all (physics and Lua as before): its whole render cost
--   alpha   o:setMeshAlpha(a, ''): every mesh at alpha a (0: are invisible meshes still submitted?)
--   shadows VariableRegistry '$pref::Shadows::disable' = 2 (as the Disabled shadow quality sets it), restored after
-- The phase columns split render by the engine's own sub-phases (rMain / rShadow / rRefl / rMisc / rPre / rOther).
function SB.toggle(a)
  a = a or {}
  local t = SB.toggles or {}
  if a.hidden ~= nil then
    for _, e in ipairs(SB.veh) do
      for _, id in ipairs({ e.id, e.trailer }) do
        local o = id and getObjectByID(id)
        if o then pcall(function() o:setHidden(a.hidden and true or false) end) end
      end
    end
    t.hidden = a.hidden and true or nil
  end
  if a.alpha ~= nil then
    for _, e in ipairs(SB.veh) do
      for _, id in ipairs({ e.id, e.trailer }) do
        local o = id and getObjectByID(id)
        if o then pcall(function() o:setMeshAlpha(a.alpha, '', false) end) end
      end
    end
    t.alpha = (a.alpha ~= 1) and a.alpha or nil
  end
  local shadowVar = '$pref::Shadows::disable'
  if a.shadows ~= nil then
    if SB.shadowWas == nil then
      local ok, v = pcall(function() return VariableRegistry.get(shadowVar) end)
      SB.shadowWas = ok and v or 0
    end
    pcall(function() VariableRegistry.set(shadowVar, a.shadows and SB.shadowWas or 2) end)
    t.shadows = (not a.shadows) and 'off' or nil
  end
  SB.toggles = next(t) and t or nil
  local now
  pcall(function() now = VariableRegistry.get(shadowVar) end)
  local ok = true
  if a.shadows ~= nil and tostring(now) ~= tostring(a.shadows and SB.shadowWas or 2) then ok = false end
  return { ok = ok, toggles = SB.toggles, shadowVar = now, shadowWas = SB.shadowWas, n = #SB.veh }
end

-- ------------------------------------------------------------------ (f) static row in view
function SB.staticSpawn(a)
  SB.clearAll()
  SB.staticS = SB.staticS or (SB.s0 + 600)
  local _, _, _, rad = SB.pose(SB.staticS, 0)
  local lat = math.min(1.8, (rad or 4) * 0.45)
  local out = { kind = a.kind, n = a.n or 5, ids = {} }
  for k = 1, (a.kind == 'none') and 0 or (a.n or 5) do
    local l = a.lane and SB.laneLat(rad, a.lane) or ((k % 2 == 0) and lat or -lat)
    local e = SB.spawnOne(a.kind, SB.staticS + (k - 1) * 26, l)
    out.ids[#out.ids + 1] = { id = e.id, trailer = e.trailer, err = e.err, verify = e.verify }
    if e.err then out.err = e.err end
  end
  SB.spawnedT = clock()
  SB.camAt('static')
  SB.out({ k = 'static_spawn', kind = a.kind, n = out.n, ids = out.ids, err = out.err })
  return out
end

-- ------------------------------------------------------------------ look screenshots (semi-proto-shots)
-- One parked rig of `kind` (staticSpawn, n = 1, rightmost lane) and a free camera at a car driver's eye height (1.3 m
-- above the ground under the camera), framed on the rig's own front and rear ends (world-box extents along its
-- heading), so rigs of different lengths get the same view:
--   rear0     dead behind in the same lane, 15 m from the rear end (the usual traffic view: lamps, underride bar)
--   rearclose 6 m behind the rear end, same lane (lamps hanging below the box)
--   rear34l   rear three-quarter from the lane to the left (the overtaking lane), 15 m back
--   rear34r   rear three-quarter from the right (the old 'side' / 'rear' views)
--   side      abeam from the left at 14 / 11 / 8 m (the first with a clear line of sight), whole rig
--   front     front three-quarter from the left, 12 m ahead
-- Each camera checks its line of sight to the rig (castRayStatic) and walks closer if it is blocked. The shot's
-- file name carries the run key, and a suffix when the rig is not what was asked (_BAD) or not coupled (_UNCOUPLED).
-- Contrarian shots 1-7, 9, 13, 14 (2026-12-07 day). Saved under <user folder>/screenshots/hwt_semi/.
local function rigExtents(e)
  local o = e and getObjectByID(e.id)
  if not o then return nil end
  local p = vec3(o:getPosition())
  local f = vec3(o:getDirectionVector()); f.z = 0; f = f:normalized()
  local function ext(id)
    local x = getObjectByID(id)
    local ok, box = pcall(function() return x:getWorldBox() end)
    if not (ok and box) then return nil end
    local mn, mx = box.minExtents, box.maxExtents
    local fw, bk
    for _, xx in ipairs({ mn.x, mx.x }) do
      for _, yy in ipairs({ mn.y, mx.y }) do
        local a = (vec3(xx, yy, p.z) - p):dot(f)
        fw = math.max(fw or a, a); bk = math.min(bk or a, a)
      end
    end
    return fw, bk
  end
  local fw, bk = ext(e.id)
  if e.trailer then
    -- the trailer's heading for the rear end (contrarian shots 14)
    local _, bk2 = ext(e.trailer)
    if bk2 then bk = math.min(bk or bk2, bk2) end
  end
  if not (fw and bk) then return nil end
  return { p = p, dir = f, front = p + f * fw, back = p + f * bk, len = fw - bk }
end

local function eyeAt(pt, zRef)
  local g = groundZ(pt.x, pt.y, zRef + 2)
  return vec3(pt.x, pt.y, (g or (zRef - 0.74)) + 1.3), g ~= nil
end

local function losClear(from, to)
  local d = to - from
  local L = d:length()
  local ok, hit = pcall(castRayStatic, from, d:normalized(), L)
  return not (ok and type(hit) == 'number' and hit < L - 1.0), ok and hit or nil
end

function SB.shotCam(a)
  local e = SB.veh[1]
  local x = rigExtents(e)
  if not x then return { ok = false, err = 'no rig' } end
  local dir, p = x.dir, x.p
  local left = vec3(-dir.y, dir.x, 0)
  local mid = (x.front + x.back) * 0.5
  local cands, tgt, fov
  local v = a.view
  if v == 'rear0' or v == 'rear' then
    cands = { x.back - dir * 15 }; tgt = x.back + up * 1.0; fov = 50
  elseif v == 'rearclose' or v == 'rearlit' then
    cands = { x.back - dir * 6 }; tgt = x.back + up * 0.9; fov = 60
  elseif v == 'rear34l' then
    cands = { x.back - dir * 14 + left * 7, x.back - dir * 14 + left * 5, x.back - dir * 14 + left * 3.5 }
    tgt = x.back + dir * 6 + up * 1.4; fov = 55
  elseif v == 'rear34r' then
    cands = { x.back - dir * 13 - left * 7, x.back - dir * 13 - left * 5, x.back - dir * 13 - left * 3 }
    tgt = x.back + dir * 6 + up * 1.4; fov = 55
  elseif v == 'side' then
    cands = { mid + left * 14, mid + left * 11, mid + left * 8 }
    tgt = mid + up * 1.6; fov = 80
  else -- front
    cands = { x.front + dir * 12 + left * 6, x.front + dir * 12 + left * 4, x.front + dir * 10 + left * 3 }
    tgt = x.front - dir * 5 + up * 1.6; fov = 55
  end
  local camPos, clear, groundOk, tried
  for i, c in ipairs(cands) do
    camPos, groundOk = eyeAt(c, p.z)
    clear = losClear(camPos, tgt)
    tried = i
    if clear then break end
  end
  local q = quatFromDir((tgt - camPos):normalized(), up)
  pcall(function() commands.setFreeCamera() end)
  core_camera.setPosRot(0, camPos.x, camPos.y, camPos.z, q.x, q.y, q.z, q.w)
  pcall(function() core_camera.setFOV(0, fov) end)
  pcall(function() core_camera.setSpeed(0) end)
  pcall(function() if not ui_visibility then extensions.load('ui_visibility') end; ui_visibility.set(false) end)
  -- what the picture is of: the wrong rig or an uncoupled pair is named so (contrarian shots 1, 2)
  local suffix = ''
  if e.err or (e.verify and e.verify.mismatch) then suffix = '_BAD'
  elseif e.trailer and not SB.coupled(e) then suffix = '_UNCOUPLED' end
  SB.shotSuffix = suffix
  local nearest = math.min(camPos:distance(x.back), camPos:distance(x.front), camPos:distance(mid))
  return { ok = true, view = v, dist = nearest, rigLen = x.len, los = clear, candidate = tried, groundOk = groundOk,
    eyeH = groundOk and 1.3 or nil, suffix = suffix, err = e.err, verify = e.verify, staticS = SB.staticS }
end

-- lamps on (low beams) and the service brake held, on every body of the parked rig (for 'rearlit')
function SB.shotLights(a)
  local on = a and a.on
  for _, e in ipairs(SB.veh) do
    for _, id in ipairs({ e.id, e.trailer }) do
      local o = id and getObjectByID(id)
      if o then
        pcall(function() o:queueLuaCommand(on and "electrics.setLightsState(1); input.event('brake', 1, 2)"
          or "electrics.setLightsState(0); input.event('brake', 0, 2)") end)
      end
    end
  end
  return { ok = true, on = on and true or false }
end

local function shotRel(name)
  local key = H and H.st and H.st.key or 'nokey'
  return 'screenshots/hwt_semi/' .. key .. '_' .. (name or 'shot') .. (SB.shotSuffix or '')
end

function SB.shot(a)
  local rel = shotRel(a.name)
  pcall(function() if not FS:directoryExists('screenshots/hwt_semi') then FS:directoryCreate('screenshots/hwt_semi', true) end end)
  pcall(function() if FS:fileExists(rel .. '.png') then FS:removeFile(rel .. '.png') end end)
  local okM, sm = pcall(require, 'screenshot')
  if okM and type(sm) == 'table' and sm.createScreenshotTracked then
    local ok, id = pcall(sm.createScreenshotTracked, { filename = rel, writeJPG = false, superSampling = 2 })
    return { ok = ok and id ~= nil and id ~= 0, file = rel .. '.png', id = tostring(id) }
  end
  local ok, err = pcall(function() createScreenshot(rel, 'png') end)
  return { ok = ok, file = rel .. '.png', err = not ok and tostring(err) or 'legacy' }
end

-- the shot's file exists (it is written asynchronously; contrarian shots 7)
function SB.shotCheck(a)
  local rel = shotRel(a.name) .. '.png'
  local ok, ex = pcall(function() return FS:fileExists(rel) end)
  return { done = ok and ex or false, file = rel }
end

function SB.uiShow()
  pcall(function() if ui_visibility then ui_visibility.set(true) end end)
  return { ok = true }
end

-- ------------------------------------------------------------------ (e) crash: a car at 100 km/h into a parked pair
-- Vehicle-side monitor (queued to each vehicle every MON_S): broken beams, node speed relative to the body, how far
-- the farthest node is from the origin against its first reading (a stretched / exploded vehicle), NaN.
SB.MON_S = 0.25
-- %s = whether to count broken beams this time (a beam pass is slow: every MON_S only)
local MON = [[
local doBeams = %s
local b, nb = -1, -1
if doBeams then
  b, nb = 0, 0
  for _, bm in pairs(v.data.beams) do nb = nb + 1; if obj:beamIsBroken(bm.cid) then b = b + 1 end end
end
local vel = obj:getVelocity()
local maxRel, nan, rs = 0, false, {}
for _, nd in pairs(v.data.nodes) do
  local p = obj:getNodePosition(nd.cid)
  if p.x ~= p.x or p.z ~= p.z then nan = true else rs[#rs + 1] = p:length() end
  local rel = (obj:getNodeVelocityVector(nd.cid) - vel):length()
  if rel ~= rel then nan = true elseif rel > maxRel then maxRel = rel end
end
table.sort(rs)
local r90 = rs[math.max(1, math.floor(#rs * 0.9))] or 0
local r0 = rawget(_G, '__sbR0')
if not r0 or r0 <= 0 then r0 = r90; rawset(_G, '__sbR0', r0) end
local dmg = beamstate and beamstate.damage or 0
if dmg ~= dmg then dmg = -1 end
obj:queueGameEngineLua(string.format('if __semiBench then __semiBench.onMon(%%d,%%d,%%d,%%.3f,%%.4f,%%s,%%.1f) end',
  objectId, b, nb, maxRel, r90 / math.max(0.01, r0), tostring(nan), dmg))
]]

function SB.onMon(id, broken, nBeams, maxRel, stretch, nan, dmg)
  local m = SB.mon[id]
  if not m then return end
  m.n = m.n + 1
  if broken >= 0 then
    if not m.broken0 then m.broken0 = broken end
    m.broken = broken
    m.nBeams = nBeams
  end
  m.maxRel = math.max(m.maxRel, maxRel)
  m.stretch = math.max(m.stretch, stretch)
  m.nan = m.nan or nan
  m.dmg = dmg
end

local function monUpdate()
  if not SB.monOn then return end
  -- every frame in the 3 s after the launch (short node-speed spikes), else every MON_S
  local fast = SB.crash and SB.crash.t0 and clock() - SB.crash.t0 < 3
  local beams = clock() - (SB.monT or 0) >= SB.MON_S
  if not (fast or beams) then return end
  if beams then SB.monT = clock() end
  local code = string.format(MON, beams and 'true' or 'false')
  for id in pairs(SB.mon) do
    local o = getObjectByID(id)
    if o then pcall(function() o:queueLuaCommand(code) end) end
  end
end

-- the pair parked on the first straight after s0 + 800, the car 30 m behind the trailer (rear) or 30 m ahead of the
-- tractor facing it (front), all on the centre line
-- the first straight from s0 + 800 on: heading change under tol over +-100 m. Tolerance 2 deg first, then 4 and 6
-- (run 20261207_011737: West Coast USA's fastest road has no 2 deg straight, so every crash read straight = false)
function SB.straightAt(from, tol)
  local r = SB.route
  for _, t in ipairs(tol and { tol } or { 2, 4, 6 }) do
    local c = math.cos(math.rad(t))
    for s = from, r.len - 150, 10 do
      local _, d1 = SB.pose(s - 100, 0)
      local _, d2 = SB.pose(s + 100, 0)
      local _, d3 = SB.pose(s, 0)
      if d1:dot(d2) > c and d1:dot(d3) > c then return s, t end
    end
  end
  return nil
end

function SB.crashSetup(a)
  SB.clearAll()
  local sStr, tol = SB.straightAt(SB.s0 + (a.sOff or 800))
  local s = sStr or (SB.s0 + 1200)
  local e = SB.spawnOne(a.kind or 'pair', s, 0)
  SB.crash = { mode = a.mode, kind = a.kind or 'pair', pair = e, s = s, straight = sStr ~= nil, straightTol = tol }
  -- the car on the route's centre line, 30 m behind the trailer ('rear') or 30 m ahead of the tractor ('front'),
  -- turned to face what it will hit (run 20261207_011737: placed along the trailer's own heading it started 17 deg
  -- off and hit something else after 0.23 s); spawned only now that the pair stands where placeTrailer put it
  -- (a one-vehicle articulated unit has no trailer: its own body is the target, front and rear)
  local tgt = getObjectByID((a.mode == 'front' or not e.trailer) and e.id or e.trailer)
  local c = { kind = 'car', s = s, lat = 0 }
  if tgt then
    local tp = vec3(tgt:getPosition())
    local ts = SB.project(tp)
    -- 30 m run-up: from 60 m the coasting car was down to 84 km/h at impact (run 20261207_012302)
    c.s = a.mode == 'front' and (ts + 30) or (ts - 30)
    if a.kind and a.mode ~= 'front' then
      -- semi-proto-crash: 30 m from the rear-most node of whatever it hits, the same run-up for every rig
      -- along the route's own direction (the rig stands on it facing forward; run 01:49: the trailer's direction
      -- vector gave a wrong rear end and the car started inside the box)
      local _, rd = SB.pose(ts, 0)
      local back = SB.rearMost(tgt:getId(), tp, rd)
      if back then c.s = ts - back - 30; SB.crash.runUp = 30; SB.crash.back = back end
    end
    local cp = SB.pose(c.s, 0)
    local cd = vec3(tp.x - cp.x, tp.y - cp.y, 0):normalized()
    local z = groundZ(cp.x, cp.y, cp.z) or cp.z
    -- not a safe spawn: safeSpawn may shift the car off the line it was aimed along
    c.id = spawnVeh(SB.MODELS.car.model, SB.MODELS.car.config, vec3(cp.x, cp.y, z + 0.3), cd, false)
    if c.id then SB.veh[#SB.veh + 1] = c else c.err = 'car spawn failed' end
  else
    c.err = 'no target'
  end
  SB.crash.car = c
  SB.spawnedT = clock()
  park(e)
  park(c)
  SB.mon = {}
  -- (not ipairs over { e.id, e.trailer, c.id }: a nil trailer ended the list and the car went unmonitored)
  for _, id in pairs({ e.id, e.trailer or false, c.id or false }) do
    if id then SB.mon[id] = { n = 0, maxRel = 0, stretch = 0, nan = false } end
  end
  SB.monOn = true
  SB.camAt('crash')
  -- the crash camera: beside the pair
  local p, dir = SB.pose(s - 10, 0)
  local right = vec3(dir.y, -dir.x, 0)
  local camPos = p + right * 25 + up * 6
  local q = quatFromDir((p - camPos):normalized(), up)
  core_camera.setPosRot(0, camPos.x, camPos.y, camPos.z, q.x, q.y, q.z, q.w)
  SB.cam = { pos = camPos, fwd = (p - camPos):normalized(), fov = 65, which = 'crash' }
  return { ok = true, pair = e.id, trailer = e.trailer, car = c.id, err = e.err or c.err }
end

-- the car is launched at 100 km/h (thrusters, as traffic's respawn boost does: gameplay/traffic/vehicle.lua:686);
-- the pair stays parked. Frame times of the window are recorded as phase 'crash_<mode>'.
function SB.crashLaunch(a)
  local cr = SB.crash
  if not cr then return { ok = false, err = 'no crash setup' } end
  cr.before = {}
  for id, m in pairs(SB.mon) do cr.before[id] = { broken = m.broken, maxRel = m.maxRel, stretch = m.stretch } end
  for _, m in pairs(SB.mon) do m.maxRel, m.stretch = 0, 0 end
  cr.coupledBefore = SB.coupled(cr.pair)
  cr.hitchBefore = SB.hitchDist(cr.pair)
  local v = (a and a.kmh or 100) / 3.6
  -- aim error: the car's heading against the line to the middle of what it should hit (recorded, not corrected)
  local car = getObjectByID(cr.car.id)
  local tgt = getObjectByID((cr.mode == 'front' or not cr.pair.trailer) and cr.pair.id or cr.pair.trailer)
  if car and tgt then
    local cp, tp = vec3(car:getPosition()), vec3(tgt:getPosition())
    local d = vec3(tp.x - cp.x, tp.y - cp.y, 0):normalized()
    cr.aimErr = math.deg(math.acos(math.max(-1, math.min(1, d:dot(vec3(car:getDirectionVector()):normalized())))))
  end
  local cmd = string.format("ai.setMode('disabled'); input.event('parkingbrake', 0, 2); input.event('throttle', 0, 2); "
    .. "thrusters.applyVelocity(obj:getDirectionVector() * %f, 0.25)", v)
  getObjectByID(cr.car.id):queueLuaCommand(cmd)
  cr.t0 = clock()
  cr.carSpeeds, cr.hitch, cr.coupledSeen = {}, 0, true
  SB.phaseStart({ name = 'crash_' .. cr.mode, kind = 'crash' })
  return { ok = true, kmh = v * 3.6 }
end

local function crashUpdate()
  local cr = SB.crash
  if not (cr and cr.t0 and not cr.done) then return end
  local o = getObjectByID(cr.car.id)
  if o then cr.carSpeeds[#cr.carSpeeds + 1] = { clock() - cr.t0, vec3(o:getVelocity()):length() } end
  if cr.pair.trailer then
    cr.hitch = math.max(cr.hitch, SB.hitchDist(cr.pair))
    if not SB.coupled(cr.pair) then cr.coupledSeen = false end
  else
    local hs = SB.hingeStretch(cr.pair)
    if hs then cr.hingeMax = math.max(cr.hingeMax or 0, math.abs(hs)) end
  end
end

-- after the window: impact speed = highest car speed before its first drop of > 5 m/s within 0.2 s
function SB.crashEnd()
  local cr = SB.crash
  if not cr then return { ok = false, err = 'no crash' } end
  cr.done = true
  local frames = SB.phaseEnd()
  local impact, tImpact
  local sp = cr.carSpeeds
  for i = 2, #sp do
    local j = i
    while j <= #sp and sp[j][1] - sp[i - 1][1] < 0.2 do j = j + 1 end
    if j <= #sp and sp[i - 1][2] - sp[math.min(j, #sp)][2] > 5 then impact, tImpact = sp[i - 1][2], sp[i - 1][1]; break end
  end
  local vs = {}
  local function name(id)
    if id == cr.pair.id then return 'tractor' elseif id == cr.pair.trailer then return 'trailer' else return 'car' end
  end
  local exploded = false
  for id, m in pairs(SB.mon) do
    local b0 = cr.before[id] and cr.before[id].broken or m.broken0 or 0
    local x = { samples = m.n, brokenNew = (m.broken or 0) - b0, beams = m.nBeams, maxNodeRelSpeed = m.maxRel,
      stretchMax = m.stretch, nan = m.nan, damage = m.dmg }
    -- explosion: any NaN, a node faster than 150 m/s relative to its body, or the 90th-percentile node distance from
    -- the origin 1.5x its value at rest (a torn-off part alone does not move the 90th percentile)
    x.exploded = m.nan or m.maxRel > 150 or m.stretch > 1.5
    exploded = exploded or x.exploded
    vs[name(id)] = x
  end
  SB.monOn = false
  -- valid: the car hit at 85 km/h or more on a straight, aimed within 5 deg (else the numbers say nothing about a 100 km/h hit)
  local valid = impact ~= nil and impact * 3.6 >= 85 and cr.straight and (cr.aimErr or 99) < 5
  local rec = SB.out({ k = 'crash', mode = cr.mode, kind = cr.kind, impactKmh = impact and impact * 3.6, tImpact = tImpact,
    valid = valid, straight = cr.straight, straightTol = cr.straightTol, aimErrDeg = cr.aimErr, registeredAfter = SB.registered(cr.pair),
    vehicles = vs, exploded = exploded, coupledBefore = cr.coupledBefore, coupledAfter = SB.coupled(cr.pair),
    coupledThroughout = cr.pair.trailer and cr.coupledSeen or nil, hingeStretchMax = cr.hingeMax,
    runUp = cr.runUp, back = cr.back, carS = cr.car and cr.car.s, verify = cr.pair.verify, hitchBefore = cr.hitchBefore, hitchMax = cr.hitch,
    frameMs = frames and frames.ms })
  return { ok = true, valid = valid, impactKmh = rec.impactKmh, exploded = exploded, coupledAfter = rec.coupledAfter,
    hingeStretchMax = cr.hingeMax,
    vehicles = vs }
end

-- ------------------------------------------------------------------ (2) trailer spike
-- wheel hubs of a vehicle (cid pairs from the jbeam wheels); world points of both hub nodes
local function wheelNodes(id)
  local ok, ws = pcall(function() return core_vehicle_manager.getVehicleData(id).vdata.wheels end)
  local out = {}
  if ok and type(ws) == 'table' then
    for _, w in pairs(ws) do
      if type(w) == 'table' and w.node1 and w.node2 then out[#out + 1] = { w.node1, w.node2, name = w.name } end
    end
  end
  return out
end

-- how far outside the road edge a point is (m; negative = on the road): distance to the nearest graph edge minus
-- that edge's half width (radius) at the closest point
local function roadMargin(p)
  local ok, n1, n2, dist = pcall(map.findClosestRoad, p, 60)
  if not (ok and n1 and n2) then return 99 end
  local nodes = map.getMap().nodes
  local a, b = nodes[n1], nodes[n2]
  local ab = b.pos - a.pos
  local f = math.max(0, math.min(1, (p - a.pos):dot(ab) / math.max(1e-6, ab:squaredLength())))
  local r = (a.radius or 4) + ((b.radius or 4) - (a.radius or 4)) * f
  return dist - r
end
SB.roadMargin = roadMargin

-- per vehicle: each wheel's margin past the edge of a route (r given: the route's own carriageway, |lateral| minus its
-- half width; else the nearest graph edge, findClosestRoad), worst of its two hub nodes; and the mean lateral offset
-- of all its hubs (off-tracking = trailer's minus tractor's)
local function wheelMargins(id, wn, r, sNear)
  local worst, ms, latSum, latN = -99, {}, 0, 0
  for _, w in ipairs(wn) do
    local m = -99
    for _, cid in ipairs({ w[1], w[2] }) do
      local p = nodePos(id, cid)
      if p then
        if r then
          local _, lat, rad = SB.project(p, r, sNear)
          m = math.max(m, math.abs(lat) - rad)
          latSum, latN = latSum + lat, latN + 1
        else
          m = math.max(m, roadMargin(p))
        end
      end
    end
    ms[#ms + 1] = m
    if m > worst then worst = m end
  end
  return worst, ms, latN > 0 and latSum / latN or nil
end

local function groundGaps(id, wn)
  local gaps = {}
  for _, w in ipairs(wn) do
    local a = nodePos(id, w[1])
    if a then
      local g = groundZ(a.x, a.y, a.z)
      gaps[#gaps + 1] = g and (a.z - g) or 99
    end
  end
  return SB.stats(gaps), gaps
end

-- other vehicles whose world box holds one of the trailer's wheel hubs (crude overlap test)
local function overlaps(e, wn)
  local hits = {}
  for _, v in ipairs(getAllVehicles()) do
    local vid = v:getId()
    if vid ~= e.id and vid ~= e.trailer and v:getActive() then
      local ok, box = pcall(function() return v:getWorldBox() end)
      if ok and box then
        for _, w in ipairs(wn) do
          local p = nodePos(e.trailer, w[1])
          if p and p.x > box.minExtents.x and p.x < box.maxExtents.x and p.y > box.minExtents.y
              and p.y < box.maxExtents.y and p.z > box.minExtents.z and p.z < box.maxExtents.z then
            hits[#hits + 1] = vid
            break
          end
        end
      end
    end
  end
  return hits
end

-- clearance of a placed trailer (called once coupled): wheel road margins, wheel ground gaps, overlaps, and how far
-- its rear axle is from the tractor (traffic clears 15 m round the tractor only: trafficUtils.lua:428, 495)
function SB.clearance(e, label)
  e.twn = e.twn or wheelNodes(e.trailer)
  local worst, ms = wheelMargins(e.trailer, e.twn, SB.route)
  local gap = groundGaps(e.trailer, e.twn)
  local o = getObjectByID(e.id)
  local far = 0
  if o then
    local tp = vec3(o:getPosition())
    for _, w in ipairs(e.twn) do
      local p = nodePos(e.trailer, w[1])
      if p then far = math.max(far, p:distance(tp)) end
    end
  end
  local _, dir, _, rad = SB.pose(e.s, 0)
  return SB.out({ k = 'clearance', label = label, id = e.id, trailer = e.trailer, s = e.s, roadRadius = rad,
    wheels = #e.twn, worstWheelMargin = worst, wheelMargins = ms, groundGap = gap, laneLat = e.lat,
    overlaps = overlaps(e, e.twn), rearAxleFromTractor = far, coupled = SB.coupled(e), hitch = SB.hitchDist(e),
    dir = { dir.x, dir.y } })
end

function SB.clearanceOf(a)
  local e = a.which == 'B' and SB.B or SB.A
  local c = SB.clearance(e, a.which == 'B' and 'B_bend' or 'A_start')
  return { worst = c.worstWheelMargin, gap = c.groundGap, overlaps = #c.overlaps, coupled = c.coupled,
    bendDeg = e.bendDeg }
end

-- the route's sharpest bend: largest heading change over ~60 m
local function sharpestBend(r, from, to)
  local best, bestS = -1, nil
  for i = 2, #r.names - 1 do
    if r.s[i] > from and r.s[i] < to then
      local j = i
      while j < #r.names and r.s[j] - r.s[i] < 60 do j = j + 1 end
      local d1 = r.pos[math.min(#r.pos, i + 1)] - r.pos[i]
      local d2 = r.pos[j] - r.pos[math.max(1, j - 1)]
      d1.z, d2.z = 0, 0
      local ang = math.acos(math.max(-1, math.min(1, d1:normalized():dot(d2:normalized()))))
      if ang > best then best, bestS = ang, r.s[i] end
    end
  end
  return bestS, best
end

-- spike route: the bench route up to the first ramp at least 700 m on, then the ramp for 600 m
function SB.spikeRoute()
  local r = SB.route
  local m = map.getMap().nodes
  for _, rp in ipairs(r.ramps) do
    if r.s[rp.i] >= SB.s0 + 700 then
      local names = {}
      for k = 1, rp.i do names[k] = r.names[k] end
      local rest = walk(m, rp.from, rp.to, 600, 400)
      for k = 2, #rest do names[#names + 1] = rest[k] end
      local pr = polyline(m, names)
      pr.rampAt = r.s[rp.i]
      pr.rampSpeed = rp.speed
      SB.spike = { route = pr, rampAt = pr.rampAt }
      return { ok = true, len = pr.len, rampAt = pr.rampAt, rampSpeed = rp.speed, nodes = #names }
    end
  end
  SB.spike = { route = r, rampAt = nil }
  return { ok = true, noRamp = true, len = r.len }
end

-- pair A at the start, in a lane centre (drives the spike route). Pair B comes later (spikeBend), after A's drive.
function SB.spikeSetup()
  SB.clearAll()
  local sr = SB.spikeRoute()
  local _, _, _, rad = SB.pose(SB.s0, 0)
  local A = SB.spawnOne('pair', SB.s0, SB.laneLat(rad), { tag = 'A' })
  SB.spawnedT = clock()
  SB.A = A
  SB.camAt('bench')
  SB.out({ k = 'spike_setup', route = sr, A = { id = A.id, trailer = A.trailer, err = A.err } })
  return { ok = true, route = sr, A = A.id, err = A.err }
end

-- pair B placed on the route's sharpest bend, rightmost lane centre (placeTrailer puts the trailer straight behind)
function SB.spikeBend()
  if SB.A then del(SB.A.trailer); del(SB.A.id) end
  SB.veh, SB.trailers, SB.readyLogged = {}, {}, false
  local bendS, bendAng = sharpestBend(SB.route, SB.s0 + 300, SB.route.len - 200)
  local s = bendS or (SB.s0 + 900)
  local _, _, _, rad = SB.pose(s, 0)
  local B = SB.spawnOne('pair', s, SB.laneLat(rad, 1), { tag = 'B' })
  B.bendDeg = bendAng and math.deg(bendAng)
  SB.spawnedT = clock()
  SB.B = B
  park(B)
  SB.out({ k = 'spike_bend', B = { id = B.id, trailer = B.trailer, s = B.s, bendDeg = B.bendDeg, err = B.err } })
  return { ok = true, B = B.id, bendDeg = B.bendDeg, err = B.err }
end

-- AI drive of pair A along the spike route; tracked at 10 Hz until the end of the route or max_s
function SB.spikeDrive(a)
  local A = SB.A
  local pr = SB.spike.route
  local cmd = string.format("ai.driveUsingPath({path = %s, avoidCars = 'on', driveInLane = 'on', routeSpeed = %f, "
    .. "routeSpeedMode = 'limit', aggression = 0.3})", pathFrom(idxAt(A.s, pr) + 1, pr, 2000), (a and a.speed) or 25)
  getObjectByID(A.id):queueLuaCommand(cmd)
  A.wn = wheelNodes(A.id)
  A.twn = A.twn or wheelNodes(A.trailer)
  SB.track = { { e = A, t0 = clock(), lastT = 0, rows = {} } }
  return { ok = true, wheels = #A.wn, trailerWheels = #A.twn }
end

local function nearestS(r, p)
  local best, bs = nil, 0
  for i = 1, #r.pos do
    local d = (r.pos[i] - p):squaredLength()
    if not best or d < best then best, bs = d, r.s[i] end
  end
  return bs, math.sqrt(best or 0)
end

local function trackUpdate()
  for _, tr in ipairs(SB.track) do
    if clock() - tr.lastT >= 0.1 then
      tr.lastT = clock()
      local e = tr.e
      local o, ot = getObjectByID(e.id), getObjectByID(e.trailer)
      if o and ot then
        local p = vec3(o:getPosition())
        local s, off = SB.project(p, SB.spike.route)
        off = math.abs(off)
        local dT = vec3(o:getDirectionVector()); dT.z = 0
        local dR = vec3(ot:getDirectionVector()); dR.z = 0
        local art = math.deg(math.acos(math.max(-1, math.min(1, dT:normalized():dot(dR:normalized())))))
        local tw, _, tlat = wheelMargins(e.id, e.wn, SB.spike.route)
        local rw, _, rlat = wheelMargins(e.trailer, e.twn, SB.spike.route)
        tr.rows[#tr.rows + 1] = { t = clock() - tr.t0, s = s, off = off, v = vec3(o:getVelocity()):length(),
          offTrack = (tlat and rlat) and (rlat - tlat) or nil,
          vr = vec3(ot:getVelocity()):length(), hitch = SB.hitchDist(e), coupled = SB.coupled(e), art = art,
          tw = tw, rw = rw, ramp = SB.spike.rampAt and s > SB.spike.rampAt or false }
        tr.endS = s
      end
    end
  end
end

-- poll target: done when A is within 40 m of the route end, or stopped for 15 s after 20 s, or a.max_s
function SB.spikeStatus(a)
  local tr = SB.track[1]
  if not tr then return { done = true, err = 'not tracking' } end
  local rows = tr.rows
  local last = rows[#rows]
  local t = clock() - tr.t0
  local stopped = 0
  for i = #rows, 1, -1 do
    if rows[i].v < 0.5 then stopped = stopped + 0.1 else break end
  end
  local atEnd = last and last.s > SB.spike.route.len - 40
  local done = atEnd or (t > 20 and stopped > 15) or t > ((a and (a.max_s_lua or a.max_s)) or 240)
  return { done = done, t = t, s = last and last.s, v = last and last.v, atEnd = atEnd, stopped = stopped }
end

function SB.spikeSummary()
  local tr = SB.track[1]
  if not tr then return { ok = false } end
  SB.track = {}
  local out = { k = 'spike_drive', samples = #tr.rows, rampAt = SB.spike.rampAt, routeLen = SB.spike.route.len,
    endS = tr.endS, sections = {} }
  local secs = { freeway = {}, ramp = {} }
  for _, r in ipairs(tr.rows) do
    if r.t > 3 then local sec = r.ramp and secs.ramp or secs.freeway; sec[#sec + 1] = r end
  end
  for name, rows in pairs(secs) do
    local tOff, tOff1, rOff, rOff1, decoupled = 0, 0, 0, 0, 0
    local tws, rws, arts, vs, hitches, offs, ots = {}, {}, {}, {}, {}, {}, {}
    for _, r in ipairs(rows) do
      if r.tw > 0 then tOff = tOff + 1 end
      if r.tw > 1 then tOff1 = tOff1 + 1 end
      if r.rw > 0 then rOff = rOff + 1 end
      if r.rw > 1 then rOff1 = rOff1 + 1 end
      if not r.coupled then decoupled = decoupled + 1 end
      tws[#tws + 1] = r.tw + 100; rws[#rws + 1] = r.rw + 100   -- (stats skips negatives: shifted by 100)
      arts[#arts + 1] = r.art; vs[#vs + 1] = r.v; hitches[#hitches + 1] = r.hitch; offs[#offs + 1] = r.off
      if r.offTrack then ots[#ots + 1] = math.abs(r.offTrack) end
    end
    local function unshift(st)
      for _, k in ipairs({ 'mean', 'p50', 'p95', 'p99', 'max' }) do if st[k] then st[k] = st[k] - 100 end end
      return st
    end
    out.sections[name] = { samples = #rows, tractorWheelOff = tOff, tractorWheelOff1m = tOff1, trailerWheelOff = rOff,
      trailerWheelOff1m = rOff1, decoupledSamples = decoupled, tractorWorst = unshift(SB.stats(tws)),
      trailerWorst = unshift(SB.stats(rws)), articulationDeg = SB.stats(arts), speed = SB.stats(vs),
      hitch = SB.stats(hitches), offRoute = SB.stats(offs), offTrackAbs = SB.stats(ots) }
  end
  SB.out(out)
  -- the 10 Hz trace for the report (one line)
  local f = H.openAny(runPath('semi_track.jsonl'), 'a')
  if f then
    for _, r in ipairs(tr.rows) do f:write(jsonEncode(clean(r)), '\n') end
    f:close()
  end
  return { ok = true, sections = out.sections, endS = out.endS }
end

-- reset / teleport of a coupled pair: does the trailer come back onto the fifth wheel? (trailerRespawn re-places it on
-- onVehicleResetted, core/trailerRespawn.lua:202-210, marked "TODO: Remove this when trailer respawn is disabled")
function SB.resetStart(a)
  local e = SB.B
  if not e then return { ok = false, err = 'no pair B' } end
  local o = getObjectByID(e.id)
  e.resetMode = a.mode
  e.resetT = clock()
  e.trBefore = vec3(getObjectByID(e.trailer):getPosition())
  e.tBefore = vec3(o:getPosition())
  if a.mode == 'reset' then
    o:queueLuaCommand('obj:requestReset(RESET_PHYSICS)')
  else
    -- teleport 150 m on along the route, the way traffic's non-strict respawn moves a car (spawn.safeTeleport)
    local p, dir = SB.pose(math.min(SB.route.len - 60, e.s + 150), 0)
    local z = groundZ(p.x, p.y, p.z) or p.z
    spawn.safeTeleport(o, vec3(p.x, p.y, z + 0.3), quatFromDir(dir, up), true, nil, false)
    e.s = math.min(SB.route.len - 60, e.s + 150)
  end
  return { ok = true, mode = a.mode }
end

function SB.resetCheck()
  local e = SB.B
  local tr = getObjectByID(e.trailer)
  local moved = tr and vec3(tr:getPosition()):distance(e.trBefore) or -1
  local o = getObjectByID(e.id)
  local tMoved = o and vec3(o:getPosition()):distance(e.tBefore) or -1
  local sep = (o and tr) and vec3(o:getPosition()):distance(vec3(tr:getPosition())) or -1
  local upz = tr and vec3(tr:getDirectionVectorUp()).z or -1
  e.twn = e.twn or wheelNodes(e.trailer)
  local gap = groundGaps(e.trailer, e.twn)
  return SB.out({ k = 'reset', mode = e.resetMode, after = clock() - e.resetT, coupled = SB.coupled(e),
    hitch = SB.hitchDist(e), trailerMoved = moved, tractorMoved = tMoved, tractorTrailerDist = sep,
    registered = SB.registered(e), trailerUpZ = upz, groundGap = gap,
    trailerActive = tr and tr:getActive() or false })
end

-- traffic: T1 coupled before it joins traffic (hasTrailer expected true), T2 joins traffic first and is coupled
-- after (hasTrailer expected false: gameplay/traffic/vehicle.lua:66-68). Respawn is the game's own: the camera (the
-- traffic focus) goes far away, traffic respawns them near it.
function SB.trafficSetup(a)
  SB.clearAll()
  extensions.load('gameplay_traffic')
  pcall(function() gameplay_traffic.setTrafficVars({ aiMode = 'traffic', enableRespawn = true, spawnValue = a.spawnValue or 3 }) end)
  pcall(function() gameplay_traffic.setActiveAmount(10) end)
  local T1 = SB.spawnOne('pair', SB.s0, 0, { tag = 'T1' })
  local T2 = SB.spawnOne('pair', SB.s0 + 2 * SB.SLOT, 0, { tag = 'T2', beforeCouple = function(e)
    gameplay_traffic.activate({ e.id })
    e.activatedBeforeCouple = true
    -- held still until its trailer latches (traffic AI would drive off before the 0.08 m catch)
    park(e)
  end })
  -- control: a bobtail in traffic (respawns with no trailer of its own blocking it)
  local T3 = SB.spawnOne('bobtail', SB.s0 + 4 * SB.SLOT, 0, { tag = 'T3' })
  SB.T1, SB.T2, SB.T3 = T1, T2, T3
  SB.spawnedT = clock()
  return { ok = true, T1 = T1.id, T2 = T2.id, err = T1.err or T2.err }
end

function SB.trafficJoin()
  gameplay_traffic.activate({ SB.T1.id, SB.T3.id })
  local td = gameplay_traffic.getTrafficData()
  pcall(function() td[SB.T2.id]:setAiMode('traffic') end)   -- T2 released (it was parked until coupled)
  local rec = { k = 'traffic_join' }
  for _, e in ipairs({ SB.T1, SB.T2, SB.T3 }) do
    local t = td[e.id]
    rec[e.tag] = { id = e.id, inTraffic = t ~= nil, hasTrailer = t and t.hasTrailer or false,
      coupled = e.trailer and SB.coupled(e) or nil, registered = e.trailer and SB.registered(e) or nil,
      activatedBeforeCouple = e.activatedBeforeCouple or false, respawnCount = t and t.respawnCount }
    e.lastRespawn = t and t.respawnCount or 0
  end
  rec.state = gameplay_traffic.getState and gameplay_traffic.getState()
  -- each pair's trailer as the game sees it: is it in traffic too? (it should not be)
  rec.trailersInTraffic = (td[SB.T1.trailer] ~= nil) or (td[SB.T2.trailer] ~= nil)
  SB.out(rec)
  SB.watch = { SB.T1, SB.T2, SB.T3 }
  pcall(function() gameplay_traffic.setFocus('camera') end)
  return rec
end

-- nil without a trailer, else true / false
local function ifTrailer(e, v)
  if not e.trailer then return nil end
  return v and true or false
end

-- every frame: a respawn (respawnCount changes) starts a 6 s follow of tractor + trailer
local function watchUpdate()
  if not gameplay_traffic or #SB.watch == 0 then return end
  local td = gameplay_traffic.getTrafficData()
  for _, e in ipairs(SB.watch) do
    local t = td[e.id]
    local o, ot = getObjectByID(e.id), e.trailer and getObjectByID(e.trailer)
    if t and o and (t.respawnCount or 0) ~= e.lastRespawn and not e.follow then
      e.lastRespawn = t.respawnCount
      e.follow = { t0 = clock(), rows = {}, hasTrailer = t.hasTrailer, pos0 = vec3(o:getPosition()) }
    end
    local f = e.follow
    if f and o then
      local dt = clock() - f.t0
      local fwd = vec3(o:getDirectionVector())
      f.rows[#f.rows + 1] = { t = dt, v = vec3(o:getVelocity()):dot(fwd),
        vr = ot and vec3(ot:getVelocity()):length() or -1, hitch = e.trailer and SB.hitchDist(e) or -1,
        coupled = e.trailer and SB.coupled(e) or false, trActive = ot and ot:getActive() or false }
      if dt > 6 then
        -- the frames of the respawn teleport itself report the jump as a velocity (run 20261207_011826: 152071
        -- m/s): speeds over 80 m/s are left out (as checkers._physical does), and hitchMax only counts from 0.5 s
        local vmax, vmin, hitchMax, h05, h2, h6 = -99, 99, 0, nil, nil, nil
        local v05, v1, v2, v6, coupledAll = nil, nil, nil, nil, true
        for _, r in ipairs(f.rows) do
          local phys = math.abs(r.v) <= 80
          if r.t <= 1.5 and phys then vmax = math.max(vmax, r.v); vmin = math.min(vmin, r.v) end
          if r.t >= 0.5 then hitchMax = math.max(hitchMax, r.hitch) end
          if r.t >= 0.5 and e.trailer and not r.coupled then coupledAll = false end
          if not h05 and r.t >= 0.5 then h05 = r.hitch end
          if not h2 and r.t >= 2 then h2 = r.hitch end
          if phys then
            if not v05 and r.t >= 0.5 then v05 = r.v end
            if not v1 and r.t >= 1 then v1 = r.v end
            if not v2 and r.t >= 2 then v2 = r.v end
            v6 = r.v
          end
          h6 = r.hitch
        end
        if vmax == -99 then vmax, vmin = nil, nil end
        local worst, gap, ovl = nil, nil, nil
        if e.trailer then
          e.twn = e.twn or wheelNodes(e.trailer)
          worst = wheelMargins(e.trailer, e.twn)
          gap = groundGaps(e.trailer, e.twn)
          ovl = overlaps(e, e.twn)
        end
        SB.out({ k = 'respawn', tag = e.tag, id = e.id, n = e.lastRespawn, hasTrailer = f.hasTrailer,
          forced = e.forced or false,
          speedMax1s = vmax, speedMin1s = vmin, hitchAt05 = h05, hitchAt2 = h2, hitchAt6 = h6, hitchMax = hitchMax,
          speedAt05 = v05, speedAt1 = v1, speedAt2 = v2, speedAt6 = v6,
          -- `x and false or nil` is nil: a decoupled trailer read as "no trailer" (run 20261207_011826, T2)
          coupledAt6 = ifTrailer(e, SB.coupled(e)), coupledFrom05 = ifTrailer(e, coupledAll),
          registeredAt6 = ifTrailer(e, SB.registered(e)),
          trailerActive = ot and ot:getActive() or false,
          trailerWheelMargin = worst, trailerGroundGap = gap, overlaps = ovl,
          movedFrom = f.pos0:distance(vec3(o:getPosition())) })
        e.respawns = (e.respawns or 0) + 1
        e.follow = nil
      end
    end
  end
end

function SB.respawnStatus(a)
  SB.respawnT0 = SB.respawnT0 or clock()
  local n = 0
  for _, e in ipairs(SB.watch) do n = n + ((e.respawns or 0) >= (a and a.want or 1) and 1 or 0) end
  local td = gameplay_traffic.getTrafficData()
  local st = {}
  for _, e in ipairs(SB.watch) do
    local t = td[e.id]
    -- why a vehicle does not respawn: traffic/vehicle.lua:448-460 (finalRadius < focusDist, then no non-traffic
    -- vehicle's ahead point within innerRadius: the pair's own trailer is such a vehicle)
    local blocker
    if t and t.pos then
      for _, v in ipairs(getAllVehicles()) do
        local vid = v:getId()
        local mo = map.objects[vid]
        if not v.isTraffic and not v.isParked and mo and vid ~= e.id then
          local radius = tonumber(v:getDynDataFieldbyName('trafficClearRadius', 0)) or (t.respawn and t.respawn.innerRadius) or 50
          local ok, ap = pcall(gameplay_traffic_trafficUtils.getAheadPos, mo.pos, mo.dirVec, radius * 0.5, true)
          if ok and ap and t.pos:squaredDistance(ap) < radius * radius then blocker = vid; break end
        end
      end
    end
    st[#st + 1] = { tag = e.tag, respawns = e.respawns or 0, state = t and t.state, focusDist = t and t.focusDist,
      activeRadius = t and t.respawn and t.respawn.activeRadius, finalRadius = t and t.respawn and t.respawn.finalRadius,
      innerRadius = t and t.respawn and t.respawn.innerRadius, blockedBy = blocker,
      blockedByOwnTrailer = blocker ~= nil and blocker == e.trailer, forced = e.forced or false,
      active = getObjectByID(e.id) and getObjectByID(e.id):getActive() or false }
  end
  SB.lastRespawnSt = st
  -- never fails the poll: gives up after a.max_s (the record then shows which pair never respawned)
  local waited = clock() - SB.respawnT0
  local limit = (a and (a.max_s_lua or a.max_s)) or 150
  -- stage 2: past half the wait, pairs that have not respawned get ignoreInnerRadius (traffic/vehicle.lua:463), so
  -- the respawn itself (speed boost, trailer kept?) is still measured; their records say forced = true
  if waited > limit / 2 and not SB.forcedStage then
    SB.forcedStage = true
    SB.out({ k = 'respawn_unforced', waited = waited, st = st })
    for _, e in ipairs(SB.watch) do
      if (e.respawns or 0) == 0 and td[e.id] then td[e.id].ignoreInnerRadius = true; e.forced = true end
    end
  end
  local done = n == #SB.watch or waited > limit
  if done then SB.out({ k = 'respawn_wait', waited = waited, allRespawned = n == #SB.watch, st = st }) end
  return { done = done, n = n, waited = waited, st = st }
end

-- deleting traffic deletes only traffic vehicles (gameplay/traffic.lua:956-963): are the trailers left behind?
function SB.orphanDelete()
  local ids = {}
  for _, e in ipairs({ SB.T1, SB.T2, SB.T3 }) do ids[#ids + 1] = { tag = e.tag, id = e.id, trailer = e.trailer } end
  gameplay_traffic.deleteVehicles()
  SB.watch = {}
  SB.orphanIds = ids
  return { ok = true }
end

function SB.orphanCheck()
  local res = {}
  for _, x in ipairs(SB.orphanIds or {}) do
    res[#res + 1] = { tag = x.tag, tractorExists = getObjectByID(x.id) ~= nil,
      trailerExists = x.trailer and getObjectByID(x.trailer) ~= nil or nil }
  end
  SB.out({ k = 'orphans', pairs = res })
  pcall(function() gameplay_traffic.setTrafficVars({}, true) end)
  pcall(function() gameplay_traffic.setFocus() end)
  SB.clearAll()
  return { ok = true, pairs = res }
end

-- ------------------------------------------------------------------ (3) light prototype: driving tests
-- One rig (stock pair, light pair or the one-vehicle articulated unit) on the bench route: parked settle reading,
-- AI accelerates to 100 km/h ('limit' at DYN_V), holds it HOLD_S, then on a straight one event:
--   brake  AI off, full brake, steering 0: stopping distance, heading change, articulation (jackknife), drift
--   lane   ai.laneChange (the traffic AI's own lane change) of 3.5 m: yaw rate, roll, sway peaks after it
--   jump   every body of the rig gets +JUMP_VZ m/s vertical at once (thrusters.applyVelocity): ~1.8 m apex,
--          ~30 m flight at 100 km/h, a ramp-jump landing without a ramp (no 60 m ramp on the WCUSA route)
-- Every frame: speed, roll / pitch of the cab and of the box, articulation, yaw rate, hitch, coupler link; the crash
-- monitor (MON: NaN, node speeds, stretch, broken beams) runs on every body of the rig.
SB.DYN_V = 28.6            -- m/s AI cap (103 km/h): with 'limit' the AI settles a little under it
SB.DYN_TRIG = 26.9         -- m/s (97 km/h) counts as at speed
SB.JUMP_VZ = 6.0
SB.DYN_RUNUP = 1250        -- m from the start to the event spot (every rig was at 97 km/h by ~1000 m, run 02:16)
SB.DYN_GENTLE_DEG = 8      -- max heading change per 100 m on the run-up and event stretch
SB.DYN_STRAIGHT_DEG = 5   -- heading change over the next 120 / 260 / 450 m (the WCUSA route has no 2 deg straight)
SB.YAW_WIN = 0.1           -- s of sim time the yaw rate is differenced over (per-frame differences were node jitter)
SB.POST_S = 3              -- s the brake test keeps sampling after the stop (rocking / pitch-back)
SB.SLOW_KMH = 15           -- the brake test's yaw-rate split: above / below this speed
SB.PITCH_WIN = 0.03        -- s of sim time the pitch rate is differenced over (a stop shake is pitch / fore-aft rocking
                           -- up to ~10 Hz; contrarian brake v2 2)

local function clampAsin(x) return math.deg(math.asin(math.max(-1, math.min(1, x)))) end

-- forward, roll and pitch (deg) of an object (ref nodes)
local function orientObj(o)
  local f, u = vec3(o:getDirectionVector()), vec3(o:getDirectionVectorUp())
  local r = f:cross(u)
  return f, clampAsin(r:normalized().z), clampAsin(f:normalized().z), u:normalized().z
end

-- the box of the rig: the trailer object, or (articulated) its floor nodes tflo0c / tflo8c / tflo8l / tflo8r
local function orientBox(d)
  local e = d.e
  if e.trailer then
    local ot = getObjectByID(e.trailer)
    if ot then return orientObj(ot) end
    return nil
  end
  if not d.boxCids then return nil end
  local b = d.boxCids
  local a, z, l, r = nodePos(e.id, b[1]), nodePos(e.id, b[2]), nodePos(e.id, b[3]), nodePos(e.id, b[4])
  if not (a and z and l and r) then return nil end
  local f = (a - z):normalized()
  local side = (l - r):normalized()
  local u = f:cross(side):normalized()
  -- side points left: roll from the right vector (-side), as orientObj does for the cab and the trailer
  return f, clampAsin(-side.z), clampAsin(f.z), u.z
end

-- a point on the box for its height: the trailer's ref, or the articulated box's rear floor node
function SB.boxPoint(d)
  local e = d.e
  if e.trailer then
    local ot = getObjectByID(e.trailer)
    return ot and vec3(ot:getPosition()) or nil
  end
  return d.boxCids and nodePos(e.id, d.boxCids[2]) or nil
end

local function headingOf(f) return math.atan2(f.x, f.y) end
local function wrapPi(a)
  while a > math.pi do a = a - 2 * math.pi end
  while a < -math.pi do a = a + 2 * math.pi end
  return a
end

local function straightAhead(s)
  local _, d0 = SB.pose(s, 0)
  local c = math.cos(math.rad(SB.DYN_STRAIGHT_DEG))
  for _, ds in ipairs({ 120, 260, 450 }) do
    local _, d1 = SB.pose(s + ds, 0)
    if d0:dot(d1) <= c then return false end
  end
  return true
end

-- the route's straights (straightAhead true), as [from, to] arc-length runs, and the curvature profile in 100 m
function SB.straights()
  local r = SB.route
  local runs, cur = {}, nil
  for s = 0, r.len - 50, 25 do
    if straightAhead(s) then
      if cur then cur[2] = s else cur = { s, s } end
    elseif cur then runs[#runs + 1] = cur; cur = nil end
  end
  if cur then runs[#runs + 1] = cur end
  local prof = {}
  for s = 0, r.len - 100, 100 do
    local _, d0, _, rad = SB.pose(s, 0)
    local _, d1 = SB.pose(s + 100, 0)
    prof[#prof + 1] = { s, math.deg(math.acos(math.max(-1, math.min(1, d0:dot(d1))))), rad }
  end
  -- the driving tests start DYN_RUNUP m before the longest straight, so the rig is at speed and held when it gets
  -- there (run 2026-12-07 02:16: from s0 the 9 km route's first 450 m straight was 5 km away)
  -- the driving tests: every rig gets the same event spot. The longest gentle stretch (every 100 m under
  -- DYN_GENTLE_DEG of heading change) of at least DYN_RUNUP + 500 m: start at its beginning, event at +DYN_RUNUP.
  -- (run 2026-12-07 02:42: waiting for a 450 m straight let the AI slow to 17 km/h for a 36 deg bend just before
  -- the only one, so the 'at 100 km/h' event ran at 64 km/h)
  local gentle, g = {}, nil
  for _, x in ipairs(prof) do
    if x[2] < SB.DYN_GENTLE_DEG then
      if g then g[2] = x[1] + 100 else g = { x[1], x[1] + 100 } end
    elseif g then gentle[#gentle + 1] = g; g = nil end
  end
  if g then gentle[#gentle + 1] = g end
  local best
  for _, x in ipairs(gentle) do
    local a0 = math.max(SB.s0, x[1])
    if x[2] - a0 >= SB.DYN_RUNUP + 500 and (not best or x[2] - x[1] > best[2] - best[1]) then best = x end
  end
  SB.dynS = best and math.max(SB.s0, best[1]) or SB.s0
  -- the event spot: the straightest 150 m (two 75 m heading changes added, so an S-bend does not read straight) from
  -- DYN_RUNUP - 100 on, at least 400 m before the stretch ends (contrarian brake 3: at the fixed +1250 m spot the route
  -- turned 14 deg over 300 m, so a steering-0 stop drifted off the path)
  local function turnOver(a, L)
    local _, d0 = SB.pose(a, 0)
    local _, d1 = SB.pose(a + L, 0)
    return math.deg(math.acos(math.max(-1, math.min(1, d0:dot(d1)))))
  end
  local evS, evT
  local hi = best and math.min(best[2] - 400, SB.dynS + 2200) or (SB.dynS + SB.DYN_RUNUP)
  -- (from +DYN_RUNUP, not earlier: the stock pair reaches 97 km/h ~220 m before it and must hold 5 s; contrarian
  -- brake v2 1)
  for x = SB.dynS + SB.DYN_RUNUP, math.max(hi, SB.dynS + SB.DYN_RUNUP), 25 do
    local t = turnOver(x, 75) + turnOver(x + 75, 75)
    if not evT or t < evT then evS, evT = x, t end
  end
  SB.dynEv = evS or (SB.dynS + SB.DYN_RUNUP)
  SB.dynEvTurn = evT
  local rec = SB.out({ k = 'straights', len = r.len, runs = runs, prof = prof, dynS = SB.dynS, dynEv = SB.dynEv,
    dynEvTurn150 = evT, best = best, gentle = gentle })
  return { ok = true, len = r.len, runs = runs, dynS = SB.dynS, dynEv = SB.dynEv, dynEvTurn150 = evT, best = best }
end

function SB.dynSetup(a)
  SB.clearAll()
  local s = SB.dynS or SB.s0
  local _, _, _, rad = SB.pose(s, 0)
  local lat = SB.laneLat(rad)
  local e = SB.spawnOne(a.kind, s, lat)
  SB.dyn = { kind = a.kind, test = a.test, e = e, phase = 'parked', rows = {}, ms = {}, sim = {} }
  SB.spawnedT = clock()
  park(e)
  SB.mon = {}
  for _, id in ipairs({ e.id, e.trailer }) do
    if id then SB.mon[id] = { n = 0, maxRel = 0, stretch = 0, nan = false } end
  end
  SB.monOn = true
  SB.chase = { t0 = clock(), v = 0, s = s }
  if not e.trailer and e.id then
    local b = {}
    for i, nm in ipairs({ 'tflo0c', 'tflo8c', 'tflo8l', 'tflo8r' }) do b[i] = cidByName(e.id, nm) end
    if b[1] and b[2] and b[3] and b[4] then SB.dyn.boxCids = b end
  end
  SB.out({ k = 'dyn_spawn', kind = a.kind, test = a.test, id = e.id, trailer = e.trailer, err = e.err,
    spawnMs = e.spawnMs, trailerSpawnMs = e.trailerSpawnMs, fw = e.fwName, kp = e.kpName, lat = lat,
    box = SB.dyn.boxCids ~= nil, verify = e.verify })
  if not SB.MODELS[a.kind].trailer and not SB.dyn.boxCids then SB.dyn.invalid = 'box nodes not found' end
  return { ok = e.err == nil, verify = e.verify, invalid = SB.dyn.invalid, err = e.err, id = e.id, trailer = e.trailer, box = SB.dyn.boxCids ~= nil }
end

-- parked reading after the settle sleep: roll / pitch of cab and box, ref node height, wheel hub heights over ground
function SB.dynSettle()
  local d = SB.dyn
  if not d then return { ok = false, err = 'no dyn' } end
  local e = d.e
  local o = getObjectByID(e.id)
  if not o then return { ok = false, err = 'no vehicle' } end
  local f0, roll, pitch, upz = orientObj(o)
  local fb0, broll, bpitch, bupz = orientBox(d)
  local art0
  if f0 and fb0 then
    art0 = math.deg(wrapPi(headingOf(vec3(f0.x, f0.y, 0):normalized()) - headingOf(vec3(fb0.x, fb0.y, 0):normalized())))
  end
  local p = vec3(o:getPosition())
  local g = groundZ(p.x, p.y, p.z)
  local wn = wheelNodes(e.id)
  local gT = groundGaps(e.id, wn)
  local gR
  if e.trailer then gR = groundGaps(e.trailer, wheelNodes(e.trailer)) end
  local m = {}
  for id, x in pairs(SB.mon) do m[#m + 1] = { id = id, nan = x.nan, stretch = x.stretch, maxRel = x.maxRel, broken = x.broken } end
  d.settle = { art = art0, roll = roll, pitch = pitch, upz = upz, boxRoll = broll, boxPitch = bpitch, refH = g and (p.z - g) or nil,
    hubGapTractor = gT, hubGapTrailer = gR, wheels = #wn, coupled = e.trailer and SB.coupled(e) or nil,
    hitch = e.trailer and SB.hitchDist(e) or nil, registered = e.trailer and SB.registered(e) or nil, mon = m,
    hitchVec = e.trailer and SB.hitchVec(e) or nil }
  return { ok = true, settle = d.settle }
end

function SB.dynStart(a)
  local d = SB.dyn
  if not d then return { ok = false, err = 'no dyn' } end
  a = a or {}
  d.holdS = a.holdS or 15
  d.maxAccelS = a.maxAccelS or 120
  local e = d.e
  local o = getObjectByID(e.id)
  local cmd = string.format("input.event('parkingbrake', 0, 2); ai.driveUsingPath({path = %s, avoidCars = 'on', "
    .. "driveInLane = 'on', routeSpeed = %f, routeSpeedMode = 'limit', aggression = 0.3})",
    pathFrom(idxAt(e.s)), SB.DYN_V)
  if e.trailer then pcall(function() getObjectByID(e.trailer):queueLuaCommand("input.event('parkingbrake', 0, 2)") end) end
  o:queueLuaCommand(cmd)
  d.phase, d.t0, d.tPh, d.lastRow = 'accel', clock(), clock(), 0
  d.max = { roll = 0, boxRoll = 0, pitch = 0, boxPitch = 0, yawRate = 0, art = 0, hitch = 0 }
  d.ev = {}
  d.linkLost, d.hitchMax = false, 0
  d.vmax = 0
  return { ok = true }
end

local function dynEvent(d, o, v, s, lat, art)
  local e = d.e
  local _, rd0 = SB.pose(s, 0)
  local _, rd1 = SB.pose(s + 300, 0)
  d.ev = { t = clock() - d.t0, v = v, s = s, lat = lat, pos = vec3(o:getPosition()), straight = straightAhead(s),
    routeTurn300 = math.deg(math.acos(math.max(-1, math.min(1, rd0:dot(rd1))))),
    max = { roll = 0, boxRoll = 0, pitch = 0, boxPitch = 0, yawRate = 0, boxYawRate = 0, art = 0, hitch = 0, hinge = 0,
      latDev = 0, h = 0, hBox = 0 },
    artPeaks = {}, dist = 0, art0 = art, held = (d.phase == 'hold') and (clock() - d.tPh) or 0,
    routeTurn150 = SB.dynEvTurn,
    -- yaw rate per speed band (cab / box): n, sum, sum of squares, max |x|; 'post' = the POST_S after the stop
    bins = { hi = { cab = { n = 0, s = 0, s2 = 0, max = 0 }, box = { n = 0, s = 0, s2 = 0, max = 0 } },
             lo = { cab = { n = 0, s = 0, s2 = 0, max = 0 }, box = { n = 0, s = 0, s2 = 0, max = 0 } },
             post = { cab = { n = 0, s = 0, s2 = 0, max = 0 }, box = { n = 0, s = 0, s2 = 0, max = 0 } } },
    wheelOut = -99, trlBrakeMax = -1, trlN = 0, trlLocked = 0, trace = {} }
  d.ev.pbins = { hi = { cab = { n = 0, s = 0, s2 = 0, max = 0 }, box = { n = 0, s = 0, s2 = 0, max = 0 } },
                 lo = { cab = { n = 0, s = 0, s2 = 0, max = 0 }, box = { n = 0, s = 0, s2 = 0, max = 0 } },
                 post = { cab = { n = 0, s = 0, s2 = 0, max = 0 }, box = { n = 0, s = 0, s2 = 0, max = 0 } } }
  do
    local _, r0, p0 = orientObj(o)
    local _, _, bp0 = orientBox(d)
    d.ev.pitch0, d.ev.bpitch0 = p0, bp0
  end
  local f = vec3(o:getDirectionVector()); f.z = 0
  d.ev.h0 = headingOf(f:normalized())
  local p = vec3(o:getPosition())
  local g = groundZ(p.x, p.y, p.z)
  d.ev.h0z = g and (p.z - g) or nil
  local bp = SB.boxPoint(d)
  if bp then
    local gb = groundZ(bp.x, bp.y, bp.z)
    d.ev.h0zBox = gb and (bp.z - gb) or nil
  end
  d.ev.broken0 = {}
  for id, m in pairs(SB.mon) do d.ev.broken0[id] = m.broken or 0; m.maxRel, m.stretch = 0, 0 end
  if d.test == 'brake' then
    o:queueLuaCommand("ai.setMode('disabled'); input.event('throttle', 0, 2); input.event('steering', 0, 2); "
      .. "input.event('brake', 1, 2)")
  elseif d.test == 'lane' then
    -- toward the road centre (lat is + to the right of the centre line)
    d.ev.disp = lat > 0 and -3.5 or 3.5
    o:queueLuaCommand(string.format("ai.laneChange(nil, 100, %f)", d.ev.disp))
  elseif d.test == 'jump' then
    local code = string.format("local vv = obj:getVelocity(); thrusters.applyVelocity(vec3(vv.x, vv.y, vv.z + %f), 0.1)",
      SB.JUMP_VZ)
    for _, id in ipairs({ e.id, e.trailer }) do
      local x = id and getObjectByID(id)
      if x then x:queueLuaCommand(code) end
    end
  end
  d.phase, d.tPh = 'event', clock()
end

local function dynUpdate(dtReal, dtSim)
  local d = SB.dyn
  if not (d and d.t0 and d.phase ~= 'done' and d.phase ~= 'parked') then return end
  local e = d.e
  local o = getObjectByID(e.id)
  if not o then d.phase = 'done'; d.err = 'vehicle gone'; return end
  local dt = (dtSim and dtSim > 0) and dtSim or (dtReal or 0)
  d.ms[#d.ms + 1] = (dtReal or 0) * 1000
  d.sim[#d.sim + 1] = (dtReal and dtReal > 0 and dtSim) and dtSim / dtReal or -1
  local v = vec3(o:getVelocity()):length()
  local p = vec3(o:getPosition())
  local s, lat = SB.project(p, nil, d.sLast or e.s)
  d.sLast = s
  local f, roll, pitch, upz = orientObj(o)
  local fb, broll, bpitch, bupz = orientBox(d)
  local fh = vec3(f.x, f.y, 0):normalized()
  local h = headingOf(fh)
  local art, hb
  if fb then
    hb = headingOf(vec3(fb.x, fb.y, 0):normalized())
    art = math.deg(wrapPi(h - hb))
  end
  -- yaw rate over YAW_WIN s of sim time (contrarian brake 2: per-frame differences at 3-8 ms frames read ref-node
  -- jitter as 2-3 deg/s, and the noise floor differs between rigs)
  d.tSim = (d.tSim or 0) + dt
  local hs = d.hist
  if not hs then hs = { head = 1, n = 0 }; d.hist = hs end
  hs.n = hs.n + 1
  hs[hs.n] = { d.tSim, h, hb }
  while hs.head < hs.n and hs[hs.head + 1][1] <= d.tSim - SB.YAW_WIN do hs[hs.head] = nil; hs.head = hs.head + 1 end
  local o0 = hs[hs.head]
  local span = d.tSim - o0[1]
  local yawOk = span >= 0.5 * SB.YAW_WIN
  local yawRate = yawOk and math.deg(wrapPi(h - o0[2])) / span or 0
  local bYawRate = (yawOk and hb and o0[3]) and math.deg(wrapPi(hb - o0[3])) / span or nil
  -- pitch rate (deg/s) over PITCH_WIN, cab and box, the same way
  local ps = d.phist
  if not ps then ps = { head = 1, n = 0 }; d.phist = ps end
  ps.n = ps.n + 1
  ps[ps.n] = { d.tSim, pitch, bpitch }
  while ps.head < ps.n and ps[ps.head + 1][1] <= d.tSim - SB.PITCH_WIN do ps[ps.head] = nil; ps.head = ps.head + 1 end
  local q0 = ps[ps.head]
  local pspan = d.tSim - q0[1]
  local pOk = pspan >= 0.5 * SB.PITCH_WIN
  local pitchRate = pOk and (pitch - q0[2]) / pspan or nil
  local bPitchRate = (pOk and bpitch and q0[3]) and (bpitch - q0[3]) / pspan or nil
  local hinge = (not e.trailer) and SB.hingeStretch(e) or nil
  if hinge then d.hingeMax = math.max(d.hingeMax or 0, math.abs(hinge)) end
  local hitch = e.trailer and SB.hitchDist(e) or nil
  if e.trailer then
    local ok, c = pcall(function() return core_vehicles.vehsCouplings[e.id][e.trailer] end)
    if not (ok and c) then d.linkLost = true end
    d.hitchMax = math.max(d.hitchMax, hitch or 0)
  end
  d.vmax = math.max(d.vmax, v)
  d.upMin = math.min(d.upMin or 1, upz or 1, bupz or 1)
  local function upd(mx)
    mx.roll = math.max(mx.roll, math.abs(roll))
    mx.pitch = math.max(mx.pitch, math.abs(pitch))
    if broll then mx.boxRoll = math.max(mx.boxRoll, math.abs(broll)); mx.boxPitch = math.max(mx.boxPitch, math.abs(bpitch)) end
    if yawOk then
      mx.yawRate = math.max(mx.yawRate, math.abs(yawRate))
      if bYawRate then mx.boxYawRate = math.max(mx.boxYawRate or 0, math.abs(bYawRate)) end
    end
    if hinge then mx.hinge = math.max(mx.hinge or 0, math.abs(hinge)) end
    if art then mx.art = math.max(mx.art, math.abs(art)) end
    if hitch then mx.hitch = math.max(mx.hitch, hitch) end
  end
  local tNow = clock() - d.t0
  if d.phase == 'accel' then
    if not d.t80 and v >= 22.2 then d.t80 = tNow end
    if v >= SB.DYN_TRIG then d.t97 = tNow; d.phase, d.tPh = 'hold', clock(); d.hold = { vs = {}, lat = {}, arts = {} } end
    if tNow > d.maxAccelS or (SB.dynEv and s >= SB.dynEv) then d.slow = true; dynEvent(d, o, v, s, lat, art) end
  elseif d.phase == 'hold' then
    local hd = d.hold
    upd(d.max)
    -- SB.stats drops negative samples: lateral wander from the first hold sample and |articulation|
    hd.lat0 = hd.lat0 or lat
    hd.vs[#hd.vs + 1] = v; hd.lat[#hd.lat + 1] = math.abs(lat - hd.lat0)
    if art then hd.arts[#hd.arts + 1] = math.abs(art) end
    local held = clock() - d.tPh
    if SB.dynEv then
      if s >= SB.dynEv then dynEvent(d, o, v, s, lat, art) end
    elseif held >= d.holdS and ((v >= SB.DYN_TRIG - 0.8 and straightAhead(s)) or held > d.holdS + 45) then
      dynEvent(d, o, v, s, lat, art)
    end
  elseif d.phase == 'event' then
    local ev = d.ev
    local te = clock() - d.tPh
    upd(ev.max)
    if not ev.stopT then ev.dist = ev.dist + v * dt end
    ev.max.latDev = math.max(ev.max.latDev, math.abs(lat - ev.lat))
    ev.max.hDev = math.max(ev.max.hDev or 0, math.abs(math.deg(wrapPi(h - ev.h0))))
    if yawOk then
      local band = ev.stopT and 'post' or (v * 3.6 < SB.SLOW_KMH and 'lo' or 'hi')
      local function add(b, x)
        b.n = b.n + 1; b.s = b.s + x; b.s2 = b.s2 + x * x
        if math.abs(x) > b.max then b.max = math.abs(x) end
      end
      add(ev.bins[band].cab, yawRate)
      if bYawRate then add(ev.bins[band].box, bYawRate) end
      local pb = ev.pbins[band]
      if pitchRate then add(pb.cab, pitchRate) end
      if bPitchRate then add(pb.box, bPitchRate) end
    end
    -- the end of a stop at 50 Hz (v < 6 m/s to the end of the post window): speed, pitch, yaw rate, pitch rate
    if d.test == 'brake' and v < 6 and clock() - (ev.lastTr or 0) >= 0.02 and #ev.trace < 400 then
      ev.lastTr = clock()
      ev.trace[#ev.trace + 1] = { te, v, pitch, yawRate, pitchRate or 0, bpitch or 0 }
    end
    -- jump: the pitch change in the 2 s after the landing (h back under 0.2 m after an apex over 0.8 m), not the
    -- whole window's max |pitch| (that includes road grade; contrarian brake v2 4)
    if d.test == 'jump' then
      local gz2 = groundZ(p.x, p.y, p.z)
      local hNow = (gz2 and ev.h0z) and (p.z - gz2 - ev.h0z) or nil
      if not ev.landT and (ev.max.h or 0) > 0.8 and hNow and hNow < 0.2 then ev.landT = te end
      if ev.landT and te - ev.landT <= 2 then
        ev.landPitch = math.max(ev.landPitch or 0, math.abs(pitch - (ev.pitch0 or 0)))
        if bpitch then ev.landBoxPitch = math.max(ev.landBoxPitch or 0, math.abs(bpitch - (ev.bpitch0 or 0))) end
      end
    end
    -- 4 Hz: worst wheel past the route carriageway's edge (m, + = off; contrarian brake 3), and the trailer's brake
    if clock() - (ev.lastSlow or 0) >= 0.25 then
      ev.lastSlow = clock()
      d.wnT = d.wnT or wheelNodes(e.id)
      local w = wheelMargins(e.id, d.wnT, SB.route, d.sLast)
      if e.trailer then
        d.wnR = d.wnR or wheelNodes(e.trailer)
        w = math.max(w, (wheelMargins(e.trailer, d.wnR, SB.route, d.sLast)))
        local ot = getObjectByID(e.trailer)
        if ot then pcall(function() ot:queueLuaCommand(TRAILER_STATE) end) end
      end
      ev.wheelOut = math.max(ev.wheelOut, w)
    end
    if d.test == 'jump' then
      local gz = groundZ(p.x, p.y, p.z)
      if gz and ev.h0z then ev.max.h = math.max(ev.max.h, p.z - gz - ev.h0z) end
      local bp = SB.boxPoint(d)
      if bp and ev.h0zBox then
        local gb = groundZ(bp.x, bp.y, bp.z)
        if gb then ev.max.hBox = math.max(ev.max.hBox, bp.z - gb - ev.h0zBox) end
      end
    end
    -- articulation peaks (sway): local extremes of art after the event
    if art then
      local a1, a2 = ev.aPrev2, ev.aPrev
      -- a peak: a local extreme over 0.5 deg, at least 0.4 s after the last one (frame noise is not sway)
      local lastP = ev.artPeaks[#ev.artPeaks]
      if a1 and a2 and math.abs(a2) > 0.5 and ((a2 > a1 and a2 >= art) or (a2 < a1 and a2 <= art))
          and (not lastP or te - lastP[1] > 0.4) then
        ev.artPeaks[#ev.artPeaks + 1] = { te, a2 }
      end
      ev.aPrev2, ev.aPrev = ev.aPrev, art
    end
    if d.test == 'lane' and not ev.retried and te > 4 and ev.max.latDev < 1.0 then
      -- clamped to the same-direction lanes (ai.lua laneLimLeft/Right): the other side once, from here
      ev.retried, ev.disp = true, -ev.disp
      ev.lat, ev.max.latDev = lat, 0
      o:queueLuaCommand(string.format("ai.laneChange(nil, 100, %f)", ev.disp))
      d.tPh = clock()
      te = 0
    end
    if d.test == 'brake' and not ev.stopT and v < 0.5 then ev.stopT = te; ev.vStop = v end
    local stopDone = d.test == 'brake' and ((ev.stopT and te > ev.stopT + SB.POST_S) or te > 30)
    local winDone = d.test ~= 'brake' and te > (d.test == 'lane' and 10 or 12)
    if stopDone or winDone then
      ev.dur = te
      ev.vEnd = v
      ev.straightDist = ev.pos:distance(p)
      local fe = vec3(f.x, f.y, 0):normalized()
      ev.headingChange = math.deg(wrapPi(headingOf(fe) - ev.h0))
      for _, bins in ipairs({ ev.bins, ev.pbins }) do for _, band in pairs(bins) do
        for _, b in pairs(band) do
          if b.n > 0 then
            local m = b.s / b.n
            b.mean = m
            b.sd = math.sqrt(math.max(0, b.s2 / b.n - m * m))
          end
          b.s, b.s2 = nil, nil
        end
      end end
      ev.artEnd = art
      ev.upEnd = upz
      if d.test == 'brake' and ev.v and ev.v > 1 then
        ev.d100 = ev.dist * (27.78 / ev.v) ^ 2        -- stopping distance scaled to exactly 100 km/h (d ~ v^2)
        ev.decel = ev.v * ev.v / (2 * math.max(0.1, ev.dist))
      end
      d.phase = 'done'
    end
  end
  if clock() - d.lastRow >= 0.1 then
    d.lastRow = clock()
    d.rows[#d.rows + 1] = { t = tNow, ph = d.phase, v = v, s = s, lat = lat, roll = roll, pitch = pitch, broll = broll,
      bpitch = bpitch, art = art, yr = yawRate, byr = bYawRate, hitch = hitch, hinge = hinge, z = p.z }
  end
end

function SB.dynStatus()
  local d = SB.dyn
  if not d then return { done = true, err = 'no dyn' } end
  local o = getObjectByID(d.e.id)
  local v = o and vec3(o:getVelocity()):length() or -1
  if d.t0 and d.phase ~= 'done' and clock() - d.t0 > (d.maxTotalS or 270) then d.phase, d.err = 'done', 'timeout' end
  if not o and d.phase ~= 'done' then d.phase, d.err = 'done', 'vehicle gone' end
  return { done = d.phase == 'done', phase = d.phase, kmh = v * 3.6, t = d.t0 and (clock() - d.t0) or 0 }
end

function SB.dynEnd()
  local d = SB.dyn
  if not d then return { ok = false, err = 'no dyn' } end
  local e = d.e
  local mon = {}
  local exploded = false
  for id, m in pairs(SB.mon) do
    local b0 = d.ev and d.ev.broken0 and d.ev.broken0[id] or m.broken0 or 0
    local x = { samples = m.n, brokenNew = (m.broken or 0) - b0, beams = m.nBeams, maxNodeRelSpeed = m.maxRel,
      stretchMax = m.stretch, nan = m.nan }
    x.exploded = m.nan or m.maxRel > 150 or m.stretch > 1.5
    exploded = exploded or x.exploded
    mon[id == e.id and 'tractor' or 'trailer'] = x
  end
  SB.monOn = false
  local hold
  if d.hold then
    hold = { speed = SB.stats(d.hold.vs), lat = SB.stats(d.hold.lat), art = SB.stats(d.hold.arts) }
  end
  local invalid = d.invalid
  if not invalid and d.err then invalid = d.err end
  if not invalid and (not d.ev or not d.ev.v) then invalid = 'no event' end
  if not invalid and d.ev.v < 25 then invalid = string.format('event at %.0f km/h (< 90)', d.ev.v * 3.6) end
  -- contrarian brake 4 / 6 / 3 / 10: same conditions at the event for every rig, a real stop, wheels on the road
  if not invalid and d.slow then invalid = 'event before the hold (still accelerating)' end
  if not invalid and (d.ev.held or 0) < 5 then invalid = string.format('held %.1f s before the event (< 5)', d.ev.held or 0) end
  if not invalid and math.abs(d.ev.v - 28.3) > 1.0 then
    invalid = string.format('event at %.1f km/h (want 98.3-105.5)', d.ev.v * 3.6)
  end
  if not invalid and d.ev.art0 and math.abs(d.ev.art0) > 3 then
    invalid = string.format('articulation %.1f deg at the event', d.ev.art0)
  end
  if not invalid and d.test == 'brake' and not d.ev.stopT then
    invalid = string.format('no stop (%.1f m/s after %.0f s)', d.ev.vEnd or -1, d.ev.dur or -1)
  end
  if not invalid and d.test == 'brake' and (d.ev.wheelOut or -99) > 0.3 then
    invalid = string.format('a wheel %.2f m off the carriageway', d.ev.wheelOut)
  end
  if not invalid and not SB.dynEv and not d.ev.straight then
    invalid = 'event not on a 450 m straight (' .. SB.DYN_STRAIGHT_DEG .. ' deg)'
  end
  if not invalid and d.test == 'lane' and d.ev and (d.ev.max.latDev or 0) < 2.5 then invalid = 'lane change < 2.5 m' end
  if not invalid and d.test == 'jump' and d.ev and (d.ev.max.h or 0) < 0.8 then invalid = 'jump apex < 0.8 m' end
  local rec = SB.out({ k = 'dyn', kind = d.kind, test = d.test, phaseEnd = d.phase, err = d.err, settle = d.settle,
    invalid = invalid, box = d.boxCids ~= nil, hingeMax = d.hingeMax, verify = e.verify,
    t80 = d.t80, t97 = d.t97, slow = d.slow, vmaxKmh = d.vmax * 3.6, hold = hold, holdMax = d.max, ev = d.ev,
    linkLost = d.linkLost, hitchMax = d.hitchMax, coupledEnd = e.trailer and SB.coupled(e) or nil, upMin = d.upMin,
    exploded = exploded, mon = mon, frameMs = SB.stats(d.ms), sim = SB.stats(d.sim), rows = d.rows })
  local out = { ok = true, kind = d.kind, test = d.test, invalid = invalid, box = d.boxCids ~= nil, hingeMax = d.hingeMax,
    vmaxKmh = rec.vmaxKmh, t97 = d.t97, exploded = exploded,
    linkLost = d.linkLost, ev = d.ev and { v = d.ev.v, dist = d.ev.dist, max = d.ev.max, headingChange = d.ev.headingChange,
      straight = d.ev.straight, vEnd = d.ev.vEnd, d100 = d.ev.d100, decel = d.ev.decel, bins = d.ev.bins,
      stopT = d.ev.stopT, held = d.ev.held, wheelOut = d.ev.wheelOut, trlBrakeMax = d.ev.trlBrakeMax, pbins = d.ev.pbins,
      landPitch = d.ev.landPitch, landBoxPitch = d.ev.landBoxPitch,
      routeTurn150 = d.ev.routeTurn150 } or nil }
  SB.dyn = nil
  return out
end

-- ------------------------------------------------------------------ the frame hook
function SB.frame(dtReal, dtSim)
  if SB.chase then chaseUpdate() end
  if ph then phaseFrame(dtReal or 0, dtSim) end
  monUpdate()
  crashUpdate()
  dynUpdate(dtReal, dtSim)
  if #SB.track > 0 then trackUpdate() end
  watchUpdate()
end
if H and H.hooks then H.hooks.semi = SB.frame end

return { installed = true, version = SB_VERSION, hook = H and H.hooks and H.hooks.semi ~= nil or false,
  hwTrafficMain = rawget(_G, 'hwTraffic_main') ~= nil }
