-- earthroads.lua (2026-12-06, plan "Earth road data across the whole mod", Stage 1): BeamNG.Earth's unclipped server
-- graph turned into the game's map shape, a slice a frame, with a grid index for findClosestRoad; the game's own map
-- whenever Earth's graph is missing, changed (a rebase gives a new table) or not converted yet.
local S = {}

local function vecs()
  if not rawget(_G, 'vec3') then
    vec3 = function(x, y, z) return { x = x, y = y, z = z } end
  end
end

local function fresh()
  vecs()
  package.loaded['hwTraffic/earthroads'] = nil
  return require('hwTraffic/earthroads')
end

-- Earth's graph format (server navgraph.py): nodes name -> { x, y, z, radius }, edges { a, b, oneWay, out, back,
-- speed, drivability, inRadius, outRadius, posted }. A one-way carriageway north along x = 0, nodes every 100 m,
-- from y = 0 to y = n * 100, and an overpass street crossing it 8 m up at y = 500.
local function graph(n, dx)
  local g = { nodes = {}, edges = {} }
  dx = dx or 0
  for i = 0, n do g.nodes['c' .. i] = { dx, i * 100, 0, 5.5 } end
  for i = 0, n - 1 do g.edges[#g.edges + 1] = { 'c' .. i, 'c' .. (i + 1), 1, 2, 0, 29, 1, 5.5, nil, -29 } end
  g.nodes.x1, g.nodes.x2 = { dx - 150, 500, 8, 4 }, { dx + 150, 500, 8, 4 }
  g.edges[#g.edges + 1] = { 'x1', 'x2', 0, 1, 1, 13, 1, 4 }
  -- a link far too steep for a road (Earth leaves it out)
  g.nodes.s1, g.nodes.s2 = { dx + 300, 0, 0, 3 }, { dx + 300, 10, 20, 3 }
  g.edges[#g.edges + 1] = { 's1', 's2', 0, 1, 1, 10, 1, 3 }
  return g
end

local function earth(g, rules)
  package.loaded['beamngEarth/navgraph'] = { graph = function() return g end, rules = rules or { rightHandDrive = false } }
end

local function cleanup()
  package.loaded['beamngEarth/navgraph'] = nil
  package.loaded['hwTraffic/earthroads'] = nil
end

function S.convert_gives_the_game_map_shape()
  local er = fresh()
  local c = er.convert(graph(20), false)
  T.eq(c.nodeCount, 23, 'the 21 carriageway nodes and the 2 street nodes; the steep link left out')
  T.eq(c.linkCount, 21, 'links')
  local n5 = c.nodes.c5
  T.ok(n5 and n5.pos.y == 500 and n5.radius == 5.5, 'node position and radius')
  local l = n5.links.c6
  T.ok(l and l == c.nodes.c6.links.c5, 'a link stored under both nodes, as Earth\'s toNodes does')
  T.ok(l.oneWay and l.inNode == 'c5' and l.outNode == 'c6', 'one-way, in -> out')
  T.eq(l.lanes, '++', 'two lanes along (right-hand traffic)')
  T.eq(l.speedLimit, 29, 'speed')
  T.eq(l.posted, -29, 'posted limit kept (negative: the class default)')
  T.eq(c.nodes.x1.links.x2.lanes, '-+', 'two-way street: one lane each way')
  T.eq(er.convert(graph(2), true).nodes.x1.links.x2.lanes, '+-', 'left-hand traffic: lanes along first')
  T.eq(c.nodes.s1, nil, 'a link steeper than 45 % is left out')
  cleanup()
end

function S.closest_road_is_found_in_3d()
  local er = fresh()
  local c = er.convert(graph(20), false)
  local a, b, d = er.closest(c, { x = 3, y = 1230, z = 0.5 })
  T.ok((a == 'c12' and b == 'c13'), 'the carriageway link, nearer end first: ' .. tostring(a) .. ' ' .. tostring(b))
  T.near(d, math.sqrt(9 + 0.25), 0.01, 'distance')
  -- on the carriageway right under the overpass: the carriageway, not the street 8 m above
  a = er.closest(c, { x = 0.5, y = 500, z = 0.5 })
  T.ok(a == 'c5', 'under the overpass the road below is nearest: ' .. tostring(a))
  a = er.closest(c, { x = 40, y = 500, z = 8.5 })
  T.ok(a == 'x2' or a == 'x1', 'on the overpass the street is nearest: ' .. tostring(a))
  -- 150 m off: still found (SEARCH_M 200); 400 m off: nothing
  local a150, _, d2 = er.closest(c, { x = -150, y = 1500, z = 0 })
  T.ok(a150 and d2 > 149 and d2 < 151, 'a road 150 m away is found')
  T.eq(er.closest(c, { x = -400, y = 1500, z = 0 }), nil, 'nothing within 200 m: nil')
  cleanup()
end

function S.update_converts_over_frames_and_map_switches()
  local er = fresh()
  local game = rawget(_G, 'map')
  -- no Earth: the game's map
  er.update(2)
  T.eq(er.map(), game, 'no Earth graph: the game\'s own map')
  -- a big graph, a tiny budget: several frames, the game's map meanwhile
  local g = graph(3000)
  earth(g)
  er.SLICE = 50
  er.update(0)
  T.eq(er.map(), game, 'not converted yet: still the game\'s map')
  local frames = 1
  while er.status().converting and frames < 10000 do er.update(0); frames = frames + 1 end
  T.ok(frames > 2, 'spread over frames: ' .. frames)
  local m = er.map()
  T.ok(m ~= game and m.getMap().nodes.c2999, 'converted: Earth\'s whole graph')
  local a = m.findClosestRoad({ x = 1, y = 250000, z = 0 })
  T.eq(a, 'c2500', 'findClosestRoad on the same graph')
  T.eq(er.status().source, 'earth graph', 'status names the source')
  -- a rebase: Earth moves the graph into a new table with the same serial. Until it is converted again, the game's
  -- map (the old table's coordinates are stale)
  local g2 = graph(3000, 1000)
  earth(g2)
  T.eq(er.map(), game, 'a new graph table: the game\'s map until converted')
  er.SLICE = 300
  for _ = 1, 1000 do er.update(50); if not er.status().converting then break end end
  T.eq(er.map().getMap().nodes.c0.pos.x, 1000, 'the moved graph')
  -- switched off: the game's map
  er.ON = false
  er.update(2)
  T.eq(er.map(), game, 'off: the game\'s map')
  cleanup()
end

function S.bad_earth_shapes_are_ignored()
  local er = fresh()
  local game = rawget(_G, 'map')
  package.loaded['beamngEarth/navgraph'] = { graph = function() error('boom') end }
  er.update(2)
  T.eq(er.map(), game, 'graph() errors: the game\'s map')
  package.loaded['beamngEarth/navgraph'] = { graph = function() return { nodes = {} } end }
  er.update(2)
  T.eq(er.map(), game, 'no edges table: the game\'s map')
  package.loaded['beamngEarth/navgraph'] = { graph = function()
    return { nodes = { a = { 'x', 0 }, b = { 0, 10, 0 } }, edges = { { 'a', 'b', 0, 1, 1 }, { 'b', 'zz', 1 } } } end }
  for _ = 1, 5 do er.update(2) end
  T.eq(er.status().errors, 0, 'bad nodes and missing nodes are skipped, no error')
  T.eq(er.status().links, 0, 'and give no link')
  cleanup()
end

-- Earth builds a new graph every few seconds as the player drives (a new serial, the same anchor): the last converted
-- one is served until the new one is ready. A rebase (a new table, the SAME serial) or main's rebased() call: the
-- game's map until converted again, never the old coordinates.
function S.newer_build_keeps_serving_until_converted()
  local er = fresh()
  local before = rawget(_G, 'map')
  local game = { getMap = function() return { nodes = {} } end }
  rawset(_G, 'map', game)
  local function conv() for _ = 1, 1000 do er.update(50); if not er.status().converting then break end end end
  local g1 = graph(300); g1.serial, g1.anchor = 4, 2
  earth(g1); conv()
  local ours = er.map()
  T.ok(ours ~= game, 'converted')
  local g2 = graph(600); g2.serial, g2.anchor = 5, 2
  earth(g2)
  er.SLICE = 10
  er.update(0)
  T.ok(er.status().converting, 'the newer build is being converted')
  T.eq(er.map(), ours, 'meanwhile the last one is served')
  T.ok(er.map().getMap().nodes.c300 and not er.map().getMap().nodes.c600, 'still the older graph')
  er.SLICE = 300
  conv()
  T.ok(er.map().getMap().nodes.c600, 'then the newer one')
  -- a rebase: same serial, moved into a new table
  local g3 = graph(600, 1000); g3.serial, g3.anchor = 5, 3
  earth(g3)
  T.eq(er.map(), game, 'rebased graph: the game\'s map until converted')
  conv()
  T.eq(er.map().getMap().nodes.c0.pos.x, 1000, 'the moved graph')
  -- main tells us of a rebase before Earth's graph changes: nothing old is served
  er.rebased()
  T.eq(er.map(), game, 'after rebased(): the game\'s map')
  conv()
  T.ok(er.map() ~= game, 'converted again')
  rawset(_G, 'map', before)
  cleanup()
end

-- Real graphs dumped on Station68 (diag-skel suites, 2026-12-06, Earth 1.11.1): AK-2 Fairbanks and I-405 Bellevue.
-- The dumps keep the graph within 600 m of the car: converted whole, with a road under the car and roads out to the
-- edge of the dump ahead of it.
function S.real_earth_graphs_convert()
  local json = require('json')
  for _, name in ipairs({ 'ak2', 'i405' }) do
    local er = fresh()
    local f = assert(io.open(HW_ROOT .. '/tests/lua/fixtures/earthroads/' .. name .. '.json', 'r'))
    local d = json.decode(f:read('*a'))
    f:close()
    local c = er.convert(d.graph, false)
    T.ok(c.nodeCount > 400 and c.linkCount > 400, name .. ': converted ' .. c.nodeCount .. ' nodes')
    local p = d.pose
    local a, b, dist = er.closest(c, { x = p.x, y = p.y, z = p.z })
    T.ok(a and b and dist < 15, name .. ': a road under the car (' .. tostring(dist) .. ' m)')
    local hx, hy = math.sin(math.rad(p.heading)), math.cos(math.rad(p.heading))
    local far = 0
    for _, nd in pairs(c.nodes) do
      far = math.max(far, (nd.pos.x - p.x) * hx + (nd.pos.y - p.y) * hy)
    end
    T.ok(far > 500, string.format('%s: roads %.0f m ahead', name, far))
  end
  cleanup()
end

return S
