-- hwTraffic fleet: our own pool of real vehicles (0.6). The game's traffic spawner never makes semis and picks its
-- own mix, so a swap often had no stand-in of the right kind. When the mod is on and a corridor is loaded, the fleet
-- spawns config.POOL (every look the model draws, a semi with its trailer included) one vehicle at a time out of
-- sight; real.adopt parks each one. Turning the mod off deletes them (real.release) and fleet.reset starts over.
-- 0.8: the cars are the game's simplified traffic configs (simple_traffic + a .pc per kind, M.pickSimple), the same
-- model LOD 0 draws; full models only as a fallback and for the semi.
-- Engine calls (UNVERIFIED, all pcall'd): core_vehicles.getModel(name), core_vehicles.spawnNewVehicle(name,
-- { pos, rot, autoEnterVehicle = false, config = 'vehicles/<model>/<config>.pc' }), be:enterVehicle(0, veh) if the
-- spawn took the player out of their car.
local config = require('hwTraffic/config')
local diag = require('hwTraffic/diag')
local paints = require('hwTraffic/paints')
local world = require('hwTraffic/world')
local real = require('hwTraffic/real')
local poolsource = require('hwTraffic/poolsource')

local M = {}

M.state = 'idle'      -- 'idle' | 'spawning' | 'ready'
M.queue = {}
M.items = {}          -- what was planned: { variant, model, trailerModel, vid, trailerVid, err }
M.stats = { spawned = 0, failed = 0, missingModels = 0 }

local function cv() return rawget(_G, 'core_vehicles') end

local function modelExists(name)
  local c = cv()
  if not c or not c.getModel then return false end
  local ok, md = pcall(c.getModel, name)
  return ok and type(md) == 'table' and next(md) ~= nil
end

local function pickModel(list)
  for _, m in ipairs(list or {}) do if modelExists(m) then return m end end
  return nil
end

-- The game's simplified traffic models (0.8, "soft body" = the traffic models, Aidan 2026-12-02). The catalogue maps
-- each body slot value of config.SIMPLE_MODEL (parts.simple_traffic_model in its .pc files, without the
-- 'simple_traffic_' prefix) to its config names, sorted, minus the parked twins and special vehicles
-- (config.SIMPLE_SKIP). Read once from the player's install. readPc(path) -> table is injectable for tests.
M.catalogue = nil
-- Issue #82 (Aidan, 2026-12-05: "cars with liverys need to be stripped of their livery, the LOD transition is
-- jarring"): a config with a livery (a skin / paint design / decal part, or a fleet name such as delivery or taxi) keeps
-- it over the plain paint the swap gives it (real.repaint), so the model car in plain paint turned into a liveried van.
-- Such configs are left out wherever the body has a plain one; a body that only has liveried ones keeps them (a
-- full-quality car instead would cost far more).
M.LIVERY_PART = { 'skin', 'livery', 'design', 'decal', 'logo', 'sticker' }
M.LIVERY_NAME = { 'delivery', 'taxi', 'cab', 'rental', 'courier', 'utility', 'service', 'company', 'fleet', 'news',
  'security', 'livery', 'postal', 'mail' }
function M.hasLivery(name, pc)
  local lname = (name or ''):lower()
  for _, w in ipairs(M.LIVERY_NAME) do if lname:find(w, 1, true) then return true end end
  local parts = type(pc) == 'table' and pc.parts
  if type(parts) == 'table' then
    for slot, val in pairs(parts) do
      if type(val) == 'string' and val ~= '' and val ~= 'none' then
        local ls, lv = tostring(slot):lower(), val:lower()
        for _, w in ipairs(M.LIVERY_PART) do
          if ls:find(w, 1, true) or lv:find(w, 1, true) then return true end
        end
      end
    end
  end
  return false
end

-- M.regionOf[config] = the config's Region set from its info file (2026-12-07 regional pools; nil = not read)
M.regionOf = {}
function M.buildCatalogue(names, readPc, readInfo)
  local cat, liveried = {}, {}
  local prefix = config.SIMPLE_MODEL .. '_'
  for _, name in ipairs(names) do
    local skip = false
    local lname = name:lower()
    for _, w in ipairs(config.SIMPLE_SKIP) do if lname:find(w, 1, true) then skip = true; break end end
    if not skip then
      local pc = readPc(name)
      local body = type(pc) == 'table' and type(pc.parts) == 'table' and pc.parts[config.SIMPLE_MODEL .. '_model']
      if type(body) == 'string' and body ~= '' then
        if body:sub(1, #prefix) == prefix then body = body:sub(#prefix + 1) end
        if readInfo then
          local info = readInfo(name)
          if type(info) == 'table' and type(info.Region) == 'table' then M.regionOf[name] = info.Region end
        end
        local into = M.hasLivery(name, pc) and liveried or cat
        into[body] = into[body] or {}
        table.insert(into[body], name)
      end
    end
  end
  -- (a body with only liveried configs keeps them)
  for body, l in pairs(liveried) do if not cat[body] then cat[body] = l end end
  for _, l in pairs(cat) do table.sort(l) end
  return cat
end

local function catalogue()
  if M.catalogue then return M.catalogue end
  local dir = '/vehicles/' .. config.SIMPLE_MODEL .. '/'
  local names = {}
  for _, f in ipairs(world.findFiles(dir, '*.pc')) do
    local n = f:match('([^/]+)%.pc$')
    if n then names[#names + 1] = n end
  end
  M.catalogue = M.buildCatalogue(names, function(n) return world.readJson(dir .. n .. '.pc') end,
    function(n) return world.readJson(dir .. 'info_' .. n .. '.json') end)
  local nb = 0
  for _ in pairs(M.catalogue) do nb = nb + 1 end
  diag.log('I', 'fleet', 'simplified traffic models: %d configs found, %d bodies', #names, nb)
  return M.catalogue
end

-- The config of the simplified model for the k-th vehicle of a kind: its bodies' configs in turn (k = 1 the first
-- body's first config, k = 2 the second body's first, ...), so a kind with several vehicles shows several models.
-- region (2026-12-07): only configs whose Region serves it (poolsource.gameServes); none at all -> every config.
function M.pickSimple(bodies, k, cat, region)
  if not bodies or #bodies == 0 or not config.t.simplePool then return nil end
  cat = cat or catalogue()
  local function collect(r)
    local avail = {}
    for _, b in ipairs(bodies) do
      local l = cat[b]
      if l and r then
        local f = {}
        for _, n in ipairs(l) do if poolsource.gameServes(M.regionOf[n], r) then f[#f + 1] = n end end
        l = f
      end
      if l and #l > 0 then avail[#avail + 1] = l end
    end
    return avail
  end
  local avail = collect(region)
  local fellBack = false
  if #avail == 0 and region then avail, fellBack = collect(nil), true end
  if #avail == 0 then return nil end
  k = math.max(1, k or 1)
  local list = avail[(k - 1) % #avail + 1]
  local round = math.floor((k - 1) / #avail)
  return list[round % #list + 1], fellBack
end

-- A kind's share in the pool: config.POOL n times the player's mix for its body (2026-12-07, ESC > Traffic >
-- Advanced > Car pool: cars / SUVs / pickups / vans, 0..3, 1 = as built). Every kind keeps at least one car whatever
-- the mix (a swap needs a stand-in of each look).
M.MIX_KEY = { sedan = 'poolMixCars', sedan_full = 'poolMixCars', sedan_hatch = 'poolMixCars', sedan_wagon = 'poolMixCars',
  suv = 'poolMixSuvs', suv_cross = 'poolMixSuvs', pickup = 'poolMixPickups', pickup_crew = 'poolMixPickups',
  van = 'poolMixVans', van_mini = 'poolMixVans' }
function M.weight(k)
  local key = M.MIX_KEY[k.variant]
  local m = key and tonumber(config.v[key]) or 1
  return k.n * math.max(0, m)
end

-- How many of each kind for a pool of `total` vehicles (config.v.poolSize): one of each kind first, the rest by the
-- shares in config.POOL (largest remainder). Returns { [POOL index] = n }.
function M.counts(total)
  local P = config.POOL
  -- owner 2026-12-04: no semis for now (config.t.semis): the one tractor + trailer in the pool was yanked between
  -- model semis 110 m apart, and players drove through semis swapped in too late
  local function off(k) return (k.trailer or k.semi) and not config.t.semis end
  local nOn = 0
  for _, k in ipairs(P) do if not off(k) then nOn = nOn + 1 end end
  total = math.max(nOn, math.floor(total or config.v.poolSize or 24))
  local base = 0
  for _, k in ipairs(P) do if not off(k) then base = base + M.weight(k) end end
  if base <= 0 then base = 1 end
  local out, rem, used = {}, {}, 0
  for i, k in ipairs(P) do
    if off(k) then
      out[i], rem[i] = 0, -1
    else
      local want = M.weight(k) * total / base
      out[i] = math.max(1, math.floor(want))
      rem[i] = want - math.floor(want)
      used = used + out[i]
    end
  end
  local order = {}
  for i = 1, #P do if not off(P[i]) then order[#order + 1] = i end end
  table.sort(order, function(a, b) if rem[a] ~= rem[b] then return rem[a] > rem[b] end return P[a].n > P[b].n end)
  local j = 1
  while used < total do out[order[j]] = out[order[j]] + 1; used = used + 1; j = j % #order + 1 end
  while used > total do
    -- too many after the one-of-each floor: take from the kinds with the most
    local big
    for i = 1, #P do if out[i] > 1 and (not big or out[i] > out[big]) then big = i end end
    if not big then break end
    out[big] = out[big] - 1; used = used - 1
  end
  return out
end

-- The j-th vehicle of POOL kind i as a spawn item, its model and config chosen now (2026-12-07): a traffic pack's car
-- when the player picked packs (poolsource.pick: their region, else a fallback), else the game's simplified config
-- for the region, else (no simplified body of the kind) the full models tried at spawn.
function M.item(i, j, cat, groups)
  local k = config.POOL[i]
  local it = { variant = k.variant, models = k.models, trailer = k.trailer, bodies = k.bodies, k = j }
  if k.trailer then return it end
  -- a kind with its own config (PR 135 light semi): spawnOne picks that config, never a pack's or simplified car
  if k.config then
    it.config, it.configDv, it.semi, it.ownConfig = k.config, k.configDv, k.semi, true
    return it
  end
  local region = poolsource.activeRegion()
  if groups and #groups > 0 then
    local car, how = poolsource.pick(groups, i, j, region)
    if car then
      it.model, it.config, it.pack, it.how = car.model, car.config, true, how
      it.fallback = how ~= 'region' and region ~= nil
      return it
    end
  end
  it.config, it.fallback = M.pickSimple(k.bodies, j, cat, region)
  if it.config then it.model = config.SIMPLE_MODEL end
  return it
end

-- the pack groups the pool uses: none for 'game'; 'auto' (the default) and 'pack' use what is installed
local function packGroups()
  if config.t.poolCars == 'game' then return nil end
  local ok, g = pcall(poolsource.list)
  return ok and g or nil
end

-- does the pool take cars from traffic packs now ('pack', or 'auto' with one installed)?
function M.usesPacks()
  local g = packGroups()
  return g ~= nil and #g > 0
end

-- The spawn list for config.v.poolSize.
function M.plan(cat)
  local out = {}
  local n = M.counts(config.v.poolSize)
  local groups = packGroups()
  for i in ipairs(config.POOL) do
    for j = 1, n[i] do out[#out + 1] = M.item(i, j, cat, groups) end
  end
  return out
end

-- the key two spawn items or pool vehicles share when they are the same car
function M.key(model, cfg) return tostring(model) .. '/' .. tostring(cfg or '') end

-- the retarget key of a vehicle: a kind with its own config (the light semi, PR 135) is one key whichever of its
-- configs (plain or dry van) spawned, so a retarget keeps it (merge of PR 134 + 135)
local function poolKey(model, cfg)
  for _, k in ipairs(config.POOL) do
    if k.config and (cfg == k.config or cfg == k.configDv) then return 'own/' .. k.config end
  end
  return M.key(model, cfg)
end

function M.start()
  if M.state ~= 'idle' then return end
  M.queue = M.plan()
  M.items = {}
  M.state = 'spawning'
  M.lastT = -1e9
  diag.log('I', 'fleet', 'spawning our pool: %d vehicles', #M.queue)
  -- the factory paints of every pool model: model cars born from now on wear one of them (paints.lua)
  local names = { 'simple_traffic' }   -- the game's traffic models: the widest factory set
  for _, k in ipairs(config.POOL) do for _, m in ipairs(k.models or {}) do names[#names + 1] = m end end
  local seen = {}
  for _, it in ipairs(M.queue) do   -- traffic pack models (poolsource.lua)
    if it.pack and not seen[it.model] then seen[it.model] = true; names[#names + 1] = it.model end
  end
  local n = paints.loadFromGame(names)
  diag.log('I', 'fleet', 'paints: %d factory paints from %d models (%d of %d colour families from the game)', n,
    paints.stats.models, paints.stats.familiesFromGame, #paints.FAMILIES)
end

-- out of sight: 1.5 km to the side of the player, 500 m up, spread out (each is parked by real.adopt at once)
local function hiddenSpot(i)
  local pv = world.playerVehicle()
  local p = pv and pv:getPosition() or vec3(0, 0, 0)
  return vec3(p.x - 1500 - (i % 5) * 30, p.y - 1500 - math.floor(i / 5) * 30, p.z + 500)
end

local function spawn(name, pos, cfg)
  local c = cv()
  if not c or not c.spawnNewVehicle then return nil, 'core_vehicles.spawnNewVehicle missing' end
  local opts = { pos = pos, rot = quat(0, 0, 0, 1), autoEnterVehicle = false }
  if cfg then opts.config = 'vehicles/' .. name .. '/' .. cfg .. '.pc' end
  local ok, veh = pcall(c.spawnNewVehicle, name, opts)
  if not ok then return nil, tostring(veh) end
  if not veh then return nil, 'spawn returned nothing' end
  return veh
end

-- does the game know config `cfg` of model `name` (our light semi ships in mod/vehicles; another mod or an old zip
-- may lack it)
function M.hasConfig(name, cfg)
  local c = cv()
  local ok, md = pcall(function() return c and c.getModel and c.getModel(name) end)
  return ok and md and md.configs and md.configs[cfg] ~= nil or false
end

-- The dry van look for the light semi (semiassets.lua): its meshes are made from the game's own dryvan.dae on this PC
-- (never shipped), written once into the user folder; later sessions find them up to date. Once per session, before
-- the first semi spawns. true when the files are there (copied now or already up to date).
M.semiAssets = nil          -- the install result this session (nil: not tried yet)
M.assetsIO = nil            -- tests: a fake io for semiassets.install (nil: the game's)
function M.ensureSemiAssets()
  if M.semiAssets then return M.semiAssets.ok == true end
  local ok, res = pcall(function()
    local sa = require('hwTraffic/semiassets')
    return sa.install(M.assetsIO or sa.gameIO())
  end)
  if not ok then res = { ok = false, err = tostring(res) } end
  M.semiAssets = res or { ok = false, err = 'no result' }
  if M.semiAssets.ok then
    diag.log('I', 'fleet', 'semi dry van meshes: %s', M.semiAssets.copied and 'copied' or 'up to date')
  else
    diag.log('W', 'fleet', 'semi dry van meshes not made (%s): the plain light semi instead', tostring(M.semiAssets.err))
  end
  return M.semiAssets.ok == true
end

-- the config to spawn for a kind with its own config: the dry van one when its meshes are there and the game knows
-- it, else the plain one, else nil (the kind is skipped)
function M.semiConfig(model, it)
  if it.configDv and M.ensureSemiAssets() and M.hasConfig(model, it.configDv) then return it.configDv end
  if M.hasConfig(model, it.config) then return it.config end
  return nil
end

local function spawnOne(it)
  local rec = { variant = it.variant, fallback = it.fallback }
  M.items[#M.items + 1] = rec
  if it.model then rec.model, rec.config = it.model, it.config
  else
    rec.config = M.pickSimple(it.bodies, it.k)
    if rec.config then rec.model = config.SIMPLE_MODEL else rec.model = pickModel(it.models) end
  end
  if it.model and it.pack and not modelExists(it.model) then
    -- a pack's car whose model is gone (the pack was turned off): the game's config for the kind instead
    rec.config = M.pickSimple(it.bodies, it.k, nil, poolsource.activeRegion())
    rec.model = rec.config and config.SIMPLE_MODEL or pickModel(it.models)
  end
  -- a kind with its own config (the light semi): only that config of its model, never the model's default (a stock
  -- semi without its trailer would be no semi)
  if not rec.config and it.ownConfig and rec.model then
    local cfg = M.semiConfig(rec.model, it)
    if cfg then rec.config = cfg else rec.model = nil end
  end
  if not rec.model then
    rec.err = 'none of these models is installed: ' .. table.concat(it.models or {}, ', ')
    M.stats.missingModels = M.stats.missingModels + 1
    diag.log('W', 'fleet', '%s: %s', it.variant, rec.err)
    return
  end
  local player = world.playerVehicle()
  local pos = hiddenSpot(#M.items)
  local veh, err = spawn(rec.model, pos, rec.config)
  if not veh then
    rec.err = err
    M.stats.failed = M.stats.failed + 1
    diag.log('W', 'fleet', 'spawning %s (%s) failed: %s', rec.model, it.variant, tostring(err))
    return
  end
  rec.vid = veh:getID()
  local trailerVid
  if it.trailer then
    rec.trailerModel = pickModel(it.trailer)
    if rec.trailerModel then
      local tr = spawn(rec.trailerModel, pos + vec3(0, -20, 0))
      if tr then trailerVid = tr:getID(); rec.trailerVid = trailerVid end
    end
    if not trailerVid then rec.err = 'no trailer: the tractor stands in as a semi without one' end
  end
  -- a spawn must never take the player out of their own car
  if player and world.playerVehicle() ~= player then
    pcall(function() be:enterVehicle(0, player) end)
    diag.log('W', 'fleet', 'spawn of %s switched the player car; switched back', rec.model)
  end
  rec.from = (rec.model ~= config.SIMPLE_MODEL and it.pack and rec.model == it.model) and 'pack' or 'game'
  local e = real.adopt(rec.vid, { variant = it.variant, trailer = trailerVid, config = rec.config, from = rec.from,
    semi = it.semi })
  if e then e.planned = it.variant end
  M.stats.spawned = M.stats.spawned + 1
  diag.event('fleetSpawn', { variant = it.variant, model = rec.model, config = rec.config, vid = rec.vid,
    trailer = rec.trailerModel, pack = it.pack, how = it.how })
end

-- every frame while the mod is on and a corridor is loaded. covered: the loading screen is up (main.lua, the level
-- start): one spawn a frame, nobody is driving
-- The next queued item to spawn now, taken off the queue (nil: wait). A semi with a dry van config makes its meshes
-- first (ensureSemiAssets); when that wrote files, no semi spawns for semiAssetsSettle_s: the game hot-reloads the
-- us_semi folder a moment after the write and reloads every us_semi already there, which took the player into a
-- parked pool semi (run 20261207_135840). Other kinds spawn meanwhile.
M.semiHoldUntil = nil
function M.nextItem(now)
  local it = M.queue[1]
  if not it then return nil end
  if it.semi and it.configDv then
    if M.semiAssets == nil then
      M.ensureSemiAssets()
      if M.semiAssets and M.semiAssets.copied then M.semiHoldUntil = now + (config.v.semiAssetsSettle_s or 8) end
    end
    if M.semiHoldUntil and now < M.semiHoldUntil then
      for i = 2, #M.queue do
        if not M.queue[i].semi then return table.remove(M.queue, i) end
      end
      return nil
    end
  end
  return table.remove(M.queue, 1)
end

function M.update(now, covered)
  if M.state == 'idle' then M.start() end
  if M.state ~= 'spawning' then return end
  local gap = M.slow and (config.v.poolRetargetGap_s or 4) or config.v.poolSpawnGap_s
  if not covered and now - (M.lastT or -1e9) < gap then return end
  local it = M.nextItem(now)
  if not it and #M.queue > 0 then return end     -- held (the semis wait for the reload after the mesh copy)
  M.lastT = now
  if it then spawnOne(it) end
  if #M.queue == 0 then
    M.slow = nil
    M.state = 'ready'
    diag.log('I', 'fleet', 'pool ready: %d spawned, %d failed, %d kinds missing', M.stats.spawned, M.stats.failed,
      M.stats.missingModels)
  end
end

-- A new pool size while the pool exists: spawn the kinds that are short, delete free vehicles of kinds that are
-- over (bound ones stay until they are parked; the next resize or respawn catches them).
function M.resize()
  if M.state == 'idle' or M.state == 'released' then return end
  local want = M.counts(config.v.poolSize)
  local have, free = {}, {}
  for i in ipairs(config.POOL) do have[i], free[i] = 0, {} end
  local idx = {}
  for i, k in ipairs(config.POOL) do idx[k.variant] = i end
  for _, e in ipairs(real.pool) do
    local i = e.own and idx[e.planned]
    if i then
      have[i] = have[i] + 1
      if e.state == 'parked' then free[i][#free[i] + 1] = e end
    end
  end
  -- what is still queued counts as had
  for _, it in ipairs(M.queue) do local i = idx[it.variant]; if i then have[i] = have[i] + 1 end end
  local added, removed = 0, 0
  for i, k in ipairs(config.POOL) do
    for _ = have[i] + 1, want[i] do
      M.queue[#M.queue + 1] = M.item(i, have[i] + 1, nil, packGroups())
      added = added + 1
    end
    local extra = have[i] - want[i]
    for q = #M.queue, 1, -1 do
      if extra <= 0 then break end
      if M.queue[q].variant == k.variant then table.remove(M.queue, q); extra = extra - 1; removed = removed + 1 end
    end
    while extra > 0 and #free[i] > 0 do
      real.remove(table.remove(free[i]))
      extra = extra - 1
      removed = removed + 1
    end
  end
  if #M.queue > 0 then M.state = 'spawning' end
  diag.log('I', 'fleet', 'pool size %d: %d to spawn, %d removed', config.v.poolSize, added, removed)
end

-- A new source, region or group while the pool exists (2026-12-07): the pool should hold M.plan() now. Free (parked)
-- vehicles that are not in it are deleted and the missing ones queued, spaced like any spawn while driving
-- (poolSpawnGap_s); a car driving now stays until the next retarget. Returns added, removed.
function M.retarget(why)
  if M.state == 'idle' or M.state == 'released' then return 0, 0 end
  local want, order = {}, {}
  for _, it in ipairs(M.plan()) do
    local key = it.ownConfig and ('own/' .. it.config) or M.key(it.model, it.config)
    if not want[key] then want[key] = { n = 0, it = it }; order[#order + 1] = key end
    want[key].n = want[key].n + 1
  end
  local have = {}
  local keep = {}
  for _, it in ipairs(M.queue) do
    local key = it.ownConfig and ('own/' .. it.config) or M.key(it.model, it.config)
    local w = want[key]
    if w and (have[key] or 0) < w.n then have[key] = (have[key] or 0) + 1; keep[#keep + 1] = it end
  end
  local removed = #M.queue - #keep
  M.queue = keep
  local free = {}
  for _, e in ipairs(real.pool) do
    if e.own and not e.trailer then
      local key = poolKey(e.model, e.config)
      have[key] = (have[key] or 0) + 1
      if e.state == 'parked' then free[key] = free[key] or {}; table.insert(free[key], e) end
    end
  end
  for key, n in pairs(have) do
    local extra = n - (want[key] and want[key].n or 0)
    while extra > 0 and free[key] and #free[key] > 0 do
      real.remove(table.remove(free[key]))
      extra, removed = extra - 1, removed + 1
    end
  end
  local added = 0
  for _, key in ipairs(order) do
    local w = want[key]
    for _ = (have[key] or 0) + 1, w.n do
      local it = {}
      for a, b in pairs(w.it) do it[a] = b end
      M.queue[#M.queue + 1] = it
      added = added + 1
    end
  end
  if #M.queue > 0 then M.state, M.slow = 'spawning', true end
  diag.log('I', 'fleet', 'pool retarget (%s): %d to spawn, %d removed', tostring(why), added, removed)
  diag.event('poolRetarget', { why = why, added = added, removed = removed, cars = config.t.poolCars,
    region = poolsource.activeRegion(), group = config.t.poolGroup })
  return added, removed
end

-- after real.release deleted our vehicles (mod off, level end): spawn again next time
function M.reset()
  M.state, M.queue, M.items, M.slow = 'idle', {}, {}, nil
  M.catalogue = nil
  M.regionOf = {}
  poolsource.reset()
  M.stats = { spawned = 0, failed = 0, missingModels = 0 }
end

-- counts per look in the pool, for the settings and debug windows: { variant name -> { total, free } }
function M.summary()
  local out = {}
  for _, e in ipairs(real.pool) do
    local n = e.variant and e.variant.name or '?'
    local r = out[n] or { total = 0, free = 0 }
    out[n] = r
    r.total = r.total + 1
    if e.state == 'parked' or e.state == 'standby' then r.free = r.free + 1 end
  end
  return out
end

return M
