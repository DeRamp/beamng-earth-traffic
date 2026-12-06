-- Model cars posed after physics, on the player's clock (owner 2026-12-06, 0.11.0+pr86 drive: "the cars still dont
-- move smooth ... its like they are running at a lower FPS than the rest of the game").
-- The engine's frame order is not known offline, so each check runs both ways: physics moving the cars by this
-- frame's dtSim (in step with onUpdate) and by the last frame's (a frame behind). The fix must be smooth in both;
-- the 0.11.0 clock is the control that must show the stutter in the second.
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

-- a model car and the player both at 30 m/s along +y; returns the worst frame-to-frame change of the drawn gap (after
-- the clock has had 5 s to find the engine's order) and the lag it chose.
-- stale: his car's position as read back lags every other frame (87c drive: the read wobbles, the drawn car does not)
local function relativeJitter(playerClock, behind, stale)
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
  local saved = { W = main.S.W, clock = main.S.clock, player = E.player }
  main.S.W, main.S.clock = W, nil
  -- the player starts level with the car's drawn spot at alpha 0
  E.player = E.newVehicle(vec3(0, 0, 0), vec3(0, 1, 0), v)
  local readPos = vec3(0, 0, 0)
  E.player.getPosition = function() return vec3(readPos) end
  local dts = frameTimes(900)
  local prevDt = dts[1]
  local worst, last = 0, nil
  for k = 1, #dts do
    local dt = dts[k]
    -- onUpdate: the model steps (constant speed car)
    W.t = W.t + dt
    W.accMicro = W.accMicro + dt
    while W.accMicro >= mdt do
      W.accMicro = W.accMicro - mdt
      micro.advance(car)
      car.s = car.s + v * mdt
    end
    W.alpha = math.min(1, W.accMicro / mdt)
    -- physics: the player's car moves by this frame's time, or by the last frame's (a frame behind)
    local pdt = behind and prevDt or dt
    E.player.pos = E.player.pos + E.player.vel * pdt
    if not (stale and k % 2 == 0) then readPos = vec3(E.player.pos) end
    prevDt = dt
    -- onPreRender: where the car is drawn against where he is
    local a = playerClock and main.drawClock(dt) or W.alpha
    local _, y = micro.pose(ms, car, a)
    local gap = y - E.player.pos.y
    if last and k > 300 then worst = math.max(worst, math.abs(gap - last)) end
    last = gap
  end
  local lag = main.S.clock and main.S.clock.lag
  main.S.W, main.S.clock, E.player = saved.W, saved.clock, saved.player
  config.t.playerClock, config.v.microHz = wasPC, wasHz
  return worst, lag
end

function S.cars_keep_their_gap_to_the_player_on_uneven_frames()
  local offBehind = relativeJitter(false, true)
  local onBehind, lagBehind = relativeJitter(true, true)
  local offStep = relativeJitter(false, false)
  local onStep, lagStep = relativeJitter(true, false)
  local onStale, lagStale = relativeJitter(true, false, true)
  print(string.format('      worst gap change a frame: physics a frame behind old %.3f m, new %.3f m (lag %s); in step old %.3f, ' ..
    'new %.3f (lag %s); in step with a wobbly read %.3f (lag %s)', offBehind, onBehind, tostring(lagBehind), offStep, onStep,
    tostring(lagStep), onStale, tostring(lagStale)))
  -- control: the model's own clock against a frame-behind player jumps by 30 m/s x (100 - 16 ms) = 2.5 m
  T.ok(offBehind > 1.0, string.format('control: old clock jumps %.3f m against him', offBehind))
  T.eq(lagBehind, 1, 'finds the frame-behind order')
  T.ok(onBehind < 0.01, string.format('player clock, physics a frame behind: %.3f m', onBehind))
  T.eq(lagStep, 0, 'in step: no lag')
  T.ok(onStep < 0.01, string.format('player clock, physics in step: %.3f m', onStep))
  T.ok(offStep < 0.01, string.format('in step the old clock was fine too: %.3f m', offStep))
  -- 87c: a read that lags every other frame must not move the cars
  T.eq(lagStale, 0, 'a wobbly read keeps lag 0')
  T.ok(onStale < 0.01, string.format('wobbly read: %.3f m', onStale))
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
    main.onUpdate(dt, dt, dt)
    -- physics a frame behind (the harder case), then the frame is drawn
    for _, v in pairs(E.vehicles) do if v.active then v.pos = v.pos + v.vel * prevDt end end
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
