-- #103 (owner 2026-12-06, I-405 stop and go: "some models can pass through each other", an SUV half across a pickup).
-- A car changing lane left the lane list it came from at once, so the car behind it there no longer followed it and
-- drove through it while it was still mostly in that lane (a change at a crawl takes long since #100).
local corridor = require('hwTraffic/corridor')
local model = require('hwTraffic/model')
local micro = require('hwTraffic/micro')
local cars = require('hwTraffic/cars')

local S = {}

function S.car_behind_follows_a_car_still_leaving_its_lane()
  cars.resetIds()
  local cw = T.straightCorridor(8000, 3, {}, { demand = { aadt = 1000 } })
  local cor = corridor.new('lo', 'lo'); corridor.add(cor, cw)
  local W = model.new(cor, { hour = 3, seed = 5 })
  local ms = W.mic[cw.id]
  ms.cars = {}
  local env = { centre = { [cw.id] = 3000 }, playerS = {}, noSpawn = true }
  local function car(lane, s0, v)
    local d = cars.newCar(ms.r, false)
    d.s, d.sPrev, d.lane, d.v, d.v0f = s0, s0, lane, v, 1
    d.lat = micro.laneLat(cw, lane, s0); d.latPrev = d.lat; d.cwId = cw.id; d.lcCool = 30
    ms.cars[#ms.cars + 1] = d
    return d
  end
  -- a jam in lane 2 the changer creeps into; the changer pulls out of lane 1 at a crawl; a car behind it in lane 1
  for k = 0, 8 do car(2, 3020 + k * 7, 0).v0f = 0.05 end
  local a = car(1, 3000, 1.0)
  a.v0f = 0.05
  a.lcPrevLane, a.lane, a.lcFrom, a.lcT, a.lcDir, a.lcAt = 1, 2, a.lat, 0, -1, 0
  local b = car(1, 2985, 8)
  local worst = 0
  for _ = 1, 150 do
    micro.step(ms, ms.st or W.st and W.st[cw.id], 0.2, env)
    for _, d in ipairs(ms.cars) do d.lcCool = 30 end
    local along = math.abs((a.s - a.len / 2) - (b.s - b.len / 2)) < (a.len + b.len) / 2
    local across = math.abs(a.lat - b.lat) < ((a.width or 1.9) + (b.width or 1.9)) / 2
    if along and across then worst = worst + 1 end
  end
  T.ok(worst == 0, 'frames with the car behind inside the changer: ' .. worst)
end

return S
