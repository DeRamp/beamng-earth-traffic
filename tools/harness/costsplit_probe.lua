-- Frame-cost split while Earth's route tiles stream in (PR 127, 2026-12-06). Harness only: wraps functions in memory
-- with timers; the mod's code is unchanged. Each wrapped call adds its ms to __hwtCost.cur[name] (and counts calls);
-- hwTrafficDev/perf.lua writes cur into every perf.jsonl line as x = { name = ms } (and xn = calls), then clears it.
-- Parts:
--   tvAll      Earth's trafficvisuals.onMessage as Earth's dispatcher calls it (our wrapper + Earth's own)
--   tap        our earthroutes.onMessage (the tap's part)
--   tv.<f>     Earth's other trafficvisuals functions (its update etc.)
--   net.<f>    Earth's net module functions (receive / decode), send left alone
--   core.<f>   beamngEarth_core's on* hooks (the extension system calls cached references: these read 0)
--   step       mapstream.step (warm-up slices)       build  corridorLoad.buildHere      extend  main.extendRoutes
--   prepare    mapstream.prepare                     apply  mapstream.apply
-- Install again after earthRoutes goes on: the onMessage parts are wrapped only once our wrapper exists.
local X = rawget(_G, '__hwtCost')
if not X then X = { cur = {}, n = {}, done = {} }; rawset(_G, '__hwtCost', X) end
local clock = os.clockhp or os.clock
local function add(name, t0)
  local ms = (clock() - t0) * 1000
  X.cur[name] = (X.cur[name] or 0) + ms
  X.n[name] = (X.n[name] or 0) + 1
end
local function timed(name, f)
  return function(...)
    local t0 = clock()
    local function fin(...) add(name, t0); return ... end
    return fin(f(...))
  end
end
local out = { wrapped = {} }
local function wrapField(tbl, key, name)
  if type(tbl) ~= 'table' or type(tbl[key]) ~= 'function' then return end
  local tag = tostring(tbl) .. key
  if X.done[tag] then return end
  X.done[tag] = true
  tbl[key] = timed(name, tbl[key])
  out.wrapped[#out.wrapped + 1] = name
end

local core = rawget(_G, 'beamngEarth_core')
local tv = type(core) == 'table' and core._trafficvisuals or nil
if type(tv) ~= 'table' then tv = package.loaded['beamngEarth/trafficvisuals'] end
local er = package.loaded['hwTraffic/earthroutes']
local ms = package.loaded['hwTraffic/mapstream']
local cl = package.loaded['hwTraffic/corridorLoad']
local main = rawget(_G, 'hwTraffic_main')

local ours = er and er.wrapped and er.wrapped() or false
-- (Earth's own onMessage on its own needs debug.setupvalue, which the harness sandbox refuses: it is tvAll - tap)
if type(tv) == 'table' then
  local keys = {}
  for k, v in pairs(tv) do
    if type(v) == 'function' and type(k) == 'string' and k ~= 'onMessage' and k ~= 'session' and k ~= 'status'
        and not k:match('^__') then keys[#keys + 1] = k end
  end
  for _, k in ipairs(keys) do wrapField(tv, k, 'tv.' .. k) end
  -- onMessage only once our wrapper is in (else our wrapper would take the timed one as Earth's original)
  if ours then wrapField(tv, 'onMessage', 'tvAll') end
end
if type(core) == 'table' then
  for k, v in pairs(core) do
    if type(v) == 'function' and type(k) == 'string' and k:match('^on') and k ~= 'onMessage' then wrapField(core, k, 'core.' .. k) end
  end
end
if ours then wrapField(er, 'onMessage', 'tap') end
-- Earth's network module (receiving and decoding the tiles happens before onMessage): every function but send
local net = package.loaded['beamngEarth/net']
if type(net) == 'table' then
  local keys = {}
  for k, v in pairs(net) do
    if type(v) == 'function' and type(k) == 'string' and k ~= 'send' and not k:match('^__') then keys[#keys + 1] = k end
  end
  for _, k in ipairs(keys) do wrapField(net, k, 'net.' .. k) end
end
wrapField(ms, 'step', 'step')
wrapField(ms, 'prepare', 'prepare')
wrapField(ms, 'apply', 'apply')
wrapField(cl, 'buildHere', 'build')
wrapField(main, 'extendRoutes', 'extend')
out.tvFound = type(tv) == 'table'
out.coreFound = type(core) == 'table'
out.wrappedByUs = ours
return out
