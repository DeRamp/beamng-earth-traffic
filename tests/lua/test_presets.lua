-- Aidan 2026-12-06: "Use Ryans settings he posted as the default too. refactor the different levels High medium low
-- ect using his as a good baseline for medium". Medium is RyanT77's set (5 soft bodies, 1 standby, 2 game cars on
-- other roads, 2 on a highway), Low and High scale around it, Ultra is the 0.11 default, and every preset stays
-- inside the shared 10-car physics cap.
local config = require('hwTraffic/config')

local S = {}

local COUNTS = { 'realSlots', 'standby', 'worldMax', 'worldNearHighway', 'nearCap', 'puppetCap', 'impostorCap',
  'impostorRangeDay_m', 'impostorRangeNight_m' }

function S.medium_is_ryans_set_and_the_default()
  T.eq(config.DEFAULT_PRESET, 'Medium', 'Medium is the default')
  local m = config.PRESETS.Medium
  T.eq(m.realSlots, 5, 'LOD soft-body cars 5')
  T.eq(m.standby, 1, 'cars kept ready for an instant swap 1')
  T.eq(m.worldMax, 2, 'game traffic on other roads 2')
  T.eq(m.worldNearHighway, 2, 'game traffic while on a highway 2')
  config.applyPreset(config.DEFAULT_PRESET)
  for k, v in pairs(m) do T.eq(config.v[k], v, 'Medium applied: ' .. k) end
end

function S.presets_scale_up_and_stay_inside_the_physics_cap()
  local order = config.PRESET_ORDER
  T.eq(#order, 4, 'Low, Medium, High, Ultra')
  for i, name in ipairs(order) do
    local p = config.PRESETS[name]
    T.ok(p, 'preset exists: ' .. name)
    for _, k in ipairs(COUNTS) do
      T.ok(p[k] ~= nil, name .. ' sets ' .. k)
      if i > 1 then T.ok(p[k] >= config.PRESETS[order[i - 1]][k], name .. ' >= ' .. order[i - 1] .. ': ' .. k) end
    end
    T.ok(p.realSlots >= config.MIN_SLOTS and p.realSlots <= config.v.physicsCap,
      name .. ': soft bodies within the cap, and never below the never-touch floor')
    T.ok(p.worldMax <= config.v.physicsCap and p.worldNearHighway <= p.worldMax, name .. ': game cars within the cap')
    T.ok(p.standby < p.realSlots, name .. ': standby below the soft-body count')
  end
end

function S.old_default_high_moves_to_medium_once()
  T.eq(config.savedPreset({ preset = 'High' }), 'Medium', '0.11 file with the old default High')
  T.eq(config.savedPreset({ preset = 'High', presetsV = config.PRESETS_V }), 'High', 'High chosen after 0.12 stays')
  T.eq(config.savedPreset({ preset = 'Low' }), 'Low', 'an old Low stays')
  T.eq(config.savedPreset({ preset = 'Custom' }), 'Custom', 'an old Custom stays')
  T.eq(config.savedPreset({}), nil, 'no preset saved')
end

return S
