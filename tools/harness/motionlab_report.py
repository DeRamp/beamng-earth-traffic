#!/usr/bin/env python3
"""Motion lab results (tools/harness/motionlab.lua): what was asked for (the in-game log) and what was drawn (the
screen capture), per lane, plus a short clip for Aidan (one pass at real speed, then the middle 2 s at 1/4 speed, the
numbers written on it).

    python tools/harness/motionlab_report.py runs/<run>            # every capture_*.mp4 in the run folder
    python tools/harness/motionlab_report.py runs/<run> --no-clip  # metrics only

Needs numpy and ffmpeg (+ ffprobe) on PATH. Writes runs/<run>/motionlab.json, motionlab.md and clip_<case>.mp4.

Video metrics (plan doc: https://claude.ai/artifact/VoUPJGeaQcZXWDxsWCb7YR, "Metrics and pass/fail"):
  The camera never moves, so the background is the per-pixel median of the frames; each object is found in its own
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

W_ANALYSE = 960          # frames are analysed at this width (gray)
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


def frames_gray(path, w, h):
    """All frames as uint8 (n, h2, W_ANALYSE)."""
    h2 = int(round(h * W_ANALYSE / w / 2)) * 2
    p = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-vf', f'scale={W_ANALYSE}:{h2}', '-f', 'rawvideo',
                        '-pix_fmt', 'gray', '-'], capture_output=True)
    buf = np.frombuffer(p.stdout, dtype=np.uint8)
    n = len(buf) // (h2 * W_ANALYSE)
    return buf[:n * h2 * W_ANALYSE].reshape(n, h2, W_ANALYSE), h2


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


def track(fr, expected):
    """expected: object keys present, top of the screen first (highest lateral offset first).
    Returns ({key: x centroid per frame (nan when not fully in view)}, bands, note)."""
    n, h, w = fr.shape
    idx = np.linspace(0, n - 1, min(n, 240)).astype(int)
    bg = np.median(fr[idx], axis=0).astype(np.int16)
    act_rows = np.zeros(h, dtype=np.int64)
    masks = []
    for i in range(n):
        m = np.abs(fr[i].astype(np.int16) - bg) > 28
        masks.append(m)
        act_rows += m.sum(axis=1)
    # a row belongs to a lane when objects pass over it in a fair share of frames
    bands = bands_of(act_rows > max(30, 0.02 * act_rows.max()))
    note = None
    if len(bands) != len(expected):
        note = f'{len(bands)} bands found on screen for {len(expected)} objects ({bands}): tracking skipped'
        return {}, bands, note
    xs = {k: np.full(n, np.nan) for k in expected}
    cols = np.arange(w, dtype=np.float64)
    for i, m in enumerate(masks):
        for k, (r0, r1) in zip(expected, bands):
            sub = m[r0:r1 + 1]
            colw = sub.sum(axis=0).astype(np.float64)
            on = np.where(colw > 0)[0]
            if len(on) < 3 or on[0] < 4 or on[-1] > w - 5:
                continue          # not there, or cut by the frame's edge
            xs[k][i] = float((colw * cols).sum() / colw.sum())
    return xs, bands, note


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
        # steps against the soft-body car's median step in the same frames (an object that moves every second frame
        # has a median step of 0 and a biggest step of 2 car steps)
        med = float(np.median(stepA))
        out[k] = {'frames': int(ok.sum()), 'fresh': fresh, 'evenness': float(np.std(step) / max(1e-9, np.mean(step))),
                  'maxStepRatio': float(np.max(step) / max(1e-9, med)), 'stepPx': med,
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
            fr, h2 = frames_gray(caps[0], w, h)
            expected = []
            for k in ('mC', 'C', 'mB', 'B'):
                lane = lanes.get(k[-1]) or {}
                kind = lane.get('kind', 'mesh')
                if k.startswith('m') and (lane.get('marker', True) or kind == 'marker') and kind != 'none':
                    expected.append(k)
                elif not k.startswith('m') and kind == 'mesh':
                    expected.append(k)
            expected.append('A')
            xs, bands, note = track(fr, expected)
            vm = video_metrics(xs, fps)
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
