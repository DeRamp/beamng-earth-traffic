-- The player's own cars are never traffic (2026-12-09, Aidan: with several cars of his own spawned and switching
-- between them, one went missing, new spawns did not work, and turning the mod off left him in a game taxi).
-- The mod uses only cars it spawned or the game's traffic spawned; a car he has driven is never taken, parked or
-- deleted, and a pool car he ends up in for good becomes his.
local E = require('engine_stub')
local real = require('hwTraffic/real')
local worldtraffic = require('hwTraffic/worldtraffic')

local S = {}

local function fresh()
  real.pool, real.byVid, real.byTrailer, real.playerCars = {}, {}, {}, {}
  real.ownPlayerVid, real.playerVid, real.guardSince, real.guardT, real.gameTaken = nil, nil, nil, nil, false
  for _, id in ipairs(gameplay_traffic.getTrafficList()) do gameplay_traffic.removeTraffic(id) end
  for k in pairs(gameplay_traffic.getTrafficList()) do gameplay_traffic.getTrafficList()[k] = nil end
end

local function car(model)
  local v = E.newVehicle(vec3(0, 0, 0), vec3(0, 1, 0), 0)
  v.model = model or 'bastion'
  return v
end

local function step(frames)
  for _ = 1, frames or 1 do E.frame = E.frame + 1; real.guardPlayer() end
end

function S.takeover_never_takes_a_car_he_has_driven()
  fresh()
  local a, b = car('etk800'), car('covet')
  E.player = a; step()
  E.player = b; step()           -- switched to his second car: his first one is still his
  gameplay_traffic.insertTraffic(a.id)   -- however his car got into the game's traffic list
  E.spawnTraffic(3)
  local n = real.takeover()
  T.eq(n, 3, 'the three traffic cars only')
  T.eq(real.byVid[a.id], nil, 'his first car is not in the pool')
  T.eq(real.byVid[b.id], nil, 'the car he sits in is not in the pool')
  T.ok(a.active and E.vehicles[a.id] ~= nil, 'his first car is untouched')
  -- the late takeover (watchdog) skips it too
  real.watchT = nil
  step()
  T.eq(real.byVid[a.id], nil, 'still not taken after the watchdog')
end

function S.switch_hook_marks_his_cars()
  fresh()
  local a, b = car(), car()
  real.onVehicleSwitched(a.id, b.id)
  T.ok(real.isPlayerCar(a.id) and real.isPlayerCar(b.id), 'both cars of a switch are his')
  local p = car('simple_traffic')
  local e = real.adopt(p.id, { variant = 'sedan' })
  real.onVehicleSwitched(b.id, p.id)
  T.ok(not real.isPlayerCar(p.id), 'a pool car he switches into is not marked his by the hook')
  T.eq(real.byVid[p.id], e, 'still in the pool (guardPlayer puts him back)')
  T.eq(p.playerUsable, false, 'pool cars are not player-usable (switching skips them)')
end

function S.put_back_into_his_car_else_the_pool_car_is_his()
  fresh()
  local own, pool = car('etk800'), car('simple_traffic')
  E.player = own; step()
  local e = real.adopt(pool.id, { variant = 'sedan' })
  -- Tab into a pool car: put back into his own
  E.player = pool; step()
  T.eq(E.player, own, 'put back into his own car')
  T.eq(real.byVid[pool.id], e, 'the pool car stays in the pool')
  -- the switch does not take: after GUARD_GIVEUP_S the pool car is his
  local savedEnter = be.enterVehicle
  be.enterVehicle = function() end
  local ok, err = pcall(function()
    E.player = pool
    step(math.ceil((real.GUARD_GIVEUP_S + 0.5) / E.dt))
    T.eq(real.byVid[pool.id], nil, 'given to him: out of the pool')
    T.ok(real.isPlayerCar(pool.id), 'his from now on')
    T.ok(pool.active, 'switched on')
    T.eq(pool.playerUsable, true, 'player-usable again')
    T.eq(#real.pool, 0, 'not in the pool list')
  end)
  be.enterVehicle = savedEnter
  if not ok then error(err, 0) end
end

function S.own_car_gone_the_pool_car_is_his_at_once()
  fresh()
  local own, pool = car('etk800'), car('simple_traffic')
  E.player = own; step()
  real.adopt(pool.id, { variant = 'sedan' })
  own:delete(); real.vehicleDestroyed(own.id)
  E.player = pool; step()
  T.eq(real.byVid[pool.id], nil, 'his car is gone: the pool car he is in is his')
  T.ok(pool.active, 'switched on (a parked pool car is off: "unable to spawn")')
end

function S.replaced_from_the_vehicle_menu_is_his()
  fresh()
  local own, pool = car('etk800'), car('simple_traffic')
  E.player = own; step()
  real.adopt(pool.id, { variant = 'sedan' })
  -- he ended up in the pool car and spawned a car with "replace": same object, another model
  pool.model = 'pickup'
  real.onVehicleSpawned(pool.id)
  T.eq(real.byVid[pool.id], nil, 'the replaced car is out of the pool')
  T.ok(real.isPlayerCar(pool.id), 'and his')
  -- a reload of our own car (same model) keeps it in the pool
  local p2 = car('simple_traffic')
  local e2 = real.adopt(p2.id, { variant = 'sedan' })
  real.onVehicleSpawned(p2.id)
  T.eq(real.byVid[p2.id], e2, 'same model reloaded: still ours')
end

function S.park_and_remove_never_touch_the_car_he_is_in()
  fresh()
  local own, pool = car('etk800'), car('simple_traffic')
  E.player = own; step()
  local e = real.adopt(pool.id, { variant = 'sedan' })
  pool.pos = vec3(10, 0, 0)
  e.state = 'bound'
  E.player = pool              -- this frame he is in it (before guardPlayer runs)
  real.park(e)
  T.eq(real.byVid[pool.id], nil, 'parking the car he is in gives it to him instead')
  T.ok(pool.active and pool.pos.x == 10, 'not moved away, not switched off')
  -- remove (pool resize / retarget) of a parked car he is in
  local p2 = car('simple_traffic')
  local e2 = real.adopt(p2.id, { variant = 'sedan' })
  E.player = p2
  T.eq(real.remove(e2), false, 'not deleted')
  T.ok(E.vehicles[p2.id] ~= nil, 'still there')
end

function S.mod_off_keeps_the_car_he_is_in()
  fresh()
  local mine, other = car('simple_traffic'), car('simple_traffic')
  local e1 = real.adopt(mine.id, { variant = 'sedan' })
  real.adopt(other.id, { variant = 'sedan' })
  T.ok(e1.own, 'ours')
  E.player = mine              -- he is in one of our pool cars when he turns the mod off
  real.release()
  T.ok(E.vehicles[mine.id] ~= nil, 'the car he is in is not deleted')
  T.ok(mine.active, 'and switched on')
  T.eq(E.vehicles[other.id], nil, 'our other pool car is deleted as before')
end

function S.worldtraffic_never_parks_or_deletes_his_car()
  fresh()
  local a = car('etk800')
  real.playerCars[a.id] = true
  worldtraffic.parked[a.id] = true
  a.active = false
  local savedOurs = worldtraffic.ours
  worldtraffic.ours = true
  E.player = nil
  worldtraffic.stop(nil)
  worldtraffic.ours = savedOurs
  T.ok(E.vehicles[a.id] ~= nil, 'his car is not deleted when the game traffic we started is removed')
  T.ok(a.active, 'switched back on')
end

return S
