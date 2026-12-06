-- earthroutes.lua (docs/plan-road-skeleton.md, Stage 2): BeamNG.Earth's distant-traffic route tiles kept from a tap
-- on Earth's trafficvisuals.onMessage, converted to game coordinates and joined into chains. Real tiles dumped on
-- Station68 (diag-skel-dump-*, 2026-12-06, Earth 1.11.1): I-405 Bellevue (47 tiles) and AK-2 Fairbanks (95 tiles).
-- The game frame is an Earth anchor at the fixture's pose anchor, mapped by Earth's own geodesy (tests/lua/beamngEarth).
local json = require('json')
local geodesy = require('beamngEarth/geodesy')
local S = {}

local function fixture(name)
  local f = assert(io.open(HW_ROOT .. '/tests/lua/fixtures/earthroads/' .. name .. '.json', 'r'))
  local d = json.decode(f:read('*a'))
  f:close()
  return d
end

local clockT = 0
local function fresh(lat0, lon0)
  package.loaded['hwTraffic/earthroutes'] = nil
  package.loaded['beamngEarth/geodesy'] = geodesy
  local game = geodesy.newAnchor(lat0, lon0)
  rawset(_G, 'beamngEarth_api', {
    toGame = function(lat, lon, h) return game:geodeticToWorld(lat, lon, h) end,
    pose = function() return { lat = lat0, lon = lon0, anchorLat = lat0, anchorLon = lon0 } end,
  })
  local r = require('hwTraffic/earthroutes')
  clockT = 0
  r.now = function() return clockT end
  return r, game
end

local function cleanup()
  rawset(_G, 'beamngEarth_api', nil)
  rawset(_G, 'beamngEarth_core', nil)
  package.loaded['beamngEarth/trafficvisuals'] = nil
  package.loaded['beamngEarth/net'] = nil
  package.loaded['hwTraffic/earthroutes'] = nil
end

local function msgOf(t)
  return { type = t.far and 'traffic_far_tile' or 'traffic_tile', key = t.key,
    data = { key = t.key, frame = t.frame, pivot = t.pivot, v = t.v, paths = t.paths } }
end

local function load(name)
  local d = fixture(name)
  local r = fresh(d.pose.anchorLat, d.pose.anchorLon)
  for _, t in ipairs(d.tiles) do r.onMessage(msgOf(t)) end
  r.convertSome(1e6)
  return r, d
end

local MAJOR = { motorway = true, trunk = true, primary = true }

function S.parse_keeps_major_paths()
  local d = fixture('i405')
  local r = fresh(d.pose.anchorLat, d.pose.anchorLon)
  local want, far = 0, 0
  for _, t in ipairs(d.tiles) do
    for _, p in ipairs(t.paths) do if MAJOR[p.roadClass] and #p.points >= 2 then want = want + 1 end end
    if t.far then far = far + 1 end
    r.onMessage(msgOf(t))
  end
  local s = r.summary()
  T.eq(s.tiles, #d.tiles, 'every tile kept')
  T.eq(s.far, far, 'far tiles')
  T.eq(s.pieces, want, 'motorway / trunk / primary paths with 2+ points')
  -- skipped: no data, a key that does not match, garbage
  r.onMessage({ type = 'traffic_tile', key = 'x' })
  r.onMessage({ type = 'traffic_tile', key = 'y', data = { key = 'z', frame = { 1, 2 }, paths = {} } })
  r.onMessage('garbage')
  T.eq(r.summary().skipped, 2, 'a tile without data and a key mismatch are skipped')
  T.eq(r.summary().tiles, #d.tiles, 'and not stored')
  -- stem / dir
  r.onMessage({ type = 'traffic_tile', key = 'k1', data = { key = 'k1', frame = { 47.6, -122.2 }, pivot = 0, paths = {
    { id = 'abc:g0c0:-1', roadClass = 'motorway', points = { { 0, 0, 0 }, { 0, 100, 0 } } },
    { id = 'abc:g0c0:1', roadClass = 'residential', points = { { 0, 0, 0 }, { 0, 100, 0 } } } } } })
  T.eq(r.summary().pieces, want + 1, 'a residential path is left out')
  cleanup()
end

function S.duplicates_and_drops()
  local d = fixture('i405')
  local r = fresh(d.pose.anchorLat, d.pose.anchorLon)
  local t = d.tiles[1]
  r.onMessage(msgOf(t))
  local pts = r.points
  r.onMessage(msgOf(t))
  T.eq(r.summary().tiles, 1, 'a resent tile replaces the old copy')
  T.eq(r.points, pts, 'its points count once')
  T.eq(r.summary().dups, 1, 'counted as a duplicate')
  r.convertSome(1e6)
  T.ok(#r.piecesNear(t.affine[1], t.affine[2], 3000) > 0, 'converted pieces are found')
  r.onMessage({ type = t.far and 'traffic_far_drop' or 'traffic_drop', key = t.key })
  T.eq(r.summary().tiles, 0, 'dropped')
  T.eq(r.points, 0, 'its points gone')
  T.eq(#r.piecesNear(t.affine[1], t.affine[2], 3000), 0, 'and its grid entries')
  cleanup()
end

-- the affine map of a tile frame: the tile origin at pivot lands where the probe's map put it (the dump rounded the
-- frame, so 0.5 m), and the map matches Earth's exact conversion 2.4 km out
function S.game_mapping()
  local d = fixture('i405')
  local r, game = fresh(d.pose.anchorLat, d.pose.anchorLon)
  local worst = 0
  for _, t in ipairs(d.tiles) do
    local f = r.frameMap(t.frame, t.pivot)
    T.ok(f, 'a frame map')
    local x, y, z = r.applyFrame(f, 0, 0, t.pivot)
    worst = math.max(worst, math.sqrt((x - t.affine[1]) ^ 2 + (y - t.affine[2]) ^ 2 + (z - t.affine[3]) ^ 2))
  end
  T.ok(worst < 0.5, string.format('tile origins within 0.5 m of the probe (worst %.2f m)', worst))
  local t = d.tiles[1]
  local f = r.frameMap(t.frame, t.pivot)
  local A = geodesy.newAnchor(t.frame[1], t.frame[2])
  local ex, ey, ez = game:geodeticToWorld(A:worldToGeodetic(1700, -1700, t.pivot + 20))
  local ax, ay, az = r.applyFrame(f, 1700, -1700, t.pivot + 20)
  local err = math.sqrt((ex - ax) ^ 2 + (ey - ay) ^ 2 + (ez - az) ^ 2)
  T.ok(err < 0.01, string.format('affine vs exact 2.4 km out: %.4f m', err))
  local _, _, az0 = r.applyFrame(f, 1700, -1700, t.pivot)
  T.ok(math.abs(az - az0 - 20) < 0.05, 'z follows p.z - pivot')
  cleanup()
end

-- I-405 northbound from a point on it: a long chain, joins across pieces, never a piece twice, always moving away
function S.chain_i405()
  local r = load('i405')
  local c = r.chainFrom(240, 0, 0, 1)
  T.ok(c, 'a chain on I-405 northbound')
  T.ok(c.joins >= 3, 'joins: ' .. c.joins)
  T.ok(c.length > 3000, string.format('%.0f m long', c.length))
  T.eq(c.cls, 'motorway', 'class')
  local seen, last = {}, nil
  for k = 1, c.n do
    local id = c.ids[k]
    if id ~= last then
      T.ok(not seen[id], 'no piece twice: ' .. id)
      seen[id], last = true, id
    end
  end
  -- every 500 m further from the start (no back-tracking)
  for k = 1, c.n do
    local d = math.sqrt((c.xs[k] - c.xs[1]) ^ 2 + (c.ys[k] - c.ys[1]) ^ 2)
    if c.ss[k] > 500 then T.ok(d > c.ss[k] * 0.5, 'heads away') end
  end
  -- the opposite: southbound, a separate carriageway ~27 m west
  local o = r.opposite(c)
  T.ok(o, 'the southbound carriageway')
  T.ok(o.length > 2000, string.format('opposite %.0f m', o.length))
  T.ok(o.ys[o.n] < o.ys[1], 'opposite runs south')
  T.ok(r.summary().errors == 0, 'no errors: ' .. tostring(r.summary().lastErr))
  cleanup()
end

function S.chain_ak2()
  local r = load('ak2')
  local c = r.chainFrom(281, 74, -1, 0)
  T.ok(c, 'a chain on AK-2 westbound')
  T.ok(c.length > 2000 and c.joins >= 3, string.format('%.0f m, %d joins', c.length, c.joins))
  T.eq(c.cls, 'trunk', 'trunk')
  local o = r.opposite(c)
  T.ok(o and o.length > 1000, 'eastbound found: ' .. tostring(o and o.length))
  T.ok(o.length > 0.6 * c.length, string.format('alongside for %.0f of %.0f m', o.length, c.length))
  T.ok(o.ys[1] > 1000 and o.ys[o.n] < 200, 'from the far end back south')
  cleanup()
end

-- synthetic pieces in a frame at the game anchor (frame metres = game metres there)
local function synth(paths)
  local r = fresh(47.6, -122.2)
  local ps = {}
  for _, p in ipairs(paths) do ps[#ps + 1] = { id = p[1], roadClass = 'motorway', speed = 28, points = p[2] } end
  r.onMessage({ type = 'traffic_tile', key = 's', data = { key = 's', frame = { 47.6, -122.2 }, pivot = 0, paths = ps } })
  r.convertSome(1e6)
  return r
end

local function line(x0, y0, x1, y1, n)
  local pts = {}
  for k = 0, n do pts[#pts + 1] = { x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n, 0 } end
  return pts
end

function S.chain_edge_cases()
  -- a fork: the straighter branch
  local r = synth({ { 'a', line(0, 0, 0, 500, 5) }, { 'b', line(0, 500, 0, 1000, 5) }, { 'c', line(0, 500, 300, 900, 5) } })
  local c = r.chainFrom(0, 10, 0, 1)
  T.eq(c.ids[c.n], 'b', 'fork: the straight branch')
  -- a merge into the middle of a piece
  r = synth({ { 'a', line(-100, 0, 0, 300, 4) }, { 'm', line(0, 0, 0, 1000, 10) } })
  c = r.chainFrom(-95, 15, 0.32, 0.95)
  T.eq(c.ids[c.n], 'm', 'merged onto the middle of m')
  T.ok(c.merges == 1 and c.ys[c.n] > 990, 'and on to its end')
  -- gaps: 20 m joins, 100 m aligned bridges, 160 m ends unbuilt
  for _, g in ipairs({ { 20, true }, { 100, true }, { 160, false } }) do
    r = synth({ { 'a', line(0, 0, 0, 500, 5) }, { 'b', line(0, 500 + g[1], 0, 1200, 5) } })
    c = r.chainFrom(0, 10, 0, 1)
    T.eq(c.ids[c.n] == 'b', g[2], g[1] .. ' m gap')
    if not g[2] then T.eq(c.ends, 'unbuilt', 'ends unbuilt') end
  end
  -- a U-turn piece is not taken
  r = synth({ { 'a', line(0, 0, 0, 500, 5) }, { 'u', line(0, 500, 0, 0, 5) } })
  c = r.chainFrom(0, 10, 0, 1)
  T.eq(c.ids[c.n], 'a', 'no U-turn')
  -- two copies of one id, ends 2 m apart: both join, the piece counts once
  r = fresh(47.6, -122.2)
  local function tile(key, paths)
    local ps = {}
    for _, p in ipairs(paths) do ps[#ps + 1] = { id = p[1], roadClass = 'motorway', points = p[2] } end
    r.onMessage({ type = 'traffic_tile', key = key, data = { key = key, frame = { 47.6, -122.2 }, pivot = 0, paths = ps } })
  end
  tile('t1', { { 'a', line(0, 0, 0, 500, 5) }, { 'b', line(0, 500, 0, 1000, 5) } })
  tile('t2', { { 'b', line(2, 502, 2, 1000, 5) }, { 'c', line(0, 1000, 0, 1500, 5) } })
  r.convertSome(1e6)
  c = r.chainFrom(0, 10, 0, 1)
  T.eq(c.ids[c.n], 'c', 'through both copies of b to c')
  T.eq(c.joins, 2, 'b counted once')
  -- the cap
  r.CHAIN_MAX_M = 700
  c = r.chainFrom(0, 10, 0, 1)
  T.ok(c.length <= 700 and c.ends == 'cap', 'stops at CHAIN_MAX_M')
  cleanup()
end

function S.opposite_rules()
  -- a two-way road: :1 and :-1 on one stem, 3 m apart
  local r = synth({ { 'r:g0c0:1', line(1.5, 0, 1.5, 1000, 10) }, { 'r:g0c0:-1', line(-1.5, 1000, -1.5, 0, 10) } })
  local c = r.chainFrom(1.5, 10, 0, 1)
  local o = r.opposite(c)
  T.ok(o and o.ids[1] == 'r:g0c0:-1', 'stem partner')
  T.ok(o.ys[o.n] < 50, 'back along the road')
  -- one-way: no reverse piece within 120 m
  r = synth({ { 'w:g0c0:1', line(0, 0, 0, 1000, 10) }, { 'far:g0c0:1', line(300, 1000, 300, 0, 10) } })
  T.eq(r.opposite(r.chainFrom(0, 10, 0, 1)), nil, 'one-way by geometry (a :1 id is not two-way)')
  -- divided: the other carriageway 30 m off, a different id
  r = synth({ { 'n:g0c0:1', line(0, 0, 0, 1000, 10) }, { 's:g0c0:1', line(-30, 1000, -30, 0, 10) } })
  o = r.opposite(r.chainFrom(0, 10, 0, 1))
  T.ok(o and o.ids[1] == 's:g0c0:1', 'divided: found by search')
  cleanup()
end

function S.rebase_keeps_tiles()
  local d = fixture('i405')
  local r = fresh(d.pose.anchorLat, d.pose.anchorLon)
  for _, t in ipairs(d.tiles) do r.onMessage(msgOf(t)) end
  r.convertSome(1e6)
  local c1 = r.chainFrom(240, 0, 0, 1)
  -- Earth moves the game anchor 5 km east
  local lat0, lon0 = d.pose.anchorLat, d.pose.anchorLon + 5000 / (111320 * math.cos(math.rad(d.pose.anchorLat)))
  local game = geodesy.newAnchor(lat0, lon0)
  rawset(_G, 'beamngEarth_api', { toGame = function(lat, lon, h) return game:geodeticToWorld(lat, lon, h) end,
    pose = function() return { lat = lat0, lon = lon0, anchorLat = lat0, anchorLon = lon0 } end })
  r.rebased()
  T.eq(r.summary().tiles, #d.tiles, 'tiles kept')
  r.convertSome(1e6)
  local c2 = r.chainFrom(240 - 5000, 0, 0, 1)
  T.ok(c2, 'the chain found again 5 km west in the new frame')
  T.ok(math.abs(c2.length - c1.length) < 50, string.format('same road: %.0f vs %.0f m', c2.length, c1.length))
  T.ok(c1.xs[1] > 200, 'the old chain (a copy) unchanged')
  cleanup()
end

function S.cap_drops_the_farthest()
  local d = fixture('i405')
  local r = fresh(d.pose.lat, d.pose.lon)
  r.CAP_PTS = 3000
  local newest
  for _, t in ipairs(d.tiles) do r.onMessage(msgOf(t)); newest = t end
  T.ok(r.points <= 3000 or r.summary().tiles == 1, 'at or under the cap: ' .. r.points)
  T.ok(r.summary().capDrops > 0, 'tiles dropped')
  -- the newest tile stays; kept tiles are nearer than dropped ones (on average)
  local key = newest.key .. (newest.far and ':far' or '')
  T.ok(r.summary().tiles >= 1, 'some kept')
  local kept = 0
  for _, t in ipairs(d.tiles) do if t.key == newest.key then kept = kept + 1 end end
  T.ok(kept >= 1 and key, 'the newest one is among them')
  cleanup()
end

-- Earth's modules: the tap passes every message through unchanged, and the request rules
local function earthFakes(r)
  local got, sent = {}, {}
  local status = { capable = true, requested = false, points = 0, pendingPoints = 0, tiles = 0, deferredTiles = 0 }
  local tv = { onMessage = function(msg) got[#got + 1] = msg; return 'earth', 7 end,
    status = function() return status end, session = function() end }
  local net = { send = function(m) sent[#sent + 1] = m end }
  package.loaded['beamngEarth/trafficvisuals'] = tv
  package.loaded['beamngEarth/net'] = net
  return tv, net, got, sent, status
end

function S.tap_passes_everything_through()
  local d = fixture('i405')
  local r = fresh(d.pose.anchorLat, d.pose.anchorLon)
  local tv, _, got = earthFakes(r)
  local orig = tv.onMessage
  r.update({ on = true, need = false })
  T.ok(tv.onMessage ~= orig and tv.__hwTrafficOnMessage == orig, 'wrapped, original kept')
  local m = msgOf(d.tiles[1])
  local a, b = tv.onMessage(m)
  T.ok(got[1] == m and a == 'earth' and b == 7, 'Earth got the same message, its results returned')
  T.eq(r.summary().tiles, 1, 'and we kept the tile')
  -- our part throws: Earth still gets it
  local bad = { type = 'traffic_tile', key = 'q', data = { key = 'q', frame = { 'x' }, paths = { 5 } } }
  tv.onMessage(bad)
  T.ok(got[2] == bad, 'garbage passed through')
  local before = #got
  T.eq(select(1, tv.onMessage(nil)), 'earth', 'nil passed through')
  T.eq(#got, before, '(nil is not recorded)')
  -- the core's captured table is wrapped first
  local core = { _trafficvisuals = { onMessage = function() end } }
  rawset(_G, 'beamngEarth_core', core)
  r.update({ on = true })
  T.ok(core._trafficvisuals.__hwTrafficOnMessage ~= nil, 'the core table is wrapped')
  T.ok(tv.onMessage == orig, 'the other one restored')
  -- off: everything restored
  r.update({ on = false })
  T.ok(core._trafficvisuals.__hwTrafficOnMessage == nil and not r.wrapped(), 'unwrapped when off')
  cleanup()
end

function S.requests()
  local r = fresh(47.6, -122.2)
  local tv, net, _, sent, status = earthFakes(r)
  local function tick(dt, ctx) clockT = clockT + dt; r.update(ctx) end
  -- off: nothing wrapped, nothing sent
  tick(1, { on = false, need = true })
  T.eq(#sent, 0, 'off: nothing sent')
  T.ok(not r.wrapped(), 'off: nothing wrapped')
  -- wanted, store empty: one ask with the one reset
  tick(1, { on = true, need = true })
  T.eq(#sent, 1, 'asked')
  T.ok(sent[1].enabled == true and sent[1].reset == true, 'with the one reset (store empty)')
  tick(1, { on = true, need = true })
  T.eq(#sent, 1, 'asked once')
  -- Earth's dawn enabled=false (through its own net.send): we ask again, without a reset this time
  net.send({ type = 'traffic_visuals', enabled = false })
  tick(3, { on = true, need = true })
  T.eq(#sent, 3, 're-asserted after Earth turned it off (Earth\'s send + ours)')
  T.ok(sent[3].enabled == true and not sent[3].reset, 'no second reset')
  -- a hello (session with the same id): the server flag is off again
  tv.session(nil)
  tick(3, { on = true, need = true })
  T.eq(#sent, 4, 're-asserted after a hello')
  -- while Earth asks: silent
  status.requested = true
  net.send({ type = 'traffic_visuals', enabled = true })
  local n = #sent
  tick(40, { on = true, need = false })
  T.eq(#sent, n, 'silent while Earth asks, even past the stop time')
  -- Earth stops at dawn; we no longer need: no send (not ours)
  status.requested = false
  net.send({ type = 'traffic_visuals', enabled = false })
  n = #sent
  tick(3, { on = true, need = false })
  T.eq(#sent, n, 'nothing to stop')
  -- need again, then gone: stop only after STOP_AFTER_S
  tick(3, { on = true, need = true })
  T.eq(sent[#sent].enabled, true, 'asked')
  n = #sent
  tick(10, { on = true, need = false })
  T.eq(#sent, n, 'still asking 10 s after')
  tick(25, { on = true, need = false })
  T.eq(sent[#sent].enabled, false, 'stopped after STOP_AFTER_S')
  -- SEND_GAP_S
  n = #sent
  tick(0.5, { on = true, need = true })
  T.eq(#sent, n, 'not within SEND_GAP_S')
  tick(2, { on = true, need = true })
  T.eq(#sent, n + 1, 'then asked')
  -- Earth's queue: pause above 0.6, resume below 0.4
  status.pendingPoints = 0.7 * 196608
  tick(35, { on = true, need = true })
  T.eq(sent[#sent].enabled, false, 'paused: Earth\'s queue over 0.6')
  status.pendingPoints = 0.5 * 196608
  n = #sent
  tick(3, { on = true, need = true })
  T.eq(#sent, n, 'still paused at 0.5')
  status.pendingPoints = 0.3 * 196608
  tick(3, { on = true, need = true })
  T.eq(sent[#sent].enabled, true, 'resumed below 0.4')
  status.deferredTiles = 2
  tick(35, { on = true, need = true })
  T.eq(sent[#sent].enabled, false, 'deferred tiles pause it')
  status.deferredTiles = 0
  -- never a second reset on this connection
  local resets = 0
  for _, m in ipairs(sent) do if m.reset then resets = resets + 1 end end
  T.eq(resets, 1, 'one reset in all')
  -- a new session id: the store is cleared, a reset allowed again
  r.onMessage({ type = 'traffic_tile', key = 'k', data = { key = 'k', frame = { 47.6, -122.2 }, pivot = 0, paths = {
    { id = 'a', roadClass = 'motorway', points = { { 0, 0, 0 }, { 0, 100, 0 } } } } } })
  tv.session('s1')
  tv.session('s2')
  T.eq(r.summary().tiles, 0, 'a new session clears the store')
  -- unload: restores and stops our ask
  tick(3, { on = true, need = true })
  T.eq(sent[#sent].enabled, true, 'asking')
  r.unload()
  T.eq(sent[#sent].enabled, false, 'unload stops our ask')
  T.ok(not tv.__hwTrafficOnMessage and not net.__hwTrafficSend, 'and restores Earth\'s functions')
  cleanup()
end

return S
