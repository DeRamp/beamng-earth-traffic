-- #116 root cause (Station68 I-40): BeamNG.Earth rebuilds the game's road graph every 150 m the player moves, and the
-- game's ai.lua drops a driveUsingPath route when its map data changes; the car coasted straight until a 35-degree
-- turn forced a new plan. hwTrafficVE re-sends the kept route; GE plans every bound car again on the new graph.
local S = {}

local function loadVE()
  require('engine_stub')
  local sent, modes = {}, {}
  rawset(_G, 'ai', {
    driveUsingPath = function(a) sent[#sent + 1] = a end,
    setMode = function(m) modes[#modes + 1] = m end,
  })
  rawset(_G, 'mapmgr', { mapData = { graph = { a = {}, b = {}, c = {} },
    positions = { a = vec3(0, 10, 0), b = vec3(0, 150, 0), c = vec3(0, 300, 0) } } })
  rawset(_G, 'obj', { getPosition = function() return vec3(0, 0, 0) end, getDirectionVector = function() return vec3(0, 1, 0) end })
  local VE = assert(loadstring(T.readFile('mod/lua/vehicle/extensions/hwTrafficVE.lua')))()
  return VE, sent, modes
end

local function unloadVE() rawset(_G, 'ai', nil); rawset(_G, 'mapmgr', nil); rawset(_G, 'obj', nil) end

function S.route_is_sent_again_when_the_graph_reloads()
  local VE, sent = loadVE()
  local ok, err = pcall(function()
    VE.drivePath({ wpTargetList = { 'a', 'b', 'c' }, routeSpeed = 30 })
    T.eq(#sent, 1, 'sent once')
    VE.updateGFX(0.5)
    T.eq(#sent, 1, 'not again while the graph is the same')
    -- the graph is rebuilt: the car has passed 'a' (10 m ahead is too close), 'c' is outside the new graph
    rawget(_G, "mapmgr").mapData = { graph = { a = {}, b = {} }, positions = { a = vec3(0, 10, 0), b = vec3(0, 150, 0) } }
    VE.updateGFX(0.05)
    T.eq(#sent, 1, 'waits a moment for the AI to see the new graph')
    VE.updateGFX(0.1)
    T.eq(#sent, 2, 'sent again')
    T.eq(table.concat(sent[2].wpTargetList, ','), 'b', 'without nodes behind or gone: ' .. table.concat(sent[2].wpTargetList, ','))
    T.eq(sent[2].routeSpeed, 30, 'same speed')
  end)
  unloadVE()
  if not ok then error(err, 0) end
end

function S.another_mode_forgets_the_route()
  local VE, sent, modes = loadVE()
  local ok, err = pcall(function()
    VE.drivePath({ wpTargetList = { 'b', 'c' } })
    ai.setMode('disabled')
    T.eq(modes[1], 'disabled', 'the game still gets the mode')
    rawget(_G, "mapmgr").mapData = { graph = { b = {}, c = {} } }
    VE.updateGFX(0.2); VE.updateGFX(0.2)
    T.eq(#sent, 1, 'a car told to stop is not sent its old route')
  end)
  unloadVE()
  if not ok then error(err, 0) end
end

local function routeSetup(carZ)
  local E = require('engine_stub')
  local corridor = require('hwTraffic/corridor')
  local real = require('hwTraffic/real')
  local cw = corridor.buildCarriageway({ id = 'NB', points = { { 0, 0, 0 }, { 0, 10000, 0 } }, lanes = 3, speed_kmh = 100, ramps = {} })
  local veh = E.newVehicle(vec3(0, 4000, carZ), vec3(0, 1, 0), 27)
  local sent = 0
  local q = veh.queueLuaCommand
  veh.queueLuaCommand = function(self, cmd)
    if cmd:find('driveUsingPath') then sent = sent + 1 end
    if q then return q(self, cmd) end
  end
  local car = { s = 4000, len = 4.6, lane = 1, v = 27, v0f = 1 }
  local e = { vid = veh.id, car = car, routeT = -1e9, state = 'bound' }
  return real, cw, e, function() return sent end
end

function S.reload_plans_bound_cars_again()
  local real, cw, e, sent = routeSetup(0.5)
  real.route(e, cw, true)
  T.eq(sent(), 1, 'bound with a route')
  e.routeT = -1e9
  real.route(e, cw, false)
  T.eq(sent(), 1, 'the same plan is not sent again')
  local pool = real.pool
  real.pool = { e }
  real.onNavgraphReloaded()
  real.pool = pool
  T.ok(e.reRouteAt and not e.routeKey and not e.wpEnd, 'marked for a new plan, the old one forgotten')
  e.routeT = -1e9
  real.route(e, cw, false)
  T.eq(sent(), 2, 'the plan goes out again on the new graph')
end

function S.falling_car_does_not_refuse_the_road()
  local real, cw, e, sent = routeSetup(-12)          -- through the world just after the bind
  real.route(e, cw, true)
  T.eq((real.badWhy or {})['other level'] or 0, 0, 'nodes judged against the road, not the falling car')
  T.eq(sent(), 1, 'it gets a route')
end

-- these tests drive the route mode ('path'); the default is the game's traffic mode since 0.12.1
local PATH_TESTS = {
  'route_is_sent_again_when_the_graph_reloads',
  'another_mode_forgets_the_route',
  'reload_plans_bound_cars_again',
  'falling_car_does_not_refuse_the_road',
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
