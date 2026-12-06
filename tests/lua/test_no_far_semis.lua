-- Issue #91 (owner: "Semi trucks load in as far away box LOD models still"). Semis are off (config.t.semis, owner
-- 2026-12-04), but the far pseudo-cars (impostors.pseudoLook) still drew 8% trucks. Now none, the share goes to cars.
local config = require('hwTraffic/config')
local impostors = require('hwTraffic/impostors')

local S = {}

local function count()
  local n, trucks, bodies = 0, 0, {}
  for i = 1, 400 do
    for k = 1, 10 do
      local vr = impostors.pseudoLook(i, k)
      n = n + 1
      bodies[vr.body] = (bodies[vr.body] or 0) + 1
      if vr.body == 5 then trucks = trucks + 1 end
    end
  end
  return n, trucks, bodies
end

function S.no_far_semis_while_semis_are_off()
  local was = config.t.semis
  config.t.semis = false
  local n, trucks, bodies = count()
  T.eq(trucks, 0, 'no far semi with semis off')
  for b = 1, 4 do T.ok((bodies[b] or 0) > 0, 'body ' .. b .. ' still drawn') end
  -- sedan-like stays the most common, in about its old proportion (0.40 / 0.92)
  T.ok(math.abs(bodies[1] / n - 0.435) < 0.04, string.format('sedan share %.3f', bodies[1] / n))
  config.t.semis = true
  local _, trucksOn = count()
  T.ok(trucksOn > 0, 'semis on: far trucks again: ' .. trucksOn)
  config.t.semis = was
end

return S
