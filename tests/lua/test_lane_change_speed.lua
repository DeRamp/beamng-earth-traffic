-- Owner 2026-12-06: "cars should only be able to merge when they have enough forward speed, they awkwardly slide
-- sideways". A lane change used a fixed 4 s lateral profile whatever the speed: a car at walking pace crossed a lane
-- at up to 1.4 m/s sideways. Now the sideways speed is at most config.v.lcMaxSlope x the forward speed.
local corridor = require('hwTraffic/corridor')
local model = require('hwTraffic/model')
local micro = require('hwTraffic/micro')
local cars = require('hwTraffic/cars')
local config = require('hwTraffic/config')

local S = {}

local function setup()
  cars.resetIds()
  local cw = T.straightCorridor(8000, 3, {}, { demand = { aadt = 1000 } })
  local cor = corridor.new('lc', 'lc'); corridor.add(cor, cw)
  local W = model.new(cor, { hour = 3, seed = 5 })
  local ms = W.mic[cw.id]
  ms.cars = {}
  local env = { centre = { [cw.id] = 3000 }, playerS = {}, noSpawn = true }
  local function step() micro.step(ms, ms.st or W.st and W.st[cw.id], 0.2, env) end
  local function car(lane, s0, v)
    local d = cars.newCar(ms.r, false)
    d.s, d.sPrev, d.lane, d.v, d.v0f = s0, s0, lane, v, 1
    d.lat = micro.laneLat(cw, lane, s0); d.latPrev = d.lat; d.cwId = cw.id; d.lcCool = 30
    ms.cars[#ms.cars + 1] = d
    return d
  end
  return cw, ms, car, step
end

-- a car told to change lane at a crawl moves over no faster than its forward speed allows
local function changeAt(v0)
  local cw, ms, car, step = setup()
  local d = car(1, 3000, v0)
  d.lane, d.lcFrom, d.lcT, d.lcDir = 2, d.lat, 0, -1
  local worst, t = 0, 0
  while d.lcT and t < 60 do
    local lat0, s0 = d.lat, d.s
    step(); t = t + 0.2
    local ds = d.s - s0
    if ds > 1e-3 then worst = math.max(worst, math.abs(d.lat - lat0) / ds)
    elseif math.abs(d.lat - lat0) > 1e-6 then worst = math.huge end
    d.lcCool = 30
  end
  return worst, t, d, cw
end

function S.slow_car_turns_into_the_lane()
  local worst, t, d, cw = changeAt(1.5)
  -- (a fixed bound, about 30 degrees at a crawl, not the setting itself: 0.38 at 1.5 m/s, 0.7+ at a crawl before)
  T.ok(worst <= 0.58, string.format('sideways per metre forward %.3f <= 0.58', worst))
  T.ok(math.abs(d.lat - micro.laneLat(cw, 2, d.s)) < 0.05, string.format('and it got there (%.1f s)', t))
end

function S.walking_pace_never_slides()
  local worst = changeAt(0.3)
  T.ok(worst <= 0.58, string.format('at 0.3 m/s: sideways per metre forward %.3f <= 0.58', worst))
end

function S.highway_speed_change_keeps_its_time()
  local _, t = changeAt(28)
  T.ok(t <= config.v.laneChangeDur_s + 0.3, string.format('at 28 m/s the change takes %.1f s', t))
end

return S
