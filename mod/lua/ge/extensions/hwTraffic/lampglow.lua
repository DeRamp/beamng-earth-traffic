-- hwTraffic lampglow: model-car lamps that glow like lamps, not little balls (0.11.0, issue #40, Aidan 2026-12-05:
-- "brakelights on modeled in cars arent lights they are little balls").
--
-- The LOD 0 / LOD 1 lamps were debug-drawer spheres: flat, unlit colour, no glow, the same at 5 m and 200 m. A lamp is
-- now a small emissive plane facing the camera, BeamNG.Earth's own distant-traffic glow (its shape and material ship
-- with the beamng_earth level since 1.10: a radial texture, emissive, translucent, no shadows, coloured per object
-- through instanceColor), the way Earth draws its distant head and tail lights. The plane sits a little toward the
-- camera from the lamp point (the point is just inside the body, which would hide a plane there) and grows slowly
-- with distance, so a lamp stays a lamp far off.
--
-- A pool of TSStatic objects (created a few a frame, reused, hidden when not needed), one per lamp drawn this frame.
-- Off another level, without the shape, with config.t.lampGlow false, or once the pool is full, the caller draws the
-- old sphere instead (M.lamp returns false). All engine calls are pcall'd; an error turns the glow off for the session.
local M = {}

M.SHAPE = '/levels/beamng_earth/art/shapes/beamngEarth/traffic/traffic.cdae'
M.MATERIALS = '/levels/beamng_earth/art/shapes/beamngEarth/traffic/traffic.materials.json'
M.MATERIAL = 'bne_distant_traffic_glow'
M.GROUP = 'hwTrafficLampGlow'
M.MAX = 360                  -- lamps a frame (28 LOD 0 + ~100 LOD 1 cars, 2-4 lamps each when braking at night)
M.CREATE_PER_FRAME = 8
M.TOWARD_CAM_M = 0.18        -- the plane this far toward the camera from the lamp point
M.RADIUS_K = 2.6             -- glow radius = the old sphere radius x this near the camera ...
M.RADIUS_PER_M = 0.0035      -- ... growing with distance (m per m), to ...
M.RADIUS_MAX = 0.9

M.state = 'unknown'          -- 'unknown' | 'on' | 'off' (no shape / not this level / switched off) | 'failed'
M.lastErr = nil
M.stats = { drawn = 0, created = 0, fallback = 0 }

local pool, used, made = {}, 0, 0
local cam, q = nil, nil
local begun = false

local function engineOk()
  return rawget(_G, 'createObject') and rawget(_G, 'scenetree') and rawget(_G, 'quatFromDir') and true or false
end

-- Can we draw glows here? (checked once per level: reset() asks again)
function M.available()
  if M.state == 'on' then return true end
  if M.state ~= 'unknown' then return false end
  local config = package.loaded['hwTraffic/config']
  if config and config.t.lampGlow == false then return false end     -- (not latched: the switch can come back)
  if not engineOk() then M.state = 'off'; return false end
  local ok, exists = pcall(function() return FS:fileExists(M.SHAPE) end)
  M.state = (ok and exists) and 'on' or 'off'
  return M.state == 'on'
end

local function fail(err)
  M.state, M.lastErr = 'failed', tostring(err)
  local diag = package.loaded['hwTraffic/diag']
  if diag then diag.log('W', 'lamps', 'lamp glow off for this session: %s', M.lastErr) end
end

local function group()
  local g = scenetree.findObject(M.GROUP)
  if g then return g end
  if not scenetree.findObject(M.MATERIAL) then pcall(loadJsonMaterialsFile, M.MATERIALS) end
  g = createObject('SimGroup')
  g.canSave = false
  g:registerObject(M.GROUP)
  scenetree.MissionGroup:addObject(g)
  return g
end

local function newItem()
  local o = createObject('TSStatic')
  o:setField('shapeName', 0, M.SHAPE)
  o:setField('collisionType', 0, 'None')
  o:setField('decalType', 0, 'None')
  o:setField('castShadows', 0, 'false')
  o.useInstanceRenderData, o.canSave = true, false
  local config = package.loaded['hwTraffic/config']
  if config and config.markMoving then config.markMoving(o) end
  o:setField('instanceColor', 0, '1 1 1 0')
  o:setHidden(true)
  o:registerObject('')
  group():addObject(o)
  M.stats.created = M.stats.created + 1
  return { id = o:getID(), hidden = true }
end

-- Start of a frame's drawing: cam = { x, y, z, fx, fy, fz } (world.camera()).
function M.begin(c)
  used, made, cam, q, begun = 0, 0, c, nil, true
  if not (c and c.fx and M.available()) then return end
  local ok, qq = pcall(function() return quatFromDir(vec3(-c.fx, -c.fy, -c.fz)) end)
  if ok then q = qq else fail(qq) end
end

local function place(item, x, y, z, r, col, a)
  local o = scenetree.findObjectById(item.id)
  if not o then return false end
  if item.hidden then o:setHidden(false); item.hidden = false end
  if item.r ~= r then o:setScale(vec3(r, r, r)); item.r = r end
  o:setPosRot(x, y, z, q.x, q.y, q.z, q.w)
  local key = string.format('%.3f %.3f %.3f %.3f', col[1], col[2], col[3], a)
  if item.col ~= key then o:setField('instanceColor', 0, key); item.col = key end
  o:updateInstanceRenderData()
  return true
end

-- One lamp: world point, the sphere radius it replaces, colour { r, g, b, a }, alpha (0..1). false = draw the sphere.
function M.lamp(x, y, z, r0, col, alpha)
  if not q or M.state ~= 'on' or not x then return false end
  if used >= M.MAX then M.stats.fallback = M.stats.fallback + 1; return false end
  local item = pool[used + 1]
  if not item then
    if made >= M.CREATE_PER_FRAME then M.stats.fallback = M.stats.fallback + 1; return false end
    local ok, it = pcall(newItem)
    if not ok then fail(it); return false end
    pool[used + 1], made, item = it, made + 1, it
  end
  local dx, dy, dz = cam.x - x, cam.y - y, cam.z - z
  local d = math.sqrt(dx * dx + dy * dy + dz * dz)
  if d > 1e-3 then
    local k = math.min(M.TOWARD_CAM_M, d * 0.5) / d
    x, y, z = x + dx * k, y + dy * k, z + dz * k
  end
  local r = math.min(M.RADIUS_MAX, r0 * M.RADIUS_K + d * M.RADIUS_PER_M)
  local a = math.max(0, math.min(1, (alpha or 1) * (col[4] or 1)))
  local ok, drawn = pcall(place, item, x, y, z, r, col, a)
  if not ok then fail(drawn); return false end
  if not drawn then return false end
  used = used + 1
  M.stats.drawn = M.stats.drawn + 1
  return true
end

-- End of the frame: hide what was not used.
function M.finish()
  for i = used + 1, #pool do
    local item = pool[i]
    if not item.hidden then
      local o = scenetree.findObjectById(item.id)
      if o then pcall(function() o:setHidden(true) end) end
      item.hidden = true
    end
  end
end

-- Every frame, at its end (main.onUpdate): a frame that drew no cars (no corridor, a rebase, the update skipped)
-- must not leave last frame's glows hanging in the air.
function M.endFrame()
  if not begun then used = 0; M.finish() end
  begun = false
end

-- Level end / mod off: delete the pool (the level's objects go with the level anyway).
function M.reset()
  if engineOk() then
    pcall(function()
      local g = scenetree.findObject(M.GROUP)
      if g then g:delete() end
    end)
  end
  pool, used, made, cam, q = {}, 0, 0, nil, nil
  if M.state ~= 'failed' then M.state = 'unknown' end
end

function M.summary()
  return { state = M.state, pool = #pool, used = used, drawn = M.stats.drawn, created = M.stats.created,
    fallback = M.stats.fallback, err = M.lastErr }
end

return M
