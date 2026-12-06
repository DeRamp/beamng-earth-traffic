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

-- Called every frame (main.lua): a log line once when their mod is there.
function M.update()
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
