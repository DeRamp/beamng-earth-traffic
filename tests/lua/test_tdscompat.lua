-- 2026-12-06: hwTraffic beside "Traffic driver styles" (yungdmize, extension trafficDriverStyles). Its forceTeleport
-- wrapper holds back any car the player may see, so a parked game car handed back from in view came back where we
-- parked it; its mod cars sit in the game's traffic list, where our takeover took every car. tdscompat.lua.
local tdscompat = require('hwTraffic/tdscompat')

local S = {}

local CAM = { x = 0, y = 0, z = 2, fx = 0, fy = 1, fz = 0, cosHalfFov = 0.5 }

function S.unpark_only_out_of_their_sight()
  T.ok(not tdscompat.unparkHidden(CAM, 0, 50, 0), '50 m ahead: seen')
  T.ok(not tdscompat.unparkHidden(CAM, 0, -60, 0), '60 m behind: their near zone, seen (mirrors)')
  T.ok(not tdscompat.unparkHidden(CAM, 0, 300, 0), '300 m ahead: inside their 350 m cone')
  T.ok(not tdscompat.unparkHidden(CAM, 250, 200, 0), '~51 deg off at 320 m: inside their +-70 deg cone')
  T.ok(tdscompat.unparkHidden(CAM, 0, -200, 0), '200 m behind: out of sight')
  T.ok(tdscompat.unparkHidden(CAM, 200, 0, 0), '200 m to the side (90 deg): out of their cone')
  T.ok(tdscompat.unparkHidden(CAM, 0, 450, 0), '450 m ahead: past their 350 m')
  T.ok(tdscompat.unparkHidden(nil, 0, 10, 0), 'no camera known: nothing to hide from')
end

function S.their_mod_cars_only_when_their_mod_is_there()
  T.ok(not tdscompat.loaded(), 'not loaded in tests')
  T.ok(not tdscompat.isTheirModCar(5), 'without their mod: no mod cars')
  rawset(_G, 'trafficDriverStyles', { getModCars = function() return { ids = { [5] = { model = 'x' } } } end })
  T.ok(tdscompat.isTheirModCar(5), 'listed in their getModCars().ids')
  T.ok(not tdscompat.isTheirModCar(6), 'another car is not')
  T.ok(not tdscompat.isTheirModCar(nil), 'nil id')
  rawset(_G, 'trafficDriverStyles', { getModCars = function() error('boom') end })
  T.ok(not tdscompat.isTheirModCar(5), 'an erroring API counts as none')
  rawset(_G, 'trafficDriverStyles', nil)
end

function S.logs_once_when_loaded()
  local diag = require('hwTraffic/diag')
  local saved = diag.log
  local n = 0
  diag.log = function(_, tag) if tag == 'compat' then n = n + 1 end end
  tdscompat.logged = false
  tdscompat.update()
  T.eq(n, 0, 'nothing without their mod')
  rawset(_G, 'trafficDriverStyles', {})
  tdscompat.update(); tdscompat.update()
  T.eq(n, 1, 'one line while it stays loaded')
  rawset(_G, 'trafficDriverStyles', nil)
  tdscompat.update()
  T.ok(not tdscompat.logged, 'ready to log again after it unloads')
  diag.log = saved
end

-- The takeover leaves their mod cars in the game's list, and every car we take gets their yellow-light flag cleared.
function S.takeover_skips_their_mod_cars_and_clears_the_flag()
  local E = require('engine_stub')
  local real = require('hwTraffic/real')
  local a = E.newVehicle(vec3(0, 100, 0.5), vec3(0, 1, 0), 0)
  local b = E.newVehicle(vec3(0, 200, 0.5), vec3(0, 1, 0), 0)
  local sent = {}
  for _, v in ipairs({ a, b }) do
    local q = v.queueLuaCommand
    v.queueLuaCommand = function(self, cmd) sent[self.id] = (sent[self.id] or '') .. cmd .. '\n'; return q(self, cmd) end
  end
  local list = { a.id, b.id }
  local savedList, savedRemove = gameplay_traffic.getTrafficList, gameplay_traffic.removeTraffic
  gameplay_traffic.getTrafficList = function() return list end
  gameplay_traffic.removeTraffic = function() end
  rawset(_G, 'trafficDriverStyles', { getModCars = function() return { ids = { [b.id] = {} } } end })
  local savedPool, savedBy, savedTr = real.pool, real.byVid, real.byTrailer
  real.pool, real.byVid, real.byTrailer = {}, {}, {}
  real.takeover()
  T.ok(real.byVid[a.id] ~= nil, 'a plain game car is taken')
  T.ok(real.byVid[b.id] == nil, 'their mod car is left to them')
  T.ok(sent[a.id] and sent[a.id]:find('_tdsRunYellow', 1, true), 'the taken car gets the flag cleared')
  rawset(_G, 'trafficDriverStyles', nil)
  real.pool, real.byVid, real.byTrailer = savedPool, savedBy, savedTr
  gameplay_traffic.getTrafficList, gameplay_traffic.removeTraffic = savedList, savedRemove
end

-- worldtraffic: a parked car in view is not handed back; a hidden one is, and asked again while the game (or
-- their wrapper) leaves it where it was.
function S.unpark_out_of_sight_and_retry_a_held_move()
  local E = require('engine_stub')
  local config = require('hwTraffic/config')
  local worldtraffic = require('hwTraffic/worldtraffic')
  local seen = E.newVehicle(vec3(0, 150, 0.5), vec3(0, 1, 0), 0)      -- 150 m ahead, in view
  local hid = E.newVehicle(vec3(0, -500, 0.5), vec3(0, 1, 0), 0)      -- 500 m behind
  seen.active, hid.active = false, false
  local list, tele, held = {}, {}, 2
  local saved = {}
  for _, k in ipairs({ 'getTrafficList', 'insertTraffic', 'forceTeleport', 'setActiveAmount', 'getState' }) do
    saved[k] = gameplay_traffic[k]
  end
  gameplay_traffic.getState = function() return 'on' end
  gameplay_traffic.getTrafficList = function() return list end
  gameplay_traffic.setActiveAmount = function() end
  gameplay_traffic.insertTraffic = function(id) list[#list + 1] = id end
  gameplay_traffic.forceTeleport = function(id)
    tele[id] = (tele[id] or 0) + 1
    if held > 0 then held = held - 1; return end          -- held back twice (their "seen" guard)
    E.vehicles[id].pos = vec3(3000, 3000, 0.5)
  end
  worldtraffic.state, worldtraffic.parked, worldtraffic.handed, worldtraffic.unparkT = 'on', {}, {}, nil
  worldtraffic.parked[seen.id], worldtraffic.parked[hid.id] = true, true
  local function step()
    worldtraffic.update({ onHighway = false, ourNeed = 0, playerVid = -1, cam = CAM,
      ownVid = function() return false end })
  end
  E.frame = 1000
  step()
  T.ok(worldtraffic.parked[seen.id], 'the car parked in view stays parked')
  T.ok(not worldtraffic.parked[hid.id] and hid.active, 'the hidden one is handed back')
  T.eq(tele[hid.id], 1, 'and the game asked to move it')
  T.ok(worldtraffic.handed[hid.id] ~= nil, 'followed until it moves')
  for _ = 1, 3 do
    E.frame = E.frame + math.ceil(worldtraffic.HANDED_RETRY_S / E.dt) + 1
    worldtraffic.unparkT = E.frame * E.dt          -- (no further unparks in this test)
    step()
  end
  T.eq(tele[hid.id], 3, 'asked again until it moved')
  T.ok(worldtraffic.handed[hid.id] == nil, 'moved away: no longer followed')
  T.ok(not tele[seen.id], 'the car in view was never handed back')
  for k, f in pairs(saved) do gameplay_traffic[k] = f end
  worldtraffic.state, worldtraffic.parked, worldtraffic.handed = 'idle', {}, {}
  T.ok(config.v.worldUnparkCool_s > 0, 'config sane')
end

return S
