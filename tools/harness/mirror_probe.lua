-- PROP_MIRROR check (nearbuild.lua: "the game's own Z = Y x X (in-game check pending)"): one LOD 0 model shown
-- with PROP_MIRROR off and on, its wheels from both sides, for a side-by-side look. One chunk for the harness
-- `lua {code}` command, MODE set by the suite:
--   place   a TSStatic of the first built LOD 0 model (PROP_MIRROR off) 25 m ahead of the player, on the ground
--   cam     the free camera SIDE (+1 / -1) of the model, 5 m out, 0.6 m up, looking at its middle
--   mirror  PROP_MIRROR on and that config's model built again (poll until done = true); the TSStatic shows it
--   restore PROP_MIRROR off, the config's first model back, the TSStatic removed, the game camera back
local MODE, SIDE = '%s', %d
local nb = package.loaded['hwTraffic/nearbuild']
local world = package.loaded['hwTraffic/world']
if not nb then return { err = 'nearbuild not loaded' } end
local T = rawget(_G, '__hwtMirror') or {}
rawset(_G, '__hwtMirror', T)
local function setShape(path)
  if T.obj then T.obj:delete(); T.obj = nil end
  local o = createObject('TSStatic')
  o:setField('shapeName', 0, path)
  o:setField('collisionType', 0, 'None')
  o.useInstanceRenderData, o.canSave = true, false
  o:setField('instanceColor', 0, '1 1 1 1')
  o:registerObject('')
  scenetree.MissionGroup:addObject(o)
  o:setPosition(vec3(T.x, T.y, T.z))
  T.obj = o
end
if MODE == 'place' then
  local cfg, path
  for c, d in pairs(nb.done) do if d then cfg, path = c, d; break end end
  if not cfg then return { err = 'no LOD 0 model built yet', why = nb.why } end
  local pv = be:getPlayerVehicle(0)
  local p, d = pv:getPosition(), pv:getDirectionVector()
  T.cfg, T.off = cfg, path
  T.x, T.y = p.x + d.x * 25, p.y + d.y * 25
  T.z = (world and world.groundZ(T.x, T.y, p.z + 3)) or p.z
  setShape(path)
  return { cfg = cfg, path = path, x = T.x, y = T.y, z = T.z, mirror = nb.PROP_MIRROR }
elseif MODE == 'cam' then
  if not T.obj then return { err = 'not placed' } end
  -- the model's own x axis is across the car (wheels at +-x): look along it from SIDE * 5 m
  local cam = vec3(T.x + SIDE * 5, T.y - 0.4, T.z + 0.6)
  local tgt = vec3(T.x, T.y, T.z + 0.35)
  local q = quatFromDir((tgt - cam):normalized(), vec3(0, 0, 1))
  pcall(function() core_camera.setByName(0, 'free') end)
  core_camera.setPosRot(0, cam.x, cam.y, cam.z, q.x, q.y, q.z, q.w)
  pcall(function() core_camera.setFOV(0, 45) end)
  pcall(function() core_camera.setSpeed(0, 0) end)
  pcall(function() ui_visibility.set(false) end)
  return { side = SIDE, shape = T.obj:getField('shapeName', 0) }
elseif MODE == 'mirror' then
  if not T.cfg then return { err = 'not placed' } end
  if not T.asked then
    nb.PROP_MIRROR = true
    nb.done[T.cfg] = nil        -- nearbuild.update builds it again for the pool car with this config
    T.asked = true
    return { done = false, asked = true }
  end
  local d = nb.done[T.cfg]
  if d == false then return { done = true, err = 'build failed', why = nb.why[T.cfg] } end
  if not d then return { done = false } end
  T.on = d
  setShape(d)
  return { done = true, on = d, off = T.off, same = d == T.off }
else
  nb.PROP_MIRROR = false
  if T.cfg and T.off then nb.done[T.cfg] = T.off end
  if T.obj then T.obj:delete(); T.obj = nil end
  pcall(function() ui_visibility.set(true) end)
  pcall(function() core_camera.setByName(0, 'orbit') end)
  rawset(_G, '__hwtMirror', nil)
  return { restored = true, off = T.off, on = T.on }
end
