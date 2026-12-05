-- 0.11.0 (Aidan 2026-12-05: "headlights seem to be unreliable at night", soft bodies): the bound car holds its
-- headlight state itself (hwTrafficVE.keepLights), GE says it again now and then, and night follows the sky.
local S = {}

local function loadVE(values)
  rawset(_G, 'electrics', { values = values, setLightsState = function(s) values.lights_state = s; values.sets = (values.sets or 0) + 1 end })
  local VE = assert(loadstring(T.readFile('mod/lua/vehicle/extensions/hwTrafficVE.lua')))()
  return VE
end

function S.car_keeps_its_lights_when_something_switches_them_off()
  local vals = { lights_state = 0 }
  local VE = loadVE(vals)
  VE.keepLights(1)
  T.eq(vals.lights_state, 1, 'on at once')
  vals.lights_state = 0                                  -- a physics reset / the AI switched them off
  VE.updateGFX(0.5)
  T.eq(vals.lights_state, 0, 'not checked before a second')
  VE.updateGFX(0.6)
  T.eq(vals.lights_state, 1, 'back on within a second')
  local n = vals.sets
  for _ = 1, 10 do VE.updateGFX(0.2) end
  T.eq(vals.sets, n, 'no set while they are already right (no electrics spam)')
  VE.keepLights(0)
  T.eq(vals.lights_state, 0, 'day: off')
  vals.lights_state = 1
  VE.updateGFX(1.1)
  T.eq(vals.lights_state, 0, 'kept off by day too')
  rawset(_G, 'electrics', nil)
end

function S.ge_says_it_again_and_on_every_change()
  local E = require('engine_stub')
  local real = require('hwTraffic/real')
  local veh = E.newVehicle(vec3(0, 0, 0), vec3(1, 0, 0), 0)
  local e = { vid = veh:getId(), state = 'bound' }
  real.night = true
  real.applyLights(e, veh, true)
  local function lightCmds()
    local n = 0
    for _, c in ipairs(veh.cmds) do if c:find('keepLights%(1%)') then n = n + 1 end end
    return n
  end
  T.eq(lightCmds(), 1, 'at the bind')
  T.ok(veh.cmds[#veh.cmds]:find('electrics.setLightsState%(1%)'), 'falls back to electrics without hwTrafficVE')
  real.applyLights(e, veh)
  T.eq(lightCmds(), 1, 'not again at once')
  E.frame = E.frame + math.ceil((real.LIGHTS_RESEND_S + 0.1) / E.dt)
  real.applyLights(e, veh)
  T.eq(lightCmds(), 2, 'said again after LIGHTS_RESEND_S')
  real.night = false
  real.applyLights(e, veh)
  T.ok(veh.cmds[#veh.cmds]:find('keepLights%(0%)'), 'day: off at once')
end

function S.night_follows_the_sky_not_the_model_clock()
  local world = require('hwTraffic/world')
  local sky = { isNight = false }
  rawset(_G, 'core_environment', { getLightState = function() return sky end,
    getTimeOfDay = function() return { time = 0.4 } end })    -- clock 21:36, but the sky says day
  T.eq(world.skyNight(), false, 'the game says day: day, whatever the clock')
  sky.isNight = true
  T.eq(world.skyNight(), true, 'the game says night')
  sky.isNight = false
  T.eq(world.skyNight(), true, 'one day sample at dusk: still night (no flicker)')
  T.eq(world.skyNight(), false, 'two: day')
  rawset(_G, 'core_environment', { getTimeOfDay = function() return { time = 0.4 } end })
  T.eq(world.skyNight(), true, 'no light state: the clock (21:36) decides')
  rawset(_G, 'core_environment', nil)
end

return S
