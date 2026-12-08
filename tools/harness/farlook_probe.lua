-- Far-look probe (2026-12-07; Aidan, 0.13.0 at sunset: "do you notice how different the far lod models look?").
-- One chunk for the harness `lua {code}` command. MODE 'place' at hour HOUR: three LOD 0 model cars (TSStatic, lit by
-- the engine) of three paints (white, mid grey, red) in a row 22 m ahead of the player's car, and beside each one two
-- debug-drawn boxes of the same size and paint, drawn every frame: LEFT = farlight's lit faces (0.13.1), RIGHT = the
-- flat unlit paint (0.13.0). The screenshot says how close the lit box comes to the real car. Also returns the sun as
-- the game gives it (ScatterSky azimuth/elevation, time of day) and farlight's light state. MODE 'clear' removes it.
local MODE, HOUR = '%s', %s
local P = function(n) return package.loaded['hwTraffic/' .. n] end
local out = { hour = HOUR }
local G = rawget(_G, '__hwtFar') or { objs = {} }
rawset(_G, '__hwtFar', G)
local imp, fl, paints, real, nm, world = P('impostors'), P('farlight'), P('paints'), P('real'), P('nearmodels'), P('world')
local function clear()
  for _, id in ipairs(G.objs) do
    local o = scenetree.findObjectById(id)
    if o then pcall(function() o:delete() end) end
  end
  G.objs, G.boxes = {}, nil
  if G.hidPlayer then
    local pv = be:getPlayerVehicle(0)
    if pv then pcall(function() pv:setMeshAlpha(1, '', false) end) end
    G.hidPlayer = nil
  end
end
if MODE == 'clear' then
  clear()
  if imp and G.origUpdate then imp.update = G.origUpdate; G.origUpdate = nil end
  return { cleared = true }
end
clear()
if MODE == 'time' then
  pcall(function()
    local tod = core_environment.getTimeOfDay()
    tod.time = ((HOUR - 12) / 24) %% 1
    tod.play = false
    core_environment.setTimeOfDay(tod)
  end)
  return { time = HOUR }
end
if not (imp and fl and paints and real and nm and world) then return { err = 'mod not loaded' } end
-- (run 20261207_134515: the sky took the new time a frame later, so 'place' read the previous step's sun) the
-- time is set by MODE 'time' a few seconds before
-- the sun as the game gives it
pcall(function()
  local names = scenetree.findClassObjects('ScatterSky')
  out.skies = names and #names or 0
  local o = names and names[1] and scenetree.findObject(names[1])
  if o then
    out.sky = {}
    for _, f in ipairs({ 'azimuth', 'elevation', 'sunScale', 'ambientScale', 'fogScale', 'exposure', 'brightness',
      'colorize', 'colorizeAmount', 'skyBrightness', 'useNightCubemap' }) do
      local ok, v = pcall(function() return o:getField(f, '') end)
      out.sky[f] = ok and v or nil
    end
  end
end)
pcall(function()
  local t = core_environment.getTimeOfDay()
  out.tod = { time = t.time, azimuthOverride = t.azimuthOverride, dayScale = t.dayScale, nightScale = t.nightScale }
end)
local az, el, src = fl.readSun()
out.readSun = { az = az, el = el, src = src }
fl.state.at = nil
fl.update(world.now(), imp.HAZE)
out.light = { sky = fl.state.sky, sun = fl.state.sun, haze = fl.state.haze, l = { fl.state.lx, fl.state.ly, fl.state.lz } }
out.drawTriSolid = debugDrawer and debugDrawer.drawTriSolid ~= nil
-- a pool config with a built LOD 0 model
local e
for _, x in ipairs(real.pool or {}) do
  if x.nearShape and x.config and not x.trailer then e = x; break end
end
if not e then return { err = 'no pool car with a LOD 0 model yet', out = out } end
local sh = nm.shapes and nm.shapes[e.nearShape]
local len, wid, hgt = sh and sh.len or 4.6, sh and sh.width or 1.85, sh and sh.height or 1.45
do
  local pv = be:getPlayerVehicle(0)
  if pv then G.hidPlayer = pcall(function() pv:setMeshAlpha(0, '', false) end) end
end
-- (run 20261207_134515: placed by the player's car, the row was out of the camera's view) placed by the camera:
-- 20 m ahead along its view, the row across it
local cp, cf = core_camera.getPosition(), core_camera.getForward()
local fx, fy = cf.x, cf.y
local n = math.sqrt(fx * fx + fy * fy); fx, fy = fx / n, fy / n
local rx, ry = fy, -fx
local cx, cy = cp.x + fx * 20, cp.y + fy * 20
local pz = be:getSurfaceHeightBelow(vec3(cx, cy, cp.z + 1)) or (cp.z - 1.5)
if pz < -1e5 then pz = cp.z - 1.5 end
out.cam = { cp.x, cp.y, cp.z, fx, fy }
local function groundZ(x, y)
  local z = be:getSurfaceHeightBelow(vec3(x, y, pz + 3))
  if not z or z < -1e5 or math.abs(z - pz) > 2.5 then z = pz end
  return z
end
-- cars at 40 deg to the view so the camera sees the roof, a side and an end
local a = math.rad(40)
local hx, hy = fx * math.cos(a) - rx * math.sin(a), fy * math.cos(a) - ry * math.sin(a)
local PAINTS = { { 'white', { 0.92, 0.92, 0.91 } }, { 'grey', { 0.30, 0.31, 0.32 } }, { 'red', { 0.55, 0.04, 0.04 } } }
G.boxes = {}
out.cars = {}
for i, pdef in ipairs(PAINTS) do
  local off = (i - 2) * 6.5
  local x, y = cx + rx * off, cy + ry * off
  local ok, err = pcall(function()
    local o = createObject('TSStatic')
    o:setField('shapeName', 0, e.nearShape)
    o:setField('collisionType', 0, 'None')
    o:setField('decalType', 0, 'None')
    o.useInstanceRenderData, o.canSave = true, false
    o:registerObject('')
    scenetree.MissionGroup:addObject(o)
    local q = quatFromDir(vec3(hx, hy, 0), vec3(0, 0, 1))
    o:setPosRot(x, y, groundZ(x, y) - (sh and sh.minZ or 0), q.x, q.y, q.z, q.w)
    local c = pdef[2]
    o:setField('instanceColor', 0, string.format('%%.3f %%.3f %%.3f 1', c[1], c[2], c[3]))
    o:updateInstanceRenderData()
    G.objs[#G.objs + 1] = o:getID()
  end)
  out.cars[i] = { paint = pdef[1], ok = ok, err = not ok and tostring(err) or nil }
  -- the two boxes: 2.6 m in front of the car (towards the camera), lit on the left, flat on the right
  for k, mode in ipairs({ 'lit', 'flat' }) do
    local bx, by = x - fx * 5 + rx * (k == 1 and -1.5 or 1.5), y - fy * 5 + ry * (k == 1 and -1.5 or 1.5)
    G.boxes[#G.boxes + 1] = { x = bx, y = by, z = groundZ(bx, by), mode = mode, col = pdef[2] }
  end
end
-- draw the boxes every frame, after the mod's own impostors
if not G.origUpdate then
  G.origUpdate = imp.update
  local cfg = P('config')
  imp.update = function(...)
    G.origUpdate(...)
    local cam = world.camera()
    for _, b in ipairs(G.boxes or {}) do
      local t = cfg.t.farShade
      cfg.t.farShade = b.mode == 'lit'
      imp.drawProbeCar(b.x, b.y, b.z, hx, hy, cam, b.col, len * 0.5, wid * 0.5, hgt * 0.5)
      cfg.t.farShade = t
    end
  end
end
out.layout = 'per paint (white, grey, red, left to right): the real model car, and in front of it two half-size '
  .. 'boxes: left lit (0.13.1), right flat (0.13.0)'
return out
