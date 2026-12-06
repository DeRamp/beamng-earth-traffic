-- Issue #83 (Aidan 2026-12-05: "Taillights on the LOD cars are solid white"): simple_traffic's lamp and lens meshes name
-- a glowMap key, not a material (vehicle Lua swaps the key's off / on material). On our static LOD 0 / LOD 1 models the
-- key matched nothing and drew white. The builder now names each key's off material.
local S = {}
local daetrim = require('hwTraffic/daetrim')
local nearbuild = require('hwTraffic/nearbuild')

local DAE = [[
<library_materials>
<material id="traffic_pessima_body-material" name="traffic_pessima_body"><instance_effect url="#e1"/></material>
<material id="traffic_pessima_taillight-material" name="traffic_pessima_taillight"><instance_effect url="#e2"/></material>
<material id="traffic_pessima_taillightglass-material" name="traffic_pessima_taillightglass"><instance_effect url="#e3"/></material>
<material id="traffic_van_taillight_L-material"><instance_effect url="#e4"/></material>
<material id="traffic_pessima_lights-material" name="traffic_pessima_lights"><instance_effect url="#e5"/></material>
</library_materials>
<instance_material symbol="traffic_pessima_taillight-material" target="#traffic_pessima_taillight-material"/>
]]

function S.lamp_keys_take_their_off_material_by_name()
  local names = nearbuild.materialNames(DAE)
  T.eq(#names, 5, 'five materials: ' .. table.concat(names, ','))
  local map = nearbuild.glowRenames({}, names)
  T.eq(map.traffic_pessima_taillight, 'traffic_pessima_lights', 'tail lamp -> lights')
  T.eq(map.traffic_pessima_taillightglass, 'traffic_pessima_lightglass', 'lens -> lightglass')
  T.eq(map.traffic_van_taillight_L, 'traffic_van_lights', 'van left tail lamp (id only) -> lights')
  T.eq(map.traffic_pessima_body, nil, 'paint untouched')
  T.eq(map.traffic_pessima_lights, nil, 'the real lamp material untouched')
  local out, n = daetrim.renameMaterials(DAE, map)
  T.eq(n, 3, 'three renamed')
  T.ok(out:find('id="traffic_pessima_taillight-material" name="traffic_pessima_lights"', 1, true), 'name replaced, id kept')
  T.ok(out:find('id="traffic_van_taillight_L-material" name="traffic_van_lights"', 1, true), 'name added where there was none')
  T.ok(out:find('target="#traffic_pessima_taillight-material"', 1, true), 'bindings still find the material by id')
  T.ok(out:find('name="traffic_pessima_body"', 1, true), 'body kept')
end

function S.vehicle_glowmap_wins_when_the_data_has_it()
  local map = nearbuild.glowRenames({ glowMap = { traffic_pessima_taillight = { off = 'traffic_pessima_lights_b', on = 'x_on' } } },
    { 'traffic_pessima_taillight' })
  T.eq(map.traffic_pessima_taillight, 'traffic_pessima_lights_b', 'the jbeam glowMap off material')
end

function S.old_builds_are_built_again()
  local parts = { { mesh = 'm', matrix = daetrim.ident() } }
  local k2 = nearbuild.key('cfg', parts)
  nearbuild.BUILD_V = 1
  local k1 = nearbuild.key('cfg', parts)
  nearbuild.BUILD_V = 2
  T.ok(k1 ~= k2, 'a new builder version names a new file')
end

return S
