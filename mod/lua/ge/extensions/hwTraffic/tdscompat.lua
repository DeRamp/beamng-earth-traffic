-- hwTraffic tdscompat: running beside "Traffic driver styles" (yungdmize/Traffic-Improvements-Test, extension
-- trafficDriverStyles), a mod that drives the game's own traffic (2026-12-06, compatibility review step 1).
--
-- Where the two meet:
--   * it wraps gameplay_traffic.forceTeleport and holds back any car the player can "see": within 350 m and +-70 deg
--     of the camera, or always within 80 m of the camera / 60 m of the player's car. worldtraffic.unpark switches a
--     parked game car on and asks the game to move it: held, the car came back where we parked it (on our highway,
--     maybe in view) and was parked again. So a parked car goes back only from a spot their test calls unseen too
--     (M.unparkHidden), and a car that did not move is asked again while its spot stays hidden (worldtraffic).
--   * its "mod cars in traffic" (off by default) puts full mod cars into the game's traffic list. Our takeover takes
--     every listed car: those are left to it (M.isTheirModCar), and over the budget they are the last we park.
--   * reckless drivers get a flag (_tdsRunYellow) in their vehicle Lua that reads yellow lights as green; it stays
--     when the car leaves the game's list, so a car we take gets it cleared (M.CLEAR_CMD, real.lua ensureVE).
-- Everything here does nothing without that mod. Its API (getModCars) is read through pcall.
local diag = require('hwTraffic/diag')
local config = require('hwTraffic/config')

local M = {}

M.UNPARK_FAR_M = 400    -- farther than this from the camera: unseen to them whatever the direction (they use 350)
M.UNPARK_NEAR_M = 100   -- nearer than this: always seen to them (they use 80 m from the camera, 60 m from the car)
M.UNPARK_COS = 0.25     -- off the camera's forward by more than ~75 deg: outside their +-70 deg cone
M.CLEAR_CMD = 'if rawget(_G, "_tdsRunYellow") ~= nil then rawset(_G, "_tdsRunYellow", nil) end'

M.logged = false

local function ext() return rawget(_G, 'trafficDriverStyles') end

function M.loaded() return ext() ~= nil end

-- Their mod cars now: { [vid] = entry } or nil.
function M.modCarIds()
  local e = ext()
  if not (e and type(e.getModCars) == 'function') then return nil end
  local ok, mc = pcall(e.getModCars)
  if ok and type(mc) == 'table' and type(mc.ids) == 'table' then return mc.ids end
  return nil
end

function M.isTheirModCar(id)
  local ids = M.modCarIds()
  return ids ~= nil and id ~= nil and ids[id] ~= nil
end

-- Pure: is a car at (x, y, z) out of sight enough to be handed back to the game's traffic? cam = world.camera().
-- Stricter than their test (no occlusion here, so only distance and direction count).
function M.unparkHidden(cam, x, y, z)
  if not cam then return true end
  local dx, dy, dz = x - cam.x, y - cam.y, z - (cam.z or 0)
  local d = math.sqrt(dx * dx + dy * dy + dz * dz)
  if d > M.UNPARK_FAR_M then return true end
  if d < M.UNPARK_NEAR_M then return false end
  return (dx * cam.fx + dy * cam.fy + dz * (cam.fz or 0)) / d < M.UNPARK_COS
end

-- ------------------------------------------------------------------ their drivers in our traffic (their API.md, v1)
-- With their mod on, our model cars get their drivers (calm / normal / reckless): desired speed, time gap, MOBIL
-- politeness and keep-right from their api.model, on top of our own spread; our soft bodies get their in-car helpers
-- (stop line and yellow, no backing up into the car behind or turning round on a fast road, turn lanes) and the
-- driver's aggression. They never drive our cars: speed, route, lane changes and respawns stay ours.
-- Without their mod, or with it switched off, nothing changes (and the model's own RNG draws are never touched: their
-- driver comes from an RNG of its own, seeded by the car's id).
M.API_VERSION = 1
M.MIN_T_S = 0.6           -- (cars.lua's floor: no model car tailgates closer than this)
M.stats = { styled = 0, equipped = 0, unequipped = 0 }
M.V0F_MIN, M.V0F_MAX = 0.75, 1.35   -- a styled car's desired speed, as a share of the limit
M.AGGR_MIN, M.AGGR_MAX = 0.2, 0.6   -- a styled soft body's game-AI aggression

-- A car's own seed for its driver: the id through an integer hash (PR 131 review: id * 7919 + 17 into the xorshift
-- gave neighbouring ids correlated first draws, so cars spawned in a row got the same style in clumps)
function M.seedOf(id)
  local bit = require('bit')
  local h = bit.tobit(math.floor(id) * 7919 + 17)
  h = bit.bxor(h, bit.rshift(h, 16)); h = bit.tobit(h * 0x45d9f3b)
  h = bit.bxor(h, bit.rshift(h, 16)); h = bit.tobit(h * 0x45d9f3b)
  h = bit.bxor(h, bit.rshift(h, 16))
  if h == 0 then h = 1 end
  return h
end

-- Where the API lives: the add-on (trafficDriverStyles), else the same styles built into BeamNG.Earth
-- (beamngEarth_trafficstyles, Earth's trafficStyles setting; its equip has the stop line and yellow only)
local function apiHost()
  local e = ext()
  if e and type(e.api) == 'table' then return e end
  local b = rawget(_G, 'beamngEarth_trafficstyles')
  if type(b) == 'table' and type(b.api) == 'table' then return b end
  return nil
end
M.apiHost = apiHost

-- Their API when their mod is on (nil otherwise)
function M.api()
  if config.t.driverStyles == false then return nil end
  local e = apiHost()
  local a = e and e.api
  if type(a) ~= 'table' or (tonumber(a.version) or 0) < M.API_VERSION then return nil end
  if type(a.enabled) == 'function' then
    local ok, on = pcall(a.enabled)
    if not (ok and on) then return nil end
  end
  return a
end

-- A new (non-truck) model car c gets one of their drivers (cars.styler). -> true when it did
function M.styleCar(c)
  local a = M.api()
  if not (a and type(a.driver) == 'function' and type(a.model) == 'function') or c.truck then return false end
  local cars = require('hwTraffic/cars')
  local okD, d = pcall(a.driver, cars.rng(M.seedOf(c.id or 0)), nil)
  if not (okD and type(d) == 'table') then return false end
  local okM, m = pcall(a.model, d)
  if not (okM and type(m) == 'table') then return false end
  local v = config.v
  -- their v0f is a share of the limit as ours is: on top of our own spread (PR 131 review: it replaced it), kept
  -- within V0F_MIN..V0F_MAX of the limit
  if tonumber(m.v0f) and c.v0f then
    local lim = v.v0_ms / 30
    c.v0f = math.max(M.V0F_MIN * lim, math.min(M.V0F_MAX * lim, c.v0f * m.v0f))
  end
  if tonumber(m.T) and c.T then c.T = math.max(M.MIN_T_S, c.T * m.T) end
  c.politeness, c.keepRight = tonumber(m.politeness), tonumber(m.keepRight)
  c.tds = { style = d.style, aggression = tonumber(d.aggression), d = d }
  M.stats.styled = M.stats.styled + 1
  return true
end

-- The game AI's aggression for a car's soft body: its driver's while their styles are on, kept within AGGR_MIN ..
-- AGGR_MAX (ours, 0.3, was tuned for soft bodies keeping to our routes); else nil (config.v.aiAggression then)
function M.aggression(car)
  local g = car and car.tds and car.tds.aggression
  if not g or not M.api() then return nil end
  return math.max(M.AGGR_MIN, math.min(M.AGGR_MAX, g))
end

-- Their helpers into a soft body bound to model car `car` (real.bind), and out again (real.park / release / lost).
-- Only a car that has one of their drivers. -> the API that equipped it (kept on the pool entry, so the same one
-- takes them out again even if the other host loaded since), or nil
function M.equip(vid, car)
  local a = M.api()
  if not (a and type(a.equip) == 'function' and vid and car and car.tds) then return nil end
  local ok, done = pcall(a.equip, vid, car.tds.d)
  if ok and done then M.stats.equipped = M.stats.equipped + 1 return a end
  return nil
end

function M.unequip(vid, a)
  if type(a) ~= 'table' then
    local e = apiHost()
    a = e and e.api
  end
  if not (type(a) == 'table' and type(a.unequip) == 'function' and vid) then return false end
  local ok, done = pcall(a.unequip, vid)
  if ok and done then M.stats.unequipped = M.stats.unequipped + 1 return true end
  return false
end

-- Called every frame (main.lua): a log line once when their mod is there.
function M.update()
  local cars = require('hwTraffic/cars')
  cars.styler = M.api() and M.styleCar or nil
  local on = M.loaded()
  if on and not M.logged then
    M.logged = true
    diag.log('I', 'compat', 'Traffic driver styles is loaded: its mod cars are left to it, parked game cars go back '
      .. 'only out of sight')
    diag.event('otherMod', { name = 'trafficDriverStyles' })
  elseif not on then
    M.logged = false
  end
end

return M
