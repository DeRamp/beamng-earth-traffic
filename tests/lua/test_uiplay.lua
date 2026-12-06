-- 2026-12-06 (Aidan: "when I load into earth I need to press esc first to see the UI"): after our pool cover holds the
-- loading screen, uiplay puts the UI router on 'play' at the fade-out (or a fallback), in freeroam only.
local uiplay = require('hwTraffic/uiplay')

local S = {}

local function setup(state, route)
  local calls = {}
  rawset(_G, 'core_gamestate', { state = { state = state } })
  rawset(_G, 'ui_router', {
    getCurrent = function() return route and { request = { name = route } } or nil end,
    navigate = function(name) calls[#calls + 1] = name; return { result = true, success = true } end,
  })
  uiplay.pending, uiplay.last = nil, nil
  return calls
end

local function teardown()
  rawset(_G, 'core_gamestate', nil)
  rawset(_G, 'ui_router', nil)
  uiplay.pending, uiplay.last = nil, nil
end

function S.fadeout_after_cover_goes_to_play()
  local calls = setup('freeroam', 'menu.mainmenu')
  T.eq(uiplay.onFadeout(), nil, 'no cover: a fade-out is not ours to act on')
  T.eq(#calls, 0, 'nothing navigated without a cover')
  uiplay.released(100)
  T.eq(uiplay.onFadeout(), 'navigated', 'after our cover the fade-out navigates')
  T.eq(calls[1], 'play', 'to the driving screen')
  T.eq(uiplay.onFadeout(), nil, 'once only')
  T.eq(#calls, 1, 'one navigate')
  teardown()
end

function S.fallback_when_no_fadeout_hook()
  local calls = setup('freeroam', nil)
  uiplay.released(100)
  T.eq(uiplay.update(102), nil, 'waits for the fade-out first')
  T.eq(uiplay.update(100 + uiplay.FALLBACK_S), 'navigated', 'then navigates by itself')
  T.eq(calls[1], 'play', 'to play')
  T.eq(uiplay.update(200), nil, 'and stops')
  teardown()
end

function S.leaves_other_ui_alone()
  local calls = setup('career', 'menu.careerPause')
  uiplay.released(0)
  T.eq(uiplay.onFadeout(), 'not freeroam', 'career keeps its own UI flow')
  calls = setup('freeroam', 'play')
  uiplay.released(0)
  T.eq(uiplay.onFadeout(), 'already play', 'already on play: no navigate')
  T.eq(#calls, 0, 'nothing navigated')
  rawset(_G, 'ui_router', nil)
  uiplay.released(0)
  T.eq(uiplay.onFadeout(), 'no router', 'an older game without ui_router: nothing, no error')
  rawset(_G, 'ui_router', { navigate = function() error('boom') end })
  uiplay.released(0)
  T.eq(uiplay.onFadeout(), 'failed', 'a router error is caught')
  teardown()
end

return S
