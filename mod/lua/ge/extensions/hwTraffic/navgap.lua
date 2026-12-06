-- hwTraffic navgap: where the game's road graph has no road along our carriageway.
-- I-90 drive 2026-12-03 (Vantage): BeamNG.Earth's road graph leaves out 75-150 m stretches of I-90 (bridges over
-- ravines); there the nearest game road is 100+ m away. A soft-body car routed across such a gap (ai.driveUsingPath
-- with waypoints on both sides) was sent round by another road or straight off the freeway: one crashed, and the
-- player's own test car left the road there (owner: "cars driving off the road near I-90 by the Columbia river").
-- Every STEP m round the player each carriageway is checked once with map.findClosestRoad (a few a frame); a sample
-- farther than GAP_M from any game road is a gap. real.lua plans no route across one, tiers.lua keeps cars about to
-- cross one on the model (LOD 0 / LOD 1, which follow our line and need no road graph).
-- It asks the game's own map, never earthroads.map(): soft bodies drive the game's graph, so a road only Earth's whole
-- graph has is still a gap for them.
local M = {}

M.STEP = 25
M.GAP_M = 8
-- Only round the player: the game's road graph is there only about 450 m round the player, so a sample checked
-- farther out found no road and was marked a gap for good (I-405 drive 2026-12-03: every car ahead was kept off
-- soft-body physics, none was bound in 8 minutes). Was 1500. A sample first checked near the edge of that and
-- found bad is checked once more when the player is within RECHECK_M of it (the graph there may have been filling).
M.RANGE_M = 250
M.RECHECK_M = 120
M.state = {}          -- cwId -> { line, bad = { [i] = true | false } }
M.stats = { checks = 0, gaps = 0 }

local floor = math.floor

local function st(cw)
  local g = M.state[cw.id]
  if not g or g.line ~= cw.line then g = { line = cw.line, bad = {}, sure = {} }; M.state[cw.id] = g end
  return g
end

function M.reset() M.state = {} end

-- check up to `budget` unknown samples nearest sCentre first; returns the number used
function M.update(cw, sCentre, budget, closest)
  local g = st(cw)
  local geo = require('hwTraffic/geo')
  closest = closest or function(x, y, z)
    local mp = rawget(_G, 'map')
    if not (mp and mp.findClosestRoad) then return nil end
    local ok, n1, n2, d = pcall(mp.findClosestRoad, vec3(x, y, z))
    if not (ok and n1) then return nil end
    -- 2026-12-04 drive (I-80 UT: a "road graph gap" every ~5 s, close cars dropped to the model 1.5 m from the player):
    -- the distance is 3D, and the height asked at (the profile) can be metres off the graph's. A gap is about the
    -- plan: the distance in plan to the edge found
    local okm, m = pcall(mp.getMap)
    local nodes = okm and m and m.nodes
    local a, b = nodes and n1 and nodes[n1], nodes and n2 and nodes[n2]
    if a and b and a.pos and b.pos then
      local ax, ay, ex, ey = a.pos.x, a.pos.y, b.pos.x - a.pos.x, b.pos.y - a.pos.y
      local l2 = ex * ex + ey * ey
      local t = l2 > 0 and math.max(0, math.min(1, ((x - ax) * ex + (y - ay) * ey) / l2)) or 0
      local px, py = ax + ex * t - x, ay + ey * t - y
      return math.sqrt(px * px + py * py)
    end
    return d
  end
  local i0 = floor(sCentre / M.STEP + 0.5)
  local n = floor(cw.line.length / M.STEP)
  local used = 0
  for k = 0, floor(M.RANGE_M / M.STEP) do
    for _, i in ipairs(k == 0 and { i0 } or { i0 + k, i0 - k }) do
      local again = g.bad[i] and not g.sure[i] and math.abs(i * M.STEP - sCentre) < M.RECHECK_M
      if again then g.sure[i] = true; g.bad[i] = nil; M.stats.gaps = M.stats.gaps - 1 end
      if i >= 0 and i <= n and g.bad[i] == nil then
        if used >= budget then return used end
        used = used + 1
        local x, y, z = geo.sample(cw.line, i * M.STEP, 0)
        local zr = require('hwTraffic/ground').at(cw, i * M.STEP) or z
        local d = closest(x, y, zr + 1)
        M.stats.checks = M.stats.checks + 1
        if math.abs(i * M.STEP - sCentre) < M.RECHECK_M then g.sure[i] = true end
        if d == nil then
          g.bad[i] = false                 -- no road graph at all (a stock map without one): not a gap
        else
          g.bad[i] = d > M.GAP_M
          if g.bad[i] then M.stats.gaps = M.stats.gaps + 1 end
        end
      end
    end
  end
  return used
end

-- the first gap sample in [s0, s1] (its s), or nil; unchecked samples count as road
function M.first(cw, s0, s1)
  local g = M.state[cw.id]
  if not g or g.line ~= cw.line then return nil end
  for i = floor(s0 / M.STEP), floor(s1 / M.STEP) + 1 do
    if g.bad[i] then return i * M.STEP end
  end
  return nil
end

-- Every edge at a node, both ways. BeamNG stores a one-way link only under its outNode (nodes[out].links[in]: probe
-- M0, test_build_here_oneway), so nodes[x].links misses the one-way links leaving x. The runway walk below looked for
-- the way on in nodes[x].links alone: on a motorway (one-way carriageways, nodes every few tens of metres) it found
-- none, called nearly every route node a 'dead-end cut' and soft bodies got no route (0.12.0, #116: they drove on
-- in a straight line). idx[x][other] = edge, built once per graph table (and again after a second).
local IDX = setmetatable({}, { __mode = 'k' })
local function linksAt(nodes)
  local c = IDX[nodes]
  local t = os.clock()
  if c and t - c.t < 1.0 then return c.idx end
  local idx = {}
  for id, nd in pairs(nodes) do
    if type(nd) == 'table' and type(nd.links) == 'table' then
      local mine = idx[id]
      if not mine then mine = {}; idx[id] = mine end
      for other, e in pairs(nd.links) do
        mine[other] = e
        local theirs = idx[other]
        if not theirs then theirs = {}; idx[other] = theirs end
        if theirs[id] == nil then theirs[id] = e end
      end
    end
  end
  IDX[nodes] = { t = t, idx = idx }
  return idx
end
M.linksAt = linksAt

local function resolveOutNode(nodes, e)
  if e.outNode then return e.outNode end
  if not e.inNode then return nil end
  local at = linksAt(nodes)[e.inNode]
  if not at then return nil end
  for nb, link in pairs(at) do
    if link == e then return nb end
  end
  return nil
end

local function edgeEnds(nodes, e, fallbackIn, fallbackOut)
  local ip, op = e and e.inPos, e and e.outPos
  local inId = e and e.inNode or fallbackIn
  local outId = (e and resolveOutNode(nodes, e)) or fallbackOut
  if not (ip and op) then
    local na = inId and nodes[inId]
    local nb = outId and nodes[outId]
    ip = ip or (na and na.pos)
    op = op or (nb and nb.pos)
  end
  if not (ip and op) then return nil end
  local dx, dy = op.x - ip.x, op.y - ip.y
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 0.05 then return nil end
  return ip.x, ip.y, op.x, op.y, dx / len, dy / len, len, inId, outId
end

function M.sameWayCount(lanes, alongOut)
  if type(lanes) ~= 'string' then return 1 end
  local ch = alongOut and '%+' or '%-'
  local _, n = lanes:gsub(ch, '')
  return n
end

-- Pure: true when at least `minRunwayM` of connected drivable edges continue forward from `(cx, cy)`
-- along `startEdge` in direction `alongOut`. Prevents binds from materializing onto dead-end cut stubs.
function M.hasConnectedRunway(nodes, startEdge, cx, cy, alongOut, minRunwayM)
  minRunwayM = tonumber(minRunwayM) or 200
  if minRunwayM <= 0 then return true end
  if type(nodes) ~= 'table' or type(startEdge) ~= 'table' then return false end
  if startEdge.oneWay and not alongOut then return false end
  if type(startEdge.lanes) == 'string' and M.sameWayCount(startEdge.lanes, alongOut) < 1 then return false end
  local ix, iy, ox, oy, ex, ey, _, sInId, sOutId = edgeEnds(nodes, startEdge)
  if not ix then return false end
  local destx, desty, curHx, curHy, destName
  if alongOut then
    destx, desty, curHx, curHy, destName = ox, oy, ex, ey, sOutId
  else
    destx, desty, curHx, curHy, destName = ix, iy, -ex, -ey, sInId
  end
  local acc = math.sqrt((destx - cx) ^ 2 + (desty - cy) ^ 2)
  if acc >= minRunwayM then return true end
  local visited = { [startEdge] = true }
  local steps = 0
  while destName and acc < minRunwayM and steps < 24 do
    steps = steps + 1
    local links = linksAt(nodes)[destName]
    if not links then break end
    local bestE, bestDot, bestLen, bestHx, bestHy, bestDest = nil, 0.5, 0, 0, 0, nil
    for otherId, e2 in pairs(links) do
      if not visited[e2] then
        local _, _, _, _, nex, ney, nel, inId, outId = edgeEnds(nodes, e2, destName, otherId)
        if nex then
          local toward2 = (inId and inId == destName) or (not inId and true)
          if not (e2.oneWay and not toward2)
              and (type(e2.lanes) ~= 'string' or M.sameWayCount(e2.lanes, toward2) >= 1) then
            local hx2, hy2 = nex, ney
            if not toward2 then hx2, hy2 = -nex, -ney end
            local cdot = hx2 * curHx + hy2 * curHy
            if cdot > bestDot then
              bestE, bestDot, bestLen = e2, cdot, nel
              bestHx, bestHy = hx2, hy2
              bestDest = toward2 and (outId or otherId) or inId
            end
          end
        end
      end
    end
    if not bestE then break end
    visited[bestE] = true
    acc = acc + bestLen
    curHx, curHy, destName = bestHx, bestHy, bestDest
  end
  return acc >= minRunwayM
end

-- Check both corridor length and connected game road-graph runway ahead of `s` on `cw`.
-- Returns true when safe (or when no road graph is present); false, reason on a dead-end cut stub.
function M.hasRunwayAt(cw, s, minRunwayM, mapData, closestFn)
  minRunwayM = tonumber(minRunwayM) or 200
  if minRunwayM <= 0 then return true end
  local corridor = require('hwTraffic/corridor')
  if not corridor.hasRunway(cw, s, minRunwayM) then return false, 'corridor end' end
  local mp = rawget(_G, 'map')
  local m = mapData
  if not m and mp and type(mp.getMap) == 'function' then
    local ok, got = pcall(mp.getMap)
    if ok then m = got end
  end
  if not (m and type(m.nodes) == 'table' and next(m.nodes) ~= nil) then return true end
  local geo = require('hwTraffic/geo')
  local x, y, z, dx, dy = geo.sample(cw.line, s, 0)
  if not x then return false, 'no sample' end
  local zr = require('hwTraffic/ground').at(cw, s) or z
  local n1, n2
  if closestFn then
    n1, n2 = closestFn(x, y, zr + 1)
  elseif mp and type(mp.findClosestRoad) == 'function' then
    local ok, a, b = pcall(mp.findClosestRoad, vec3(x, y, zr + 1))
    if ok then n1, n2 = a, b end
  else
    return true
  end
  if not (n1 and n2) then return false, 'dead-end cut' end
  local a, b = m.nodes[n1], m.nodes[n2]
  local e = a and b and ((a.links and a.links[n2]) or (b.links and b.links[n1]))
  if not e then return false, 'dead-end cut' end
  local inId = e.inNode or n1
  local outId = resolveOutNode(m.nodes, e) or (inId == n1 and n2 or n1)
  local inNode, outNode = m.nodes[inId], m.nodes[outId]
  if not (inNode and outNode and inNode.pos and outNode.pos) then return false, 'dead-end cut' end
  local ex, ey = outNode.pos.x - inNode.pos.x, outNode.pos.y - inNode.pos.y
  local el = math.sqrt(ex * ex + ey * ey)
  if el < 0.05 then return false, 'dead-end cut' end
  local t = math.max(0, math.min(1, ((x - inNode.pos.x) * ex + (y - inNode.pos.y) * ey) / (el * el)))
  local px, py = inNode.pos.x + t * ex - x, inNode.pos.y + t * ey - y
  if math.sqrt(px * px + py * py) > 25 then return true end
  local dot = (ex * dx + ey * dy) / el
  if math.abs(dot) < 0.5 then return true end
  local alongOut = dot >= 0
  if not M.hasConnectedRunway(m.nodes, e, x, y, alongOut, minRunwayM) then
    return false, 'dead-end cut'
  end
  return true
end

return M
