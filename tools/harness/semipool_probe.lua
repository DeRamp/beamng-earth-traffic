-- Light semi in the pool (coordinator 2026-12-07, PR 135): with config.t.semis on, the pool's truck kind is us_semi
-- config hwt_articulated (n 2). One chunk for the harness `lua {code}` command; MODE set by the suite:
--   pool     changes nothing: does the game know the config, the pool's truck items (model, vid, error) and the pool
--            entries of that config. Fails (error) unless the config exists and as many light semis as fleet.counts
--            plans for the pool size (2 at 24, 3 at Medium) spawned without an error and are in the pool.
--   install  wraps fade.update (the end of the mod's frame; wrap AFTER contact_probe's install so both run). Every frame,
--            every model car with c.truck on the player's carriageway whose c.gap / c.reachT tiers.update refreshed
--            this frame (c.reachAt == the newest reachAt there; pinned model cars keep stale values and are skipped):
--              bumper gap    c.gap + config.v.contactGap_m (c.gap already has the 12 m contact gap taken off)
--              minGapModel   the smallest bumper gap (m) while it was still a model (not tier 'real')
--              swap          the first frame it became 'real': bumper gap, reachT, the pool entry's config
--              late          a model truck in the player's path (lateral overlap + 0.5 m) under LATE_GAP_M bumper gap.
--                            reach0 (reachT <= 0 while a model, in the path) is recorded, not judged: the guard and
--                            semiLead_s set 0 for trucks alongside too
--            mismatch: a model semi bound to a non-semi pool entry, or a hwt_articulated entry bound to a non-truck car.
--            Frame time: wall dt of every frame (not while G.pause: the suite pauses round its audit + screenshot);
--            frames over 50 / 100 ms overall and in the 2 s from a semi swap (the 3 frames before the swap is seen
--            are folded in: the bind's own hitch comes a frame or two before tier 'real'); bind ms of semi swaps.
--            tiers' own miss count (a car within contact distance and still not real) at install, for the summary.
--   summary  the counts, per-truck records (first 40) and the verdict fields; changes nothing
-- Thresholds: late under 10 m bumper gap in the path; frame time is judged as framePass = no post-swap frame over
-- 100 ms (reported, not gated: Earth tile streaming makes spikes of its own). Nothing in here changes what the mod
-- does (fleet.resize is the suite's own step).
local MODE = '%s'
local LATE_GAP_M = 10
local P = function(n) return package.loaded['hwTraffic/' .. n] end
local fade, real, fleet, config, world = P('fade'), P('real'), P('fleet'), P('config'), P('world')
local main = rawget(_G, 'hwTraffic_main')
if not (fade and real and fleet and config and main and main.S) then return { err = 'mod not loaded' } end
local S = main.S
local CFG = 'hwt_articulated'
-- the pool semi is the dry van one when semiassets made its meshes (fleet.semiConfig), else the plain one
local CFGS = { hwt_articulated = true, hwt_articulated_dv = true }
local function freeSemis()
  local n = 0
  for _, e in ipairs(real.pool or {}) do
    if CFGS[e.config] and (e.state == 'parked' or e.state == 'standby') then n = n + 1 end
  end
  return n
end
local clock = os.clockhp or os.clock

local function poolInfo()
  local items, itemErr = {}, 0
  for _, it in ipairs(fleet.items or {}) do
    if it.variant == 'truck' then
      items[#items + 1] = { model = it.model, config = it.config, vid = it.vid, err = it.err }
      if it.err or not it.vid or not CFGS[it.config] then itemErr = itemErr + 1 end
    end
  end
  local entries, states = 0, {}
  for _, e in ipairs(real.pool or {}) do
    if CFGS[e.config] then
      entries = entries + 1
      states[#states + 1] = { vid = e.vid, config = e.config, state = e.state, len = e.len and math.floor(e.len * 10) / 10 }
    end
  end
  local cars = package.loaded['hwTraffic/cars']
  -- how many the pool should hold: fleet.counts scales each kind's n with poolSize (run 20261207_135514: 3 at Medium)
  local want = 0
  local okC, n = pcall(fleet.counts, config.v.poolSize)
  if okC and type(n) == 'table' then
    for i, k in ipairs(config.POOL or {}) do if k.semi then want = want + (n[i] or 0) end end
  end
  return { want = want, hasConfig = fleet.hasConfig and fleet.hasConfig('us_semi', CFG) or false, semis = config.t.semis,
    fleetState = fleet.state, items = items, itemErr = itemErr, entries = entries, states = states,
    queue = #(fleet.queue or {}), assets = fleet.semiAssets and { ok = fleet.semiAssets.ok,
      copied = fleet.semiAssets.copied, err = fleet.semiAssets.err, reason = fleet.semiAssets.reason },
    truckLen = cars and cars.truckLen, stats = fleet.stats }
end

if MODE == 'pool' then
  local o = poolInfo()
  if not o.hasConfig then
    error('semi pool: us_semi has no config ' .. CFG .. ' (mod/vehicles/us_semi missing from this install?)')
  end
  if o.entries ~= o.want or o.want < 1 then
    error('semi pool: ' .. o.entries .. ' light semis in the pool, want ' .. o.want .. ' (fleet ' .. tostring(o.fleetState) .. ')')
  end
  if #o.items ~= o.want or o.itemErr > 0 then
    error('semi pool: truck items ' .. #o.items .. ', bad ' .. o.itemErr .. ': ' .. tostring(o.items[1] and o.items[1].err))
  end
  return o
end

if MODE == 'install' then
  local G = { frames = 0, dtMax = 0, over50 = 0, over100 = 0, postSwap = { frames = 0, over50 = 0, over100 = 0, dtMax = 0 },
    trucks = {}, nTrucks = 0, swaps = 0, mismatch = 0, mismatchCars = {}, late = 0, nLateCars = 0, reach0 = 0,
    stale = 0, errN = 0, bindMs = {}, t0 = clock(), pause = false,
    misses0 = S.T and S.T.stats and S.T.stats.misses or 0 }
  -- the truck share the suite set on the player's carriageway before install (summary checks it still holds)
  do
    local ms0 = S.W and S.playerCw and S.W.mic[S.playerCw]
    G.wantShare = ms0 and ms0.truckShare
    local st = package.loaded['hwTraffic/stream']
    G.reloads0 = st and st.stats and st.stats.reloads
  end
  -- the newest swap record already there: only records after it are read (real.swaps is a ring of 50)
  local sw0 = real.swaps or {}
  G.lastSwap = sw0[#sw0]
  rawset(_G, '__hwtSemiPool', G)
  local last = clock()
  local postUntil = -1
  local recent = {}           -- the last 3 frame dts
  local function addPost(dt)
    local ps = G.postSwap
    ps.frames = ps.frames + 1
    if dt > ps.dtMax then ps.dtMax = dt end
    if dt > 0.05 then ps.over50 = ps.over50 + 1 end
    if dt > 0.1 then ps.over100 = ps.over100 + 1 end
  end
  local function sample()
    local t = clock()
    local dt = t - last
    last = t
    if G.pause then recent = {}; return end
    G.frames = G.frames + 1
    if G.frames > 1 then
      if dt > G.dtMax then G.dtMax = dt end
      if dt > 0.05 then G.over50 = G.over50 + 1 end
      if dt > 0.1 then G.over100 = G.over100 + 1 end
      if t < postUntil then addPost(dt) end
      recent[#recent + 1] = dt
      if #recent > 3 then table.remove(recent, 1) end
    end
    -- new swap records of semi vids: walk back from the tail to the last one seen
    local sw = real.swaps or {}
    local k = #sw
    while k > 0 and sw[k] ~= G.lastSwap do k = k - 1 end
    for i = k + 1, #sw do
      local r = sw[i]
      local e = r.vid and real.byVid[r.vid]
      if r.dir == 'in' and e and CFGS[e.config] and #G.bindMs < 60 then G.bindMs[#G.bindMs + 1] = r.ms or -1 end
    end
    G.lastSwap = sw[#sw]
    if not (S.W and S.onCorridor and S.playerCw) then return end
    local ms = S.W.mic[S.playerCw]
    local pm = S.T and S.T.pm
    if not (ms and pm) then return end
    -- this frame's tiers time: the newest c.reachAt on the carriageway (tiers.update stamps the cars it refreshed with
    -- main's frame clock, not world.now() at fade time: run 20261207_142500 skipped every truck as stale)
    local now
    for _, c in ipairs(ms.cars) do if c.reachAt and (not now or c.reachAt > now) then now = c.reachAt end end
    local cgap = config.v.contactGap_m or 0
    for _, c in ipairs(ms.cars) do
      if c.removed then goto continue end
      if not c.truck then
        -- a semi pool entry bound to a car that is no truck
        if c.tier == 'real' and c.vid and not G.mismatchCars[c.id] then
          local e = real.byVid[c.vid]
          if e and CFGS[e.config] then
            G.mismatchCars[c.id] = true
            G.mismatch = G.mismatch + 1
          end
        end
        goto continue
      end
      if not c.gap or (now and c.reachAt ~= now) then G.stale = G.stale + 1; goto continue end
      do
        local r = G.trucks[c.id]
        -- only trucks within 300 m bumper gap are recorded (contrarian 21bd948: at truck share 0.2 the whole
        -- carriageway window held ~200 trucks); a full table is counted and makes the run invalid
        if not r and c.gap + cgap > 300 then goto continue end
        if not r then
          if G.nTrucks >= 200 then G.capHits = (G.capHits or 0) + 1; goto continue end
          r = { id = c.id, first = t - G.t0, minGapModel = math.huge, minGapReal = math.huge }
          -- already real when first seen (bound before install): not a swap this probe saw (contrarian c61b5b2)
          if c.tier == 'real' then r.swapT, r.preReal = -1, true end
          G.trucks[c.id] = r
          G.nTrucks = G.nTrucks + 1
        end
        local bumper = c.gap + cgap
        if c.tier == 'real' then
          if bumper < r.minGapReal then r.minGapReal = bumper end
          if not r.swapT then
            r.swapT, r.swapGap, r.swapReach = t - G.t0, bumper, c.reachT
            local e = c.vid and real.byVid[c.vid]
            r.swapCfg = e and e.config or '?'
            G.swaps = G.swaps + 1
            if not CFGS[r.swapCfg] then G.mismatch = G.mismatch + 1; r.freeSemis = freeSemis() end
            -- this frame and the two before it (already in `recent`) count as post-swap
            if t >= postUntil then for _, d in ipairs(recent) do addPost(d) end end
            postUntil = t + 2
          end
        else
          if bumper < r.minGapModel then r.minGapModel = bumper end
          local inPath = c.lat and pm.lat and math.abs(c.lat - pm.lat) < ((c.width or 2.6) + (pm.width or 1.9)) / 2 + 0.5
          if inPath and c.reachT and c.reachT <= 0 then G.reach0 = G.reach0 + 1; r.reach0 = (r.reach0 or 0) + 1 end
          if inPath and bumper < LATE_GAP_M then
            G.late = G.late + 1
            if not r.late then
              r.late = { t = t - G.t0, gap = bumper, reach = c.reachT, lat = c.lat - pm.lat, freeSemis = freeSemis() }
              G.nLateCars = G.nLateCars + 1
            end
          end
        end
      end
      ::continue::
    end
  end
  if not rawget(_G, '__hwtSemiPoolOrig') then rawset(_G, '__hwtSemiPoolOrig', fade.update) end
  local orig = rawget(_G, '__hwtSemiPoolOrig')
  fade.update = function(dt, ...)
    local r = orig(dt, ...)
    local ok, err = pcall(sample)
    if not ok then G.errN = G.errN + 1; G.err = tostring(err) end
    return r
  end
  return { installed = true, pool = poolInfo() }
end

-- summary
local G = rawget(_G, '__hwtSemiPool')
if not G then return { err = 'not installed' } end
local list = {}
for _, r in pairs(G.trucks) do list[#list + 1] = r end
table.sort(list, function(a, b) return a.first < b.first end)
local out = { frames = G.frames, dtMaxMs = math.floor(G.dtMax * 1000), over50 = G.over50, over100 = G.over100,
  postSwap = { frames = G.postSwap.frames, over50 = G.postSwap.over50, over100 = G.postSwap.over100,
    dtMaxMs = math.floor(G.postSwap.dtMax * 1000) },
  trucksSeen = G.nTrucks, swaps = G.swaps, mismatch = G.mismatch, lateFrames = G.late, lateCars = G.nLateCars,
  reach0Frames = G.reach0, staleSkips = G.stale, bindMs = G.bindMs, errN = G.errN, err = G.err, pool = poolInfo(),
  misses = (S.T and S.T.stats and S.T.stats.misses or 0) - G.misses0, trucks = {}, capHits = G.capHits or 0 }
-- the share the suite set (truckShare 0.2) must still be in force: a corridor reload rebuilds the carriageways with
-- the data's own share (contrarian 21bd948)
local ms = S.W and S.playerCw and S.W.mic[S.playerCw]
out.truckShare = ms and ms.truckShare
out.wantShare = G.wantShare
local stream = package.loaded['hwTraffic/stream']
out.reloads = stream and stream.stats and stream.stats.reloads
out.reloads0 = G.reloads0
for i = 1, math.min(40, #list) do
  local r = list[i]
  out.trucks[i] = { id = r.id, first = r.first, minGapModel = r.minGapModel < math.huge and r.minGapModel or nil,
    minGapReal = r.minGapReal < math.huge and r.minGapReal or nil, swapT = r.swapT, swapGap = r.swapGap,
    swapReach = r.swapReach, swapCfg = r.swapCfg, late = r.late, reach0 = r.reach0 }
end
-- verdict: valid only with enough semi swaps to judge; pass = no late semi, no mismatch, no probe errors
out.shareOk = not G.wantShare or (out.truckShare ~= nil and math.abs(out.truckShare - G.wantShare) < 1e-6)
out.valid = G.errN == 0 and G.frames > 0 and G.swaps >= 3 and (G.capHits or 0) == 0 and out.shareOk
out.pass = out.valid and G.nLateCars == 0 and G.mismatch == 0
out.framePass = G.postSwap.over100 == 0
return out
