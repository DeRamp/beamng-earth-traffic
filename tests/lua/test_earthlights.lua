-- 0.11.0: BeamNG.Earth's "Distant traffic lights" left off the highways we cover (earthlights.lua), on Earth's own
-- distanttraffic.lua and geodesy.lua (tests/lua/beamngEarth/, copied unchanged from Earth v1.11.0-beta).
-- The game frame here is the ENU frame of an anchor in Bellevue WA; Earth's routes come in tile frames of their own
-- (a few km off), as in the game, so the frame conversion is part of what is tested.
local geo = require('hwTraffic/geo')
local geodesy = require('beamngEarth/geodesy')

local LAT0, LON0 = 47.6100, -122.1900
local game = geodesy.newAnchor(LAT0, LON0)

local function useEarth()
  package.loaded['beamngEarth/distanttraffic'] = nil
  package.loaded['beamngEarth/geodesy'] = geodesy
  local dt = require('beamngEarth/distanttraffic')
  rawset(_G, 'beamngEarth_api', { version = function() return 1, 13 end,
    toGame = function(lat, lon, h) return game:geodeticToWorld(lat, lon, h) end })
  return dt
end

local function fresh()
  package.loaded['hwTraffic/earthlights'] = nil
  return require('hwTraffic/earthlights')
end

-- one of our carriageways: a polyline in game coordinates, lanes lanes of cells of 100 m
local function cw(id, pts, lanes)
  local line = geo.polyline(pts)
  local n = math.ceil(line.length / 100)
  local l = {}
  for i = 1, n do l[i] = lanes end
  return { id = id, line = line, cells = { n = n, len = 100, lanes = l } }
end

local function corridor(cws)
  local c = { order = {}, cways = {} }
  for _, w in ipairs(cws) do c.order[#c.order + 1] = w.id; c.cways[w.id] = w end
  return c
end

-- an Earth route that runs through the given GAME points, written in the tile frame at (flat, flon) as Earth sends it
local function route(dt, id, pts, frameLat, frameLon, class)
  local tile = geodesy.newAnchor(frameLat, frameLon)
  local tp = {}
  for i, p in ipairs(pts) do
    local lat, lon = game:enuToGeodetic(p[1], p[2], 0)
    local x, y = tile:geodeticToEnu(lat, lon, 0)
    tp[i] = { x, y, 10 }
  end
  local r = dt.prepare(id, tp, 30, 0)
  r.spacing, r.reach, r.roadClass, r.frame = 60, 10000, class or 'motorway', { frameLat, frameLon }
  return r
end

-- an eastbound 3-lane carriageway along y = 0 (x 0..6000) and its westbound twin 20 m north
local function i405()
  local eb, wb = {}, {}
  for x = 0, 6000, 50 do eb[#eb + 1] = { x, 0, 0 }; wb[#wb + 1] = { 6000 - x, 20, 0 } end
  return corridor({ cw('EB', eb, 3), cw('WB', wb, 3) })
end

local function along(x0, x1, y)
  local p = {}
  local step = x1 > x0 and 20 or -20
  for x = x0, x1, step do p[#p + 1] = { x, y } end
  return p
end

local S = {}

function S.leave_is_the_default_and_wraps_nothing()
  local dt = useEarth()
  local orig = dt.slots
  local el = fresh()
  el.update({ mode = nil, cor = i405() })
  T.eq(dt.slots, orig, 'default (no mode): Earth untouched')
  el.update({ mode = 'leave', cor = i405() })
  T.eq(dt.slots, orig, "'leave': Earth untouched")
  T.eq(el.state, 'off')
end

function S.our_highway_gets_no_earth_cars_side_streets_keep_theirs()
  local dt = useEarth()
  local el = fresh()
  el.update({ mode = 'ours', cor = i405() })
  T.eq(el.state, 'on')
  -- tile frames 2-3 km from the game's anchor, as Earth's tiles are
  local fl, fo = LAT0 + 0.02, LON0 + 0.03
  local onEB = route(dt, 'a:g1c0:0', along(1000, 3000, 1.5), fl, fo)
  local onWB = route(dt, 'a:g1c0:1', along(3000, 1000, 21), fl, fo)
  local wrongWay = route(dt, 'b:g1c0:1', along(3000, 1000, -1.5), fl, fo)      -- a westbound route on the EB line
  local frontage = route(dt, 'c:g1c0:0', along(1000, 3000, -30), fl, fo)       -- a frontage road 30 m south
  local cross = route(dt, 'd:g1c0:0', { { 2000, -1000 }, { 2000, 1000 } }, fl, fo)
  local street = route(dt, 'e:g1c0:0', along(1000, 3000, 1.5), fl, fo, 'residential')
  local beyond = route(dt, 'f:g1c0:0', along(7000, 9000, 0), fl, fo)          -- past the loaded stretch
  T.ok(dt.__hwTrafficSlots(onEB) > 0, 'Earth gives the EB route cars')
  T.eq(dt.slots(onEB), 0, 'route on our EB carriageway: no Earth cars')
  T.eq(dt.slots(onWB), 0, 'route on our WB carriageway: no Earth cars')
  T.ok(dt.slots(wrongWay) > 0, 'a route against our direction is not ours')
  T.ok(dt.slots(frontage) > 0, 'frontage road 30 m beside: Earth keeps it')
  T.ok(dt.slots(cross) > 0, 'a crossing road: Earth keeps it')
  T.ok(dt.slots(street) > 0, 'residential class: Earth keeps it')
  T.ok(dt.slots(beyond) > 0, 'a highway past our loaded stretch: Earth keeps it')
  T.ok(el.stats.hidden >= 2 and el.stats.kept >= 5, 'counted')
end

function S.half_on_ours_is_not_ours()
  local dt = useEarth()
  local el = fresh()
  el.update({ mode = 'ours', cor = i405() })
  -- 2 km route: its first 800 m on our EB line, then it leaves 200 m north (a fork)
  local p = along(1000, 1800, 0)
  for x = 1820, 3000, 20 do p[#p + 1] = { x, 200 } end
  local fork = route(dt, 'g:g1c0:0', p, LAT0, LON0)
  T.ok(dt.slots(fork) > 0, 'a route only 40 % on our road keeps its Earth cars')
end

function S.unloaded_corridor_gives_routes_back()
  local dt = useEarth()
  local el = fresh()
  local cor = i405()
  el.update({ mode = 'ours', cor = cor })
  local r = route(dt, 'a:g1c0:0', along(1000, 3000, 1.5), LAT0, LON0)
  T.eq(dt.slots(r), 0, 'hidden while loaded')
  el.update({ mode = 'ours', cor = nil })
  T.ok(dt.slots(r) > 0, 'no corridor: Earth draws it again')
  -- a corridor that moved on (stream.lua moves S.cor in place): dirty() forgets the answer
  el.update({ mode = 'ours', cor = cor })
  T.eq(dt.slots(r), 0)
  local moved = {}
  for x = 5000, 12000, 50 do moved[#moved + 1] = { x, 0, 0 } end
  cor.cways.EB = cw('EB', moved, 3)
  el.dirty()
  T.ok(dt.slots(r) > 0, 'after the move the route is no longer on our stretch')
end

function S.rebase_places_the_routes_again()
  local dt = useEarth()
  local el = fresh()
  local cor = i405()
  el.update({ mode = 'ours', cor = cor })
  local r = route(dt, 'a:g1c0:0', along(1000, 3000, 1.5), LAT0 + 0.02, LON0)
  T.eq(dt.slots(r), 0)
  -- Earth rebases 5 km east: the same lat / lon is now 5 km further west in game coordinates; our corridor is placed
  -- again by main (corridorLoad.replace), here moved by hand
  local moved = geodesy.newAnchor(LAT0, LON0 + 5000 / (111320 * math.cos(math.rad(LAT0))))
  rawset(_G, 'beamngEarth_api', { version = function() return 1, 13 end,
    toGame = function(lat, lon, h) return moved:geodeticToWorld(lat, lon, h) end })
  for _, id in ipairs(cor.order) do
    local w = cor.cways[id]
    local pts = {}
    for i = 1, w.line.n do pts[i] = { w.line.xs[i] - 5000, w.line.ys[i], 0 } end
    cor.cways[id] = cw(id, pts, 3)
  end
  el.rebased()
  T.eq(dt.slots(r), 0, 'still hidden after the rebase (frames placed again)')
  -- a route 5 km east of our road (in the old frame on it): the new frame map must be used for it
  local r2 = route(dt, 'z:g1c0:0', along(6000, 8000, 1.5), LAT0 + 0.02, LON0)
  T.ok(dt.slots(r2) > 0, 'a route past the east end of the moved road is not ours')
end

function S.all_hides_every_route()
  local dt = useEarth()
  local el = fresh()
  el.update({ mode = 'all', cor = nil })
  local street = route(dt, 'e:g1c0:0', along(1000, 3000, 500), LAT0, LON0, 'residential')
  T.eq(dt.slots(street), 0)
end

function S.mode_change_and_unwrap_restore_earth()
  local dt = useEarth()
  local orig = dt.slots
  local el = fresh()
  el.update({ mode = 'ours', cor = i405() })
  T.ok(dt.slots ~= orig, 'wrapped')
  el.update({ mode = 'ours', cor = i405() })
  T.eq(dt.__hwTrafficSlots, orig, 'wrapped once, not twice')
  el.update({ mode = 'leave', cor = i405() })
  T.eq(dt.slots, orig, 'leave: the original back')
  el.update({ mode = 'ours', cor = i405() })
  el.unwrap()
  T.eq(dt.slots, orig, 'unwrap: the original back')
  T.eq(dt.__hwTrafficSlots, nil)
end

function S.reloaded_mod_takes_over_the_old_wrapper()
  local dt = useEarth()
  local orig = dt.slots
  local el1 = fresh()
  el1.update({ mode = 'ours', cor = i405() })
  local el2 = fresh()                 -- the mod reloaded: a new earthlights, Earth's table still wrapped by the old one
  el2.update({ mode = 'ours', cor = i405() })
  T.eq(dt.__hwTrafficSlots, orig, 'the new wrapper wraps Earth original, not the old wrapper')
  el2.unwrap()
  T.eq(dt.slots, orig)
end

function S.no_earth_or_another_shape_does_nothing()
  package.loaded['beamngEarth/distanttraffic'] = nil
  local el = fresh()
  el.update({ mode = 'ours', cor = i405() })
  T.eq(el.state, 'missing')
  package.loaded['beamngEarth/distanttraffic'] = { prepare = function() end }    -- a later Earth without slots()
  el.update({ mode = 'ours', cor = i405() })
  T.eq(el.state, 'missing')
  package.loaded['beamngEarth/distanttraffic'] = nil
end

function S.an_error_inside_keeps_earth_drawing()
  local dt = useEarth()
  local el = fresh()
  el.update({ mode = 'ours', cor = i405() })
  local r = route(dt, 'a:g1c0:0', along(1000, 3000, 1.5), LAT0, LON0)
  el.coverage = function() error('boom') end
  T.ok(dt.slots(r) > 0, "an error in our check: Earth's count stands")
  T.eq(el.stats.errors, 1)
end

function S.no_game_coordinates_yet_keeps_earth_drawing()
  local dt = useEarth()
  rawset(_G, 'beamngEarth_api', nil)
  local el = fresh()
  el.update({ mode = 'ours', cor = i405() })
  local r = route(dt, 'a:g1c0:0', along(1000, 3000, 1.5), LAT0, LON0)
  T.ok(dt.slots(r) > 0, 'cannot place the route: Earth keeps it')
end

function S.check_is_cheap_once_cached()
  local dt = useEarth()
  local el = fresh()
  el.update({ mode = 'ours', cor = i405() })
  local routes = {}
  for i = 1, 400 do
    local y = (i % 2 == 0) and 1.5 or 300 + i
    routes[i] = route(dt, 'r' .. i .. ':g1c0:0', along(1000, 3000, y), LAT0 + 0.01, LON0)
  end
  local t0 = os.clock()
  for _, r in ipairs(routes) do dt.slots(r) end
  local first = os.clock() - t0
  t0 = os.clock()
  for _ = 1, 10 do for _, r in ipairs(routes) do dt.slots(r) end end
  local again = (os.clock() - t0) / 10
  T.ok(first < 0.25, string.format('400 new routes checked in %.0f ms', first * 1000))
  T.ok(again < 0.01, string.format('a cached scan of 400 routes in %.2f ms', again * 1000))
end

return S
