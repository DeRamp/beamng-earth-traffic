-- #123 (2026-12-06, Aidan, harness step 0 diag-skel-ak2 on AK-2 in Fairbanks): Earth set the car down facing 191 deg on
-- an east-west road that is a one-way eastbound carriageway (ne77c3ee0c724 -> ne19db01e2926). buildHere took the travel
-- direction from the car's heading, nearly perpendicular to the road, so it walked westbound against the one-way; both
-- walks stopped after 60 m ("against one-way"), the map fallback never reached MAP_MIN_M (300 m) and no traffic ever
-- loaded. The same run logged "corridorLoad.lua:246: attempt to index local 'pn' (a nil value)": a neighbour missing
-- from the graph's nodes.
-- Fixture: tests/lua/fixtures/earthroads/ak2_shortgraph.json, made by tools/harness/shortgraph_probe.lua ('after':
-- map.getMap() within 600 m of the player, 62 s after the place loaded).
local json = require('json')

local S = {}

local function fixture()
  local d = json.decode(T.readFile('tests/lua/fixtures/earthroads/ak2_shortgraph.json'))
  local a = d.after
  local nodes = {}
  for name, nd in pairs(a.getMap.nodes) do
    nodes[name] = { pos = vec3(nd.x, nd.y, nd.z), radius = nd.radius, links = nd.links }
  end
  return { nodes = nodes }, a.pose
end

-- the game's map module on the fixture graph: the nearest edge as the game finds it (2D is enough here)
local function useGraph(m)
  rawset(_G, 'map', {
    getMap = function() return m end,
    findClosestRoad = function(p)
      local bestA, bestB, bd
      for na, a in pairs(m.nodes) do
        for nb in pairs(a.links) do
          local bn = m.nodes[nb]
          if bn then
            local ex, ey = bn.pos.x - a.pos.x, bn.pos.y - a.pos.y
            local l2 = ex * ex + ey * ey
            local u = l2 > 0 and math.max(0, math.min(1, ((p.x - a.pos.x) * ex + (p.y - a.pos.y) * ey) / l2)) or 0
            local dd = (a.pos.x + u * ex - p.x) ^ 2 + (a.pos.y + u * ey - p.y) ^ 2
            if not bd or dd < bd then
              bd = dd
              if u < 0.5 then bestA, bestB = na, nb else bestA, bestB = nb, na end
            end
          end
        end
      end
      return bestA, bestB, bd and math.sqrt(bd)
    end,
  })
end

local function earth(E)
  rawset(_G, 'beamngEarth_api', {
    version = function() return 1 end, ready = function() return true end,
    toGame = function(_, _, h) return 0, 0, (h or 0) end,
    pose = function() return { lat = 64.8205, lon = -147.6941, alt = E.player.pos.z, heading = 191, camera = false } end,
  })
end

-- the player where Earth put him: facing 191 deg, across the eastbound one-way
local function setup()
  local E = require('engine_stub')
  local engineMap = rawget(_G, 'map')
  local m, pose = fixture()
  useGraph(m)
  earth(E)
  E.player = E.newVehicle(vec3(pose.x, pose.y, pose.z), vec3(pose.dx, pose.dy, 0), 0)
  return E, m, function() rawset(_G, 'map', engineMap); rawset(_G, 'beamngEarth_api', nil) end
end

local function length(cor) return cor.cways[cor.order[1]].line.length end

-- the first carriageway runs eastbound, with the one-way's traffic: every step past the player (the road there runs
-- east-west), and end to end
local function eastbound(cor)
  local pts = cor.cways[cor.order[1]].spec.points
  for i = 2, #pts do
    if math.abs(pts[i][1] - 280) < 200 and pts[i][1] < pts[i - 1][1] then return -1 end
  end
  return pts[#pts][1] - pts[1][1]
end

function S.ak2_sideways_start_follows_the_oneway()
  local _, _, restore = setup()
  local ok, err = pcall(function()
    local corridorLoad = require('hwTraffic/corridorLoad')
    local main = require('hwTraffic/main')
    local config = require('hwTraffic/config')
    local cor, why = corridorLoad.buildHere(config.v.usAhead_m, config.v.usBehind_m)
    T.ok(cor, 'a corridor: ' .. tostring(why))
    T.ok(length(cor) >= main.MAP_MIN_M, string.format('at least %d m long: %.0f m', main.MAP_MIN_M, length(cor)))
    T.ok(eastbound(cor) > 0, 'in the one-way\'s direction (eastbound): ' .. eastbound(cor))
    -- and the automatic map fallback loads it
    T.ok(main.mapFallback(true), 'map fallback loads: ' .. tostring(main.S.mapWhyLogged))
    T.ok(main.S.cor and main.S.cor.auto == 'map', 'map corridor loaded')
    main.unloadCorridor(true)
    main.S.mapWhyLogged = nil
  end)
  restore()
  if not ok then error(err, 0) end
end

-- a neighbour that is not in the graph's nodes (the reverse index or a link to a node Earth dropped): no error, the
-- walk goes on past it
function S.missing_neighbour_is_skipped()
  local _, m, restore = setup()
  local ok, err = pcall(function()
    local corridorLoad = require('hwTraffic/corridorLoad')
    local main = require('hwTraffic/main')
    m.nodes.ne77c3ee0c724.links.ghost = { drivability = 1, inNode = 'ghost', oneWay = false, speedLimit = 24.59 }
    local okB, cor, why = pcall(corridorLoad.buildHere, 15000, 5000)
    T.ok(okB, 'no Lua error: ' .. tostring(cor))
    T.ok(cor, 'a corridor: ' .. tostring(why))
    T.ok(length(cor) >= main.MAP_MIN_M, string.format('at least %d m long: %.0f m', main.MAP_MIN_M, length(cor)))
    T.ok(eastbound(cor) > 0, 'in the one-way direction (eastbound): ' .. eastbound(cor))
  end)
  restore()
  if not ok then error(err, 0) end
end

-- a graph that really ends near the player (Earth has loaded only 150 m round him): no corridor, and the log names why
function S.short_road_logs_why()
  local E, m, restore = setup()
  local ok, err = pcall(function()
    local main = require('hwTraffic/main')
    local diag = require('hwTraffic/diag')
    for name, nd in pairs(m.nodes) do
      if (nd.pos - E.player.pos):length() > 150 then m.nodes[name] = nil end
    end
    main.S.mapWhyLogged, main.S.mapWhyKey = nil, nil
    local function said()
      local n, line = 0, nil
      for _, l in ipairs(diag.recentLog(200)) do
        if l and l.msg and l.msg:find('no map fallback here', 1, true) then n, line = n + 1, l.msg end
      end
      return n, line
    end
    local n0 = said()
    T.ok(not main.mapFallback(true), 'nothing loaded on a short road')
    local n1, line = said()
    T.eq(n1, n0 + 1, 'logged once')
    T.ok(line and line:find('short: ahead graph edge at node', 1, true), 'the log says why: ' .. tostring(line))
    T.ok(tostring(main.S.mapWhyLogged):find('road graph only', 1, true), 'the debug page says why: '
      .. tostring(main.S.mapWhyLogged))
    -- the 3 s retry with the same stop: not logged again
    T.ok(not main.mapFallback(true), 'still nothing')
    T.eq((said()), n1, 'not logged again for the same stop')
    main.S.mapWhyLogged, main.S.mapWhyKey = nil, nil
  end)
  restore()
  if not ok then error(err, 0) end
end

return S
