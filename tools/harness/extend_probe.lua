-- Why carriageway B of the estimated road is not carried on along Earth's routes (PR 127, 2026-12-06: on AK-2 A grew
-- to 5.6 km and B stayed 2.2 km, so the next grow could not pair B). Reads only: traces the road here again
-- (corridorLoad.buildHere, as growMap does) and walks mapstream.extendFromRoutes' steps, reporting each.
local out = {}
local ok, err = pcall(function()
  local cfg = package.loaded['hwTraffic/config']
  local cl = package.loaded['hwTraffic/corridorLoad']
  local er = package.loaded['hwTraffic/earthroads']
  local ms = package.loaded['hwTraffic/mapstream']
  local geo = package.loaded['hwTraffic/geo']
  local routes = er and er.routes
  local ncor, why = cl.buildHere(cfg.v.usAhead_m, cfg.v.usBehind_m)
  if not ncor then out.err = 'no trace: ' .. tostring(why); return end
  local A = ncor.cways[ncor.order[1]]
  local B = A.opposite and ncor.cways[A.opposite]
  out.order, out.Aopp = ncor.order, A.opposite
  out.A = { len = math.floor(A.line.length) }
  out.B = B and { len = math.floor(B.line.length) } or nil
  local L = A.line
  local ex, ey = geo.sample(L, L.length, 0)
  local bx, by = geo.sample(L, math.max(0, L.length - 40), 0)
  local ch = routes and routes.chainFrom(ex, ey, ex - bx, ey - by, { maxM = ms.EXTEND_M + ms.JOIN_SKIP_M })
  out.ch = ch and { len = math.floor(ch.length), n = ch.n, first = ch.ids[1], last = ch.ids[ch.n], ends = ch.ends } or 'none'
  local o = ch and routes.opposite and routes.opposite(ch)
  out.o = o and { len = math.floor(o.length), n = o.n, first = o.ids[1], last = o.ids[o.n], ends = o.ends } or 'none'
  if o and B then
    local t = {}
    for k = 1, o.n do t[k] = { o.xs[k], o.ys[k], o.zs[k] } end
    local ol = geo.polyline(t)
    local bx0, by0 = geo.sample(B.line, 0, 0)
    local sB, lat = geo.project(ol, bx0, by0)
    out.Bstart = { sB = sB and math.floor(sB), lat = lat and math.floor(lat * 10) / 10,
      pass = (sB and lat and math.abs(lat) < 40 and sB > ms.JOIN_SKIP_M + 200) or false }
    -- o's ends against B's start and A's end
    out.oStartToAend = math.floor(math.sqrt((o.xs[1] - ex) ^ 2 + (o.ys[1] - ey) ^ 2))
    out.oEndToBstart = math.floor(math.sqrt((o.xs[o.n] - bx0) ^ 2 + (o.ys[o.n] - by0) ^ 2))
  end
  local gained = ms.extendFromRoutes(ncor, routes)
  out.gained = math.floor(gained or 0)
  out.after = { A = math.floor(ncor.cways[ncor.order[1]].line.length),
    B = B and math.floor(ncor.cways[A.opposite].line.length) or nil }
end)
if not ok then out.err = tostring(err) end
return out
