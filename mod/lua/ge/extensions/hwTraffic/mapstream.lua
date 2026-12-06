-- hwTraffic mapstream: an estimated corridor (main.mapFallback, a road traced on BeamNG.Earth's road graph) grows on
-- ahead with the traffic carried over, the way stream.lua moves a data corridor (reach-ahead plan, Stage 1b; Aidan
-- 2026-12-06: "roads using in game generated data often don't extend far from the player").
--
-- Up to now followMap unloaded the traced corridor near its end and started a new model on a new trace: every car round
-- the player was dropped and eased in again every 7-15 s at 100 km/h. Now, while the player drives the last
-- MAP_GROW_M of the corridor, the road is traced again from where they are (on Earth's whole graph, earthroads.lua),
-- lined up with the running corridor, and the new road ahead is warmed on its own (as stream.prepare does) over a few
-- frames; then stream.apply moves the running model onto the new lines: macro cells, queues, micro cars and real cars
-- keep their state, shifted to the new s.
--
-- A traced road has no chain of its own: its "chain" coordinate is metres along the first trace, carried on by each
-- new trace through where the two lines meet. Every map line is a whole number of cell_m long and every new line starts
-- on a cell boundary of the old one, so a move is a whole number of cells (moveOne needs that).
local config = require('hwTraffic/config')
local corridor = require('hwTraffic/corridor')
local geo = require('hwTraffic/geo')
local model = require('hwTraffic/model')
local stream = require('hwTraffic/stream')

local M = {}

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

M.MATCH_M = 3         -- the old and the new line of a carriageway must lie within this of each other
M.MIN_M = 400         -- the new line must overlap the old by this much (stream.apply's own check)
M.stats = { grown = 0, failed = 0, lastWhy = nil, lastMs = 0, lastWarmMs = 0 }

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end

-- [a, b] (m along its line) of a corridor spec (game-coordinate points, per-segment lanes and speeds, ramps at s_m):
-- a new spec, its ramps shifted to start at 0
function M.cutSpec(spec, a, b)
  local line = geo.polyline(spec.points)
  if not line then return nil end
  a, b = clamp(a, 0, line.length), clamp(b, 0, line.length)
  if b - a < 1 then return nil end
  local pts, ss = {}, {}
  local function add(s)
    local x, y, z = geo.sample(line, s, 0)
    pts[#pts + 1], ss[#ss + 1] = { x, y, z }, s
  end
  add(a)
  for i = 1, line.n do
    if line.ss[i] > a + 0.5 and line.ss[i] < b - 0.5 then pts[#pts + 1], ss[#ss + 1] = { line.xs[i], line.ys[i], line.zs[i] }, line.ss[i] end
  end
  add(b)
  local lanes, speeds = {}, {}
  local L, V = spec.lanes, spec.speed_kmh
  for k = 1, #pts - 1 do
    local i = geo.seg(line, (ss[k] + ss[k + 1]) / 2)
    if type(L) == 'table' then lanes[k] = L[i] or L[#L] end
    if type(V) == 'table' then speeds[k] = V[i] or V[#V] end
  end
  local ramps = {}
  for _, r in ipairs(spec.ramps or {}) do
    if r.s_m and r.s_m > a + 50 and r.s_m < b - 50 then
      local c = {}
      for k, v in pairs(r) do c[k] = v end
      c.s_m = r.s_m - a
      ramps[#ramps + 1] = c
    end
  end
  local out = {}
  for k, v in pairs(spec) do out[k] = v end
  out.points, out.ramps = pts, ramps
  out.lanes = type(L) == 'table' and lanes or L
  out.speed_kmh = type(V) == 'table' and speeds or V
  out.chain = nil
  return out
end

-- A carriageway rebuilt over [a, b] of its line, or nil
local function cutCw(cw, a, b)
  local spec = M.cutSpec(cw.spec, a, b)
  if not spec then return nil end
  local ncw = corridor.buildCarriageway(spec)
  if ncw then ncw.opposite = cw.opposite end
  return ncw
end

-- Every carriageway of a freshly traced corridor cut to a whole number of cells (its end trimmed), with its chain
-- coordinate starting at 0. In place; false when a line is shorter than two cells.
function M.snap(cor)
  local g = config.v.cell_m
  for _, id in ipairs(cor.order) do
    local cw = cor.cways[id]
    local L = floor(cw.line.length / g) * g
    if L < 2 * g then return false end
    if L < cw.line.length - 0.01 then
      local ncw = cutCw(cw, 0, L)
      if not ncw then return false end
      cor.cways[id] = ncw
      cw = ncw
    end
    cw.spec.chain = { id = 'map:' .. id, s0 = 0, s1 = cw.line.length }
  end
  return true
end

-- The offset (old s = new s + off) where the new line of a carriageway runs on the old one, from the point (px, py)
-- both pass near, checked at a second point; nil, why when they are not the same road.
local function offsetOf(old, new, px, py)
  local sO, latO = geo.project(old, px, py)
  local sN, latN = geo.project(new, px, py)
  if not (sO and sN) then return nil, 'no projection' end
  if abs(latO - latN) > M.MATCH_M then return nil, string.format('lines %.1f m apart', abs(latO - latN)) end
  local off = sO - sN
  -- a second point 300 m along (either way, whichever both lines have)
  for _, d in ipairs({ 300, -300, 150, -150 }) do
    local s2 = sN + d
    if s2 > 0 and s2 < new.length and s2 + off > 0 and s2 + off < old.length then
      local x, y = geo.sample(new, s2, 0)
      local s3, lat3 = geo.project(old, x, y, s2 + off, 400)
      if not s3 or abs(lat3) > M.MATCH_M or abs(s3 - (s2 + off)) > 5 then
        return nil, 'lines part ' .. d .. ' m along'
      end
      return off
    end
  end
  return nil, 'no second point'
end

-- the temp model of new carriageway ncw over [a, b] of its line (stream.lua's tempModel without the data)
local function tempModel(ncw, a, b, cw, W, k)
  local spec = M.cutSpec(ncw.spec, a, b)
  local tcw = spec and corridor.buildCarriageway(spec)
  if not tcw then return nil end
  local tcor = corridor.new('grow', 'map')
  corridor.add(tcor, tcw)
  tcw.capFit = cw.capFit or 1
  if tcw.capFit > 1 then for i = 1, tcw.cells.n do tcw.cells.cap[i] = tcw.cells.cap[i] * tcw.capFit end end
  local tW = model.new(tcor, { hour = model.hour(W), dayType = W.dayType, seed = (W.seed or 7) * 31 + k + M.stats.grown })
  tW.dayFactor = W.dayFactor
  local ch = ncw.spec.chain
  return { W = tW, st = tW.mac[tcw.id], cw = tcw, a = ch.s0 + a, b = ch.s0 + b, id = cw.id }
end

-- Plan growing the running corridor cor (model W) onto the new trace ncor (corridorLoad.buildHere from the player's
-- place px, py): line up every carriageway, cut the new lines to whole cells, start warming the new road.
-- Returns a job (stream.step it, then M.apply), or nil, why (the caller rebuilds as before).
function M.prepare(cor, W, ncor, px, py)
  local g = config.v.cell_m
  local pad = config.v.usPrewarmPad_m
  local job = { temps = {}, t0 = W.t, ms = 0, cways = {} }
  for _, id in ipairs(cor.order) do
    local cw, nw = cor.cways[id], ncor.cways[id]
    if not nw then return nil, 'carriageway ' .. id .. ' not traced again' end
    local o = cw.spec and cw.spec.chain
    if not o or abs(cw.cells.len - g) > 0.01 then return nil, 'the running corridor is not on the cell grid' end
    local off, why = offsetOf(cw.line, nw.line, px, py)
    if not off then return nil, id .. ': ' .. why end
    -- start the new line on a cell boundary of the old one: trim t m off its start
    local t = ceil(off / g - 1e-6) * g - off
    local L = floor((nw.line.length - t) / g) * g
    if L < 2 * g then return nil, id .. ': new line too short' end
    local ncw = cutCw(nw, t, t + L)
    if not ncw then return nil, id .. ': could not cut the new line' end
    local s0 = o.s0 + off + t
    ncw.spec.chain = { id = o.id, s0 = s0, s1 = s0 + L }
    local n = ncw.spec.chain
    if min(o.s1, n.s1) - max(o.s0, n.s0) < M.MIN_M then return nil, id .. ': too little overlap' end
    job.cways[id] = ncw
    -- the new road downstream (past the old end) and upstream (before the old start), each warmed with pad of the
    -- known road next to it, as stream.prepare does
    if n.s1 > o.s1 + 1 then
      local tm = tempModel(ncw, max(0, o.s1 - pad - n.s0), L, cw, W, #job.temps)
      if tm then
        tm.side, tm.splice = 'down', o.s1
        local h = model.hour(W)
        local i = clamp(floor((tm.a - o.s0) / (o.s1 - o.s0) * cw.cells.n) + 1, 1, cw.cells.n)
        local fT = stream.meanFlowInto(tm.W, tm.cw, 1, h)
        if fT > 1e-6 then tm.W.dayFactor = W.dayFactor * clamp(stream.meanFlowInto(W, cw, i, h) / fT, 0.5, 2) end
        job.temps[#job.temps + 1] = tm
      end
    end
    if n.s0 < o.s0 - 1 then
      local tm = tempModel(ncw, 0, min(L, o.s0 + pad - n.s0), cw, W, #job.temps)
      if tm then tm.side, tm.splice = 'up', o.s0; job.temps[#job.temps + 1] = tm end
    end
  end
  local first = job.cways[cor.order[1]].spec.chain
  job.s0, job.s1, job.oldS0 = first.s0, first.s1, cor.cways[cor.order[1]].spec.chain.s0
  job.co = coroutine.create(function()
    for _, t in ipairs(job.temps) do model.warmStart(t.W, nil, true) end
  end)
  return job
end

M.step = stream.step

-- Move the running corridor onto the job's new lines (stream.apply with no data pack). env as for stream.apply.
function M.apply(cor, W, job, env)
  local ncor = corridor.new(cor.name or 'here', 'map')
  for _, id in ipairs(cor.order) do corridor.add(ncor, job.cways[id]) end
  local ok, info = stream.apply(cor, W, job, ncor, nil, env)
  if ok then
    M.stats.grown, M.stats.lastMs, M.stats.lastWarmMs = M.stats.grown + 1, info.ms, info.warmMs
  else
    M.stats.failed, M.stats.lastWhy = M.stats.failed + 1, info
  end
  return ok, info
end

return M
