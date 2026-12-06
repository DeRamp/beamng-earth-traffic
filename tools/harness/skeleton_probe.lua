-- Step 0 of docs/plan-road-skeleton.md: measure Earth's road skeleton (its distant-traffic route tiles), no mod change.
-- One chunk for the harness `lua {code}` command; @ACTION@ is replaced by the action:
--   request    wrap trafficvisuals.onMessage (tap) and net.send (who asks), then ask Earth's server for the tiles
--   sample     measure (items a-g below) and return the numbers
--   parse_off  the tap stops reading tile files (Earth reads them itself): item e, "parsing off"
--   parse_on   the tap reads each tile file once and hands the table on to Earth as msg.data (Earth reads nothing)
--   lights     turn Earth's own distant lights on in memory (as its graphics setting does, plus "without traffic",
--              so they do not wait for game traffic); the suite sets the clock to night next: items f, g
--   dump       one Earth server graph (trimmed round the car) and ~20 route tiles (major paths) for offline fixtures
--   stop       restore every wrap and Earth's lights setting, stop asking (unless Earth's lights still ask)
-- Items (plan step 0):
--   a shape     path fields (offset, spacing, reach, surface, speed, pivot), one path or one per direction,
--               id continuity across tiles and the near/far ring
--   b height    skeleton point z vs ground.zShown on the matched carriageway and vs a ray at the point
--   c line      skeleton (raw points, and Earth's drawn line = raw shifted right by offset) vs map.getMap() edges,
--               Earth's server graph edges and the mod's carriageway lines, lateral distance per 25 m, by band
--   d near join car to nearest skeleton point, getMap trace end to skeleton, heading convention vs velocity
--   e cost      ms in the tap (ours) and in Earth's onMessage, parse on / off, msg.data pre-parsed or path only
--   f capacity  trafficvisuals.status() over time (pendingPoints, tiles, routes, cars, deferredTiles)
--   g requests  every traffic_visuals net.send: enabled / reset and the caller (file:line)
-- Everything inside pcall; each tile file is read at most once (by us, then handed on; or by Earth alone).
local action = '@ACTION@'
local TAG = '@TAG@'
local clock = os.clockhp or os.clock
local sqrt, floor, abs, min, max = math.sqrt, math.floor, math.abs, math.min, math.max
local P = function(n) return package.loaded['hwTraffic/' .. n] end
local main = rawget(_G, 'hwTraffic_main')
local S = main and main.S
local world, ground, cl = P('world'), P('ground'), P('corridorLoad')
local api = rawget(_G, 'beamngEarth_api')
local core = rawget(_G, 'beamngEarth_core')
local tv = (core and core._trafficvisuals) or package.loaded['beamngEarth/trafficvisuals']
local okNet, net = pcall(require, 'beamngEarth/net')
if not okNet then net = nil end
local geodesy = package.loaded['beamngEarth/geodesy']
local nav = package.loaded['beamngEarth/navgraph']
local MAJOR = { motorway = true, trunk = true, primary = true }
local BANDS = { { 0, 450, 'b0_450' }, { 450, 1500, 'b450_1500' }, { 1500, 6000, 'b1500_6000' } }
local STEP_M = 25            -- line sample spacing
local MATCH_M = 30           -- a skeleton sample matches a reference line within this
local MATCH_COS = math.cos(math.rad(20))

local mem = rawget(_G, '__hwtSkel')
if not mem then
  mem = { tiles = {}, ids = {}, fields = {}, tileKeys = {}, pathKeys = {}, near = 0, far = 0, drops = 0, dups = 0,
    msgs = {}, preParsed = 0, pathOnly = 0, reads = 0, readFail = 0, parse = true,
    cost = { on = {}, off = {} }, bursts = { on = {}, off = {} }, sends = {}, series = {}, conv = {}, aff = {} }
  rawset(_G, '__hwtSkel', mem)
end
local out = { action = action, t = world and world.now() }
-- the result goes back as one JSON string: the harness's plain() cuts a returned table at depth 4 and 200 keys
local function finish(o)
  local okJ, js = pcall(function() return require('hwTraffic/diag').json(o) end)
  if okJ then return js end
  return { err = 'json: ' .. tostring(js) }
end

local function hist(h, v)
  v = tostring(v)
  h[v] = (h[v] or 0) + 1
end
local function push(t, v, cap) if #t < (cap or 6000) then t[#t + 1] = v end end
local function stats(a)
  local n = #a
  if n == 0 then return { n = 0 } end
  local s = {}
  local sum = 0
  for i = 1, n do s[i] = a[i]; sum = sum + a[i] end
  table.sort(s)
  local function q(p) return s[max(1, min(n, floor(p * n + 0.5)))] end
  local r3 = function(v) return floor(v * 1000 + 0.5) / 1000 end
  return { n = n, mean = r3(sum / n), p50 = r3(q(0.5)), p90 = r3(q(0.9)), p95 = r3(q(0.95)), max = r3(s[n]) }
end
local function over(a, lim)
  local k = 0
  for i = 1, #a do if a[i] > lim then k = k + 1 end end
  return #a > 0 and floor(k / #a * 1000 + 0.5) / 1000 or nil
end

-- ------------------------------------------------------------------ the tap (items a, e)
local function record(key, far, data)
  local old = mem.tiles[key]
  if old then mem.dups = mem.dups + 1; old.seen = old.seen + 1; return end
  local tile = { key = key, wire = data.key, far = far, frame = data.frame, pivot = data.pivot, v = data.v,
    n = #data.paths, at = clock(), paths = {}, seen = 1 }
  for k in pairs(data) do mem.tileKeys[k] = true end
  local pts = 0
  for _, p in ipairs(data.paths) do
    if type(p) == 'table' then
      for k in pairs(p) do mem.pathKeys[k] = true end
      local cls = tostring(p.roadClass)
      local f = mem.fields[cls]
      if not f then
        f = { n = 0, offset = {}, spacing = {}, reach = {}, surface = {}, speed = {}, pts = 0 }
        mem.fields[cls] = f
      end
      f.n = f.n + 1
      local np = type(p.points) == 'table' and #p.points or 0
      f.pts = f.pts + np
      if MAJOR[cls] or f.n <= 400 then
        hist(f.offset, p.offset and string.format('%.2f', p.offset) or 'nil')
        hist(f.spacing, p.spacing or 'nil')
        hist(f.reach, p.reach or 'nil')
        hist(f.surface, p.surface or 'nil')
        hist(f.speed, p.speed and string.format('%.1f', p.speed) or 'nil')
      end
      pts = pts + np
      tile.paths[#tile.paths + 1] = p
      if type(p.id) == 'string' then
        local e = mem.ids[p.id]
        if not e then e = { tiles = 0, near = 0, far = 0, np = np, npDiff = false }; mem.ids[p.id] = e end
        e.tiles = e.tiles + 1
        if far then e.far = e.far + 1 else e.near = e.near + 1 end
        if e.np ~= np then e.npDiff = true end
      end
    end
  end
  tile.pts = pts
  mem.tiles[key] = tile
  mem.first = mem.first or clock()
  if far then mem.far = mem.far + 1 else mem.near = mem.near + 1 end
end

local function tap(msg)
  local t0 = clock()
  local isTile = false
  local okT, errT = pcall(function()
    if type(msg) ~= 'table' or type(msg.key) ~= 'string' then return end
    hist(mem.msgs, msg.type)
    local far = msg.type == 'traffic_far_tile' or msg.type == 'traffic_far_drop'
    local key = far and (msg.key .. ':far') or msg.key
    if msg.type == 'traffic_drop' or msg.type == 'traffic_far_drop' then
      if mem.tiles[key] then mem.tiles[key] = nil; mem.conv[key] = nil; mem.drops = mem.drops + 1 end
    elseif msg.type == 'traffic_tile' or msg.type == 'traffic_far_tile' then
      isTile = true
      local data = msg.data
      if data ~= nil then mem.preParsed = mem.preParsed + 1
      elseif type(msg.path) == 'string' then mem.pathOnly = mem.pathOnly + 1 end
      if data == nil and mem.parse and type(msg.path) == 'string' then
        data = jsonReadFile(msg.path)
        mem.reads = mem.reads + 1
        if type(data) == 'table' then msg.data = data else mem.readFail = mem.readFail + 1 end   -- Earth reads nothing
      end
      if type(data) == 'table' and type(data.paths) == 'table' and type(data.frame) == 'table' then
        record(key, far, data)
      elseif not mem.parse then
        mem.unread = (mem.unread or 0) + 1
      end
    end
  end)
  if not okT then mem.tapErr = (mem.tapErr or 0) + 1; mem.tapErrMsg = tostring(errT) end
  local t1 = clock()
  mem.orig(msg)
  local t2 = clock()
  if isTile then
    local m = mem.parse and 'on' or 'off'
    push(mem.cost[m], { (t1 - t0) * 1000, (t2 - t1) * 1000 })
    -- messages handled back to back (< 2 ms apart) count as one frame's burst
    local b = mem.bursts[m]
    if mem.burstEnd and t0 - mem.burstEnd < 0.002 and mem.burstMode == m then
      b[#b] = b[#b] + (t2 - t0) * 1000
    else
      push(b, (t2 - t0) * 1000)
    end
    mem.burstEnd, mem.burstMode = t2, m
  end
end

local function wrapSend()
  if mem.origSend or not net then return end
  mem.origSend = net.send
  net.send = function(m, ...)
    local info = debug.getinfo(2, 'Sl')          -- the caller of net.send
    pcall(function()
      if type(m) == 'table' and m.type == 'traffic_visuals' then
        push(mem.sends, { t = world and world.now(), enabled = m.enabled, reset = m.reset, ours = mem.ours == true,
          by = info and (tostring(info.short_src) .. ':' .. tostring(info.currentline)) or '?',
          earthRequested = tv and tv.status and tv.status().requested }, 200)
      end
    end)
    return mem.origSend(m, ...)
  end
end

local function tvStatus()
  if not (tv and tv.status) then return nil end
  local ok, st = pcall(tv.status)
  if not ok or type(st) ~= 'table' then return nil end
  return { t = world and world.now(), requested = st.requested, enabled = st.enabled, withoutTraffic = st.withoutTraffic,
    capable = st.capable, tiles = st.tiles, routes = st.routes, points = st.points, pendingPoints = st.pendingPoints,
    deferred = st.deferredTiles, cars = st.cars, visible = st.visible, meanMs = st.meanMs, maxMs = st.maxMs,
    frames = st.frames, isNight = (function()
      local nl = package.loaded['beamngEarth/nightlights']
      local okN, r = pcall(function() return nl and nl.isNight() end)
      return okN and r or nil
    end)() }
end

if action == 'request' then
  if tv and not mem.orig then mem.orig, mem.tap = tv.onMessage, tap; tv.onMessage = tap end
  wrapSend()
  if net and not mem.asked then
    mem.ours = true
    local ok = pcall(net.send, { type = 'traffic_visuals', enabled = true, reset = true })
    mem.ours = false
    mem.asked, mem.askedAt = ok, clock()
  end
  out.wrapped = mem.orig ~= nil
  out.sendWrapped = mem.origSend ~= nil
elseif action == 'request2' then
  -- g: our request (with reset) while Earth's own lights are asking: does it reset theirs (dups, drops, tiles after)
  out.earthRequestedBefore = tv and tv.status and tv.status().requested
  if net then
    mem.ours = true
    out.sent = pcall(net.send, { type = 'traffic_visuals', enabled = true, reset = true })
    mem.ours = false
    mem.asked = true
  end
elseif action == 'parse_off' then
  mem.parse = false
elseif action == 'parse_on' then
  mem.parse = true
elseif action == 'lights' then
  local st = tv and tv.status and tv.status()
  if st and not mem.lightsWas then
    mem.lightsWas = { enabled = st.enabled == true, withoutTraffic = st.withoutTraffic == true }
    pcall(tv.setEnabled, true)
    pcall(tv.setWithoutTraffic, true)
  end
  out.lightsWas = mem.lightsWas
  out.isNight = (function()
    local nl = package.loaded['beamngEarth/nightlights']
    local ok, r = pcall(function() return nl and nl.isNight() end)
    return ok and r or nil
  end)()
elseif action == 'stop' then
  if tv and mem.orig then tv.onMessage = mem.orig; mem.orig = nil end
  if mem.lightsWas and tv then
    pcall(tv.setEnabled, mem.lightsWas.enabled)
    pcall(tv.setWithoutTraffic, mem.lightsWas.withoutTraffic)
    mem.lightsWas = nil
  end
  local st = tv and tv.status and tv.status()
  if net and mem.asked and not (st and st.requested) then
    mem.ours = true
    pcall(net.send, { type = 'traffic_visuals', enabled = false })
    mem.ours = false
  end
  -- (Earth's lights, if still asking, turn themselves off at their next 0.5 s check now the setting is restored)
  local sendWas = mem.origSend
  if net and mem.origSend then net.send = mem.origSend; mem.origSend = nil end
  mem.asked = nil
  out.restored = { onMessage = tv ~= nil and (mem.tap == nil or tv.onMessage ~= mem.tap), send = net ~= nil and (sendWas == nil or net.send == sendWas) }
end

out.parse = mem.parse
local st = tvStatus()
if st then push(mem.series, st, 400) end
out.tv = st
do
  local mp, mpts, md = 0, 0, 0
  for _, e in ipairs(mem.series) do
    mp, mpts, md = max(mp, e.pendingPoints or 0), max(mpts, (e.points or 0) + (e.pendingPoints or 0)), max(md, e.deferred or 0)
  end
  out.f = { maxPending = mp, maxPointsPlusPending = mpts, maxDeferred = md, samples = #mem.series }
  if action == 'stop' then out.f.series = mem.series end
end

-- ------------------------------------------------------------------ the player
local pv = world and world.playerVehicle()
local pose = api and api.pose and api.pose()
if not (S and pv and pose) then out.err = 'no mod, player or Earth pose'; return finish(out) end
local pp = pv:getPosition()
local cx, cy, cz = pp.x, pp.y, pp.z
local hd = math.rad(pose.heading or 0)
local hx, hy = math.sin(hd), math.cos(hd)
out.pose = { lat = pose.lat, lon = pose.lon, heading = pose.heading, speed = pose.speed, x = cx, y = cy, z = cz,
  anchorLat = pose.anchorLat, anchorLon = pose.anchorLon }
-- d: heading convention (reach_probe.lua:79: east = sin, north = cos) against the velocity Earth reports
if pose.speed and pose.speed > 3 and pose.ve and pose.vn then
  local c = (hx * pose.ve + hy * pose.vn) / pose.speed
  out.headingCheck = { degOff = floor(math.deg(math.acos(max(-1, min(1, c)))) * 10 + 0.5) / 10 }
  -- and in game coordinates: the car's direction vector vs (sin, cos) of the heading
  local okD, dir = pcall(function() return pv:getDirectionVector() end)
  if okD and dir then
    local l = sqrt(dir.x * dir.x + dir.y * dir.y)
    if l > 0 then
      out.headingCheck.gameDegOff = floor(math.deg(math.acos(max(-1, min(1, (dir.x * hx + dir.y * hy) / l)))) * 10 + 0.5) / 10
    end
  end
end

if action == 'count' then
  local n, nf = 0, 0
  for _, tile in pairs(mem.tiles) do n = n + 1; if tile.far then nf = nf + 1 end end
  local c = os.time()
  local s = mem.settle
  if not s then s = { t0 = c, n = -1, since = c }; mem.settle = s end
  if n ~= s.n then s.n, s.since = n, c end
  local stable = n > 0 and c - s.since >= 12
  local done = stable or c - s.t0 >= 45
  if done then mem.settle = nil end
  return { done = done, tiles = n, near = n - nf, far = nf, waited = c - s.t0, stableS = c - s.since,
    byTimeout = done and not stable or nil }
end

if action == 'parse_off' or action == 'parse_on' or action == 'lights' or action == 'stop' or action == 'request'
    or action == 'request2' then
  return finish(out)
end

-- ------------------------------------------------------------------ tile frame -> game (one affine map per tile)
local function toGame(la, lo, h)
  local a, b, c = api.toGame(la, lo, h)
  if type(a) == 'table' or type(a) == 'cdata' then return a.x, a.y, a.z end
  return a, b, c
end
local akey = tostring(pose.anchorLat) .. ',' .. tostring(pose.anchorLon)
if mem.akey ~= akey then mem.akey, mem.conv, mem.aff = akey, {}, {}; mem.rebases = (mem.rebases or -1) + 1 end
local function affine(tile)
  local f = mem.aff[tile.key]
  if f ~= nil then return f or nil end
  f = false
  pcall(function()
    local A = geodesy.newAnchor(tile.frame[1], tile.frame[2])
    local pz = tonumber(tile.pivot) or 0
    local function g(x, y, z) return toGame(A:worldToGeodetic(x, y, z)) end
    local ox, oy, oz = g(0, 0, pz)
    local ex, ey, ez = g(1000, 0, pz)
    local nx, ny, nz = g(0, 1000, pz)
    local ux, uy, uz = g(0, 0, pz + 50)
    if ox and ex and nx and ux then
      f = { ox, oy, oz, (ex - ox) / 1000, (ey - oy) / 1000, (ez - oz) / 1000, (nx - ox) / 1000, (ny - oy) / 1000,
        (nz - oz) / 1000, (ux - ox) / 50, (uy - oy) / 50, (uz - oz) / 50, pz, g }
    end
  end)
  if f then mem.aff[tile.key] = f end      -- (a failure, e.g. mid-rebase, is tried again next time)
  return f or nil
end
local function apply(f, x, y, z)
  local s = z - f[13]
  return f[1] + f[4] * x + f[7] * y + f[10] * s, f[2] + f[5] * x + f[8] * y + f[11] * s,
    f[3] + f[6] * x + f[9] * y + f[12] * s
end
-- major paths of a tile in game coordinates (cached per tile and anchor); affErr: the affine map vs the exact one
local affErr = 0
local function conv(tile)
  local c = mem.conv[tile.key]
  if c then return c end
  local f = affine(tile)
  if not f then return nil end
  c = {}
  for _, p in ipairs(tile.paths) do
    if MAJOR[p.roadClass] and type(p.points) == 'table' and #p.points >= 2 then
      local xs, ys, zs = {}, {}, {}
      for i, q in ipairs(p.points) do xs[i], ys[i], zs[i] = apply(f, q[1], q[2], q[3] or 0) end
      local q = p.points[#p.points]
      local okE, ex, ey, ez = pcall(f[14], q[1], q[2], q[3] or 0)
      if okE and ex then affErr = max(affErr, sqrt((ex - xs[#xs]) ^ 2 + (ey - ys[#ys]) ^ 2 + (ez - zs[#zs]) ^ 2)) end
      c[#c + 1] = { id = p.id, cls = p.roadClass, off = tonumber(p.offset) or 0, xs = xs, ys = ys, zs = zs, far = tile.far }
    end
  end
  mem.conv[tile.key] = c
  return c
end

-- ------------------------------------------------------------------ item a counts (cheap, every sample)
local nT, nF, nMajor = 0, 0, 0
for _, tile in pairs(mem.tiles) do
  nT = nT + 1
  if tile.far then nF = nF + 1 end
end
local idsMulti, idsNearFar, idsN, idsNpDiff = 0, 0, 0, 0
local idSamples = {}
for id, e in pairs(mem.ids) do
  idsN = idsN + 1
  if e.tiles > 1 then idsMulti = idsMulti + 1 end
  if e.near > 0 and e.far > 0 then idsNearFar = idsNearFar + 1 end
  if e.npDiff then idsNpDiff = idsNpDiff + 1 end
  if #idSamples < 8 then idSamples[#idSamples + 1] = id end
end
local tk, pk = {}, {}
for k in pairs(mem.tileKeys) do tk[#tk + 1] = k end
for k in pairs(mem.pathKeys) do pk[#pk + 1] = k end
table.sort(tk); table.sort(pk)
local pivots = {}
for _, tile in pairs(mem.tiles) do if #pivots < 6 then pivots[#pivots + 1] = tile.pivot end end
out.a = { tilesHeld = nT, farHeld = nF, nearSeen = mem.near, farSeen = mem.far, drops = mem.drops, dups = mem.dups,
  msgs = mem.msgs, tileKeys = tk, pathKeys = pk, fields = mem.fields, ids = idsN, idsInSeveralTiles = idsMulti,
  idsNearAndFar = idsNearFar, idsPointCountDiffers = idsNpDiff, idExamples = idSamples, pivotExamples = pivots,
  firstTileS = (mem.first and mem.askedAt) and floor((mem.first - mem.askedAt) * 10) / 10 or nil, rebases = mem.rebases }

-- ------------------------------------------------------------------ item e (cost)
local function costOut(m)
  local ours, earth, both = {}, {}, {}
  for i, c in ipairs(mem.cost[m]) do ours[i], earth[i], both[i] = c[1], c[2], c[1] + c[2] end
  return { tiles = #ours, oursMs = stats(ours), earthMs = stats(earth), totalMs = stats(both), burstMs = stats(mem.bursts[m]),
    burstsOver1ms = over(mem.bursts[m], 1) }
end
out.e = { on = costOut('on'), off = costOut('off'), preParsed = mem.preParsed, pathOnly = mem.pathOnly, reads = mem.reads,
  readFail = mem.readFail, unreadWhileOff = mem.unread, tapErr = mem.tapErr, tapErrMsg = mem.tapErrMsg }
-- ------------------------------------------------------------------ items f, g
out.g = { sends = mem.sends }

if not mem.askedAt or not (geodesy and api and api.toGame) then
  out.note = 'no tiles asked for yet, or no geodesy / toGame'
  return finish(out)
end
local tA = clock()

-- ------------------------------------------------------------------ reference lines (grid of <= 25 m pieces)
local CELL = 50
local grid = {}
local function addSeg(kind, x0, y0, z0, x1, y1, z1, cw, s0)
  local L = sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
  if L < 0.05 then return end
  local k = max(1, math.ceil(L / 25))
  for j = 0, k - 1 do
    local a, b = j / k, (j + 1) / k
    local ax, ay, bx, by = x0 + (x1 - x0) * a, y0 + (y1 - y0) * a, x0 + (x1 - x0) * b, y0 + (y1 - y0) * b
    local mx, my = (ax + bx) / 2, (ay + by) / 2
    if abs(mx - cx) < 7000 and abs(my - cy) < 7000 then
      local key = floor(mx / CELL) * 1000003 + floor(my / CELL)
      local t = grid[key]
      if not t then t = {}; grid[key] = t end
      t[#t + 1] = { kind, ax, ay, bx, by, z0 + (z1 - z0) * a, z0 + (z1 - z0) * b, cw, s0 and (s0 + L * a) or nil, L / k }
    end
  end
end
local refN = { getMap = 0, server = 0, cw = 0 }
local okM, gm = pcall(map.getMap)
if okM and gm and gm.nodes then
  local seen = {}
  for id, n in pairs(gm.nodes) do
    for oid in pairs(n.links or {}) do
      local o = gm.nodes[oid]
      local k2 = tostring(id) < tostring(oid) and (tostring(id) .. '|' .. tostring(oid)) or (tostring(oid) .. '|' .. tostring(id))
      if o and not seen[k2] then
        seen[k2] = true
        refN.getMap = refN.getMap + 1
        addSeg('getMap', n.pos.x, n.pos.y, n.pos.z, o.pos.x, o.pos.y, o.pos.z)
      end
    end
  end
end
local g = nav and nav.graph and nav.graph()
if g and g.nodes and g.edges then
  for _, e in ipairs(g.edges) do
    local a, b = g.nodes[e[1]], g.nodes[e[2]]
    if a and b then
      refN.server = refN.server + 1
      addSeg('server', a[1], a[2], a[3] or 0, b[1], b[2], b[3] or 0)
    end
  end
end
if S.cor and S.cor.cways then
  for _, cw in pairs(S.cor.cways) do
    local L = cw.line
    if L and L.n then
      for i = 1, L.n - 1 do
        addSeg('cw', L.xs[i], L.ys[i], L.zs[i] or 0, L.xs[i + 1], L.ys[i + 1], L.zs[i + 1] or 0, cw, L.ss[i])
      end
      refN.cw = refN.cw + 1
    end
  end
end

-- nearest aligned reference piece of each kind to (x, y) with direction (dx, dy)
local function nearest(x, y, dx, dy)
  local best = {}
  local gx, gy = floor(x / CELL), floor(y / CELL)
  for ix = gx - 1, gx + 1 do
    for iy = gy - 1, gy + 1 do
      local t = grid[ix * 1000003 + iy]
      if t then
        for _, sg in ipairs(t) do
          local ex, ey = sg[4] - sg[2], sg[5] - sg[3]
          local L = sqrt(ex * ex + ey * ey)
          local cs = L > 0 and (ex * dx + ey * dy) / L or 0
          if (sg[1] == 'cw' and cs > MATCH_COS) or (sg[1] ~= 'cw' and abs(cs) > MATCH_COS) then
            -- only a foot inside the piece: past the end of a reference line nothing is measured (a clamped
            -- foot there would read the distance along the road as an offset)
            local u = ((x - sg[2]) * ex + (y - sg[3]) * ey) / (L * L)
            local px, py = sg[2] + ex * u, sg[3] + ey * u
            local d = sqrt((x - px) ^ 2 + (y - py) ^ 2)
            local b = best[sg[1]]
            if u >= 0 and u <= 1 and d < MATCH_M and (not b or d < b.d) then
              best[sg[1]] = { d = d, z = sg[6] + (sg[7] - sg[6]) * u, cw = sg[8], s = sg[9] and (sg[9] + u * sg[10]) or nil,
                same = (ex * dx + ey * dy) > 0, lat = ((x - px) * ey - (y - py) * ex) / L }
            end
          end
        end
      end
    end
  end
  return best
end

-- ------------------------------------------------------------------ items b, c, d over the major paths
local acc = {}
local function A(name) local t = acc[name]; if not t then t = {}; acc[name] = t end; return t end
local paths, seenId = {}, {}
local nearestAny, nearestAligned, nearestAll = nil, nil, nil
for _, tile in pairs(mem.tiles) do
  local f = affine(tile)
  if f then
    local tx, ty = apply(f, 0, 0, f[13])
    local td = sqrt((tx - cx) ^ 2 + (ty - cy) ^ 2)
    if td < 8000 then
      local c = conv(tile)
      for _, p in ipairs(c or {}) do
        if not seenId[p.id or p] then seenId[p.id or p] = true; paths[#paths + 1] = p end
      end
    end
    -- d: nearest point of any class (tiles whose origin is within 2 km)
    if td < 2000 then
      for _, p in ipairs(tile.paths) do
        if type(p.points) == 'table' then
          for _, q in ipairs(p.points) do
            local x, y = apply(f, q[1], q[2], q[3] or 0)
            local d = sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
            if not nearestAll or d < nearestAll.d then nearestAll = { d = d, cls = p.roadClass, id = p.id } end
          end
        end
      end
    end
  end
end
nMajor = #paths
local RAY_CAP, CAP = 200, 30000      -- rays per band per sample; accumulator cap
for _, p in ipairs(paths) do
  local xs, ys, zs = p.xs, p.ys, p.zs
  local carry = 0
  for i = 1, #xs - 1 do
    local ex, ey = xs[i + 1] - xs[i], ys[i + 1] - ys[i]
    local L = sqrt(ex * ex + ey * ey)
    if L > 0.01 then
      local dx, dy = ex / L, ey / L
      -- d: nearest point, and nearest running the car's way
      local d0 = sqrt((xs[i] - cx) ^ 2 + (ys[i] - cy) ^ 2)
      if not nearestAny or d0 < nearestAny.d then nearestAny = { d = d0, cls = p.cls, id = p.id } end
      if (dx * hx + dy * hy) > 0.9 and (not nearestAligned or d0 < nearestAligned.d) then
        nearestAligned = { d = d0, cls = p.cls, id = p.id, off = p.off }
      end
      local s = carry
      while s < L do
        local t = s / L
        local x, y, z = xs[i] + ex * t, ys[i] + ey * t, zs[i] + (zs[i + 1] - zs[i]) * t
        local dist = sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
        for _, band in ipairs(BANDS) do
          if dist >= band[1] and dist < band[2] then
            local bn = band[3]
            A(bn .. '.samples')[1] = (A(bn .. '.samples')[1] or 0) + 1
            local raw = nearest(x, y, dx, dy)
            -- Earth's drawn line: shifted right of travel by offset (distanttraffic.prepare)
            local drawn = p.off ~= 0 and nearest(x + dy * p.off, y - dx * p.off, dx, dy) or raw
            for _, kind in ipairs({ 'getMap', 'server', 'cw' }) do
              if raw[kind] then push(A(bn .. '.' .. kind .. '.raw'), raw[kind].d, CAP) end
              if drawn[kind] then push(A(bn .. '.' .. kind .. '.drawn'), drawn[kind].d, CAP) end
              if raw[kind] then
                push(A(bn .. '.' .. kind .. '.dzLine'), abs(z - raw[kind].z), CAP)
                push(A(bn .. '.' .. kind .. '.lat'), raw[kind].lat, CAP)
              end
            end
            -- b: z vs the mod's shown height on the matched carriageway, and vs a ray at the point
            local m = raw.cw
            if m and m.cw and ground and m.s then
              local okZ, zs2 = pcall(ground.zShown, m.cw, m.s, nil)
              if okZ and zs2 then push(A(bn .. '.dzShown'), abs(z - zs2), CAP); push(A(bn .. '.dzShownSigned'), z - zs2, CAP) end
            end
            local rb = A(bn .. '.rays')
            if (rb[1] or 0) < RAY_CAP and world and (A(bn .. '.samples')[1] % 3 == 0) then
              rb[1] = (rb[1] or 0) + 1
              local gz = world.groundZ(x, y, z + 20 - 4)
              if gz and not (abs(gz) < 0.01 and abs(z) > 20) and gz > z - 40 then
                push(A(bn .. '.dzRay'), abs(z - gz)); push(A(bn .. '.dzRaySigned'), z - gz)
              else
                A(bn .. '.rayMiss')[1] = (A(bn .. '.rayMiss')[1] or 0) + 1
              end
            end
          end
        end
        s = s + STEP_M
      end
      carry = s - L
    end
  end
end
local function band(bn)
  local r = { samples = (acc[bn .. '.samples'] or {})[1] or 0 }
  for _, kind in ipairs({ 'getMap', 'server', 'cw' }) do
    local raw, dr = acc[bn .. '.' .. kind .. '.raw'], acc[bn .. '.' .. kind .. '.drawn']
    if raw or dr then
      r[kind] = { raw = stats(raw or {}), drawn = stats(dr or {}), rawOver3 = over(raw or {}, 3), drawnOver3 = over(dr or {}, 3),
        latSigned = stats(acc[bn .. '.' .. kind .. '.lat'] or {}), dzLine = stats(acc[bn .. '.' .. kind .. '.dzLine'] or {}) }
    end
  end
  r.dzShown = stats(acc[bn .. '.dzShown'] or {})
  r.dzShownSigned = stats(acc[bn .. '.dzShownSigned'] or {})
  r.dzShownOver2 = over(acc[bn .. '.dzShown'] or {}, 2)
  r.dzRay = stats(acc[bn .. '.dzRay'] or {})
  r.dzRaySigned = stats(acc[bn .. '.dzRaySigned'] or {})
  r.dzRayOver2 = over(acc[bn .. '.dzRay'] or {}, 2)
  r.rayMiss = (acc[bn .. '.rayMiss'] or {})[1]
  return r
end
out.c = { majorPaths = nMajor, refs = refN, affineErrM = floor(affErr * 1000 + 0.5) / 1000 }
for _, b in ipairs(BANDS) do out.c[b[3]] = band(b[3]) end

-- d: the getMap trace end (corridorLoad.buildHere as reach_probe does) to the nearest major skeleton point
local d = { nearestMajor = nearestAny, nearestMajorAligned = nearestAligned, nearestAnyClass = nearestAll }
if cl then
  local okB, cor = pcall(cl.buildHere, 30000, 1)
  local cw = okB and cor and cor.cways and cor.order and cor.cways[cor.order[1]]
  if cw then
    local L = cw.line
    local ex, ey = L.xs[L.n], L.ys[L.n]
    local ux, uy = ex - L.xs[max(1, L.n - 1)], ey - L.ys[max(1, L.n - 1)]
    local ul = max(1e-6, sqrt(ux * ux + uy * uy))
    local g1, g2
    for _, p in ipairs(paths) do
      for i = 1, #p.xs - 1 do
        local dd = sqrt((p.xs[i] - ex) ^ 2 + (p.ys[i] - ey) ^ 2)
        if not g1 or dd < g1.d then g1 = { d = dd, cls = p.cls } end
        local vx, vy = p.xs[i + 1] - p.xs[i], p.ys[i + 1] - p.ys[i]
        local vl = sqrt(vx * vx + vy * vy)
        if vl > 0 and (vx * ux + vy * uy) / (vl * ul) > 0.9 and (not g2 or dd < g2.d) then g2 = { d = dd, cls = p.cls, off = p.off } end
      end
    end
    d.traceLen = floor(L.length)
    d.traceEndFromCar = floor(sqrt((ex - cx) ^ 2 + (ey - cy) ^ 2))
    d.traceEndToSkeleton, d.traceEndToSkeletonAligned = g1, g2
  else
    d.traceErr = tostring(cor)
  end
end
out.d = d
out.sampleMs = floor((clock() - tA) * 10000) / 10

-- ------------------------------------------------------------------ item a: one path or one per direction, joins
if action == 'sample_shape' or action == 'dump' then
  local sg = {}
  local SC = 100
  for pi, p in ipairs(paths) do
    for i = 1, #p.xs - 1, 2 do
      local k = floor(p.xs[i] / SC) * 1000003 + floor(p.ys[i] / SC)
      local t = sg[k]; if not t then t = {}; sg[k] = t end
      t[#t + 1] = { pi, i }
    end
  end
  local rev, par, revSep, parSep = 0, 0, {}, {}
  local joinSame, joinOther, joinNearFar, ends, endsNone = 0, 0, 0, 0, 0
  local ringGap = {}
  for pi, p in ipairs(paths) do
    local n = #p.xs
    if n >= 3 then
      local m = floor(n / 2)
      local x, y = p.xs[m], p.ys[m]
      local dx, dy = p.xs[m + 1] - x, p.ys[m + 1] - y
      local l = sqrt(dx * dx + dy * dy)
      if l > 0 then
        dx, dy = dx / l, dy / l
        local bestR, bestP
        local gx, gy = floor(x / SC), floor(y / SC)
        for ix = gx - 1, gx + 1 do
          for iy = gy - 1, gy + 1 do
            for _, e in ipairs(sg[ix * 1000003 + iy] or {}) do
              if e[1] ~= pi then
                local q = paths[e[1]]
                local j = e[2]
                if j < #q.xs then
                  local vx, vy = q.xs[j + 1] - q.xs[j], q.ys[j + 1] - q.ys[j]
                  local vl = sqrt(vx * vx + vy * vy)
                  if vl > 0 then
                    local c = (vx * dx + vy * dy) / vl
                    local dd = abs((q.xs[j] - x) * dy - (q.ys[j] - y) * dx)       -- across our direction
                    local along = abs((q.xs[j] - x) * dx + (q.ys[j] - y) * dy)
                    if along < 60 and dd < 80 then
                      if c < -0.9 and (not bestR or dd < bestR) then bestR = dd end
                      if c > 0.9 and dd > 0.5 and (not bestP or dd < bestP) then bestP = dd end
                    end
                  end
                end
              end
            end
          end
        end
        if bestR then rev = rev + 1; hist(revSep, floor(bestR + 0.5)) end
        if bestP then par = par + 1; hist(parSep, floor(bestP + 0.5)) end
      end
      -- joins: what starts within 2 m of this path's end (another piece of the same id, another id, near -> far)
      ends = ends + 1
      local ex, ey = p.xs[n], p.ys[n]
      local found, bestGap, gapFar = false, nil, nil
      for qi, q in ipairs(paths) do
        if qi ~= pi then
          local dd = sqrt((q.xs[1] - ex) ^ 2 + (q.ys[1] - ey) ^ 2)
          if dd < 2 then
            found = true
            if q.id == p.id then joinSame = joinSame + 1 else joinOther = joinOther + 1 end
            if q.far ~= p.far then joinNearFar = joinNearFar + 1 end
          end
          if q.far ~= p.far and (not bestGap or dd < bestGap) then bestGap, gapFar = dd, q.far end
        end
      end
      if not found then
        endsNone = endsNone + 1
        if bestGap and bestGap < 200 then hist(ringGap, floor(bestGap / 5) * 5) end
      end
    end
  end
  out.shape = { paths = #paths, withReverseWithin80 = rev, reverseSepM = revSep, withParallelSameDir = par,
    parallelSepM = parSep, ends = ends, endJoinsSameId = joinSame, endJoinsOtherId = joinOther,
    endJoinsAcrossNearFar = joinNearFar, endsWithNoStartWithin2m = endsNone, unjoinedEndGapToOtherRingM = ringGap }
end

-- ------------------------------------------------------------------ dump: fixtures for offline tests
-- every tile held, all classes; points in the tile's own frame at cm; per path dM = its nearest point to the car (m,
-- through the tile's affine map; nil when the map failed). Lat/lon of frames and pose also as %.17g strings
-- (diag.json writes numbers at 8 significant digits, ~0.1 m in latitude)
if action == 'dump' then
  local function full(t)
    if type(t) ~= 'table' then return t ~= nil and string.format('%.17g', t) or nil end
    local r = {}
    for k, v in pairs(t) do r[k] = type(v) == 'number' and string.format('%.17g', v) or v end
    return r
  end
  local H = rawget(_G, 'hwTrafficDev_harness') or package.loaded['hwTrafficDev/harness']
  local key = H and H.st and H.st.key
  local file = H and key and H.path('runs/' .. key .. '/skel_dump_' .. TAG .. '.json')
  local fh = file and H.openAny(file, 'w')
  if not fh then out.err = 'dump: no file (' .. tostring(file) .. ')'; return finish(out) end
  local J = require('hwTraffic/diag').json
  local graph
  if g and g.nodes and g.edges then
    local keep, nodes, edges = {}, {}, {}
    for name, n in pairs(g.nodes) do
      if sqrt((n[1] - cx) ^ 2 + (n[2] - cy) ^ 2) < 1500 then keep[name] = true; nodes[tostring(name)] = n end
    end
    for _, e in ipairs(g.edges) do if keep[e[1]] and keep[e[2]] then edges[#edges + 1] = e end end
    graph = { anchor = g.anchor, anchorFull = full(g.anchor), serial = g.serial, nodes = nodes, edges = edges, mph = g.mph }
  end
  fh:write('{"pose":', J(out.pose), ',"poseFull":', J({ lat = full(pose.lat), lon = full(pose.lon),
    anchorLat = full(pose.anchorLat), anchorLon = full(pose.anchorLon) }), ',"graph":', J(graph or false), ',"tiles":[')
  local sum = { tiles = 0, near = 0, far = 0, paths = 0, points = 0, cls = {}, clsNear = {}, clsFar = {}, noAffine = 0 }
  local first = true
  -- points are written by hand (diag.json sorts the keys of every table: too slow for ~10^5 points)
  local fmt, concat = string.format, table.concat
  local function splice(obj, key, raw)        -- '{...}' + ',"key":raw' before the closing brace
    local js = J(obj)
    return js:sub(1, -2) .. (js == '{}' and '' or ',') .. '"' .. key .. '":' .. raw .. '}'
  end
  for _, tile in pairs(mem.tiles) do
    local f = affine(tile)
    local ps = {}
    for _, p in ipairs(tile.paths) do
      local q = {}
      for k, v in pairs(p) do if k ~= 'points' then q[k] = v end end
      local pts, dmin = {}, nil
      for i, v in ipairs(p.points or {}) do
        local z = v[3] or 0
        pts[i] = fmt('[%.2f,%.2f,%.2f]', v[1], v[2], z)
        if f then
          local x, y = apply(f, v[1], v[2], z)
          local d = (x - cx) ^ 2 + (y - cy) ^ 2
          if not dmin or d < dmin then dmin = d end
        end
      end
      q.dM = dmin and floor(sqrt(dmin)) or nil
      ps[#ps + 1] = splice(q, 'points', '[' .. concat(pts, ',') .. ']')
      local c = tostring(p.roadClass)
      sum.paths = sum.paths + 1
      sum.points = sum.points + #pts
      sum.cls[c] = (sum.cls[c] or 0) + 1
      local side = tile.far and sum.clsFar or sum.clsNear
      side[c] = (side[c] or 0) + 1
    end
    local tx, ty
    if f then tx, ty = apply(f, 0, 0, f[13]) else sum.noAffine = sum.noAffine + 1 end
    local rec = { key = tile.wire, far = tile.far, frame = tile.frame, frameFull = full(tile.frame), pivot = tile.pivot,
      v = tile.v, distM = tx and floor(sqrt((tx - cx) ^ 2 + (ty - cy) ^ 2)) or nil,
      affine = f and { apply(f, 0, 0, tile.pivot or 0) } or nil }
    fh:write(first and '' or ',', splice(rec, 'paths', '[' .. concat(ps, ',') .. ']'))
    first = false
    sum.tiles = sum.tiles + 1
    if tile.far then sum.far = sum.far + 1 else sum.near = sum.near + 1 end
  end
  fh:write(']}')
  fh:close()
  sum.file = 'skel_dump_' .. TAG .. '.json'
  out.dumpSummary = sum
end
return finish(out)
