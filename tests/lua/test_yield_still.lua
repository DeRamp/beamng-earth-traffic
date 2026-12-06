-- Issue #97 (owner, I-405 Bellevue: stopped in a through lane, "cars aren't driving around me"). A model car that
-- should be real but has no slot yields to the player (tiers: yieldTo). The yield held a car in the NEXT lane behind
-- the stopped player as if he were in its own lane; one that could not be swapped (a gap in the game's road graph)
-- stood there for good and its lane queued behind it, the lanes beside him empty. Now a standing player holds back
-- only the cars whose path his body covers.
local corridor = require('hwTraffic/corridor')
local model = require('hwTraffic/model')
local micro = require('hwTraffic/micro')
local cars = require('hwTraffic/cars')

local S = {}

local function setup(playerLat)
  cars.resetIds()
  local cw = T.straightCorridor(8000, 3, {}, { demand = { aadt = 1000 } })
  local cor = corridor.new('ys', 'ys'); corridor.add(cor, cw)
  local W = model.new(cor, { hour = 3, seed = 5 })
  local ms = W.mic[cw.id]
  ms.cars = {}
  local pc = cars.newPinned('player', 4.6)
  micro.addPinned(ms, pc)
  micro.pin(ms, pc, 3000, playerLat or micro.laneLat(cw, 1, 3000), 0, 0)
  local function car(lane, s0)
    local d = cars.newCar(ms.r, false)
    d.s, d.sPrev, d.lane, d.v, d.v0f = s0, s0, lane, 15, 1
    d.lat = micro.laneLat(cw, lane, s0); d.latPrev = d.lat; d.cwId = cw.id; d.lcCool = 30
    d.yieldTo = pc                                     -- wants a slot it cannot get (tiers)
    ms.cars[#ms.cars + 1] = d
    return d
  end
  local env = { centre = { [cw.id] = 3000 }, playerS = {}, noSpawn = true }
  local function run(sec)
    for _ = 1, sec * 5 do
      for _, d in ipairs(ms.cars) do if not d.pinned then d.lcCool = math.max(d.lcCool, 1) end end   -- no lane changes
      micro.step(ms, ms.st or W.st and W.st[cw.id], 0.2, env)
    end
  end
  return cw, ms, pc, car, run
end

function S.next_lane_drives_past_a_standing_player()
  local cw, ms, pc, car, run = setup()
  local beside = car(2, 2900)          -- the lane next to his
  local behind = car(1, 2900)          -- his own lane
  run(40)
  T.ok(beside.s > 3020, string.format('the car in the next lane drove past him: s %.0f', beside.s))
  T.ok(behind.s < pc.s - pc.len, string.format('the car in his lane still holds back: s %.0f', behind.s))
end

function S.player_across_two_lanes_holds_both()
  local cw, ms, pc, car, run = setup((micro.laneLat(T.straightCorridor(8000, 3, {}), 1, 3000)
    + micro.laneLat(T.straightCorridor(8000, 3, {}), 2, 3000)) / 2)
  local beside = car(2, 2900)
  run(40)
  T.ok(beside.s < pc.s - pc.len, string.format('a car in a lane his body covers holds back: s %.0f', beside.s))
end

function S.moving_player_keeps_the_old_yield()
  local cw, ms, pc, car, run = setup()
  pc.v = 5
  local beside = car(2, 2900)
  for _ = 1, 40 * 5 do
    pc.s, pc.v = pc.s + 1, 5          -- crawling on at 5 m/s
    beside.lcCool = 30
    micro.step(ms, ms.st, 0.2, { centre = { [cw.id] = 3000 }, playerS = {}, noSpawn = true })
  end
  T.ok(beside.s < pc.s, string.format('a moving player still holds the next lane back: car %.0f, player %.0f', beside.s, pc.s))
end

return S
