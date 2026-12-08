-- semiassets.lua: the real dry van look for the one-vehicle articulated semi, made on the player's PC (2026-12-07;
-- in game run 20261207_134016: the copy is imported and all 153 flexbodies of hwt_articulated_dv load). Called by
-- fleet.ensureSemiAssets once per session before the first pool semi spawns (only with config.t.semis on); on any
-- failure the pool spawns the plain hwt_articulated.
--
-- Why: a vehicle only sees meshes in its own folder and in /vehicles/common/ (common/jbeam/loader.lua:468), so
-- `hwt_articulated` (a us_semi config) cannot use the stock dryvan meshes in /vehicles/dryvan/. The repo may not hold
-- any mesh made from a BeamNG file. So, as hwTraffic's nearbuild.lua / meshlod.lua do for LOD models, this reads the
-- game's own dryvan.dae through the game's file system (FS reads the mounted content zips), keeps only the meshes
-- the articulated box needs, renames them (and their material) with an `hwt_` prefix so nothing can shadow or clash
-- with the stock dryvan, and writes the result into the player's user folder under /vehicles/us_semi/, which the
-- VFS lays over the game's us_semi folder:
--   /vehicles/us_semi/hwt_dryvan.dae               the trimmed meshes (hwt_dryvan_floor_53, ...)
--   /vehicles/us_semi/hwt_dryvan.materials.json    material hwt_dryvan (copy of the stock `dryvan` material, the same
--                                                  textures read from /vehicles/dryvan/; paint off: a white box)
--   /settings/hwTraffic/semiassets.json            stamp: module version, source size / hash, files written
-- Then it tells the game: FS:triggerFilesChanged on the written files, loads the material file (the vehicle manager
-- loads a folder's materials only once per level: core/vehicle/manager.lua:39-50) and clears the vehicle list cache
-- (core_vehicles.clearCache; simplify-C-runtime.md).
--
-- Idempotent: the stamp holds the source's size and hash and this module's VERSION; nothing is written when they
-- match and the files exist. A game update that changes dryvan.dae (size or hash) or a new VERSION rewrites them.
-- M.cleanup removes the files and the stamp.
--
-- Two halves: the PURE part (M.plan, M.trimDae, M.material, M.needsCopy; string and table work only, no engine call,
-- unit tested in tests/lua/test_semiassets.lua) and the FS part (M.install / M.cleanup), which takes an `io` table of
-- engine calls (M.gameIO() builds it from the game's globals; the tests pass a fake).
local M = {}

M.VERSION = 1
M.SRC_DAE = '/vehicles/dryvan/dryvan.dae'
M.SRC_MATS = '/vehicles/dryvan/main.materials.json'
M.SRC_MAT = 'dryvan'                    -- the one material the 53 ft box meshes use (trailer_base is in common)
M.DST_DIR = '/vehicles/us_semi/'
M.DST_DAE = M.DST_DIR .. 'hwt_dryvan.dae'
M.DST_MATS = M.DST_DIR .. 'hwt_dryvan.materials.json'
M.STAMP = '/settings/hwTraffic/semiassets.json'
-- what the engine compiles from the .dae (contrarian assets 6): removed with the .dae, and before a rewrite
M.DST_CDAE = { M.DST_DIR .. 'hwt_dryvan.cdae', '/temp' .. M.DST_DIR .. 'hwt_dryvan.cdae' }
M.PREFIX = 'hwt_'
-- the 53 ft dryvan meshes hwt_light53 uses (gen.py build_trailer), minus none: floor, walls, roof, front, bogie rail,
-- rear frame (lamps and underride bar mounts), locks, rear doors, rear guard (the underride bar)
M.MESHES = { 'dryvan_floor_53', 'dryvan_wall_L_53', 'dryvan_wall_R_53', 'dryvan_roof_53', 'dryvan_front',
  'dryvan_bogierail', 'dryvan_rearframe', 'dryvan_locks', 'dryvan_reardoor_L', 'dryvan_reardoor_R',
  'dryvan_rearguard' }

-- ------------------------------------------------------------------ pure part
function M.target(mesh) return M.PREFIX .. mesh end

-- What to copy and where. Pure: a list of jobs the FS part carries out.
function M.plan()
  local meshes = {}
  for i, m in ipairs(M.MESHES) do meshes[i] = { src = m, dst = M.target(m) } end
  return {
    { kind = 'dae', src = M.SRC_DAE, dst = M.DST_DAE, meshes = meshes,
      materials = { [M.SRC_MAT] = M.target(M.SRC_MAT) } },
    { kind = 'materials', src = M.SRC_MATS, dst = M.DST_MATS, materials = { [M.SRC_MAT] = M.target(M.SRC_MAT) } },
  }
end

local function attr(tag, name)
  return tag:match('%s' .. name .. '%s*=%s*"([^"]*)"')
end
M.attr = attr

-- start / end of the first <tag ...>...</tag> at or after i (no nesting of the same tag), plain finds
local function block(xml, tag, i)
  local open = '<' .. tag
  local s = i or 1
  while true do
    s = xml:find(open, s, true)
    if not s then return nil end
    local c = xml:sub(s + #open, s + #open)
    if c == '>' or c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == '/' then break end
    s = s + 1
  end
  if xml:sub(s, xml:find('>', s, true)):sub(-2) == '/>' then return s, xml:find('>', s, true) end
  local close = xml:find('</' .. tag .. '>', s, true)
  if not close then return nil end
  return s, close + #tag + 2
end

local function blocks(xml, tag)
  local out, i = {}, 1
  while true do
    local s, e = block(xml, tag, i)
    if not s then break end
    out[#out + 1] = xml:sub(s, e)
    i = e + 1
  end
  return out
end

local function esc(s) return (s:gsub('%%', '%%%%')) end

-- The game's dryvan.dae -> a Collada file with only `meshes` ({ src, dst } pairs: node names), each node renamed to
-- dst, its geometry and transform kept verbatim, and the materials in `matMap` (Collada material name -> new name)
-- renamed. Every other mesh, material, effect and image the kept meshes do not use is left out.
-- Returns text, stats { meshes, missing = { names }, materials = n }. Pure.
function M.trimDae(xml, meshes, matMap)
  local want = {}
  for _, m in ipairs(meshes) do want[m.src] = m.dst end
  local asset = xml:match('<asset>.-</asset>') or '<asset><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>'
  -- visual scene nodes (the game's files are flat: one <node> per mesh, a matrix and an instance_geometry)
  local vs = select(1, block(xml, 'library_visual_scenes', 1))
  local nodes, found, geomUrls, matIds = {}, {}, {}, {}
  if vs then
    local vsText = xml:sub(vs, select(2, block(xml, 'library_visual_scenes', 1)))
    for _, nd in ipairs(blocks(vsText, 'node')) do
      local open = nd:match('^<node[^>]*>')
      local name = open and (attr(open, 'name') or attr(open, 'id'))
      local dst = name and want[name]
      if dst and not found[name] then
        found[name] = true
        local url = (attr(nd:match('<instance_geometry[^>]*>') or '', 'url') or ''):gsub('^#', '')
        geomUrls[url] = true
        for im in nd:gmatch('<instance_material[^>]*>') do
          local t = (attr(im, 'target') or ''):gsub('^#', '')
          if t ~= '' then matIds[t] = true end
        end
        local txt = nd:gsub('^<node[^>]*>', function(o)
          o = o:gsub('(%sid%s*=%s*")[^"]*(")', '%1' .. esc(dst) .. '%2', 1)
          o = o:gsub('(%sname%s*=%s*")[^"]*(")', '%1' .. esc(dst) .. '%2', 1)
          return o
        end, 1)
        txt = txt:gsub('(<instance_geometry[^>]-%sname%s*=%s*")[^"]*(")', '%1' .. esc(dst) .. '%2', 1)
        nodes[#nodes + 1] = txt
      end
    end
  end
  local missing = {}
  for _, m in ipairs(meshes) do if not found[m.src] then missing[#missing + 1] = m.src end end
  local geoms = {}
  for _, g in ipairs(blocks(xml, 'geometry')) do
    local id = attr(g:match('^<geometry[^>]*>') or '', 'id')
    if id and geomUrls[id] then geoms[#geoms + 1] = g end
  end
  local mats, effIds, nRen = {}, {}, 0
  for _, m in ipairs(blocks(xml, 'material')) do
    local open = m:match('^<material[^>]*>') or ''
    local id = attr(open, 'id')
    if id and matIds[id] then
      local name = attr(open, 'name') or id:gsub('%-material$', '')
      local new = matMap and matMap[name]
      if new then
        nRen = nRen + 1
        if attr(open, 'name') then
          m = m:gsub('^(<material[^>]-%sname%s*=%s*")[^"]*(")', '%1' .. esc(new) .. '%2', 1)
        else
          m = m:gsub('^<material', '<material name="' .. esc(new) .. '"', 1)
        end
      end
      mats[#mats + 1] = m
      local eff = (attr(m:match('<instance_effect[^>]*>') or '', 'url') or ''):gsub('^#', '')
      if eff ~= '' then effIds[eff] = true end
    end
  end
  local effs, imgIds = {}, {}
  for _, ef in ipairs(blocks(xml, 'effect')) do
    local id = attr(ef:match('^<effect[^>]*>') or '', 'id')
    if id and effIds[id] then
      effs[#effs + 1] = ef
      for src in ef:gmatch('<init_from>%s*([^<%s]+)%s*</init_from>') do imgIds[src] = true end
    end
  end
  local imgs = {}
  for _, im in ipairs(blocks(xml, 'image')) do
    local id = attr(im:match('^<image[^>]*>') or '', 'id')
    if id and imgIds[id] then imgs[#imgs + 1] = im end
  end
  local out = {
    '<?xml version="1.0" encoding="utf-8"?>',
    '<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">',
    '<!-- made on this PC from the installed game files by hwt semiassets.lua; not for redistribution -->',
    asset,
    '<library_images>', table.concat(imgs, '\n'), '</library_images>',
    '<library_effects>', table.concat(effs, '\n'), '</library_effects>',
    '<library_materials>', table.concat(mats, '\n'), '</library_materials>',
    '<library_geometries>', table.concat(geoms, '\n'), '</library_geometries>',
    '<library_visual_scenes><visual_scene id="Scene" name="Scene">',
    table.concat(nodes, '\n'),
    '</visual_scene></library_visual_scenes>',
    '<scene><instance_visual_scene url="#Scene"/></scene>',
    '</COLLADA>', '',
  }
  return table.concat(out, '\n'), { meshes = #nodes, missing = missing, materials = nRen, geometries = #geoms }
end

local function deepcopy(t)
  if type(t) ~= 'table' then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = deepcopy(v) end
  return o
end

-- The material definitions for the copy: from the game's decoded main.materials.json table, each material in
-- `matMap` under its new name (name and mapTo both renamed). paint = false (default): the box does not take the
-- vehicle's paint (the articulated unit's paint 1 is the tractor colour): instanceDiffuse off, one layer (the
-- palette layer is the paint). Returns the table and the names not found. Pure.
function M.material(mats, matMap, opts)
  opts = opts or {}
  local out, missing = {}, {}
  for src, dst in pairs(matMap) do
    local m = type(mats) == 'table' and mats[src]
    if type(m) ~= 'table' then
      missing[#missing + 1] = src
    else
      local c = deepcopy(m)
      c.name, c.mapTo = dst, dst
      if not opts.paint and type(c.Stages) == 'table' then
        for _, st in ipairs(c.Stages) do
          if type(st) == 'table' and st.instanceDiffuse ~= nil then st.instanceDiffuse = false end
        end
        c.activeLayers = 1
      end
      out[dst] = c
    end
  end
  table.sort(missing)
  return out, missing
end

-- The source's signature: size and hash, whatever the FS gave. Pure.
function M.signature(size, hash)
  return tostring(size or '?') .. ':' .. tostring(hash or '?')
end

-- Copy needed? stamp = the decoded stamp file (or nil), sig = the source's signature now, have = the written files
-- exist. Returns bool, reason. Pure.
function M.needsCopy(stamp, sig, have)
  if type(stamp) ~= 'table' then return true, 'no stamp' end
  if stamp.version ~= M.VERSION then return true, 'module version ' .. tostring(stamp.version) .. ' -> ' .. M.VERSION end
  if stamp.sig ~= sig then return true, 'game file changed (' .. tostring(stamp.sig) .. ' -> ' .. tostring(sig) .. ')' end
  if not have then return true, 'files missing' end
  return false, 'up to date'
end

-- ------------------------------------------------------------------ FS part
-- io: { read(path) -> string|nil, write(path, text) -> bool, exists(path) -> bool, size(path), hash(path),
--       mkdir(dir), remove(path), changed({paths}), loadMaterials(path), clearCache(), jsonDecode(s), jsonEncode(t),
--       log(level, msg) }
function M.gameIO()
  local function pc(f, ...) local ok, r = pcall(f, ...); if ok then return r end return nil end
  return {
    read = function(p) return pc(readFile, p) end,
    write = function(p, s) local ok, r = pcall(writeFile, p, s); return ok and r ~= false end,
    exists = function(p) return pc(function() return FS:fileExists(p) end) == true end,
    size = function(p) return pc(function() return FS:fileSize(p) end) end,
    hash = function(p) return pc(function() return FS:hashFile(p) end) end,
    mkdir = function(d) pc(function() FS:directoryCreate(d, true) end) end,
    remove = function(p) pc(function() FS:removeFile(p) end) end,
    changed = function(ps) pc(function() FS:triggerFilesChanged(ps) end) end,
    loadMaterials = function(p) pc(function() loadJsonMaterialsFile(p) end) end,
    clearCache = function()
      pc(function() core_vehicles.clearCache() end)
      pc(function() if ui_vehicleSelector_general then ui_vehicleSelector_general.clearCache() end end)
    end,
    jsonDecode = function(s) return pc(jsonDecode, s) end,
    jsonEncode = function(t) return pc(jsonEncode, t) end,
    log = function(l, m) pc(function() log(l, 'hwt_semiassets', m) end) end,
  }
end

local function dirOf(p) return p:match('^(.*/)[^/]*$') or '/' end

-- Make the files (or keep them). Returns { ok, copied, reason, sig, stats, files, err }.
function M.install(io_, opts)
  io_ = io_ or M.gameIO()
  opts = opts or {}
  local plan = M.plan()
  local dae, mt = plan[1], plan[2]
  if not io_.exists(dae.src) then return { ok = false, err = 'no ' .. dae.src .. ' in this game' } end
  local sig = M.signature(io_.size(dae.src), io_.hash(dae.src))
  local stampText = io_.exists(M.STAMP) and io_.read(M.STAMP) or nil
  local stamp = stampText and io_.jsonDecode(stampText) or nil
  local have = io_.exists(dae.dst) and io_.exists(mt.dst)
  local need, reason = M.needsCopy(stamp, sig, have)
  if opts.force then need, reason = true, 'forced' end
  local res = { ok = true, copied = false, reason = reason, sig = sig, files = { dae.dst, mt.dst } }
  if need then
    local xml = io_.read(dae.src)
    if type(xml) ~= 'string' or #xml == 0 then return { ok = false, err = 'cannot read ' .. dae.src } end
    local text, st = M.trimDae(xml, dae.meshes, dae.materials)
    res.stats = st
    if st.meshes == 0 then return { ok = false, err = 'none of the meshes is in ' .. dae.src, stats = st } end
    local mjs = io_.read(mt.src)
    local mats = mjs and io_.jsonDecode(mjs)
    local out, missingM = M.material(mats, mt.materials, opts)
    if #missingM > 0 then return { ok = false, err = 'material not found: ' .. table.concat(missingM, ', ') } end
    for _, c in ipairs(M.DST_CDAE) do if io_.exists(c) then io_.remove(c) end end
    io_.mkdir(dirOf(dae.dst))
    io_.mkdir(dirOf(M.STAMP))
    if not io_.write(dae.dst, text) then return { ok = false, err = 'cannot write ' .. dae.dst } end
    if not io_.write(mt.dst, io_.jsonEncode(out)) then return { ok = false, err = 'cannot write ' .. mt.dst } end
    io_.write(M.STAMP, io_.jsonEncode({ version = M.VERSION, sig = sig, files = res.files, meshes = st.meshes,
      missing = st.missing, bytes = #text }))
    res.copied, res.bytes = true, #text
    io_.log('I', string.format('dry van meshes copied (%s): %d meshes, %d KB -> %s', reason, st.meshes,
      math.floor(#text / 1024), dae.dst))
  end
  -- tell the game only when the files changed: a file change makes the game hot-reload the us_semi folder and every
  -- us_semi in it a moment later (in-game run 20261207_135840: the pool semis reloaded and the player was put into
  -- them). Files already up to date were there when the level loaded, so the vehicle manager found them by itself.
  if res.copied then
    io_.changed(res.files)
    io_.loadMaterials(mt.dst)
    io_.clearCache()
  end
  return res
end

function M.cleanup(io_)
  io_ = io_ or M.gameIO()
  local plan = M.plan()
  local files = { plan[1].dst, plan[2].dst, M.STAMP, M.DST_CDAE[1], M.DST_CDAE[2] }
  local removed = {}
  for _, p in ipairs(files) do
    if io_.exists(p) then io_.remove(p); removed[#removed + 1] = p end
  end
  io_.changed({ plan[1].dst, plan[2].dst })
  io_.clearCache()
  return { ok = true, removed = removed }
end

return M
