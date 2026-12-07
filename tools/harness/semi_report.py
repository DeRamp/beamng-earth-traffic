#!/usr/bin/env python3
"""Tables from the vanilla semi benches (suites semi-bench, semi-static, semi-crash, semi-spike;
tools/harness/semi_bench.lua). Reads runs/<run>/semi.jsonl and writes runs/<run>/semi_report.md (also printed).

    python tools/harness/semi_report.py runs/<run> [runs/<run2> ...]

Validity flags (a table row marked '!' should not be read as a cost):
- pairs not all coupled at the end of a phase, or N vehicles not all spawned;
- mean speed under 10 m/s in a driving phase (the AI did not drive: stuck, braked trailer, blocked);
- frames < 500 (phase too short / game stalled); fps limit settings on (vsync, limiter, background cap);
- sim < 0.98: the simulation ran slower than real time (BeamNG slows physics instead of dropping frames: physics is
  the limit even when frame ms looks fine);
- in view < 0.8 N: the chase camera lost vehicles (GPU share understated);
- trailer wheels locked/sliding in > 10 % of samples (rolling speed < 0.8 x ground speed: air brakes not charged).
"""
import json
import os
import sys


def load(run_dir):
    recs = []
    p = os.path.join(run_dir, 'semi.jsonl')
    if os.path.isfile(p):
        with open(p, encoding='utf-8') as f:
            for line in f:
                line = line.strip()
                if line:
                    try:
                        recs.append(json.loads(line))
                    except ValueError:
                        pass
    return recs


def g(d, *path, default=None):
    for k in path:
        if not isinstance(d, dict) or k not in d:
            return default
        d = d[k]
    return d


def f(x, nd=2):
    return '-' if x is None else (f'{x:.{nd}f}' if isinstance(x, (int, float)) else str(x))


def bench_tables(recs):
    out = []
    phases = [r for r in recs if r.get('k') == 'phase' and not str(r.get('name', '')).startswith(('static_', 'crash_'))]
    if not phases:
        return out
    base = [p for p in phases if str(p.get('name', '')).startswith('empty')]
    def mean_of(col, stat='mean', rows=base):
        xs = [g(p, 'cols', col, stat) for p in rows if g(p, 'cols', col, stat) is not None]
        return sum(xs) / len(xs) if xs else None
    b_ms, b_p95, b_phys, b_gpu = mean_of('ms'), mean_of('ms', 'p95'), mean_of('phys'), mean_of('gpu')
    out.append('## Bench: N vehicles driving under AI (semi-bench)\n')
    out.append(f'Empty road baseline (mean of {len(base)} empty phases): frame {f(b_ms)} ms mean, {f(b_p95)} ms p95, '
               f'physics {f(b_phys)} ms, GPU {f(b_gpu)} ms. Drift between the two empty phases: '
               + (f"{f(g(base[0], 'cols', 'ms', 'mean'))} -> {f(g(base[-1], 'cols', 'ms', 'mean'))} ms" if len(base) > 1 else 'n/a') + '\n')
    out.append('| phase | frames | ms mean | ms p95 | sim | phys mean | phys p95 | phys+VLua | GE Lua | render | GPU | GPU wait | '
               'tris (M) | draws | coupled | speed m/s | in view | +ms / vehicle | +phys / vehicle | flags |')
    out.append('|' + '---|' * 20)
    for p in phases:
        c = p.get('cols', {})
        n = g(p, 'meta', 'n') or 0
        flags = []
        if p.get('nPairs') and p.get('coupledAtEnd') != p.get('nPairs'):
            flags.append(f"coupled {p.get('coupledAtEnd')}/{p.get('nPairs')}")
        if n and p.get('nVeh') != n:
            flags.append(f"spawned {p.get('nVeh')}/{n}")
        if n and (g(p, 'speed', 'mean') or 0) < 10:
            flags.append('slow')
        if (p.get('frames') or 0) < 500:
            flags.append('few frames')
        sim = g(c, 'sim', 'mean')
        if sim is not None and sim < 0.98:
            flags.append(f'sim {sim:.2f}')
        if n and (g(p, 'inView', 'mean') or 0) < 0.8 * n:
            flags.append('out of view')
        tw = p.get('trailerWheels') or {}
        if tw.get('n') and tw.get('locked', 0) > 0.1 * tw['n']:
            flags.append(f"trailer wheels locked {tw['locked']}/{tw['n']}")
        if p.get('nPairs') and p.get('registeredAtEnd') is not None and p.get('registeredAtEnd') != p.get('nPairs'):
            flags.append(f"registered {p.get('registeredAtEnd')}/{p.get('nPairs')}")
        per_ms = (g(c, 'ms', 'mean') - b_ms) / n if n and b_ms is not None and g(c, 'ms', 'mean') is not None else None
        per_ph = (g(c, 'phys', 'mean') - b_phys) / n if n and b_phys is not None and g(c, 'phys', 'mean') is not None else None
        poly = g(c, 'poly', 'mean')
        out.append('| ' + ' | '.join([
            str(p.get('name')), str(p.get('frames')), f(g(c, 'ms', 'mean')), f(g(c, 'ms', 'p95')),
            f(g(c, 'sim', 'mean')), f(g(c, 'phys', 'mean')), f(g(c, 'phys', 'p95')), f(g(c, 'pvl', 'mean')), f(g(c, 'lua', 'mean')),
            f(g(c, 'rend', 'mean')), f(g(c, 'gpu', 'mean')), f(g(c, 'gpuW', 'mean')),
            f(poly / 1e6 if poly else None), f(g(c, 'dc', 'mean'), 0),
            f"{p.get('coupledAtEnd')}/{p.get('nPairs')}" if p.get('nPairs') else '-',
            f(g(p, 'speed', 'mean'), 1), f(g(p, 'inView', 'mean'), 1), f(per_ms), f(per_ph),
            ('! ' + ', '.join(flags)) if flags else '']) + ' |')
    out.append('')
    return out


def static_tables(recs):
    out = []
    ph = {r['name']: r for r in recs if r.get('k') == 'phase' and str(r.get('name', '')).startswith('static_')}
    if not ph:
        return out
    spawns = {r.get('kind'): r for r in recs if r.get('k') == 'static_spawn'}
    out.append('## Static: 5 vehicles in view (semi-static)\n')
    out.append('| phase | frames | ms mean | ms p95 | phys mean | GPU | render | tris (M) | shadow tris (M) | draws | in view |')
    out.append('|' + '---|' * 11)
    for name, p in ph.items():
        c = p.get('cols', {})
        poly, sp = g(c, 'poly', 'mean'), g(c, 'spoly', 'mean')
        out.append('| ' + ' | '.join([name, str(p.get('frames')), f(g(c, 'ms', 'mean')), f(g(c, 'ms', 'p95')),
                                      f(g(c, 'phys', 'mean')), f(g(c, 'gpu', 'mean')), f(g(c, 'rend', 'mean')),
                                      f(poly / 1e6 if poly else None, 3), f(sp / 1e6 if sp else None, 3),
                                      f(g(c, 'dc', 'mean'), 0), f(g(p, 'inView', 'mean'), 1)]) + ' |')
    def d(kind, col, mode):
        a, b = ph.get(f'static_{kind}_{mode}'), ph.get(f'static_none_{mode}')
        if not (a and b):
            return None
        x, y = g(a, 'cols', col, 'mean'), g(b, 'cols', col, 'mean')
        return (x - y) / 5 if x is not None and y is not None else None
    out.append('')
    for kind in ('pair', 'van'):
        out.append(f"- {kind}: per vehicle (vs empty view, same camera): tris {f(d(kind, 'poly', 'paused'), 0)}, "
                   f"draw calls {f(d(kind, 'dc', 'paused'), 0)}, GPU {f(d(kind, 'gpu', 'paused'), 3)} ms (paused), "
                   f"frame {f(d(kind, 'ms', 'paused'), 3)} ms paused / {f(d(kind, 'ms', 'run'), 3)} ms running; "
                   f"in view {f(g(ph.get(f'static_{kind}_paused'), 'inView', 'mean'), 1)}/5; "
                   f"spawn errors {g(spawns.get(kind), 'err')}")
    out.append('')
    return out


def crash_tables(recs):
    out = []
    cr = [r for r in recs if r.get('k') == 'crash']
    if not cr:
        return out
    out.append('## Crash: car at 100 km/h into a parked stock pair (semi-crash)\n')
    out.append('| mode | valid | impact km/h | exploded | coupled before/after/throughout | hitch max m | vehicle | broken beams '
               '(new / total) | max node rel speed m/s | stretch | NaN | frame ms p95 / max |')
    out.append('|' + '---|' * 12)
    for r in cr:
        for vname, v in sorted((r.get('vehicles') or {}).items()):
            out.append('| ' + ' | '.join([f"{r.get('mode')} (aim {f(r.get('aimErrDeg'), 1)} deg, straight {r.get('straight')} tol {r.get('straightTol')})", str(r.get('valid')), f(r.get('impactKmh'), 0),
                                          str(r.get('exploded')),
                                          f"{r.get('coupledBefore')}/{r.get('coupledAfter')}/{r.get('coupledThroughout')}",
                                          f(r.get('hitchMax')), vname,
                                          f"{v.get('brokenNew')} / {v.get('beams')}", f(v.get('maxNodeRelSpeed'), 1),
                                          f(v.get('stretchMax')), str(v.get('nan')),
                                          f"{f(g(r, 'frameMs', 'p95'))} / {f(g(r, 'frameMs', 'max'))}"]) + ' |')
    out.append('\nExplosion rule: any NaN, a node > 150 m/s relative to its body, or the 90th-percentile node distance '
               'from the origin 1.5x its rest value. valid False (impact < 85 km/h, no impact, or not on a straight): '
               'rerun before reading. "coupled" = the engine coupler link and kingpin within 0.15 m.\n')
    return out


def spike_tables(recs):
    out = []
    keys = ('spike_setup', 'clearance', 'spike_drive', 'spike_bend', 'reset', 'traffic_join', 'respawn',
            'respawn_unforced', 'respawn_wait', 'orphans', 'coupled')
    rs = [r for r in recs if r.get('k') in keys]
    if not any(r.get('k') in ('spike_setup', 'traffic_join') for r in rs):
        return out
    out.append('## Trailer spike (semi-spike)\n')
    for r in rs:
        k = r['k']
        if k == 'spike_setup':
            out.append(f"- setup: route {f(g(r, 'route', 'len'), 0)} m, ramp at {f(g(r, 'route', 'rampAt'), 0)} m "
                       f"(ramp speed {f(g(r, 'route', 'rampSpeed'), 1)} m/s, noRamp {g(r, 'route', 'noRamp')}); "
                       f"error {g(r, 'A', 'err')}")
        elif k == 'spike_bend':
            out.append(f"- pair B on a {f(g(r, 'B', 'bendDeg'), 1)} deg bend (heading change over 60 m) at s "
                       f"{f(g(r, 'B', 's'), 0)}; error {g(r, 'B', 'err')}")
        elif k == 'coupled':
            out.append(f"- coupled: {r.get('allCoupled')} ({r.get('pairs')} pairs, {f(r.get('waited'), 1)} s)")
        elif k == 'clearance':
            out.append(f"- clearance {r.get('label')}: worst trailer wheel margin {f(r.get('worstWheelMargin'))} m "
                       f"(> 0 = off the road edge), ground gap min/max {f(g(r, 'groundGap', 'p50'))} median, "
                       f"{f(g(r, 'groundGap', 'max'))} max m, overlaps {r.get('overlaps')}, rear axle "
                       f"{f(r.get('rearAxleFromTractor'), 1)} m from the tractor (traffic clears 15 m), coupled "
                       f"{r.get('coupled')}, hitch {f(r.get('hitch'), 3)} m")
        elif k == 'spike_drive':
            out.append(f"- AI drive: {r.get('samples')} samples, reached {f(r.get('endS'), 0)} of "
                       f"{f(r.get('routeLen'), 0)} m")
            for sec, s in (r.get('sections') or {}).items():
                out.append(f"  - {sec}: {s.get('samples')} samples; tractor wheels off road {s.get('tractorWheelOff')} "
                           f"(>1 m {s.get('tractorWheelOff1m')}), trailer wheels off road {s.get('trailerWheelOff')} "
                           f"(>1 m {s.get('trailerWheelOff1m')}); worst margin tractor p95 "
                           f"{f(g(s, 'tractorWorst', 'p95'))} / max {f(g(s, 'tractorWorst', 'max'))}, trailer p95 "
                           f"{f(g(s, 'trailerWorst', 'p95'))} / max {f(g(s, 'trailerWorst', 'max'))} m; articulation "
                           f"p95 {f(g(s, 'articulationDeg', 'p95'), 1)} deg; speed mean {f(g(s, 'speed', 'mean'), 1)} "
                           f"m/s; hitch max {f(g(s, 'hitch', 'max'), 3)} m; off-tracking |trailer - tractor| p95 "
                           f"{f(g(s, 'offTrackAbs', 'p95'))} / max {f(g(s, 'offTrackAbs', 'max'))} m; decoupled samples "
                           f"{s.get('decoupledSamples')}")
        elif k == 'reset':
            out.append(f"- {r.get('mode')}: coupled {r.get('coupled')} (registered {r.get('registered')}), hitch "
                       f"{f(r.get('hitch'), 3)} m, tractor moved {f(r.get('tractorMoved'), 1)} m, trailer moved "
                       f"{f(r.get('trailerMoved'), 1)} m, tractor-trailer {f(r.get('tractorTrailerDist'), 1)} m, upright z {f(r.get('trailerUpZ'))}, ground gap max "
                       f"{f(g(r, 'groundGap', 'max'))} m, trailer active {r.get('trailerActive')}")
        elif k == 'traffic_join':
            for tag in ('T1', 'T2', 'T3'):
                t = r.get(tag) or {}
                out.append(f"- traffic {tag}: in traffic {t.get('inTraffic')}, hasTrailer {t.get('hasTrailer')}, "
                           f"coupled {t.get('coupled')}, joined before coupling {t.get('activatedBeforeCouple')}")
            out.append(f"  - trailers in traffic table: {r.get('trailersInTraffic')}, traffic state {r.get('state')}")
        elif k == 'respawn':
            out.append(f"- respawn {r.get('tag')} (#{r.get('n')}{', FORCED' if r.get('forced') else ''}): hasTrailer {r.get('hasTrailer')}, speed in first "
                       f"1.5 s {f(r.get('speedMin1s'), 1)}..{f(r.get('speedMax1s'), 1)} m/s (at 0.5/1/2/6 s {f(r.get('speedAt05'), 1)}/"
                       f"{f(r.get('speedAt1'), 1)}/{f(r.get('speedAt2'), 1)}/{f(r.get('speedAt6'), 1)}), hitch at 0.5/2/6 s "
                       f"{f(r.get('hitchAt05'))}/{f(r.get('hitchAt2'))}/{f(r.get('hitchAt6'))} m, coupled at 6 s "
                       f"{r.get('coupledAt6')} (throughout from 0.5 s {r.get('coupledFrom05')}), trailer active {r.get('trailerActive')}, trailer wheel margin "
                       f"{f(r.get('trailerWheelMargin'))} m, overlaps {r.get('overlaps')}, moved "
                       f"{f(r.get('movedFrom'), 0)} m")
        elif k == 'respawn_unforced':
            for x in r.get('st') or []:
                out.append(f"- no respawn after {f(r.get('waited'), 0)} s: {x.get('tag')} state {x.get('state')}, focus "
                           f"{f(x.get('focusDist'), 0)} m, finalRadius {f(x.get('finalRadius'), 0)} m, blocked by "
                           f"{x.get('blockedBy')} (own trailer {x.get('blockedByOwnTrailer')})")
        elif k == 'respawn_wait':
            out.append(f"- respawn wait: {f(r.get('waited'), 0)} s, all respawned {r.get('allRespawned')}")
        elif k == 'orphans':
            for x in r.get('pairs') or []:
                out.append(f"- traffic.deleteVehicles {x.get('tag')}: tractor left {x.get('tractorExists')}, trailer "
                           f"left {x.get('trailerExists')}")
    out.append('')
    return out


def report(run_dir):
    recs = load(run_dir)
    lines = [f'# Semi bench report: {os.path.basename(os.path.abspath(run_dir))}\n']
    setup = next((r for r in recs if r.get('k') == 'setup'), None)
    if not recs:
        lines.append('No semi.jsonl in this run (the suite did not get to setup: see runner.log).')
    if setup:
        lim = setup.get('limits') or {}
        bad = [k for k in ('vsync', 'fpsLimitEnabled', 'fpsLimitBackgroundEnabled') if lim.get(k)]
        lines.append(f"- level {setup.get('level')}, game {setup.get('game')}, hwTraffic_main loaded: "
                     f"{setup.get('hwTrafficMain')} (must be False), active mods {setup.get('mods')}")
        lines.append(f"- route {f(g(setup, 'route', 'len'), 0)} m from node {g(setup, 'route', 'startNode')} "
                     f"({f(g(setup, 'route', 'speedLimit'), 1)} m/s), other vehicles at start "
                     f"{setup.get('othersAtStart')}, fps limits on: {bad or 'none'} (reason {lim.get('reason')})")
        mk = g(setup, 'metrics', 'keys') or []
        lines.append(f"- engine metric keys ({len(mk)}): {', '.join(k.split('=')[0] for k in mk) or 'NONE (no split)'}")
        if (g(setup, 'metrics', 'poly') or -1) < 0 and (g(setup, 'metrics', 'draws') or -1) < 0:
            lines.append('- render triangles / draw calls: not exposed by this game build ($GFXDeviceStatistics reads -1, '
                         'also with the GPU timing overlay on; Engine.Render has no getter): tris and draws columns stay empty')
        if setup.get('hwTrafficMain') or bad:
            lines.append('- **INVALID**: the mod is loaded or an fps limit is on')
        lines.append('')
    for fn in (bench_tables, static_tables, crash_tables, spike_tables):
        lines += fn(recs)
    text = '\n'.join(lines) + '\n'
    if os.path.isdir(run_dir):
        with open(os.path.join(run_dir, 'semi_report.md'), 'w', encoding='utf-8') as fp:
            fp.write(text)
    return text


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if not argv:
        print(__doc__)
        return 2
    for d in argv:
        print(report(d))
    return 0


if __name__ == '__main__':
    sys.exit(main())
