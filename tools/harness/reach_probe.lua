-- How far ahead can the mod see the road? (Aidan 2026-12-06: "roads using in game generated data often don't extend
-- far from the player"; research thread "Extend generated-road traffic further ahead".) One chunk for the harness
-- `lua {code}` command. @ACTION@ is replaced by the action: 'sample' (measure only), 'request' (ask Earth's server for its
-- distant-traffic routes, as Earth's own night lights do, then measure) or 'stop' (stop asking, unwrap).
-- Changes nothing in the mod. 'request' makes Earth's server build route tiles by day (that cost is what we measure).
--
-- Returned:
--   pose          lat, lon, heading, speed, game x/y
--   cor           the loaded corridor: name, auto ('map' = fallback), length of the player's carriageway ahead of them
--   fallback      how often the map fallback corridor was (re)built since the first sample (S.mapT changes)
--   getMap        the clipped game graph (map.getMap()): nodes, the road traced ahead with corridorLoad.buildHere
--   server        Earth's unclipped server graph (beamngEarth/navgraph graph()): nodes, ms to turn it into a map,
--                 the same trace on it
--   routes        Earth's distant-traffic route tiles seen since 'request': near/far tiles, routes by class, the time
--                 to the first tile, and the player's road chained from route pieces ahead (m, pieces, why it stopped)
--   tv            Earth's own trafficvisuals.status() (to see we did not disturb its lights)
local action = '@ACTION@'
local R = 6378137
local P = function(n) return package.loaded['hwTraffic/' .. n] end
local main = rawget(_G, 'hwTraffic_main')
local S = main and main.S
local world, cl, geo = P('world'), P('corridorLoad'), P('geo')
local api = rawget(_G, 'beamngEarth_api')
local nav = package.loaded['beamngEarth/navgraph']
local tv = package.loaded['beamngEarth/trafficvisuals']
local okNet, net = pcall(require, 'beamngEarth/net')
local out = { t = world and world.now(), action = action }
local mem = rawget(_G, '__hwtReach')
if not mem then mem = { tiles = {}, far = 0, near = 0, drops = 0 }; rawset(_G, '__hwtReach', mem) end
local clock = os.clockhp or os.clock

-- ------------------------------------------------------------------ distant-traffic routes: tap Earth's messages
if action == 'request' and tv and not mem.orig then
  mem.orig = tv.onMessage
  tv.onMessage = function(msg)
    local okT = pcall(function()
      if type(msg) ~= 'table' or type(msg.key) ~= 'string' then return end
      local far = msg.type == 'traffic_far_tile' or msg.type == 'traffic_far_drop'
      local key = far and (msg.key .. ':far') or msg.key
      if msg.type == 'traffic_drop' or msg.type == 'traffic_far_drop' then
        if mem.tiles[key] then mem.tiles[key] = nil; mem.drops = mem.drops + 1 end
      elseif msg.type == 'traffic_tile' or msg.type == 'traffic_far_tile' then
        local data = msg.data
        if not data and type(msg.path) == 'string' then
          data = jsonReadFile(msg.path)
          if type(data) == 'table' then msg.data = data end     -- handed on: Earth does not read the file again
        end
        if type(data) == 'table' and type(data.paths) == 'table' and type(data.frame) == 'table' then
          mem.first = mem.first or clock()
          if far then mem.far = mem.far + 1 else mem.near = mem.near + 1 end
          local keep = {}
          for _, p in ipairs(data.paths) do
            if p.roadClass == 'motorway' or p.roadClass == 'trunk' or p.roadClass == 'primary' then
              keep[#keep + 1] = { id = p.id, cls = p.roadClass, speed = p.speed, points = p.points }
            end
          end
          mem.tiles[key] = { frame = data.frame, all = #data.paths, major = keep, far = far, at = clock() }
        end
      end
    end)
    if not okT then mem.tapErr = (mem.tapErr or 0) + 1 end
    return mem.orig(msg)
  end
end
if action == 'request' and okNet and net and not mem.asked then
  mem.asked, mem.askedAt = net.send({ type = 'traffic_visuals', enabled = true, reset = true }), clock()
end
if action == 'stop' then
  if tv and mem.orig then tv.onMessage = mem.orig; mem.orig = nil end
  local st = tv and tv.status and tv.status()
  -- Earth's own lights keep asking while they want the routes (night, setting on): leave theirs alone
  if okNet and net and mem.asked and not (st and st.requested) then net.send({ type = 'traffic_visuals', enabled = false }) end
  mem.asked = nil
end

-- ------------------------------------------------------------------ the player
local pv = world and world.playerVehicle()
local pose = api and api.pose and api.pose()
if not (S and pv and pose) then out.err = 'no mod, player or Earth pose'; return out end
local pp = pv:getPosition()
local hd = math.rad(pose.heading or 0)
local hx, hy = math.sin(hd), math.cos(hd)       -- east / north unit vector of the car's heading
out.pose = { lat = pose.lat, lon = pose.lon, heading = pose.heading, speed = pose.speed, x = pp.x, y = pp.y }

-- the corridor and the fallback rebuilds
if S.cor then
  local cw = S.playerCw and S.cor.cways[S.playerCw]
  out.cor = { name = S.cor.name, auto = S.cor.auto, on = S.onCorridor,
    ahead = (cw and S.player and S.player.s) and math.floor(cw.line.length - S.player.s) or nil,
    len = cw and math.floor(cw.line.length) or nil }
end
mem.mapT = mem.mapT or S.mapT
if S.mapT and S.mapT ~= mem.lastMapT then mem.rebuilds = (mem.rebuilds or -1) + 1; mem.lastMapT = S.mapT end
out.fallback = { rebuilds = mem.rebuilds or 0, lastAgo = S.mapT and math.floor(world.now() - S.mapT) or nil }

-- ------------------------------------------------------------------ the road traced ahead on a graph
local function traceAhead()
  local t0 = clock()
  local ok, cor, err = pcall(cl.buildHere, 30000, 1)
  local r = { ms = math.floor((clock() - t0) * 10000) / 10 }
  if not ok then r.err = tostring(cor); return r end
  if not cor then r.err = tostring(err); return r end
  local cw = cor.cways[cor.order[1]]
  r.ahead = math.floor(cw.line.length)
  local n = cw.line.n
  local ex, ey = cw.line.xs[n] - pp.x, cw.line.ys[n] - pp.y
  r.endStraight = math.floor(math.sqrt(ex * ex + ey * ey))
  r.carriageways = #cor.order
  return r
end
local okM, gm = pcall(map.getMap)
local nm = 0
if okM and gm and gm.nodes then for _ in pairs(gm.nodes) do nm = nm + 1 end end
out.getMap = { nodes = nm, trace = cl and traceAhead() or nil }

local g = nav and nav.graph and nav.graph()
if g and g.nodes and g.edges then
  local t0 = clock()
  local okN, nodes = pcall(nav.toNodes, g, nil, 0, nav.rules and nav.rules.rightHandDrive)
  local ms = (clock() - t0) * 1000
  local ns, maxAhead = 0, 0
  for _, n in pairs(g.nodes) do
    ns = ns + 1
    local a = (n[1] - pp.x) * hx + (n[2] - pp.y) * hy
    if a > maxAhead then maxAhead = a end
  end
  out.server = { nodes = ns, edges = #g.edges, toNodesMs = math.floor(ms * 10) / 10, boxAhead = math.floor(maxAhead) }
  if okN and nodes then
    local orig = map.getMap
    map.getMap = function() return { nodes = nodes } end
    local okT, tr = pcall(traceAhead)
    map.getMap = orig
    out.server.trace = okT and tr or { err = tostring(tr) }
  else
    out.server.err = tostring(nodes)
  end
else
  out.server = { err = nav and 'no graph yet' or 'beamngEarth/navgraph not loaded' }
end

-- ------------------------------------------------------------------ routes: chain the player's road ahead
local function ll(frame, x, y)       -- tile ENU (m) -> lat, lon (equirectangular: ~3 m off at 6 km, enough here)
  local lat0 = frame[1]
  return lat0 + math.deg(y / R), frame[2] + math.deg(x / (R * math.cos(math.rad(lat0))))
end
local function en(lat, lon)          -- lat, lon -> metres east / north of the player
  return math.rad(lon - pose.lon) * R * math.cos(math.rad(pose.lat)), math.rad(lat - pose.lat) * R
end
if mem.askedAt then
  local list, byClass, nTiles, nFar = {}, {}, 0, 0
  for _, tile in pairs(mem.tiles) do
    nTiles = nTiles + 1
    if tile.far then nFar = nFar + 1 end
    for _, p in ipairs(tile.major) do
      local pts = {}
      for i, q in ipairs(p.points) do
        local la, lo = ll(tile.frame, q[1], q[2])
        local e, n = en(la, lo)
        pts[i] = { e, n }
      end
      if #pts >= 2 then
        list[#list + 1] = { id = p.id, cls = p.cls, pts = pts }
        byClass[p.cls] = (byClass[p.cls] or 0) + 1
      end
    end
  end
  local r = { tiles = nTiles, farTiles = nFar, near = mem.near, far = mem.far, drops = mem.drops, byClass = byClass,
    firstTileS = mem.first and math.floor((mem.first - mem.askedAt) * 10) / 10 or nil, tapErr = mem.tapErr }
  -- start: the route point nearest the player (within 25 m) whose direction there is the car's (cos > 0.8)
  local best, bi, bd
  for _, rt in ipairs(list) do
    for i = 1, #rt.pts - 1 do
      local a, b = rt.pts[i], rt.pts[i + 1]
      local dx, dy = b[1] - a[1], b[2] - a[2]
      local L = math.sqrt(dx * dx + dy * dy)
      if L > 0.1 and (dx * hx + dy * hy) / L > 0.8 then
        local t = math.max(0, math.min(1, -(a[1] * dx + a[2] * dy) / (L * L)))
        local px, py = a[1] + dx * t, a[2] + dy * t
        local d = math.sqrt(px * px + py * py)
        if d < 25 and (not bd or d < bd) then best, bi, bd = rt, i, d end
      end
    end
  end
  if best then
    -- follow: from a piece's last point to the piece starting within JOIN_M, heading on (cos > 0.7), same class first
    local JOIN_M = 15
    local used, len, pieces, cur, from = { [best] = true }, 0, 1, best, bi
    local why = 'no piece starts at the end'
    for _ = 1, 400 do
      for i = from, #cur.pts - 1 do
        local a, b = cur.pts[i], cur.pts[i + 1]
        len = len + math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
      end
      local n = #cur.pts
      local e, ep = cur.pts[n], cur.pts[n - 1]
      local ux, uy = e[1] - ep[1], e[2] - ep[2]
      local ul = math.max(1e-6, math.sqrt(ux * ux + uy * uy))
      local nxt, score
      for _, rt in ipairs(list) do
        if not used[rt] then
          local s0, s1 = rt.pts[1], rt.pts[2]
          local gap = math.sqrt((s0[1] - e[1]) ^ 2 + (s0[2] - e[2]) ^ 2)
          if gap < JOIN_M then
            local vx, vy = s1[1] - s0[1], s1[2] - s0[2]
            local c = (vx * ux + vy * uy) / (ul * math.max(1e-6, math.sqrt(vx * vx + vy * vy)))
            local sc = c + (rt.cls == cur.cls and 1 or 0) - gap / 100
            if c > 0.7 and (not score or sc > score) then nxt, score = rt, sc end
          end
        end
      end
      if not nxt then
        local reach = math.sqrt(e[1] ^ 2 + e[2] ^ 2)
        why = string.format('%s at %.0f m straight-line (send ring %s)', why, reach, reach > 5000 and 'far' or 'near')
        break
      end
      used[nxt], cur, from, pieces = true, nxt, 1, pieces + 1
    end
    r.chain = { start = best.id, cls = best.cls, startOff = math.floor(bd * 10) / 10, ahead = math.floor(len),
      pieces = pieces, stop = why }
  else
    r.chain = { err = 'no major route within 25 m running the car\'s way' }
  end
  out.routes = r
end
if tv and tv.status then
  local okS, st = pcall(tv.status)
  if okS and st then
    out.tv = { requested = st.requested, capable = st.capable, enabled = st.enabled, tiles = st.tiles,
      routes = st.routes, pendingPoints = st.pendingPoints, deferred = st.deferredTiles, cars = st.cars }
  end
end
return out
