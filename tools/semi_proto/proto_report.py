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
         'j1': 'light pair, front damper 15000', 'j2': 'light pair, front damper 22000'}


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
        hitch = (f"{f(r.get('hitchMax'), 3)} / {f(r.get('linkLost'))}" if r.get('kind') not in ('art', 'artN', 'artv')
                 else f"hinge {f(r.get('hingeMax'), 3)}")
        out.append(f"| {NAMES.get(r.get('kind'), r.get('kind'))} | {t} | {r.get('invalid') or 'ok'} | {f(r.get('vmaxKmh'))} "
                   f"| {f(r.get('t97'))} | {f((ev.get('v') or 0) * 3.6)} | {res} | {f(mx.get('roll'))}/{f(mx.get('boxRoll'))} "
                   f"| {f(mx.get('yawRate'))}/{f(mx.get('boxYawRate'))} | {f(mx.get('art'))} | {hitch} "
                   f"| {f(nan)} / {f(rel, 0)} / {f(st, 2)} / {br} | {f(g(r, 'frameMs', 'p50'), 2)}/{f(g(r, 'frameMs', 'p95'), 2)} "
                   f"| {f(g(r, 'sim', 'mean'), 3)} |")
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
        c = f"{f(r.get('coupledAfter'))}" if r.get('kind') not in ('art', 'artN', 'artv') else f"hinge {f(r.get('hingeStretchMax'), 3)}"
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
        for k in ('pair', 'lpair', 'lpairF', 'lpairB', 'art', 'artF', 'artB', 'artv'):
            r = ph.get(f'{k}_{n}')
            if not r:
                continue
            out.append(f"| {n} | {NAMES[k]} | {f(g(r, 'cols', 'ms', 'mean'), 2)} / {f(g(r, 'cols', 'ms', 'p95'), 2)} | "
                       f"{f(g(r, 'cols', 'phys', 'mean'), 2)} | {f(g(r, 'cols', 'sim', 'mean'), 3)} | "
                       f"{r.get('coupledAtEnd')}/{r.get('nPairs')} | {f(g(r, 'inView', 'mean'), 1)} | "
                       f"{f((g(r, 'speed', 'mean') or 0) * 3.6)} |")
    # marginal cost per added rig: least-squares slope over N = 0 (mean of empty_a / empty_b), 2, 4, 6
    def col(r, k):
        return g(r, 'cols', k, 'mean')
    e0 = [ph.get('empty_a'), ph.get('empty_b')]
    e0 = [x for x in e0 if x]
    if e0:
        out.append('')
        out.append('Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua')
        out.append('')
        for k in ('pair', 'lpair', 'lpairF', 'lpairB', 'art', 'artF', 'artB', 'artv'):
            res = []
            for c in ('ms', 'phys', 'rend', 'gpu', 'lua'):
                pts = [(0, sum(col(x, c) for x in e0) / len(e0))] if all(col(x, c) is not None for x in e0) else []
                for n in (2, 4, 6):
                    r = ph.get(f'{k}_{n}')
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


def main():
    for run in sys.argv[1:]:
        recs = load(run)
        print(f'# {run}\n')
        if any(r.get('k') == 'dyn' for r in recs):
            print('\n'.join(['## Driving'] + [''] + dyn_table(recs)) + '\n')
        if any(r.get('k') == 'crash' for r in recs):
            print('\n'.join(['## Crash'] + [''] + crash_table(recs)) + '\n')
        if any(r.get('k') == 'phase' for r in recs):
            print('\n'.join(['## Bench'] + [''] + bench_table(recs)) + '\n')


if __name__ == '__main__':
    main()
