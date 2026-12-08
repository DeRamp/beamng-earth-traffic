-- luacheck config for the mod's Lua (BeamNG globals). Run: luacheck mod/lua tests/lua
std = 'luajit'
exclude_files = { 'tests/lua/beamngEarth/*' }   -- BeamNG.Earth's own files, copied unchanged as test fixtures
max_line_length = 150
ignore = { '212', '213', '611', '612', '613', '614' }   -- unused arguments / loop vars, whitespace
read_globals = {
  'be', 'map', 'scenetree', 'core_camera', 'core_environment', 'ui_imgui', 'debugDrawer', 'gameplay_traffic',
  'vec3', 'quat', 'quatFromDir', 'float3', 'ColorF', 'ColorI', 'String', 'Point2F', 'hptimer', 'log',
  'createObject', 'getObjectByID', 'getPlayerVehicle', 'jsonReadFile', 'jsonWriteFile', 'loadJsonMaterialsFile', 'FS',
  'setExtensionUnloadMode', 'RESET_PHYSICS', 'core_vehicles', 'ui_pause_actions',
  -- the light semi's dry van meshes (hwTraffic/semiassets.lua)
  'jsonDecode', 'jsonEncode', 'ui_vehicleSelector_general',
  -- used by the dev test harness (mod_dev/, tools/harness)
  'extensions', 'shutdown', 'TorqueScriptLua',
  -- used by the feedback button (hwTraffic/feedback.lua)
  'core_levels', 'getMissionFilename', 'readFile', 'writeFile', 'core_vehicle_manager', 'openWebBrowser', 'beamng_version', 'beamng_versionb',
  -- vehicle Lua
  'obj', 'v', 'wheels', 'input', 'controller', 'powertrain', 'physicsFPS', 'FILTER_DIRECT', 'mapmgr',
  -- hwTrafficVE wraps ai.setMode (forgets its kept route on any other mode)
  ai = { other_fields = true, fields = { setMode = { read_only = false }, hwTrafficWrapped = { read_only = false } } },
  -- the vehicle Lua writes electrics.values (hwTrafficVE: clutch, brake, throttle on a rolling swap)
  electrics = { fields = { values = { read_only = false, other_fields = true } }, other_fields = true },
}
globals = { 'os' }
files['tests/lua'] = { globals = { 'T', 'HW_ROOT', 'vec3', 'quat', 'quatFromDir', 'float3', 'ColorF', 'ColorI', 'String',
  'Point2F', 'hptimer', 'log', 'jsonWriteFile', 'jsonReadFile', 'FS', 'loadJsonMaterialsFile', 'getObjectByID',
  'getPlayerVehicle', 'be', 'createObject', 'scenetree', 'debugDrawer', 'core_camera', 'core_environment', 'map',
  'gameplay_traffic', 'ui_imgui', 'RESET_PHYSICS', '__E', 'core_vehicles', 'ui_pause_actions', 'commands', 'createScreenshot',
  'readFile', 'writeFile', 'core_vehicle_manager', 'beamngEarth_settings', 'getAllVehicles' } }
