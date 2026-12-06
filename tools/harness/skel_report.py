"""Step 0 of docs/plan-road-skeleton.md: read diag-skel-* runs (skeleton_probe.lua results) and print the numbers.

    python tools/harness/skel_report.py runs/<run> [runs/<run> ...]          # summary per run
    python tools/harness/skel_report.py runs/<run> --fixtures                # also write tests/lua/fixtures/earthroads/

Each probe result is one JSON string in report.json (step 'save' skel_<tag>_<name>). Frame times per phase come from
perf.jsonl (game time t), split at the probe results' own t.
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FIXTURES = os.path.join(ROOT, 'tests', 'lua', 'fixtures', 'earthroads')
GRAPH_M = 600


def results(run):
    rep = json.load(open(os.path.join(run, 'report.json'), encoding='utf-8'))
    out = {}
    for st in rep.get('steps') or []:
        name = (st.get('step') or {}).get('save')
        res = (st.get('reply') or {}).get('result')
        if name and name.startswith('skel_') and isinstance(res, dict):     # a poll (count)
            out[name[5:]] = dict(res, waited_s=(st.get('reply') or {}).get('waited_s'))
        elif name and name.startswith('skel_') and isinstance(res, str):
            try:
                out[name[5:]] = json.loads(res)
            except ValueError:
                out[name[5:]] = {'err': 'bad json'}
        elif name and name.startswith('skel_'):
            out[name[5:]] = {'err': (st.get('reply') or {}).get('err') or 'no result'}
    return out, rep


def perf_phases(run, res):
    p = os.path.join(run, 'perf.jsonl')
    if not os.path.isfile(p):
        return {}
    frames = []
    for line in open(p, encoding='utf-8'):
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get('k') == 'pf' and isinstance(d.get('ms'), (int, float)):
            frames.append((d['t'], d['ms']))
    marks = sorted((r['t'], k) for k, r in res.items() if isinstance(r, dict) and isinstance(r.get('t'), (int, float)))
    cuts = {}
    for t, k in marks:
        for ph in ('base', 'req', 'parse_off', 'parse_on', 'lights', 'stop'):
            if k.endswith('_' + ph) and ph not in cuts:
                cuts[ph] = t
    order = [k for k in ('base', 'req', 'parse_off', 'parse_on', 'lights', 'stop') if k in cuts]
    out = {}
    for a, b in zip(order, order[1:]):
        ms = sorted(m for t, m in frames if cuts[a] <= t < cuts[b])
        if ms:
            q = lambda f: ms[min(len(ms) - 1, int(f * len(ms)))]
            out[f'{a}->{b}'] = {'frames': len(ms), 'p50': round(q(0.5), 2), 'p95': round(q(0.95), 2),
                                'p99': round(q(0.99), 2), 'max': round(ms[-1], 2), 'over33': sum(1 for m in ms if m > 33)}
    return out


TRIM_BYTES = 3_000_000
TRIM_M = 3000


def _full(v):
    """%.17g strings from the probe back to floats (lists and dicts too)"""
    if isinstance(v, str):
        try:
            return float(v)
        except ValueError:
            return v
    if isinstance(v, list):
        return [_full(x) for x in v]
    if isinstance(v, dict):
        return {k: _full(x) for k, x in v.items()}
    return v


def write_fixture(tag, dump, file_dump=False):
    """file_dump: the whole-ring dump (skel_dump_<tag>.json, all classes, full-precision frames); else the old reply
    dump (~20 tiles, major paths). Over TRIM_BYTES, only paths within TRIM_M of the car are kept."""
    os.makedirs(FIXTURES, exist_ok=True)
    tiles = dump.get('tiles') or []
    g = dump.get('graph') or None
    pose = dump.get('pose') or {}
    if g and pose.get('x') is not None:      # trimmed: the server graph within GRAPH_M of the car, cm precision
        r2 = GRAPH_M ** 2
        keep = {k: [round(v, 2) if isinstance(v, float) else v for v in n] for k, n in (g.get('nodes') or {}).items()
                if (n[0] - pose['x']) ** 2 + (n[1] - pose['y']) ** 2 < r2}
        g = dict(g, nodes=keep, edges=[e for e in g.get('edges') or [] if str(e[0]) in keep and str(e[1]) in keep])
        if g.get('anchorFull'):
            g['anchor'] = _full(g.pop('anchorFull'))
    if file_dump:
        for t in tiles:
            if t.get('frameFull') is not None:
                t['frame'] = _full(t.pop('frameFull'))
        pf = dump.get('poseFull') or {}
        pose = dict(pose, **{k: _full(v) for k, v in pf.items() if v is not None})
        note = ('BeamNG.Earth 1.11.1-beta route tiles: every tile held once the near and far rings stopped growing, '
                'all road classes, frame lat/lon at full precision, points in the tile frame at cm, dM = the distance from the car '
                'to the nearest point of the path; and the server graph within 600 m of the car. From '
                'tools/harness/skeleton_probe.lua dump (suite diag-skel-dump-*, docs/plan-road-skeleton.md)')
    else:
        note = ('BeamNG.Earth 1.11.1-beta route tiles (major paths only) and the server graph within 600 m of '
                'the car, from tools/harness/skeleton_probe.lua dump (step 0, docs/plan-road-skeleton.md)')
    data = {'note': note, 'pose': pose, 'tiles': tiles, 'graph': g}
    text = json.dumps(data, separators=(',', ':'))
    trimmed = False
    if len(text) > TRIM_BYTES:
        trimmed = True
        kept = []
        for t in tiles:
            ps = [p for p in t.get('paths') or [] if p.get('dM') is not None and p['dM'] <= TRIM_M]
            if ps:
                kept.append(dict(t, paths=ps))
        data['tiles'] = kept
        data['note'] += f'; trimmed to paths within {TRIM_M} m of the car'
        text = json.dumps(data, separators=(',', ':'))
    path = os.path.join(FIXTURES, f'{tag}.json')
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)
    return path, os.path.getsize(path), {'tiles': len(data['tiles']), 'trimmed': trimmed}


def main(argv):
    runs = [a for a in argv if not a.startswith('--')]
    for run in runs:
        res, rep = results(run)
        print(f'=== {os.path.basename(run)}  verdict {rep.get("verdict")}  log_errors {len(rep.get("log_errors") or [])}')
        for k in sorted(res, key=lambda k: res[k].get('t') or 0 if isinstance(res[k], dict) else 0):
            r = res[k]
            if 'err' in r:
                print(f'  {k}: ERR {r["err"]}')
                continue
            tvs = r.get('tv') or {}
            line = (f'  {k:16s} t {r.get("t")} tiles {tvs.get("tiles")} routes {tvs.get("routes")} pend {tvs.get("pendingPoints")}'
                    f' pts {tvs.get("points")} def {tvs.get("deferred")} cars {tvs.get("cars")} req {tvs.get("requested")}'
                    f' night {tvs.get("isNight")} | sampleMs {r.get("sampleMs")} head {r.get("headingCheck")}')
            print(line)
        print('  perf', json.dumps(perf_phases(run, res)))
        for k, r in res.items():
            if isinstance(r, dict) and r.get('dumpSummary'):
                print(f'  {k} summary', json.dumps(r['dumpSummary']))
        if '--fixtures' in argv:
            done = set()
            for f in sorted(os.listdir(run)):
                if f.startswith('skel_dump_') and f.endswith('.json'):
                    tag = f[len('skel_dump_'):-5]
                    print('  fixture', write_fixture(tag, json.load(open(os.path.join(run, f), encoding='utf-8')),
                                                     file_dump=True))
                    done.add(tag)
            for k, r in res.items():
                if k.endswith('_dump') and k[:-5] in done:
                    continue
                if k.endswith('_dump') and isinstance(r, dict) and r.get('dump'):
                    print('  fixture', write_fixture(k[:-5], r['dump']))


if __name__ == '__main__':
    main(sys.argv[1:])
