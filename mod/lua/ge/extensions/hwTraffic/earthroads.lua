-- hwTraffic earthroads: one place for everything BeamNG.Earth tells us about roads (plan "Earth road data across the
-- whole mod", 2026-12-06; Aidan: "roads using in game generated data often don't extend far from the player").
--
-- Stage 1: Earth's unclipped server road graph. The game's own graph (map.getMap()) is Earth's graph clipped to the
-- 1 km terrain block minus 60 m: a road traced on it ends 450-700 m ahead. Earth keeps the whole graph it built
-- (beamngEarth/navgraph graph(): +-1100 m round a centre up to 500 m ahead of the car), moved to game coordinates at
-- every rebase. Probe 2026-12-06 (AK-2 Fairbanks, Earth 1.11.1): traced 1,091-1,543 m ahead where the game's graph gave
-- 57-356 m. That graph is not part of Earth's modding API: every read is guarded, and without it (another Earth
-- version, a stock map) M.map() is the game's own map, as before.
--
-- M.update(budgetMs) turns a new graph into the game's map shape ({ nodes = { name -> { pos, radius, links } } },
-- links as Earth's own navgraph.toNodes makes them, unclipped and uncompacted) in a coroutine, a slice a frame (one go
-- measured 6-41 ms on Aidan's PC). A rebase gives a new graph table with the same serial (Earth navgraph.lua
-- transform), so a graph is known by its table, not its serial. M.map() returns an object with the two calls the mod
-- uses, getMap() and findClosestRoad(pos) (a grid index of the graph's links); both come from the same graph, never
-- one from Earth's and one from the game's.
local M = {}

M.ON = true               -- config.t.earthRoads can turn it off (main.lua)
M.CELL_M = 50             -- grid cell of the link index
M.SEARCH_M = 200          -- findClosestRoad looks this far at most (the game's answers any distance; callers check)
M.SLICE = 100             -- items converted between clock checks (300: up to 11 ms frames, AK-2 cost run)
M.BUDGET_MS = 1.5         -- conversion time a frame (main.lua)
M.MAX_GRADE = 0.45        -- Earth leaves steeper links out (navgraph.MAX_GRADE, GitHub #131)

M.stats = { builds = 0, lastMs = 0, maxMs = 0, nodes = 0, links = 0, errors = 0, frames = 0 }
M.lastErr = nil

local cur = nil           -- { src = graph table, nodes, grid, leftHand }
local job = nil           -- { src, co, ms, frames }
local floor, sqrt, max, min, abs = math.floor, math.sqrt, math.max, math.min, math.abs
local clock = os.clockhp or os.clock

function M.reset() cur, job = nil, nil end

-- Earth's navgraph module and its graph, or nil (no Earth, another version, no graph yet)
local function earthGraph()
  local ng = package.loaded['beamngEarth/navgraph']
  if type(ng) ~= 'table' or type(ng.graph) ~= 'function' then return nil end
  local ok, g = pcall(ng.graph)
  if not ok or type(g) ~= 'table' or type(g.nodes) ~= 'table' or type(g.edges) ~= 'table' then return nil end
  local leftHand = type(ng.rules) == 'table' and ng.rules.rightHandDrive == true
  return g, leftHand
end
M.earthGraph = earthGraph

local function lanes(out, back, leftHand)        -- Earth's navgraph.lanes
  local plus, minus = string.rep('+', tonumber(out) or 0), string.rep('-', tonumber(back) or 0)
  return leftHand and (plus .. minus) or (minus .. plus)
end

local function key(i, j) return i * 1000003 + j end

-- Pure (a coroutine when yield is given): graph g ({ nodes = { name -> { x, y, z, radius } }, edges = { { a, b,
-- oneWay (1/0), out, back, speed, drivability, inRadius, outRadius?, posted?, ... } } }) to the game's map shape and
-- a grid of its links.
function M.convert(g, leftHand, yield)
  local nodes, grid, nn, nl, steps = {}, {}, 0, 0, 0
  local C = M.CELL_M
  local function step()
    steps = steps + 1
    if yield and steps % M.SLICE == 0 then yield() end
  end
  local function node(name)
    local t = nodes[name]
    if t then return t end
    local n = g.nodes[name]
    if type(n) ~= 'table' or not tonumber(n[1]) or not tonumber(n[2]) then return nil end
    t = { pos = vec3(n[1], n[2], tonumber(n[3]) or 0), radius = tonumber(n[4]) or 4, links = {} }
    nodes[name], nn = t, nn + 1
    return t
  end
  for _, e in ipairs(g.edges) do
    step()
    local a, b = e[1], e[2]
    if a ~= nil and b ~= nil and a ~= b then
      local na, nb = g.nodes[a], g.nodes[b]
      local steep = type(na) == 'table' and type(nb) == 'table' and tonumber(na[3]) and tonumber(nb[3])
        and abs(na[3] - nb[3]) > M.MAX_GRADE * max(sqrt((na[1] - nb[1]) ^ 2 + (na[2] - nb[2]) ^ 2), 1)
      local A, B = (not steep) and node(a), (not steep) and node(b)
      if A and B and not A.links[b] then
        local l = { drivability = tonumber(e[7]) or 1, oneWay = e[3] == 1 or e[3] == true,
          lanes = lanes(e[4], e[5], leftHand), speedLimit = tonumber(e[6]), inNode = a, outNode = b,
          inPos = A.pos, outPos = B.pos, inRadius = tonumber(e[8]), outRadius = tonumber(e[9]) or tonumber(e[8]),
          posted = tonumber(e[10]), rough = e[11] == true, rumble = e[12] == true }
        A.links[b], B.links[a] = l, l
        nl = nl + 1
        -- every cell the link's box (+ its width) touches
        local r = max(A.radius, B.radius)
        for i = floor((min(A.pos.x, B.pos.x) - r) / C), floor((max(A.pos.x, B.pos.x) + r) / C) do
          for j = floor((min(A.pos.y, B.pos.y) - r) / C), floor((max(A.pos.y, B.pos.y) + r) / C) do
            local k = key(i, j)
            local c = grid[k]
            if not c then c = {}; grid[k] = c end
            c[#c + 1] = { a, b }
          end
        end
      end
    end
  end
  return { nodes = nodes, grid = grid, nodeCount = nn, linkCount = nl }
end

-- Pure: the nearest link of a converted graph to p (3D, as the game's: an overpass right above is not the nearest),
-- as the game's findClosestRoad answers: the two node names (the nearer end first) and the distance; nil past SEARCH_M.
function M.closest(conv, p)
  local C = M.CELL_M
  local ci, cj = floor(p.x / C), floor(p.y / C)
  local pz = p.z or 0
  local best, bestA, bestB
  local seen = {}
  local rings = math.ceil(M.SEARCH_M / C)
  for ring = 0, rings do
    for i = ci - ring, ci + ring do
      for j = cj - ring, cj + ring do
        if max(abs(i - ci), abs(j - cj)) == ring then
          for _, ab in ipairs(conv.grid[key(i, j)] or {}) do
            local A, B = conv.nodes[ab[1]], conv.nodes[ab[2]]
            local id = ab[1] .. '|' .. ab[2]
            if A and B and not seen[id] then
              seen[id] = true
              local ax, ay, az = A.pos.x, A.pos.y, A.pos.z or 0
              local ex, ey, ez = B.pos.x - ax, B.pos.y - ay, (B.pos.z or 0) - az
              local l2 = ex * ex + ey * ey + ez * ez
              local u = l2 > 0 and max(0, min(1, ((p.x - ax) * ex + (p.y - ay) * ey + (pz - az) * ez) / l2)) or 0
              local d = (ax + u * ex - p.x) ^ 2 + (ay + u * ey - p.y) ^ 2 + (az + u * ez - pz) ^ 2
              if not best or d < best then
                best = d
                if u < 0.5 then bestA, bestB = ab[1], ab[2] else bestA, bestB = ab[2], ab[1] end
              end
            end
          end
        end
      end
    end
    -- a hit this ring is the nearest once the next ring can't be nearer
    if best and sqrt(best) <= ring * C then break end
  end
  if not best or sqrt(best) > M.SEARCH_M then return nil end
  return bestA, bestB, sqrt(best)
end

-- Once a frame (main.lua): a new Earth graph is converted, budgetMs of it a frame.
function M.update(budgetMs)
  if not M.ON then cur, job = nil, nil; return end
  local g, leftHand = earthGraph()
  if not g then return end
  if (cur and cur.src == g) or (job and job.src == g) then
    if not job then return end
  else
    job = { src = g, ms = 0, frames = 0 }
    job.co = coroutine.create(function() return M.convert(g, leftHand, coroutine.yield) end)
  end
  local t0 = clock()
  local deadline = t0 + (budgetMs or 2) / 1000
  repeat     -- (at least one slice a frame, whatever the budget)
    local ok, res = coroutine.resume(job.co)
    if not ok then
      M.stats.errors, M.lastErr, job = M.stats.errors + 1, tostring(res), nil
      return
    end
    if coroutine.status(job.co) == 'dead' then
      job.ms = job.ms + (clock() - t0) * 1000
      -- one map table per graph: callers cache indexes by it (corridorLoad's reverse link index)
      cur = { src = job.src, nodes = res.nodes, grid = res.grid, leftHand = leftHand, m = { nodes = res.nodes } }
      M.stats.builds, M.stats.nodes, M.stats.links = M.stats.builds + 1, res.nodeCount, res.linkCount
      M.stats.lastMs, M.stats.frames = job.ms, job.frames + 1
      M.stats.maxMs = max(M.stats.maxMs, job.ms)
      job = nil
      return
    end
  until clock() >= deadline
  if job then job.ms, job.frames = job.ms + (clock() - t0) * 1000, job.frames + 1 end
end

-- The map the mod reads roads from: Earth's whole graph when we have it, else the game's own (map.getMap()).
local ours = {
  getMap = function() return cur and cur.m or nil end,
  findClosestRoad = function(p) if cur then return M.closest(cur, p) end return nil end,
}
-- Earth's graph g in the same game coordinates as the one we converted: the same table, or a newer build (another
-- serial) in the same frame (the same anchor). A rebase moves the graph into a new table with the SAME serial (Earth
-- navgraph.lua transform) and main.lua calls M.rebased(): either way the old one is not served.
local function sameFrame(g, src)
  if g == src then return true end
  return g ~= nil and g.anchor ~= nil and g.anchor == src.anchor and g.serial ~= nil and g.serial ~= src.serial
end

function M.map()
  if M.ON and cur and sameFrame(earthGraph(), cur.src) then
    -- the graph we converted, or the one before a newer build is converted (the same roads, a few seconds older)
    return ours
  end
  return rawget(_G, 'map')
end

-- Earth's graph is there and being converted, with nothing of it to serve yet (a fresh place, a rebase): a road traced
-- now would come from the game's clipped map, so main.mapFallback waits (well under a second)
function M.pending()
  return M.ON and job ~= nil and M.map() ~= ours
end

-- BeamNG.Earth moved the world (main.onBeamNGEarthRebased): the converted graph is in the old coordinates
function M.rebased() cur, job = nil, nil end

function M.status()
  return { on = M.ON, source = M.map() == ours and 'earth graph' or 'game map',
    converting = job ~= nil, nodes = M.stats.nodes, links = M.stats.links, builds = M.stats.builds,
    lastMs = M.stats.lastMs, maxMs = M.stats.maxMs, frames = M.stats.frames, errors = M.stats.errors,
    lastErr = M.lastErr }
end

-- Stage 2: Earth's distant-traffic route tiles and the chains built on them (earthroutes.lua)
local routes = require('hwTraffic/earthroutes')
M.routes = routes
M.routesUpdate = routes.update
M.routesRebased = routes.rebased
M.routesUnload = routes.unload
M.routesSummary = routes.summary
M.piecesNear = routes.piecesNear
M.chainFrom = routes.chainFrom
M.opposite = routes.opposite

return M
