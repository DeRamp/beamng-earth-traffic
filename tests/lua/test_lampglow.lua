-- 0.11.0 (issue #40, "brakelights on modeled in cars arent lights they are little balls"): model-car lamps are
-- glowing planes (lampglow.lua, BeamNG.Earth's glow shape) where the level has the shape, the old spheres elsewhere.
local S = {}

local E = require('engine_stub')
local world = require('hwTraffic/world')
local config = require('hwTraffic/config')

local function fresh(withShape)
  package.loaded['hwTraffic/lampglow'] = nil
  local lg = require('hwTraffic/lampglow')
  E.files[lg.SHAPE] = withShape and 'shape' or nil
  return lg
end

local CAM = { x = 0, y = 0, z = 2, fx = 0, fy = 1, fz = 0 }
local RED = { 1, 0.05, 0.02, 1 }

local function spheresDuring(fn)
  local n = 0
  local real = world.drawSphere
  world.drawSphere = function() n = n + 1 end
  fn()
  world.drawSphere = real
  return n
end

function S.a_lamp_is_a_glow_facing_the_camera_in_front_of_the_body()
  local lg = fresh(true)
  lg.begin(CAM)
  local n = spheresDuring(function() world.drawLamp(0, 20, 1, 0.09, RED, 1) end)
  T.eq(n, 0, 'no sphere where the glow is drawn')
  T.eq(lg.state, 'on')
  lg.finish()
  local s = lg.summary()
  T.eq(s.used, 1); T.eq(s.created, 1)
  local o
  for _, x in pairs(E.objects) do if x.fields.shapeName == lg.SHAPE then o = x end end
  T.ok(o and not o.hidden, 'a glow object shows')
  T.ok(o.pos.y < 20 and o.pos.y > 19.7, string.format('moved toward the camera from the lamp (%.2f)', o.pos.y))
  T.ok(o.scale and o.scale.x > 0.2 and o.scale.x < 0.4, 'about a quarter metre at 20 m')
  T.ok(o.fields.instanceColor:find('^1%.000 0%.050 0%.020 1%.000'), 'red, opaque: ' .. tostring(o.fields.instanceColor))
  T.eq(o.fields.collisionType, 'None', 'never collides')
  -- the next frame draws no lamp: the object hides
  lg.begin(CAM); lg.finish()
  T.ok(o.hidden, 'unused glows hide')
end

function S.far_lamps_grow_but_stay_small()
  local lg = fresh(true)
  lg.begin(CAM)
  world.drawLamp(0, 300, 1, 0.09, RED, 1)
  lg.finish()
  local o
  for _, x in pairs(E.objects) do if x.fields.shapeName == lg.SHAPE and not x.hidden then o = x end end
  T.ok(o.scale.x > 0.9 * lg.RADIUS_MAX and o.scale.x <= lg.RADIUS_MAX, 'capped at RADIUS_MAX at 300 m')
end

function S.spheres_without_the_shape_or_when_switched_off()
  local lg = fresh(false)
  lg.begin(CAM)
  T.eq(spheresDuring(function() world.drawLamp(0, 20, 1, 0.09, RED, 1) end), 1, 'no shape on this level: sphere')
  T.eq(lg.state, 'off')
  lg = fresh(true)
  config.t.lampGlow = false
  lg.begin(CAM)
  T.eq(spheresDuring(function() world.drawLamp(0, 20, 1, 0.09, RED, 1) end), 1, 'switched off: sphere')
  config.t.lampGlow = true
end

function S.pool_grows_a_few_a_frame_then_falls_back()
  local lg = fresh(true)
  lg.begin(CAM)
  local n = spheresDuring(function() for i = 1, 20 do world.drawLamp(i, 20, 1, 0.09, RED, 1) end end)
  lg.finish()
  T.eq(lg.summary().created, lg.CREATE_PER_FRAME, 'at most CREATE_PER_FRAME new objects a frame')
  T.eq(n, 20 - lg.CREATE_PER_FRAME, 'the rest as spheres this frame (never a missing lamp)')
  lg.begin(CAM)
  n = spheresDuring(function() for i = 1, 16 do world.drawLamp(i, 20, 1, 0.09, RED, 1) end end)
  lg.finish()
  T.eq(n, 0, 'next frame: the pool has grown')
end

function S.an_engine_error_turns_the_glow_off_not_the_lamps()
  local lg = fresh(true)
  local real = createObject
  rawset(_G, 'createObject', function(cls) if cls == 'TSStatic' then error('no TSStatic') end return real(cls) end)
  lg.begin(CAM)
  T.eq(spheresDuring(function() world.drawLamp(0, 20, 1, 0.09, RED, 1) end), 1, 'sphere after the error')
  T.eq(lg.state, 'failed')
  rawset(_G, 'createObject', real)
  lg.begin(CAM)
  T.eq(spheresDuring(function() world.drawLamp(0, 20, 1, 0.09, RED, 1) end), 1, 'stays off for the session')
end

return S
