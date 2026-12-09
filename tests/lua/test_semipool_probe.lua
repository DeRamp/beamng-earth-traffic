-- tools/harness/semipool_probe.lua (the semi-pool suite's probe) against stub modules: the pool check, the per-truck
-- swap / late / mismatch bookkeeping and the verdict. No game: fade.update is called by hand, one call per frame.
local S = {}

local function src(mode)
  local f = assert(io.open(HW_ROOT .. '/tools/harness/semipool_probe.lua', 'r'))
  local s = f:read('*a')
  f:close()
  return (s:gsub("local MODE = '%%s'", "local MODE = '" .. mode .. "'", 1))
end

local saved
local function stubs(opts)
  opts = opts or {}
  saved = {}
  for _, k in ipairs({ 'fade', 'real', 'fleet', 'config', 'world', 'cars' }) do
    saved[k] = package.loaded['hwTraffic/' .. k]
  end
  saved.main = rawget(_G, 'hwTraffic_main')
  local pool = { { vid = 11, config = opts.dv and 'hwt_articulated_dv' or 'hwt_articulated', state = 'parked', len = 21.3 },
    { vid = 12, config = 'hwt_articulated', state = 'parked', len = 21.3 }, { vid = 13, config = 'sedan', state = 'parked' } }
  local byVid = {}
  for _, e in ipairs(pool) do byVid[e.vid] = e end
  local real = { pool = opts.emptyPool and {} or pool, byVid = byVid, swaps = {} }
  local items = { { variant = 'truck', model = 'us_semi', config = 'hwt_articulated', vid = 11 },
    { variant = 'truck', model = 'us_semi', config = 'hwt_articulated', vid = 12 } }
  if opts.badItem then items[2] = { variant = 'truck', model = nil, err = 'none of these models is installed: us_semi' } end
  local fleet = { state = 'ready', queue = {}, items = items,
    stats = { spawned = 3 }, counts = function() return { 20, opts.want or 2 } end,
    hasConfig = function(_, c) return not opts.noConfig and c == 'hwt_articulated' end }
  package.loaded['hwTraffic/fade'] = { update = function() end }
  package.loaded['hwTraffic/real'] = real
  package.loaded['hwTraffic/fleet'] = fleet
  package.loaded['hwTraffic/config'] = { t = { semis = true }, v = { contactGap_m = 12, poolSize = 24 },
    POOL = { { variant = 'sedan' }, { variant = 'truck', semi = true } } }
  package.loaded['hwTraffic/world'] = { now = function() return 7 end }
  package.loaded['hwTraffic/cars'] = { truckLen = 21.3 }
  local cars = {}
  local S_ = { W = { mic = { cw1 = { cars = cars, truckShare = opts.share } } }, onCorridor = true, playerCw = 'cw1',
    T = { pm = { lat = 0, width = 1.9 }, stats = { misses = 2 } } }
  rawset(_G, 'hwTraffic_main', { S = S_ })
  rawset(_G, '__hwtSemiPool', nil)
  rawset(_G, '__hwtSemiPoolOrig', nil)
  return { cars = cars, real = real, fade = package.loaded['hwTraffic/fade'] }
end

local function restore()
  for k, v in pairs(saved) do
    if k == 'main' then rawset(_G, 'hwTraffic_main', v) else package.loaded['hwTraffic/' .. k] = v end
  end
  rawset(_G, '__hwtSemiPool', nil)
  rawset(_G, '__hwtSemiPoolOrig', nil)
end

local function run(mode) return assert(loadstring(src(mode)))() end

function S.pool_ok_and_errors()
  stubs()
  local o = run('pool')
  assert(o.hasConfig and o.entries == 2 and #o.items == 2 and o.itemErr == 0, 'pool info')
  restore()
  stubs({ noConfig = true })
  local ok, err = pcall(run, 'pool')
  assert(not ok and tostring(err):find('no config hwt_articulated', 1, true), tostring(err))
  restore()
  -- Medium pool size: fleet.counts plans 3 semis; 2 in the pool is then short (run 20261207_135514 had 3 = right)
  stubs({ want = 3 })
  ok, err = pcall(run, 'pool')
  assert(not ok and tostring(err):find('2 light semis in the pool, want 3', 1, true), tostring(err))
  restore()
  stubs({ badItem = true })
  ok, err = pcall(run, 'pool')
  assert(not ok and tostring(err):find('truck items 2, bad 1', 1, true), tostring(err))
  restore()
  stubs({ emptyPool = true })
  ok, err = pcall(run, 'pool')
  assert(not ok and tostring(err):find('0 light semis in the pool, want 2', 1, true), tostring(err))
  restore()
end

-- c.gap is the mod's gap (bumper gap minus contactGap_m 12); reachAt 7 = the stub world.now(): refreshed this frame
local function truck(id, bumper, lat, reachT)
  return { id = id, truck = true, gap = bumper - 12, lat = lat, width = 2.6, reachT = reachT, tier = 'micro', reachAt = 7 }
end

function S.swap_in_time_passes()
  local st = stubs({ dv = true })   -- one of the two is the dry van config: both count as the light semi
  run('install')
  -- three semis come in from 120 m bumper gap and are swapped in at 40 m, never closer as models
  for i = 1, 3 do
    local c = truck('c' .. i, 120, 0, 6)
    st.cars[#st.cars + 1] = c
    for g = 120, 40, -20 do c.gap = g - 12; st.fade.update(0.016) end
    c.tier, c.vid = 'real', 11
    for g = 40, 5, -5 do c.gap = g - 12; st.fade.update(0.016) end
  end
  local o = run('summary')
  assert(o.swaps == 3 and o.mismatch == 0 and o.lateCars == 0, 'counts')
  assert(o.valid and o.pass, 'verdict')
  assert(o.trucks[1].swapGap == 40 and o.trucks[1].minGapModel == 40 and o.trucks[1].minGapReal == 5)
  assert(o.misses == 0 and o.postSwap.frames > 0, 'misses / post-swap frames')
  restore()
end

function S.late_and_mismatch_fail()
  local st = stubs()
  run('install')
  -- a: still a model at 6 m in the player's lane (late); b: next lane, 6 m, not in the path; b binds to the sedan
  -- entry (mismatch); c: fine; d: a sedan bound to a semi entry (mismatch the other way)
  local a, b, c = truck('a', 30, 0.3, 3), truck('b', 50, 3.7, 5), truck('c', 50, 0, 5)
  local d = { id = 'd', truck = false, gap = 20, lat = 3.7, tier = 'micro', reachAt = 7 }
  st.cars[1], st.cars[2], st.cars[3], st.cars[4] = a, b, c, d
  st.fade.update(0.016)
  a.gap = 6 - 12; b.gap = 6 - 12; st.fade.update(0.016)
  a.tier, a.vid = 'real', 12
  b.tier, b.vid = 'real', 13
  c.tier, c.vid = 'real', 11
  d.tier, d.vid = 'real', 12
  st.fade.update(0.016)
  local o = run('summary')
  assert(o.lateCars == 1 and o.mismatch == 2 and o.swaps == 3, 'late ' .. o.lateCars .. ' mismatch ' .. o.mismatch)
  assert(o.valid and not o.pass, 'verdict')
  restore()
end

function S.reach0_alongside_is_not_late_and_stale_skipped()
  local st = stubs()
  run('install')
  -- two lanes over, alongside: reachT 0 (guard / semiLead) is not late; in the path with reachT 0 at 30 m is recorded
  local a = truck('a', 0, 7.4, 0)
  local b = truck('b', 30, 0, 0)
  local s = truck('s', 2, 0, 0)
  s.reachAt = 6            -- stale (pinned): skipped, never late
  st.cars[1], st.cars[2], st.cars[3] = a, b, s
  st.fade.update(0.016)
  local o = run('summary')
  assert(o.lateCars == 0 and o.reach0Frames == 1 and o.staleSkips == 1, 'reach0 ' .. o.reach0Frames .. ' late ' .. o.lateCars)
  assert(not o.valid and not o.pass, 'fewer than 3 swaps is not a verdict')
  restore()
end

function S.paused_frames_not_counted()
  local st = stubs()
  run('install')
  for _ = 1, 3 do st.fade.update(0.016) end
  rawget(_G, '__hwtSemiPool').pause = true
  for _ = 1, 4 do st.fade.update(0.016) end
  rawget(_G, '__hwtSemiPool').pause = false
  st.fade.update(0.016)
  local o = run('summary')
  assert(o.frames == 4, 'frames ' .. o.frames)
  restore()
end

function S.frame_times_counted()
  local st = stubs()
  run('install')
  for _ = 1, 5 do st.fade.update(0.016) end
  local o = run('summary')
  assert(o.frames == 5 and o.over100 == 0 and o.errN == 0, 'frames')
  restore()
end

-- tiers stamps reachAt with main's frame clock, which differs from world.now() at fade time (run 20261207_142500
-- skipped every truck): the newest reachAt on the carriageway is this frame's
function S.fresh_by_newest_reach_stamp_not_world_now()
  local st = stubs()
  run('install')
  local a = truck('a', 80, 0, 6)
  a.reachAt = 3.25                -- world.now() says 7
  local old = truck('o', 80, 0, 6)
  old.reachAt = 3.0
  st.cars[1], st.cars[2] = a, old
  st.fade.update(0.016)
  local o = run('summary')
  assert(o.trucksSeen == 1 and o.staleSkips == 1, 'seen ' .. o.trucksSeen .. ' stale ' .. o.staleSkips)
  restore()
end

-- contrarian 21bd948: trucks beyond 300 m are not recorded; the share the suite set must still hold at the end
function S.far_trucks_not_recorded_and_share_checked()
  local st = stubs({ share = 0.2 })
  run('install')
  local far = truck('f', 400, 0, 20)
  st.cars[1] = far
  st.fade.update(0.016)
  local o = run('summary')
  assert(o.trucksSeen == 0 and o.capHits == 0 and o.shareOk, 'far truck not recorded, share ok')
  rawget(_G, 'hwTraffic_main').S.W.mic.cw1.truckShare = 0.08     -- a corridor reload brought the data share back
  o = run('summary')
  assert(not o.shareOk and not o.valid, 'share lost: not a verdict')
  restore()
end

-- a truck already real when first seen is no swap of this probe's (contrarian c61b5b2)
function S.truck_already_real_is_not_a_swap()
  local st = stubs()
  run('install')
  local a = truck('a', 40, 0, 3)
  a.tier, a.vid = 'real', 11
  st.cars[1] = a
  st.fade.update(0.016)
  local o = run('summary')
  assert(o.swaps == 0 and o.trucksSeen == 1, 'swaps ' .. o.swaps)
  restore()
end

return S
