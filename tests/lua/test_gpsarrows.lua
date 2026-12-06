-- Issue #89 (owner: "the in game gps arrows get drawn on the LOD cars"). The route arrows are screen-space box decals
-- (core_groundMarkers.decalPool -> Engine.Render.DynamicDecalMgr.addDecals) painted on anything on the route; a
-- TSStatic cannot opt out. gpsarrows makes an arrow under a model car transparent, and gives it back once clear.
local gpsarrows = require('hwTraffic/gpsarrows')

local S = {}

local function arrow(x, y) return { position = { x = x, y = y, z = 0 }, color = { r = 0, g = 0.4, b = 1, a = 0.9 } } end
-- a model car heading north at (0, 100), 4.7 m long
local CAR = { x = 0, y = 100, dx = 0, dy = 1, len = 4.7, width = 1.9 }

function S.arrows_under_a_model_car_are_hidden_and_come_back()
  local pool = { arrow(0, 100), arrow(0, 103.5), arrow(0, 110), arrow(2.2, 100), arrow(6, 100) }
  gpsarrows.cars = { CAR }
  T.eq(gpsarrows.filter(pool, #pool), 3, 'under the car and its 1.5 m pad: 3 arrows')
  T.eq(pool[1].color.a, 0, 'arrow under the car hidden')
  T.eq(pool[2].color.a, 0, 'arrow at the bumper hidden (box reaches 1.5 m out)')
  T.eq(pool[3].color.a, 0.9, 'arrow 7.6 m ahead of the car centre kept')
  T.eq(pool[4].color.a, 0, 'arrow beside the car within the pad hidden')
  T.eq(pool[5].color.a, 0.9, 'arrow in the next lane kept')
  -- the car drives on: the arrows come back with their own alpha
  gpsarrows.cars = { { x = 0, y = 200, dx = 0, dy = 1, len = 4.7, width = 1.9 } }
  T.eq(gpsarrows.filter(pool, #pool), 0, 'nothing under the car now')
  T.eq(pool[1].color.a, 0.9, 'alpha given back')
  -- only entries 1..n are drawn (activeDecalCount): the rest are left alone
  gpsarrows.cars = { CAR }
  local p2 = { arrow(30, 0), arrow(0, 100) }
  gpsarrows.filter(p2, 1)
  T.eq(p2[2].color.a, 0.9, 'entries past activeDecalCount untouched')
  -- a rebuilt pool (new colour, alpha set by the game): not overwritten by an old alpha
  pool[1].color = { r = 0, g = 0.4, b = 1, a = 0.5 }
  gpsarrows.cars = {}
  gpsarrows.filter(pool, #pool)
  T.eq(pool[1].color.a, 0.5, "the game's new alpha kept")
end

function S.wrap_filters_right_before_the_draw()
  local drawn
  local mgr = { addDecals = function(pool, n) drawn = { pool[1].color.a, n } end }
  rawset(_G, 'Engine', { Render = { DynamicDecalMgr = mgr } })
  local gm = { decalPool = { arrow(0, 100) }, activeDecalCount = 1 }
  rawset(_G, 'core_groundMarkers', gm)
  T.ok(gpsarrows.install(), 'wrapped')
  gpsarrows.update({ CAR })
  mgr.addDecals(gm.decalPool, gm.activeDecalCount)       -- the game's own call, this frame
  T.eq(drawn[1], 0, 'the arrow under the car is hidden at draw time')
  T.eq(drawn[2], 1, 'count passed through')
  -- the mod off: alphas back, wrap removed
  gpsarrows.reset()
  T.eq(gm.decalPool[1].color.a, 0.9, 'alpha back after reset')
  mgr.addDecals(gm.decalPool, 1)
  T.eq(drawn[1], 0.9, 'no filter once unwrapped')
  rawset(_G, 'Engine', nil); rawset(_G, 'core_groundMarkers', nil)
end

function S.no_ground_markers_no_error()
  gpsarrows.reset()
  rawset(_G, 'core_groundMarkers', nil)
  gpsarrows.update({ CAR })
  T.ok(gpsarrows.stats.errors == 0, 'nothing to do without groundMarkers')
  rawset(_G, 'core_groundMarkers', { decalPool = { { position = {} } }, activeDecalCount = 3 })
  gpsarrows.update({ CAR })
  T.ok(gpsarrows.stats.errors == 0, 'odd entries skipped')
  rawset(_G, 'core_groundMarkers', nil)
end

return S
