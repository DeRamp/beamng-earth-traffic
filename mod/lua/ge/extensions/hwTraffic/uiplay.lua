-- hwTraffic uiplay: put the game UI back on the driving screen ('play' route) after our pool cover (2026-12-06).
--
-- Aidan 2026-12-06: "when I load into earth I need to press esc first to see the UI". main.lua coverStart holds the
-- loading screen (core_gamestate.requestEnterLoadingScreen 'hwTrafficPool') while the pool spawns, and nothing in the
-- game moves the UI router to 'play' afterwards (Station68 read of the game's Lua, notes
-- Documents\Claude\hwTraffic-ui-hidden-after-load.md):
--   * requestExitLoadingScreen only sends LoadingScreen {active=false}; the UI's ChangeState('menu', ['loading'])
--     that follows does nothing (no 'loading' state), so the UI stays where the loading screen left it;
--   * the stock game goes to 'play' after a load only from the freeroam wizard (freeroamConfigurator
--     onLoadingScreenFadeout -> ui_router.navigate('play')), Quick-Start, or a UI that boots mid-load. The Earth
--     main-menu tile does none of those (its vueRouter.push('play') never reaches the Lua router in his logs), so the
--     HUD came up only when he pressed ESC, 20-50 s after the screen went;
--   * mid-drive (mod switched on, pool respawn) our cover is the only loading screen: it hides the Angular screen
--     ('blank') and the exit never brings it back. Same symptom.
-- So after a cover we do what the wizard does: at the loading screen's fade-out (or FALLBACK_S after our release, if
-- no fade-out hook comes), and only in freeroam, navigate to 'play' unless the UI is already there.
local M = {}

M.FALLBACK_S = 4
M.pending = nil          -- { t = release time } after coverEnd, until we have looked once
M.last = nil             -- what the last check did: 'navigated', 'already play', 'not freeroam', 'no router', 'failed'

local function routeName(router)
  if type(router.getCurrent) ~= 'function' then return nil end
  local ok, e = pcall(router.getCurrent)
  if not ok or type(e) ~= 'table' then return nil end
  local r = e.request or e.resolved
  return type(r) == 'table' and r.name or nil
end

local function gameState()
  local gs = rawget(_G, 'core_gamestate')
  local st = gs and gs.state
  return type(st) == 'table' and st.state or nil
end

-- main.lua coverEnd: our loading-screen request is released (t = wall clock seconds)
function M.released(t) M.pending = { t = t } end

-- The check itself. Returns what it did (also kept in M.last).
function M.check()
  M.pending = nil
  local router = rawget(_G, 'ui_router') or (rawget(_G, 'extensions') and extensions.ui_router)
  local why
  if gameState() ~= 'freeroam' then why = 'not freeroam'          -- career, scenarios, garage: their own UI flow
  elseif type(router) ~= 'table' or type(router.navigate) ~= 'function' then why = 'no router'
  elseif routeName(router) == 'play' then why = 'already play'
  else
    local ok, res = pcall(router.navigate, 'play')
    why = (ok and (type(res) ~= 'table' or res.success ~= false)) and 'navigated' or 'failed'
  end
  M.last = why
  return why
end

-- The game's hook when the loading screen has faded out (as freeroamConfigurator uses it)
function M.onFadeout()
  if M.pending then return M.check() end
end

-- Every frame from main.lua: the fallback when no fade-out hook came
function M.update(t)
  if M.pending and t - M.pending.t >= M.FALLBACK_S then return M.check() end
end

return M
