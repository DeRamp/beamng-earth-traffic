-- hwTraffic earthroutes: Stage 2 of the Earth road data (docs/plan-road-skeleton.md, "the route store and chains";
-- used through earthroads.lua, which re-exports this module's calls). BeamNG.Earth's server sends "distant traffic"
-- route tiles: the main roads out to 5.5 km (all classes) and 11 km (motorway to tertiary) as lines with heights, in
-- 2 km tiles, for Earth's own distant night lights. We keep the motorway / trunk / primary lines of every tile that
-- comes (a tap on Earth's trafficvisuals.onMessage, which still gets every message unchanged), convert them to game
-- coordinates a slice at a time and join them into long chains ahead of a point (step 0, 2026-12-06: pieces never
-- continue their id; 55-65 % join end to start within 2 m, the rest into the middle of another piece or across gaps).
--
-- Requests: the server sends tiles only while the connection's traffic_visuals flag is on, which Earth's lights and
-- we share. We ask only while a road with no data needs it (ctx.need), and never while Earth's queue is filling.
-- The server sends a tile once per connection: tiles that went by before we listened come again only after a reset,
-- so one reset is allowed per connection, while our store is empty and Earth's lights are not asking (Aidan
-- 2026-12-06, "allow one reset"; in step 0 a reset cost 17-74 tiles once).
--
-- Every read of Earth's modules is guarded; with config.t.earthRoutes off nothing is wrapped and nothing is sent.
local M = {}

M.ROUTE_CLASSES = { motorway = true, trunk = true, primary = true }
M.CAP_PTS = 60000          -- our own point cap (major points)
M.CELL_M = 200             -- grid cell for piece lookups
M.QUEUE_STOP, M.QUEUE_GO = 0.6, 0.4    -- pause our daytime ask above this share of Earth's caps, resume below
M.EARTH_PTS_CAP, M.EARTH_TILES_CAP = 196608, 384
M.STOP_AFTER_S = 30        -- need must be false this long before we stop asking
M.SEND_GAP_S = 2           -- at most one send from us per this many seconds
M.CONVERT_MS = 0.5         -- conversion budget per update
M.JOIN_M = 3               -- end-to-start join (copies of one id differ by up to 2 m at their ends)
M.JOIN_SEARCH_M = 25
M.JOIN_DEG = 30
M.GAP_BRIDGE_M = 150
M.BRIDGE_LAT_M = 15
M.OPP_KEEP_M = 60
M.PAIR_SEARCH_M = 120
M.CHAIN_MAX_M = 6500

local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min
local atan2 = math.atan2 or math.atan
local clock = os.clockhp or os.clock

local tiles = {}           -- key (':far' for far tiles) -> { far, frame, pivot, pieces, pts, at }
local byId = {}            -- piece id -> { [tileKey] = piece index }
local game = {}            -- tileKey -> { [i] = { xs, ys, zs, ss, n, length } } (game coordinates)
local queue = {}           -- tile keys waiting for conversion
local grid = {}            -- cell -> { { key, i, seg } } (segments of converted pieces)
local starts = {}          -- cell -> { { key, i } } (first points of converted pieces)
local frames = {}          -- 'lat,lon,pivot' -> affine map (cleared on a rebase / a new game anchor)
local frameAnchor = nil
M.points = 0

M.stats = { tiles = 0, near = 0, far = 0, pieces = 0, dups = 0, drops = 0, capDrops = 0, skipped = 0, errors = 0,
  sends = 0, resets = 0, converted = 0, lastTileT = nil, tapMs = 0, tapN = 0 }
M.lastErr = nil

-- request bookkeeping
local R = { serverOn = false, weSentOn = false, lastSend = -math.huge, wantUntil = -math.huge, paused = false,
  resetDone = false, session = nil }
M.R = R

local wrapped = nil        -- { tv, onMessage, session, net, send }

M.now = function() return clock() end     -- (tests replace it)
local function now() return M.now() end

local function diag() return package.loaded['hwTraffic/diag'] end
local function log(lvl, fmt, ...)
  local d = diag()
  if d then d.log(lvl, 'earth', fmt, ...) end
end

-- ------------------------------------------------------------------ the store
local function cellOf(x, y) local C = M.CELL_M; return floor(x / C), floor(y / C) end
local function ckey(i, j) return i * 1000003 + j end

local function ungrid(key)
  local g = game[key]
  if not g then return end
  for _, list in pairs(grid) do
    for k = #list, 1, -1 do if list[k][1] == key then table.remove(list, k) end end
  end
  for _, list in pairs(starts) do
    for k = #list, 1, -1 do if list[k][1] == key then table.remove(list, k) end end
  end
  game[key] = nil
end

local function removeTile(key)
  local t = tiles[key]
  if not t then return false end
  for i, p in ipairs(t.pieces) do
    local ids = byId[p.id]
    if ids and ids[key] == i then
      ids[key] = nil
      if next(ids) == nil then byId[p.id] = nil end
    end
  end
  ungrid(key)
  for k = #queue, 1, -1 do if queue[k] == key then table.remove(queue, k) end end
  M.points = M.points - t.pts
  M.stats.tiles, M.stats.pieces = M.stats.tiles - 1, M.stats.pieces - #t.pieces
  if t.far then M.stats.far = M.stats.far - 1 else M.stats.near = M.stats.near - 1 end
  tiles[key] = nil
  return true
end

function M.clear()
  tiles, byId, game, queue, grid, starts, frames, frameAnchor = {}, {}, {}, {}, {}, {}, {}, nil
  M.points = 0
  local s = M.stats
  s.tiles, s.near, s.far, s.pieces = 0, 0, 0, 0
end

-- the player's pose lat / lon (for the cap), or nil
local function playerLL()
  local api = rawget(_G, 'beamngEarth_api')
  if type(api) ~= 'table' or type(api.pose) ~= 'function' then return nil end
  local ok, p = pcall(api.pose)
  if ok and type(p) == 'table' and p.lat and p.lon then return p.lat, p.lon end
  return nil
end

local function capStore(keep)
  if M.points <= M.CAP_PTS then return end
  local lat, lon = playerLL()
  local list = {}
  for key, t in pairs(tiles) do
    if key ~= keep then
      local d
      if lat and t.frame then
        local dy = (t.frame[1] - lat) * 111320
        local dx = (t.frame[2] - lon) * 111320 * math.cos(math.rad(lat))
        d = dx * dx + dy * dy
      else
        d = -(t.at or 0)        -- no pose: the oldest first
      end
      list[#list + 1] = { key, d }
    end
  end
  table.sort(list, function(a, b) return a[2] > b[2] end)
  for _, e in ipairs(list) do
    if M.points <= M.CAP_PTS then break end
    removeTile(e[1])
    M.stats.capDrops = M.stats.capDrops + 1
  end
end

-- one Earth message (the tap's part: no per-point work)
function M.onMessage(msg)
  if type(msg) ~= 'table' then return end
  local ty = msg.type
  if ty == 'traffic_drop' or ty == 'traffic_far_drop' then
    if msg.key ~= nil then
      local key = tostring(msg.key) .. (ty == 'traffic_far_drop' and ':far' or '')
      if removeTile(key) then M.stats.drops = M.stats.drops + 1 end
    end
    return
  end
  if ty ~= 'traffic_tile' and ty ~= 'traffic_far_tile' then return end
  local data = msg.data
  if type(data) ~= 'table' or type(data.paths) ~= 'table' or type(data.frame) ~= 'table' or data.key ~= msg.key then
    M.stats.skipped = M.stats.skipped + 1
    return
  end
  local far = ty == 'traffic_far_tile'
  local key = tostring(msg.key) .. (far and ':far' or '')
  if tiles[key] then removeTile(key); M.stats.dups = M.stats.dups + 1 end
  local pieces, pts = {}, 0
  for _, p in ipairs(data.paths) do
    if type(p) == 'table' and M.ROUTE_CLASSES[p.roadClass] and type(p.points) == 'table' and #p.points >= 2
        and p.id ~= nil then
      local id = tostring(p.id)
      local stem, d = id:match('^(.*):(%-?1)$')
      pieces[#pieces + 1] = { id = id, stem = stem or id, dir = tonumber(d) or 0, cls = p.roadClass,
        speed = tonumber(p.speed), offset = tonumber(p.offset) or 0, points = p.points }
      pts = pts + #p.points
    end
  end
  local t = { far = far, frame = { tonumber(data.frame[1]), tonumber(data.frame[2]) }, pivot = tonumber(data.pivot) or 0,
    pieces = pieces, pts = pts, at = now() }
  if not (t.frame[1] and t.frame[2]) then M.stats.skipped = M.stats.skipped + 1; return end
  tiles[key] = t
  for i, p in ipairs(pieces) do
    byId[p.id] = byId[p.id] or {}
    byId[p.id][key] = i
  end
  M.points = M.points + pts
  M.stats.tiles, M.stats.pieces = M.stats.tiles + 1, M.stats.pieces + #pieces
  if far then M.stats.far = M.stats.far + 1 else M.stats.near = M.stats.near + 1 end
  M.stats.lastTileT = now()
  if #pieces > 0 then queue[#queue + 1] = key end
  capStore(key)
end

-- ------------------------------------------------------------------ tile frame -> game
local function toGame(lat, lon, h)
  local api = rawget(_G, 'beamngEarth_api')
  if type(api) ~= 'table' or type(api.toGame) ~= 'function' then return nil end
  local ok, a, b, c = pcall(api.toGame, lat, lon, h)
  if not ok or a == nil then return nil end
  if type(a) == 'table' or type(a) == 'cdata' then return a.x, a.y, a.z end
  return a, b, c
end

local function anchorKey()
  local api = rawget(_G, 'beamngEarth_api')
  if type(api) ~= 'table' or type(api.pose) ~= 'function' then return '' end
  local ok, p = pcall(api.pose)
  if ok and type(p) == 'table' and p.anchorLat then return tostring(p.anchorLat) .. ',' .. tostring(p.anchorLon) end
  return ''
end

-- the affine map of a tile frame (ENU metres at pivot height) into the game: game = o + e x + n y + u (z - pivot);
-- four exact conversions (Earth's geodesy then toGame), exact to 0.000 m over a tile in step 0. nil on failure.
function M.frameMap(frame, pivot)
  local fk = tostring(frame[1]) .. ',' .. tostring(frame[2]) .. ',' .. tostring(pivot)
  local f = frames[fk]
  if f then return f end
  local geodesy = package.loaded['beamngEarth/geodesy']
  if type(geodesy) ~= 'table' or type(geodesy.newAnchor) ~= 'function' then return nil end
  local ok, res = pcall(function()
    local A = geodesy.newAnchor(frame[1], frame[2])
    local function g(x, y, z) return toGame(A:worldToGeodetic(x, y, z)) end
    local ox, oy, oz = g(0, 0, pivot)
    local ex, ey, ez = g(1000, 0, pivot)
    local nx, ny, nz = g(0, 1000, pivot)
    local ux, uy, uz = g(0, 0, pivot + 50)
    if not (ox and ex and nx and ux) then return nil end
    return { ox, oy, oz, (ex - ox) / 1000, (ey - oy) / 1000, (ez - oz) / 1000, (nx - ox) / 1000, (ny - oy) / 1000,
      (nz - oz) / 1000, (ux - ox) / 50, (uy - oy) / 50, (uz - oz) / 50, pivot }
  end)
  if ok and res then frames[fk] = res; return res end   -- (a failure, mid-rebase, is tried again next time)
  return nil
end

local function apply(f, x, y, z)
  local s = (z or f[13]) - f[13]
  return f[1] + f[4] * x + f[7] * y + f[10] * s, f[2] + f[5] * x + f[8] * y + f[11] * s,
    f[3] + f[6] * x + f[9] * y + f[12] * s
end
M.applyFrame = apply

local function addGrid(key, i, L)
  local C = M.CELL_M
  for k = 1, L.n - 1 do
    local ax, ay, bx, by = L.xs[k], L.ys[k], L.xs[k + 1], L.ys[k + 1]
    local seen = {}
    for ci = floor((min(ax, bx) - M.JOIN_M) / C), floor((max(ax, bx) + M.JOIN_M) / C) do
      for cj = floor((min(ay, by) - M.JOIN_M) / C), floor((max(ay, by) + M.JOIN_M) / C) do
        local ck = ckey(ci, cj)
        if not seen[ck] then
          seen[ck] = true
          local list = grid[ck]
          if not list then list = {}; grid[ck] = list end
          list[#list + 1] = { key, i, k }
        end
      end
    end
  end
  local ci, cj = cellOf(L.xs[1], L.ys[1])
  local ck = ckey(ci, cj)
  local list = starts[ck]
  if not list then list = {}; starts[ck] = list end
  list[#list + 1] = { key, i }
end

-- convert one tile; false when its frame can't be mapped yet
local function convert(key)
  local t = tiles[key]
  if not t then return true end
  local f = M.frameMap(t.frame, t.pivot)
  if not f then return false end
  local out = {}
  for i, p in ipairs(t.pieces) do
    local L = { xs = {}, ys = {}, zs = {}, ss = {}, n = 0, length = 0 }
    for _, q in ipairs(p.points) do
      local x, y, z = apply(f, tonumber(q[1]) or 0, tonumber(q[2]) or 0, tonumber(q[3]) or t.pivot)
      local n = L.n
      local d = n > 0 and sqrt((x - L.xs[n]) ^ 2 + (y - L.ys[n]) ^ 2) or 0
      if n == 0 or d > 0.05 then
        n = n + 1
        L.n, L.xs[n], L.ys[n], L.zs[n] = n, x, y, z
        L.length = L.length + d
        L.ss[n] = L.length
      end
    end
    if L.n >= 2 then out[i] = L end
  end
  game[key] = out
  for i, L in pairs(out) do addGrid(key, i, L) end
  M.stats.converted = M.stats.converted + 1
  return true
end

local function convertSome(budgetMs)
  local ak = anchorKey()
  if ak ~= frameAnchor then
    -- a new game anchor (a missed rebase hook): every map and game copy is stale
    if frameAnchor ~= nil then M.rebased() end
    frameAnchor = ak
  end
  local deadline = now() + (budgetMs or M.CONVERT_MS) / 1000
  local k = 1
  while k <= #queue do
    local key = queue[k]
    if convert(key) then table.remove(queue, k) else k = k + 1 end
    if now() >= deadline then break end
  end
end
M.convertSome = convertSome

-- BeamNG.Earth moved the world: the tiles stay (lat / lon frames), their game copies and the frame maps go
function M.rebased()
  frames, game, grid, starts = {}, {}, {}, {}
  queue = {}
  for key, t in pairs(tiles) do if #t.pieces > 0 then queue[#queue + 1] = key end end
  frameAnchor = anchorKey()
end

-- ------------------------------------------------------------------ geometry on the converted pieces
local function bearingOf(dx, dy) return math.deg(atan2(dx, dy)) % 360 end
local function angle(a, b) return abs((a - b + 180) % 360 - 180) end

local function segBearing(L, k) return bearingOf(L.xs[k + 1] - L.xs[k], L.ys[k + 1] - L.ys[k]) end

-- nearest point of segment k of L to (x, y): t, distance, px, py
local function onSeg(L, k, x, y)
  local ax, ay = L.xs[k], L.ys[k]
  local ex, ey = L.xs[k + 1] - ax, L.ys[k + 1] - ay
  local l2 = ex * ex + ey * ey
  local t = l2 > 0 and max(0, min(1, ((x - ax) * ex + (y - ay) * ey) / l2)) or 0
  local px, py = ax + ex * t, ay + ey * t
  return t, sqrt((px - x) ^ 2 + (py - y) ^ 2), px, py
end

-- every converted segment within r of (x, y): { key, i, k, t, d, px, py }
local function segsNear(x, y, r)
  local out, seen = {}, {}
  local C = M.CELL_M
  for ci = floor((x - r) / C), floor((x + r) / C) do
    for cj = floor((y - r) / C), floor((y + r) / C) do
      for _, e in ipairs(grid[ckey(ci, cj)] or {}) do
        local id = e[1] .. '|' .. e[2] .. '|' .. e[3]
        if not seen[id] then
          seen[id] = true
          local L = game[e[1]] and game[e[1]][e[2]]
          if L then
            local t, d, px, py = onSeg(L, e[3], x, y)
            if d <= r then out[#out + 1] = { e[1], e[2], e[3], t, d, px, py } end
          end
        end
      end
    end
  end
  return out
end

local function startsNear(x, y, r)
  local out = {}
  local C = M.CELL_M
  for ci = floor((x - r) / C), floor((x + r) / C) do
    for cj = floor((y - r) / C), floor((y + r) / C) do
      for _, e in ipairs(starts[ckey(ci, cj)] or {}) do
        local L = game[e[1]] and game[e[1]][e[2]]
        if L then
          local d = sqrt((L.xs[1] - x) ^ 2 + (L.ys[1] - y) ^ 2)
          if d <= r then out[#out + 1] = { e[1], e[2], d } end
        end
      end
    end
  end
  return out
end

function M.piecesNear(x, y, r)
  local out, seen = {}, {}
  for _, s in ipairs(segsNear(x, y, r)) do
    local p = tiles[s[1]] and tiles[s[1]].pieces[s[2]]
    local id = s[1] .. '|' .. s[2]
    if p and not seen[id] then
      seen[id] = true
      out[#out + 1] = { key = s[1], i = s[2], id = p.id, cls = p.cls, d = s[5], line = game[s[1]][s[2]] }
    end
  end
  return out
end

local function pieceOf(key, i) return tiles[key] and tiles[key].pieces[i] end

-- ------------------------------------------------------------------ chains
-- A chain: a copy of the lines it follows (game coordinates), so a tile drop never pulls a line from under it.
local function newChain()
  return { xs = {}, ys = {}, zs = {}, ss = {}, n = 0, length = 0, ids = {}, src = {}, joins = 0, bridges = 0, merges = 0 }
end

local function push(c, x, y, z, id, key, i, k)
  local n = c.n
  local d = n > 0 and sqrt((x - c.xs[n]) ^ 2 + (y - c.ys[n]) ^ 2) or 0
  if n > 0 and d < 0.05 then return end
  n = n + 1
  c.n, c.xs[n], c.ys[n], c.zs[n] = n, x, y, z
  c.length = c.length + d
  c.ss[n], c.ids[n], c.src[n] = c.length, id, { key, i, k }
end

-- append piece (key, i) from segment k at t (0..1) to its end
local function follow(c, key, i, k, t)
  local L = game[key][i]
  local p = pieceOf(key, i)
  local x = L.xs[k] + (L.xs[k + 1] - L.xs[k]) * t
  local y = L.ys[k] + (L.ys[k + 1] - L.ys[k]) * t
  local z = L.zs[k] + (L.zs[k + 1] - L.zs[k]) * t
  push(c, x, y, z, p.id, key, i, k)
  for j = k + 1, L.n do
    if c.length + sqrt((L.xs[j] - c.xs[c.n]) ^ 2 + (L.ys[j] - c.ys[c.n]) ^ 2) > M.CHAIN_MAX_M then
      c.ends = 'cap'
      return
    end
    push(c, L.xs[j], L.ys[j], L.zs[j], p.id, key, i, j)
  end
end

local function endBearing(c)
  local n = c.n
  if n < 2 then return c.hb end       -- (started at the very end of a piece: the caller's heading)
  -- over the last ~30 m (vertices 50-65 m apart: the last segment)
  local j = n - 1
  while j > 1 and c.ss[n] - c.ss[j] < 30 do j = j - 1 end
  return bearingOf(c.xs[n] - c.xs[j], c.ys[n] - c.ys[j])
end

-- the next piece after the chain's end: { key, i, k, t, how } or nil
local function nextPiece(c, used, x0, y0)
  local ex, ey = c.xs[c.n], c.ys[c.n]
  local b = endBearing(c)
  local dEnd = sqrt((ex - x0) ^ 2 + (ey - y0) ^ 2)
  local best, bestScore
  local function consider(key, i, k, t, how, extra)
    local p = pieceOf(key, i)
    if not p or used[p.id] then return end
    local L = game[key][i]
    local sb = segBearing(L, k)
    local turn = angle(sb, b)
    if turn > 90 then return end
    -- the piece must take the end further from the chain's start
    local fx, fy = L.xs[L.n], L.ys[L.n]
    if sqrt((fx - x0) ^ 2 + (fy - y0) ^ 2) <= dEnd then return end
    local score = turn + (extra or 0)
    if not bestScore or score < bestScore then best, bestScore = { key, i, k, t, how }, score end
  end
  -- 1. a start within JOIN_M (any id, any copy)
  for _, s in ipairs(startsNear(ex, ey, M.JOIN_M)) do consider(s[1], s[2], 1, 0, 'join') end
  if best then return best end
  -- 2. the middle of another piece within JOIN_M, running the same way: a merge
  for _, s in ipairs(segsNear(ex, ey, M.JOIN_M)) do
    local L = game[s[1]][s[2]]
    if not (s[3] == 1 and s[4] == 0) and angle(segBearing(L, s[3]), b) <= M.JOIN_DEG then
      consider(s[1], s[2], s[3], s[4], 'merge')
    end
  end
  if best then return best end
  -- 3. a start within JOIN_SEARCH_M, aligned
  for _, s in ipairs(startsNear(ex, ey, M.JOIN_SEARCH_M)) do
    local L = game[s[1]][s[2]]
    if angle(segBearing(L, 1), b) <= M.JOIN_DEG then consider(s[1], s[2], 1, 0, 'join', s[3]) end
  end
  if best then return best end
  -- 4. a straight bridge to the best aligned start ahead, up to GAP_BRIDGE_M
  for _, s in ipairs(startsNear(ex, ey, M.GAP_BRIDGE_M)) do
    local L = game[s[1]][s[2]]
    local dx, dy = L.xs[1] - ex, L.ys[1] - ey
    local along = dx * math.sin(math.rad(b)) + dy * math.cos(math.rad(b))
    local lat = abs(dx * math.cos(math.rad(b)) - dy * math.sin(math.rad(b)))
    if along > 0 and lat < M.BRIDGE_LAT_M and angle(segBearing(L, 1), b) <= M.JOIN_DEG
        and angle(bearingOf(dx, dy), b) <= M.JOIN_DEG then
      consider(s[1], s[2], 1, 0, 'bridge', s[3] / 10)
    end
  end
  return best
end

-- the piece to start a chain on at (x, y), heading (hx, hy) (a direction, any length): { key, i, k, t } or nil
local function startAt(x, y, hx, hy)
  local hb = bearingOf(hx, hy)
  local best, bestD
  for _, s in ipairs(segsNear(x, y, M.JOIN_SEARCH_M)) do
    local L = game[s[1]][s[2]]
    if angle(segBearing(L, s[3]), hb) <= M.JOIN_DEG and (not bestD or s[5] < bestD) then
      best, bestD = { s[1], s[2], s[3], s[4] }, s[5]
    end
  end
  return best
end

local function finish(c)
  local first = c.src[1] and pieceOf(c.src[1][1], c.src[1][2])
  c.cls = first and first.cls
  c.speed = first and first.speed
  c.ends = c.ends or 'unbuilt'
  return c
end

-- One carriageway chain from game point (x, y) along heading (hx, hy): a copy (see newChain), or nil when no piece
-- runs that way there. opts.maxM caps it below CHAIN_MAX_M.
function M.chainFrom(x, y, hx, hy, opts)
  local st = startAt(x, y, hx, hy)
  if not st then return nil end
  local cap = M.CHAIN_MAX_M
  if opts and opts.maxM then M.CHAIN_MAX_M = min(cap, opts.maxM) end
  local ok, c = pcall(function()
    local ch = newChain()
    ch.hb = bearingOf(hx, hy)
    local used = {}
    used[pieceOf(st[1], st[2]).id] = true
    follow(ch, st[1], st[2], st[3], st[4])
    local x0, y0 = ch.xs[1], ch.ys[1]
    while not ch.ends do
      local nx = nextPiece(ch, used, x0, y0)
      if not nx then break end
      used[pieceOf(nx[1], nx[2]).id] = true
      ch.joins = ch.joins + 1
      if nx[5] == 'bridge' then ch.bridges = ch.bridges + 1 elseif nx[5] == 'merge' then ch.merges = ch.merges + 1 end
      follow(ch, nx[1], nx[2], nx[3], nx[4])
    end
    return finish(ch)
  end)
  M.CHAIN_MAX_M = cap
  if not ok then M.stats.errors, M.lastErr = M.stats.errors + 1, tostring(c); return nil end
  return c
end

-- The chain for the other direction of chain c, over the same stretch: from its far end, back towards its start.
-- 1. the same stem with the other dir (a two-way road's other half); 2. the nearest piece running the reverse way
-- within PAIR_SEARCH_M (a divided road's other carriageway); 3. nil (one-way, or nothing there). Never c reversed.
function M.opposite(c)
  if not c or c.n < 2 then return nil end
  local n = c.n
  -- the far end, with the direction back along c
  local j = n - 1
  while j > 1 and c.ss[n] - c.ss[j] < 30 do j = j - 1 end
  local bx, by = c.xs[j] - c.xs[n], c.ys[j] - c.ys[n]
  local rb = bearingOf(bx, by)
  local px, py = c.xs[n], c.ys[n]
  local own = {}
  for k = 1, n do own[c.ids[k]] = true end
  -- candidate starts: 1. the stem partner of the last piece; 2. reverse-running pieces within PAIR_SEARCH_M
  local cands = {}
  local last = c.src[n] and pieceOf(c.src[n][1], c.src[n][2])
  if last and last.dir ~= 0 then
    local partner = last.stem .. ':' .. tostring(-last.dir)
    for key, i in pairs(byId[partner] or {}) do
      local L = game[key] and game[key][i]
      for k = 1, (L and L.n or 1) - 1 do
        local _, d, qx, qy = onSeg(L, k, px, py)
        if d <= M.PAIR_SEARCH_M and angle(segBearing(L, k), rb) <= M.JOIN_DEG then cands[#cands + 1] = { d - 1000, qx, qy } end
      end
    end
  end
  for _, s in ipairs(segsNear(px, py, M.PAIR_SEARCH_M)) do
    local L = game[s[1]][s[2]]
    local p = pieceOf(s[1], s[2])
    if p and not own[p.id] and angle(segBearing(L, s[3]), rb) <= M.JOIN_DEG then cands[#cands + 1] = { s[5], s[6], s[7] } end
  end
  table.sort(cands, function(a, b) return a[1] < b[1] end)
  -- each candidate's chain, kept while it runs alongside c (within OPP_KEEP_M: a branch leaving at a fork is cut
  -- soon, AK-2 autopilot run 2026-12-06, where B ran on along another road); the longest such wins
  local geo = require('hwTraffic/geo')
  local cl = geo.polyline((function() local t = {} for k = 1, n do t[k] = { c.xs[k], c.ys[k], c.zs[k] } end return t end)())
  local best, bestLen
  local saved = M.JOIN_SEARCH_M
  M.JOIN_SEARCH_M = 1
  for k = 1, math.min(#cands, 6) do
    local o = M.chainFrom(cands[k][2], cands[k][3], bx, by, { maxM = c.length + 500 })
    if o then
      -- cut where it leaves c
      local keep = 0
      for v = 1, o.n do
        local _, lat = geo.project(cl, o.xs[v], o.ys[v])
        if not lat or abs(lat) > M.OPP_KEEP_M then break end
        keep = v
      end
      if keep >= 2 then
        local len = o.ss[keep]
        if not bestLen or len > bestLen + 1 then
          for v = o.n, keep + 1, -1 do
            o.xs[v], o.ys[v], o.zs[v], o.ss[v], o.ids[v], o.src[v] = nil, nil, nil, nil, nil, nil
          end
          if keep < o.n then o.ends = 'apart' end
          o.n, o.length = keep, len
          best, bestLen = o, len
        end
      end
    end
  end
  M.JOIN_SEARCH_M = saved
  if best and bestLen < math.min(200, c.length / 2) then return nil end
  return best
end

-- ------------------------------------------------------------------ Earth's modules: the tap and the requests
local function earthTv()
  local core = rawget(_G, 'beamngEarth_core')
  local tv = type(core) == 'table' and core._trafficvisuals or nil
  local pl = package.loaded['beamngEarth/trafficvisuals']
  if type(tv) ~= 'table' then tv = pl end
  if type(tv) ~= 'table' or type(tv.onMessage) ~= 'function' then return nil end
  return tv
end

local function earthNet()
  local net = package.loaded['beamngEarth/net']
  if type(net) == 'table' and type(net.send) == 'function' then return net end
  return nil
end

function M.wrapped() return wrapped ~= nil end

local function unwrap()
  local w = wrapped
  if not w then return end
  if w.tv.__hwTrafficOnMessage then w.tv.onMessage, w.tv.__hwTrafficOnMessage = w.tv.__hwTrafficOnMessage, nil end
  if w.tv.__hwTrafficSession then w.tv.session, w.tv.__hwTrafficSession = w.tv.__hwTrafficSession, nil end
  if w.net and w.net.__hwTrafficSend then w.net.send, w.net.__hwTrafficSend = w.net.__hwTrafficSend, nil end
  wrapped = nil
end

local function onSession(id)
  -- any hello: the server's traffic flag is off; a new session id: Earth and the server start over, so do we
  R.serverOn, R.weSentOn = false, false
  if id ~= nil and id ~= R.session then
    if R.session ~= nil then M.clear() end
    R.session, R.resetDone = id, false
  end
end

local function wrap(tv, net)
  -- a reloaded copy of this mod wrapped them: take its originals over
  if tv.__hwTrafficOnMessage then tv.onMessage, tv.__hwTrafficOnMessage = tv.__hwTrafficOnMessage, nil end
  if tv.__hwTrafficSession then tv.session, tv.__hwTrafficSession = tv.__hwTrafficSession, nil end
  local origMsg = tv.onMessage
  tv.__hwTrafficOnMessage = origMsg
  tv.onMessage = function(msg, ...)
    if wrapped and wrapped.tv == tv then
      local t0 = clock()
      local ok, err = pcall(M.onMessage, msg)
      if not ok then M.stats.errors, M.lastErr = M.stats.errors + 1, tostring(err) end
      M.stats.tapMs, M.stats.tapN = M.stats.tapMs + (clock() - t0) * 1000, M.stats.tapN + 1
    end
    return origMsg(msg, ...)
  end
  if type(tv.session) == 'function' then
    local origS = tv.session
    tv.__hwTrafficSession = origS
    tv.session = function(id, ...)
      if wrapped and wrapped.tv == tv then pcall(onSession, id) end
      return origS(id, ...)
    end
  end
  local w = { tv = tv }
  if net then
    if net.__hwTrafficSend then net.send, net.__hwTrafficSend = net.__hwTrafficSend, nil end
    local origSend = net.send
    net.__hwTrafficSend = origSend
    net.send = function(m, ...)
      if wrapped and wrapped.net == net and type(m) == 'table' and m.type == 'traffic_visuals' then
        R.serverOn = m.enabled == true
        if not R.sending then R.weSentOn = false end      -- Earth's own send: the flag is Earth's now
      end
      return origSend(m, ...)
    end
    w.net = net
  end
  wrapped = w
end

local function earthStatus(tv)
  if type(tv.status) ~= 'function' then return {} end
  local ok, s = pcall(tv.status)
  return ok and type(s) == 'table' and s or {}
end

local function send(net, m)
  R.sending = true
  local ok, err = pcall(net.send, m)
  R.sending = false
  if not ok then M.stats.errors, M.lastErr = M.stats.errors + 1, tostring(err); return false end
  R.lastSend = now()
  M.stats.sends = M.stats.sends + 1
  if m.reset then M.stats.resets = M.stats.resets + 1 end
  return true
end

-- About once a second (main.lua). ctx = { on, need, off }.
function M.update(ctx)
  ctx = ctx or {}
  local on = ctx.on and not ctx.off
  local tv, net = earthTv(), earthNet()
  if not on then
    M.unload()
    return
  end
  if not tv then unwrap(); return end
  if not wrapped or wrapped.tv ~= tv or wrapped.net ~= net then
    unwrap()
    wrap(tv, net)
    log('I', 'BeamNG.Earth distant routes: listening (motorway, trunk, primary)')
  end
  convertSome(M.CONVERT_MS)
  if not net then return end
  -- requests
  local t = now()
  local es = earthStatus(tv)
  local earthAsks = es.requested == true
  if ctx.need then R.wantUntil = t + M.STOP_AFTER_S end
  -- Earth's queue (by day nothing drains it): pause above QUEUE_STOP, resume below QUEUE_GO
  local fill = max(((tonumber(es.points) or 0) + (tonumber(es.pendingPoints) or 0)) / M.EARTH_PTS_CAP,
    (tonumber(es.tiles) or 0) / M.EARTH_TILES_CAP)
  if (tonumber(es.deferredTiles) or 0) > 0 or fill > M.QUEUE_STOP then R.paused = true
  elseif fill < M.QUEUE_GO then R.paused = false end
  local want = t < R.wantUntil and es.capable ~= false and not R.paused
  if t - R.lastSend < M.SEND_GAP_S then return end
  if want and not earthAsks and not R.serverOn then
    local m = { type = 'traffic_visuals', enabled = true }
    -- one reset per connection, while we hold nothing (tiles sent before we listened come again)
    if not R.resetDone and M.stats.tiles == 0 then m.reset, R.resetDone = true, true end
    if send(net, m) then R.serverOn, R.weSentOn = true, true end
  elseif not want and not earthAsks and R.serverOn and R.weSentOn then
    if send(net, { type = 'traffic_visuals', enabled = false }) then R.serverOn, R.weSentOn = false, false end
  end
end

-- the mod or the toggle went off: stop our ask, restore Earth's functions; the store stays
function M.unload()
  if wrapped then
    local tv, net = wrapped.tv, wrapped.net
    local es = earthStatus(tv)
    if net and R.serverOn and R.weSentOn and es.requested ~= true then
      local orig = net.__hwTrafficSend or net.send
      pcall(orig, { type = 'traffic_visuals', enabled = false })
      M.stats.sends = M.stats.sends + 1
      R.serverOn, R.weSentOn = false, false
    end
  end
  unwrap()
end

function M.summary()
  local s = M.stats
  return { tiles = s.tiles, near = s.near, far = s.far, pieces = s.pieces, points = M.points, dups = s.dups,
    drops = s.drops, capDrops = s.capDrops, skipped = s.skipped, errors = s.errors, lastErr = M.lastErr,
    sends = s.sends, resets = s.resets, asking = R.serverOn and R.weSentOn, serverOn = R.serverOn, paused = R.paused,
    converted = s.converted, waiting = #queue, wrapped = wrapped ~= nil,
    tapMs = s.tapN > 0 and s.tapMs / s.tapN or 0, sinceTile = s.lastTileT and (now() - s.lastTileT) or nil }
end

-- (tests)
function M._reset()
  unwrap()
  M.clear()
  for k in pairs(M.stats) do if type(M.stats[k]) == 'number' then M.stats[k] = 0 end end
  M.stats.lastTileT, M.lastErr = nil, nil
  R.serverOn, R.weSentOn, R.lastSend, R.wantUntil, R.paused, R.resetDone, R.session =
    false, false, -math.huge, -math.huge, false, false, nil
end

return M
