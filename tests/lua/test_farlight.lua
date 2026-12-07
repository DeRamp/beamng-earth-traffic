-- Far model cars lit like the real ones (Aidan 2026-12-07, 0.13.0 at sunset: "do you notice how different the far lod
-- models look?"). The debug drawer is unlit: a white paint showed 229-234 of 255 on every face while the lit white
-- cars nearby showed ~60 on their shade side and ~130 on the roof (his screenshot). farlight lights each face.
local S = {}

local function srgb255(c) return math.floor(c * 255 + 0.5) end

function S.sunset_white_matches_the_shot()
  local fl = require('hwTraffic/farlight')
  -- sun ahead of the camera, 3 deg up (Moscow, 16:18, December): camera looks +Y, the sun is +Y too
  fl.set(0, 3, { 0.66, 0.71, 0.78 }, 'test')
  local white = { 0.92, 0.92, 0.91 }
  local roof = fl.face({}, white, 1, 0, 0, 1, 0)
  local shade = fl.face({}, white, 1, 0, -1, 0, 0)     -- the rear, facing the camera and away from the sun
  local lit = fl.face({}, white, 1, 0, 1, 0, 0)        -- the front, facing the sun
  local r, s, l = srgb255(roof[2]), srgb255(shade[2]), srgb255(lit[2])
  print(string.format('      sunset white: roof %d, shade side %d, sun side %d (shot: roof ~130, shade 51-70)', r, s, l))
  T.ok(r >= 105 and r <= 155, 'roof near the shot (~130): ' .. r)
  T.ok(s >= 40 and s <= 80, 'shade side near the shot (51-70): ' .. s)
  T.ok(l > r, 'the face towards a low sun is the brightest')
  T.ok(shade[3] > shade[1], 'shade is lit by the blue sky')
end

function S.noon_is_brighter_and_black_stays_dark()
  local fl = require('hwTraffic/farlight')
  fl.set(180, 55, { 0.66, 0.71, 0.78 }, 'test')
  local roof = fl.face({}, { 0.92, 0.92, 0.91 }, 1, 0, 0, 1, 0)
  T.ok(roof[1] > 0.85, string.format('noon white roof is near white: %.2f', roof[1]))
  local blk = fl.face({}, { 0.03, 0.03, 0.03 }, 1, 0, 0, 1, 0)
  T.ok(blk[1] < 0.25 and blk[1] < roof[1] * 0.25, string.format('black paint stays dark (clearcoat sky only): %.3f', blk[1]))
  local sh = fl.face({}, { 0.92, 0.92, 0.91 }, 1, 0, 1, 0, 0)   -- side away from a south sun
  T.ok(sh[1] < roof[1] - 0.08, string.format('the shade side is darker than the roof (%.2f vs %.2f)', sh[1], roof[1]))
end

-- diag-farlook 20261207_141303 (West Coast, 17:36, sun 32 deg up behind the camera): a real white car's walls were
-- 220-230 of 255; the first lit boxes had them at ~90
function S.day_walls_bright_like_real_cars()
  local fl = require('hwTraffic/farlight')
  fl.set(276, 32.5, { 0.66, 0.71, 0.78 }, 'test')
  local wall = fl.face({}, { 0.92, 0.92, 0.91 }, 1, 0, 1, 0, 0)   -- a wall facing north, the sun in the west
  local v = srgb255(wall[2])
  print('      day white wall (no direct sun): ' .. v .. ' (real car 220-230)')
  T.ok(v >= 195 and v <= 245, 'day wall near the real car: ' .. v)
end

function S.haze_is_lit_too()
  local fl = require('hwTraffic/farlight')
  fl.set(0, 3, { 0.66, 0.71, 0.78 }, 'test')
  local dusk = fl.state.haze[2]
  fl.set(180, 55, { 0.66, 0.71, 0.78 }, 'test')
  local noon = fl.state.haze[2]
  T.ok(dusk < noon, string.format('the haze dims at sunset (%.2f vs %.2f at noon)', dusk, noon))
  local c = fl.face({}, { 0.03, 0.03, 0.03 }, 1, 0, 0, 1, 1)
  T.ok(math.abs(c[2] - noon) < 1e-6, 'full haze is the haze colour')
end

function S.night_sun_gone()
  local fl = require('hwTraffic/farlight')
  local sky, sun = fl.levels(-10)
  T.ok(sun == 0 and sky < 0.1, 'no sun light below the horizon')
end

-- the drawn boxes: lit faces differ (roof vs side), and no box is drawn in a near-white flat colour at sunset
function S.impostor_boxes_are_lit()
  local config = require('hwTraffic/config')
  local corridor = require('hwTraffic/corridor')
  local model = require('hwTraffic/model')
  local world = require('hwTraffic/world')
  local impostors = require('hwTraffic/impostors')
  local fl = require('hwTraffic/farlight')
  config.v.cell_m = 200
  config.t.viewCull = false
  local cw = T.straightCorridor(20000, 2, {}, { demand = { aadt = 60000 } })
  local cor = corridor.new('fl', 'fl'); corridor.add(cor, cw)
  local W = model.new(cor, { hour = 16, seed = 5 })
  model.warmStart(W, 0.5)
  local box = world.drawBox
  local cols = {}
  world.drawBox = function(_, _, _, _, _, _, _, _, c) cols[#cols + 1] = { c[1], c[2], c[3] } end
  local read = fl.readSun
  fl.readSun = function() return 90, 3, 'test' end   -- low sun along +X, ahead of the camera
  fl.state.at = nil
  local cam = { x = 5000, y = 0, z = 6, fx = 1, fy = 0, fz = 0, cosHalfFov = 0.6 }
  impostors.update(W, cam, nil, false, {}, 1)
  local litN, maxLit = #cols, 0
  for _, c in ipairs(cols) do maxLit = math.max(maxLit, c[1], c[2], c[3]) end
  config.t.farShade = false
  cols = {}
  impostors.update(W, cam, nil, false, {}, 1.03)
  local flatMax = 0
  for _, c in ipairs(cols) do flatMax = math.max(flatMax, c[1], c[2], c[3]) end
  config.t.farShade = true
  world.drawBox, fl.readSun = box, read
  print(string.format('      %d lit draws, brightest %.2f; unlit (0.13.0) brightest %.2f', litN, maxLit, flatMax))
  T.ok(litN > 0, 'boxes drawn')
  T.ok(maxLit < 0.75, 'no far box near white at sunset with the sun ahead')
  T.ok(flatMax > 0.8, 'control: the unlit look had near-white boxes')
end

-- the harness probe's draw (farlook_probe.lua): five boxes lit (body, end, top, cabin, roof), two flat
function S.probe_car_draws()
  local config = require('hwTraffic/config')
  local world = require('hwTraffic/world')
  local impostors = require('hwTraffic/impostors')
  local box, n = world.drawBox, 0
  world.drawBox = function() n = n + 1 end
  local cam = { x = 0, y = -25, z = 2 }
  config.t.farShade = true
  T.ok(impostors.drawProbeCar(0, 0, 0, 0.6, 0.8, cam, { 0.9, 0.9, 0.9 }, 2.3, 0.9, 0.7) == 5 and n == 5, 'lit: 5 boxes')
  n = 0
  config.t.farShade = false
  T.ok(impostors.drawProbeCar(0, 0, 0, 0.6, 0.8, cam, { 0.9, 0.9, 0.9 }, 2.3, 0.9, 0.7) == 2 and n == 2, 'flat: 2 boxes')
  config.t.farShade = true
  world.drawBox = box
end

return S
