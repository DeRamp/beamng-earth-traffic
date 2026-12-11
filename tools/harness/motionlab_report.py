#!/usr/bin/env python3
"""Motion lab results (tools/harness/motionlab.lua): what was asked for (the in-game log) and what was drawn (the
screen capture), per lane, plus a short clip for Aidan (one pass at real speed, then the middle 2 s at 1/4 speed, the
numbers written on it).

    python tools/harness/motionlab_report.py runs/<run>            # every capture_*.mp4 in the run folder
    python tools/harness/motionlab_report.py runs/<run> --no-clip  # metrics only

Needs numpy and ffmpeg (+ ffprobe) on PATH. Writes runs/<run>/motionlab.json, motionlab.md and clip_<case>.mp4.

Video metrics (plan doc: https://claude.ai/artifact/VoUPJGeaQcZXWDxsWCb7YR, "Metrics and pass/fail"):
  The camera never moves, so the background is the per-pixel median of sampled frames (RGB, largest channel
  difference); each object is found in its own
  horizontal band (lanes run along screen x: soft-body car A at the bottom, then B, B's marker, C, C's marker).
  V1 fresh: of the captured frames where the soft-body car moved, the share where the object moved too. A recorder
     that doubles or drops a frame does it to both, so the ratio is the object's own update rate against the car's.
  V2 evenness: std / mean of the object's per-frame step on those frames.
  V3 biggest step: largest step / the soft-body car's median step (one skipped frame = 2.0).
  V4 mesh vs marker: std of (mesh x - marker x), in px and in frames of motion (a mesh drawn a frame late sits a
     steady step behind its marker: shows as a mean offset that the other lane does not have).
Log metrics: L1 call coverage (frames with setPosRot called / frames), L2 asked-for speed per frame (step / this
frame's dtSim), frame times.
"""
import argparse
import glob
import json
import os
import subprocess
import sys

import numpy as np

W_ANALYSE = 1280         # frames are analysed at this width (RGB)
SPEED = 26.8224
LAT = {'A': 0, 'B': 8, 'mB': 12, 'C': 16, 'mC': 20}   # m, for reference (motionlab.lua LANE_W)
LABEL = {'A': 'soft body (physics)', 'B': 'lane B', 'mB': 'B marker', 'C': 'lane C', 'mC': 'C marker'}


def read_jsonl(path):
    out = []
    if os.path.isfile(path):
        with open(path, encoding='utf-8') as f:
            for line in f:
                line = line.strip()
                if line:
                    try:
                        out.append(json.loads(line))
                    except ValueError:
                        pass
    return out


# ------------------------------------------------------------------ log metrics
def log_metrics(rows):
    """rows: lists in motionlab.lua COLS order, one case (passes concatenated)."""
    if not rows:
        return {}
    a = np.array([[float(x) if x is not None else np.nan for x in r] for r in rows])
    pas, frame = a[:, 0], a[:, 1]
    pre_dt = a[:, 5] / 1000.0
    out = {'frames': int(len(a)), 'dtRealMs': {'median': float(np.median(a[:, 3])), 'p99': float(np.percentile(a[:, 3], 99)),
                                               'over25': float(np.mean(a[:, 3] > 25))}}
    for key, (cs, cc, crb) in (('B', (9, 10, 11)), ('C', (12, 13, 14))):
        s, called = a[:, cs], a[:, cc]
        same = np.r_[False, (pas[1:] == pas[:-1]) & (frame[1:] == frame[:-1] + 1)]
        ds = np.r_[np.nan, np.diff(s)]
        ok = same & (pre_dt > 1e-4)
        v = ds[ok] / pre_dt[ok]
        out[key] = {'callCoverage': float(np.mean(called)) if len(called) else None,
                    'speedMedian': float(np.median(v)) if len(v) else None,
                    'speedWithin1pct': float(np.mean(np.abs(v - SPEED) <= 0.01 * SPEED)) if len(v) else None,
                    'readBackMaxM': float(np.nanmax(np.abs(a[:, crb]))) if len(a) else None}
    # the soft-body car's own speed per frame, from its ref node (s along the line) and this frame's dtSim
    sA = a[:, 7]
    same = np.r_[False, (pas[1:] == pas[:-1]) & (frame[1:] == frame[:-1] + 1)]
    ok = same & (pre_dt > 1e-4)
    vA = np.r_[np.nan, np.diff(sA)][ok] / pre_dt[ok]
    out['A'] = {'speedMedian': float(np.median(vA)) if len(vA) else None,
                'speedStd': float(np.std(vA)) if len(vA) else None}
    return out


# ------------------------------------------------------------------ video
def probe(path):
    r = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries',
                        'stream=width,height,r_frame_rate,nb_frames', '-of', 'json', path],
                       capture_output=True, text=True)
    st = json.loads(r.stdout)['streams'][0]
    num, den = st['r_frame_rate'].split('/')
    return int(st['width']), int(st['height']), float(num) / float(den)


def _stream(path, w2, h2, select=None):
    """Frames as uint8 (h2, w2, 3), one at a time (a 40 s capture does not fit in memory at once)."""
    vf = (f"select='not(mod(n\\,{select}))'," if select else '') + f'scale={w2}:{h2}'
    cmd = ['ffmpeg', '-v', 'error', '-i', path, '-vf', vf] + (['-vsync', '0'] if select else []) + \
        ['-f', 'rawvideo', '-pix_fmt', 'rgb24', '-']
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE)
    n = w2 * h2 * 3
    while True:
        b = p.stdout.read(n)
        if len(b) < n:
            break
        yield np.frombuffer(b, dtype=np.uint8).reshape(h2, w2, 3)
    p.wait()


def bands_of(mask_rows, min_h=3, gap=2):
    """Runs of active rows -> [(r0, r1)], small gaps closed."""
    act = np.where(mask_rows)[0]
    if len(act) == 0:
        return []
    out, r0, prev = [], act[0], act[0]
    for r in act[1:]:
        if r - prev > gap + 1:
            if prev - r0 + 1 >= min_h:
                out.append((int(r0), int(prev)))
            r0 = r
        prev = r
    if prev - r0 + 1 >= min_h:
        out.append((int(r0), int(prev)))
    return out


def lateral_order_ok(bands, expected):
    """The band centres must be spaced like the lanes' lateral offsets, in the order given (top of the screen first);
    returns 'ok', 'reversed' (lanes run the other way up the screen) or 'bad'."""
    c = np.array([(a + b) / 2 for a, b in bands])
    lat = np.array([LAT[k] for k in expected], dtype=float)
    if len(c) < 3:
        return 'ok'
    def fit(cc, ll):
        g, l = np.diff(cc), np.abs(np.diff(ll))
        r = g / l
        return np.all(r > 0) and r.max() / r.min() < 1.35
    if fit(c, lat):
        return 'ok'
    if fit(c, lat[::-1]):
        return 'reversed'
    return 'bad'


def diff_mask(f, bg):
    return np.abs(f.astype(np.int16) - bg).max(axis=2) > 30


def track(path, w, h, expected):
    """expected: object keys present, top of the screen first (highest lateral offset first).
    Returns ({key: x centroid per frame (nan when not fully in view)}, bands, note, h2)."""
    w2 = W_ANALYSE
    h2 = int(round(h * w2 / w / 2)) * 2
    sample = [f.astype(np.int16) for f in _stream(path, w2, h2, select=8)]
    if not sample:
        return {}, [], 'no frames', h2
    idx = np.linspace(0, len(sample) - 1, min(len(sample), 160)).astype(int)
    bg = np.median(np.stack([sample[i] for i in idx]), axis=0).astype(np.int16)
    del sample
    act_rows = np.zeros(h2, dtype=np.int64)
    for f in _stream(path, w2, h2):
        act_rows += diff_mask(f, bg).sum(axis=1)
    bands = bands_of(act_rows > max(30, 0.02 * act_rows.max()))
    if len(bands) != len(expected):
        return {}, bands, f'{len(bands)} bands found on screen for {len(expected)} objects ({bands}): tracking skipped', h2
    order = lateral_order_ok(bands, expected)
    note = None
    if order == 'reversed':
        expected = expected[::-1]
        note = 'lanes run up the screen the other way: band order reversed'
    elif order == 'bad':
        return {}, bands, f'band spacing does not match the lanes ({bands}): tracking skipped', h2
    xs = {k: [] for k in expected}
    cols = np.arange(w2, dtype=np.float64)
    for f in _stream(path, w2, h2):
        m = diff_mask(f, bg)
        for k, (r0, r1) in zip(expected, bands):
            colw = m[r0:r1 + 1].sum(axis=0).astype(np.float64)
            on = np.where(colw > 0)[0]
            if len(on) < 3 or on[0] < 4 or on[-1] > w2 - 5:
                xs[k].append(np.nan)          # not there, or cut by the frame's edge
            else:
                xs[k].append(float((colw * cols).sum() / colw.sum()))
    return {k: np.array(v) for k, v in xs.items()}, bands, note, h2


def video_metrics(xs, fps):
    out = {}
    if 'A' not in xs:
        return out
    dA = np.diff(xs['A'])
    movedA = np.abs(dA) >= 0.5
    for k, x in xs.items():
        d = np.diff(x)
        ok = movedA & np.isfinite(d)
        if ok.sum() < 10:
            out[k] = {'frames': int(ok.sum())}
            continue
        step = np.abs(d[ok])
        stepA = np.abs(dA[ok])
        fresh = float(np.mean(step >= 0.3 * stepA))
        # biggest step against the soft-body car's step IN THE SAME FRAME (contrarian 2026-12-11: a frame the recorder
        # dropped doubles every object's step, the car's too; an object moved every second frame reads 2.0)
        med = float(np.median(stepA))
        out[k] = {'frames': int(ok.sum()), 'fresh': fresh, 'evenness': float(np.std(step) / max(1e-9, np.mean(step))),
                  'maxStepRatio': float(np.percentile(step / np.maximum(stepA, 1e-9), 99.5)), 'stepPx': med,
                  'drawnFps': fresh * fps}
    for mesh, mark in (('B', 'mB'), ('C', 'mC')):
        if mesh in xs and mark in xs:
            g = xs[mesh] - xs[mark]
            g = g[np.isfinite(g)]
            if len(g) > 10 and mesh in out and out[mesh].get('stepPx'):
                out[mesh]['markerGapStdPx'] = float(np.std(g))
                out[mesh]['markerGapStdSteps'] = float(np.std(g) / out[mesh]['stepPx'])
    return out


def verdict(m, a):
    """Pass per plan thresholds, judged against the soft-body car in the same frames."""
    if not m or 'fresh' not in m:
        return 'no data'
    ok = m['fresh'] >= 0.98 and m['fresh'] >= a.get('fresh', 1) - 0.01 and m['maxStepRatio'] <= 1.5 and \
        m['evenness'] <= max(0.10, 1.5 * a.get('evenness', 0))
    return 'PASS' if ok else 'FAIL'


# ------------------------------------------------------------------ the clip
def first_pass_span(xA, fps):
    on = np.where(np.isfinite(xA))[0]
    if len(on) == 0:
        return None
    runs = np.split(on, np.where(np.diff(on) > 3)[0] + 1)
    r = max(runs[:2], key=len) if len(runs) > 1 else runs[0]
    return r[0] / fps, r[-1] / fps


def esc(s):
    return s.replace('\\', '\\\\').replace(':', '\\:').replace("'", "’")


def make_clip(src, out, span, lines, labels, h_src, h_an):
    t0, t1 = span
    mid = (t0 + t1) / 2
    s0, s1 = max(t0, mid - 1.0), min(t1, mid + 1.0)
    font = 'C\\:/Windows/Fonts/arial.ttf' if os.name == 'nt' else '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
    sc = 720 / h_src
    draw = []
    for i, ln in enumerate(lines):
        draw.append(f"drawtext=fontfile='{font}':text='{esc(ln)}':x=16:y={14 + 30 * i}:fontsize=24:fontcolor=white:expansion=none"
                    f":box=1:boxcolor=black@0.6:boxborderw=6")
    for txt, row in labels:
        y = int(row * h_src / h_an * sc) - 12
        draw.append(f"drawtext=fontfile='{font}':text='{esc(txt)}':x=w-tw-16:y={max(0, y)}:fontsize=20:fontcolor=yellow"
                    f":box=1:boxcolor=black@0.5:boxborderw=4")
    tag_rt = f"drawtext=fontfile='{font}':text='real speed':x=w-tw-16:y=h-40:fontsize=22:fontcolor=white:box=1:boxcolor=black@0.6"
    tag_sl = f"drawtext=fontfile='{font}':text='1/4 speed':x=w-tw-16:y=h-40:fontsize=22:fontcolor=white:box=1:boxcolor=black@0.6"
    base = 'scale=-2:720,' + ','.join(draw)
    fc = (f'[0:v]trim=start={t0:.3f}:end={t1:.3f},setpts=PTS-STARTPTS,{base},{tag_rt}[r];'
          f'[0:v]trim=start={s0:.3f}:end={s1:.3f},setpts=4*(PTS-STARTPTS),{base},{tag_sl}[s];'
          f'[r][s]concat=n=2:v=1[v]')
    cmd = ['ffmpeg', '-y', '-v', 'error', '-i', src, '-filter_complex', fc, '-map', '[v]', '-r', '60', '-c:v', 'libx264',
           '-preset', 'medium', '-crf', '24', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', out]
    r = subprocess.run(cmd, capture_output=True, text=True)
    return r.returncode == 0, r.stderr[-400:]


def lane_word(c):
    if not c:
        return 'empty'
    if c.get('kind') == 'none':
        return 'empty'
    if c.get('kind') == 'marker':
        return 'debug marker only'
    parts = ['dynamic ON' if c.get('dynamic') else 'dynamic off']
    if c.get('hook') == 'upd':
        parts.append('moved in onUpdate')
    if (c.get('every') or 1) > 1:
        parts.append(f"every {c['every']} frames")
    return ', '.join(parts)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('--no-clip', action='store_true')
    a = ap.parse_args(argv)
    events = read_jsonl(os.path.join(a.run, 'ml.jsonl'))
    rows = read_jsonl(os.path.join(a.run, 'ml_frames.jsonl'))
    cases = [e for e in events if e.get('k') == 'case']
    results = {'cases': []}
    md = ['# Motion lab results', '']
    for case in cases:
        name = case['name']
        lanes = case.get('lanes') or {}
        # this case's frames: the rows written after its 'case' record (cases run one per run in the suites)
        lm = log_metrics(rows)
        res = {'name': name, 'lanes': lanes, 'log': lm}
        caps = sorted(glob.glob(os.path.join(a.run, f'capture_{name}.mp4')))
        if caps:
            w, h, fps = probe(caps[0])
            expected = []
            for k in ('mC', 'C', 'mB', 'B'):
                lane = lanes.get(k[-1]) or {}
                kind = lane.get('kind', 'mesh')
                if k.startswith('m') and (lane.get('marker', True) or kind == 'marker') and kind != 'none':
                    expected.append(k)
                elif not k.startswith('m') and kind == 'mesh':
                    expected.append(k)
            expected.append('A')
            xs, bands, note, h2 = track(caps[0], w, h, expected)
            vm = video_metrics(xs, fps)
            # the run is valid only if the recording saw the soft-body car move in almost every frame (a recorder that
            # repeats frames hides a mesh that skips them)
            va = vm.get('A') or {}
            nA = np.isfinite(xs['A']).sum() if 'A' in xs else 0
            moving = float(np.mean(np.abs(np.diff(xs['A'])[np.isfinite(np.diff(xs['A']))]) >= 0.5)) if nA > 10 else 0.0
            res['recordingFresh'] = moving
            if moving < 0.95:
                note = (note + '; ' if note else '') + (f'RUN NOT TRUSTED: the soft-body car moved in only '
                                                         f'{moving * 100:.0f}% of recorded frames (recorder repeats frames)')
            for k in vm:
                vm[k]['verdict'] = verdict(vm[k], vm.get('A', {})) if k != 'A' else 'reference'
            res.update({'video': vm, 'bands': bands, 'fps': fps, 'note': note, 'capture': os.path.basename(caps[0])})
            if not a.no_clip and 'A' in xs:
                span = first_pass_span(xs['A'], fps)
                if span:
                    va = vm.get('A', {})
                    lines = [f"{name}: static camera, 60 mph, soft body vs model meshes"]
                    for k in ('B', 'C'):
                        m = vm.get(k) or {}
                        if 'fresh' in m:
                            lines.append(f"{k} ({lane_word(lanes.get(k))}): new position in {m['fresh'] * 100:.0f}% of "
                                         f"frames, biggest step {m['maxStepRatio']:.1f}x  {m['verdict']}")
                    if 'fresh' in va:
                        lines.append(f"soft body: {va['fresh'] * 100:.0f}% fresh, biggest step {va['maxStepRatio']:.1f}x")
                    labels = []
                    for k, (r0, r1) in zip(expected, bands):
                        if k in ('B', 'C'):
                            labels.append((f"{k}: {lane_word(lanes.get(k))}", (r0 + r1) / 2))
                        elif k == 'A':
                            labels.append(('soft body car', (r0 + r1) / 2))
                    out = os.path.join(a.run, f'clip_{name}.mp4')
                    res["clipLines"] = lines
                    ok, err = make_clip(caps[0], out, span, lines, labels, h, h2)
                    res['clip'] = os.path.basename(out) if ok else None
                    res['clipErr'] = None if ok else err
        results['cases'].append(res)
        md += [f'## {name}', '']
        for k in ('B', 'C'):
            md.append(f'- {k}: {lane_word(lanes.get(k))}')
        if res.get('note'):
            md.append(f"- note: {res['note']}")
        md += ['', '| object | fresh frames | evenness | biggest step | marker gap (steps) | verdict |',
               '| --- | --- | --- | --- | --- | --- |']
        for k in ('A', 'B', 'C', 'mB', 'mC'):
            m = (res.get('video') or {}).get(k)
            if m and 'fresh' in m:
                md.append(f"| {LABEL[k]} | {m['fresh'] * 100:.1f}% | {m['evenness']:.3f} | {m['maxStepRatio']:.2f} | "
                          f"{m.get('markerGapStdSteps', float('nan')):.2f} | {m.get('verdict', '')} |")
        md += ['', f"log: {json.dumps(lm)}", '']
    with open(os.path.join(a.run, 'motionlab.json'), 'w', encoding='utf-8') as f:
        json.dump(results, f, indent=1)
    with open(os.path.join(a.run, 'motionlab.md'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(md))
    print('\n'.join(md))
    return 0


if __name__ == '__main__':
    sys.exit(main())
