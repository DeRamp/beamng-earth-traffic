-- hwTraffic farlight: light for the far model cars (LOD 2 boxes, impostors.lua). The game's debug drawer, which draws
-- them, is unlit: every face of a box shows the colour it is given, straight to the screen (no sun, no shade side,
-- no shadow, no fog, no exposure). Aidan's 0.13.0 shot (Moscow, sunset, sun ahead, 2026-12-07): a white paint drawn
-- that way showed at 229-234 of 255 while a white lit car 60 m away showed 51-70 on its shade side and ~130 on its
-- roof, so the far cars looked pale, flat and lit from the front. This module lights each face of a box the way the
-- engine lights a car: the paint in linear light times (sky light by how much the face looks up + sun light by how
-- much it faces the sun), back to screen colour; the haze the far cars fade into is lit by the same light.
--
-- The sun: the level's ScatterSky azimuth / elevation (degrees; Torque's angles: azimuth from +Y towards +X), else
-- the time of day (BeamNG: time 0 = noon, 0.5 = midnight). Read every READ_S seconds, not every frame.
-- Light levels: SKY / SUN by sun elevation, fitted to that shot at sunset (top 0.27, shade side 0.046 of a white
-- paint in linear light) and to diag-farlook's real cars by day (tools/harness/farlook_probe.lua, West Coast USA).
-- The sun reading was checked in game: azimuth 71 at 07:12, 276 at 17:36 (compass, +X east).
-- Pure Lua apart from readSun.
local M = {}

M.READ_S = 0.5
M.GAMMA = 2.2
M.SIDE_LOW, M.SIDE_HIGH = 0.20, 0.65  -- share of the sky light a wall gets (a roof all of it): a low sun ahead (Aidan's
                                      -- sunset shot) leaves the walls dark; by day the real cars' walls are nearly as
                                      -- bright as their roofs (diag-farlook 20261207_141303, West Coast)
M.SKY_COL = { 0.88, 0.95, 1.10 }      -- sky light is a little blue (the shade side of a white car in the shot)
M.SUN_LOW = { 1.00, 0.62, 0.38 }      -- sun colour at the horizon ...
M.SUN_HIGH = { 1.00, 0.97, 0.92 }     -- ... and high in the sky
M.HAZE_SUN = 0.35                     -- the haze takes this share of the sun light
M.HAZE_GAIN = 1.8                     -- haze brightness against the sky light (noon: about the old fixed haze)
M.HAZE_LOW = { 0.86, 0.76, 0.68 }     -- the haze a low sun ahead lights warm (the snow at the horizon in the shot)
M.GLOSS = 0.04                        -- clearcoat: every face reflects this much of the sky (dark paints read grey,
                                      -- not black: the dark cars 60 m out in the shot were 20-40, not 4)

local function clamp01(x) return x < 0 and 0 or (x > 1 and 1 or x) end
local function smooth(x) x = clamp01(x); return x * x * (3 - 2 * x) end
local pow = math.pow or function(a, b) return a ^ b end

-- the light state: sun direction (towards the sun), sky and sun light per channel (linear), haze (screen colour)
M.state = { lx = 0, ly = 0, lz = 1, el = 45, az = 180, source = 'none', side = 0.65, sky = { 0.4, 0.4, 0.4 }, sun = { 0.5, 0.5, 0.5 },
  haze = { 0.66, 0.71, 0.78 }, at = nil }

-- Light levels for a sun elevation (degrees). Twilight: the sun light goes at -1 deg, the sky dims to night.
function M.levels(el)
  local day = smooth((el + 4) / 8)        -- 0 below -4 deg, 1 above +4 deg
  local hi = smooth(el / 35)              -- low sun -> high sun
  local up = smooth((el + 1) / 4)         -- the sun itself above the horizon
  -- day levels from diag-farlook 20261207_141303 (a white car's walls 220-230 of 255 at 32 deg, ~145-190 at 14 deg)
  local sky = 0.06 + 0.19 * day + 0.75 * hi
  local sun = (0.35 * day + 0.45 * hi) * up
  local side = M.SIDE_LOW + (M.SIDE_HIGH - M.SIDE_LOW) * smooth((el - 3) / 12)
  return sky, sun, side
end

-- Sets the state from a sun azimuth and elevation (degrees) and the haze colour (screen colour, 0..1).
function M.set(az, el, hazeRgb, source)
  local s = M.state
  local a, e = math.rad(az or 180), math.rad(el or 45)
  s.lx, s.ly, s.lz = math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e)
  s.az, s.el, s.source = az, el, source or s.source
  local sky, sun, side = M.levels(el or 45)
  s.side = side
  local w = smooth((el or 45) / 20)
  for i = 1, 3 do
    s.sky[i] = sky * M.SKY_COL[i]
    s.sun[i] = sun * (M.SUN_LOW[i] + (M.SUN_HIGH[i] - M.SUN_LOW[i]) * w)
  end
  local hz = hazeRgb or { 0.66, 0.71, 0.78 }
  for i = 1, 3 do
    local hzi = M.HAZE_LOW[i] + (hz[i] - M.HAZE_LOW[i]) * w
    local lin = pow(hzi, M.GAMMA) * (s.sky[i] + s.sun[i] * M.HAZE_SUN) * M.HAZE_GAIN
    s.haze[i] = pow(clamp01(lin), 1 / M.GAMMA)
  end
  return s
end

-- GE only: the sun from the level's sky, else from the time of day. Returns az, el, source.
function M.readSun()
  local az, el, src
  pcall(function()
    local names = scenetree.findClassObjects('ScatterSky')
    local o = names and names[1] and scenetree.findObject(names[1])
    if o then
      local a, e = tonumber(o:getField('azimuth', '')), tonumber(o:getField('elevation', ''))
      if a and e then az, el, src = a, e, 'sky' end
    end
  end)
  if not el then
    pcall(function()
      local t = core_environment.getTimeOfDay()
      local tt = tonumber(t.time) or 0
      el = 62 * math.cos(2 * math.pi * tt) - 6     -- noon 56 deg, sunset near time 0.23, night below
      local ao = tonumber(t.azimuthOverride)
      az = ao and math.deg(ao) or (180 + 360 * tt)
      src = 'time'
    end)
  end
  return az, el, src
end

-- Called once a frame by impostors.update; reads the sun every READ_S seconds.
function M.update(now, hazeRgb)
  local s = M.state
  if s.at and now and now - s.at < M.READ_S and s.at <= now then return s end
  s.at = now or 0
  local az, el, src = M.readSun()
  if el then M.set(az, el, hazeRgb, src) else M.set(s.az, s.el, hazeRgb, 'none') end
  return s
end

-- The screen colour of one face of a car: paint rgb (screen colour 0..1), dark (cabin glass etc., 1 = paint), face
-- normal (nx, ny, nz; unit), haze share h (0..1). Written into dst.
function M.face(dst, rgb, dark, nx, ny, nz, h)
  local s = M.state
  local up = nz > 0 and nz or 0
  local sd = s.side or M.SIDE_HIGH
  local amb = sd + (1 - sd) * up
  local dl = nx * s.lx + ny * s.ly + nz * s.lz
  if dl < 0 then dl = 0 end
  for i = 1, 3 do
    local lin = pow(clamp01((rgb[i] or 0) * dark), M.GAMMA) * (s.sky[i] * amb + s.sun[i] * dl) + M.GLOSS * s.sky[i] * amb
    local c = pow(clamp01(lin), 1 / M.GAMMA)
    dst[i] = c * (1 - h) + s.haze[i] * h
  end
  dst[4] = 1
  return dst
end

-- Mix of face colours by weight (screen colours), into dst.
function M.mix(dst, a, wa, b, wb, c, wc)
  local t = wa + wb + wc
  if t <= 0 then wa, t = 1, 1 end
  for i = 1, 3 do dst[i] = (a[i] * wa + b[i] * wb + c[i] * wc) / t end
  dst[4] = 1
  return dst
end

return M
