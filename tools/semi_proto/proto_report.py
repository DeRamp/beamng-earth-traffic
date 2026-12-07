"""Tables for the semi-proto suites: python tools/semi_proto/proto_report.py runs/<run> [runs/<run2> ...]

Reads semi.jsonl (records k = dyn, crash, phase, spawn) and prints markdown: per rig and test the pass/fail numbers,
the crashes, and frame cost per N against the stock pair of the same launch.
"""
import json, os, sys

NAMES = {'pair': 'stock t82+dryvan', 'lpair': 'hwt_light+hwt_light53', 'art': 'hwt_articulated',
         'lpairN': 'hwt_light+hwt_light53, no ABS', 'artN': 'hwt_articulated, no ABS',
         'artv': 'hwt_articulated, box body', 'b1': 'sweep b1', 'b2': 'sweep b2', 'b3': 'sweep b3', 'b4': 'sweep b4',
         'lpairF': 'hwt_light pair, all meshes', 'artF': 'hwt_articulated, all meshes',
         'lpairB': 'hwt_light pair, shell only', 'artB': 'hwt_articulated, shell only',
         'j1': 'light pair, front damper 15000', 'j2': 'light pair, front damper 22000',
         'artdv': 'hwt_articulated, dry van (runtime meshes)', 'lpair2': 'light pair, brakeSpring 150 + rear damper 25000'}
ONE_BODY = ('art', 'artN', 'artv', 'artF', 'artB', 'artdv')
BENCH_KINDS = ('pair', 'lpair', 'lpair2', 'lpairF', 'lpairB', 'art', 'artF', 'artB', 'artv', 'artdv')


def load(run):
    recs = []
    p = os.path.join(run, 'semi.jsonl')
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


def f(x, n=1):
    if x is None:
        return '-'
    if isinstance(x, bool):
        return 'yes' if x else 'no'
    if isinstance(x, (int, float)):
        return f'{x:.{n}f}'
    return str(x)


def g(d, *ks):
    for k in ks:
        if not isinstance(d, dict):
            return None
        d = d.get(k)
    return d


def mon_worst(r):
    m = r.get('mon') or r.get('vehicles') or {}
    nan = any(v.get('nan') for v in m.values())
    rel = max([v.get('maxNodeRelSpeed') or 0 for v in m.values()] or [0])
    st = max([v.get('stretchMax') or 0 for v in m.values()] or [0])
    br = sum([v.get('brokenNew') or 0 for v in m.values()])
    return nan, rel, st, br


def dyn_table(recs):
    out = ['| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s '
           '| max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |',
           '|' + '---|' * 14]
    for r in recs:
        if r.get('k') != 'dyn':
            continue
        ev = r.get('ev') or {}
        mx = ev.get('max') or {}
        t = r.get('test')
        if t == 'brake':
            res = (f"stop {f(ev.get('dist'))} m (at 100: {f(ev.get('d100'))} m, {f(ev.get('decel'), 2)} m/s2), "
                   f"heading {f(ev.get('headingChange'))} deg, drift {f(mx.get('latDev'), 2)} m")
        elif t == 'lane':
            res = (f"shift {f(mx.get('latDev'), 2)} m{' (other side)' if ev.get('retried') else ''}, "
                   f"art peaks {len(ev.get('artPeaks') or [])}, art end {f(ev.get('artEnd'), 2)}")
        else:
            res = (f"apex cab {f(mx.get('h'), 2)} m / box {f(mx.get('hBox'), 2)} m, pitch {f(mx.get('pitch'))}/"
                   f"{f(mx.get('boxPitch'))} deg, v after {f((ev.get('vEnd') or 0) * 3.6, 0)} km/h, up end {f(ev.get('upEnd'), 2)}")
        nan, rel, st, br = mon_worst(r)
        hitch = (f"{f(r.get('hitchMax'), 3)} / {f(r.get('linkLost'))}" if r.get('kind') not in ONE_BODY
                 else f"hinge {f(r.get('hingeMax'), 3)}")
        out.append(f"| {NAMES.get(r.get('kind'), r.get('kind'))} | {t} | {r.get('invalid') or 'ok'} | {f(r.get('vmaxKmh'))} "
                   f"| {f(r.get('t97'))} | {f((ev.get('v') or 0) * 3.6)} | {res} | {f(mx.get('roll'))}/{f(mx.get('boxRoll'))} "
                   f"| {f(mx.get('yawRate'))}/{f(mx.get('boxYawRate'))} | {f(mx.get('art'))} | {hitch} "
                   f"| {f(nan)} / {f(rel, 0)} / {f(st, 2)} / {br} | {f(g(r, 'frameMs', 'p50'), 2)}/{f(g(r, 'frameMs', 'p95'), 2)} "
                   f"| {f(g(r, 'sim', 'mean'), 3)} |")
    # brake test detail (2026-12-07 day, contrarian brake 1/4/6/9/13): conditions at the event and the yaw rate over
    # 0.1 s sim windows, sd / max per speed band (above / below 15 km/h, and the 3 s after the stop), cab and box
    rows = [r for r in recs if r.get('k') == 'dyn' and r.get('test') == 'brake']
    if rows:
        out += ['', 'Brake detail: held s before / turn over next 150 m deg / event km/h / art at event / stop s / '
                'd raw m / d at 100 m / max heading dev deg / wheel off road m / trailer brake max; cab yaw sd/max '
                'hi | lo | post; box yaw sd/max hi | lo | post', '']
        for r in rows:
            ev = r.get('ev') or {}
            b = ev.get('bins') or {}
            pb = ev.get('pbins') or {}
            def band(w, bb=None):
                bb = b if bb is None else bb
                return ' | '.join(f"{f(g(bb, k, w, 'sd'), 2)}/{f(g(bb, k, w, 'max'), 1)}" for k in ('hi', 'lo', 'post'))
            out.append(f"- {NAMES.get(r.get('kind'), r.get('kind'))} [{r.get('invalid') or 'ok'}]: {f(ev.get('held'))} / "
                       f"{f(ev.get('routeTurn150'), 1)} / {f((ev.get('v') or 0) * 3.6)} / {f(ev.get('art0'), 2)} / "
                       f"{f(ev.get('stopT'))} / {f(ev.get('dist'))} / {f(ev.get('d100'))} / {f(g(ev, 'max', 'hDev'), 1)} / "
                       f"{f(ev.get('wheelOut'), 2)} / {f(ev.get('trlBrakeMax'), 2)}; cab {band('cab')}; box {band('box')}; "
                       f"pitch rate cab {band('cab', pb)}; box {band('box', pb)}")
        by = {}
        for r in rows:
            if not r.get('invalid'):
                by.setdefault(r.get('kind'), []).append(r)
        if by:
            out += ['', 'Brake, valid runs per rig: d at 100 km/h; cab yaw-rate sd below 15 km/h / after the stop; cab '
                    'pitch-rate sd below 15 km/h / after the stop (each run)', '']
            for k, rs in by.items():
                out.append(f"- {NAMES.get(k, k)}: " + ', '.join(f(g(x, 'ev', 'd100')) for x in rs) + ' m; yaw '
                           + ', '.join(f"{f(g(x, 'ev', 'bins', 'lo', 'cab', 'sd'), 2)}/{f(g(x, 'ev', 'bins', 'post', 'cab', 'sd'), 2)}" for x in rs)
                           + '; pitch ' + ', '.join(f"{f(g(x, 'ev', 'pbins', 'lo', 'cab', 'sd'), 2)}/{f(g(x, 'ev', 'pbins', 'post', 'cab', 'sd'), 2)}" for x in rs))
    jr = [r for r in recs if r.get('k') == 'dyn' and r.get('test') == 'jump']
    if jr:
        out += ['', 'Jump landing: pitch change in the 2 s after touchdown, cab / box (deg)', '']
        for r in jr:
            out.append(f"- {NAMES.get(r.get('kind'), r.get('kind'))} [{r.get('invalid') or 'ok'}]: "
                       f"{f(g(r, 'ev', 'landPitch'), 2)} / {f(g(r, 'ev', 'landBoxPitch'), 2)}")
    out.append('')
    out.append('Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass')
    out.append('')
    seen = set()
    for r in recs:
        if r.get('k') != 'dyn' or r.get('kind') in seen:
            continue
        seen.add(r.get('kind'))
        s = r.get('settle') or {}
        v = r.get('verify') or {}
        out.append(f"- {NAMES.get(r.get('kind'))}: cab {f(s.get('roll'), 2)}/{f(s.get('pitch'), 2)} deg, box "
                   f"{f(s.get('boxRoll'), 2)}/{f(s.get('boxPitch'), 2)} deg, ref h {f(s.get('refH'), 2)} m, hub gap "
                   f"{f(g(s, 'hubGapTractor', 'mean'), 2)}/{f(g(s, 'hubGapTrailer', 'mean'), 2)} m, coupled {f(s.get('coupled'))}, "
                   f"nodes {g(v, 'tractor', 'nodes')}/{g(v, 'trailer', 'nodes')}, mass {f(g(v, 'tractor', 'mass'), 0)}/"
                   f"{f(g(v, 'trailer', 'mass'), 0)} kg")
    return out


def crash_table(recs):
    out = ['| rig | mode | valid | impact km/h | exploded | NaN / max node m/s / stretch / broken (all bodies) | coupled after '
           '/ hinge m | frame ms p95 |', '|' + '---|' * 8]
    for r in recs:
        if r.get('k') != 'crash':
            continue
        nan, rel, st, br = mon_worst(r)
        c = f"{f(r.get('coupledAfter'))}" if r.get('kind') not in ONE_BODY else f"hinge {f(r.get('hingeStretchMax'), 3)}"
        out.append(f"| {NAMES.get(r.get('kind') or 'pair')} | {r.get('mode')} | {f(r.get('valid'))} | {f(r.get('impactKmh'))} "
                   f"| {f(r.get('exploded'))} | {f(nan)} / {f(rel, 0)} / {f(st, 2)} / {br} | {c} | {f(g(r, 'frameMs', 'p95'), 2)} |")
    return out


def bench_table(recs):
    ph = {r['name']: r for r in recs if r.get('k') == 'phase'}
    out = ['| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |',
           '|' + '---|' * 8]
    for name in ('empty_a', 'empty_b'):
        r = ph.get(name)
        if r:
            out.append(f"| 0 | {name} | {f(g(r, 'cols', 'ms', 'mean'), 2)} / {f(g(r, 'cols', 'ms', 'p95'), 2)} | "
                       f"{f(g(r, 'cols', 'phys', 'mean'), 2)} | {f(g(r, 'cols', 'sim', 'mean'), 3)} | - | - | - |")
    for n in (2, 4, 6):
        for k in [k + suf for k in BENCH_KINDS for suf in ('', '_b')]:
            r = ph.get(f'{k}_{n}') if not k.endswith('_b') else ph.get(f'{k[:-2]}_{n}_b')
            if not r:
                continue
            k = k[:-2] if k.endswith('_b') else k
            out.append(f"| {n} | {NAMES[k]} | {f(g(r, 'cols', 'ms', 'mean'), 2)} / {f(g(r, 'cols', 'ms', 'p95'), 2)} | "
                       f"{f(g(r, 'cols', 'phys', 'mean'), 2)} | {f(g(r, 'cols', 'sim', 'mean'), 3)} | "
                       f"{r.get('coupledAtEnd')}/{r.get('nPairs')} | {f(g(r, 'inView', 'mean'), 1)} | "
                       f"{f((g(r, 'speed', 'mean') or 0) * 3.6)} |")
    # marginal cost per added rig: least-squares slope over N = 0 (mean of empty_a / empty_b), 2, 4, 6
    def col(r, k):
        return g(r, 'cols', k, 'mean')
    e0 = [ph.get('empty_a'), ph.get('empty_m'), ph.get('empty_b')]
    e0 = [x for x in e0 if x]
    if e0:
        out.append('')
        out.append('Marginal cost per rig (slope over N = 0/2/4/6, both ABBA passes pooled when there are two, ms): '
                   'frame / physics / render CPU (excl. GPU wait) / render incl. GPU wait / GPU / GE Lua / shadows / main render / reflections')
        out.append('')
        cols_ = ('ms', 'phys', 'rendCpu', 'rend', 'gpu', 'lua', 'rShadow', 'rMain', 'rRefl')
        for k in BENCH_KINDS:
            res = []
            for c in cols_:
                pts = [(0, sum(col(x, c) for x in e0) / len(e0))] if all(col(x, c) is not None for x in e0) else []
                for n in (2, 4, 6):
                    for nm in (f'{k}_{n}', f'{k}_{n}_b'):
                        r = ph.get(nm)
                        if r and col(r, c) is not None:
                            pts.append((n, col(r, c)))
                if len(pts) >= 2:
                    mx = sum(p[0] for p in pts) / len(pts)
                    my = sum(p[1] for p in pts) / len(pts)
                    den = sum((p[0] - mx) ** 2 for p in pts)
                    res.append(sum((p[0] - mx) * (p[1] - my) for p in pts) / den if den else None)
                else:
                    res.append(None)
            if any(x is not None for x in res):
                out.append(f"- {NAMES[k]}: " + ' / '.join(f(x, 3) for x in res))
    return out


def render_table(recs):
    ph = {r['name'][2:]: r for r in recs if r.get('k') == 'phase' and str(r.get('name', '')).startswith('r_')}
    keys = ('ms', 'rendCpu', 'rMain', 'rShadow', 'rRefl', 'rMisc', 'rPre', 'rOther', 'rPost', 'gpu', 'cpu', 'gpuW', 'phys',
            'pvl', 'lua', 'spoly', 'dc')
    out = ['| phase | toggles | phys | veh | frames | ' + ' | '.join(keys) + ' | rendCpu sd | in view | flags |',
           '|' + '---|' * (len(keys) + 8)]
    for nm, r in ph.items():
        fl = []
        if (g(r, 'cols', 'gpu', 'mean') or 0) >= (g(r, 'cols', 'cpu', 'mean') or 1e9):
            fl.append('GPU-bound')
        if not r.get('physRunning') and (g(r, 'cols', 'pvl', 'mean') or 0) > 0.02:
            fl.append('vehicle Lua/physics not idle')
        out.append(f"| {nm} | {r.get('toggles') or ''} | {f(r.get('physRunning'))} | {r.get('nVeh')} | {r.get('frames')} | "
                   + ' | '.join(f(g(r, 'cols', k, 'mean'), 3) for k in keys)
                   + f" | {f(g(r, 'cols', 'rendCpu', 'sd'), 3)} | {f(g(r, 'inView', 'mean'), 1)} | {', '.join(fl)} |")
    # per rig: (phase - its baseline) / 5, per render column
    def d(a, b):
        ra, rb = ph.get(a), ph.get(b)
        if not (ra and rb):
            return None
        return [((g(ra, 'cols', k, 'mean') or 0) - (g(rb, 'cols', k, 'mean') or 0)) / 5 for k in ('ms', 'rendCpu', 'rMain', 'rShadow', 'rRefl', 'gpu')]
    noise = None
    if ph.get('empty_a') and ph.get('empty_b'):
        noise = abs((g(ph['empty_a'], 'cols', 'rendCpu', 'mean') or 0) - (g(ph['empty_b'], 'cols', 'rendCpu', 'mean') or 0)) / 5
    out += ['', 'Per rig (ms, (phase - baseline) / 5): frame / render CPU / main / shadows / reflections / GPU'
            + (f'; drift empty_a vs empty_b {noise:.3f} ms per rig (treat smaller splits as noise)' if noise is not None else ''), '']
    for k in ('art', 'artB', 'pair'):
        for lab, a, b in ((f'{k} visible paused', k, 'empty_a'), (f'{k} visible again (drift)', f'{k}_b', 'empty_b'),
                          (f'{k} visible minus hidden', k, f'{k}_hidden'),
                          (f'{k} shadows off, vs empty shadows off', f'{k}_noshadow', 'empty_noshadow_a'),
                          (f'{k} running minus paused', f'{k}_run', k), (f'{k} near camera paused', f'{k}_near', 'empty_near_a'),
                          (f'{k} near running minus paused', f'{k}_near_run', f'{k}_near'), (f'{k} alpha 0 minus hidden', f'{k}_alpha0', f'{k}_hidden')):
            x = d(a, b)
            if x:
                out.append(f'- {lab}: ' + ' / '.join(f(v, 3) for v in x))
    return out


def scan_log(run, mark, pat):
    """Lines of runs/<run>/beamng.log after `mark` up to the next HWT_SEMI_MARK_ that contain any of pat's
    comma-separated strings (SB.logScan only records the mark: reading the open log in game hung the game)."""
    path = os.path.join(run, 'beamng.log')
    if not mark or not os.path.isfile(path):
        return None, []
    with open(path, encoding='utf-8', errors='replace') as f:
        lines = f.read().splitlines()
    start = next((i for i, ln in enumerate(lines) if mark in ln), None)
    if start is None:
        return None, []
    pats = [p for p in (pat or 'hwt_dryvan_').split(',') if p]
    hits = []
    for ln in lines[start + 1:]:
        if 'HWT_SEMI_MARK_' in ln:
            break
        if any(p in ln for p in pats):
            hits.append(ln[:240])
    return len(hits), hits


def assets_table(recs, run=None):
    out = []
    for r in recs:
        if r.get('k') == 'assets':
            res = r.get('res') or {}
            out.append(f"- assets {r.get('op')}: ok {res.get('ok')}, copied {res.get('copied')}, reason {res.get('reason')}, "
                       f"err {res.get('err')}, bytes {res.get('bytes')}, files {res.get('files')}")
        elif r.get('k') == 'logscan':
            if r.get('deferred') and run:
                r = dict(r)
                r['n'], r['hits'] = scan_log(run, r.get('mark'), r.get('pat'))
                if r['n'] is None:
                    r['n'] = 'mark not found in beamng.log:'
            out.append(f"- log after {r.get('mark')} ({r.get('tag')}): {r.get('n')} lines with {r.get('pat')!r}"
                       + (': ' + ' / '.join((r.get('hits') or [])[:3]) if r.get('n') else ''))
    return out


def main():
    for run in sys.argv[1:]:
        recs = load(run)
        print(f'# {run}\n')
        if any(r.get('k') == 'dyn' for r in recs):
            print('\n'.join(['## Driving'] + [''] + dyn_table(recs)) + '\n')
        if any(r.get('k') == 'crash' for r in recs):
            print('\n'.join(['## Crash'] + [''] + crash_table(recs)) + '\n')
        if any(r.get('k') in ('assets', 'logscan') for r in recs):
            print('\n'.join(['## Runtime dry van meshes'] + [''] + assets_table(recs)) + '\n')
        if any(r.get('k') == 'phase' and str(r.get('name', '')).startswith('r_') for r in recs):
            print('\n'.join(['## Render split'] + [''] + render_table(recs)) + '\n')
        if any(r.get('k') == 'phase' and not str(r.get('name', '')).startswith('r_') for r in recs):
            print('\n'.join(['## Bench'] + [''] + bench_table(recs)) + '\n')


if __name__ == '__main__':
    main()
