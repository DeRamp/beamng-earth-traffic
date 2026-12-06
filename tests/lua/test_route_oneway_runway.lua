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

-- #116 follow-up (owner: "the pathing seems to work for a second then it loses it, drives straight, then course
-- corrects"; Station68: a new route every 3.07 s, 5 -> 3 -> 2 -> 1 nodes toward the same end). Near the end of the
-- game's road graph each re-plan was shorter and was sent anyway; every new path makes the AI drop its line.
function S.no_new_route_that_reaches_no_farther()
  local E = require('engine_stub')
  local corridor = require('hwTraffic/corridor')
  local real = require('hwTraffic/real')
  local cw = corridor.buildCarriageway({ id = 'NB', points = { { 0, 0, 0 }, { 0, 10000, 0 } }, lanes = 3, speed_kmh = 100, ramps = {} })
  local veh = E.newVehicle(vec3(0, 4000, 0.5), vec3(0, 1, 0), 27)
  local sent = 0
  local q = veh.queueLuaCommand
  veh.queueLuaCommand = function(self, cmd)
    if cmd:find('driveUsingPath') then sent = sent + 1 end
    if q then return q(self, cmd) end
  end
  -- the game's graph ends 600 m ahead of where the car starts
  local fcr = map.findClosestRoad
  map.findClosestRoad = function(p) if p.y > 4600 then return nil end return fcr(p) end
  local car = { s = 4000, len = 4.6, lane = 1, v = 27, v0f = 1 }
  local e = { vid = veh.id, car = car, routeT = -1e9 }
  local ok, err = pcall(function()
    real.route(e, cw, true)
    T.eq(sent, 1, 'the bind sends a route')
    local n0 = sent
    for k = 1, 8 do                                  -- 3 s apart, 80 m on each time
      car.s = 4000 + 80 * k
      e.routeT = -1e9
      real.route(e, cw, false)
    end
    T.eq(sent - n0, 0, 'shorter plans toward the same end are not sent: ' .. (sent - n0))
    map.findClosestRoad = fcr                        -- the graph streams in farther: the longer plan goes out
    car.s, e.routeT = 4700, -1e9
    real.route(e, cw, false)
    T.eq(sent - n0, 1, 'a plan that reaches farther is sent')
  end)
  map.findClosestRoad = fcr
  if not ok then error(err, 0) end
end

-- #116 follow-up (Station68 I-40 EB: badWhy 'other level' 6-9 a plan; our height profile sat 2-6 m off the game's
-- graph, so same-road nodes were refused and cars cut the curves on 150-300 m chords). Heights are judged from the
-- car and the last node taken: a profile that is off does not refuse the road, a road at another level still is.
local function routeWith(profileZ, nodeZ)
  local E = require('engine_stub')
  local corridor = require('hwTraffic/corridor')
  local real = require('hwTraffic/real')
  local ground = require('hwTraffic/ground')
  local cw = corridor.buildCarriageway({ id = 'NB', points = { { 0, 0, 0 }, { 0, 10000, 0 } }, lanes = 3, speed_kmh = 100, ramps = {} })
  local veh = E.newVehicle(vec3(0, 4000, 0.5), vec3(0, 1, 0), 27)
  local nodes = map.getMap().nodes
  local saved = {}
  for i = 41, 48 do
    local n = nodes['nb' .. i]
    saved[i] = n.pos
    n.pos = vec3(n.pos.x, n.pos.y, nodeZ)
  end
  local gat = ground.at
  ground.at = function() return profileZ end
  real.badWhy = {}
  local car = { s = 4000, len = 4.6, lane = 1, v = 27, v0f = 1 }
  local e = { vid = veh.id, car = car, routeT = -1e9 }
  local ok, err = pcall(real.route, e, cw, true)
  ground.at = gat
  for i, p in pairs(saved) do nodes['nb' .. i].pos = p end
  if not ok then error(err, 0) end
  return e, real.badWhy['other level'] or 0
end

function S.profile_off_the_graph_keeps_the_road()
  local e, lvl = routeWith(5, 0)                    -- our profile 5 m above the game's road
  T.eq(lvl, 0, 'same-road nodes refused as another level: ' .. lvl)
  T.ok(e.routeKey and not e.routeErr, 'the car gets a route: ' .. tostring(e.routeErr))
end

function S.road_on_another_level_is_still_refused()
  local e, lvl = routeWith(0, 9)                    -- the road found is 9 m above the car and our profile
  T.ok(lvl > 0, 'a road 9 m up is another level')
  T.ok(not e.routeKey, 'and gives no route: ' .. tostring(e.routeKey))
end

-- these tests drive the route mode ('path'); the default is the game's traffic mode since 0.12.1
local PATH_TESTS = {
  'motorway_node_has_runway',
  'real_dead_end_is_still_caught',
  'no_new_route_that_reaches_no_farther',
  'profile_off_the_graph_keeps_the_road',
  'road_on_another_level_is_still_refused',
}
for _, name in ipairs(PATH_TESTS) do
  local f = S[name]
  S[name] = function()
    local config = require('hwTraffic/config')
    local old = config.t.realDrive
    config.t.realDrive = 'path'
    local ok, err = pcall(f)
    config.t.realDrive = old
    if not ok then error(err, 0) end
  end
end

return S
