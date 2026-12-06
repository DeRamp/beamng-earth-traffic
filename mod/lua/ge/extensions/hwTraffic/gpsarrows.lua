-- hwTraffic gpsarrows: keeps the game's GPS route arrows off our model cars (#89).
--
-- The blue route arrows (core_groundMarkers) are screen-space box decals: every frame groundMarkers hands its pool
-- (core_groundMarkers.decalPool, entries 1..activeDecalCount, each { position, forwardVec, color = ColorF, scale,
-- ... }) to Engine.Render.DynamicDecalMgr.addDecals, and the shader paints every pixel of the depth buffer inside a
-- box 1 m above and below the road: the lower half of a model car (a TSStatic, which has no field to opt out) on the
-- route got the arrow painted on its doors. Station68 file read 2026-12-06 (Documents\Claude\hwTraffic-gps-arrows.md).
--
-- Fix: an arrow whose box centre lies under a model car (LOD 0 / LOD 1), its footprint grown by PAD_M, is made
-- transparent (color.a = 0): the car hides that piece of road anyway. Its alpha comes back once the car has moved
-- on. The filter runs just before the draw, by wrapping DynamicDecalMgr.addDecals (so a pool rebuilt this frame is
-- filtered too); where the wrap cannot be put in, from our own update (one frame late after a rebuild).
local M = {}

M.PAD_M = 1.5          -- footprint growth: an arrow box is 1.5 m wide, 3 m long
M.cars = {}            -- { x, y, dx, dy, len, width } of the model cars this frame (main.lua)
M.stats = { hidden = 0, wrapped = false, errors = 0 }

local wrapped, orig, mgrRef, tried

-- is world point (x, y) under car c (its box grown by pad)?
local function under(c, x, y, pad)
  local rx, ry = x - c.x, y - c.y
  local along = rx * c.dx + ry * c.dy
  local across = -rx * c.dy + ry * c.dx
  return math.abs(along) <= c.len / 2 + pad and math.abs(across) <= c.width / 2 + pad
end

-- Hides the arrows of pool[1..n] under M.cars; brings back ones we hid that are clear again. Returns the hidden count.
function M.filter(pool, n)
  if type(pool) ~= 'table' then return 0 end
  n = tonumber(n) or #pool
  local cars, pad, hidden = M.cars, M.PAD_M, 0
  for i = 1, n do
    local d = pool[i]
    local p, col = d and d.position, d and d.color
    if p and col then
      local x, y = p.x, p.y
      local hit = false
      if x and y then
        for k = 1, #cars do
          if under(cars[k], x, y, pad) then hit = true; break end
        end
      end
      if hit then
        if col.a ~= 0 then d.hwAlpha = col.a end
        col.a = 0
        hidden = hidden + 1
      elseif d.hwAlpha then
        -- (groundMarkers sets a fresh colour when it rebuilds the pool: only put back an alpha we took)
        if col.a == 0 then col.a = d.hwAlpha end
        d.hwAlpha = nil
      end
    end
  end
  M.stats.hidden = hidden
  return hidden
end

local function groundMarkers() return rawget(_G, 'core_groundMarkers') end

-- Wraps DynamicDecalMgr.addDecals once, so the filter runs right before every draw of the arrows.
function M.install()
  if wrapped then return true end
  if tried then return false end        -- (tried once: a read-only engine table stays read-only)
  tried = true
  local ok = pcall(function()
    local eng = rawget(_G, 'Engine')
    local mgr = eng and eng.Render and eng.Render.DynamicDecalMgr
    if not (mgr and type(mgr.addDecals) == 'function') then error('no DynamicDecalMgr.addDecals') end
    local o = mgr.addDecals
    mgr.addDecals = function(pool, n, ...)
      if #M.cars > 0 then
        local okF = pcall(M.filter, pool, n)
        if not okF then M.stats.errors = M.stats.errors + 1 end
      end
      return o(pool, n, ...)
    end
    if mgr.addDecals == o then error('read-only') end
    orig, mgrRef = o, mgr
  end)
  wrapped = ok and orig ~= nil
  M.stats.wrapped = wrapped
  return wrapped
end

function M.uninstall()
  if wrapped and mgrRef and orig then pcall(function() mgrRef.addDecals = orig end) end
  wrapped, orig, mgrRef, tried = false, nil, nil, nil
  M.stats.wrapped = false
end

-- Each frame, with the model cars near the player. Without the wrap, filters the pool here.
function M.update(cars)
  M.cars = cars or {}
  if wrapped then return end
  local gm = groundMarkers()
  if not gm or type(gm.decalPool) ~= 'table' then return end
  local ok = pcall(M.filter, gm.decalPool, gm.activeDecalCount or #gm.decalPool)
  if not ok then M.stats.errors = M.stats.errors + 1 end
end

-- Puts every alpha we took back (the mod switched off or unloaded) and removes the wrap.
function M.reset()
  M.cars = {}
  local gm = groundMarkers()
  if gm and type(gm.decalPool) == 'table' then pcall(M.filter, gm.decalPool, #gm.decalPool) end
  M.uninstall()
end

return M
