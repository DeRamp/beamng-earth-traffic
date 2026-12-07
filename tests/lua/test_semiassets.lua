-- luacheck: max line length 260 (synthetic Collada fixture below)
-- mod/lua/ge/extensions/hwTraffic/semiassets.lua: the pure part (trim, material copy, idempotence) and the
-- FS part against a fake file system. No game file is read: the Collada text below is synthetic.
local S = {}

local function load()
  return dofile(HW_ROOT .. '/mod/lua/ge/extensions/hwTraffic/semiassets.lua')
end

local DAE = [[<?xml version="1.0" encoding="utf-8"?>
<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
  <asset><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>
  <library_effects>
    <effect id="dryvan-effect"><profile_COMMON><newparam sid="t"><surface><init_from>tex_img</init_from></surface></newparam></profile_COMMON></effect>
    <effect id="other-effect"><profile_COMMON/></effect>
  </library_effects>
  <library_images>
    <image id="tex_img" name="tex_img"><init_from>dryvan_b.png</init_from></image>
    <image id="unused_img" name="unused_img"><init_from>x.png</init_from></image>
  </library_images>
  <library_materials>
    <material id="dryvan-material" name="dryvan"><instance_effect url="#dryvan-effect"/></material>
    <material id="other-material" name="other"><instance_effect url="#other-effect"/></material>
  </library_materials>
  <library_geometries>
    <geometry id="Mesh_028-mesh" name="Mesh.028"><mesh><source id="Mesh_028-mesh-positions"><float_array id="a" count="9">0 0 0 1 0 0 0 1 0</float_array></source><triangles material="dryvan-material" count="1"><p>0 1 2</p></triangles></mesh></geometry>
    <geometry id="Mesh_004-mesh" name="Mesh.004"><mesh><triangles material="dryvan-material" count="1"><p>0 1 2</p></triangles></mesh></geometry>
    <geometry id="Mesh_999-mesh" name="Mesh.999"><mesh><triangles material="other-material" count="1"><p>0 1 2</p></triangles></mesh></geometry>
  </library_geometries>
  <library_visual_scenes>
    <visual_scene id="Scene" name="Scene">
      <node id="dryvan_floor_53" name="dryvan_floor_53" type="NODE">
        <matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>
        <instance_geometry url="#Mesh_028-mesh" name="dryvan_floor_53"><bind_material><technique_common><instance_material symbol="dryvan-material" target="#dryvan-material"/></technique_common></bind_material></instance_geometry>
      </node>
      <node id="dryvan_rearguard" name="dryvan_rearguard" type="NODE">
        <matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>
        <instance_geometry url="#Mesh_004-mesh" name="dryvan_rearguard"><bind_material><technique_common><instance_material symbol="dryvan-material" target="#dryvan-material"/></technique_common></bind_material></instance_geometry>
      </node>
      <node id="dryvan_pintle" name="dryvan_pintle" type="NODE">
        <matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>
        <instance_geometry url="#Mesh_999-mesh" name="dryvan_pintle"><bind_material><technique_common><instance_material symbol="other-material" target="#other-material"/></technique_common></bind_material></instance_geometry>
      </node>
    </visual_scene>
  </library_visual_scenes>
  <scene><instance_visual_scene url="#Scene"/></scene>
</COLLADA>
]]

local MATS = {
  dryvan = { name = 'dryvan', mapTo = 'dryvan', class = 'Material', activeLayers = 2,
    Stages = { { baseColorMap = 'vehicles/dryvan/dryvan_b.color.png', instanceDiffuse = true },
               { colorPaletteMap = 'vehicles/dryvan/dryvan_p.color.png', instanceDiffuse = false } } },
  dryvan_28ft = { name = 'dryvan_28ft', mapTo = 'dryvan_28ft' },
}

function S.plan_targets_are_prefixed_and_in_us_semi()
  local M = load()
  local p = M.plan()
  assert(#p == 2 and p[1].kind == 'dae' and p[2].kind == 'materials')
  assert(p[1].dst == '/vehicles/us_semi/hwt_dryvan.dae', p[1].dst)
  assert(p[2].dst:match('^/vehicles/us_semi/.*materials%.json$'), p[2].dst)
  for _, m in ipairs(p[1].meshes) do assert(m.dst == 'hwt_' .. m.src, m.dst) end
  assert(p[1].materials.dryvan == 'hwt_dryvan')
end

function S.trim_keeps_only_wanted_meshes_renamed()
  local M = load()
  local text, st = M.trimDae(DAE, { { src = 'dryvan_floor_53', dst = 'hwt_dryvan_floor_53' },
    { src = 'dryvan_rearguard', dst = 'hwt_dryvan_rearguard' }, { src = 'dryvan_nothere', dst = 'hwt_x' } },
    { dryvan = 'hwt_dryvan' })
  assert(st.meshes == 2, st.meshes)
  assert(#st.missing == 1 and st.missing[1] == 'dryvan_nothere')
  assert(st.geometries == 2 and st.materials == 1)
  assert(text:find('name="hwt_dryvan_floor_53"', 1, true))
  assert(text:find('id="hwt_dryvan_rearguard"', 1, true))
  assert(not text:find('"dryvan_floor_53"', 1, true), 'old node name left')
  assert(not text:find('Mesh_999', 1, true), 'unused geometry kept')
  assert(not text:find('dryvan_pintle', 1, true), 'unused node kept')
  assert(text:find('<material id="dryvan-material" name="hwt_dryvan">', 1, true), 'material not renamed')
  assert(not text:find('other-material', 1, true) and not text:find('other-effect', 1, true))
  assert(text:find('tex_img', 1, true) and not text:find('unused_img', 1, true))
  -- the geometry and the transform are verbatim
  assert(text:find('<float_array id="a" count="9">0 0 0 1 0 0 0 1 0</float_array>', 1, true))
  assert(text:find('<up_axis>Z_UP</up_axis>', 1, true))
  -- balanced
  local _, o = text:gsub('<node ', '')
  local _, c = text:gsub('</node>', '')
  assert(o == 2 and c == 2, o .. '/' .. c)
end

function S.material_copy_renamed_without_paint()
  local M = load()
  local out, missing = M.material(MATS, { dryvan = 'hwt_dryvan' })
  assert(#missing == 0)
  local m = out.hwt_dryvan
  assert(m and m.name == 'hwt_dryvan' and m.mapTo == 'hwt_dryvan')
  assert(m.Stages[1].instanceDiffuse == false and m.activeLayers == 1)
  assert(m.Stages[1].baseColorMap == 'vehicles/dryvan/dryvan_b.color.png', 'textures stay the game paths')
  assert(MATS.dryvan.name == 'dryvan' and MATS.dryvan.Stages[1].instanceDiffuse == true, 'source changed')
  local o2 = M.material(MATS, { dryvan = 'hwt_dryvan' }, { paint = true })
  assert(o2.hwt_dryvan.Stages[1].instanceDiffuse == true and o2.hwt_dryvan.activeLayers == 2)
  local _, miss = M.material(MATS, { nope = 'hwt_nope' })
  assert(miss[1] == 'nope')
end

function S.needs_copy_rules()
  local M = load()
  local sig = M.signature(6059775, 'abc')
  assert(M.needsCopy(nil, sig, true) == true)
  assert(M.needsCopy({ version = M.VERSION, sig = sig }, sig, true) == false)
  assert(M.needsCopy({ version = M.VERSION, sig = sig }, sig, false) == true, 'files gone')
  assert(M.needsCopy({ version = M.VERSION, sig = M.signature(6059776, 'abc') }, sig, true) == true, 'game update')
  assert(M.needsCopy({ version = M.VERSION - 1, sig = sig }, sig, true) == true, 'module update')
end

-- a fake game: files in a table, calls recorded
local function fakeIO(files)
  local log = { writes = 0, changed = 0, mats = 0, clears = 0 }
  local io_ = {
    read = function(p) return files[p] end,
    write = function(p, s) files[p] = s; log.writes = log.writes + 1; return true end,
    exists = function(p) return files[p] ~= nil end,
    size = function(p) return files[p] and #files[p] end,
    hash = function(p) return files[p] and ('h' .. #files[p]) end,
    mkdir = function() end,
    remove = function(p) files[p] = nil end,
    changed = function() log.changed = log.changed + 1 end,
    loadMaterials = function() log.mats = log.mats + 1 end,
    clearCache = function() log.clears = log.clears + 1 end,
    jsonDecode = function(s) return assert(loadstring('return ' .. s))() end,
    jsonEncode = function(t)
      -- enough for the stamp and the materials: a Lua table literal (jsonDecode above reads it back)
      local function enc(v)
        if type(v) == 'table' then
          local parts = {}
          for k, x in pairs(v) do parts[#parts + 1] = '[' .. (type(k) == 'string' and string.format('%q', k) or k) .. ']=' .. enc(x) end
          return '{' .. table.concat(parts, ',') .. '}'
        elseif type(v) == 'string' then return string.format('%q', v) end
        return tostring(v)
      end
      return enc(t)
    end,
    log = function() end,
  }
  return io_, log
end

local function matsText()
  return '{dryvan={name="dryvan",mapTo="dryvan",activeLayers=2,Stages={{instanceDiffuse=true}}}}'
end

function S.install_is_idempotent_and_recopies_on_game_update()
  local M = load()
  local files = { [M.SRC_DAE] = DAE, [M.SRC_MATS] = matsText() }
  local io_, log = fakeIO(files)
  local r = M.install(io_)
  assert(r.ok and r.copied, tostring(r.err))
  assert(files[M.DST_DAE] and files[M.DST_MATS] and files[M.STAMP])
  assert(files[M.DST_DAE]:find('hwt_dryvan_floor_53', 1, true))
  assert(log.changed == 1 and log.mats == 1 and log.clears == 1)
  local w = log.writes
  local r2 = M.install(io_)
  assert(r2.ok and not r2.copied and r2.reason == 'up to date', r2.reason)
  assert(log.writes == w, 'wrote again')
  -- up to date: no file-change trigger, no material load, no cache clear (a file change makes the game reload every
  -- us_semi; in-game run 20261207_135840 put the player into a pool semi)
  assert(log.changed == 1 and log.mats == 1 and log.clears == 1, 'nothing told to the game when nothing changed')
  -- a game update changes the source
  files[M.SRC_DAE] = DAE .. '<!-- patch -->'
  local r3 = M.install(io_)
  assert(r3.copied and r3.reason:find('game file changed', 1, true), r3.reason)
  -- a deleted output is rebuilt
  files[M.DST_DAE] = nil
  assert(M.install(io_).copied)
  -- cleanup
  local c = M.cleanup(io_)
  assert(#c.removed == 3 and not files[M.DST_DAE] and not files[M.DST_MATS] and not files[M.STAMP])
end

function S.install_refuses_without_source()
  local M = load()
  local io_ = fakeIO({})
  local r = M.install(io_)
  assert(r.ok == false and r.err:find('no /vehicles/dryvan/dryvan.dae', 1, true))
end

return S
