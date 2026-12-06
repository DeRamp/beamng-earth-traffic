-- Frame-time summaries in the log (owner's drive 2026-12-06: the whole picture stuttered and the log could not say
-- why: the 50 spikes it kept were all behind the loading screen, and nothing else about frame time was written).
local diag = require('hwTraffic/diag')

local S = {}

local function capture()
  local got = {}
  diag.onEvent = function(e) got[#got + 1] = e end
  return got
end

-- one frame: module times in ms (the timers diag.run fills), then the frame's whole time
local function frame(frameMs, mods)
  for name, ms in pairs(mods) do
    local t = diag.timers[name] or {}
    diag.timers[name] = t
    t.thisFrame = ms
  end
  diag.endFrame(frameMs, frameMs / 1000)
end

function S.one_perf_event_per_ten_seconds_names_the_long_frames()
  diag.reset()
  local got = capture()
  -- 20 s at 40 ms, every 5th frame 80 ms (a 0.2 s rhythm) with the model step the largest of ours
  for i = 1, 500 do       -- 24 s
    if i % 5 == 0 then frame(80, { model = 3, tiers = 0.5 }) else frame(40, { model = 0.1, tiers = 0.5 }) end
  end
  local perf = {}
  for _, e in ipairs(got) do if e.kind == 'perf' then perf[#perf + 1] = e end end
  diag.onEvent = nil
  T.eq(#perf, 2, 'one summary per 10 s (24 s of frames)')
  local p = perf[1]
  T.near(p.p50, 40, 1e-9, 'median frame')
  T.near(p.max, 80, 1e-9, 'longest frame')
  T.near(p.fps, 1000 / 48, 0.5, 'frames a second')
  T.ok(math.abs(p.long - p.frames / 5) <= 1, string.format('long frames counted: %d of %d', p.long, p.frames))
  T.eq(p.longBy.model, p.long, 'each long frame blamed on the model step')
  T.ok(p.mods[1]:find('^model 3%.00'), 'largest module first: ' .. p.mods[1])
end

function S.spikes_keep_the_latest_and_restart_after_loading()
  diag.reset()
  local got = capture()
  for _ = 1, 80 do frame(500, { fleet = 400 }) end          -- the loading screen
  T.eq(#diag.frame.spikes, 50, 'at most 50 kept')
  diag.driveStarts()
  T.eq(#diag.frame.spikes, 0, 'the drive starts a new list')
  frame(30, { model = 12 })
  T.eq(#diag.frame.spikes, 1, 'a spike in the drive is kept')
  local last = got[#got]
  diag.onEvent = nil
  T.eq(last.kind, 'spike', 'and logged')
  T.eq(last.top, 'model', 'with the module that took the most of it')
end

return S
