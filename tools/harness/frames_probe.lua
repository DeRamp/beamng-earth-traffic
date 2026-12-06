-- Frame-order probe (Aidan 2026-12-06: "cars still shake ... track down this issue"). Diagnostic only: it measures,
-- every rendered frame, the clocks that decide where a model car appears next to the player, so the shake's cause is
-- read from data instead of guessed. One chunk for the harness `lua {code}` command, MODE set by the suite:
--   install  wraps model.update (onUpdate, before physics) and fade.update (the end of drawing the model cars, in
--            onPreRender when the mod draws there, else in onUpdate) and main.drawClock (onPreRender's dtSim)
--   stop     stops recording (before the suite changes the config for the next phase)
--   start    starts recording up to N frames under a phase label (the config of the phase is set by the suite)
--   dump     returns one phase's rows as CSV strings
-- One row per drawn frame (columns in COLS). Nothing in here changes what the mod does.
local MODE, LABEL, N = '%s', '%s', %d
local P = function(n) return package.loaded['hwTraffic/' .. n] end
local fade, model, nearmodels, puppets = P('fade'), P('model'), P('nearmodels'), P('puppets')
local main = rawget(_G, 'hwTraffic_main')
if not (fade and model and nearmodels and puppets and main and main.S) then return { err = 'mod not loaded' } end
local world, config = P('world'), P('config')
local COLS = 'phase,wall,updDtSim,prDtSim,alpha,acc,steps,lag,' ..
  'gpx,gpy,gpz,rnx,rny,rnz,urnx,urny,urnz,cmx,cmy,cmz,pv,carId,lvl,cx,cy,cz,cs,cv,cdx,cdy,' ..
  'drawDt,updWall,ucx,ucy,ucz,upv,frame,jumpT,where,preRender,playerClock,pixSkip,err0,err1,err2,Wt,timeScale'
local G = rawget(_G, '__hwtFrames')
if MODE == 'install' or not G then G = { rows = {}, n = 0, on = false, max = 0 }; rawset(_G, '__hwtFrames', G) end
local function now() return world and world.now() or os.clock() end

local function refNode(veh)
  local ok, x, y, z = pcall(function() return veh:getRefNodeAbsPositionXYZ() end)
  if ok and type(x) == 'number' then return x, y, z end
  return -1e9, -1e9, -1e9
end

if MODE == 'install' then
  -- the originals live on the module tables, so a reload of the mod (new tables) never leaves stale code wrapped
  model.__hwtFrOrig = model.__hwtFrOrig or model.update
  fade.__hwtFrOrig = fade.__hwtFrOrig or fade.update
  main.__hwtFrOrig = main.__hwtFrOrig or main.drawClock
  local mOrig, fOrig, cOrig = model.__hwtFrOrig, fade.__hwtFrOrig, main.__hwtFrOrig
  model.update = function(W, dt, ...)
    -- onUpdate: before this frame's physics. The player's ref node here, against the one at draw time, is how far
    -- physics moved him this frame.
    local g = rawget(_G, '__hwtFrames')
    if g and g.on then
      g.updDt, g.updWall = dt, now()
      local pv = be:getPlayerVehicle(0)
      if pv then
        g.ux, g.uy, g.uz = refNode(pv)
        local v = pv:getVelocity()
        g.upv = math.sqrt(v.x ^ 2 + v.y ^ 2 + v.z ^ 2)
      end
      -- the camera as it was when the last frame was drawn (core_camera may update after our onPreRender)
      g.ucx, g.ucy, g.ucz = 0, 0, 0
      pcall(function() local c = core_camera.getPosition(); g.ucx, g.ucy, g.ucz = c.x, c.y, c.z end)
    end
    return mOrig(W, dt, ...)
  end
  main.drawClock = function(dtSim, ...)
    local g = rawget(_G, '__hwtFrames')
    if g and g.on then g.prDt = dtSim end
    return cOrig(dtSim, ...)
  end
  fade.update = function(dt, ...)
    local r = fOrig(dt, ...)
    local g = rawget(_G, '__hwtFrames')
    if not (g and g.on) then return r end
    local ok, err = pcall(function()
      if g.n >= g.max then g.on = false; return end
      local S = main.S
      local pv = be:getPlayerVehicle(0)
      if not (pv and S.W) then return end
      local gp = pv:getPosition()
      local vel = pv:getVelocity()
      local rx, ry, rz = refNode(pv)
      local cm = { x = 0, y = 0, z = 0 }
      pcall(function() local c = core_camera.getPosition(); cm = { x = c.x, y = c.y, z = c.z } end)
      -- the nearest model car beside the player (LOD 0 first, then LOD 1); the same car while it stays drawn
      local function find(car)
        local it = nearmodels.levels[1].byCar[car]
        if it then return it, 0 end
        it = puppets.byCar[car]
        if it then return it, 1 end
      end
      local it, lvl
      if g.car then it, lvl = find(g.car) end
      if it and it.x and (it.x - rx) ^ 2 + (it.y - ry) ^ 2 > 80 * 80 then it = nil end
      if not it or not it.x or it.hidden then
        g.car = nil
        local bd
        for _, src in ipairs({ { nearmodels.levels[1].byCar, 0 }, { puppets.byCar, 1 } }) do
          for car, it2 in pairs(src[1]) do
            -- same direction as the player (the car Aidan watches drives beside him)
            local same = (it2.dx or 0) * vel.x + (it2.dy or 0) * vel.y > 0
            if it2.x and not it2.hidden and (car.v or 0) > 10 and same then
              local d = (it2.x - rx) ^ 2 + (it2.y - ry) ^ 2
              if d < 80 * 80 and (not bd or d < bd) then g.car, bd = car, d end
            end
          end
          if g.car then break end
        end
        if g.car then it, lvl = find(g.car) end
        g.carIds = g.carIds or {}
        if g.car and not g.carIds[g.car] then g.carN = (g.carN or 0) + 1; g.carIds[g.car] = g.carN end
      end
      local car = g.car
      local C = main.clockState and main.clockState() or {}   -- (the lag fit before 2026-12-06 fix; else empty)
      g.n = g.n + 1
      g.rows[g.n] = { g.phase, now(), g.updDt or -1, g.prDt or -1, S.drawAlpha or S.W.alpha or -1,
        S.W.accMicro or -1, S.W.steps and S.W.steps.micro or -1, C.lag or -1,
        gp.x, gp.y, gp.z, rx, ry, rz, g.ux or -1e9, g.uy or -1e9, g.uz or -1e9, cm.x, cm.y, cm.z,
        math.sqrt(vel.x ^ 2 + vel.y ^ 2 + vel.z ^ 2),
        car and g.carIds[car] or -1, lvl or -1, it and it.x or 0, it and it.y or 0, it and it.z or 0,
        car and car.s or 0, car and car.v or 0, it and it.dx or 0, it and it.dy or 0,
        dt or -1, g.updWall or -1, g.ucx or 0, g.ucy or 0, g.ucz or 0, g.upv or -1, S.frame or -1, S.jumpT or -1,
        (config.t.drawPreRender and S.preRenderSeen) and 1 or 0, config.t.drawPreRender and 1 or 0,
        config.t.playerClock and 1 or 0, config.v.puppetPixelSkip or -1,
        C.err and C.err[0] or -1, C.err and C.err[1] or -1, C.err and C.err[2] or -1, S.W.t or -1,
        config.v.timeScale or 1 }
      g.updDt, g.prDt, g.ux, g.uy, g.uz, g.updWall, g.upv = nil, nil, nil, nil, nil, nil, nil
    end)
    if not ok then g.err = tostring(err) end
    return r
  end
  return { installed = true, cols = COLS }
elseif MODE == 'stop' then
  G.on = false
  return { stopped = G.phase, n = G.n }
elseif MODE == 'start' then
  G.phase = tonumber(LABEL) or 0
  G.max = G.n + N
  G.car = nil
  G.on = true
  return { started = G.phase, from = G.n }
else
  -- dump: one phase's rows (a reply per phase keeps each mailbox file small)
  G.on = false
  local want = tonumber(LABEL)
  local out = {}
  for _, r in ipairs(G.rows) do
    if r[1] == want then
      local t = {}
      for k, v in ipairs(r) do t[k] = string.format('%%.6f', v) end
      out[#out + 1] = table.concat(t, ',')
    end
  end
  return { n = #out, total = G.n, err = G.err, cols = COLS, rows = out }
end
