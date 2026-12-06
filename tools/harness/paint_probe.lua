-- #61 paint probe (2026-12-06; player: "LOD fake car colours don't match the soft bodies, oversaturated"). One chunk
-- for the harness `lua {code}` command. MODE 'place': a real simple_traffic vehicle of a pool config, wearing paint
-- PAINT_X (paints.pick), parked 22 m ahead of the camera, with four LOD 0 model copies (TSStatic, the built .dae)
-- in a row across the view, each with another instanceColor for the same paint:
--   left to right:  [1 raw]  [2 sRGB->linear (c^2.2)]  REAL CAR  [3 linear->sRGB (c^(1/2.2))]  [4 30 pct toward grey]
-- the screenshot after it says which one matches the real car. MODE 'clear' removes everything placed.
-- Changes no mod state: the vehicle is spawned for the probe, not taken from the pool.
local MODE, PAINT_X = '%s', %s
local P = function(n) return package.loaded['hwTraffic/' .. n] end
local out = {}
local G = rawget(_G, '__hwtPaint') or { objs = {}, vid = nil }
rawset(_G, '__hwtPaint', G)
local function clear()
  for _, id in ipairs(G.objs) do
    local o = scenetree.findObjectById(id)
    if o then pcall(function() o:delete() end) end
  end
  G.objs = {}
  -- (2026-12-06 night run: the chase camera sat behind the player's pickup, which hid the REAL car and the toLinear
  -- copy) the player's car is made invisible while the probe stands, and shown again on clear
  if G.hidPlayer then
    local pv = be:getPlayerVehicle(0)
    if pv then pcall(function() pv:setMeshAlpha(1, '', false) end) end
    G.hidPlayer = nil
  end
  if G.vid then
    local v = be:getObjectByID(G.vid)
    if v then pcall(function() v:delete() end) end
    G.vid = nil
  end
end
if MODE == 'clear' then clear(); return { cleared = true } end
clear()
local real, paints, nm = P('real'), P('paints'), P('nearmodels')
if not (real and paints and nm) then return { err = 'mod not loaded' } end
-- a pool config with a built LOD 0 model
local e
for _, x in ipairs(real.pool or {}) do
  if x.nearShape and x.config and not x.trailer then e = x; break end
end
if not e then return { err = 'no pool car with a LOD 0 model yet' } end
-- PAINT_X >= 1: the PAINT_X-th most saturated paint (the night run's three were near-grey and could not show
-- over-saturation); below 1, paints.pick(PAINT_X) as before
local p
if PAINT_X >= 1 then
  local seen, list = {}, {}
  for i = 0, 199 do
    local q = paints.pick(i / 200)
    if q and q.name and not seen[q.name] then
      seen[q.name] = true
      local r = paints.rgb(q)
      list[#list + 1] = { q, math.max(r[1], r[2], r[3]) - math.min(r[1], r[2], r[3]) }
    end
  end
  table.sort(list, function(a, b) return a[2] > b[2] end)
  local k = math.min(#list, math.floor(PAINT_X))
  p = list[k] and list[k][1] or paints.pick(0.5)
  out.satRank, out.paintsSeen = k, #list
else
  p = paints.pick(PAINT_X)
end
do
  local pv = be:getPlayerVehicle(0)
  if pv then G.hidPlayer = pcall(function() pv:setMeshAlpha(0, '', false) end); out.playerHidden = G.hidPlayer end
end
local c = paints.rgb(p)
out.config, out.shape = e.config, e.nearShape
out.paint = { name = p.name, baseColor = p.baseColor, metallic = p.metallic, roughness = p.roughness,
  clearcoat = p.clearcoat }
-- where: 22 m ahead of the camera, on the ground, rear to the camera, side by side.
-- (2026-12-06 night run 2: the row fell across a bridge parapet, an overpass and the road below, and the real car
-- dropped out of view.) The row now stands on the player's own road: the ground is sought from just above the player's
-- height, so a deck above or a road below is not taken, and each spot's height is logged.
-- (night run 3: the camera looked along the bridge parapet, so a row placed by the view fell off the bridge.) The row
-- is placed by the player's car: 14 m ahead of it along its heading, in its lane; the camera is behind it.
local cp, cf = core_camera.getPosition(), core_camera.getForward()
local pvA = be:getPlayerVehicle(0)
if pvA then
  local d = pvA:getDirectionVector(); local pp = pvA:getPosition()
  cf = d; cp = vec3(pp.x - d.x * 8, pp.y - d.y * 8, pp.z)
end
local fx, fy = cf.x, cf.y
local n = math.sqrt(fx * fx + fy * fy); fx, fy = fx / n, fy / n
local rx, ry = fy, -fx                                  -- right of the view
local cx, cy = cp.x + fx * 22, cp.y + fy * 22         -- 14 m ahead of the player's car
local pv0 = be:getPlayerVehicle(0)
local pz = pv0 and pv0:getPosition().z or (cp.z - 1.5)
out.playerZ = pz
local function groundZ(x, y)
  local z = be:getSurfaceHeightBelow(vec3(x, y, pz + 3))
  if not z or z < -1e5 or math.abs(z - pz) > 2.5 then z = pz end
  return z
end
local heading = vec3(fx, fy, 0)                         -- cars point away from the camera, side by side across the road
-- the real car in the middle
local okS, veh = pcall(function()
  local opts = { config = 'vehicles/simple_traffic/' .. e.config .. '.pc', paint = paints.forGame(p),
    pos = vec3(cx, cy, groundZ(cx, cy) + 0.5), rot = quatFromDir(heading, vec3(0, 0, 1)), autoEnterVehicle = false }
  return core_vehicles.spawnNewVehicle('simple_traffic', opts)
end)
if okS and veh then
  G.vid = veh:getID()
  pcall(function() veh:queueLuaCommand('ai.setMode("disabled")') end)
  -- the paint again the way the mod paints a swapped-in car (liveUpdateVehicleColors), as players see it
  pcall(function() core_vehicle_manager.liveUpdateVehicleColors(G.vid, veh, 1, paints.forGame(p)) end)
  out.real = { vid = G.vid }
else
  out.real = { err = tostring(veh) }
end
-- the four model copies, 2.7 m apart along the view's right axis (two each side of the real car)
local function pw(x, k) return math.max(0, math.min(1, x)) ^ k end
local lum = 0.2126 * c[1] + 0.7152 * c[2] + 0.0722 * c[3]
local variants = {
  { 'raw', c[1], c[2], c[3] },
  { 'toLinear', pw(c[1], 2.2), pw(c[2], 2.2), pw(c[3], 2.2) },
  { 'toSrgb', pw(c[1], 1 / 2.2), pw(c[2], 1 / 2.2), pw(c[3], 1 / 2.2) },
  { 'desat30', c[1] + (lum - c[1]) * 0.3, c[2] + (lum - c[2]) * 0.3, c[3] + (lum - c[3]) * 0.3 },
}
local offs = { -5.4, -2.7, 2.7, 5.4 }               -- 2.7 m apart: the row fits on a 3-lane road
local sh = nm.shapes and nm.shapes[e.nearShape]
out.models = {}
for i, v in ipairs(variants) do
  -- side by side along the view's right axis, 2.7 m apart
  local x, y = cx + rx * offs[i], cy + ry * offs[i]
  local ok, err = pcall(function()
    local o = createObject('TSStatic')
    o:setField('shapeName', 0, e.nearShape)
    o:setField('collisionType', 0, 'None')
    o:setField('decalType', 0, 'None')
    o.useInstanceRenderData, o.canSave = true, false
    o:registerObject('')
    scenetree.MissionGroup:addObject(o)
    local z = groundZ(x, y) - (sh and sh.minZ or 0)
    local q = quatFromDir(heading, vec3(0, 0, 1))
    o:setPosRot(x, y, z, q.x, q.y, q.z, q.w)
    o:setField('instanceColor', 0, string.format('%%.3f %%.3f %%.3f 1', v[2], v[3], v[4]))
    o:updateInstanceRenderData()
    G.objs[#G.objs + 1] = o:getID()
  end)
  out.models[i] = { variant = v[1], rgb = { v[2], v[3], v[4] }, ok = ok, err = not ok and tostring(err) or nil,
    z = groundZ(x, y) }
end
out.layout = 'left to right across the view: raw, toLinear, REAL CAR, toSrgb, desat30'
return out
