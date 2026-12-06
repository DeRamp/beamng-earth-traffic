-- Stage 2 check (PR 127, 2026-12-06): Earth's distant routes on (config.t.earthRoutes), sampled every 10 s while the
-- game's AI drives. Reads only; every read is pcall-safe. Returned: routesSummary, the corridor ahead of the player,
-- mapstream.stats, fallback rebuilds (S.mapT changes since the first sample), Earth's trafficvisuals status, speed.
local out = {}
local ok, err = pcall(function()
  local main = rawget(_G, 'hwTraffic_main')
  local S = main and main.S
  local world = package.loaded['hwTraffic/world']
  local er = package.loaded['hwTraffic/earthroads']
  local ms = package.loaded['hwTraffic/mapstream']
  local cfg = package.loaded['hwTraffic/config']
  local tv = package.loaded['beamngEarth/trafficvisuals']
  out.t = world and world.now()
  out.earthRoutes = cfg and cfg.t.earthRoutes
  if er and er.routesSummary then
    local okR, r = pcall(er.routesSummary); out.routes = okR and r or { err = tostring(r) }
  end
  if ms and ms.stats then
    local s = ms.stats
    out.mapstream = { grown = s.grown, failed = s.failed, lastWhy = s.lastWhy and tostring(s.lastWhy) or nil,
      extended = s.extended, lastExtendM = s.lastExtendM }
  end
  if S then
    local cw = S.cor and S.playerCw and S.cor.cways[S.playerCw]
    out.cor = S.cor and { name = S.cor.name, auto = S.cor.auto, on = S.onCorridor, cw = S.playerCw,
      len = cw and math.floor(cw.line.length) or nil, s = S.player and S.player.s and math.floor(S.player.s) or nil,
      ahead = (cw and S.player and S.player.s) and math.floor(cw.line.length - S.player.s) or nil } or nil
    -- every carriageway: length and the player's projection on it (s, lat; lat past an end is off the end
    -- segment's line), to see which line a 'B: lines N m apart' comes from
    local geo = package.loaded['hwTraffic/geo']
    if S.cor and geo and S.lastPos then
      out.cways = {}
      for _, id in ipairs(S.cor.order or {}) do
        local c = S.cor.cways[id]
        if c and c.line then
          local okP, sP, latP = pcall(geo.project, c.line, S.lastPos.x, S.lastPos.y)
          out.cways[id] = { len = math.floor(c.line.length), s = okP and sP and math.floor(sP) or nil,
            lat = okP and latP and math.floor(latP * 10) / 10 or nil }
        end
      end
    end
    local mem = rawget(_G, '__hwtRoutesRun')
    if not mem then mem = { rebuilds = 0, lastMapT = S.mapT, corName = S.cor and S.cor.name }; rawset(_G, '__hwtRoutesRun', mem) end
    if S.mapT ~= mem.lastMapT then mem.rebuilds = mem.rebuilds + 1; mem.lastMapT = S.mapT end
    out.fallbackRebuilds = mem.rebuilds
    out.mapAgo = S.mapT and world and math.floor(world.now() - S.mapT) or nil
    out.status = S.status
  end
  local v = be:getPlayerVehicle(0)
  if v then local vel = v:getVelocity(); out.kmh = math.floor(math.sqrt(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z) * 36) / 10 end
  if tv and tv.status then
    local okS, st = pcall(tv.status)
    if okS and type(st) == 'table' then
      out.tv = { requested = st.requested, points = st.points, pendingPoints = st.pendingPoints,
        deferredTiles = st.deferredTiles, tiles = st.tiles, routes = st.routes, enabled = st.enabled }
    end
  end
end)
if not ok then out.err = tostring(err) end
return out
