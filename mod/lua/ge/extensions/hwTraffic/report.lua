-- hwTraffic report: the in-game bug report (2026-12-04). Ctrl + Alt + B (action hwTraffic_report, rebindable) or the
-- "Report a bug" button: the screenshot and the place are taken at once (before the window covers the view), the game
-- pauses, and a small window asks what went wrong. Send gives it to the helper (helper.lua), which sends it to the
-- stats server, which opens a public GitHub issue (DeRamp/beamng-earth-traffic). No token is in the mod.
--
-- What the public issue shows: the player's text, the category, the versions, map, car, region (US-UT), speed, FPS,
-- car counts and the mod's error lines. What only the private bundle holds (the server keeps it 90 days, readable with
-- the owner's key): the tails of the mod's logs, the game's warnings, the exact GPS position and the screenshot, each
-- only if its box is ticked. Everything is cleaned first (scrub.lua). A copy of what was sent is kept in
-- settings/hwTraffic/reports/<id>.json. Without the helper, Send opens the prefilled GitHub form in the browser instead
-- (feedback.lua).
local scrub = require('hwTraffic/scrub')

local M = {}

M.DIR = 'reports/'
M.TEXT_MAX = 2000
M.LOG_BYTES = 200 * 1024
M.GAME_ERRORS = 200
M.ISSUE_ERRORS = 20
M.PAUSE_ID = 'hwTraffic_report'
M.CATEGORIES = {
  { 'lanes', 'Cars in the wrong lanes' }, { 'popping', 'Cars popping in or out' }, { 'touched', 'I hit a fake car' },
  { 'stutter', 'Stutter or low FPS' }, { 'crash', 'Crash or error' }, { 'bridge', 'Bridge, rail or tunnel issue' },
  { 'other', 'Something else' },
}
M.BRIDGE_COLLECTOR_URL = 'https://beamng-earth-bridge-rail-fixes.yourlocalpcgamer.workers.dev/report'

local world, helper, feedback, helperinstall     -- injected (init)
local getInfo = nil                              -- function() -> situation (main.lua)
local win = nil
local im = nil

function M.init(deps)
  world, helper, feedback, helperinstall = deps.world, deps.helper, deps.feedback, deps.helperinstall
  getInfo = deps.situation
end

local function userName() return os.getenv and (os.getenv('USERNAME') or os.getenv('USER')) or nil end

local function readText(path)
  local rf = rawget(_G, 'readFile')
  if rf then
    local ok, t = pcall(rf, path)
    if ok and type(t) == 'string' then return t end
  end
  local okF, f = pcall(io.open, path, 'r')
  if okF and f then local t = f:read('*a'); f:close(); return t end
  return nil
end

local function realUserPath()
  local ok, up = pcall(function() return FS:getUserPath() end)
  return ok and type(up) == 'string' and up or nil
end

local function sta()
  local s = rawget(_G, 'simTimeAuthority')
  if type(s) == 'table' and type(s.pushPauseRequest) == 'function' and type(s.popPauseRequest) == 'function' then return s end
  return nil
end

-- ------------------------------------------------------------------ building the report (pure but for the reads)

-- The mod's own error lines from the log ring: what the public issue shows.
function M.errorLines(diagLog, user)
  local out = {}
  for _, e in ipairs(diagLog or {}) do
    if e.lvl == 'E' then out[#out + 1] = scrub.clean(string.format('[%s] %s', tostring(e.mod), tostring(e.msg)), user) end
  end
  while #out > M.ISSUE_ERRORS do table.remove(out, 1) end
  return out
end

local function cleanVersion(v)
  if type(v) ~= 'string' then return nil end
  local s = v:match('^v?([0-9]+%.[0-9]+%.[0-9]+[%w%.%-]*)$')
  return s
end

-- Deterministic dual-layer Bridge Fixes detection (booleans + version string only; zero local paths).
function M.detectBridgeFixes()
  local mod = package.loaded['beamngEarth/bugreport']
  local ext = rawget(_G, 'extensions')
  local extMod = type(ext) == 'table' and rawget(ext, 'beamngEarth_bugreport') or nil
  local gMod = rawget(_G, 'beamngEarth_bugreport')
  local br = (type(mod) == 'table' and mod)
    or (type(extMod) == 'table' and extMod)
    or (type(gMod) == 'table' and gMod)
    or nil

  local fsObj = rawget(_G, 'FS')
  local filePresent = false
  if fsObj and type(fsObj.fileExists) == 'function' then
    local okF, exists = pcall(fsObj.fileExists, fsObj, '/lua/ge/extensions/beamngEarth/bugreport.lua')
    filePresent = okF and exists == true
  end

  local api = (world and world.earth and world.earth()) or rawget(_G, 'beamngEarth_api')
  local opts = nil
  if type(api) == 'table' and type(api.addonOptions) == 'function' then
    local okO, got = pcall(api.addonOptions, 'beamng-earth-bridge-rail-fixes')
    if okO and type(got) == 'table' then opts = got end
  end

  local installed = (br ~= nil) or filePresent or (opts ~= nil and opts.installed == true)
  local state = 'not_installed'
  if installed then
    if opts and (opts.applyBridgeRailFixes == false or opts.enabled == false) then
      state = 'installed_disabled'
    else
      state = 'active'
    end
  end
  local brVer = br and (br.VERSION or br.ADDON_VERSION) or nil
  local optsVer = opts and (opts.version or opts.addonVersion) or nil
  local version = installed and (cleanVersion(brVer) or cleanVersion(optsVer)) or nil
  return { installed = installed, state = state, version = version }
end

-- The report and its private bundle. w: the window's state; info: feedback.collectInfo(); sit: the situation.
function M.build(w, info, sit, logs, errors, user)
  local rep = {
    id = w.id, text = scrub.clean(w.text or '', user):sub(1, M.TEXT_MAX), category = w.category,
    mod = info.modVersion, game = info.gameVersion, earth = sit.earth, map = info.map, vehicle = info.vehicle,
    region = sit.region, situation = { speed_kmh = sit.speed_kmh, fps = sit.fps, physics = sit.physics,
      models = sit.models, tier = sit.corridor }, errors = errors,
    gps = w.gps and w.pose ~= nil, screenshot = w.shot and w.shotFile ~= nil,
  }
  local bundle = { version = 1, at = os.date('!%Y-%m-%dT%H:%M:%SZ'), situation = sit }
  if w.category == 'bridge' then
    local bf = M.detectBridgeFixes()
    rep.addonId = 'hwTraffic'
    rep.sourceMod = 'hwTraffic'
    rep.bridgeFixesInstalled = bf.installed
    rep.bridgeFixesState = bf.state
    if bf.version then rep.bridgeFixesVersion = bf.version end
    bundle.bridge = {
      anchorId = w.anchorId and scrub.clean(tostring(w.anchorId), user) or nil,
      camera = w.cam,
      speedMs = sit and sit.speed_kmh and math.floor(sit.speed_kmh / 3.6 * 100 + 0.5) / 100 or nil,
    }
  elseif w.logs then
    bundle.logs = {}
    for k, v in pairs(logs or {}) do bundle.logs[k] = scrub.clean(scrub.tail(v, M.LOG_BYTES), user) end
  end
  if rep.gps then bundle.gps = { lat = w.pose.lat, lon = w.pose.lon, alt = w.pose.alt, heading = w.pose.heading, place = w.place } end
  rep.bundle = bundle
  return rep
end

-- ------------------------------------------------------------------ the window

-- Open (or close) the window. The screenshot and the place are taken now: the window opens next frame.
function M.toggle()
  if win then M.close(); return end
  local id = scrub.hex32()
  win = { id = id, text = '', category = 'other', logs = true, shot = true, gps = true, state = 'edit', frames = 0 }
  if helper and type(helper.poke) == 'function' then helper.poke() end
  if world then
    win.pose = world.pose()
    local api = world.earth()
    if api and api.place then local ok, pl = pcall(api.place); if ok then win.place = pl end end
  end
  win.sit = getInfo and select(2, pcall(getInfo)) or {}
  if type(win.sit) ~= 'table' then win.sit = {} end
  local cc = rawget(_G, 'core_camera')
  if cc and type(cc.getPosition) == 'function' then
    local okC, cp = pcall(cc.getPosition)
    local okF, cf = false, nil
    if cc.getForward then okF, cf = pcall(cc.getForward) end
    if okC and cp then
      win.cam = {
        pos = { math.floor((tonumber(cp.x) or 0) * 100 + 0.5) / 100,
                math.floor((tonumber(cp.y) or 0) * 100 + 0.5) / 100,
                math.floor((tonumber(cp.z) or 0) * 100 + 0.5) / 100 },
        forward = (okF and cf) and {
          math.floor((tonumber(cf.x) or 0) * 10000 + 0.5) / 10000,
          math.floor((tonumber(cf.y) or 0) * 10000 + 0.5) / 10000,
          math.floor((tonumber(cf.z) or 0) * 10000 + 0.5) / 10000,
        } or nil,
      }
    end
  end
  local core = rawget(_G, 'beamngEarth_core')
  if core and type(core.status) == 'function' then
    local okS, raw = pcall(core.status)
    if okS and type(raw) == 'string' then
      local fn = loadstring('return ' .. raw)
      if fn then
        local okT, st = pcall(fn)
        if okT and type(st) == 'table' and st.anchorId ~= nil then win.anchorId = tostring(st.anchorId) end
      end
    end
  end
  local shot = rawget(_G, 'createScreenshot2')
  if type(shot) == 'function' then
    pcall(function() if not FS:directoryExists('/settings/hwTraffic/reports') then FS:directoryCreate('/settings/hwTraffic/reports', true) end end)
    local rel = '/settings/hwTraffic/' .. M.DIR .. id
    if pcall(shot, { filename = rel, writeJPG = true, superSampling = 1 }) then win.shotFile = rel .. '.jpg' end
  end
  local s = sta()
  if s then win.paused = pcall(s.pushPauseRequest, M.PAUSE_ID) end
end
M.open = function() if not win then M.toggle() end end

function M.close()
  if win and win.paused then local s = sta(); if s then pcall(s.popPauseRequest, M.PAUSE_ID) end end
  win = nil
end

function M.isOpen() return win ~= nil end

local function collectLogs()
  if world and world.flush then pcall(world.flush) end
  local logs = {}
  for _, k in ipairs({ 'log', 'events' }) do
    local t = readText(world and world.userPath('logs/' .. k .. '.jsonl') or ('/settings/hwTraffic/logs/' .. k .. '.jsonl'))
    if t then logs[k] = t end
  end
  local game = readText('/beamng.log')
  if game then logs.game = table.concat(scrub.gameErrors(game, M.GAME_ERRORS), '\n') end
  return logs
end

local function saveCopy(rep)
  if world then pcall(world.writeJson, world.userPath(M.DIR .. rep.id .. '.json'), rep) end
end

function M.send()
  local w = win
  if not w or w.state == 'sending' then return end
  if #(w.text:gsub('%s', '')) < 3 then w.note = 'Say what went wrong first.'; return end
  local online = helper and helper.connected()
  if w.category == 'bridge' and online and (not w.gps or not w.pose or type(w.pose.lat) ~= 'number' or type(w.pose.lon) ~= 'number') then
    w.note = 'Bridge/rail/tunnel spot reports require your location (tick Attach my exact location while on BeamNG.Earth).'
    return
  end
  local user = userName()
  local info = feedback and feedback.collectInfo() or {}
  local diag = package.loaded['hwTraffic/diag']
  local errors = M.errorLines(diag and diag.recentLog(400) or {}, user)
  local rep = M.build(w, info, w.sit or {}, (w.category ~= 'bridge' and w.logs) and collectLogs() or {}, errors, user)
  saveCopy(rep)
  if not online then
    -- no helper: the browser's prefilled form, as before
    if feedback then
      local meta = w.category == 'bridge' and {
        bridgeFixesInstalled = rep.bridgeFixesInstalled,
        bridgeFixesState = rep.bridgeFixesState,
        bridgeFixesVersion = rep.bridgeFixesVersion,
        lat = rep.gps and w.pose and w.pose.lat or nil,
        lon = rep.gps and w.pose and w.pose.lon or nil,
      } or nil
      pcall(feedback.openIssue, rep.text, w.category, meta)
    end
    w.state, w.result = 'done', 'Opened GitHub in your browser: press Submit there to send it.'
    return
  end
  local up = realUserPath()
  w.state = 'sending'
  helper.request('report', { report = rep, screenshot = (rep.screenshot and up) and (up .. w.shotFile:sub(2)) or nil },
    function(r)
      if win ~= w then return end
      if r.ok and r.issue then
        w.state, w.issue = 'done', r.issue
        if type(r.issueUrl) == 'string' and r.issueUrl:match('^https://github%.com/') then
          w.issueUrl = r.issueUrl
        end
        w.result = (r.status == 'comment' and 'Added to issue #' or 'Sent as issue #') .. tostring(r.issue) .. '. Thank you!'
      elseif r.ok then
        w.state = 'done'
        w.result = r.status == 'queued' and 'Saved: the helper sends it as soon as it can.' or 'Sent. Thank you!'
      else
        w.state, w.result = 'edit', nil
        w.note = 'Could not send it: ' .. tostring(r.error or 'unknown error')
      end
    end)
end

local function wrapped(t) im.PushTextWrapPos(0); im.TextUnformatted(t); im.PopTextWrapPos() end

local function checkbox(label, v)
  local p = im.BoolPtr(v and true or false)
  im.Checkbox(label, p)
  return p[0] == true
end

-- Each frame (main.lua).
function M.draw()
  local w = win
  if not w then return end
  im = rawget(_G, 'ui_imgui') or im
  if not im then return end
  w.frames = w.frames + 1
  if w.frames < 2 then return end      -- (the screenshot is taken without the window in it)
  local vp = im.GetMainViewport and im.GetMainViewport()
  if vp then im.SetNextWindowPos(im.ImVec2(vp.Pos.x + vp.Size.x / 2, vp.Pos.y + vp.Size.y / 2), im.Cond_Appearing, im.ImVec2(0.5, 0.5)) end
  im.SetNextWindowSize(im.ImVec2(560, 0), im.Cond_Appearing)
  local keep = im.BoolPtr(true)
  if im.Begin('Report a traffic bug##hwTrafficReport', keep, im.WindowFlags_NoCollapse) then
    -- (an error in the body must never skip im.End(): logged once a window, and the window stays usable)
    local ok, err = pcall(M.drawBody, w)
    if not ok and not w.drawErr then
      w.drawErr = tostring(err)
      local d = package.loaded['hwTraffic/diag']
      if d and d.log then pcall(d.log, 'E', 'report', 'report window: %s', w.drawErr) end
    end
  end
  im.End()
  if not keep[0] then M.close() end
end

-- The window's contents (draw, inside Begin/End).
function M.drawBody(w)
  if w.state == 'done' then
    wrapped(w.result or 'Done.')
    if w.issue and im.Button('Open the issue##hwTrafficReport') then
      local web = rawget(_G, 'openWebBrowser')
      if web then
        local url = w.issueUrl or ('https://github.com/DeRamp/beamng-earth-traffic/issues/' .. tostring(w.issue))
        pcall(web, url)
      end
    end
    im.SameLine()
    if im.Button('Close##hwTrafficReport') then M.close() end
  else
    im.TextUnformatted('What went wrong?')
    if not w.buf then w.buf = im.ArrayChar(M.TEXT_MAX + 1, '') end
    if w.frames == 2 then im.SetKeyboardFocusHere() end
    im.InputTextMultiline('##hwTrafficReportText', w.buf, M.TEXT_MAX + 1, im.ImVec2(-1, 120))
    w.text = require('ffi').string(w.buf)
    for i, c in ipairs(M.CATEGORIES) do
      if i > 1 and (i - 1) % 3 ~= 0 then im.SameLine() end
      -- (RadioButton1 is BeamNG's (label, active) form; RadioButton2 takes an int pointer and threw every frame,
      -- which skipped Send and Cancel: in-game test 2026-12-04. A plain button if the binding differs.)
      local label = c[2] .. '##hwTrafficCat' .. c[1]
      local ok, hit = false, false
      if im.RadioButton1 then ok, hit = pcall(im.RadioButton1, label, w.category == c[1]) end
      if not ok then hit = im.Button((w.category == c[1] and '> ' or '') .. label) end
      if hit then w.category = c[1] end
    end
    im.Separator()
    if w.category ~= 'bridge' then
      w.logs = checkbox('Attach the mod\'s logs (recommended)##hwTrafficLogs', w.logs)
    end
    if w.shotFile then w.shot = checkbox('Attach a screenshot##hwTrafficShot', w.shot) end
    if w.pose then
      w.gps = checkbox(string.format('Attach my exact location (%.4f, %.4f)##hwTrafficGps', w.pose.lat, w.pose.lon), w.gps)
    end
    local online = helper and helper.connected()
    if w.category == 'bridge' then
      wrapped(online
        and 'Sends scrubbed GPS and screenshot (no logs or personal details) to the BeamNG.Earth Bridge Report Collector '
          .. '(beamng-earth-bridge-rail-fixes.yourlocalpcgamer.workers.dev) so maintainers can compare base-game vs '
          .. 'Bridge Fixes locations.'
        or 'The Traffic helper is not running, so Send opens the Bridge Report issue form in your browser instead '
          .. '(Bridge Fixes repo if installed, else Base Bridge Reports).')
    else
      wrapped(online
        and 'Becomes a public GitHub issue. Logs, location and screenshot are not shown in it: only the developer can '
          .. 'see them. Your user name and other personal details are removed first.'
        or 'The Traffic helper is not running, so Send opens the report form in your browser instead.')
    end
    if not online and helperinstall and helperinstall.available() then
      local st = helperinstall.state()
      if st and st.step ~= 'failed' then wrapped(st.text or '')
      elseif im.Button('Install the Traffic helper##hwTrafficReport') then helperinstall.start(helper) end
      if st and st.step == 'failed' then wrapped(st.text or '') end
    end
    if w.note then im.TextColored(im.ImVec4(1, 0.7, 0.3, 1), w.note) end
    if w.state == 'sending' then im.TextUnformatted('Sending...')
    else
      if im.Button((online and 'Send' or 'Open in browser') .. '##hwTrafficReport') then M.send() end
      im.SameLine()
      if im.Button('Cancel##hwTrafficReport') then M.close() end
    end
  end
end

return M
