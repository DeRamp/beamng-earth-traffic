-- Map fallback (2026-12-06, Aidan: no traffic at all on Canadian highways outside Quebec). On BeamNG.Earth, a fast
-- divided road that no data pack knows gets a corridor traced from the road graph with the world model's volume,
-- with or without data installed; a slow road does not; a rebase drops the traced corridor and traces it again.
-- The fake engine's road graph is a divided highway along +y (engine_stub.lua), 29 m/s links.
local json = require('json')

local S = {}
local DIR = HW_ROOT .. '/tests/golden/us/'
local LAT0, LON = 47.50, -122.30

local function reader(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local s = f:read('*a')
  f:close()
  return json.decode(s)
end

-- BeamNG.Earth stand-in: game x, y = metres east, north of (lat0, lon0)
local function earth(E, lat0, lon0)
  local geo = require('hwTraffic/geo')
  rawset(_G, 'beamngEarth_api', {
    version = function() return 1 end, ready = function() return true end,
    toGame = function(lat, lon, h) local x, y = geo.llToLocal(lat, lon, lat0, lon0); return x, y, (h or 0) end,
    pose = function()
      local p = E.player.pos
      return { lat = lat0 + math.deg(p.y / 6378137),
        lon = lon0 + math.deg(p.x / (6378137 * math.cos(math.rad(lat0)))), alt = p.z, heading = 0, camera = false }
    end,
  })
end

local function run(E, main, seconds)
  for _ = 1, math.floor(60 * seconds) do
    E.frame = E.frame + 1
    E.player.pos = E.player.pos + E.player.vel * E.dt
    main.onUpdate(E.dt, E.dt, E.dt)
  end
end

local function noErrors()
  local diag = require('hwTraffic/diag')
  for name, t in pairs(diag.timers) do
    if (t.errors or 0) > 0 then
      local last
      for _, l in ipairs(diag.recentLog(200)) do if l and l.lvl == 'E' then last = l.mod .. ': ' .. l.msg end end
      error(string.format('module %s had %d errors; last: %s', name, t.errors, tostring(last)))
    end
  end
end

local function setSpeed(ms, posted)
  for _, nd in pairs(map.getMap().nodes) do
    for _, l in pairs(nd.links) do l.speedLimit, l.posted = ms, posted end
  end
end

-- the tests of a file share one VM: leave nothing behind
local function cleanup(main)
  if main.S.W then main.unloadCorridor(true) end
  main.S.mapWhyLogged, main.S.usWhy = nil, nil
  require('hwTraffic/config').t.mapFallback = true
  setSpeed(29)
  rawset(_G, 'beamngEarth_api', nil)
end

-- data installed (the US fixture) but the player on a highway far from any of it, as in Ontario
function S.unknown_highway_gets_estimated_traffic()
  local E = require('engine_stub')
  cleanup(require('hwTraffic/main'))
  local usdata = require('hwTraffic/usdata')
  usdata.DIRS = { DIR }
  usdata.init(reader)
  jsonReadFile = function(path) return reader(path) end
  local main = require('hwTraffic/main')
  local corridorLoad = require('hwTraffic/corridorLoad')
  corridorLoad.usReload()
  T.ok(corridorLoad.usAvailable(), 'data installed')
  earth(E, LAT0 + 3, LON + 40)     -- 3 degrees north, 40 east: nowhere near the fixture's I 5
  main.onExtensionLoaded()
  E.player = E.newVehicle(vec3(1.8, 3000, 0.5), vec3(0, 1, 0), 30)
  run(E, main, 12)
  noErrors()
  local S2 = main.S
  T.ok(S2.usWhy and S2.usWhy:find('no motorway', 1, true), 'the data has no road here: ' .. tostring(S2.usWhy))
  T.ok(S2.cor and S2.cor.auto == 'map', 'estimated corridor from the road graph: ' .. tostring(S2.status))
  T.eq(#S2.cor.order, 2, 'both carriageways')
  local d = S2.cor.cways.A.spec.demand
  T.ok(d and d.tier == 4, 'tier 4 demand')
  T.ok(S2.W and S2.onCorridor, 'model running, player on it')
  -- a rebase: the traced lines are in the old coordinates, so the corridor is dropped and traced again
  local first = S2.cor
  main.onBeamNGEarthRebased({ purpose = 'test' })
  T.ok(not S2.cor, 'dropped at the rebase')
  run(E, main, 5)
  T.ok(S2.cor and S2.cor ~= first and S2.cor.auto == 'map', 'traced again after the rebase: ' .. tostring(S2.status))
  noErrors()
  cleanup(main)
end

-- no data installed at all: the same fallback
function S.no_data_installed_gets_estimated_traffic()
  local E = require('engine_stub')
  cleanup(require('hwTraffic/main'))
  local main = require('hwTraffic/main')
  local corridorLoad = require('hwTraffic/corridorLoad')
  T.ok(not corridorLoad.usAvailable(), 'no data installed')
  earth(E, 45.0, -75.0)
  main.onExtensionLoaded()
  E.player = E.newVehicle(vec3(1.8, 3000, 0.5), vec3(0, 1, 0), 30)
  run(E, main, 8)
  noErrors()
  T.ok(main.S.cor and main.S.cor.auto == 'map', 'estimated corridor: ' .. tostring(main.S.status))
  cleanup(main)
end

-- a town-speed one-way street is not a highway: nothing loads
function S.slow_road_gets_nothing()
  local E = require('engine_stub')
  cleanup(require('hwTraffic/main'))
  setSpeed(13)
  local main = require('hwTraffic/main')
  earth(E, 45.0, -75.0)
  main.onExtensionLoaded()
  E.player = E.newVehicle(vec3(1.8, 3000, 0.5), vec3(0, 1, 0), 10)
  run(E, main, 8)
  noErrors()
  T.ok(not main.S.cor, 'no corridor on a 47 km/h road')
  T.ok(tostring(main.S.mapWhyLogged):find('slow road', 1, true), 'says why: ' .. tostring(main.S.mapWhyLogged))
  cleanup(main)
end

-- switched off: nothing loads
function S.off_switch()
  local E = require('engine_stub')
  cleanup(require('hwTraffic/main'))
  local config = require('hwTraffic/config')
  config.t.mapFallback = false
  local main = require('hwTraffic/main')
  earth(E, 45.0, -75.0)
  main.onExtensionLoaded()
  E.player = E.newVehicle(vec3(1.8, 3000, 0.5), vec3(0, 1, 0), 30)
  run(E, main, 8)
  noErrors()
  T.ok(not main.S.cor, 'no corridor with mapFallback off')
  cleanup(main)
end

-- #107 (AK-2, Fairbanks): Earth's link.speedLimit is its AI's target, lowered on bends and junction approaches; the
-- posted limit (link.posted, negative when it is the class default) is what makes it a highway
function S.posted_limit_counts_not_the_bend()
  local E = require('engine_stub')
  for _, posted in ipairs({ 24.6, -24.6 }) do
    cleanup(require('hwTraffic/main'))
    setSpeed(18, posted)
    local main = require('hwTraffic/main')
    earth(E, 64.82, -147.69)
    main.onExtensionLoaded()
    E.player = E.newVehicle(vec3(1.8, 3000, 0.5), vec3(0, 1, 0), 18)
    run(E, main, 8)
    noErrors()
    T.ok(main.S.cor and main.S.cor.auto == 'map', 'estimated corridor, posted ' .. posted .. ': '
      .. tostring(main.S.mapWhyLogged))
    cleanup(main)
  end
end

-- worldwide: an 80 km/h expressway (Japan, Korea, many urban motorways) counts; 70 km/h does not
function S.eighty_kmh_expressway_counts()
  local E = require('engine_stub')
  local main = require('hwTraffic/main')
  for _, c in ipairs({ { 22.22, true }, { 19.44, false } }) do
    cleanup(main)
    setSpeed(c[1])
    earth(E, 35.6, 139.7)
    main.onExtensionLoaded()
    E.player = E.newVehicle(vec3(1.8, 3000, 0.5), vec3(0, 1, 0), 20)
    run(E, main, 8)
    noErrors()
    T.eq(main.S.cor and main.S.cor.auto == 'map' or false, c[2], string.format('%.0f km/h', c[1] * 3.6))
  end
  cleanup(main)
end

-- #107: a corridor loaded earlier stays loaded when the player drives (or teleports) to a highway the data does not
-- have; the fallback must still run there and replace it
function S.left_corridor_is_replaced()
  local E = require('engine_stub')
  cleanup(require('hwTraffic/main'))
  local usdata = require('hwTraffic/usdata')
  usdata.DIRS = { DIR }
  usdata.init(reader)
  jsonReadFile = function(path) return reader(path) end
  local main = require('hwTraffic/main')
  local corridorLoad = require('hwTraffic/corridorLoad')
  corridorLoad.usReload()
  earth(E, LAT0 + 3, LON + 40)
  main.onExtensionLoaded()
  E.player = E.newVehicle(vec3(1.8, 3000, 0.5), vec3(0, 1, 0), 0)
  T.ok(main.buildHere(500, 100), 'a short corridor loaded at y 2900-3500')
  -- (the stub's road is one straight line: 9 km on, the player is past its end, in line with it)
  local old = main.S.cor
  old.auto = nil
  E.player.pos = vec3(1.8, 9000, 0.5)
  E.player.vel = vec3(0, 30, 0)
  run(E, main, 3)
  T.ok(not main.S.onCorridor, 'player has left it')
  main.loadUSSoft()            -- as followUS does every 8 s off a data corridor
  run(E, main, 3)
  noErrors()
  T.ok(main.S.cor and main.S.cor ~= old and main.S.cor.auto == 'map',
    'estimated corridor replaced the far one: ' .. tostring(main.S.cor and main.S.cor.name))
  cleanup(main)
  usdata.DIRS = { '/hwTraffic/us/', '/settings/hwTraffic/us/' }
  usdata.init(function() return nil end)
  corridorLoad.usReload()
end

return S
