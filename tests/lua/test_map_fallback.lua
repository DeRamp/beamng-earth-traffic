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

local function setSpeed(ms)
  for _, nd in pairs(map.getMap().nodes) do
    for _, l in pairs(nd.links) do l.speedLimit = ms end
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

return S
