"""Offline checks of the vanilla-game semi bench (tools/harness/semi_bench.lua, suites semi-*, semi_report.py) and of
run.py's no_mod launch kind. The Lua runs in LuaJIT through lupa against a small stub: it only shows the pure parts
(route walk, pose, stats, phase summary, report) work; what the game does is for the in-game runs."""
import json
import os
import shutil
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))

from harness import run, suites  # noqa: E402

try:
    from lupa import luajit21 as lupa_mod
except ImportError:  # pragma: no cover
    try:
        import lupa as lupa_mod
    except ImportError:
        lupa_mod = None

STUB = r"""
local V = {}
V.__index = V
function vec3(x, y, z)
  if type(x) == 'table' then return setmetatable({ x = x.x, y = x.y, z = x.z }, V) end
  return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V)
end
V.__add = function(a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function(a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__mul = function(a, b)
  if type(a) == 'number' then return vec3(b.x * a, b.y * a, b.z * a) end
  return vec3(a.x * b, a.y * b, a.z * b)
end
V.__div = function(a, b) return vec3(a.x / b, a.y / b, a.z / b) end
V.__unm = function(a) return vec3(-a.x, -a.y, -a.z) end
function V:length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
function V:squaredLength() return self.x ^ 2 + self.y ^ 2 + self.z ^ 2 end
function V:distance(b) return (self - b):length() end
function V:normalized() local l = self:length(); if l < 1e-9 then return vec3(0, 0, 0) end; return self / l end
function V:dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
function quatFromDir() return { x = 0, y = 0, z = 0, w = 1 } end
jsonEncode = function(t) return __py_json(t) end
castRayStatic = function() return 4 end
be = { getPhysicsRunning = function() return true end, setPhysicsRunning = function() end }
-- a straight one-way road north (n1..n40, 100 m apart, 120 km/h) with a 25 m/s ramp off n12 to the east
local nodes = {}
-- stored as the game's final graph is: single-sided, under the outNode only (map.lua convertToSingleSided)
local function link(a, b, v)
  nodes[b].links[a] = { oneWay = true, inNode = a, outNode = b, speedLimit = v }
end
for i = 1, 40 do nodes['n' .. i] = { pos = vec3(0, (i - 1) * 100, 10), radius = 7, links = {} } end
for i = 1, 39 do link('n' .. i, 'n' .. (i + 1), 33.3) end
for k = 1, 10 do nodes['r' .. k] = { pos = vec3(k * 80, 1100 + k * 60, 10), radius = 3, links = {} } end
link('n12', 'r1', 25)
for k = 1, 9 do link('r' .. k, 'r' .. (k + 1), 25) end
map = { getMap = function() return { nodes = nodes } end }
__H = { st = { key = 'k' }, hooks = {}, path = function(rel) return __py_dir .. '/' .. rel end,
  openAny = function(p, m) return io.open(p, m) end }
package.loaded['hwTrafficDev/harness'] = __H
"""


@unittest.skipIf(lupa_mod is None, 'lupa not installed')
class SemiBenchLua(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.tmp, 'runs', 'k'))
        self.lua = lupa_mod.LuaRuntime(unpack_returned_tuples=True)
        g = self.lua.globals()
        g['__py_dir'] = self.tmp.replace('\\', '/')

        def to_py(t):
            if hasattr(t, 'items'):
                d = dict(t.items())
                if d and all(isinstance(k, int) for k in d):
                    return [to_py(d[k]) for k in sorted(d)]
                return {str(k): to_py(v) for k, v in d.items()}
            return t
        g['__py_json'] = lambda t: json.dumps(to_py(t))
        self.lua.execute(STUB)
        with open(os.path.join(ROOT, 'tools', 'harness', 'semi_bench.lua'), encoding='utf-8') as f:
            res = self.lua.execute(f.read())
        self.assertTrue(res['installed'])
        self.SB = self.lua.eval('__semiBench')

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_hook_installed(self):
        self.assertIsNotNone(self.lua.eval("__H.hooks.semi"))

    def test_route_is_the_fast_road_and_finds_the_ramp(self):
        r = self.SB.buildRoute(3000)
        self.assertIsNotNone(r)
        self.assertEqual(r['names'][1], 'n1')
        self.assertGreaterEqual(r['len'], 3000)
        self.assertTrue(all(r['names'][i].startswith('n') for i in range(1, len(r['names']) + 1)))
        self.assertEqual(len(r['ramps']), 1)
        self.assertEqual(r['ramps'][1]['to'], 'r1')

    def test_pose_and_lateral_offset(self):
        self.SB.buildRoute(3000)
        p, d, _, rad = self.SB.pose(250, 2)
        self.assertAlmostEqual(p.y, 250, places=3)
        self.assertAlmostEqual(p.x, 2, places=3)      # right of a road going +y is +x
        self.assertAlmostEqual(d.y, 1, places=6)
        self.assertAlmostEqual(rad, 7, places=6)

    def test_spike_route_leaves_by_the_ramp(self):
        self.SB.buildRoute(3000)
        self.lua.execute('__semiBench.s0 = 150')
        r = self.SB.spikeRoute()
        self.assertFalse(r['noRamp'])
        self.assertAlmostEqual(r['rampAt'], 1100, places=3)
        names = self.lua.eval('__semiBench.spike.route.names')
        self.assertEqual(names[12], 'n12')
        self.assertEqual(names[13], 'r1')

    def test_stats_skip_missing(self):
        st = self.SB.stats(self.lua.table(1, 2, 3, 4, -1, 100))
        self.assertEqual(st['n'], 5)
        self.assertEqual(st['max'], 100)
        self.assertEqual(st['p50'], 3)

    def test_phase_summary_written(self):
        self.SB.buildRoute(3000)
        self.SB.phaseStart(self.lua.table_from({'name': 'x'}))
        f = self.lua.eval('__H.hooks.semi')
        for _ in range(5):
            f(0.01)
        r = self.SB.phaseEnd()
        self.assertEqual(r['frames'], 5)
        self.assertAlmostEqual(r['ms']['mean'], 10, places=3)
        with open(os.path.join(self.tmp, 'runs', 'k', 'semi.jsonl')) as fp:
            rec = [json.loads(x) for x in fp]
        self.assertEqual(rec[-1]['k'], 'phase')
        with open(os.path.join(self.tmp, 'runs', 'k', 'semi_frames.jsonl')) as fp:
            self.assertEqual(len(fp.readlines()), 5)


class NoModLaunch(unittest.TestCase):
    def test_semi_suites_need_their_own_launch(self):
        self.assertTrue(suites.SUITES['semi-bench'].get('no_mod'))
        order = run.group_by_game(['smoke', 'semi-bench', 'semi-spike', 'reload'])
        self.assertEqual(order, ['smoke', 'reload', 'semi-bench', 'semi-spike'])

    def test_install_without_mod_script(self):
        tmp = tempfile.mkdtemp()
        try:
            cfg = dict(run.DEFAULTS, user_root=tmp, mods_dir=os.path.join(tmp, 'mods'), copy_from_user=[])
            run.install(cfg, 'abc', lambda m: None, no_mod=True)
            base = os.path.join(tmp, 'mods', 'unpacked')
            self.assertFalse(os.path.exists(os.path.join(base, 'hwTraffic', 'scripts', 'hwTraffic', 'modScript.lua')))
            self.assertTrue(os.path.exists(os.path.join(base, 'hwTraffic', 'lua', 'ge', 'extensions', 'hwTraffic',
                                                        'diag.lua')))
            self.assertTrue(os.path.exists(os.path.join(base, 'hwTrafficDev', 'scripts', 'hwTrafficDev',
                                                        'modScript.lua')))
            run.install(cfg, 'abc', lambda m: None, no_mod=False)
            self.assertTrue(os.path.exists(os.path.join(base, 'hwTraffic', 'scripts', 'hwTraffic', 'modScript.lua')))
        finally:
            shutil.rmtree(tmp, ignore_errors=True)


class Report(unittest.TestCase):
    def test_report_on_synthetic_records(self):
        from harness import semi_report
        tmp = tempfile.mkdtemp()
        try:
            def ph(name, n, ms, phys, **kw):
                return dict(k='phase', name=name, meta={'n': n}, frames=3000, nVeh=n, nPairs=kw.get('pairs', 0),
                            coupledAtEnd=kw.get('coupled', 0), speed={'mean': 20 if n else 0}, inView={'mean': n},
                            cols={'ms': {'mean': ms, 'p95': ms + 2}, 'phys': {'mean': phys}, 'poly': {'mean': 5e6}})
            recs = [dict(k='setup', level='wcusa', hwTrafficMain=False, limits={}, route={'len': 3200},
                         metrics={'keys': ['PhysicsAndVLUA=1.0']}),
                    ph('empty_a', 0, 8, 1), ph('pair_2', 2, 12, 4, pairs=2, coupled=1), ph('empty_b', 0, 8, 1),
                    dict(k='crash', mode='rear', impactKmh=97, exploded=False, vehicles={'trailer': {'brokenNew': 3}}),
                    dict(k='traffic_join', T1={'hasTrailer': True}, T2={'hasTrailer': False}),
                    dict(k='orphans', pairs=[{'tag': 'T1', 'tractorExists': False, 'trailerExists': True}])]
            with open(os.path.join(tmp, 'semi.jsonl'), 'w') as fp:
                fp.write(''.join(json.dumps(r) + chr(10) for r in recs))
            text = semi_report.report(tmp)
            self.assertIn('| pair_2 |', text)
            self.assertIn('coupled 1/2', text)        # flagged: not every pair coupled
            self.assertIn('| 2.00 | 1.50 |', text)    # +4 ms and +3 ms physics over 2 vehicles
            self.assertIn('hasTrailer False', text)
            self.assertIn('trailer left True', text)
            self.assertTrue(os.path.isfile(os.path.join(tmp, 'semi_report.md')))
        finally:
            shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    unittest.main()
