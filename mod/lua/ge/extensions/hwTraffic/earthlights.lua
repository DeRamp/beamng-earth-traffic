-- hwTraffic earthlights: BeamNG.Earth's "Distant traffic lights" left off the highways we draw (0.11.0).
--
-- Earth's distant traffic (BeamNG.Earth 1.10, docs/DISTANT_TRAFFIC.md, beamngEarth/distanttraffic.lua and
-- trafficvisuals.lua) draws cosmetic head / tail light planes on every road from 350 m to 10 km at night, with an
-- artistic hour curve. On our highways that doubles our own LOD 2 night lights and ignores our jams (Aidan
-- 2026-12-05). Earth asks distanttraffic.slots(route) how many cars a route gets on every scan; a route with 0 slots
-- draws nothing. We wrap that one function: a route we cover gets 0, every other route keeps Earth's own count, so
-- Earth still fills the side streets.
--
-- Modes (config.t.earthLights, ESC > Traffic > Other roads): 'leave' (the default, Aidan 2026-12-05: Earth's lights
-- are left alone until the player picks another), 'ours' and 'all'. 'ours' hides a motorway / trunk / primary route
-- whose sampled points lie, for at least COVER_FRACTION of them, on one of our loaded carriageways (within its lanes +
-- MARGIN_M, heading within 30 degrees), however far away (Aidan: "just highways": every highway in our data, not only
-- where cars are drawn now). 'all' hides every Earth route. 'leave' restores Earth's own function.
--
-- Route points are in the route's tile frame (ENU at frame = { lat, lon }); we take them to the game through Earth's
-- own geodesy and the mod's world.toGame, one affine map per frame (cached, cleared on a rebase). Guarded: without
-- Earth's module, or with a different shape, nothing is wrapped and one line is logged. The wrapper reads this
-- module's live state on each call and is removed on unload.
local M = {}

M.COVER_FRACTION = 0.7
M.MARGIN_M = 4
M.ALONG_COS = math.cos(math.rad(30))
M.SAMPLE_M = 100          -- one test point per 100 m of route (2 km chunks: about 20)
M.MAX_SAMPLES = 24
M.CELL_M = 200            -- coarse grid of our carriageways
M.CLASSES = { motorway = true, trunk = true, primary = true }
M.MODES = { ours = true, all = true, leave = true }

M.state = 'idle'          -- 'idle' | 'on' | 'missing' | 'off'
M.wrapped = nil           -- the distanttraffic table we wrapped
M.orig = nil              -- its own slots function
M.stats = { checked = 0, covered = 0, hidden = 0, kept = 0, errors = 0 }
M.lastErr = nil

local cache = {}          -- route id -> { cov = bool, cx, cy } (game coordinates of the route's middle)
local frames = {}         -- 'lat,lon' -> affine map { ox, oy, ux, uy, vx, vy } or false
local grid = nil          -- cell key -> { cwId = s of a vertex in that cell }
local live = { mode = 'leave', cor = nil }

local sqrt, floor, abs = math.sqrt, math.floor, math.abs

local function cellKey(gx, gy) return gx * 1000003 + gy end

-- Forget every coverage answer (corridor loaded / moved / unloaded, rebase, mode change).
function M.dirty()
  cache, grid = {}, nil
end

function M.rebased()
  frames = {}
  M.dirty()
end

local function buildGrid(cor)
  local g, C = {}, M.CELL_M
  for _, id in ipairs(cor.order or {}) do
    local cw = cor.cways[id]
    local line = cw and cw.line
    if line then
      local function put(x, y, s)
        local k = cellKey(floor(x / C), floor(y / C))
        local t = g[k]
        if not t then t = {}; g[k] = t end
        if not t[id] then t[id] = s end
      end
      for i = 1, line.n do
        put(line.xs[i], line.ys[i], line.ss[i])
        if i < line.n then
          local L = line.ss[i + 1] - line.ss[i]
          local steps = floor(L / (C / 2))
          for j = 1, steps do
            local t = j / (steps + 1)
            put(line.xs[i] + (line.xs[i + 1] - line.xs[i]) * t, line.ys[i] + (line.ys[i + 1] - line.ys[i]) * t,
              line.ss[i] + L * t)
          end
        end
      end
    end
  end
  return g
end

-- Is game point (x, y), heading (hx, hy), on one of our carriageways?
function M.onOurs(cor, x, y, hx, hy)
  local geo = require('hwTraffic/geo')
  local lanefix = package.loaded['hwTraffic/lanefix']
  local config = require('hwTraffic/config')
  grid = grid or buildGrid(cor)
  local C = M.CELL_M
  local gx, gy = floor(x / C), floor(y / C)
  local tried = {}
  local w = config.v.laneWidth_m or 3.7
  for ix = gx - 1, gx + 1 do
    for iy = gy - 1, gy + 1 do
      local t = grid[cellKey(ix, iy)]
      if t then
        for id, hint in pairs(t) do
          if not tried[id] then
            tried[id] = true
            local cw = cor.cways[id]
            local s, lat = geo.project(cw.line, x, y, hint, 2 * C)
            if s and s > 1 and s < cw.line.length - 1 then
              if lanefix and lanefix.unmap then lat = lanefix.unmap(cw, s, lat) end
              local n = 2
              if cw.cells and cw.cells.lanes then
                n = cw.cells.lanes[math.max(1, math.min(cw.cells.n, floor(s / cw.cells.len) + 1))] or n
              end
              if abs(lat) < n * w / 2 + M.MARGIN_M then
                local _, _, _, dx, dy = geo.sample(cw.line, s, 0)
                if dx * hx + dy * hy > M.ALONG_COS then return true end
              end
            end
          end
        end
      end
    end
  end
  return false
end

-- The affine map of a tile frame's ENU metres into the game (nil when Earth or the mod's toGame is not there).
local function frameMap(frame)
  local key = tostring(frame[1]) .. ',' .. tostring(frame[2])
  local f = frames[key]
  if f ~= nil then return f or nil end
  f = false
  local geodesy = package.loaded['beamngEarth/geodesy']
  local world = require('hwTraffic/world')
  if type(geodesy) == 'table' and type(geodesy.newAnchor) == 'function' then
    local ok, a = pcall(geodesy.newAnchor, frame[1], frame[2])
    if ok and a and a.enuToGeodetic then
      local function at(e, n)
        local lat, lon = a:enuToGeodetic(e, n, 0)
        local x, y = world.toGame(lat, lon, 0)
        return x, y
      end
      local ox, oy = at(0, 0)
      local ex, ey = at(1000, 0)
      local nx, ny = at(0, 1000)
      if ox and ex and nx then
        f = { ox = ox, oy = oy, ux = (ex - ox) / 1000, uy = (ey - oy) / 1000, vx = (nx - ox) / 1000, vy = (ny - oy) / 1000 }
      end
    end
  end
  frames[key] = f
  return f or nil
end

local function toGame(f, p) return f.ox + f.ux * p[1] + f.vx * p[2], f.oy + f.uy * p[1] + f.vy * p[2] end

-- Coverage of one Earth route (cached per route id). nil = can't tell (no frame map yet): Earth keeps it.
-- cx, cy: the route's middle in the game (for the debug map).
function M.coverage(route, cor)
  local c = cache[route.id]
  if c then return c end
  local f = type(route.frame) == 'table' and frameMap(route.frame)
  if not f then return nil end
  local pts, len = route.points, route.length or 0
  if type(pts) ~= 'table' or #pts < 2 or len <= 0 then return nil end
  local n = math.max(2, math.min(M.MAX_SAMPLES, floor(len / M.SAMPLE_M) + 1))
  local hits, j = 0, 2
  local mx, my
  for k = 0, n - 1 do
    local s = len * (k + 0.5) / n
    while j < #pts and pts[j][4] < s do j = j + 1 end
    local a, b = pts[j - 1], pts[j]
    local L = b[4] - a[4]
    local t = L > 0 and (s - a[4]) / L or 0
    local ax, ay = toGame(f, a)
    local bx, by = toGame(f, b)
    local x, y = ax + (bx - ax) * t, ay + (by - ay) * t
    local hx, hy = bx - ax, by - ay
    local hl = sqrt(hx * hx + hy * hy)
    if hl > 0 and M.onOurs(cor, x, y, hx / hl, hy / hl) then hits = hits + 1 end
    if k == floor(n / 2) then mx, my = x, y end
  end
  M.stats.checked = M.stats.checked + 1
  c = { cov = hits >= M.COVER_FRACTION * n, cx = mx, cy = my }
  if c.cov then M.stats.covered = M.stats.covered + 1 end
  cache[route.id] = c
  return c
end

-- Should Earth draw no cars on this route?
function M.hide(route)
  if live.mode == 'all' then return true end
  if live.mode ~= 'ours' or not live.cor or type(route) ~= 'table' or type(route.id) ~= 'string' then return false end
  if route.roadClass and not M.CLASSES[route.roadClass] then return false end
  local c = M.coverage(route, live.cor)
  return c ~= nil and c.cov
end

local function wrap(dt)
  local orig = dt.slots
  dt.slots = function(path)
    local n = orig(path)
    if n and n > 0 and M.wrapped == dt then
      local ok, hide = pcall(M.hide, path)
      if not ok then
        M.stats.errors = M.stats.errors + 1
        M.lastErr = tostring(hide)
      elseif hide then
        M.stats.hidden = M.stats.hidden + 1
        return 0
      else
        M.stats.kept = M.stats.kept + 1
      end
    end
    return n
  end
  dt.__hwTrafficSlots = orig
  M.wrapped, M.orig = dt, orig
end

function M.unwrap()
  local dt = M.wrapped
  if dt and dt.__hwTrafficSlots then
    dt.slots = dt.__hwTrafficSlots
    dt.__hwTrafficSlots = nil
  end
  M.wrapped, M.orig = nil, nil
end

-- Called about once a second (main.lua). ctx = { mode, cor, off }.
function M.update(ctx)
  local mode = ctx.mode
  if not M.MODES[mode] then mode = 'leave' end
  if mode ~= live.mode or ctx.cor ~= live.cor then M.dirty() end
  live.mode, live.cor = mode, ctx.cor
  if mode == 'leave' or ctx.off then
    if M.wrapped then M.unwrap() end
    M.state = 'off'
    return
  end
  local dt = package.loaded['beamngEarth/distanttraffic']
  if M.wrapped and M.wrapped == dt then M.state = 'on'; return end
  if M.wrapped then M.unwrap() end                     -- Earth reloaded its module: wrap the new one
  if type(dt) ~= 'table' or type(dt.slots) ~= 'function' then
    if M.state ~= 'missing' then
      M.state = 'missing'
      local diag = package.loaded['hwTraffic/diag']
      if diag and dt ~= nil then diag.log('W', 'earth', 'BeamNG.Earth distant traffic has no slots(): its lights are left as they are') end
    end
    return
  end
  if dt.__hwTrafficSlots then                         -- a reloaded copy of this mod wrapped it: take it over
    dt.slots = dt.__hwTrafficSlots
    dt.__hwTrafficSlots = nil
  end
  wrap(dt)
  M.state = 'on'
  local diag = package.loaded['hwTraffic/diag']
  if diag then diag.log('I', 'earth', 'BeamNG.Earth distant lights: off on our highways (mode %s)', mode) end
end

function M.summary()
  return { state = M.state, mode = live.mode, checked = M.stats.checked, covered = M.stats.covered,
    hidden = M.stats.hidden, kept = M.stats.kept, errors = M.stats.errors, lastErr = M.lastErr }
end

return M
