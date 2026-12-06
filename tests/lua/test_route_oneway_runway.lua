-- #116 (0.12.0: soft bodies drove on in a straight line; Station68 events: 505 swaps, 8 routes of 1-2 nodes). The
-- dead-end-cut check walked the road graph through nodes[x].links, but BeamNG keeps a one-way link only under its
-- outNode (nodes[out].links[in], with inNode set and no outNode field). On a motorway it found no way on from any node,
-- so nearly every route node was rejected as a dead-end cut and the car got no route.
local navgap = require('hwTraffic/navgap')

local S = {}

-- a one-way carriageway north along x = 0, a node every 30 m, stored the way the game stores it
local function oneWayRoad(n, step)
  local nodes = {}
  for i = 0, n do nodes['n' .. i] = { pos = { x = 0, y = i * step, z = 0 }, links = {} } end
  for i = 0, n - 1 do
    local a, b = 'n' .. i, 'n' .. (i + 1)
    nodes[b].links[a] = { inNode = a, oneWay = true, lanes = '++', drivability = 1 }
  end
  return nodes
end

function S.motorway_node_has_runway()
  local nodes = oneWayRoad(40, 30)                 -- 1.2 km
  local e = nodes.n11.links.n10                    -- the edge n10 -> n11, at y 300-330
  T.ok(navgap.hasConnectedRunway(nodes, e, 0, 310, true, 120), 'a node mid-motorway has 120 m of road on')
end

function S.real_dead_end_is_still_caught()
  local nodes = oneWayRoad(5, 30)                  -- 150 m, then nothing
  local e = nodes.n4.links.n3                      -- y 90-120: 30-60 m to the end
  T.ok(not navgap.hasConnectedRunway(nodes, e, 0, 100, true, 120), 'a stub that ends 50 m on is a dead end')
  T.ok(not navgap.hasConnectedRunway(nodes, e, 0, 100, false, 120), 'and a one-way edge is not driven backwards')
end

return S
