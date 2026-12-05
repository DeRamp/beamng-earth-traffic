-- Ramp lanes on the game's lanes (owner 2026-12-04: "cars on on- and off-ramps aren't snapped to Earth's lanes";
-- ramp probe runs diag-ramps-i405 / diag-ramps-ut-i80 2026-12-04). Our lane -1 was drawn one lane right of lane 0
-- all through our ramp zone. On I-80 (SLC) the game draws no such lane: its ramp is a separate one-way edge that
-- leaves a mainline node and runs out ~1 m per 15 m, so our ramp cars drove on the shoulder.
local geo = require('hwTraffic/geo')
local lanefix = require('hwTraffic/lanefix')
local micro = require('hwTraffic/micro')

local S = {}

-- our carriageway: north along x = 0, 3 lanes of 3.65 m (lane 0 at x 3.65, lane -1 at 7.3 by our own map)
local function ourCw(ramps)
  local pts = {}
  for y = 0, 2000, 50 do pts[#pts + 1] = { 0, y, 0 } end
  local cells = { n = 40, len = 50, lanes = {} }
  for i = 1, 40 do cells.lanes[i] = 3 end
  return { id = 'NB', line = geo.polyline(pts), cells = cells, ramps = ramps }
end

-- a graph of edges given as polylines { pts = {{x, y}, ...}, r, lanes, oneWay } (each polyline runs in -> out);
-- findClosestRoad: the edge nearest the point
local function segGraph(roads)
  local nodes, segs = {}, {}
  for k, rd in ipairs(roads) do
    for i, p in ipairs(rd.pts) do
      local id = rd.share and rd.share[i] or (k .. ':' .. i)
      nodes[id] = nodes[id] or { pos = { x = p[1], y = p[2], z = 0 }, radius = rd.r, links = {} }
    end
    for i = 1, #rd.pts - 1 do
      local a = rd.share and rd.share[i] or (k .. ':' .. i)
      local b = rd.share and rd.share[i + 1] or (k .. ':' .. (i + 1))
      local e = { inNode = a, outNode = b, lanes = rd.lanes, oneWay = rd.oneWay ~= false, inRadius = rd.r,
        outRadius = rd.r, inPos = nodes[a].pos, outPos = nodes[b].pos }
      nodes[a].links[b] = e
      nodes[b].links[a] = e
      segs[#segs + 1] = { a = a, b = b, pa = nodes[a].pos, pb = nodes[b].pos }
    end
  end
  local function closest(p)
    local best, bd
    for _, sg in ipairs(segs) do
      local ex, ey = sg.pb.x - sg.pa.x, sg.pb.y - sg.pa.y
      local t = math.max(0, math.min(1, ((p.x - sg.pa.x) * ex + (p.y - sg.pa.y) * ey) / (ex * ex + ey * ey)))
      local dx, dy = p.x - (sg.pa.x + ex * t), p.y - (sg.pa.y + ey * t)
      local d = math.sqrt(dx * dx + dy * dy)
      if not bd or d < bd then best, bd = sg, d end
    end
    if not best then return nil end
    return best.a, best.b, bd
  end
  return { getMap = function() return { nodes = nodes } end, findClosestRoad = closest }
end

local function mainline(x, r, lanes)
  local pts = {}
  for y = 0, 2000, 50 do pts[#pts + 1] = { x, y } end
  local share = {}
  for i = 1, #pts do share[i] = 'm:' .. ((i - 1) * 50) end
  return { pts = pts, r = r, lanes = lanes, share = share }
end

local function withStubs(m, fn)
  local savedVec, savedMap = rawget(_G, 'vec3'), rawget(_G, 'map')
  if not savedVec then rawset(_G, 'vec3', function(x, y, z) return { x = x, y = y, z = z } end) end
  rawset(_G, 'map', m)
  lanefix.reset()
  local ok, err = pcall(fn)
  rawset(_G, 'map', savedMap)
  if not savedVec then rawset(_G, 'vec3', nil) end
  lanefix.reset()
  if not ok then error(err, 0) end
end

local function settle(cw, s)
  for _ = 1, 300 do lanefix.update(cw, s, 50, nil, 0.1) end
end

-- x where micro draws a car of lane `lane` at s (our line runs along x = 0)
local function drawnX(cw, lane, s)
  local lat = micro.laneLat(cw, lane, s)
  local d = { s = s + 2.3, sPrev = s + 2.3, lat = lat, latPrev = lat, len = 4.6 }
  return (micro.pose({ cw = cw }, d, 1))
end

-- the game's off-ramp edge from mainline node y0 running out `slope` m per m, 1 lane, r 2.4
local function rampOut(y0, slope, y1)
  local pts = { { 0, y0 } }
  for y = y0 + 50, y1, 50 do pts[#pts + 1] = { (y - y0) * slope, y } end
  return { pts = pts, r = 2.4, lanes = '+', share = { 'm:' .. y0 } }
end
-- the game's on-ramp edge running in `slope` m per m to mainline node y1
local function rampIn(y0, slope, y1)
  local pts = {}
  for y = y0, y1 - 50, 50 do pts[#pts + 1] = { (y1 - y) * slope, y } end
  pts[#pts + 1] = { 0, y1 }
  local share = {}
  share[#pts] = 'm:' .. y1
  return { pts = pts, r = 2.4, lanes = '+', share = share }
end

-- I-80: no extra lane in the game; the exit's edge leaves the mainline node at y 1000, 1 m out per 15 m
function S.off_ramp_lane_on_the_games_ramp_edge()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++'), rampOut(1000, 1 / 15, 1400) }), function()
    settle(cw, 1100)
    local z0, z1 = lanefix.rampZone(cw, 1)
    T.ok(z0 ~= nil, 'our zone grows onto the game ramp')
    T.near(z0, 750, 0.01, 'it keeps our start (exiting cars leave lane 0 where they did)')
    -- the game's ramp is 12 m right of lane 0 (x 3.65) at y ~1235
    T.near(z1, 1230, 10, 'and ends where the game ramp is 12 m out')
    T.ok(micro.rampZone(cw, 1150) ~= nil, 'the ramp lane where the game ramp is')
    T.near(drawnX(cw, -1, 900), 7.3, 0.05, 'before the game ramp: one lane right of lane 0 as before')
    T.near(drawnX(cw, -1, 1150), 10.0, 0.3, 'an exiting car is drawn on the game ramp edge')
    T.near(drawnX(cw, -1, 1200), 13.33, 0.3, '... all along it')
    T.near(drawnX(cw, 0, 1150), 3.65, 0.05, 'lane 0 unchanged')
    T.near(drawnX(cw, 1, 1150), 0, 0.05, 'lane 1 unchanged')
    -- the inverse: a car on the game ramp is in our lane -1; past it, the gore is not squeezed into lane -1
    T.near(lanefix.unmap(cw, 1150, 10.0), micro.laneLat(cw, -1, 1150), 0.05, 'unmap puts the game ramp in lane -1')
    T.near(lanefix.unmap(cw, 1150, 5.0), 5.0, 0.05, "lane 0's outer half as ever")
    -- contrarian on the ramp code 2 #5: the gore between lane 0 and the game's ramp is lane -1's, never lane 0's
    T.ok(lanefix.unmap(cw, 1150, 7.0) > 3.65 + 3.65 / 2, 'a car on the gore is not in lane 0')
    for _, sx in ipairs({ 1150, 1200 }) do
      for lat = 3.65, 7.3 + 2, 0.25 do
        T.near(lanefix.unmap(cw, sx, lanefix.map(cw, sx, lat)), lat, 0.01, 'unmap inverts map at ' .. lat)
      end
    end
    T.near(lanefix.unmap(cw, 1150, 14.0), 7.3 + 4.0, 0.1, 'beyond the ramp lane: metre for metre')
    local ex, gone = micro.exitS(cw, 1)
    T.near(ex, 1000, 0.01, 'exiting cars get off lane 0 by the diverge as before')
    T.near(gone, z1, 0.01, 'and ride the game ramp off before they go')
  end)
end

-- I-80 on-ramp: the game's ramp edge comes in 1 m per 15 m to the mainline node at y 1000 (our merge node)
function S.on_ramp_lane_on_the_games_ramp_edge()
  local cw = ourCw({ { kind = 'on', s = 1000, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++'), rampIn(600, 1 / 15, 1000) }), function()
    settle(cw, 900)
    local z0, z1 = lanefix.rampZone(cw, 1)
    T.ok(z0 ~= nil, 'our zone grows onto the game ramp')
    T.near(z0, 770, 10, 'on-ramp cars come in on the game ramp, 12 m out')
    T.near(z1, 1250, 0.01, 'our acceleration lane is kept')
    local _, _, mz0 = micro.rampZone(cw, 850)
    T.near(mz0, z0, 0.01, 'micro uses the grown zone')
    T.near(drawnX(cw, -1, 850), (1000 - 850) / 15, 0.3, 'drawn on the game ramp edge')
    T.near(drawnX(cw, -1, 1100), 7.3, 0.05, 'after the merge node: one lane right of lane 0 as before')
  end)
end

-- I-405: the game's mainline edge has the extra lane (4 lanes for our 3): drawn there as before, our own zone
function S.extra_mainline_lane_stays_and_keeps_our_zone()
  local cw = ourCw({ { kind = 'on', s = 1000, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(1.825, 7.3, '++++') }), function()
    settle(cw, 1100)
    T.ok(lanefix.rampZone(cw, 1) == nil, 'not grown (an extra game lane all along is no ramp)')
    local _, _, z0, z1 = micro.rampZone(cw, 1100)
    T.near(z0, 1000, 0.01, 'our zone start')
    T.near(z1, 1250, 0.01, 'our zone end')
    T.near(drawnX(cw, -1, 1100), 7.3, 0.05, 'lane -1 on the game mainline strip')
    T.ok(micro.rampZone(cw, 900) == nil, 'no ramp cars before the merge')
  end)
end

-- no lane for lane -1 anywhere (no game ramp within 12 m) or no graph: our zone and drawing as before
function S.no_game_ramp_keeps_ours()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++') }), function()
    settle(cw, 1000)
    T.ok(lanefix.rampZone(cw, 1) == nil, 'no game zone')
    local _, _, z0, z1 = micro.rampZone(cw, 900)
    T.near(z0, 750, 0.01, 'our zone start')
    T.near(z1, 1040, 0.01, 'our zone end')
    T.near(drawnX(cw, -1, 900), 7.3, 0.05, 'drawn a lane right of lane 0 as before')
  end)
  local cw2 = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  T.ok(lanefix.rampZone(cw2, 1) == nil, 'nothing measured: ours')
end

-- the opposite carriageway's ramp is not ours
function S.wrong_way_edges_are_not_ramp_lanes()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  local back = rampOut(1000, 1 / 15, 1400)
  local rev = {}
  for i = #back.pts, 1, -1 do rev[#rev + 1] = back.pts[i] end
  withStubs(segGraph({ mainline(0, 5.475, '+++'), { pts = rev, r = 2.4, lanes = '+' } }), function()
    settle(cw, 1100)
    T.ok(lanefix.rampZone(cw, 1) == nil, 'an edge running against us is no ramp lane')
  end)
end

-- contrarian on the ramp code #2: a one-way road beside ours (a C-D or frontage road, 8 m right all along) is no ramp
function S.parallel_road_is_not_a_ramp()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  local pts = {}
  for y = 0, 2000, 50 do pts[#pts + 1] = { 11.65, y } end
  withStubs(segGraph({ mainline(0, 5.475, '+++'), { pts = pts, r = 2.4, lanes = '+' } }), function()
    settle(cw, 1100)
    T.ok(lanefix.rampZone(cw, 1) == nil, 'a road keeping its distance is not the exit')
  end)
end

-- contrarian on the ramp code #2: a diamond: the exit at 1000, the next entrance's ramp coming in to 1400. The exit's
-- zone stops short of the entrance; the entrance's zone does not take the exit's ramp
function S.diamond_ramps_stay_apart()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 }, { kind = 'on', s = 1400, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++'), rampOut(1000, 1 / 15, 1150), rampIn(1250, 1 / 15, 1400) }), function()
    settle(cw, 1200)
    local _, z1 = lanefix.rampZone(cw, 1)
    local z0b = lanefix.rampZone(cw, 2)
    T.ok(z1 and z1 < 1400 - 40, 'the exit zone stops short of the entrance')
    T.ok(z0b and z0b > 1040, 'the entrance zone does not reach back over the exit')
    local r1 = micro.rampZone(cw, 1300)
    T.ok(r1 == cw.ramps[2], 'at 1300 the entrance ramp')
  end)
end

-- contrarian on the ramp code #1: a zone never shrinks (no cars in lane -1 forced out), and only a fully known range
-- makes one
function S.zone_only_grows_and_waits_for_the_whole_range()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++'), rampOut(1000, 1 / 15, 1400) }), function()
    lanefix.update(cw, 1100, 50, nil, 0.1)
    T.ok(lanefix.rampZone(cw, 1) == nil, 'half a range measured: no zone yet')
    settle(cw, 1100)
    local _, z1 = lanefix.rampZone(cw, 1)
    T.ok(z1 ~= nil, 'a zone once all is known')
    -- the graph streams out: the ramp is gone
    rawset(_G, 'map', segGraph({ mainline(0, 5.475, '+++') }))
    for _ = 1, 3 do
      local fake = lanefix.state[cw.id]
      for _, R in pairs(fake.r) do for _, p in pairs(R.pts) do p.t = -1e9 end end
      settle(cw, 1100)
    end
    local _, z1b = lanefix.rampZone(cw, 1)
    T.near(z1b, z1, 0.01, 'the zone did not shrink')
  end)
end

-- contrarian on the ramp code #5: the drawn ramp lane has no sideways step over the whole zone, its ends included,
-- and the pose's heading follows the ramp
function S.ramp_lane_draw_is_continuous_and_heads_along_the_ramp()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++'), rampOut(1000, 1 / 15, 1400) }), function()
    settle(cw, 1100)
    local _, z1 = lanefix.rampZone(cw, 1)
    local prev
    for s = 700, z1, 1 do
      local x = drawnX(cw, -1, s)
      if prev then T.ok(math.abs(x - prev) < 0.2, 'no sideways step at s ' .. s) end
      prev = x
    end
    local lat = micro.laneLat(cw, -1, 1150)
    local d = { s = 1152.3, sPrev = 1152.3, lat = lat, latPrev = lat, len = 4.6 }
    local _, _, _, dx, dy = micro.pose({ cw = cw }, d, 1)
    T.near(dx / dy, 1 / 15, 0.01, 'heading along the game ramp (1 m right per 15 m)')
  end)
end

-- contrarian on the ramp code 2 #3: a reload (the corridor's line rebuilt, here starting 100 m further back) keeps the
-- grown zone, moved with the line
function S.reload_keeps_the_grown_zone()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++'), rampOut(1000, 1 / 15, 1400) }), function()
    settle(cw, 1100)
    local _, z1 = lanefix.rampZone(cw, 1)
    local pts = {}
    for y = -100, 2000, 50 do pts[#pts + 1] = { 0, y, 0 } end
    cw.line = geo.polyline(pts)
    cw.ramps[1].s = 1100
    lanefix.update(cw, 1200, 0, nil, 0.1)
    local z0b, z1b = lanefix.rampZone(cw, 1)
    T.near(z0b, 850, 0.01, 'zone start moved with the line')
    T.near(z1b, z1 + 100, 0.01, 'grown end moved with the line')
    T.near(drawnX(cw, -1, 1250), 10.0, 0.3, 'still drawn on the game ramp at once')
  end)
end

-- contrarian on the ramp code 2 #6: an exit grown towards the next exit stops short of that exit's own zone
function S.grown_zone_stops_short_of_the_next_ramps_zone()
  local cw = ourCw({ { kind = 'off', s = 1000, length = 250, lanes = 1 }, { kind = 'off', s = 1500, length = 250, lanes = 1 } })
  withStubs(segGraph({ mainline(0, 5.475, '+++'), rampOut(1000, 1 / 15, 1400) }), function()
    settle(cw, 1100)
    local _, z1 = lanefix.rampZone(cw, 1)
    T.ok(z1 == nil or z1 <= 1250 - 40, 'no overlap with the next exit zone (from 1250)')
  end)
end

return S
