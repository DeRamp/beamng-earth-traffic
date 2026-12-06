-- Why does the game's road graph give only ~0.1 km at the AK-2 start (diag-skel-ak2, 2026-12-06: "built from the road
-- graph: 1 carriageways, 0.1 km" for 300 s; MAP_MIN_M 300)? Read-only evidence for a later fix, no mod change.
-- Returns one JSON string (the harness cuts returned tables at depth 4 / 200 keys):
--   pose        the player (Earth pose and game position / direction)
--   getMap      map.getMap() nodes within 600 m (pos, radius, links with their fields)
--   server      Earth's server graph (beamngEarth/navgraph graph()) nodes within 1.5 km and the edges between them
--   walks       corridorLoad.buildHere's two walks replayed with walk()'s rules (corridorLoad.lua walk(): next node =
--               the neighbour with the largest dot > 0.7, not against a one-way link, drivability >= 0.25), each
--               with the node it stopped at and why, and every candidate seen there
local sqrt = math.sqrt
local P = function(n) return package.loaded['hwTraffic/' .. n] end
local world = P('world')
local api = rawget(_G, 'beamngEarth_api')
local nav = package.loaded['beamngEarth/navgraph']
local out = { t = world and world.now() }
local function finish(o)
  local okJ, js = pcall(function() return require('hwTraffic/diag').json(o) end)
  if okJ then return js end
  return { err = 'json: ' .. tostring(js) }
end
local veh = world and world.playerVehicle()
if not veh then out.err = 'no player'; return finish(out) end
local p, _, d = world.vehPose(veh)
local pose = api and api.pose and api.pose()
out.pose = { lat = pose and pose.lat, lon = pose and pose.lon, heading = pose and pose.heading,
  anchorLat = pose and pose.anchorLat, anchorLon = pose and pose.anchorLon, x = p.x, y = p.y, z = p.z, dx = d.x, dy = d.y }

local okM, m = pcall(map.getMap)
if not (okM and m and m.nodes) then out.err = 'no getMap'; return finish(out) end
local function dist(q) return sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2) end
local gm, nAll = {}, 0
for id, n in pairs(m.nodes) do
  nAll = nAll + 1
  if n.pos and dist(n.pos) < 600 then
    local links = {}
    for oid, l in pairs(n.links or {}) do
      local c = {}
      for k, v in pairs(l) do
        local t = type(v)
        if t == 'number' or t == 'string' or t == 'boolean' then c[k] = v end
      end
      links[tostring(oid)] = c
    end
    gm[tostring(id)] = { x = n.pos.x, y = n.pos.y, z = n.pos.z, radius = n.radius, links = links }
  end
end
out.getMap = { nodesTotal = nAll, nodes = gm }

-- the walk, as corridorLoad.lua walk() (read-only copy, with the reason it stops)
local outIdx = {}
for a, nd in pairs(m.nodes) do
  for b, l in pairs(nd.links or {}) do
    if not (m.nodes[b] and m.nodes[b].links and m.nodes[b].links[a]) then
      outIdx[b] = outIdx[b] or {}
      outIdx[b][a] = l
    end
  end
end
local function getLink(a, b)
  local na = m.nodes[a]
  local l = na and na.links and na.links[b]
  if l then return l end
  local nb = m.nodes[b]
  return nb and nb.links and nb.links[a] or nil
end
local function neighbours(n)
  local r = {}
  for nb, l in pairs(m.nodes[n].links or {}) do r[nb] = l end
  for nb, l in pairs(outIdx[n] or {}) do if not r[nb] then r[nb] = l end end
  return r
end
local function walk(a, b, len, reverse)
  local steps, prev, cur, total = {}, a, b, 0
  local why, last = 'length reached', nil
  for _ = 1, 20000 do
    if total >= len then break end
    local pc = m.nodes[cur] and m.nodes[cur].pos
    if not pc then why = 'next node missing from the graph'; break end
    local pp = m.nodes[prev].pos
    local dx, dy = pc.x - pp.x, pc.y - pp.y
    local dl = sqrt(dx * dx + dy * dy)
    total = total + dl
    steps[#steps + 1] = { node = tostring(cur), m = math.floor(total * 10) / 10 }
    local hx, hy = dx / math.max(dl, 1e-6), dy / math.max(dl, 1e-6)
    local best, bestDot = nil, 0.7
    local cands = {}
    for nb, l in pairs(neighbours(cur)) do
      if nb ~= prev then
        local pn = m.nodes[nb].pos
        local ex, ey = pn.x - pc.x, pn.y - pc.y
        local el = sqrt(ex * ex + ey * ey)
        local dot = (ex * hx + ey * hy) / math.max(el, 1e-6)
        local inbound = l.oneWay and l.inNode and l.inNode ~= cur
        local against = (l.oneWay and l.inNode and (reverse and not inbound or not reverse and inbound)) and true or false
        local dr = l.drivability or 1
        local c = { node = tostring(nb), dot = math.floor(dot * 1000) / 1000, oneWay = l.oneWay, against = against,
          drivability = l.drivability, len = math.floor(el * 10) / 10 }
        c.rejected = against and 'against one-way' or (dot <= 0.7 and 'dot <= 0.7') or (dr < 0.25 and 'drivability < 0.25') or nil
        cands[#cands + 1] = c
        if not against and dot > bestDot and dr >= 0.25 then best, bestDot = nb, dot end
      end
    end
    last = { node = tostring(cur), x = pc.x, y = pc.y, fromPlayer = math.floor(dist(pc)), candidates = cands,
      heading = { hx, hy } }
    if not best then
      if #cands == 0 then why = 'end of graph (no neighbour but the one we came from)'
      else
        local kinds = {}
        for _, c in ipairs(cands) do kinds[c.rejected or '?'] = true end
        local ks = {}
        for k in pairs(kinds) do ks[#ks + 1] = k end
        table.sort(ks)
        why = 'no neighbour taken: ' .. table.concat(ks, ', ')
      end
      break
    end
    prev, cur = cur, best
  end
  return { metres = math.floor(total), nodes = #steps, why = why, stop = last, steps = steps }
end
local okR, n1, n2 = pcall(map.findClosestRoad, p)
if okR and n1 and n2 then
  local p1, p2 = m.nodes[n1].pos, m.nodes[n2].pos
  if (p2.x - p1.x) * d.x + (p2.y - p1.y) * d.y < 0 then n1, n2 = n2, n1 end
  out.start = { n1 = tostring(n1), n2 = tostring(n2), d1 = math.floor(dist(p1)), d2 = math.floor(dist(p2)) }
  out.walks = { ahead = walk(n1, n2, 30000), behind = walk(n2, n1, 3000, true) }
else
  out.start = { err = 'map.findClosestRoad: no road near the player' }
end

-- Earth's server graph round the player, and does it go on where the game graph stops
local g = nav and nav.graph and nav.graph()
if g and g.nodes and g.edges then
  local keep, nodes, edges, nS = {}, {}, {}, 0
  for name, n in pairs(g.nodes) do
    nS = nS + 1
    if sqrt((n[1] - p.x) ^ 2 + (n[2] - p.y) ^ 2) < 1500 then keep[name] = true; nodes[tostring(name)] = n end
  end
  for _, e in ipairs(g.edges) do if keep[e[1]] and keep[e[2]] then edges[#edges + 1] = e end end
  out.server = { anchor = g.anchor, serial = g.serial, nodesTotal = nS, edgesTotal = #g.edges, nodes = nodes, edges = edges }
  -- server nodes within 15 m of each walk's stop node, with their edge count
  for _, w in pairs(out.walks or {}) do
    if w.stop then
      local near = {}
      local deg = {}
      for _, e in ipairs(g.edges) do deg[e[1]] = (deg[e[1]] or 0) + 1; deg[e[2]] = (deg[e[2]] or 0) + 1 end
      for name, n in pairs(g.nodes) do
        local dd = sqrt((n[1] - w.stop.x) ^ 2 + (n[2] - w.stop.y) ^ 2)
        if dd < 15 then near[#near + 1] = { node = tostring(name), d = math.floor(dd * 10) / 10, edges = deg[name] or 0 } end
      end
      w.serverNearStop = near
    end
  end
  local okS, st = pcall(nav.status)
  if okS and type(st) == 'table' then out.navStatus = { nodes = st.nodes, edges = st.edges, applies = st.applies } end
else
  out.server = { err = nav and 'no server graph yet' or 'beamngEarth/navgraph not loaded' }
end
return finish(out)
