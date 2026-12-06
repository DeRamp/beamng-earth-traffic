-- Smooth model-car motion and tilt (owner 2026-12-06: "the LOD models still move in a choppy way, they arent butter
-- smooth ... fix them not being perfectly level by using the terrain underneath them to adjust their angle").
-- Each smoothness check also runs the 0.11.0 code (sample / poseLinear) as a control: the test must see the chop
-- there, or it proves nothing.
local config = require('hwTraffic/config')
local geo = require('hwTraffic/geo')
local micro = require('hwTraffic/micro')
local ground = require('hwTraffic/ground')
local corridor = require('hwTraffic/corridor')
local model = require('hwTraffic/model')
local cars = require('hwTraffic/cars')

local S = {}

-- a 1 km radius curve simplified like the packs (1 m tolerance): ~89 m chords, 5.1 degrees at each corner
local function curveLine()
  local R, L = 1000, 89
  local pts = {}
  for i = 0, 12 do
    local a = i * L / R
    pts[#pts + 1] = { R * math.sin(a), R - R * math.cos(a), 0 }
  end
  return geo.polyline(pts)
end

-- step along s in 0.05 m, lane 3.7 m right of the line: the largest move per step and heading change per step
local function sweep(sampler, p, off)
  local ds = 0.05
  local px, py, ph
  local worstMove, worstTurn = 0, 0
  for s = 60, p.length - 60, ds do
    local x, y, _, dx, dy = sampler(p, s, off)
    local h = math.atan2(dy, dx)
    if px then
      worstMove = math.max(worstMove, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
      local dh = math.abs(h - ph); if dh > math.pi then dh = 2 * math.pi - dh end
      worstTurn = math.max(worstTurn, dh)
    end
    px, py, ph = x, y, h
  end
  return worstMove, worstTurn, ds
end

function S.line_corners_are_rounded_for_drawn_cars()
  local p = curveLine()
  for _, off in ipairs({ -3.7, 0, 3.7 }) do
    local mOld, tOld, ds = sweep(geo.sample, p, off)
    local mNew, tNew = sweep(geo.sampleSmooth, p, off)
    -- control: the sharp line jumps (a car 3.7 m off moves ~0.33 m in one 5 cm step) and snaps 5 degrees
    if off ~= 0 then T.ok(mOld > 0.2, string.format('control: sharp corners jump (off %.1f: %.3f m)', off, mOld)) end
    T.ok(tOld > 0.08, string.format('control: sharp corners snap the heading (%.3f rad)', tOld))
    -- rounded: never more than the step itself (plus the lane offset's own stretch round the bend) ...
    T.ok(mNew < ds * 1.05, string.format('off %.1f: drawn car jumps %.4f m in a %.2f m step', off, mNew, ds))
    -- ... and the heading turns over metres, not at once (5.1 degrees over >= 2 x 5.6 m: ~0.0005 rad per 5 cm)
    T.ok(tNew < 0.002, string.format('off %.1f: heading turns %.4f rad in one step', off, tNew))
  end
end

function S.rounded_corner_keeps_cars_on_their_lane()
  local p = curveLine()
  local worst = 0
  for s = 60, p.length - 60, 0.25 do
    local x, y = geo.sampleSmooth(p, s, 3.7)
    local _, lat = geo.project(p, x, y, s)
    worst = math.max(worst, math.abs(lat - 3.7))
  end
  T.ok(worst <= geo.FILLET_CUT_M + 0.02, string.format('lane offset off by %.3f m at worst', worst))
  -- a short segment or a sharp corner gets a shorter fillet, never one past half a segment
  local q = geo.polyline({ { 0, 0, 0 }, { 10, 0, 0 }, { 14, 3, 0 }, { 30, 3, 0 } })
  for s = 0, q.length, 0.1 do
    local x, y = geo.sampleSmooth(q, s, 0)
    T.ok(x == x and y == y, 'no NaN on a short sharp line')
  end
  T.ok(select(1, geo.fillet(q, 2)) <= 0.4 * 5 + 1e-9, 'fillet within 40 % of the short segment')
end

-- a real model run on a straight road: per-frame drawn speed (60 fps between the 5 Hz steps), every car
local function run(smooth)
  local was = config.t.smoothMotion
  config.t.smoothMotion = smooth
  cars.resetIds()
  config.v.cell_m = 200
  local cw = T.straightCorridor(8000, 3, {}, { demand = { aadt = 150000 } })
  local cor = corridor.new('test', 'test')
  corridor.add(cor, cw)
  local W = model.new(cor, { hour = 17, seed = 5 })
  model.warmStart(W, 0.5)
  local ms = W.mic.test
  local env = { centre = { test = 3000 }, playerS = { test = 3000 }, playerCw = 'test' }
  local fdt = 1 / 60
  local last = {}           -- car -> { s, lat, v, vl }
  local worstDv, worstDl, back, laneChanges = 0, 0, 0, 0
  for f = 1, 60 * 40 do
    model.update(W, fdt, env)
    for _, d in ipairs(ms.cars) do
      if not d.pinned then
        local _, _, _, _, _, s, lat = micro.pose(ms, d, W.alpha)
        local L = last[d]
        -- (a car moved by separate() this step is drawn standing for the step: not motion to judge)
        if L and d.sPrev ~= d.s then
          local v, vl = (s - L.s) / fdt, (lat - L.lat) / fdt
          if v < -1e-6 then back = back + 1 end
          if L.v and L.ok then
            worstDv = math.max(worstDv, math.abs(v - L.v))
            if d.lcT then worstDl = math.max(worstDl, math.abs(vl - L.vl)) end
          end
          last[d] = { s = s, lat = lat, v = v, vl = vl, ok = true }
        else
          last[d] = { s = s, lat = lat }
        end
        if d.lcT then laneChanges = laneChanges + 1 end
      end
    end
  end
  config.t.smoothMotion = was
  return worstDv, worstDl, back, laneChanges
end

function S.drawn_speed_has_no_step_at_model_steps()
  local dvOld, dlOld = run(false)
  local dv, dl, back, lc = run(true)
  T.ok(lc > 0, 'some lane changes to judge')
  print(string.format('      per-frame speed change: old %.3f m/s, smooth %.3f m/s; lateral rate change old %.3f, smooth %.3f',
    dvOld, dv, dlOld, dl))
  -- control: straight lines between steps change speed by a x 0.2 s at a step (IDM: several m/s^2 -> > 0.3 m/s)
  T.ok(dvOld > 0.3, string.format('control: the old drawing changes speed by %.3f m/s in a frame', dvOld))
  -- smooth: at most the hardest braking (9 m/s^2) over one 60 fps frame, plus rounding
  T.ok(dv < 9 / 60 + 0.02, string.format('speed changes %.3f m/s in one frame', dv))
  T.ok(dl < dlOld, string.format('lateral rate steps %.3f vs %.3f before', dl, dlOld))
  T.ok(dl < 0.05, string.format('lateral rate changes %.3f m/s in one frame', dl))
  T.eq(back, 0, 'never drawn going backwards')
end

function S.braking_to_a_stop_never_draws_backwards()
  local p = geo.polyline({ { 0, 0, 0 }, { 1000, 0, 0 } })
  local ms = { cw = { id = 'x', line = p, ramps = {} } }
  -- inconsistent on purpose (separate() or a clamp): 12 m/s down to 0 over a 0.3 m step
  local d = { s = 100.3, sPrev = 100, v = 0, vPrev = 12, lat = 0, latPrev = 0, latV = 0, latVPrev = 0, len = 4 }
  local prev = -math.huge
  for i = 0, 100 do
    local _, _, _, _, _, s = micro.pose(ms, d, i / 100)
    T.ok(s >= prev - 1e-9, 'monotone at alpha ' .. i / 100)
    prev = s
  end
  T.near(prev, 100.3 - 2, 1e-9, 'ends where the step ended')
end

-- tilt -----------------------------------------------------------------------------------------------------------

local function slopedProfile(grade)
  local p = geo.polyline({ { 0, 0, 0 }, { 2000, 0, 0 } })
  local cw = { id = 'tilt', line = p }
  local prof = { line = p, z = {}, est = {}, t = {} }
  for i = 0, 200 do prof.z[i] = i * ground.STEP * grade end
  ground.prof[cw.id] = prof
  return cw
end

function S.pitch_follows_the_grade_at_any_frame_rate()
  local cw = slopedProfile(0.06)
  local results = {}
  for _, fps in ipairs({ 30, 144 }) do
    local car = { id = 1, len = 4.6, s = 500 }
    local now = 0
    -- start level (as if it had come off a flat stretch), then 0.6 s on the grade
    car.gp, car.gr, car.tiltT = 0, 0, 0
    local gp
    for _ = 1, math.floor(0.6 * fps) do
      now = now + 1 / fps
      gp = ground.carTilt(cw, car, 500, 0, 30, 1, 0, 500, false, now)
    end
    results[fps] = gp
    T.near(gp, 0.06, 0.003, fps .. ' fps: pitch reaches the grade')
  end
  T.near(results[30], results[144], 0.002, 'same easing at 30 and 144 fps')
  ground.prof[cw.id] = nil
end

function S.tilt_off_draws_level()
  local cw = slopedProfile(0.06)
  local was = config.t.modelTilt
  config.t.modelTilt = false
  local gp, gr = ground.carTilt(cw, { id = 2, len = 4.6, s = 500 }, 500, 0, 30, 1, 0, 500, true, 1)
  T.eq(gp, 0, 'no pitch'); T.eq(gr, 0, 'no roll')
  config.t.modelTilt = was
  ground.prof[cw.id] = nil
end

function S.roll_from_the_side_rays_and_bad_rays_kept_out()
  local world = require('hwTraffic/world')
  local cw = slopedProfile(0)
  local was = world.groundZ
  -- banked 5 % to the right... (heading +x: right of travel is -y), so z rises with -y
  world.groundZ = function(x, y) return -0.05 * y end
  local car = { id = 3, len = 4.6, s = 500 }
  local gr
  for i = 1, 90 do gr = select(2, ground.carTilt(cw, car, 500, 0, 0, 1, 0, 500, i % 20 == 1, i / 60)) end
  T.near(gr, 0.05, 0.004, 'roll eases to the bank')
  -- a kerb / bridge edge: one side ray far off the car's height is not used
  world.groundZ = function(x, y) return y < 0 and 3 or 0 end
  for i = 91, 180 do gr = select(2, ground.carTilt(cw, car, 500, 0, 0, 1, 0, 500, i % 20 == 1, i / 60)) end
  T.near(gr, 0.05, 0.004, 'a ray off the band keeps the last roll')
  world.groundZ = was
  ground.prof[cw.id] = nil
end

function S.frame_is_square_and_level_when_flat()
  local fx, fy, fz, rx, ry, rz, ux, uy, uz = ground.frame(0.6, -0.8, 0, 0)
  T.near(fx, 0.6, 1e-12, 'F'); T.near(fy, -0.8, 1e-12, 'F'); T.near(fz, 0, 1e-12, 'F')
  T.near(rx, -0.8, 1e-12, 'R'); T.near(ry, -0.6, 1e-12, 'R'); T.near(rz, 0, 1e-12, 'R')
  T.near(ux, 0, 1e-12, 'U'); T.near(uy, 0, 1e-12, 'U'); T.near(uz, 1, 1e-12, 'U')
  fx, fy, fz, rx, ry, rz, ux, uy, uz = ground.frame(0.6, -0.8, 0.07, -0.04)
  T.near(fx * ux + fy * uy + fz * uz, 0, 1e-12, 'F . U')
  T.near(rx * ux + ry * uy + rz * uz, 0, 1e-12, 'R . U')
  T.near(fx * rx + fy * ry + fz * rz, 0, 1e-12, 'F . R')
  T.near(ux * ux + uy * uy + uz * uz, 1, 1e-12, '|U|')
  T.ok(fz > 0, 'nose up on a climb'); T.ok(rz < 0, 'right side down when it falls to the right')
end

-- the model's four bottom corners land on the ground under them: a tilted box sits on the grade, wheels down
function S.tilted_model_sits_on_the_slope()
  local nm = require('hwTraffic/nearmodels')
  local sh = { cx = 0.05, cy = -0.1, minZ = -0.02, len = 4.6, width = 1.8 }
  local gp, gr = 0.06, 0.03
  local dx, dy = 0.6, 0.8
  local x, y, z = 100, 50, 10
  local f1, f2, f3, _, _, _, u1, u2, u3 = ground.frame(dx, dy, gp, gr)
  for _, flip in ipairs({ false, true }) do
    local ox, oy, oz, yx, yy, yz, xx, xy, xz, ux, uy, uz = nm.place3(sh, x, y, z, f1, f2, f3, u1, u2, u3, 1, flip)
    -- level: the same origin as place()
    local lx, ly, lz = nm.place3(sh, x, y, z, dx, dy, 0, 0, 0, 1, 1, flip)
    local px, py, pz = nm.place(sh, x, y, z, dx, dy, 1, flip)
    T.near(lx, px, 1e-9, 'level x as place()'); T.near(ly, py, 1e-9, 'level y'); T.near(lz, pz, 1e-9, 'level z')
    for _, c in ipairs({ { 0.9, 2.3 }, { -0.9, 2.3 }, { 0.9, -2.3 }, { -0.9, -2.3 } }) do
      local mx, my = sh.cx + c[1], sh.cy + c[2]
      local wx = ox + mx * xx + my * yx + sh.minZ * ux
      local wy = oy + mx * xy + my * yy + sh.minZ * uy
      local wz = oz + mx * xz + my * yz + sh.minZ * uz
      -- the ground plane through (x, y, z): rises gp per m along (dx, dy), gr per m to its right (dy, -dx)
      local along = (wx - x) * dx + (wy - y) * dy
      local right = (wx - x) * dy - (wy - y) * dx
      T.near(wz, z + gp * along + gr * right, 0.01, string.format('corner %.1f, %.1f on the ground (flip %s)', c[1], c[2],
        tostring(flip)))
    end
    -- the lamps go through the same transform
    local it = { ox = ox, oy = oy, oz = oz, lsy = 1, ax = { xx, xy, xz, yx, yy, yz, ux, uy, uz } }
    local wx, wy, wz = nm.lampAt(it, { sh.cx, sh.cy, sh.minZ })
    T.near(wx, x, 1e-9, 'box centre x'); T.near(wy, y, 1e-9, 'box centre y'); T.near(wz, z, 1e-9, 'box centre z')
  end
end

return S
