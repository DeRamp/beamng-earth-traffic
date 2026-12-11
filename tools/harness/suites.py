"""Test suites for tools/harness/run.py: plain Python lists of steps.

A step is one of:
  {'do': <harness command>, ...args}      sent through the mailbox; the run stops if the reply is not ok
                                           (add 'may_fail': True to carry on)
  {'wait': 'level' | 'player' | 'ready', 'timeout': s}   wait until the heartbeat says so
  {'sleep': s}                             let the game run (the watchdog keeps checking the heartbeat)
  {'mark': name}                           a marker in the telemetry stream
  {'from_reply': 'teleport', 'of': <step index>}  see FREEWAY below: send the previous lua result as teleport args
Suites marked earth=True need BeamNG.Earth (the Earth app started with the test user folder, docs/HARNESS.md).
"""
import hashlib
import os

# Owner 2026-12-03: "the tests take way too long". QUICK (the run.py default; --full for overnight): drives and
# perf phases at half length. 
QUICK = os.environ.get('HWT_QUICK') == '1'


LEVEL_WCUSA = '/levels/west_coast_usa/main.level.json'
LEVEL_EARTH = '/levels/beamng_earth/main.level.json'

# BeamNG.Earth's modding API (beamngEarth_api, Earth 1.10): teleport to lat, lon as the map's Go does
EARTH_GO = """
local api = rawget(_G, 'beamngEarth_api')
if not api then return false, 'beamngEarth_api missing (BeamNG.Earth not loaded?)' end
return api.teleport(%r, %r, 'harness')
"""

# Starts freeroam on a level (tries the APIs of recent BeamNG versions in turn).
LOAD_LEVEL = """
local lvl = %r
-- already on it (a batch: the game stayed open after the last suite): no reload
local cur = getMissionFilename and getMissionFilename() or ''
if cur ~= '' and lvl:find(cur:match('/levels/([^/]+)/') or '#none#', 1, true) and be:getPlayerVehicle(0) then return true end
local ok = pcall(function() freeroam_freeroam.startFreeroam(lvl) end)
if not ok then ok = pcall(function() core_levels.startLevel(lvl) end) end
return ok
"""

# Finds the fastest one-way road segment of the level's road graph (the freeway) and returns a pose on it.
FREEWAY = """
local m = map.getMap()
local best, bestScore
-- (probe M0, West Coast USA: a one-way link runs inNode -> outNode, and the link stored under node a never has
-- inNode == a; the best pick is a 120 km/h, 4-lane ("++++") segment of 472 m)
for _, n in pairs(m.nodes) do
  for _, l in pairs(n.links or {}) do
    local na, nb = m.nodes[l.inNode], m.nodes[l.outNode]
    if na and nb and l.oneWay then
      local d = na.pos:distance(nb.pos)
      local score = (l.speedLimit or 0) * 100 + math.min(d, 500)
      if d > 40 and (not bestScore or score > bestScore) then best, bestScore = { a = na.pos, b = nb.pos, v = l.speedLimit }, score end
    end
  end
end
if not best then return nil end
local mid = (best.a + best.b) * 0.5
local dir = (best.b - best.a):normalized()
return { x = mid.x, y = mid.y, z = mid.z, dx = dir.x, dy = dir.y, speedLimit = best.v }
"""

COMMON_SETUP = [
    # in memory only: auto mode off (the caps must not move during a run), no debug window, fixed traffic seed
    {'do': 'config', 'v': {'autoEnabled': False}, 't': {'showUI': False, 'showOverlays': False}, 'seed': 4242},
    # the game caps an unfocused window at 30 fps (fpsLimitBackground); off, it runs at about 100 (probe M0). This
    # writes the TEST user folder's settings.json only (the game runs with -userpath)
    {'do': 'lua', 'code': "settings.setValue('fpsLimitBackgroundEnabled', false); "
                          "return settings.getValue('fpsLimitBackgroundEnabled')"},
]


def stock_start(level=LEVEL_WCUSA):
    return COMMON_SETUP + [
        {'do': 'lua', 'code': LOAD_LEVEL % level, 'timeout': 60},
        {'wait': 'player', 'timeout': 300},
        {'sleep': 5},
        {'do': 'lua', 'code': FREEWAY, 'save': 'freeway'},
        {'do': 'teleport', 'args_from': 'freeway'},
        {'sleep': 5},
        {'do': 'buildHere', 'ahead': 8000, 'behind': 3000},
        {'sleep': 2},
        {'do': 'teleport', 's': 'here', 'shoulder': True},
        {'do': 'freeze', 'on': True},
        {'wait': 'ready', 'timeout': 120},
    ]


# all-US data runs (us=True): the corridor the game had loaded before the teleport (the start spot's road) must not
# count as the corridor here (audit-i90 2026-12-03 audited Kirkland): it is unloaded after the teleport, and the mod's
# own autoLoad then tries the road under the player every 3 s until Earth has loaded the ground and finds it
# (unloadCorridor clears S.W at once, and run.py's waits take only a heartbeat written after the last command, so the
# 'corridor' wait after this cannot pass on the old corridor: the fixed 5 s sleep that was here is gone)
US_LOAD = [{'do': 'lua', 'code': "if hwTraffic_main then hwTraffic_main.unloadCorridor() end return true", 'timeout': 10}]


EARTH_HERE = """
local lat, lon = %r, %r
local api = rawget(_G, 'beamngEarth_api')
local v = be:getPlayerVehicle(0)
if not (api and v) then return { done = false, why = 'no api or player' } end
local okR, ready = pcall(api.ready)
local okP, p = pcall(api.pose)
local here = okP and type(p) == 'table' and p.lat and math.abs(p.lat - lat) < 0.02 and math.abs(p.lon - lon) < 0.03
local pos = v:getPosition()
local hit = castRayStatic(vec3(pos.x, pos.y, pos.z + 3), vec3(0, 0, -1), 20)
local ground = hit ~= nil and hit < 20
return { done = (okR and ready and here and ground) and true or false, ready = okR and ready, here = here, hit = hit }
"""


def earth_start(lat=47.6075, lon=-122.1880, s='here', cw=None, hour=None, us=False):
    """BeamNG.Earth: go to lat, lon, let the mod load the corridor, park the player on its shoulder at s.

    hour: the game clock is set before the corridor loads, because the traffic model takes its clock (and the
    demand of that hour) once, when the corridor starts (main.startModel, world.todHour)."""
    clock = [{'do': 'setTime', 'hour': hour, 'play': False}] if hour is not None else []
    park = {'do': 'teleport', 's': s, 'shoulder': True}
    if cw:
        park['cw'] = cw
    return COMMON_SETUP + [
        {'do': 'lua', 'code': LOAD_LEVEL % LEVEL_EARTH, 'timeout': 60},
        {'wait': 'player', 'timeout': 600},
    ] + clock + [
        {'sleep': 3},
        {'do': 'lua', 'code': EARTH_GO % (lat, lon), 'timeout': 30},
        # the place loads and the player is set down: was a fixed 60 s, now polled (the car near the spot, ground
        # under it, then 5 s to settle)
        {'sleep': 8},
        {'poll': EARTH_HERE % (lat, lon), 'every': 1, 'max_s': 120, 'save': 'earth_here'},
        {'sleep': 5},
        # the all-US data if installed, else the mod loads the I-405 pack by itself (autoLoad). The Bellevue
        # point is beside the freeway, not on it (probe 2026-12-02: corridor loaded, onCorridor false), so
        # snap onto the corridor's shoulder before waiting for ready
    ] + (US_LOAD if us else [{'do': 'loadUS', 'may_fail': True}]) + [
        {'wait': 'corridor', 'timeout': 300},
    ] + clock + [
        park,
        {'do': 'freeze', 'on': True},
        {'wait': 'ready', 'timeout': 180},
    ]


EARTH_START = earth_start()

# A busy I-405 spot for swap counts: southbound s 21800 m (47.6499, -122.1872, by NE 40th St), 4 lanes, 1.6 km
# from the nearest ramps either side, HPMS AADT 106k (the NB pack is 6 km of 2 lanes at 27k), weekday 17:00 peak
# (the US data names its carriageways A/B, so park at the player's own spot: 'SB' failed on 2026-12-05)
I405_BUSY = {'lat': 47.6499, 'lon': -122.1872, 's': 'here', 'cw': None, 'hour': 17.0, 'us': True}

_LOD0_CHECK = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lod0_check.lua'), encoding='utf-8').read()
_LOD1_CHECK = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lod1_check.lua'), encoding='utf-8').read()

_MIRROR = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'mirror_probe.lua'), encoding='utf-8').read()

SUITES = {
    # only the setup (level, freeway, corridor, shoulder, freeze): use with --keep-game to look around by hand
    'setup': {'steps': stock_start()},
    # the same on BeamNG.Earth (I-405, Bellevue): use with --keep-game to look around
    'i405-setup': {'earth': True, 'steps': EARTH_START},

    # every change: the mod loads, traffic flows past the parked player, swaps happen, no regressions (about 5 min)
    'smoke': {
        'steps': stock_start() + [
            {'sleep': 20},                      # the pool spawns (one car per 0.5 s) and the model warms up
            {'do': 'record', 'on': True, 'near_m': 300, 'nearHz': 10, 'farHz': 1},
            {'mark': 'hold'},
            {'sleep': 180},
            {'do': 'record', 'on': False},
        ],
    },
    # first boot (owner 2026-12-05: the stats question on first boot): run.py moves the test folder's privacy.json
    # aside for this suite (fresh_privacy) and puts it back after; the welcome window must open on its own a few
    # seconds into the first drive, and nothing is saved as an answer while it is open
    'welcome': {
        'fresh_privacy': True,
        'steps': stock_start() + [
            {'poll': "local w = package.loaded['hwTraffic/welcome']; "
                     "return { done = w and w.isOpen() or false, pending = w and w.pending(), step = w and w.step() }",
             'every': 1, 'max_s': 60, 'save': 'welcome_open'},
            {'sleep': 1},
            {'do': 'screenshot', 'name': 'welcome'},
            {'do': 'lua', 'code': "local w = package.loaded['hwTraffic/welcome']; local s = package.loaded['hwTraffic/stats']; "
                                  "return { open = w.isOpen(), pending = w.pending(), consent = s.consent() }",
             'timeout': 10, 'save': 'welcome_state'},
        ],
    },
    # PROP_MIRROR (nearbuild.lua, in-game check pending): one LOD 0 model, wheels from both sides, mirror off and on
    'mirror': {
        'steps': stock_start() + [{'sleep': 30}] + [
            {'do': 'lua', 'code': _MIRROR % ('place', 0), 'timeout': 20, 'save': 'mirror_place'}, {'sleep': 3},
            {'do': 'lua', 'code': _MIRROR % ('cam', 1), 'timeout': 10}, {'sleep': 2}, {'do': 'screenshot', 'name': 'mirror_off_pos'},
            {'do': 'lua', 'code': _MIRROR % ('cam', -1), 'timeout': 10}, {'sleep': 2}, {'do': 'screenshot', 'name': 'mirror_off_neg'},
            {'poll': _MIRROR % ('mirror', 0), 'every': 2, 'max_s': 180, 'save': 'mirror_on'}, {'sleep': 3},
            {'do': 'lua', 'code': _MIRROR % ('cam', 1), 'timeout': 10}, {'sleep': 2}, {'do': 'screenshot', 'name': 'mirror_on_pos'},
            {'do': 'lua', 'code': _MIRROR % ('cam', -1), 'timeout': 10}, {'sleep': 2}, {'do': 'screenshot', 'name': 'mirror_on_neg'},
            {'do': 'lua', 'code': _MIRROR % ('restore', 0), 'timeout': 10, 'save': 'mirror_restore'},
        ],
    },
    # code reload in the running game: the pool and puppets are rebuilt with nothing left behind
    'reload': {
        'steps': stock_start() + [
            {'sleep': 20},
            {'do': 'record', 'on': True},
            {'sleep': 30},
            {'do': 'reload', 'save': 'reload1', 'timeout': 60},
            {'do': 'config', 'v': {'autoEnabled': False}, 't': {'showUI': False}, 'seed': 4242},
            {'do': 'buildHere', 'ahead': 8000, 'behind': 3000},
            {'sleep': 30},
            {'do': 'reload', 'save': 'reload2', 'timeout': 60},
            {'do': 'buildHere', 'ahead': 8000, 'behind': 3000},
            {'sleep': 30},
            {'do': 'record', 'on': False},
        ],
    },
    # swaps at speed: the player car drives itself along the freeway (many promotions and demotions)
    'swap-stress': {
        'steps': stock_start() + [
            {'do': 'freeze', 'on': False},
            {'do': 'teleport', 's': 'here', 'lane': 1, 'ahead': 50},
            {'do': 'drive', 'mode': 'traffic', 'speed_kmh': 100},
            {'sleep': 20},
            {'do': 'record', 'on': True, 'near_m': 300, 'nearHz': 10, 'farHz': 1},
            {'mark': 'drive'},
            {'sleep': 360},
            {'do': 'record', 'on': False},
            {'do': 'drive', 'mode': 'stop'},
        ],
    },
    # engine probes P1-P10 one after another, unattended; verdicts land in the run's outbox log
    'probes': {
        'steps': stock_start() + [{'sleep': 20}] + [
            s for pid in ('P2', 'P1', 'P3', 'P4', 'P7', 'P9', 'P10') for s in (
                {'do': 'probe', 'id': pid, 'may_fail': True},
                {'wait': 'probe_done', 'timeout': 300},
                {'do': 'probe', 'id': pid, 'result': True, 'save': 'probe_' + pid},
            )
        ],
    },
    # the puppet materials: one picture of the lineup for Claude to look at (the only suite that takes one)
    'materials': {
        'steps': stock_start() + [
            {'do': 'lua', 'code': "return require('hwTraffic/lineup').spawn and require('hwTraffic/lineup').spawn() or 'no lineup.spawn'",
             'may_fail': True},
            {'sleep': 5},
            {'do': 'lua', 'code': "local p = require('hwTraffic/puppets'); return p.matInfo"},
            {'do': 'screenshot', 'name': 'lineup'},
        ],
    },
    # 0.8 LOD 0: the game's simplified traffic models on rails. The pool spawns simple_traffic configs, LOD 0 model files
    # are built into settings/hwTraffic/near/, cars pass the parked player; tools/harness/lod0_check.lua reads it all
    # back (twice), two pictures for the look, then the same 60 s with LOD 0 off for the frame-time comparison.
    'lod0': {
        'steps': stock_start() + [
            {'sleep': 40},                      # pool spawn (17 x 0.5 s) + model builds (one file read per frame)
            {'do': 'record', 'on': True, 'near_m': 300, 'nearHz': 10, 'farHz': 1},
            {'mark': 'lod0_on'},
            {'sleep': 60},
            {'do': 'lua', 'code': _LOD0_CHECK, 'save': 'lod0_check_1'},
            {'do': 'screenshot', 'name': 'lod0_a'},
            {'sleep': 4},
            {'do': 'screenshot', 'name': 'lod0_b'},
            {'sleep': 60},
            {'do': 'lua', 'code': _LOD0_CHECK, 'save': 'lod0_check_2'},
            {'do': 'config', 't': {'nearTier': False}},
            {'mark': 'lod0_off'},
            {'sleep': 60},
            {'do': 'lua', 'code': _LOD0_CHECK, 'save': 'lod0_check_off'},
            {'do': 'record', 'on': False},
        ],
    },
    # BeamNG.Earth, one spot on I-405 (downtown Bellevue, capture.lua's default), 3 min: the first Earth check
    'i405-quick': {
        'earth': True,
        'steps': EARTH_START + [
            {'sleep': 30},
            {'do': 'record', 'on': True, 'near_m': 300, 'nearHz': 10, 'farHz': 1},
            {'mark': 'bellevue'},
            {'sleep': 180},
            {'do': 'record', 'on': False},
        ],
    },
    # BeamNG.Earth at a busy spot (I405_BUSY, PM peak): enough swaps (30+) to read swap_drop_in / swap_spin
    'i405-busy': {
        'earth': True,
        'steps': earth_start(**I405_BUSY) + [
            {'sleep': 30},
            {'do': 'record', 'on': True, 'near_m': 300, 'nearHz': 10, 'farHz': 1},
            {'mark': 'i405_sb_21800_17h'},
            {'sleep': 240},
            {'do': 'record', 'on': False},
        ],
    },
    # 'reload' on BeamNG.Earth (I-405, Bellevue): after a code reload the mod loads the corridor again by itself
    # (tryAutoLoad: the all-US data if installed, else the I-405 pack), so wait for it instead of buildHere
    'i405-reload': {
        'earth': True,
        'steps': EARTH_START + [
            {'sleep': 20},
            {'do': 'record', 'on': True},
            {'sleep': 30},
        ] + [
            s for n in (1, 2) for s in (
                {'do': 'reload', 'save': f'reload{n}', 'timeout': 60},
                {'do': 'config', 'v': {'autoEnabled': False}, 't': {'showUI': False}, 'seed': 4242},
                {'do': 'loadUS', 'may_fail': True},
                {'wait': 'corridor', 'timeout': 180},
                {'wait': 'ready', 'timeout': 180},
                {'sleep': 30},
            )
        ] + [{'do': 'record', 'on': False}],
    },
    # nightly on BeamNG.Earth: I-405 at three spots and three times of day (about 45 min)
    'i405-nightly': {
        'earth': True,
        'steps': COMMON_SETUP + [
            {'wait': 'player', 'timeout': 600},
            {'do': 'loadUS', 'may_fail': True},
            {'wait': 'ready', 'timeout': 300},
            {'do': 'record', 'on': True, 'near_m': 300, 'nearHz': 10, 'farHz': 1},
        ] + [
            s for hour in (8, 14, 17) for at in (2000, 12000, 22000) for s in (
                {'do': 'setTime', 'hour': hour, 'play': False},
                {'do': 'teleport', 's': at, 'shoulder': True},
                {'do': 'freeze', 'on': True},
                {'wait': 'ready', 'timeout': 180},
                {'mark': f'spot_{at}_{hour}h'},
                {'sleep': 240},
            )
        ] + [{'do': 'record', 'on': False}],
    },
}


# Performance (2026-12-02, 0.8.1-test frame-time report): every-frame frame times (perf.jsonl, mod_dev perf.lua) in
# phases that switch one thing at a time, on top of what Aidan plays with: preset Medium, debug window and overlays on
# (his config.json). Each phase gets PERF_SETTLE_S before its mark so the switch's own hitch is not counted.
PERF_PHASE_S = 45 if QUICK else 90
PERF_SETTLE_S = 8


def _q(s):
    """A phase length a suite sets itself, halved in QUICK like the default ones (not under 45 s: at about 100 fps
    that is still 4500 frames a phase; the A / B repeats of each suite show the drift)."""
    return max(45, s // 2) if QUICK else s
_AIDAN = {'preset': 'Medium', 't': {'debugMode': True, 'showUI': True, 'showOverlays': True, 'nearTier': True}}
PERF_PHASES = [
    ('aidan', _AIDAN),
    ('no_ui', {'t': {'showUI': False, 'showOverlays': False}}),
    ('no_ui_no_lod0', {'t': {'nearTier': False}}),
    ('no_ui_b', {'t': {'nearTier': True}}),
    ('aidan_b', {'t': {'debugMode': True, 'showUI': True, 'showOverlays': True}}),
]


def perf_phases(phases=PERF_PHASES, phase_s=PERF_PHASE_S, mod_off=True):
    steps = [{'do': 'perf', 'on': True}]
    # the switch itself (and its hitch) goes into a 'settle' phase the report leaves out
    for name, cfg in phases:
        steps += [{'mark': 'settle'}, {'do': 'config', **cfg}, {'sleep': PERF_SETTLE_S}, {'mark': name},
                  {'sleep': phase_s}]
    if mod_off:
        # the engine alone (mod off: our pool, puppets and LOD 0 objects deleted)
        steps += [{'mark': 'settle'}, {'do': 'enable', 'on': False}, {'sleep': PERF_SETTLE_S + 5}, {'mark': 'mod_off'},
                  {'sleep': phase_s},
                  {'do': 'enable', 'on': True}]
    return steps + [{'mark': 'end'}, {'do': 'perf', 'on': False}]


# the pool spawned and every LOD 0 model built (nearbuild idle), so the first phase is not still warming up
WAIT_WARM = {'do': 'lua', 'timeout': 10, 'code':
             "local nb = package.loaded['hwTraffic/nearbuild']; local f = package.loaded['hwTraffic/fleet']; "
             "return { build = nb and nb.busy() or false, pool = f and f.state, stats = nb and nb.stats }"}
# was 40 + 20 s fixed: now polled until the pool is full and the LOD 0 builder idle (at least 15 s, at most 120 s)
# (2026-12-06 night: 0.9's LOD 1 builds also count as busy(), so with every LOD 0 model cached the poll still ran out
# at 120 s while LOD 1 models were made.) Done once no pool car of the simplified model is still without a LOD 0 model.
_LOD0_LEFT = ("local left = 0; local cfgm = package.loaded['hwTraffic/config']; "
              "for _, e in ipairs((package.loaded['hwTraffic/real'] or {}).pool or {}) do "
              "if nb and cfgm and e.model == cfgm.SIMPLE_MODEL and e.config and e.vid and nb.done[e.config] == nil "
              "then left = left + 1 end end; ")
_WARM_DONE = WAIT_WARM['code'].replace(
    'return {', _LOD0_LEFT + 'return { lod0Left = left, done = (f and f.state == "ready" or false) and nb ~= nil and left == 0, ', 1)
_WARM = [{'sleep': 15}, {'poll': _WARM_DONE, 'every': 1, 'max_s': 120, 'save': 'warm'}]

# 0.9 LOD 1 made from LOD 0, and fades between LODs (tools/harness/lod1_check.lua, criteria in its header). Contrarian
# pass 2026-12-03 folded in: the cache is deleted first (else old files are judged and the builder never runs), the
# builds are waited for by polling (not a fixed sleep), lod1BuildMs goes back to 3 and the builder must be idle before
# the perf phases, farShown is sampled several times, the fade and pop checks are screenshot pairs at one camera, and
# the perf phases use the perf-parked preset (_AIDAN) in the order on / off / on_b so drift shows.
# the LOD 1 cache is cleared only when the builder code changed (it cost 3.5 min of rebuild every run): a stamp of
# the builder files' hash is kept beside the cache
def _builder_hash():
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'mod', 'lua', 'ge', 'extensions', 'hwTraffic')
    h = hashlib.sha1()
    for n in ('nearbuild.lua', 'meshlod.lua', 'daetrim.lua', 'nearmodels.lua'):
        p = os.path.join(root, n)
        if os.path.isfile(p):
            with open(p, 'rb') as f:
                h.update(f.read())
    # HWT_FRESH_LOD1=1 (run.py --fresh-lod1): a stamp that never matches, so the cache goes
    return h.hexdigest()[:12] + ('-fresh' if os.environ.get('HWT_FRESH_LOD1') == '1' else '')


_LOD1_STAMP = '/settings/hwTraffic/near/l1code.txt'
_LOD1_CLEAR = (
    "local want = '" + _builder_hash() + "'; local have = readFile('" + _LOD1_STAMP + "'); "
    "if have == want then return { removed = 0, kept = want } end; "
    "local n = 0; "
    "for _, pat in ipairs({ {'/settings/hwTraffic/near/', '*_l1v*.dae'}, {'/settings/hwTraffic/lod1/', '*.json'}, "
    "{'/settings/hwTraffic/near/', '*.json'} }) do "
    "for _, f in ipairs(FS:findFiles(pat[1], pat[2], 0, false, false) or {}) do FS:removeFile(f); n = n + 1 end end; "
    "writeFile('" + _LOD1_STAMP + "', want); "      # after the old files are gone (an aborted clear clears again)
    "return { removed = n }")
_LOD1_BUILT = (
    "local nb = package.loaded['hwTraffic/nearbuild']; local lod0, lod1 = 0, 0; "
    "for _, d in pairs(nb.done) do if d then lod0 = lod0 + 1 end end; "
    "for _ in pairs(nb.lod1) do lod1 = lod1 + 1 end; "
    "return { done = lod0 > 0 and not nb.busy() and lod1 >= lod0, lod0 = lod0, lod1 = lod1, busy = nb.busy(), "
    "stats = nb.lod1Stats }")
_LOD1_IDLE = (
    "local nb = package.loaded['hwTraffic/nearbuild']; return { done = not nb.busy(), stats = nb.lod1Stats }")
_FADE_HOLD = "package.loaded['hwTraffic/fade'].hold = {a}; return 'hold {a}'"


def _lod1_start():
    # the cache goes before the level loads, so nothing has read it yet (the player stays frozen on the shoulder
    # from stock_start, so the camera is the same for each screenshot pair below)
    st = stock_start()
    n = len(COMMON_SETUP)
    return st[:n] + [{'do': 'lua', 'code': _LOD1_CLEAR, 'save': 'lod1_clear'}] + st[n:]


SUITES['lod1'] = {
    'steps': _lod1_start() + [
        {'do': 'config', **_AIDAN},
        {'do': 'config', 'v': {'lod1BuildMs': 12}, 't': {'lod1FromNear': True, 'fadeMode': 'auto'}},
        {'sleep': 40},
        {'do': 'lua', 'code': _LOD1_CHECK, 'save': 'lod1_check_0', 'timeout': 30},
        # LOD 1 jobs start after every LOD 0 job: about 4 s of Lua per config, 15-20 configs
        {'poll': _LOD1_BUILT, 'every': 2, 'max_s': 600, 'save': 'lod1_built'},
        {'do': 'config', 'v': {'lod1BuildMs': 3}},
        {'do': 'record', 'on': True, 'near_m': 400, 'nearHz': 10, 'farHz': 1},
        {'mark': 'rec_start'},
        {'sleep': 20},
    ] + [
        # farShown at one instant can be 0 on an empty stretch: five samples, judge the max
        s for k in range(5) for s in (
            {'do': 'lua', 'code': _LOD1_CHECK, 'save': f'lod1_check_1_{k}', 'timeout': 30},
            {'sleep': 2},
        )
    ] + [
        {'do': 'screenshot', 'name': 'lod1_a'},
        {'sleep': 4},
        {'do': 'screenshot', 'name': 'lod1_b'},
        # fades: one camera, every LOD 0 / LOD 1 car at alpha 1 then 0.1; cars nearly gone in fade_low = the engine
        # takes the fade fields. The check runs while held so its field probe sees a faded object.
        {'do': 'config', 't': {'fadeStatic': 'instance'}},
        {'do': 'lua', 'code': _FADE_HOLD.format(a=1)},
        {'sleep': 1},
        {'do': 'screenshot', 'name': 'fade_full'},
        {'do': 'lua', 'code': _FADE_HOLD.format(a=0.1)},
        {'sleep': 1},
        {'do': 'screenshot', 'name': 'fade_low'},
        {'do': 'lua', 'code': _LOD1_CHECK, 'save': 'lod1_check_held', 'timeout': 30},
        {'do': 'lua', 'code': "package.loaded['hwTraffic/fade'].hold = nil; return 'released'"},
        {'do': 'config', 't': {'fadeStatic': 'off'}},
        {'sleep': 2},
        # pop: the same camera, near LOD 0 cars sent to LOD 1 (nearCap 0), before and after
        {'do': 'screenshot', 'name': 'pop_before'},
        {'do': 'config', 'v': {'nearCap': 0}},
        {'sleep': 1},
        {'do': 'screenshot', 'name': 'pop_after'},
        {'do': 'config', **_AIDAN},
        {'sleep': 20},
        {'do': 'lua', 'code': _LOD1_CHECK, 'save': 'lod1_check_2', 'timeout': 30},
        {'do': 'record', 'on': False},
        # perf: the builder must be idle, else its slices are in the numbers
        {'poll': _LOD1_IDLE, 'every': 2, 'max_s': 300, 'save': 'lod1_idle'},
    ] + perf_phases([
        ('lod1_on', {'t': {'lod1FromNear': True, 'fadeMode': 'auto'}}),
        ('lod1_off', {'t': {'lod1FromNear': False}}),
        ('lod1_on_b', {'t': {'lod1FromNear': True}}),
        ('fades_off', {'t': {'fadeMode': 'off'}}),
        ('fades_on_b', {'t': {'fadeMode': 'auto'}}),
    ], phase_s=PERF_PHASE_S, mod_off=False),
}

SUITES['perf-parked'] = {
    # West Coast USA, player parked on the shoulder: the steady cost of each tier with traffic flowing past
    'steps': stock_start() + [{'do': 'config', **_AIDAN}] + _WARM + perf_phases(),
}
SUITES['perf-drive'] = {
    # West Coast USA, the player drives itself at 100 km/h: swaps, LOD 0 builds of new looks, the corridor moving
    'steps': stock_start() + [
        {'do': 'config', **_AIDAN},
    ] + _WARM + [
        {'do': 'freeze', 'on': False},
        {'do': 'teleport', 's': 'here', 'lane': 1, 'ahead': 50},
        {'do': 'drive', 'mode': 'traffic', 'speed_kmh': 100},
        {'sleep': 10},
    ] + perf_phases(mod_off=False) + [{'do': 'drive', 'mode': 'stop'}],
}
# with the all-US data (Aidan's WA pack) the corridor is built from the road under the player and has its own
# carriageway ids and s (not the I-405 pack's 'SB' / 21800): park at the player's own spot
I405_BUSY_US = {'lat': 47.6499, 'lon': -122.1872, 's': 'here', 'cw': None, 'hour': 17.0, 'us': True}

SUITES['perf-i405'] = {
    'earth': True,
    # BeamNG.Earth, the busy I-405 spot at the PM peak with the all-US data (WA pack) when installed: Aidan's setup
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_AIDAN}] + _WARM + perf_phases(),
}
SUITES['perf-i405-drive'] = {
    'earth': True,
    # BeamNG.Earth, the player drives itself along I-405 (Earth tile streaming, corridor chunk moves, swaps at speed)
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_AIDAN}] + _WARM + [
        {'do': 'freeze', 'on': False},
        {'do': 'teleport', 's': 'here', 'lane': 1, 'ahead': 50},
        {'do': 'drive', 'mode': 'traffic', 'speed_kmh': 100},
        {'sleep': 10},
    ] + perf_phases(phase_s=_q(60), mod_off=False) + [{'do': 'drive', 'mode': 'stop'}],
}


# Pool size (Aidan, 2026-12-03: "how many are really needed?"): the same parked spot with 24, 12, 17 and 24 pool cars.
# Each phase reads the swap match counters (real.stats) before and after, so the cost in exact stand-ins shows too.
def _pool(n):
    return {'do': 'lua', 'timeout': 10, 'code':
            "local c = require('hwTraffic/config'); c.v.poolSize = %d; require('hwTraffic/fleet').resize(); "
            "return c.v.poolSize" % n}


POOL_STATS = ("local r = package.loaded['hwTraffic/real']; local f = package.loaded['hwTraffic/fleet']; "
              "local nm = package.loaded['hwTraffic/nearmodels']; "
              "local m = rawget(_G, 'hwTraffic_main'); local T = m and m.S and m.S.T; "
              "return { stats = r and r.stats, pool = r and #r.pool, fleet = f and f.state, "
              "relooks = nm and nm.stats.relooks, tiers = T and T.stats }")


def pool_phases(sizes=(24, 12, 17, 24), phase_s=_q(180)):
    steps = [{'do': 'config', **_AIDAN, 't': {'showUI': False, 'showOverlays': False, 'nearTier': True}},
             {'do': 'perf', 'on': True}]
    for i, n in enumerate(sizes):
        name = f'pool{n}' + ('_b' if n in sizes[:i] else '')
        # resize deletes only parked cars: a second call after 15 s catches the ones that were bound
        steps += [{'mark': 'settle'}, _pool(n), {'sleep': 15}, _pool(n), {'sleep': 15},
                  {'do': 'lua', 'code': POOL_STATS, 'save': name + '_start'},
                  {'mark': name}, {'sleep': phase_s},
                  {'do': 'lua', 'code': POOL_STATS, 'save': name + '_end'}]
    return steps + [{'mark': 'end'}, {'do': 'perf', 'on': False}]


SUITES['perf-pool'] = {
    'steps': stock_start() + [{'do': 'config', **_AIDAN}] + _WARM + pool_phases(),
}


# Which tier costs the engine time: perf-parked showed the mod at ~10.6 ms a frame against 4.9 ms off, but only ~1.2 ms
# of that in our Lua. One tier at a time switched off (West Coast USA, parked, debug window off).
PARTS_PHASES = [
    ('all', {**_AIDAN, 't': {'showUI': False, 'showOverlays': False, 'nearTier': True}}),
    ('no_lod2', {'v': {'impostorCap': 0}}),
    ('no_lod2_lod1', {'v': {'puppetCap': 0}, 't': {'nearTier': False}}),
    ('all_b', {'v': {'impostorCap': 2000, 'puppetCap': 100}, 't': {'nearTier': True}}),
    ('soft5', {'v': {'realSlots': 5}}),
    ('soft1', {'v': {'realSlots': 1}}),
    ('soft1_nostandby', {'v': {'standby': 0}}),
    ('all_c', {'v': {'realSlots': 10, 'standby': 2}}),
]
SUITES['perf-parts'] = {
    'steps': stock_start() + [{'do': 'config', **_AIDAN}] + _WARM + perf_phases(PARTS_PHASES, phase_s=_q(60)),
}


# The rest of the mod's engine cost (perf-parts: tiers and debug window ~1 ms, 10 -> 5 soft-body cars ~0.5 ms, yet
# mod on 11.2 ms vs off 6.5 ms): no soft-body cars at all (no promotions; the real ones are demoted as they pass),
# and the GE Lua allocation rate (perf.lua kb) for garbage collection time that no module timer sees.
PROBE_PHASES = [
    ('all', {**_AIDAN, 't': {'showUI': False, 'showOverlays': False, 'nearTier': True}}),
    ('soft0', {'t': {'noPromotions': True}, 'v': {'standby': 0}}),
    ('all_b', {'t': {'noPromotions': False}, 'v': {'standby': 2}}),
]
SUITES['perf-probe'] = {
    'steps': stock_start() + [{'do': 'config', **_AIDAN}] + _WARM + perf_phases(PROBE_PHASES, phase_s=_q(90)),
}


# Road audit (Aidan's overnight list, 2026-12-03): floating cars, cars off their lanes / off the road on I-90 by the
# Columbia, no traffic on the other carriageway. At each spot: audit_check.lua (our lines against the game's road
# graph, our road heights and drawn car heights against the surface, cars per carriageway) and a screenshot; then the
# player is moved 1.5 km on along the corridor (a chunk move, new Earth tiles) and the next spot is audited.
_AUDIT = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'audit_check.lua'), encoding='utf-8').read()
_PLAYER = {'preset': 'Medium', 't': {'debugMode': False, 'nearTier': True}}   # debug off, as a player has it
# where Aidan drove I-90 (his teleport 46.94, -120.08; the eastbound carriageway in the WA data is 80 m from it)
I90_VANTAGE = {'lat': 46.940717, 'lon': -120.079877, 's': 'here', 'cw': None, 'hour': 13.0, 'us': True}


def audit_spots(n=6, step_m=1500, tag='a'):
    steps = []
    for k in range(n):
        steps += [{'sleep': 45}, {'do': 'lua', 'code': _AUDIT, 'timeout': 30, 'save': f'audit_{tag}{k}'},
                  {'do': 'screenshot', 'name': f'audit_{tag}{k}'},
                  {'do': 'teleport', 's': 'here', 'ahead': step_m, 'shoulder': True}]
    return steps


SUITES['audit-i90'] = {
    'earth': True,
    'steps': earth_start(**I90_VANTAGE) + [{'do': 'config', **_PLAYER}] + _WARM + audit_spots(8),
}
SUITES['audit-i405'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + audit_spots(5),
}
# Owner 2026-12-03: "Cars often still aren't in their correct lanes. I-40 West of Albuquerque": the US data there
# switches between 2 and 3 lanes every few hundred metres (auxiliary lanes, corridor.anchorLanes). Eastbound at Unser
# Blvd, then 1.5 km on at each spot.
I40_ABQ = {'lat': 35.06665, 'lon': -106.78411, 's': 'here', 'cw': None, 'hour': 13.0, 'us': True}
SUITES['audit-i40-abq'] = {
    'earth': True,
    'steps': earth_start(**I40_ABQ) + [{'do': 'config', **_PLAYER}] + _WARM + audit_spots(4),
}


# Driving (Aidan, 2026-12-03: "find bugs while the player is moving"): the player drives itself along the corridor at
# 105 km/h (mod_dev autopilot.lua: ai.driveUsingPath on game-road nodes on our carriageway, drive.jsonl every second:
# corridor, lane, speed, cars per carriageway, drawn counts, moves / reloads, soft-body damage), frame times all the
# way (perf.jsonl), a road audit every 2 minutes, and the LOD 0 wheels / semi hitch probe once before setting off.
_MACRO = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'macro_probe.lua'), encoding='utf-8').read()
_WHEELS = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'wheel_probe.lua'), encoding='utf-8').read()


def drive_steps(minutes=8, audit_every_s=120, speed_kmh=105, shoulder=None, after_load=(), around_audit=None,
                keep_minutes=False):
    # around_audit: (steps before, steps after) each audit + screenshot (semi-pool pauses its frame-time sampling)
    pre, post = around_audit or ((), ())
    if QUICK and not keep_minutes:
        minutes, audit_every_s = min(minutes, 3), 60
    # Owner, watching drive 4 (2026-12-03): the parked test car held traffic up before it drove, then met little of
    # it, and pulled out into a car. So the traffic is loaded afresh right before (no queue left behind the car), and
    # the car starts in a lane at the drive speed, in the biggest gap of the flow (autopilot launch).
    steps = [{'do': 'lua', 'code': _WHEELS, 'timeout': 30, 'save': 'wheels'}] + US_LOAD + [
             {'wait': 'corridor', 'timeout': 120}, {'sleep': 3}] + list(after_load) + [
             {'do': 'freeze', 'on': False},
             {'do': 'perf', 'on': True}, {'mark': 'drive'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': speed_kmh, 'launch': not shoulder, 'shoulder': shoulder}]
    for k in range(max(1, int(minutes * 60 // audit_every_s))):
        steps += [{'sleep': audit_every_s}] + list(pre) + [
                  {'do': 'lua', 'code': _AUDIT, 'timeout': 30, 'save': f'audit_d{k}'},
                  {'do': 'lua', 'code': _MACRO, 'timeout': 30, 'save': f'macro_d{k}'},
                  {'do': 'screenshot', 'name': f'drive_{k}'}] + list(post)
    return steps + [{'do': 'autopilot', 'on': False}, {'mark': 'end'}, {'do': 'perf', 'on': False}]


SUITES['drive-i90'] = {
    'earth': True,
    'steps': earth_start(**I90_VANTAGE) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(),
}
SUITES['drive-i405'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(),
}

_GAPS = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'gap_probe.lua'), encoding='utf-8').read()
# road-graph gaps and far heights round the I-90 start (drive-i90 2026-12-03 findings)
SUITES['gap-i90'] = {
    'earth': True,
    'steps': earth_start(**I90_VANTAGE) + [{'do': 'config', **_PLAYER}] + _WARM + [
        {'do': 'lua', 'code': _GAPS, 'timeout': 60, 'save': 'gaps'},
        {'do': 'screenshot', 'name': 'gaps'}],
}
# the same busy I-405 stretch at night: lights on soft bodies, LOD 0 beams, LOD 2 lights, crashes in dense traffic
SUITES['drive-i405-night'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=21.5)) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=6),
}


# 0.11.0 earthlights.lua (Aidan 2026-12-05): BeamNG.Earth's distant traffic lights off on our highways only. Night on
# I-405 with Earth's lights forced on (its trafficvisuals module, as the graphics setting does), then each mode for
# 40 s: Earth's visible count must drop with 'ours' but not to 0 (side streets keep theirs), 'all' must reach ~0,
# and 'leave' must give them back. Contrarian notes: Earth's lights also need gameplay traffic 'on' (worldtraffic
# starts it) and its own 2 s fades, hence the long holds; a count from status() is lights admitted, not pixels, so
# screenshots go with each phase.
_EARTH_LIGHTS_ON = ("local c = rawget(_G, 'beamngEarth_core'); local tv = c and c._trafficvisuals; "
                    "if not tv then return 'no trafficvisuals' end tv.setEnabled(true); tv.setQuality('high'); return true")
_EARTH_LIGHTS_STATUS = ("local c = rawget(_G, 'beamngEarth_core'); local tv = c and c._trafficvisuals; "
                        "local el = package.loaded['hwTraffic/earthlights']; "
                        "local gt = rawget(_G, 'gameplay_traffic'); "
                        "return { earth = tv and tv.status() or 'none', ours = el and el.summary() or 'none', "
                        "traffic = gt and gt.getState() or 'none' }")


def _earth_lights_phase(mode):
    return [{'do': 'config', 't': {'earthLights': mode}}, {'sleep': 40},
            {'do': 'lua', 'code': _EARTH_LIGHTS_STATUS, 'timeout': 10, 'save': f'lights_{mode}'},
            {'do': 'screenshot', 'name': f'lights_{mode}'}]


SUITES['earthlights-night-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=22.0)) + [{'do': 'config', **_PLAYER}] + _WARM + [
        {'do': 'lua', 'code': _EARTH_LIGHTS_ON, 'timeout': 10, 'save': 'lights_on'}]
        + _earth_lights_phase('leave') + _earth_lights_phase('ours') + _earth_lights_phase('all')
        + _earth_lights_phase('leave'),
}

# Aidan 2026-12-05: on freeways BeamNG.Earth did not build, our cars are far lights only (lanefix.unbuilt). Downtown LA
# I-110 (the plan's no-surface roads), with I-405 as the control where Earth builds every lane: how many cars count as
# unbuilt, how many models are near the player, and a screenshot each at night.
_UNBUILT_STATUS = ("local m = rawget(_G, 'hwTraffic_main'); local S = m and m.S; local lf = package.loaded['hwTraffic/lanefix']; "
                   "local near, lod1 = 0, 0; for _ in pairs(S and S.nearSet or {}) do near = near + 1 end "
                   "for _ in pairs(S and S.lod1Set or {}) do lod1 = lod1 + 1 end "
                   "return { unbuilt = S and S.T and S.T.stats.unbuilt, near = near, lod1 = lod1, "
                   "checks = lf and lf.stats.checks, far = lf and lf.stats.far, none = lf and lf.stats.none, "
                   "used = lf and lf.stats.used }")
LA_I110_US = {'lat': 34.04315, 'lon': -118.27255, 's': 'here', 'cw': None, 'hour': 22.0, 'us': True}


def _unbuilt_phase(name):
    return [{'sleep': 30}, {'do': 'lua', 'code': _UNBUILT_STATUS, 'timeout': 10, 'save': f'unbuilt_{name}'},
            {'do': 'screenshot', 'name': f'unbuilt_{name}'}, {'sleep': 30},
            {'do': 'lua', 'code': _UNBUILT_STATUS, 'timeout': 10, 'save': f'unbuilt_{name}_2'}]


SUITES['unbuilt-la-i110'] = {
    'earth': True,
    'steps': earth_start(**LA_I110_US) + [{'do': 'config', **_PLAYER}] + _WARM + _unbuilt_phase('la_i110'),
}
SUITES['unbuilt-i405-control'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=22.0)) + [{'do': 'config', **_PLAYER}] + _WARM
    + _unbuilt_phase('i405'),
}

# Owner 2026-12-03: "I went up an on ramp and it slowed the game way down for a few seconds while it loaded in the
# traffic data". Frame times while the road is loaded afresh with the data files not cached (as on a new motorway),
# twice, then the I-405 drive with the swap watch.
_RELOAD_COLD = ("local cl = package.loaded['hwTraffic/corridorLoad']; if cl then cl.usReload() end "
                "if hwTraffic_main then hwTraffic_main.unloadCorridor() end return true")


def load_steps():
    steps = [{'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': 'idle'}, {'sleep': 15}]
    for k in (1, 2):
        steps += [{'mark': f'reload{k}'}, {'do': 'lua', 'code': _RELOAD_COLD, 'timeout': 10}, {'sleep': 2},
                  {'wait': 'corridor', 'timeout': 120}, {'sleep': 15}]
    return steps + [{'mark': 'loaded'}, {'sleep': 5}, {'do': 'perf', 'on': False}]


SUITES['load-i405'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + load_steps() + drive_steps(minutes=6),
}

# Owner 2026-12-03: "do driving tests of a variety of different traffic situations". With the existing drive-i405
# (17:00 jam), drive-i405-night and drive-i90 (rural, 13:00): midday free flow, the empty early morning, and I-5
# through downtown Seattle at the morning peak (lane drops, left exits, ramps every few hundred metres).
I5_DOWNTOWN_US = {'lat': 47.620563, 'lon': -122.328659, 's': 'here', 'cw': None, 'hour': 8.0, 'us': True}
SUITES['drive-i405-noon'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=6),
}
SUITES['drive-i405-early'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=4.5)) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=5),
}
SUITES['drive-i5-am'] = {
    'earth': True,
    'steps': earth_start(**I5_DOWNTOWN_US) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=6),
}

# Owner's driving style (2026-12-03): "I often drive faster than traffic in the shoulder. Either oncoming or opposing",
# and "When I'm driving fast beside stop and go traffic, the game often stutters ... coming from the real cars". The
# I-405 17:00 jam, the test car at 90 km/h on the right shoulder, then on the median shoulder (beside the oncoming
# carriageway). Watch: frame times (perf.jsonl), soft bodies spawned and dropped, swaps.
SUITES['drive-shoulder-jam'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=4, speed_kmh=90,
                                                                                               shoulder='right'),
}
SUITES['drive-median-jam'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=4, speed_kmh=90,
                                                                                               shoulder='left'),
}


# ------------------------------------------------------------------ bug hunt (2026-12-03, G1-G8)
# The ranked in-game tests from the bug-class review ("hwTraffic: bug classes, predicted bugs and ranked tests").
# G1 shoulder is drive-shoulder-jam + drive-median-jam + drive-i405 (control, in lane, same spot and hour).
_HOP = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'hop_probe.lua'), encoding='utf-8').read()
_CRASH = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'crash_probe.lua'), encoding='utf-8').read()


def hop_samples(tag, n=15, every=3):
    return [s for k in range(n) for s in ({'sleep': every}, {'do': 'lua', 'code': _HOP, 'timeout': 30,
                                                                'save': f'hop_{tag}_{k:02d}'})]


def hop(lat, lon, tag, n=15, every=3):
    """Teleport with BeamNG.Earth's own API (the ground streams in there) and watch what is drawn for n x every s."""
    return [{'do': 'lua', 'code': _HOP, 'timeout': 30, 'save': f'hop_{tag}_before'},
            {'mark': f'hop_{tag}'},
            {'do': 'lua', 'code': EARTH_GO % (lat, lon), 'timeout': 30}] + hop_samples(tag, n, every)


def earth_go_corridor(lat, lon, hour=None):
    """Like earth_start on a level already loaded: go there, load the corridor afresh, park on its shoulder."""
    clock = [{'do': 'setTime', 'hour': hour, 'play': False}] if hour is not None else []
    return clock + [
        {'do': 'lua', 'code': EARTH_GO % (lat, lon), 'timeout': 30},
        {'sleep': 8},
        {'poll': EARTH_HERE % (lat, lon), 'every': 3, 'max_s': 120, 'save': 'earth_here'},
        {'sleep': 5}] + US_LOAD + [
        {'wait': 'corridor', 'timeout': 300},
        {'do': 'teleport', 's': 'here', 'shoulder': True},
        {'do': 'freeze', 'on': True},
        {'wait': 'ready', 'timeout': 180}]


# the US data sets each carriageway's truck share (usdata, micro ms.truckShare): config truckShare is only the fallback
_SEMI_SHARE = ("local S = hwTraffic_main and hwTraffic_main.S; local n = 0; if S and S.W then "
               "for _, id in ipairs(S.W.cor.order) do S.W.mic[id].truckShare = 0.5; n = n + 1 end end; return n")
# G2: semis. Half the trucks semis (truckShare 0.5), midday I-405 drive: every semi bind against the game's own
# coupler hook (events 'coupled' / 'decoupled', main.onCouplerAttached).
SUITES['semi-hitch'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}]
    + _WARM + [{'do': 'lua', 'code': _HOP, 'timeout': 30, 'save': 'semis_before'}]
    + drive_steps(minutes=4, after_load=[{'do': 'lua', 'code': _SEMI_SHARE, 'timeout': 10, 'save': 'semi_share'}])
    + [{'do': 'lua', 'code': _HOP, 'timeout': 30, 'save': 'semis'}],
}
# G3: swaps on a grade. I-40 eastbound down Nine Mile Hill (about 5 %), west of Albuquerque, 13:00. Also the owner's
# "wrong lanes, I-40 west of Albuquerque" on the screenshots.
I40_HILL = {'lat': 35.05226, 'lon': -106.85323, 's': 'here', 'cw': None, 'hour': 13.0, 'us': True}
SUITES['grade-swaps'] = {
    'earth': True,
    'steps': earth_start(**I40_HILL) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=4),
}
# G4: teleports. From the I-405 start: 2 km on along it, 20 km on (Renton), then 2,000 km to I-40 at Albuquerque.
SUITES['teleport-sweep'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + [{'do': 'freeze', 'on': False}]
    + hop(47.632023, -122.188205, '2km') + hop(47.479633, -122.20174, '20km')
    + hop(35.06665, -106.78411, 'abq', n=20),
}
# G5: beside the motorway (owner: "near a highway but not on it, I can't see any traffic"): 150 m west of I-405, then
# 400 m west, then back onto it.
SUITES['beside-road'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + [{'do': 'freeze', 'on': False}]
    + hop(47.632023, -122.190205, 'w150', n=12) + hop(47.632023, -122.193505, 'w400', n=12)
    + hop(47.632023, -122.188205, 'back', n=10),
}
# G6: a crashed soft body. Drive in lane, throw the nearest soft body sideways, stop; it must stay a soft body while
# the player is within 300 m, and go once he has left (600 m on).
SUITES['crash-hold'] = {
    'earth': True,
    # 17:00 (the jam): soft bodies round the player at a stop; noon free flow had none 20-200 m away (run 12:09).
    # The kick is polled until there is one.
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM
    + drive_steps(minutes=1)[:-3] + [
        {'do': 'autopilot', 'on': False}, {'do': 'freeze', 'on': True}, {'sleep': 2},
        {'poll': "CRASH_MODE = 'kick'\n" + _CRASH, 'every': 3, 'max_s': 60, 'save': 'crash_kick'},
        {'sleep': 0.5}, {'do': 'lua', 'code': "CRASH_MODE = 'look'\n" + _CRASH, 'timeout': 30, 'save': 'crash_look_0s5'}]
    + [s for k in range(10) for s in ({'sleep': 5}, {'do': 'lua', 'code': "CRASH_MODE = 'look'\n" + _CRASH,
                                                     'timeout': 30, 'save': f'crash_look{k:02d}'})]
    + [{'do': 'teleport', 's': 'here', 'ahead': 600, 'shoulder': True}]
    + [s for k in range(6) for s in ({'sleep': 5}, {'do': 'lua', 'code': "CRASH_MODE = 'look'\n" + _CRASH,
                                                    'timeout': 30, 'save': f'crash_gone{k:02d}'})]
    + [{'mark': 'end'}, {'do': 'perf', 'on': False}],
}
# G7: the I-40 audit by Earth teleports (audit-i40-abq teleported along the line onto unloaded ground, z 0).
SUITES['audit-i40-hops'] = {
    'earth': True,
    'steps': earth_start(**I40_ABQ) + [{'do': 'config', **_PLAYER}] + _WARM + [
        s for k, (la, lo) in enumerate([(35.03086, -106.95073), (35.05226, -106.85323), (35.09346, -106.73086)])
        for s in earth_go_corridor(la, lo) + [{'sleep': 30}, {'do': 'lua', 'code': _AUDIT, 'timeout': 30,
                                                                'save': f'audit_h{k}'},
                                              {'do': 'screenshot', 'name': f'audit_h{k}'}]],
}


# Owner 2026-12-03: "I've noticed huge lag spikes when first loading in a highway, these should load in gentler and
# without stuttering". Every other suite turns perf on after the pool is spawned and the LOD 0 models are loaded, so
# none saw this. Frame times from the moment the player exists: the map start, the first corridor, the pool spawn and
# the first LOD 0 / LOD 1 models (phase 'first'), then a jump to another motorway (the I-40 data is not cached:
# 'second'), sitting still both times, then 60 s of driving.
def first_load_steps(old=False):
    # old: the loading as it was before (pool spawned while driving, LOD objects all in one frame), for the comparison
    was = [{'do': 'config', 'v': {'newObjectsPerFrame': 100000}, 't': {'poolCover': False}}] if old else []
    return COMMON_SETUP + was + [
        {'do': 'lua', 'code': LOAD_LEVEL % LEVEL_EARTH, 'timeout': 60},
        {'wait': 'player', 'timeout': 600},
        {'do': 'perf', 'on': True}, {'mark': 'start'},
        {'do': 'config', **_PLAYER},
        {'do': 'setTime', 'hour': 17.0, 'play': False},
        {'mark': 'first'},
        {'do': 'lua', 'code': EARTH_GO % (I405_BUSY_US['lat'], I405_BUSY_US['lon']), 'timeout': 30},
        {'sleep': 8},
        {'poll': EARTH_HERE % (I405_BUSY_US['lat'], I405_BUSY_US['lon']), 'every': 3, 'max_s': 120, 'save': 'earth_here'},
        {'wait': 'corridor', 'timeout': 300},
        {'poll': _WARM_DONE, 'every': 3, 'max_s': 120, 'save': 'warm'},
        {'sleep': 10},
        {'mark': 'second'},
        {'do': 'lua', 'code': EARTH_GO % (I40_ABQ['lat'], I40_ABQ['lon']), 'timeout': 30},
        {'sleep': 8},
        {'poll': EARTH_HERE % (I40_ABQ['lat'], I40_ABQ['lon']), 'every': 3, 'max_s': 120, 'save': 'earth_here2'},
        {'wait': 'corridor', 'timeout': 300},
        {'sleep': 20},
        {'do': 'teleport', 's': 'here', 'shoulder': True},
        {'mark': 'drive'},
        {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True},
        {'sleep': 60},
        {'do': 'autopilot', 'on': False}, {'mark': 'end'}, {'do': 'perf', 'on': False},
    ]


SUITES['first-load'] = {'earth': True, 'steps': first_load_steps()}
SUITES['first-load-old'] = {'earth': True, 'steps': first_load_steps(old=True)}


# Owner 2026-12-03 approved bug classes for the afternoon hunt: the player and the game doing awkward things in the
# middle of a drive. After each event, hop samples (hop_probe.lua: drawn counts, pool states, Lua errors per module,
# heap). A bug shows as errors > 0, a pool state stuck ('lost', fewer bound than before for good), soft 0 / lod0 0
# for the rest of the drive, a heap that keeps growing, or stale cars (> 5 km).
_CHAOS = {
    'reset': "local v = be:getPlayerVehicle(0); v:queueLuaCommand('obj:requestReset(RESET_PHYSICS)'); return true",
    'pause_on': "simTimeAuthority.pause(true); return true",
    'pause_off': "simTimeAuthority.pause(false); return true",
    'slow_on': "simTimeAuthority.set(0.25); return true",
    'slow_off': "simTimeAuthority.set(1); return true",
    # a 1.5 s stall in GE Lua (a hitch as from a big load)
    'hitch': "local t = os.clock(); while os.clock() - t < 1.5 do end; return true",
    # the game's own traffic spawned while ours runs (the mod's takeover adopts them into our pool: expected). The
    # step records the counts; the cars are deleted by id afterwards, which also exercises real.vehicleDestroyed
    'game_traffic': "rawset(_G, '__hwtObjs0', be:getObjectCount()); if gameplay_traffic and gameplay_traffic.setupTraffic "
                    "then gameplay_traffic.setupTraffic(4) return { objs = be:getObjectCount() } end return false",
    'game_traffic_off': "local real = package.loaded['hwTraffic/real']; local n, gt = 0, {}; "
                        "if gameplay_traffic and gameplay_traffic.getTrafficList then "
                        "for _, id in ipairs(gameplay_traffic.getTrafficList() or {}) do gt[id] = true end end "
                        "local fleet = package.loaded['hwTraffic/fleet']; local ours = {}; "
                        "for _, it in ipairs(fleet and fleet.items or {}) do if it.vid then ours[it.vid] = true end "
                        "if it.trailerVid then ours[it.trailerVid] = true end end "
                        "for _, e in ipairs(real and real.pool or {}) do if not ours[e.vid] then gt[e.vid] = true end end "
                        "local me = be:getPlayerVehicleID(0); for id in pairs(gt) do local o = be:getObjectByID(id); "
                        "if o and id ~= me then o:delete(); n = n + 1 end end "
                        "return { deleted = n, objs0 = rawget(_G, '__hwtObjs0'), objs = be:getObjectCount() }",
    # switch to another car beside the road and back (the old one held by its brakes meanwhile)
    'switch': "local p = be:getPlayerVehicle(0); local pos, d = p:getPosition(), p:getDirectionVector(); "
              "rawset(_G, '__hwtOld', p:getId()); local side = vec3(d.y, -d.x, 0):normalized() * 6; "
              "local v = core_vehicles.spawnNewVehicle('pickup', { pos = pos + side + vec3(0, 0, 0.5), "
              "rot = quatFromDir(vec3(d.x, d.y, 0)), autoEnterVehicle = true }); "
              "rawset(_G, '__hwtNew', v and v:getId()); return rawget(_G, '__hwtNew') or false",
    'switch_back': "local o = be:getObjectByID(rawget(_G, '__hwtOld') or -1); if o then be:enterVehicle(0, o) end; "
                   "local n = be:getObjectByID(rawget(_G, '__hwtNew') or -1); if n then n:delete() end; return o ~= nil",
    # free camera 2 km up the road, then back to the camera it was
    'freecam': "rawset(_G, '__hwtCam', core_camera.getActiveCamName(0)); core_camera.setByName(0, 'free'); "
               "local p = be:getPlayerVehicle(0):getPosition(); "
               "core_camera.setPosition(0, p + vec3(1400, 1400, 60)); return rawget(_G, '__hwtCam') or true",
    'freecam_off': "core_camera.setByName(0, rawget(_G, '__hwtCam') or 'orbit'); return true",
    # autopilot.stop only lets go of the inputs: hold the car where it is (and let go again before driving on)
    'park': "be:getPlayerVehicle(0):queueLuaCommand(\"input.event('brake', 1, 2) input.event('parkingbrake', 1, 2)\"); "
            "return true",
    'unpark': "be:getPlayerVehicle(0):queueLuaCommand(\"input.event('brake', 0, 2) input.event('parkingbrake', 0, 2)\"); "
              "return true",
}


def chaos(event, tag, n=5, every=3, code=None):
    # a sample at once (a hitch or a reset shows in the first second), then n every `every` s
    return [{'mark': tag}, {'do': 'lua', 'code': code or _CHAOS[event], 'timeout': 30, 'save': f'ev_{tag}'},
            {'do': 'lua', 'code': _HOP, 'timeout': 30, 'save': f'hop_{tag}_now'}] + hop_samples(tag, n, every)


def chaos_steps():
    steps = [{'do': 'lua', 'code': _HOP, 'timeout': 30, 'save': 'hop_base'},
             {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': 'drive'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True},
             {'sleep': 20}]
    steps += hop_samples('drive', 3, 5)
    steps += chaos('reset', 'reset')
    steps += chaos('pause_on', 'pause', n=3) + chaos('pause_off', 'unpause')
    steps += chaos('slow_on', 'slow', n=4, every=6) + chaos('slow_off', 'fast')
    steps += chaos('hitch', 'hitch', n=3)
    steps += chaos('game_traffic', 'gametraffic', n=6, every=5) + chaos('game_traffic_off', 'gametraffic_off', n=3)
    # the shoulder: the autopilot follows the car ahead in a lane and would never reach 230
    steps += [{'do': 'autopilot', 'on': True, 'speed_kmh': 230, 'launch': False, 'shoulder': 'right'}]
    steps += hop_samples('fast230', 8, 5)
    steps += [{'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': False}] + hop_samples('back105', 4, 5)
    steps += [{'do': 'autopilot', 'on': False}] + chaos('park', 'parked_in_lane', n=6, every=5)
    steps += chaos('switch', 'switch', n=5, every=4) + chaos('switch_back', 'switch_back', n=5, every=4)
    steps += chaos('freecam', 'freecam', n=5) + chaos('freecam_off', 'freecam_off', n=4)
    steps += [{'do': 'lua', 'code': _CHAOS['unpark'], 'timeout': 30},
              {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': False}] + hop_samples('end', 6, 5)
    return steps + [{'do': 'autopilot', 'on': False}, {'mark': 'end'}, {'do': 'perf', 'on': False}]


# last in a batch: a step that fails half way can leave the game paused, slowed or in the free camera
SUITES['chaos-i405'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + chaos_steps(),
}


# Long session (approved bug class, 2026-12-03): memory, object and vehicle counts over 20 minutes of driving at
# midday (corridor moves every km). The Lua heap is read without a collection while driving (a full collection would
# be a hitch of its own); one at the start and one at the end give the size kept. A leak shows as a kept size that
# grows, objects (LOD 0 + LOD 1 statics) or vehicles that keep growing, or a pool that shrinks.
_GC = "collectgarbage('collect'); return { kb = math.floor(collectgarbage('count')), objs = be:getObjectCount() }"


def long_steps(minutes=20, every=30):
    steps = [{'do': 'lua', 'code': _GC, 'timeout': 30, 'save': 'gc_start'},
             {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': 'drive'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}]
    steps += hop_samples('long', int(minutes * 60 // every), every)
    return steps + [{'do': 'autopilot', 'on': False}, {'mark': 'end'}, {'do': 'perf', 'on': False},
                    {'sleep': 5}, {'do': 'lua', 'code': _GC, 'timeout': 30, 'save': 'gc_end'}]


SUITES['long-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + long_steps(),
}


# Game traffic off the highways (PR #26, owner 2026-12-03: "test beamng traffic on surface streets too. I'm worried it
# might also randomly spawn on the highways our mod is controlling"). I-405 at the 17:00 peak: drive in lane, then
# stop on the shoulder, then Bellevue downtown streets (NE 8th St, 600 m off I-405), then beside the NE 8th St
# interchange (on-ramps), then back on I-405. world_probe.lua every 5 s: game cars on our carriageways, our soft
# bodies + the game's active cars against the 10-car cap, the game's traffic state.
_WORLD = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'world_probe.lua'), encoding='utf-8').read()


def world_samples(tag, n, every=5):
    return [s for k in range(n) for s in ({'sleep': every}, {'do': 'lua', 'code': _WORLD, 'timeout': 30,
                                                                'save': f'world_{tag}_{k:02d}'})]


def world_steps():
    steps = [{'do': 'lua', 'code': _WORLD, 'timeout': 30, 'save': 'world_start'},
             {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': 'drive'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 100, 'launch': True}]
    steps += world_samples('drive', 24)
    steps += [{'do': 'autopilot', 'on': False}, {'mark': 'stop'}] + world_samples('stop', 12)
    for tag, (lat, lon) in (('downtown', (47.617240, -122.200830)), ('ramps', (47.617300, -122.190600)),
                            ('back', (47.632023, -122.188205))):
        steps += [{'mark': tag}, {'do': 'lua', 'code': EARTH_GO % (lat, lon), 'timeout': 30}] + world_samples(tag, 24)
    return steps + [{'mark': 'end'}, {'do': 'perf', 'on': False}]


SUITES['world-traffic'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + world_steps(),
}


# Stall at midday (long-i405 2026-12-03: the queue round the player stood for 18 minutes at 12:30, not a pause). The
# same start, drive 2 min, then the stall probe every 15 s for 4 min (cars ahead per lane, blocks, macro cells).
_STALL = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'stall_probe.lua'), encoding='utf-8').read()
SUITES['stall-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + [
        {'do': 'lua', 'code': _STALL, 'timeout': 30, 'save': 'stall_start'},
        {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': 'drive'},
        {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}]
    + [s for k in range(24) for s in ({'sleep': 15}, {'do': 'lua', 'code': _STALL, 'timeout': 30, 'save': f'stall_{k:02d}'},
                                       {'do': 'lua', 'code': _HOP, 'timeout': 30, 'save': f'hop_stall_{k:02d}'})]
    + [{'do': 'autopilot', 'on': False}, {'mark': 'end'}, {'do': 'perf', 'on': False}],
}


# LOD cycle (Aidan, 2026-12-03: "run cars through all their different LOD states including soft body to find out the
# weaknesses in the LOD shifting system"). tools/harness/lod_trace.lua watches every car within 450 m each frame:
# which look draws it (soft body, LOD 0, LOD 1 from LOD 0, LOD 1, LOD 2), and the jump, height step and heading step
# of the look against the model car at each change, blinks (drawn by nothing inside LOD 1 range), doubles (a solid
# ghost beside the new look) and flaps (A -> B -> A within 1 s). The drive goes through every speed the tiers see:
# cruise, a crawl, parked in the lane (traffic passes through all LODs), 230 km/h on the shoulder, and the free
# camera 2 km away (everything drops to LOD 2) and back (everything comes up at once).
_LODT = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lod_trace.lua'), encoding='utf-8').read()
_LODS = "return __hwtLodSummary and __hwtLodSummary() or 'no trace'"


def lod_cycle_steps(tag=''):
    lt = lambda name: {'do': 'lua', 'code': _LODS, 'timeout': 30, 'save': f'lod{tag}_{name}'}
    return [{'do': 'lua', 'code': _LODT, 'timeout': 30, 'save': f'lod{tag}_install'},
            {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': f'lodcycle{tag}'},
            {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}, {'sleep': 60}, lt('cruise'),
            {'do': 'autopilot', 'on': True, 'speed_kmh': 40, 'launch': False}, {'sleep': 40}, lt('crawl'),
            {'do': 'autopilot', 'on': False}, {'do': 'lua', 'code': _CHAOS['park'], 'timeout': 30},
            {'sleep': 45}, lt('parked'),
            {'do': 'lua', 'code': _CHAOS['unpark'], 'timeout': 30},
            {'do': 'autopilot', 'on': True, 'speed_kmh': 230, 'launch': False, 'shoulder': 'right'}, {'sleep': 35},
            lt('fast'),
            {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': False}, {'sleep': 15},
            {'do': 'lua', 'code': _CHAOS['freecam'], 'timeout': 30}, {'sleep': 12},
            {'do': 'lua', 'code': _CHAOS['freecam_off'], 'timeout': 30}, {'sleep': 20}, lt('freecam'),
            {'do': 'autopilot', 'on': False}, {'mark': 'end'}, {'do': 'perf', 'on': False}]


SUITES['lod-cycle'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + lod_cycle_steps(),
}


# Phase test (Aidan, 2026-12-03: "if I fly into oncoming at high speed i phase through cars", "the swap to softbody
# HAS to happen if a player is directly in bound"). I-405 midday: the car is put on the other carriageway against its
# traffic at 30 / 40 m/s, lanes 0-2, and rolls into it. phase_probe.lua counts model cars (no soft body) the player
# drives through.
_PHASE = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'phase_probe.lua'), encoding='utf-8').read()


def phase_steps():
    steps = [{'do': 'lua', 'code': _PHASE % ('install', 0, 0, -0.2), 'timeout': 30, 'save': 'phase_install'},
             {'do': 'freeze', 'on': False}, {'mark': 'phase'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}, {'sleep': 20}]
    for k, (lane, v) in enumerate([(0, 30), (1, 40), (2, 30), (1, 30), (0, 40), (2, 40)]):
        steps += [{'do': 'autopilot', 'on': False},
                  {'do': 'lua', 'code': _PHASE % ('launch', lane, v, 0), 'timeout': 30, 'save': f'phase_launch_{k}'},
                  {'sleep': 6}, {'do': 'lua', 'code': _PHASE % ('summary', 0, 0, 0), 'timeout': 30, 'save': f'phase_{k}'},
                  {'do': 'lua', 'code': _CHAOS['unpark'], 'timeout': 30},
                  {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}, {'sleep': 12}]
    return steps + [{'do': 'autopilot', 'on': False}, {'mark': 'end'}]


SUITES['phase'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + phase_steps(),
}


# Tunnels and bridges (Aidan, 2026-12-03: "please test all those points"). I-90 on the Lacey V. Murrow floating
# bridge (2 km over Lake Washington, then the Mount Baker tunnel west or the Mercer Island lids east, whichever
# carriageway the car is put on), then I-5 on the Ship Canal Bridge (the express lanes run on a lower deck under the
# main lanes: stacked carriageways). LOD trace + hop samples (far cars, ground) while driving; the recorder's sky /
# no-ground / bounce checks cover the near cars.
# Run 20261203_151748: started ON the bridge, Earth set the car down on the ground under its deck and the traffic
# followed it there. Now from Mercer Island (land), so the car drives onto the deck as a player would.
I90_BRIDGE = {'lat': 47.5880, 'lon': -122.2330, 's': 'here', 'cw': None, 'hour': 13.0, 'us': True}
I5_SHIPCANAL = (47.6480, -122.3215)


def structure_drive(tag, minutes=3):
    steps = [{'do': 'lua', 'code': _LODT, 'timeout': 30, 'save': f'lod_{tag}_install'},
             {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': tag},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 95, 'launch': True}]
    for k in range(int(minutes * 60 // 20)):
        steps += [{'sleep': 20}, {'do': 'lua', 'code': _HOP, 'timeout': 30, 'save': f'hop_{tag}_{k:02d}'},
                  {'do': 'screenshot', 'name': f'{tag}_{k:02d}'}]
    return steps + [{'do': 'lua', 'code': _LODS, 'timeout': 30, 'save': f'lod_{tag}'},
                    {'do': 'autopilot', 'on': False}, {'mark': f'{tag}_end'}, {'do': 'perf', 'on': False}]


SUITES['structures'] = {
    'earth': True,
    'steps': earth_start(**I90_BRIDGE) + [{'do': 'config', **_PLAYER}] + _WARM + structure_drive('i90bridge', 4)
    + earth_go_corridor(*I5_SHIPCANAL, hour=13.0) + [{'sleep': 10}] + structure_drive('i5stacked', 3),
}
# Bridge ramps (Aidan, 2026-12-03): I-405 through the I-90 interchange (flyover ramps and decks over I-405), from
# south of it northbound or north of it southbound; the recorder's bounce check covers model cars on the ramps.
# run 20261203_153152: no corridor loaded from inside the interchange (300 s). Now on I-405 south of it.
I405_I90 = {'lat': 47.5640, 'lon': -122.1870, 's': 'here', 'cw': None, 'hour': 13.0, 'us': True}
SUITES['bridge-ramps'] = {
    'earth': True,
    'steps': earth_start(**I405_I90) + [{'do': 'config', **_PLAYER}] + _WARM + structure_drive('ramps', 4),
}


# 2026-12-04 drive findings (Utah, owner's drive notes hwTraffic-drive-notes-2026-12-04.md): I-80 eastbound into Salt
# Lake City (the corridor loaded one carriageway: only oncoming traffic), and I-215 on the east bench (road heights
# 4-10 m off, swap-ins on the wrong level). Churn: tools/harness/churn_report.py runs/<run>
I80_SLC = {'lat': 40.76442, 'lon': -111.97132, 's': 'here', 'cw': None, 'hour': 8.0, 'us': True}
I215_EAST = {'lat': 40.65778, 'lon': -111.80698, 's': 'here', 'cw': None, 'hour': 8.0, 'us': True}
_LANES = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lane_probe.lua'), encoding='utf-8').read()
SUITES['drive-ut-i80'] = {
    'earth': True,
    'steps': earth_start(**I80_SLC) + [{'do': 'config', **_PLAYER}] + _WARM
    + [{'do': 'lua', 'code': _LANES, 'timeout': 30, 'save': 'lanes'}] + drive_steps(minutes=5),
}
SUITES['drive-i5-lanes'] = {
    'earth': True,
    'steps': earth_start(**I5_DOWNTOWN_US) + [{'do': 'config', **_PLAYER}] + _WARM + [{'sleep': 20}]
    + [{'do': 'lua', 'code': _LANES, 'timeout': 30, 'save': 'lanes'}] + drive_steps(minutes=6),
}
SUITES['drive-ut-i215'] = {
    'earth': True,
    'steps': earth_start(**I215_EAST) + [{'do': 'config', **_PLAYER}] + _WARM + drive_steps(minutes=5),
}

# Overnight 2026-12-04: long-i405 (12:30) stood still 20 minutes behind a queue that never moved. The same start,
# with tools/harness/stall_probe.lua (each soft body's lane, speed asked, IDM acceleration, leader) every 30 s.
_STALL = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'stall_probe.lua'), encoding='utf-8').read()
SUITES['stall-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + [
        {'do': 'freeze', 'on': False}, {'mark': 'drive'},
        {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}] +
        [s for k in range(8) for s in ({'sleep': 30}, {'do': 'lua', 'code': _STALL, 'timeout': 30, 'save': f'stall_{k:02d}'})] +
        [{'do': 'autopilot', 'on': False}, {'mark': 'end'}],
}


# Hard rule (Aidan, 2026-12-04): the player must NEVER touch a model car (anything that is not a soft body). Pass /
# fail: phase_probe with no padding (pad 0: any overlap of the player's box with a model car's box is a failure).
# The test car drives fast without following anyone (autopilot ram: it holds its lane at the set speed whatever is
# ahead), in lanes and on both shoulders, with the physics cap at 5 (Aidan: "even 10/5 is too many").
_RESET_PLAYER = ("local v = be:getPlayerVehicle(0); v:queueLuaCommand('obj:requestReset(RESET_PHYSICS)'); "
                 "return true")


def contact_steps(phase_s=35):
    if QUICK:
        phase_s = 30
    steps = [{'do': 'config', 'v': {'realSlots': 5}},
             {'do': 'lua', 'code': _PHASE % ('install', 0, 0, 0.0), 'timeout': 30, 'save': 'contact_install'},
             {'do': 'freeze', 'on': False}, {'mark': 'contact'}]
    plan = [('lane', 160), ('right', 150), ('lane', 200), ('left', 140), ('lane', 130)]
    for k, (how, kmh) in enumerate(plan):
        steps += [{'do': 'autopilot', 'on': False},
                  {'do': 'lua', 'code': _RESET_PLAYER, 'timeout': 30}, {'sleep': 1}]
        if how == 'lane':
            steps += [{'do': 'autopilot', 'on': True, 'speed_kmh': kmh, 'launch': True, 'ram': True}]
        else:
            steps += [{'do': 'teleport', 's': 'here', 'shoulder': True}, {'sleep': 1},
                      {'do': 'lua', 'code': _CHAOS['unpark'], 'timeout': 30},
                      {'do': 'autopilot', 'on': True, 'speed_kmh': kmh, 'shoulder': how}]
        steps += [{'sleep': phase_s},
                  {'do': 'lua', 'code': _PHASE % ('summary', 0, 0, 0), 'timeout': 30, 'save': f'contact_{k}'}]
    return steps + [{'do': 'autopilot', 'on': False}, {'mark': 'end'}]


SUITES['contact-i405'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + contact_steps(),
}
SUITES['contact-noon'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + contact_steps(),
}


# LOD models jitter frame to frame (Aidan, 2026-12-04). jitter_probe.lua measures, every frame, how unevenly each
# LOD 0 / LOD 1 object within 80 m moves (world and relative to the player), while the test car drives with the flow.
# Phases: the shipped settings, then without the pixel skip (puppetPixelSkip 0), to tell the two causes apart.
_JITTER = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'jitter_probe.lua'), encoding='utf-8').read()


def jitter_steps(phase_s=40):
    steps = [{'do': 'lua', 'code': _JITTER % 'install', 'timeout': 30, 'save': 'jitter_install'},
             {'do': 'freeze', 'on': False}, {'mark': 'jitter'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}, {'sleep': 10}]
    for k, cfg in enumerate([{}, {'puppetPixelSkip': 0}]):
        if cfg:
            steps += [{'do': 'config', 'v': cfg}]
        steps += [{'do': 'lua', 'code': _JITTER % 'reset', 'timeout': 30}, {'sleep': phase_s},
                  {'do': 'lua', 'code': _JITTER % 'summary', 'timeout': 30, 'save': f'jitter_{k}'}]
    steps += [{'do': 'config', 'v': {'puppetPixelSkip': 0}},
              {'do': 'lua', 'code': _JITTER % 'trace', 'timeout': 30}, {'sleep': 10},
              {'do': 'lua', 'code': _JITTER % 'tracedump', 'timeout': 30, 'save': 'jitter_trace'}]
    return steps + [{'do': 'autopilot', 'on': False}, {'mark': 'end'}]


SUITES['jitter-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + jitter_steps(),
}


# Frame-order trace (Aidan 2026-12-06: "cars still shake ... track down this issue"). Diagnostic, no pass/fail:
# frames_probe.lua records every drawn frame (the player's ref node before and after physics, his scene position, the
# camera, onUpdate's and onPreRender's dtSim, the drawn alpha, and where the nearest model car beside him was put)
# for 1500 frames in each phase: 0 shipped (onPreRender + player clock), 1 onPreRender with the model's own time,
# 2 drawn in onUpdate (0.11.0), 3 shipped with the pixel skip on. Read with tools/harness/frames_report.py.
_FRAMES = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'frames_probe.lua'), encoding='utf-8').read()
_FRAME_PHASES = [
    {'puppetPixelSkip': 0.0, 't': {'drawPreRender': True, 'playerClock': True}},
    {'puppetPixelSkip': 0.0, 't': {'drawPreRender': True, 'playerClock': False}},
    {'puppetPixelSkip': 0.0, 't': {'drawPreRender': False, 'playerClock': False}},
    {'puppetPixelSkip': 0.35, 't': {'drawPreRender': True, 'playerClock': True}},
]


def frames_steps(n=1500):
    steps = [{'do': 'lua', 'code': _FRAMES % ('install', '0', 0), 'timeout': 30, 'save': 'frames_install'},
             {'do': 'freeze', 'on': False}, {'mark': 'frames'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 105, 'launch': True}, {'sleep': 15}]
    for k, ph in enumerate(_FRAME_PHASES):
        steps += [{'do': 'lua', 'code': _FRAMES % ('stop', '0', 0), 'timeout': 30},
                  {'do': 'config', 'v': {'puppetPixelSkip': ph['puppetPixelSkip']}, 't': ph['t']}, {'sleep': 3},
                  {'do': 'lua', 'code': _FRAMES % ('start', str(k), n), 'timeout': 30}, {'sleep': 25}]
    steps += [{'do': 'lua', 'code': _FRAMES % ('stop', '0', 0), 'timeout': 30}]
    steps += [{'do': 'lua', 'code': _FRAMES % ('dump', str(k), 0), 'timeout': 60, 'save': f'frames_{k}'}
              for k in range(len(_FRAME_PHASES))]
    return steps + [{'do': 'config', 't': {'drawPreRender': True, 'playerClock': True}},
                     {'do': 'autopilot', 'on': False}, {'mark': 'end'}]


SUITES['frames-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + frames_steps(),
}

# Cars on the game's lanes (Aidan, 2026-12-04: "cars still don't line up with lanes"). lanecheck_probe.lua compares
# every drawn model car within 250 m with the nearest lane centre of the game's road graph (the AI's lanes), every 2 s
# while the test car drives with the flow. Pass: p95 under 0.5 m.
_LANECHECK = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lanecheck_probe.lua'),
                  encoding='utf-8').read()


def lanecheck_steps(n=25, every=2):
    steps = [{'do': 'lua', 'code': "rawset(_G, '__hwtLanes', nil) return true", 'timeout': 30},
             {'do': 'freeze', 'on': False}, {'mark': 'lanes'},
             {'do': 'autopilot', 'on': True, 'speed_kmh': 100, 'launch': True}, {'sleep': 8}]
    for _ in range(n):
        steps += [{'do': 'lua', 'code': _LANECHECK % 'sample', 'timeout': 30}, {'sleep': every}]
    return steps + [{'do': 'lua', 'code': _LANECHECK % 'summary', 'timeout': 30, 'save': 'lanecheck'},
                    {'do': 'autopilot', 'on': False}, {'mark': 'end'}]


SUITES['lanes-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + lanecheck_steps(),
}
SUITES['lanes-ut-i80'] = {
    'earth': True,
    'steps': earth_start(**I80_SLC) + [{'do': 'config', **_PLAYER}] + _WARM + lanecheck_steps(),
}
# #61 diagnostic (2026-12-06; player: "LOD fake car colours don't match the soft bodies, oversaturated"): a real
# simple_traffic car and four LOD 0 copies of its model in a row 22 m ahead, each copy another instanceColor rule for
# the same paint (tools/harness/paint_probe.lua: raw, toLinear, REAL, toSrgb, desat30, left to right); three paints
_PAINT = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'paint_probe.lua'), encoding='utf-8').read()
SUITES['diag-paint'] = {
    'steps': stock_start() + [{'sleep': 60}]
    + [step for i, x in enumerate((1, 2, 3)) for step in (   # the three most saturated paints
        {'do': 'lua', 'code': _PAINT % ('place', x), 'timeout': 30, 'save': 'paint_%d' % i},
        {'sleep': 4},
        {'do': 'lua', 'timeout': 30, 'save': 'paintpos_%d' % i, 'code':
         "local G = rawget(_G, '__hwtPaint'); local v = G and G.vid and be:getObjectByID(G.vid); "
         "local p = v and v:getPosition(); return { real = p and { p.x, p.y, p.z } or 'gone' }"},
        {'do': 'screenshot', 'name': 'paint_%d' % i})]
    + [{'do': 'lua', 'code': _PAINT % ('clear', 0), 'timeout': 30}],
}
# Far-look calibration (2026-12-07; Aidan, 0.13.0 at sunset: far LOD boxes pale, flat, front-lit). Three real LOD 0
# model cars (white, grey, red) with LOD 2 boxes of the same paint in front of each: lit (farlight, 0.13.1) on the
# left, flat (0.13.0) on the right; noon, low sun and dusk. tools/harness/farlook_probe.lua. One launch, ~4 min.
_FARLOOK = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'farlook_probe.lua'), encoding='utf-8').read()
SUITES['diag-farlook'] = {
    'steps': stock_start() + [{'sleep': 30}]
    + [step for i, h in enumerate((12.5, 17.6, 7.2, 19.3)) for step in (
        {'do': 'lua', 'code': _FARLOOK % ('time', h), 'timeout': 30},
        {'sleep': 3},
        {'do': 'lua', 'code': _FARLOOK % ('place', h), 'timeout': 30, 'save': 'farlook_%d' % i},
        {'sleep': 4},
        {'do': 'screenshot', 'name': 'farlook_%d' % i})]
    + [{'do': 'lua', 'code': _FARLOOK % ('clear', 0), 'timeout': 30}],
}
# #57 diagnostic (2026-12-06): lanes-ut-i80 with a longer drive and every miss kept, each with lanefix's target, free
# pick, candidates and stuck pick (lanecheck_probe.lua), to see why the oncoming carriageway held 0.8 m short
SUITES['diag-lanefix-ut-i80'] = {
    'earth': True,
    'steps': earth_start(**I80_SLC) + [{'do': 'config', **_PLAYER}] + _WARM
    + [{'do': 'lua', 'code': "rawset(_G, '__hwtLanesBadMax', 200) return true", 'timeout': 30}]
    + lanecheck_steps(n=45),
}
SUITES['lanes-i5'] = {
    'earth': True,
    'steps': earth_start(**I5_DOWNTOWN_US) + [{'do': 'config', **_PLAYER}] + _WARM + lanecheck_steps(),
}


# Diagnostic (2026-12-04): the game's road graph round I-80 SLC where our lanes do not line up
_EDGES = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'edges_probe.lua'), encoding='utf-8').read()
SUITES['diag-ut-edges'] = {
    'earth': True,
    'steps': earth_start(**dict(I80_SLC, s=4300, cw='B')) + [{'sleep': 60},
        {'do': 'lua', 'code': _EDGES % ('B', 3950, 4650, 50), 'timeout': 60, 'save': 'edges_b'},
        {'do': 'freeze', 'on': False}, {'do': 'autopilot', 'on': True, 'speed_kmh': 60, 'launch': True}, {'sleep': 15},
        {'do': 'lua', 'code': _EDGES % ('B', 3950, 4650, 50), 'timeout': 60, 'save': 'edges_b_drive'},
        {'do': 'autopilot', 'on': False},
        {'do': 'teleport', 's': 5450, 'cw': 'A', 'shoulder': True}, {'sleep': 20},
        {'do': 'lua', 'code': _EDGES % ('A', 5250, 5700, 25), 'timeout': 60, 'save': 'edges_a'},
        {'do': 'lua', 'code': _EDGES % ('B', 5250, 5400, 25), 'timeout': 60, 'save': 'edges_b2'}],
}

SUITES['diag-i405-edges'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5, s=15230, cw='B')) + [{'sleep': 5},
        {'do': 'freeze', 'on': False}, {'do': 'autopilot', 'on': True, 'speed_kmh': 50, 'launch': True}, {'sleep': 20},
        {'do': 'lua', 'code': _EDGES % ('B', 15100, 15400, 10), 'timeout': 60, 'save': 'edges_b'},
        {'do': 'autopilot', 'on': False},
        {'do': 'teleport', 's': 5150, 'cw': 'A', 'shoulder': True},
        {'do': 'freeze', 'on': False}, {'do': 'autopilot', 'on': True, 'speed_kmh': 50, 'launch': True}, {'sleep': 15},
        {'do': 'lua', 'code': _EDGES % ('A', 5150, 5400, 10), 'timeout': 60, 'save': 'edges_a'},
        {'do': 'autopilot', 'on': False}],
}


# Contact stress v2 (Aidan, 2026-12-04: "more intensive tests that see if the player ever hits an LOD car ... do
# anything you can to break this"; "try other highways ... rural, urban, as many locations as you can").
# contact_probe.lua tests what is drawn (puppets, LOD 0/1 near models, ghosts, impostor boxes) against the player's
# OOBB every frame, swept over one frame of lag. Each location: lane ram 200 km/h, both shoulders 160, weaving shoulder
# to shoulder, swerves from the shoulder into the lanes (with 1.5 s hitches), two wrong-way launches, a teleport into a
# lane 700 m ahead. Physics cap 5. One game, many places (earth_go_corridor).
_CONTACT = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'contact_probe.lua'), encoding='utf-8').read()
I90_VANTAGE_R = dict(I90_VANTAGE, hour=16.5)
I40_ABQ_R = dict(I40_ABQ, hour=17.0)


# after a teleport: the player's height above the surface under him (a landing under the world has none, or a big one)
_TP_CHECK = ("local v = be:getPlayerVehicle(0); local p = v:getPosition(); "
             "local h = be:getSurfaceHeightBelow(vec3(p.x, p.y, p.z + 2)); "
             "local ok = h and h > -1e5 and math.abs(p.z - h) < 3 or false; "
             "if not ok then error('player not on the ground after the teleport: z ' .. p.z .. ' surface ' .. tostring(h)) end; "
             "return { onGround = ok, z = p.z, surface = h }")


def contact2_steps(tag, phase_s=25):
    if QUICK:
        phase_s = 20

    def reset():
        return [{'do': 'autopilot', 'on': False}, {'do': 'lua', 'code': _RESET_PLAYER, 'timeout': 30}, {'sleep': 1}]

    def shoulder_park():
        return [{'do': 'teleport', 's': 'here', 'shoulder': True}, {'sleep': 1},
                {'do': 'lua', 'code': _CHAOS['unpark'], 'timeout': 30}]
    def ph(name):     # a summary so far (saved) and the next phase's name on its failures
        return [{'do': 'lua', 'code': _CONTACT % ('phase:' + name), 'timeout': 30, 'save': f'c2_{tag}_before_{name}'}]
    s = [{'do': 'config', 'v': {'realSlots': 5}},
         {'do': 'lua', 'code': _CONTACT % 'install', 'timeout': 30, 'save': f'c2_{tag}_install'},
         {'do': 'freeze', 'on': False}, {'mark': f'contact2_{tag}'}, {'sleep': 1}]
    s += ph('ram200') + reset() + [{'do': 'autopilot', 'on': True, 'speed_kmh': 200, 'launch': True, 'ram': True}, {'sleep': phase_s}]
    s += ph('shoulderR160') + reset() + shoulder_park() + [{'do': 'autopilot', 'on': True, 'speed_kmh': 160, 'shoulder': 'right'}, {'sleep': phase_s}]
    s += ph('shoulderL160') + reset() + shoulder_park() + [{'do': 'autopilot', 'on': True, 'speed_kmh': 160, 'shoulder': 'left'}, {'sleep': phase_s}]
    s += ph('weave130') + reset() + [{'do': 'autopilot', 'on': True, 'speed_kmh': 130, 'launch': True, 'chaos': 'weave'}, {'sleep': phase_s}]
    s += ph('swerve140hitch') + reset() + shoulder_park() + [{'do': 'autopilot', 'on': True, 'speed_kmh': 140, 'chaos': 'swerve'},
                                      {'sleep': 8}, {'do': 'lua', 'code': _CHAOS['hitch'], 'timeout': 30},
                                      {'sleep': 8}, {'do': 'lua', 'code': _CHAOS['hitch'], 'timeout': 30}, {'sleep': 8}]
    # the two wrong-way launches go onto different carriageways (the second avoids the first's: phase_probe launch)
    for k, (lane, kmh) in enumerate(((1, 120.0), (0, 160.0))):
        avoid = [{'do': 'lua', 'code': "rawset(_G, '__hwtLaunchAvoid', true); return true", 'timeout': 10}] if k else []
        s += ph(f'wrongway{lane}') + reset() + avoid + [{'do': 'lua', 'code': _PHASE % ('launch', lane, kmh / 3.6, 0.0), 'timeout': 30,
                         'save': f'c2_{tag}_wrongway_{lane}'}, {'sleep': 8}]
    # teleport700: may fail (no ground loaded there yet: no landing under the world); _TP_CHECK: on the ground 2 s later
    s += ph('teleport700') + reset() + [{'do': 'teleport', 's': 'here', 'ahead': 700, 'lane': 1, 'save': f'c2_{tag}_tp', 'may_fail': True},
                    {'sleep': 2}, {'do': 'lua', 'code': _TP_CHECK, 'timeout': 30, 'save': f'c2_{tag}_tp_check', 'may_fail': True},
                    {'do': 'autopilot', 'on': True, 'speed_kmh': 140, 'launch': False, 'chaos': 'swerve'}, {'sleep': 15}]
    return s + [{'do': 'autopilot', 'on': False},
                {'do': 'lua', 'code': _CONTACT % 'reset', 'timeout': 30, 'save': f'c2_{tag}'}, {'mark': f'end_{tag}'}]


_C2_PLACES = [('i405', I405_BUSY_US), ('i90rural', I90_VANTAGE_R), ('i80slc', I80_SLC), ('i5dt', I5_DOWNTOWN_US),
              ('i40abq', I40_ABQ_R), ('i40hill', I40_HILL)]


def contact_tour(places):
    first_tag, first = places[0]
    steps = earth_start(**first) + [{'do': 'config', **_PLAYER}] + _WARM + contact2_steps(first_tag)
    for tag, p in places[1:]:
        steps += [{'do': 'freeze', 'on': True}] + earth_go_corridor(p['lat'], p['lon'], p.get('hour')) + _WARM \
            + contact2_steps(tag)
    return steps


SUITES['contact2-i405'] = {'earth': True, 'steps': contact_tour(_C2_PLACES[:1])}
SUITES['contact2-tour'] = {'earth': True, 'steps': contact_tour(_C2_PLACES)}
SUITES['contact2-tour-a'] = {'earth': True, 'steps': contact_tour(_C2_PLACES[:3])}
SUITES['contact2-tour-b'] = {'earth': True, 'steps': contact_tour(_C2_PLACES[3:])}


# Diagnostic (2026-12-04, ramp lanes): Earth's road graph at our ramp zones (tools/harness/ramp_probe.lua), on I-405
# and I-80 SLC, sampled while driving past several ramps
_RAMPS = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'ramp_probe.lua'), encoding='utf-8').read()


def _ramp_drive(tag, n=6, every=20):
    steps = [{'do': 'freeze', 'on': False}, {'do': 'autopilot', 'on': True, 'speed_kmh': 90, 'launch': True},
             {'sleep': 5}]
    for k in range(n):
        steps += [{'do': 'lua', 'code': _RAMPS, 'timeout': 90, 'save': f'ramps_{tag}_{k}'}, {'sleep': every}]
    return steps + [{'do': 'autopilot', 'on': False}]


SUITES['diag-ramps-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + _ramp_drive('i405'),
}
SUITES['diag-ramps-ut-i80'] = {
    'earth': True,
    'steps': earth_start(**I80_SLC) + [{'do': 'config', **_PLAYER}] + _WARM + _ramp_drive('i80'),
}


# Research (2026-12-06, Aidan: "roads using in game generated data often don't extend far from the player"): how far
# ahead the mod can see the road. reach_probe.lua every 10 s while driving: the clipped game graph (map.getMap), Earth's
# unclipped server graph and, after a minute, Earth's distant-traffic routes (asked for by day, as its night lights do),
# chained along the player's road. AK-2 Fairbanks has no data (map fallback); I-405 is a data road. By day, so Earth's
# own lights are not asking for the routes too.
_REACH = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'reach_probe.lua'), encoding='utf-8').read()
AK2_FAIRBANKS = {'lat': 64.8205, 'lon': -147.6941, 's': 'here', 'cw': None, 'hour': 12.5, 'us': True}


def reach_steps(tag, base=6, asked=18, every=10, ai=False):
    # ai: the game's own AI drives (traffic mode on Earth's graph), not our autopilot, which needs a corridor: on AK-2
    # (diag-reach-quick 2026-12-06) the 416 m estimated corridor ended under it and the car stopped "off corridor"
    go = ([{'do': 'teleport', 's': 'here', 'lane': 1, 'ahead': 50}, {'do': 'drive', 'mode': 'traffic', 'speed_kmh': 100}]
          if ai else [{'do': 'autopilot', 'on': True, 'speed_kmh': 100, 'launch': True}])
    steps = [{'do': 'lua', 'code': "rawset(_G, '__hwtReach', nil) return true", 'timeout': 30},
             {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': 'base'}] + go
    for k in range(base):
        steps += [{'sleep': every}, {'do': 'lua', 'code': _REACH.replace('@ACTION@', 'sample'), 'timeout': 60, 'save': f'reach_{tag}_b{k:02d}'}]
    steps += [{'mark': 'routes'}, {'do': 'lua', 'code': _REACH.replace('@ACTION@', 'request'), 'timeout': 60, 'save': f'reach_{tag}_req'}]
    for k in range(asked):
        steps += [{'sleep': every}, {'do': 'lua', 'code': _REACH.replace('@ACTION@', 'sample'), 'timeout': 60, 'save': f'reach_{tag}_r{k:02d}'}]
    return steps + [{'do': 'lua', 'code': _REACH.replace('@ACTION@', 'stop'), 'timeout': 60, 'save': f'reach_{tag}_stop'},
                    {'do': 'drive', 'mode': 'stop'} if ai else {'do': 'autopilot', 'on': False},
                    {'do': 'perf', 'on': False}, {'mark': 'end'}]


SUITES['diag-reach-ak2'] = {
    'earth': True,
    'steps': earth_start(**AK2_FAIRBANKS) + [{'do': 'config', **_PLAYER}] + _WARM + reach_steps('ak2'),
}
SUITES['diag-reach-i405'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5)) + [{'do': 'config', **_PLAYER}] + _WARM + reach_steps('i405'),
}
# The quick version (Aidan 2026-12-06: "this could be a quick test"): AK-2 only, no traffic warm-up wait, 30 s measuring
# only, then 60 s with the routes requested. One Earth launch plus about 2 minutes of driving.
SUITES['diag-reach-quick'] = {
    'earth': True,
    'steps': earth_start(**AK2_FAIRBANKS) + reach_steps('ak2q', base=3, asked=6, ai=True),
}


# PR 127 check (2026-12-06, Aidan "go for it"): AK-2 Fairbanks by day with Earth's distant routes on (earthRoutes;
# earthRoads and mapGrow left at their defaults). The game's AI drives (traffic mode); routes_probe.lua every 10 s
# for 4 min: routesSummary, corridor ahead, mapstream.stats, fallback rebuilds, Earth's trafficvisuals status, speed.
_ROUTES = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'routes_probe.lua'), encoding='utf-8').read()


def routes_steps(tag, n=24, every=10, ai=False):
    # ai=False: our autopilot, which keeps to the corridor. The game's AI (traffic mode) took a side road off AK-2
    # 70 s in on run 20261206_122144 and the corridor unloaded behind it.
    go = ([{'do': 'teleport', 's': 'here', 'lane': 1, 'ahead': 50}, {'do': 'drive', 'mode': 'traffic', 'speed_kmh': 100}]
          if ai else [{'do': 'autopilot', 'on': True, 'speed_kmh': 90, 'launch': True}])
    steps = [{'do': 'lua', 'code': "rawset(_G, '__hwtRoutesRun', nil) return true", 'timeout': 30},
             {'do': 'lua', 'code': _ROUTES, 'timeout': 60, 'save': f'routes_{tag}_s00'},
             {'do': 'freeze', 'on': False}, {'do': 'perf', 'on': True}, {'mark': 'drive'}] + go
    for k in range(1, n + 1):
        steps += [{'sleep': every}, {'do': 'lua', 'code': _ROUTES, 'timeout': 60, 'save': f'routes_{tag}_s{k:02d}'}]
    return steps + [{'do': 'drive', 'mode': 'stop'} if ai else {'do': 'autopilot', 'on': False},
                    {'do': 'perf', 'on': False}, {'mark': 'end'}]


SUITES['diag-routes-ak2'] = {
    'earth': True,
    # earthRoutes set in memory before the place loads, so the first estimated corridor already asks for the routes
    'steps': [{'do': 'config', 't': {'earthRoutes': True}}] + earth_start(**AK2_FAIRBANKS) + routes_steps('ak2'),
}
# the same with the game's AI driving (traffic mode), as run 20261206_122144: a player who leaves the estimated road
SUITES['diag-routes-ak2-ai'] = {
    'earth': True,
    'steps': [{'do': 'config', 't': {'earthRoutes': True}}] + earth_start(**AK2_FAIRBANKS) + routes_steps('ak2', ai=True),
}

# A data road with Earth's routes on (PR 127, 2026-12-06): earthRoutes must leave I-405 (US data) alone. 4 min of
# drive-i405 with routes_probe at the end; drive-i405-4min is the same with earthRoutes off, as the control.
SUITES['drive-i405-routes'] = {
    'earth': True,
    'steps': [{'do': 'config', 't': {'earthRoutes': True}}] + earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}]
    + _WARM + drive_steps(minutes=4) + [{'do': 'lua', 'code': _ROUTES, 'timeout': 60, 'save': 'routes_end'}],
}
SUITES['drive-i405-4min'] = {
    'earth': True,
    'steps': [{'do': 'config', 't': {'earthRoutes': False}}] + earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}]
    + _WARM + drive_steps(minutes=4) + [{'do': 'lua', 'code': _ROUTES, 'timeout': 60, 'save': 'routes_end'}],
}

_COSTSPLIT = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'costsplit_probe.lua'), encoding='utf-8').read()
# Frame-cost split while Earth's route tiles stream in (2026-12-06), one launch, about 5 min after the load:
#   1. parked baseline, earthRoutes OFF (Earth's lights off on our highway, earthLights 'ours'): does Earth's
#      pendingPoints grow without our request? routes_probe every 10 s for 30 s, perf on, harness timers on
#      (run 20261206_130943, 2 min: pendingPoints stayed 0, Earth requested nothing).
#   2. earthRoutes ON, timers again (now with tap / Earth's own onMessage), autopilot on AK-2 for 3 min.
# perf.jsonl lines carry x = { part = ms } from costsplit_probe.lua; the mod's code is not changed.
# the same drive with earthRoutes OFF and the harness timers on: the frame cost of driving AK-2 without the routes
# (is the p95 while tiles stream in the routes' or the drive's?)
SUITES['diag-routes-ak2-off'] = {
    'earth': True,
    'steps': [{'do': 'config', 't': {'earthRoutes': False}}] + earth_start(**AK2_FAIRBANKS) + [
        {'do': 'lua', 'code': "rawset(_G, '__hwtCost', nil) return true", 'timeout': 30}] + routes_steps('ak2off', n=18),
}

_EXTEND = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'extend_probe.lua'), encoding='utf-8').read()
# Why B is not carried on along the routes (2026-12-06, runs 130407 / 131400: A grew to 5.6 km, B stayed 2.2 km and
# the next grow could not pair B): the AK-2 autopilot drive, extend_probe.lua + routes_probe.lua every 15 s.
SUITES['diag-extend-ak2'] = {
    'earth': True,
    'steps': [{'do': 'config', 't': {'earthRoutes': True}}] + earth_start(**AK2_FAIRBANKS) + [
        {'do': 'lua', 'code': "rawset(_G, '__hwtRoutesRun', nil) return true", 'timeout': 30},
        {'do': 'freeze', 'on': False}, {'mark': 'drive'},
        {'do': 'autopilot', 'on': True, 'speed_kmh': 90, 'launch': True},
    ] + [x for k in range(1, 13) for x in ({'sleep': 15},
                                          {'do': 'lua', 'code': _EXTEND, 'timeout': 60, 'save': f'extend_s{k:02d}'},
                                          {'do': 'lua', 'code': _ROUTES, 'timeout': 60, 'save': f'routes_s{k:02d}'})] + [
        {'do': 'autopilot', 'on': False}, {'mark': 'end'},
    ],
}

SUITES['diag-routes-ak2-cost'] = {
    'earth': True,
    'steps': [{'do': 'config', 't': {'earthRoutes': False}}] + earth_start(**AK2_FAIRBANKS) + [
        {'do': 'lua', 'code': "rawset(_G, '__hwtRoutesRun', nil) return true", 'timeout': 30},
        {'do': 'lua', 'code': _COSTSPLIT, 'timeout': 30, 'save': 'cost_install_off'},
        {'do': 'perf', 'on': True}, {'mark': 'parked_off'},
    ] + [x for k in range(4) for x in ([{'do': 'lua', 'code': _ROUTES, 'timeout': 60, 'save': f'routes_off_s{k:02d}'}]
                                        + ([{'sleep': 10}] if k < 3 else []))] + [
        {'do': 'config', 't': {'earthRoutes': True}}, {'mark': 'routes_on'},
        {'sleep': 2.5},
        {'do': 'lua', 'code': _COSTSPLIT, 'timeout': 30, 'save': 'cost_install_on'},
        {'do': 'lua', 'code': _ROUTES, 'timeout': 60, 'save': 'routes_on_s00'},
        {'do': 'freeze', 'on': False}, {'mark': 'drive'},
        {'do': 'autopilot', 'on': True, 'speed_kmh': 90, 'launch': True},
    ] + [x for k in range(1, 19) for x in ({'sleep': 10}, {'do': 'lua', 'code': _ROUTES, 'timeout': 60,
                                                             'save': f'routes_on_s{k:02d}'})] + [
        {'do': 'lua', 'code': _COSTSPLIT, 'timeout': 30, 'save': 'cost_install_late'},
        {'do': 'autopilot', 'on': False}, {'do': 'perf', 'on': False}, {'mark': 'end'},
    ],
}

# Release smoke test (Aidan 2026-12-06, workflow rules: every release passes it, never skipped; the full suite stays
# nightly). One Earth launch, about 7 min. Hard gates, each stops the run with an error:
#   - soft bodies are being driven in BOTH drive modes ('traffic', the default, and our own 'path' routes): at least
#     2 bound and 80% of them driven (0.12.0 shipped giving 1 route to 53 cars, found after release)
#   - on a generated road with no data (AK-2 Fairbanks, the #107 report), soft bodies are driven too
#   - the player never touches a model car (contact_probe.lua failCars)
# Lua errors and frame spikes are judged by the usual telemetry checkers (run.py exits 1 on them).
# Contrarian notes: polls, not one-shot reads, so a car caught mid-swap can't fail the gate; 2-car floor so a quiet
# moment can't pass on 0 of 0; contact gate reads the probe's own failCars counter (the fails list is capped at 20).
AK2_FAIRBANKS = {'lat': 64.8205, 'lon': -147.6941, 's': 'here', 'cw': None, 'hour': 12.5, 'us': True}

_DRIVEN_GATE = """
local real, cfg = package.loaded['hwTraffic/real'], package.loaded['hwTraffic/config']
if not real then return { err = 'mod not loaded' } end
local bound, driven, errs = 0, 0, {}
for _, e in ipairs(real.pool) do
  if e.state == 'bound' then
    bound = bound + 1
    if e.trafficOn or e.routeKey then driven = driven + 1 elseif e.routeErr then errs[#errs + 1] = e.routeErr end
  end
end
return { done = bound >= 2 and driven >= math.ceil(bound * 0.8), mode = cfg.t.realDrive, bound = bound,
  driven = driven, errs = errs, routeCalls = real.stats.routeCalls }
"""

_SET_DRIVE = ("local cfg, real = package.loaded['hwTraffic/config'], package.loaded['hwTraffic/real']; "
              "cfg.t.realDrive = %r; real.driveModeChanged(); return cfg.t.realDrive")

_CONTACT_GATE = """
local T = rawget(_G, '__hwtContact')
if not T then error('release smoke: contact probe not installed') end
local n = T.failCars or 0
if n > 0 then error('release smoke: the player touched a model car ' .. n .. ' time(s); first: '
  .. tostring(T.fails[1] and T.fails[1].kind) .. ' ' .. tostring(T.fails[1] and T.fails[1].how)) end
return { fails = 0, frames = T.frames }
"""


def _drive_gate(tag, mode, drive_s):
    return [{'do': 'lua', 'code': _SET_DRIVE % mode, 'timeout': 10},
            {'sleep': drive_s},
            {'poll': _DRIVEN_GATE, 'every': 2, 'max_s': 30, 'save': f'smoke_{tag}_{mode}'}]


SUITES['release-smoke'] = {
    'earth': True,
    'steps': earth_start(**I405_BUSY_US) + [{'do': 'config', **_PLAYER}] + _WARM + [
        {'do': 'lua', 'code': _CONTACT % 'install', 'timeout': 30, 'save': 'smoke_contact_install'},
        {'do': 'freeze', 'on': False},
        {'do': 'autopilot', 'on': True, 'speed_kmh': 110, 'launch': True},
        {'mark': 'smoke_i405'},
    ] + _drive_gate('i405', 'traffic', 40) + _drive_gate('i405', 'path', 25) + [
        {'do': 'autopilot', 'on': False},
        {'do': 'lua', 'code': _CONTACT_GATE, 'timeout': 10, 'save': 'smoke_contact_i405'},
        {'do': 'freeze', 'on': True},
    ] + earth_go_corridor(AK2_FAIRBANKS['lat'], AK2_FAIRBANKS['lon'], AK2_FAIRBANKS['hour']) + [
        {'do': 'freeze', 'on': False},
        {'do': 'autopilot', 'on': True, 'speed_kmh': 100, 'launch': True},
        {'mark': 'smoke_ak2'},
    ] + _drive_gate('ak2', 'path', 25) + [
        {'do': 'autopilot', 'on': False},
        {'do': 'lua', 'code': _CONTACT_GATE, 'timeout': 10, 'save': 'smoke_contact_ak2'},
        {'do': 'lua', 'code': _SET_DRIVE % 'traffic', 'timeout': 10},
    ],
}


# ------------------------------------------------------------------ stock semi bench + trailer spike (vanilla game)
# Light traffic semi plan, steps 1-2 (Documents/Claude/semi-companion/contrarian-semi-plan.md): measure stock us_semi
# t82_base + dryvan 53ft before building anything. West Coast USA, hwTraffic NOT loaded (no_mod: run.py installs the
# mod without its modScript; the harness still runs), fixed route on the level's fastest road, fixed cameras, seed 4242.
# Game side: tools/harness/semi_bench.lua (installs __semiBench); results runs/<run>/semi*.jsonl; tables:
# python tools/harness/semi_report.py runs/<run>
_SEMI = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'semi_bench.lua'), encoding='utf-8').read()
SEMI_PHASE_S = 30 if QUICK else 90
SEMI_SETTLE_S = 8
SEMI_KINDS = ('pair', 'bobtail', 'van', 'car')
SEMI_NS = (2, 4, 6)


def _lua_val(v):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        return repr(v)
    if v is None:
        return 'nil'
    return '"' + str(v).replace('\\', '\\\\').replace('"', '\\"') + '"'


def _sb(fn, save=None, timeout=60, check=False, **kw):
    """A call into __semiBench. check: the step fails when the result's ok is false (harness 'lua' errors)."""
    args = '{' + ', '.join(f'{k} = {_lua_val(v)}' for k, v in kw.items()) + '}'
    code = f'local r = __semiBench.{fn}({args})\n'
    if check:
        code += "if type(r) == 'table' and r.ok == false then error(tostring(r.err or 'failed')) end\n"
    step = {'do': 'lua', 'code': code + 'return r', 'timeout': timeout}
    if save:
        step['save'] = save
    return step


def _sb_poll(fn, every=1, max_s=60, save=None, **kw):
    args = '{' + ', '.join(f'{k} = {_lua_val(v)}' for k, v in kw.items()) + '}'
    step = {'poll': f'return __semiBench.{fn}({args})', 'every': every, 'max_s': max_s}
    if save:
        step['save'] = save
    return step


SEMI_START = [
    # the unfocused-window 30 fps cap off (TEST folder settings.json only; COMMON_SETUP needs the mod, so not used)
    # vsync and the fps limiter off too (a 16.7 ms floor would hide every delta); TEST folder settings only
    {'do': 'lua', 'code': "settings.setValue('fpsLimitBackgroundEnabled', false); settings.setValue('vsync', false); "
                          "settings.setValue('fpsLimitEnabled', false); "
                          "return { bg = settings.getValue('fpsLimitBackgroundEnabled'), vsync = settings.getValue('vsync'), "
                          "limit = settings.getValue('fpsLimitEnabled') }"},
    {'do': 'lua', 'code': LOAD_LEVEL % LEVEL_WCUSA, 'timeout': 60},
    # ('wait player' reads the mod's world module: not loaded here)
    {'poll': "local v = be:getPlayerVehicle(0); local l = getMissionFilename and getMissionFilename() or ''; "
             "return { done = v ~= nil and l:find('west_coast_usa', 1, true) ~= nil, level = l }",
     'every': 1, 'max_s': 300, 'save': 'level'},
    {'sleep': 5},
    {'do': 'setTime', 'hour': 12, 'play': False},
    {'do': 'lua', 'code': _SEMI + '\n', 'timeout': 30, 'save': 'sb_install'},
    # a vanilla run: hwTraffic_main must not be loaded (else the numbers include the mod)
    {'do': 'lua', 'code': "if rawget(_G, 'hwTraffic_main') then error('hwTraffic_main is loaded: not a vanilla run') "
                          "end return true"},
    _sb('setup', save='sb_setup', check=True, seed=4242, minLen=3200),
]


def semi_bench_phase(kind, n, phase_s=SEMI_PHASE_S, name=None):
    name = name or f'{kind}_{n}'
    steps = [_sb('benchSpawn', timeout=120, save=f'spawn_{name}', kind=kind, n=n),
             _sb_poll('ready', max_s=40, save=f'ready_{name}')]
    # N = 0 too (contrarian bench-ab 2, 2026-12-07 day): the virtual convoy moves the chase camera along the same road,
    # instead of a fixed camera for the empty phases and a moving one for the rest
    steps.append(_sb('drive', speed=22.2))
    return steps + [{'sleep': SEMI_SETTLE_S},
                    _sb('phaseStart', name=name, kind=kind, n=n),
                    {'sleep': phase_s},
                    _sb('phaseEnd', save=f'phase_{name}')]


# (1 a-d) frame cost with N = 0 / 2 / 4 / 6 driving under AI along the same route at 80 km/h max. N rises in the outer
# loop and the kinds interleave, so slow drift (heat, streaming) spreads over every kind; N = 0 at the start and the end.
def _bench_steps():
    steps = SEMI_START + semi_bench_phase('car', 0, name='empty_a')
    for n in SEMI_NS:
        for kind in SEMI_KINDS:
            steps += semi_bench_phase(kind, n)
    return steps + semi_bench_phase('car', 0, name='empty_b') + [_sb('clearAll')]


SUITES['semi-bench'] = {'no_mod': True, 'steps': _bench_steps()}

# (1 e) stability: a simple_traffic pessima at 100 km/h into a parked stock pair, rear (into the trailer) and front
# (into the tractor). Broken beams, node speeds, stretch, NaN, coupler held.
def _crash(mode):
    return [_sb('crashSetup', timeout=120, save=f'crash_setup_{mode}', mode=mode),
            _sb_poll('ready', max_s=40, save=f'crash_ready_{mode}'),
            {'sleep': 4},
            _sb('crashLaunch', kmh=100),
            {'sleep': 10},
            _sb('crashEnd', save=f'crash_{mode}')]


SUITES['semi-crash'] = {'no_mod': True, 'steps': SEMI_START + _crash('rear') + _crash('front') + [_sb('clearAll')]}


# (1 f) 5 static vehicles in view of one camera: physics running (parked), then paused (meshes only). Empty view first
# and last; triangles per pair = (poly with pairs - empty) / 5.
def _static(kind, tag=None):
    tag = tag or kind
    return [_sb('staticSpawn', timeout=120, save=f'static_{tag}', kind=kind, n=5),
            _sb_poll('ready', max_s=40, save=f'static_ready_{tag}'),
            _sb('parkAll'),
            {'sleep': 6},
            _sb('phaseStart', name=f'static_{tag}_run', kind=kind, n=5),
            {'sleep': max(20, SEMI_PHASE_S * 2 // 3)},
            _sb('phaseEnd', save=f'static_{tag}_run'),
            _sb('pause', on=True),
            {'sleep': 2},
            _sb('phaseStart', name=f'static_{tag}_paused', kind=kind, n=5),
            {'sleep': max(20, SEMI_PHASE_S * 2 // 3)},
            _sb('phaseEnd', save=f'static_{tag}_paused'),
            _sb('pause', on=False)]


SUITES['semi-static'] = {'no_mod': True, 'steps': SEMI_START + _static('none') + _static('pair') + _static('van')
                         + _static('none', 'none_b') + [_sb('clearAll')]}

# (2) trailer spike: pair A drives the route then an off-ramp under AI (wheel margins past the route's own edge,
# off-tracking, articulation, hitch); then pair B is placed on the sharpest bend (spawn clearance), teleported 150 m
# and reset (does the trailer follow?); then traffic: T1 coupled before joining gameplay_traffic (hasTrailer), T2
# joining first (held still until coupled), T3 a bobtail control; the camera goes far so the game's own respawn moves
# them (speed boost, trailer kept?; pairs still not respawned at half the wait get ignoreInnerRadius, marked forced);
# then traffic's deleteVehicles (trailers left behind?).
SUITES['semi-spike'] = {'no_mod': True, 'steps': SEMI_START + [
    _sb('spikeSetup', timeout=120, save='spike_setup'),
    _sb_poll('ready', max_s=40, save='spike_ready'),
    {'sleep': 3},
    _sb('clearanceOf', save='spike_clearance_A', which='A'),
    _sb('spikeDrive', speed=25),
    _sb_poll('spikeStatus', every=2, max_s=300, save='spike_status', max_s_lua=260),
    _sb('spikeSummary', save='spike_drive'),
    _sb('spikeBend', timeout=120, save='spike_bend'),
    _sb_poll('ready', max_s=40, save='spike_bend_ready'),
    {'sleep': 3},
    _sb('clearanceOf', save='spike_clearance_B', which='B'),
    _sb('resetStart', mode='teleport'),
    {'sleep': 5},
    _sb('resetCheck', save='spike_teleport'),
    _sb('resetStart', mode='reset'),
    {'sleep': 5},
    _sb('resetCheck', save='spike_reset'),
    _sb('trafficSetup', timeout=120, save='traffic_setup', spawnValue=3),
    _sb_poll('ready', max_s=40, save='traffic_ready'),
    _sb('trafficJoin', save='traffic_join'),
    {'sleep': 3},
    _sb('camAt', which='far', s=2800),
    _sb_poll('respawnStatus', every=2, max_s=200, save='respawns', want=1, max_s_lua=150),
    _sb('orphanDelete'),
    {'sleep': 2},
    _sb('orphanCheck', save='orphans'),
]}

# ------------------------------------------------------------------ light semi prototype (tools/semi_proto)
# The prototype mod (tools/semi_proto/hwt_semi_proto, zipped and put into the TEST folder's mods by
# tools/semi_proto/install_test.py before the launch, removed after) against the stock pair in the same launch:
# 'pair' stock t82_base + dryvan 53ft, 'lpair' hwt_light + hwt_light53 coupled, 'art' hwt_articulated (one vehicle).
# Every call goes through pcall: one failing rig does not end the launch (its record says why).
SEMI_PROTO_KINDS = ('pair', 'lpair', 'art')
# driving tests: the prototypes first (they are what is being fixed), the stock reference last
SEMI_PROTO_DYN_KINDS = ('lpair', 'art', 'pair')


def _sbp(fn, save=None, timeout=60, **kw):
    args = '{' + ', '.join(f'{k} = {_lua_val(v)}' for k, v in kw.items()) + '}'
    code = (f'local ok, r = pcall(__semiBench.{fn}, {args}) '
            "if not ok then r = { ok = false, err = tostring(r) } end return r")
    step = {'do': 'lua', 'code': code, 'timeout': timeout}
    if save:
        step['save'] = save
    return step


def _dyn(kind, test, tag=''):
    return [_sbp('dynSetup', timeout=120, save=f'dyn_spawn_{kind}_{test}{tag}', kind=kind, test=test),
            _sb_poll('ready', max_s=40),
            {'sleep': 6},
            _sbp('dynSettle', save=f'dyn_settle_{kind}_{test}{tag}'),
            _sbp('dynStart'),
            _sb_poll('dynStatus', every=2, max_s=300, save=f'dyn_status_{kind}_{test}{tag}'),
            _sbp('dynEnd', save=f'dyn_{kind}_{test}{tag}')]


# SEMI_START's setup fails right after a fresh launch ('no one-way road long enough': the navgraph is not complete
# yet, 2026-12-07 01:22): the proto suites retry it for up to 2 minutes instead
SEMI_PROTO_START = SEMI_START[:-1] + [
    # the longest route it can get (the driving tests need ~1.5 km run-up + a straight + 400 m after the event; at
    # 3200 m the only 450 m straight on WCUSA's fastest road was its last 150 m, run 2026-12-07 01:49)
    {'poll': "local r for _, L in ipairs({ 9000, 7000, 5500, 4500, 3200 }) do "
             "local ok, x = pcall(__semiBench.setup, { seed = 4242, minLen = L }) "
             "if not ok then x = { ok = false, err = tostring(x) } end r = x r.minLen = L if r.ok then break end end "
             "r.done = r.ok == true return r", 'every': 5, 'max_s': 120, 'save': 'sb_setup'},
    _sbp('straights', save='straights'),
]


def _proto_dyn_steps(kinds=SEMI_PROTO_DYN_KINDS, tests=('lane', 'brake', 'jump'), reps=1, pre=()):
    # reps > 1: the kinds again in reverse order each time (ABBA: lpair art pair pair art lpair), saves tagged _r<k>
    # (contrarian brake 7: one run per rig was inside run-to-run noise)
    steps = list(SEMI_PROTO_START) + list(pre)
    for r in range(reps):
        order = list(kinds) if r % 2 == 0 else list(reversed(kinds))
        for kind in order:
            for test in tests:
                steps += _dyn(kind, test, f'_r{r + 1}' if reps > 1 else '')
    return steps + [_sb('clearAll')]


def _proto_crash(kind, mode):
    return [_sbp('crashSetup', timeout=120, save=f'crash_setup_{kind}_{mode}', mode=mode, kind=kind),
            _sb_poll('ready', max_s=40),
            {'sleep': 4},
            _sbp('crashLaunch', kmh=100),
            {'sleep': 10},
            _sbp('crashEnd', save=f'crash_{kind}_{mode}')]


def _proto_bench_steps(kinds=SEMI_PROTO_KINDS, abba=False, pre=()):
    # abba (contrarian bench-ab 1, 2026-12-07 day): a second pass, N and kinds both reversed (phase names _b), with an
    # empty phase between, so a linear drift over the launch adds the same to every kind's slope
    steps = SEMI_PROTO_START + list(pre) + semi_bench_phase('car', 0, name='empty_a')
    for n in SEMI_NS:
        for kind in kinds:
            steps += semi_bench_phase(kind, n)
    if abba:
        steps += semi_bench_phase('car', 0, name='empty_m')
        for n in reversed(SEMI_NS):
            for kind in reversed(kinds):
                steps += semi_bench_phase(kind, n, name=f'{kind}_{n}_b')
    return steps + semi_bench_phase('car', 0, name='empty_b') + [_sb('clearAll')]


# driving: per rig, AI to 100 km/h, 15 s hold, then a lane change / full brake / jump (+6 m/s vertical) on a straight
SUITES['semi-proto-dyn'] = {'no_mod': True, 'steps': _proto_dyn_steps()}
# the full-brake test only (brake fixes, 2026-12-07 step 4)
# (the ABS on / off kinds and the torque sweep that ran with it on 2026-12-07 are recorded in gen.py, BRAKE_SWEEP)
SUITES['semi-proto-brake'] = {'no_mod': True, 'steps': _proto_dyn_steps(tests=('brake',), reps=2)}
# (a front damper sweep, kinds j1 / j2, ran once on 2026-12-07 and was removed: see gen.py)
# a pessima at 100 km/h into the parked prototype, rear (box) and front (cab)
SUITES['semi-proto-crash'] = {'no_mod': True, 'steps': SEMI_PROTO_START + _proto_crash('pair', 'rear')
                              + _proto_crash('pair', 'front') + _proto_crash('lpair', 'rear')
                              + _proto_crash('lpair', 'front') + _proto_crash('art', 'rear')
                              + _proto_crash('art', 'front') + [_sb('clearAll')]}
# frame cost, N = 2 / 4 / 6 of stock pair, light pair, articulated, as semi-bench (same route, camera, phases)
SUITES['semi-proto-bench'] = {'no_mod': True, 'steps': _proto_bench_steps()}
# render A/B: the prototype with the hidden meshes dropped (lpair, art) against the same with every mesh (F) and with
# the body shell only (B, a floor: how much render cost no mesh cut can remove), and the box-body look test (artv)
SUITES['semi-proto-bench-ab'] = {'no_mod': True, 'steps': _proto_bench_steps(('pair', 'lpair', 'lpairF', 'lpairB', 'art', 'artF', 'artB',
                                                                                      'artv'), abba=True)}


# look: one parked rig per kind in the rightmost lane, views from tools/harness/semi_bench.lua SB.shotCam (framed on the
# rig's own ends, eye height 1.3 m over the ground, line of sight checked), UI hidden; the stock pair as the reference.
# Shots are named <run key>_<kind>_<view>[_BAD|_UNCOUPLED] in <TEST user folder>/screenshots/hwt_semi/; each is waited
# for. Contrarian shots findings 1-9 (2026-12-07 day).
SHOT_VIEWS = ('rear0', 'rearclose', 'rear34l', 'rear34r', 'side', 'front')


def _assets_chunk():
    src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'mod', 'lua', 'ge', 'extensions', 'hwTraffic',
                            'semiassets.lua'),
               encoding='utf-8').read()
    return {'do': 'lua', 'code': "rawset(_G, '__semiAssets', (function()\n" + src + "\nend)())\n"
                                  "return { loaded = __semiAssets ~= nil, version = __semiAssets and __semiAssets.VERSION }",
            'timeout': 30, 'save': 'assets_loaded'}


# the dry van meshes copied (idempotent: a no-op when already there); for the suites that spawn artdv
# (want 'uptodate': recorded as ok = false when it had to copy, i.e. the files from an earlier launch were not there)
ASSETS_PRE = [_assets_chunk(), _sbp('assets', save='assets_install', op='install', want='uptodate', timeout=60)]


def _proto_shots(kinds=('lpair', 'art', 'artv', 'artdv', 'pair'), views=SHOT_VIEWS, start=True, lit=True):
    steps = (list(SEMI_PROTO_START) + ASSETS_PRE) if start else []
    for kind in kinds:
        steps += [_sbp('staticSpawn', timeout=120, save=f'shot_spawn_{kind}', kind=kind, n=1, lane=1),
                  _sb_poll('ready', max_s=40, save=f'shot_ready_{kind}'), _sbp('parkAll'), {'sleep': 5}]
        for view in views + (('rearlit',) if lit else ()):
            if view == 'rearlit':
                steps += [_sbp('shotLights', on=True), {'sleep': 1}]
            steps += [_sbp('shotCam', save=f'shotcam_{kind}_{view}', view=view), {'sleep': 3},
                      _sbp('shot', save=f'shot_{kind}_{view}', name=f'{kind}_{view}'),
                      _sb_poll('shotCheck', max_s=15, save=f'shotfile_{kind}_{view}', name=f'{kind}_{view}')]
            if view == 'rearlit':
                steps += [_sbp('shotLights', on=False)]
    return steps + [_sb('clearAll'), _sbp('uiShow')]


SUITES['semi-proto-shots'] = {'no_mod': True, 'steps': _proto_shots()}

# ------------------------------------------------------------------ 2026-12-07 day (offline round; see semi-companion
# overnight-2026-12-07.md Step 5)
# (1) does a file written at runtime into the user folder's vehicles/us_semi/ reach a us_semi vehicle? A stock pair
# first (us_semi's folders loaded and cached, as in a real session), then the dry van articulated unit spawned
# BEFORE the copy (negative control: its hwt_dryvan_* meshes must be reported missing in the log), the copy, the same
# spawn again (must report none), a second install (must not copy again), shots, cleanup (files gone).
def _assets_spawn(tag, shot=True):
    # meshes found = verify.tractor.flexLoaded / hwtMeshNotLoaded (vdata flexbodies[].meshLoaded, set by the game);
    # the log after the mark for flexmesh / Collada / material errors naming our files (contrarian assets 2, 5)
    steps = [_sbp('logMark'),
             _sbp('staticSpawn', timeout=120, save=f'assets_spawn_{tag}', kind='artdv', n=1, lane=1),
             _sb_poll('ready', max_s=40), _sbp('parkAll'), {'sleep': 6},
             _sbp('logScan', save=f'assets_log_{tag}', pat='hwt_dryvan,unable to create flexmesh,Collada', tag=tag)]
    if shot:
        steps += [_sbp('shotCam', view='rear34l'), {'sleep': 3},
                  _sbp('shot', save=f'assets_shot_{tag}', name=f'artdv_{tag}_rear34l'),
                  _sb_poll('shotCheck', max_s=15, name=f'artdv_{tag}_rear34l')]
    return steps


# us_semi's folders loaded first by a us_semi-only rig (contrarian assets 1: the stock pair would load the stock
# dryvan material and could hide a broken material rename)
ASSETS_PREWARM = [_sbp('staticSpawn', timeout=120, save='assets_prewarm', kind='art', n=1, lane=1),
                  _sb_poll('ready', max_s=40), {'sleep': 3}, _sb('clearAll')]
# end of the last launch that uses the copy: cleanup (files gone, .cdae too), then artdv once more (what a session
# keeps after cleanup: the shape / material stay loaded until a restart)
ASSETS_END = [_sbp('assets', save='assets_cleanup', op='cleanup')] + _assets_spawn('after_cleanup', shot=False)     + [_sb('clearAll'), _sbp('uiShow')]

# Launch 1: clean start, prewarm, artdv before the copy (meshes not loaded: the negative control), install (must copy;
# step fails otherwise), install again (must not copy), artdv after (meshes loaded). The files stay for launch 2
# (semi-proto-dv: its first install must say 'up to date' and artdv must load the meshes from the start: the copy
# seen across a restart), which ends with ASSETS_END.
SUITES['semi-proto-assets'] = {'no_mod': True, 'steps': SEMI_PROTO_START + [
    _assets_chunk(),
    _sbp('assets', save='assets_clean0', op='cleanup')]
    + ASSETS_PREWARM + _assets_spawn('before') + [_sb('clearAll'),
    _sb('assets', save='assets_install1', op='install', want='copied', timeout=60, check=True),
    _sbp('assets', save='assets_install2', op='install', want='uptodate', timeout=60)]
    + _assets_spawn('after') + [_sb('clearAll'), _sbp('uiShow')]}

# Daytime trim (coordinator 2026-12-07 13:30, probes <= 5 min): the same checks on one path only. Clean start, us_semi
# prewarmed (art), the copy (must copy; step fails otherwise), artdv spawned: meshes loaded (verify flexLoaded /
# hwtMeshNotLoaded) and no flexmesh / Collada error naming our files after the log mark, one shot. Dropped from the
# reviewed suite: the before-copy negative control and the second install (both stay in semi-proto-assets, tonight).
# The files stay in the TEST folder (install_test.py --remove deletes them).
SUITES['semi-proto-assets-quick'] = {'no_mod': True, 'steps': SEMI_PROTO_START + [
    _assets_chunk(),
    _sbp('assets', save='assets_clean0', op='cleanup')]
    + ASSETS_PREWARM + [
    _sb('assets', save='assets_install1', op='install', want='copied', timeout=60, check=True)]
    + _assets_spawn('after') + [_sb('clearAll'), _sbp('uiShow')]}

SUITES['semi-proto-assets-end'] = {'no_mod': True, 'steps': SEMI_PROTO_START + [_assets_chunk()] + ASSETS_END}

# (2) the dry van and box-truck articulated units (with the rear lamps moved and the underride bar) driven, crashed
# and benched against the container unit and the stock pair, one launch
SUITES['semi-proto-dv'] = {'no_mod': True, 'steps': _proto_dyn_steps(kinds=('artdv', 'artv', 'art', 'pair'),
                                                                     pre=ASSETS_PRE)[:-1]
                           + _proto_crash('artdv', 'rear') + _proto_crash('artdv', 'front')
                           + _proto_crash('artv', 'rear') + [_sb('clearAll')]}
SUITES['semi-proto-bench-dv'] = {'no_mod': True, 'steps': _proto_bench_steps(('pair', 'art', 'artv', 'artdv'), abba=True,
                                                                             pre=ASSETS_PRE)}
# (4) light pair stop shake / jump pitch: lpair2 (brakeSpring 150, rear damper 25000) against lpair and the stock
# pair, two interleaved repeats of the brake and the jump
SUITES['semi-proto-shake'] = {'no_mod': True, 'steps': _proto_dyn_steps(kinds=('lpair2', 'lpair', 'pair'),
                                                                        tests=('brake', 'jump'), reps=2)}


# (render CPU) where the 0.15-0.19 ms render CPU per rig goes: 5 parked rigs in view of a fixed camera, the same
# toggles for each kind (art, artB = shell only, stock pair): visible paused, hidden (setHidden), shadows off, physics
# running (flexbodies skinned every frame), and from a near camera (25-30 m, as the driving chase camera) paused and
# running; art also all-meshes alpha 0 (last, then respawned). A warm-up phase first, art visible again at the end of
# its block (drift), empty with and without shadows at the start and the end. Contrarian render 1-8, 12-13 (2026-12-07
# day); not done: N = 1 / 3 slope (10), occlusion test (11).
def _render_phase(kind, tag, toggles=None, paused=True, spawn=True, cam=None):
    steps = []
    if spawn:
        steps += [_sbp('staticSpawn', timeout=120, save=f'r_spawn_{tag}', kind=kind, n=5),
                  _sb_poll('ready', max_s=40, save=f'r_ready_{tag}'), _sbp('parkAll'), {'sleep': 6}]
    steps += [_sbp('camAt', which=cam or 'static'), _sbp('pause', on=paused), {'sleep': 2}]
    if toggles:
        steps += [_sbp('toggle', save=f'r_toggle_{tag}', **toggles), {'sleep': 2}]
    steps += [_sbp('phaseStart', name=f'r_{tag}', kind=kind, n=0 if kind == 'none' else 5),
              {'sleep': max(20, SEMI_PHASE_S * 2 // 3)},
              _sbp('phaseEnd', save=f'r_{tag}')]
    if toggles:
        undo = {k: (True if k == 'shadows' else (False if k == 'hidden' else 1)) for k in toggles}
        steps += [_sbp('toggle', save=f'r_untoggle_{tag}', **undo)]
    return steps


def _render_kind(kind, alpha=False):
    st = (_render_phase(kind, kind)
          + _render_phase(kind, f'{kind}_hidden', {'hidden': True}, spawn=False)
          + _render_phase(kind, f'{kind}_noshadow', {'shadows': False}, spawn=False)
          + _render_phase(kind, f'{kind}_run', paused=False, spawn=False)
          + _render_phase(kind, f'{kind}_near', spawn=False, cam='static_near')
          + _render_phase(kind, f'{kind}_near_run', paused=False, spawn=False, cam='static_near')
          + _render_phase(kind, f'{kind}_b', spawn=False))
    if alpha:
        st += _render_phase(kind, f'{kind}_alpha0', {'alpha': 0}, spawn=False)
    return st


SUITES['semi-proto-render'] = {'no_mod': True, 'steps': SEMI_PROTO_START
    + _render_phase('art', 'warmup')
    + _render_phase('none', 'empty_a')
    + _render_phase('none', 'empty_noshadow_a', {'shadows': False}, spawn=False)
    + _render_phase('none', 'empty_near_a', spawn=False, cam='static_near')
    + _render_kind('art', alpha=True) + _render_kind('artB') + _render_kind('pair')
    + _render_phase('none', 'empty_b')
    + _render_phase('none', 'empty_noshadow_b', {'shadows': False}, spawn=False)
    + _render_phase('none', 'empty_near_b', spawn=False, cam='static_near')
    + [_sbp('pause', on=False), _sb('clearAll'), _sbp('uiShow')]}


# ------------------------------------------------------------------ the light semi in hwTraffic's pool (PR 135)
# Coordinator 2026-12-07: with config.t.semis on (in memory, this run only; config.lua keeps false), the pool's truck
# kind is us_semi config hwt_articulated (n 2), the dry van hwt_articulated_dv when fleet.ensureSemiAssets made its
# meshes. The mod ships both configs (mod/vehicles/us_semi, 2026-12-07): no prototype zip needed. BeamNG.Earth, I-405 midday (free flow, the most passing), about 5 min
# of driving. Questions: do the semis spawn in the pool, do model semis swap in before the player reaches them, does
# the player ever touch a model car, frame time. tools/harness/semipool_probe.lua; contact_probe.lua for touches.
_SEMIPOOL = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'semipool_probe.lua'), encoding='utf-8').read()
_SEMIPOOL_RESIZE = ("local f = package.loaded['hwTraffic/fleet']; local c = package.loaded['hwTraffic/config']; "
                    "if not (f and c) then error('mod not loaded') end; if not c.t.semis then error('t.semis not on') end; "
                    "f.resize(); return { state = f.state, queue = #(f.queue or {}) }")
_SEMIPOOL_READY = ("local f = package.loaded['hwTraffic/fleet']; "
                   "return { done = f ~= nil and f.state == 'ready' and #(f.queue or {}) == 0, state = f and f.state }")
_SEMIPOOL_GATE = """
local G = rawget(_G, '__hwtSemiPool')
if not G then error('semi pool: probe not installed') end
if G.errN > 0 then error('semi pool: probe errors: ' .. tostring(G.err)) end
if G.mismatch > 0 then error('semi pool: ' .. G.mismatch .. ' semi swap(s) with a non-semi on one side') end
if G.nLateCars > 0 then error('semi pool: ' .. G.nLateCars .. ' model semi(s) still a model in the player path under 10 m bumper gap') end
if G.swaps < 3 then error('INCONCLUSIVE: semi pool: only ' .. G.swaps .. ' semi swap(s), too few to judge') end
if (G.capHits or 0) > 0 then error('INCONCLUSIVE: semi pool: truck table full (' .. G.capHits .. ' trucks not recorded)') end
local main = rawget(_G, 'hwTraffic_main'); local S = main and main.S
local ms = S and S.W and S.playerCw and S.W.mic[S.playerCw]
local st = package.loaded['hwTraffic/stream']
local rl = st and st.stats and st.stats.reloads
if G.reloads0 ~= nil and rl ~= G.reloads0 then
  error('INCONCLUSIVE: semi pool: the corridor reloaded during the drive (' .. tostring(G.reloads0) .. ' -> ' .. tostring(rl) .. ')')
end
if G.wantShare and not (ms and ms.truckShare and math.abs(ms.truckShare - G.wantShare) < 1e-6) then
  error('INCONCLUSIVE: semi pool: truck share ' .. tostring(ms and ms.truckShare) .. ' at the end, set ' .. G.wantShare .. ' (corridor reloaded?)')
end
return { swaps = G.swaps, trucks = G.nTrucks }
"""
_SEMIPOOL_PAUSE = "local G = rawget(_G, '__hwtSemiPool'); if G then G.pause = %s end; return G ~= nil"
# every carriageway the mod builds from now on gets truckShare 0.2 from the start (micro.new wrapped, in memory): the
# drive's corridor reload then fills its traffic at that share. Setting it after the load (run 20261207_143721)
# only changed cars inserted at the window's far ends: 0 trucks met in 5 min.
_SEMIPOOL_SHARE_NEW = ("local m = package.loaded['hwTraffic/micro']; if not m then error('mod not loaded') end; "
                       "m.__hwtNewOrig = m.__hwtNewOrig or m.new; local o = m.__hwtNewOrig; "
                       "m.new = function(...) local ms = o(...); if ms then ms.truckShare = 0.2 end; return ms end; "
                       "return true")
_SEMIPOOL_SHARE_UNDO = ("local m = package.loaded['hwTraffic/micro']; "
                        "if m and m.__hwtNewOrig then m.new = m.__hwtNewOrig end; return true")
SUITES['semi-pool'] = {
    'earth': True,
    'steps': earth_start(**dict(I405_BUSY_US, hour=12.5))
    + [{'do': 'config', 'preset': _PLAYER['preset'], 't': dict(_PLAYER['t'], semis=True)},
       {'do': 'lua', 'code': _SEMIPOOL_RESIZE, 'timeout': 10, 'save': 'semipool_resize'},
       {'poll': _SEMIPOOL_READY, 'every': 1, 'max_s': 120, 'save': 'semipool_ready'},
       {'do': 'lua', 'code': _SEMIPOOL % 'pool', 'timeout': 10, 'save': 'semipool_pool'}]
    + _WARM + [{'do': 'lua', 'code': _SEMIPOOL_SHARE_NEW, 'timeout': 10, 'save': 'semipool_share_new'}]
    # one audit + screenshot at the end only (each is a frame spike), with the frame-time sampling paused round it
    # truckShare 0.2 on every carriageway (one new car in five a semi; the pool has 3): run 20261207_142500 met 1 semi
    # in 5 min at the data's own share, too few to judge
    + drive_steps(minutes=5, audit_every_s=300, keep_minutes=True, after_load=[
        {'do': 'lua', 'code': _SEMI_SHARE.replace('truckShare = 0.5', 'truckShare = 0.2'), 'timeout': 10,
         'save': 'semipool_share'},
        {'do': 'lua', 'code': _CONTACT % 'install', 'timeout': 30, 'save': 'semipool_contact_install'},
        {'do': 'lua', 'code': _SEMIPOOL % 'install', 'timeout': 10, 'save': 'semipool_install'}],
        around_audit=([{'do': 'lua', 'code': _SEMIPOOL_PAUSE % 'true', 'timeout': 10}],
                      [{'do': 'lua', 'code': _SEMIPOOL_PAUSE % 'false', 'timeout': 10}]))
    # the wrap undone before anything can fail (a batch attaches the next suite to this game; contrarian c61b5b2).
    # The pool resize, t.semis and the probe wraps stay: run semi-pool alone or last in a launch.
    + [{'do': 'lua', 'code': _SEMIPOOL_SHARE_UNDO, 'timeout': 10, 'save': 'semipool_share_undo'},
       {'do': 'lua', 'code': _SEMIPOOL % 'summary', 'timeout': 10, 'save': 'semipool_summary'},
       {'do': 'lua', 'code': _CONTACT % 'summary', 'timeout': 10, 'save': 'semipool_contact'},
       {'do': 'lua', 'code': _SEMIPOOL % 'pool', 'timeout': 10, 'save': 'semipool_pool_end'},
       {'do': 'lua', 'code': _CONTACT_GATE.replace('release smoke', 'semi pool'), 'timeout': 10,
        'save': 'semipool_contact_gate'},
       {'do': 'lua', 'code': _SEMIPOOL_GATE, 'timeout': 10, 'save': 'semipool_gate'}],
}


# ------------------------------------------------------------------ motion lab (Gridmap, vanilla game)
# Aidan 2026-12-11: "the LOD cars look like a lower FPS ... build a system for gridmap that compares movement so we can
# quickly iterate", each test 1-2 minutes once the game is loaded, the game left open between tests (the lab is
# reloaded by sending tools/harness/motionlab.lua again). Plan: https://claude.ai/artifact/VoUPJGeaQcZXWDxsWCb7YR
# A soft-body car (lane A) and test meshes (TSStatic, lanes B and C) cross a static top-down camera at 60 mph; the
# screen is recorded (run.py 'capture'). Results and the clip: python tools/harness/motionlab_report.py runs/<run>
#   python tools/harness/run.py --suite motionlab-dyn --asked --keep-game     # first: launches Gridmap, stays open
#   python tools/harness/run.py --suite motionlab-dyn --asked --attach        # then: each test in the open game
_ML = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'motionlab.lua'), encoding='utf-8').read()
LEVEL_GRIDMAP = '/levels/gridmap_v2/main.level.json'
ML_PASSES = 3


def _ml(fn, save=None, timeout=60, check=False, **kw):
    """A call into __motionLab (lanes as Lua tables: kw values that are dicts)."""
    def val(v):
        if isinstance(v, dict):
            return '{' + ', '.join(f'{k} = {val(x)}' for k, x in v.items()) + '}'
        return _lua_val(v)
    code = f'local r = __motionLab.{fn}({val(kw)})\n'
    if check:
        code += "if type(r) == 'table' and r.ok == false then error(tostring(r.err or 'failed')) end\n"
    step = {'do': 'lua', 'code': code + 'return r', 'timeout': timeout}
    if save:
        step['save'] = save
    return step


ML_START = [
    # Aidan drives at 60 fps with vsync on (2026-12-11): the same here (TEST folder settings only); the unfocused-window
    # 30 fps cap off
    # and the limiter at 60 (contrarian 2026-12-11: vsync alone on a 144 Hz screen gives 144 fps, more than the 60 fps
    # recording sees); read back, so the report can tell
    {'do': 'lua', 'code': "settings.setValue('fpsLimitBackgroundEnabled', false); settings.setValue('vsync', true); "
                          "settings.setValue('fpsLimitEnabled', true); settings.setValue('fpsLimit', 60); "
                          "return { bg = settings.getValue('fpsLimitBackgroundEnabled'), vsync = settings.getValue('vsync'), "
                          "limitOn = settings.getValue('fpsLimitEnabled'), limit = settings.getValue('fpsLimit') }",
     'save': 'ml_settings'},
    {'do': 'lua', 'code': LOAD_LEVEL % LEVEL_GRIDMAP, 'timeout': 60},
    {'poll': "local v = be:getPlayerVehicle(0); local l = getMissionFilename and getMissionFilename() or ''; "
             "return { done = v ~= nil and l:find('gridmap_v2', 1, true) ~= nil, level = l }",
     'every': 1, 'max_s': 300, 'save': 'level'},
    {'do': 'setTime', 'hour': 12, 'play': False},
    # (re)install the lab: this is the reload, the old lab's meshes are deleted first
    {'do': 'lua', 'code': _ML + '\n', 'timeout': 30, 'save': 'ml_install'},
    {'do': 'lua', 'code': "if rawget(_G, 'hwTraffic_main') then error('hwTraffic_main is loaded: not a vanilla run') "
                          "end return true"},
    _ml('setup', save='ml_setup', check=True, timeout=60),
    {'sleep': 2},
]


def ml_case(name, B, C, passes=ML_PASSES):
    """One case: the screen is recorded while lanes B and C run `passes` passes beside the soft-body car."""
    return [{'capture': 'start', 'name': 'capture_' + name},
            _ml('case', save='case_' + name, check=True, name=name, passes=passes, B=B, C=C),
            {'poll': 'return __motionLab.done()', 'every': 1, 'max_s': 30 * passes + 20, 'save': 'done_' + name},
            {'capture': 'stop'}]


ML_CASES = {
    # the dynamic flag (rendering research 2026-12-11: the game sets it on every TSStatic it moves smoothly; ours never)
    'dyn': ({'dynamic': False}, {'dynamic': True}),
    # the same with the lanes swapped: a lane-position effect cannot pass for the flag
    'dyn-swap': ({'dynamic': True}, {'dynamic': False}),
    # controls: B = known bad (moved every second frame: must read as ~50% fresh frames), C = moved in onUpdate on its
    # dtSim (the mod's timing before PR 86)
    'ctrl': ({'every': 2}, {'hook': 'upd'}),
    # the markers alone (known good: drawn the frame they are queued)
    'markers': ({'kind': 'marker'}, {'kind': 'marker'}),
}
for _n, (_b, _c) in ML_CASES.items():
    SUITES['motionlab-' + _n] = {'no_mod': True, 'attach_no_install': True, 'steps': ML_START + ml_case(_n, _b, _c)}
# setup only: launch Gridmap with the lab ready (then --attach the cases)
SUITES['motionlab-setup'] = {'no_mod': True, 'attach_no_install': True, 'steps': ML_START}
