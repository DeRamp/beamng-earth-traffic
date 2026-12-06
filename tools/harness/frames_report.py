#!/usr/bin/env python3
"""Reads a frames-i405 run (tools/harness/frames_probe.lua) and says, per phase, where the frame-to-frame shake of
the model car beside the player comes from.

    python tools/harness/frames_report.py runs/<id>            # report.json of the run
    python tools/harness/frames_report.py runs/<id> --csv out/  # also write each phase's rows as CSV

Per frame k (rows in draw order, one car at a time):
  physics frame  how far the player's ref node moved from this onUpdate to the next, over his speed: the time the
                 game's physics advanced him between the frames shown (what the camera follows). Compared with each
                 clock the mod could use (dtSim of this or an earlier frame, dtReal, wall time) and with the step of
                 the drawn model time (steps + alpha) x 0.2 s: the clock the player matches is the one to draw on.
  shake          for a position series x: e_k = (x_k - x_k-1) - (x_k-1 - x_k-2) * dt_k / dt_k-1, along the player's
                 heading (a steady motion gives 0). Shown for the car in the world, the player's ref node, the camera,
                 and the car relative to the ref node at draw time, to the player where the frame shows him (car-shown:
                 the next onUpdate's ref node) and to the camera (what the eye sees beside the player).
"""
import argparse
import json
import math
import os
import sys

PHASES = {0: 'shipped (onPreRender + player clock)', 1: 'onPreRender, model time',
          2: 'onUpdate (0.11.0)', 3: 'shipped with pixel skip'}


def load(run_dir):
    with open(os.path.join(run_dir, 'report.json'), encoding='utf-8') as f:
        rep = json.load(f)
    out = {}
    for st in rep.get('steps') or []:
        reply = st.get('reply') or {}
        res = reply.get('result') if isinstance(reply, dict) else None
        if isinstance(res, dict) and 'rows' in res and 'cols' in res:
            cols = res['cols'].split(',')
            rows = [dict(zip(cols, map(float, r.split(',')))) for r in res['rows']]
            if rows:
                out[int(rows[0]['phase'])] = rows
    return out


def pct(xs, q):
    if not xs:
        return None
    s = sorted(xs)
    return s[max(0, min(len(s) - 1, int(round(len(s) * q)) - 1))]


def stats(xs):
    a = [abs(x) for x in xs]
    if not a:
        return 'no samples'
    over = lambda t: 100.0 * sum(1 for x in a if x > t) / len(a)  # noqa: E731
    return (f'p50 {pct(a, .5) * 100:5.1f} cm  p95 {pct(a, .95) * 100:5.1f} cm  p99 {pct(a, .99) * 100:5.1f} cm  '
            f'>2cm {over(.02):4.1f}%  >5cm {over(.05):4.1f}%  (n {len(a)})')


def rms(xs):
    return math.sqrt(sum(x * x for x in xs) / len(xs)) if xs else None


def ms(x):
    return None if x is None else round(1000 * x, 2)


def analyse(rows, mdt=0.2):
    out = {'frames': len(rows)}
    out['flags'] = sorted({(int(r['preRender']), int(r['playerClock']), round(r['pixSkip'], 2), int(r['where']))
                           for r in rows})
    out['refNode'] = sum(1 for r in rows if r['rnx'] > -1e8) > len(rows) // 2

    def nxt(i):   # the next row is the next frame, with no rebase / teleport between them
        return (i + 1 < len(rows) and rows[i + 1]['frame'] == rows[i]['frame'] + 1
                and rows[i + 1]['jumpT'] == rows[i]['jumpT'] and rows[i + 1]['urnx'] > -1e8 and rows[i]['urnx'] > -1e8)
    # one frame of the game's physics for the player: onUpdate to the next onUpdate, over his speed. This is the
    # time the camera moved through when frame i was shown.
    tphys = {}
    for i, r in enumerate(rows):
        if nxt(i) and r['upv'] > 5:
            n = rows[i + 1]
            tphys[i] = math.dist((n['urnx'], n['urny'], n['urnz']), (r['urnx'], r['urny'], r['urnz'])) / (
                (r['upv'] + n['upv']) / 2)
    out['tphys_ms p5/50/95'] = [ms(pct(list(tphys.values()), q)) for q in (.05, .5, .95)] if tphys else None
    # which clock matches the player's physics frame: dtSim of this frame (lag 0), of 1 or 2 frames before,
    # this frame's dtReal, the wall time between draws
    clocks = {}
    for i, tp in tphys.items():
        for L in (0, 1, 2):
            j = i - L
            if j >= 0 and rows[j]['updDtSim'] > 0 and rows[i]['frame'] - rows[j]['frame'] == L:
                clocks.setdefault(f'dtSim lag {L}', []).append(tp - rows[j]['updDtSim'])
        if rows[i]['drawDt'] > 0:
            clocks.setdefault('dtReal', []).append(tp - rows[i]['drawDt'])
        if i > 0 and rows[i - 1]['frame'] == rows[i]['frame'] - 1:
            clocks.setdefault('wall', []).append(tp - (rows[i]['wall'] - rows[i - 1]['wall']))
    out['player physics frame minus clock, rms ms'] = {k: ms(rms(v)) for k, v in clocks.items()}
    # the drawn model time T = (steps + alpha) x mdt, frame to frame, against the player's physics frame
    dT, dTx = [], []
    for i, tp in tphys.items():
        if i > 0 and rows[i - 1]['frame'] == rows[i]['frame'] - 1:
            a, b = rows[i], rows[i - 1]
            d = ((a['steps'] + a['alpha']) - (b['steps'] + b['alpha'])) * mdt
            dT.append(d - tp)
            dTx.append((d - tp) * a['cv'])
    out['drawn time step minus player physics frame, rms ms'] = ms(rms(dT))
    out['  same x car speed (relative jump), p50/95/99 cm'] = [round(100 * pct([abs(x) for x in dTx], q), 1)
                                                               for q in (.5, .95, .99)] if dTx else None
    out['ref moved between draw and next onUpdate cm p50/95'] = None
    gap = [math.dist((rows[i + 1]['urnx'], rows[i + 1]['urny']), (rows[i]['rnx'], rows[i]['rny']))
           for i in range(len(rows)) if nxt(i) and rows[i]['rnx'] > -1e8]
    if gap:
        out['ref moved between draw and next onUpdate cm p50/95'] = [round(100 * pct(gap, q), 2) for q in (.5, .95)]
    # where the player / camera are when frame i is shown: the next onUpdate's reads
    for i in range(len(rows)):
        if nxt(i):
            n = rows[i + 1]
            rows[i]['sx'], rows[i]['sy'] = n['urnx'], n['urny']
            rows[i]['scx'], rows[i]['scy'] = n['ucx'], n['ucy']
    series = {'car': [], 'ref': [], 'scene': [], 'cam': [], 'shown-cam': [], 'car-ref': [], 'car-shown': [],
              'car-cam': [], 'car-shown-cam': [], 'scene-ref': []}
    for i in range(2, len(rows)):
        a, b, c = rows[i], rows[i - 1], rows[i - 2]
        if not (a['carId'] == b['carId'] == c['carId'] and a['carId'] > 0 and a['lvl'] == b['lvl'] == c['lvl']):
            continue
        if not (a['frame'] - b['frame'] == 1 == b['frame'] - c['frame'] and a['jumpT'] == c['jumpT']):
            continue
        if not all('sx' in r for r in (a, b, c)):
            continue
        if i not in tphys or (i - 1) not in tphys:
            continue
        k = tphys[i] / tphys[i - 1]
        if not 0.5 < k < 2:
            continue
        hx, hy = a['rnx'] - c['rnx'], a['rny'] - c['rny']
        hn = math.hypot(hx, hy)
        if hn < 0.05:
            continue
        hx, hy = hx / hn, hy / hn

        def e(fx, fy):
            return ((fx(a) - fx(b)) - (fx(b) - fx(c)) * k) * hx + ((fy(a) - fy(b)) - (fy(b) - fy(c)) * k) * hy
        series['car'].append(e(lambda r: r['cx'], lambda r: r['cy']))
        series['ref'].append(e(lambda r: r['rnx'], lambda r: r['rny']))
        series['scene'].append(e(lambda r: r['gpx'], lambda r: r['gpy']))
        series['cam'].append(e(lambda r: r['cmx'], lambda r: r['cmy']))
        series['shown-cam'].append(e(lambda r: r['scx'], lambda r: r['scy']))
        series['car-ref'].append(e(lambda r: r['cx'] - r['rnx'], lambda r: r['cy'] - r['rny']))
        series['car-shown'].append(e(lambda r: r['cx'] - r['sx'], lambda r: r['cy'] - r['sy']))
        series['car-cam'].append(e(lambda r: r['cx'] - r['cmx'], lambda r: r['cy'] - r['cmy']))
        series['car-shown-cam'].append(e(lambda r: r['cx'] - r['scx'], lambda r: r['cy'] - r['scy']))
        series['scene-ref'].append(e(lambda r: r['gpx'] - r['rnx'], lambda r: r['gpy'] - r['rny']))
    out['shake'] = {k: stats(v) for k, v in series.items()}
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run_dir')
    ap.add_argument('--csv')
    a = ap.parse_args()
    phases = load(a.run_dir)
    if not phases:
        print('no frames_* results in', a.run_dir)
        return 1
    for ph, rows in sorted(phases.items()):
        print(f'== phase {ph}: {PHASES.get(ph, "?")}')
        r = analyse(rows)
        for key, val in r.items():
            if key == 'shake':
                for name, s in val.items():
                    print(f'   shake {name:13s} {s}')
            else:
                print(f'   {key}: {val}')
        if a.csv:
            os.makedirs(a.csv, exist_ok=True)
            with open(os.path.join(a.csv, f'frames_{ph}.csv'), 'w', encoding='utf-8') as f:
                cols = list(rows[0])
                f.write(','.join(cols) + '\n')
                for row in rows:
                    f.write(','.join(f'{row[c]:.6f}' for c in cols) + '\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
