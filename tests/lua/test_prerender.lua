-- Model cars posed after physics, on the player's clock (owner 2026-12-06, 0.11.0+pr86 drive: "the cars still dont
-- move smooth ... its like they are running at a lower FPS than the rest of the game").
-- The engine's frame order was measured in game (harness suite frames-i405, 2026-12-06): onUpdate's dtSim is the
-- frame before's physics time, onPreRender's is this frame's (the one the player's car moved by). The 0.11.0 clock
-- is the control that must show the stutter.
local S = {}

-- uneven frames like the owner's capture (33 / 67 / 100 ms mixed with 16 ms)
local function frameTimes(n)
  local out, seed = {}, 7
  local pat = { 1 / 60, 1 / 30, 1 / 60, 1 / 15, 1 / 60, 1 / 30, 1 / 10, 1 / 60 }
  for i = 1, n do
    seed = (seed * 1103515245 + 12345) % 2147483648
    out[i] = pat[math.floor(seed / 65536) % #pat + 1]     -- (high bits: the low ones of this generator cycle)
  end
  return out
end

-- a model car and the player both at 30 m/s along +y, in BeamNG's measured frame order (frames-i405, 2026-12-06):
-- onUpdate gets the LAST frame's physics time, physics moves him by this frame's, onPreRender gets this frame's.
-- Returns the worst frame-to-frame change of the drawn gap between the car and him.
local function relativeJitter(playerClock)
  local E = require('engine_stub')
  local config = require('hwTraffic/config')
  local main = require('hwTraffic/main')
  local micro = require('hwTraffic/micro')
  local geo = require('hwTraffic/geo')
  local wasPC, wasHz = config.t.playerClock, config.v.microHz
  config.t.playerClock = playerClock
  config.v.microHz = 5
  local mdt = 1 / config.v.microHz
  local line = geo.polyline({ { 0, -100, 0 }, { 0, 5000, 0 } })
  local ms = { cw = { id = 'pr', line = line, ramps = {} } }
  local v = 30
  local car = { s = 120, sPrev = 120 - v * mdt, v = v, vPrev = v, lat = 0, latPrev = 0, latV = 0, latVPrev = 0, len = 4 }
  local W = { t = 0, accMicro = 0 }
  local saved = { W = main.S.W, player = E.player }
  main.S.W = W
  E.player = E.newVehicle(vec3(0, 0, 0), vec3(0, 1, 0), v)
  local dts = frameTimes(900)
  local lastPhys = dts[1]
  local worst, last = 0, nil
  for k = 1, #dts do
    local phys = dts[k]                    -- this frame's physics time
    local upd = lastPhys                   -- what onUpdate is given: the frame before's
    -- onUpdate: the model steps (constant speed car)
    W.t = W.t + upd
    W.accMicro = W.accMicro + upd
    while W.accMicro >= mdt do
      W.accMicro = W.accMicro - mdt
      micro.advance(car)
      car.s = car.s + v * mdt
    end
    W.alpha = math.min(1, W.accMicro / mdt)
    -- physics
    E.player.pos = E.player.pos + E.player.vel * phys
    lastPhys = phys
    -- onPreRender(dtSim = this frame's physics time): where the car is drawn against where he is
    local a = playerClock and main.drawClock(phys) or W.alpha
    local _, y = micro.pose(ms, car, a)
    local gap = y - E.player.pos.y
    if last and k > 10 then worst = math.max(worst, math.abs(gap - last)) end
    last = gap
  end
  main.S.W, E.player = saved.W, saved.player
  config.t.playerClock, config.v.microHz = wasPC, wasHz
  return worst
end

function S.cars_keep_their_gap_to_the_player_on_uneven_frames()
  local old = relativeJitter(false)
  local new = relativeJitter(true)
  print(string.format('      worst gap change a frame: model clock %.3f m, player clock %.3f m', old, new))
  -- control: the model's clock moves the car by last frame's time, him by this frame's: 30 m/s x (100 - 16 ms) = 2.5 m
  T.ok(old > 1.0, string.format('control: model clock jumps %.3f m against him', old))
  T.ok(new < 0.01, string.format('player clock: %.3f m', new))
end

-- the pose carries on past either end of a step at that end's own speed: no hold, no jump
function S.pose_carries_on_past_the_step()
  local micro = require('hwTraffic/micro')
  local geo = require('hwTraffic/geo')
  local line = geo.polyline({ { 0, 0, 0 }, { 0, 1000, 0 } })
  local ms = { cw = { id = 'pc', line = line, ramps = {} } }
  local car = { s = 106, sPrev = 100, v = 32, vPrev = 28, lat = 0.6, latPrev = 0.2, latV = 2.4, latVPrev = 1.6, len = 4 }
  local function at(a) local _, y, _, _, _, _, lat = micro.pose(ms, car, a); return y, lat end
  local e = 1e-4
  for _, a in ipairs({ 0, 1 }) do
    local y0, l0 = at(a - e)
    local y1, l1 = at(a)
    local y2, l2 = at(a + e)
    T.near(y1 - y0, y2 - y1, 1e-6, 'along: same speed either side of alpha ' .. a)
    T.near(l1 - l0, l2 - l1, 1e-6, 'across: same rate either side of alpha ' .. a)
  end
  local yb = at(-0.25)
  T.near(yb, 100 - 2 + 28 * 0.2 * -0.25, 1e-6, 'before the step: back along at the start speed')
  local ya = at(1.25)
  T.near(ya, 106 - 2 + 32 * 0.2 * 0.25, 1e-6, 'after the step: on at the end speed')
end

-- onPreRender draws the cars; an engine that never calls it still gets them drawn in onUpdate
function S.z_drawn_in_prerender_and_without_it()
  local E = require('engine_stub')
  local config = require('hwTraffic/config')
  local diag = require('hwTraffic/diag')
  config.t.autoLoad = false
  config.t.worldTraffic = false
  local main = require('hwTraffic/main')
  local puppets = require('hwTraffic/puppets')
  main.onExtensionLoaded()
  E.player = E.newVehicle(vec3(1.8, 0, 0.5), vec3(0, 1, 0), 27)
  E.spawnTraffic(12)
  local dts = frameTimes(60 * 60)
  local prevDt = E.dt
  local shownPre, shownNoPre = 0, 0
  for f = 1, #dts do
    E.frame = f
    local dt = dts[f]
    if f == 30 then T.ok(main.buildHere(8000, 3000), 'corridor built') end
    -- the measured order: onUpdate gets the frame before's time, physics and onPreRender this frame's
    main.onUpdate(prevDt, prevDt, prevDt)
    for _, v in pairs(E.vehicles) do if v.active then v.pos = v.pos + v.vel * dt end end
    prevDt = dt
    local pre = f < 60 * 45
    if pre then main.onPreRender(dt, dt, dt) end
    if f > 60 * 20 and pre then shownPre = math.max(shownPre, puppets.stats.shown or 0) end
    if f > 60 * 46 then shownNoPre = math.max(shownNoPre, puppets.stats.shown or 0) end
  end
  for name, t in pairs(diag.timers) do
    if (t.errors or 0) > 0 then error(string.format('module %s had %d errors', name, t.errors)) end
  end
  T.ok(shownPre > 0, 'model cars drawn from onPreRender: ' .. shownPre)
  T.ok(not main.S.preRenderSeen, 'onPreRender stopped coming: noticed')
  T.ok(shownNoPre > 0, 'and drawn in onUpdate again: ' .. shownNoPre)
end

return S
