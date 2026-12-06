#!/usr/bin/env python3
"""Rebuilds the data of the coverage map website (docs/map/): where the mod has traffic data.

    python tools/build_coverage_map.py --us mod/hwTraffic/us --version 0.12.0
    python tools/build_coverage_map.py --us <unzipped release>/hwTraffic/us --ne <dir> --version 0.12.0

--us is a folder with index.json and one folder per region (the data shipped in the release zip).
--ne is a folder with Natural Earth GeoJSON (ne_50m_admin_0_countries, ne_50m_admin_1_states_provinces_lakes,
ne_50m_lakes, ne_10m_roads); without it the base map (docs/map/basemap.json) and the estimated-live layer
(docs/map/live.json) are left as they are.
Writes docs/map/roads.json: each road split where its data grade or kind changes, simplified (Douglas-Peucker, --tol m).
Kinds: 0 counted on this road (detector, AADT), 1 count borrowed from a nearby road (transfer), 2 estimated with no
count (flow model, defaults). live.json: Natural Earth expressways away from every shipped road, where the mod
estimates traffic while you drive (worldflow.lua), simplified the same way.
"""
import argparse
import bisect
import glob
import json
import math
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'docs', 'map')
GRADES = 'ABCDE'
KIND = {'detector': 0, 'aadt': 0, 'transfer': 1}   # anything else (model, default): 2, estimated


def simplify(pts, tol):
    """Douglas-Peucker on [lat, lon] points, tolerance in metres."""
    if len(pts) < 3:
        return pts
    kx = 111320 * math.cos(math.radians(pts[0][0]))
    xy = [(p[1] * kx, p[0] * 110540) for p in pts]
    keep = [False] * len(xy)
    keep[0] = keep[-1] = True
    stack = [(0, len(xy) - 1)]
    while stack:
        a, b = stack.pop()
        (ax, ay), (bx, by) = xy[a], xy[b]
        dx, dy = bx - ax, by - ay
        length = math.hypot(dx, dy) or 1e-9
        best, bi = -1.0, -1
        for i in range(a + 1, b):
            d = abs((xy[i][0] - ax) * dy - (xy[i][1] - ay) * dx) / length
            if d > best:
                best, bi = d, i
        if best > tol:
            keep[bi] = True
            stack += [(a, bi), (bi, b)]
    return [p for p, k in zip(pts, keep) if k]


def grade_pieces(chain):
    """Splits a chain's points into ((grade, kind), points) runs."""
    pts, s = chain['points'], chain['s']
    runs, infos = chain['data']['runs'], chain['data']['infos']
    starts = [r[0] for r in runs]
    pieces, cur, piece = [], None, []
    for k, p in enumerate(pts):
        g = ('E', 2)
        if runs:
            j = max(0, min(bisect.bisect_right(starts, s[k]) - 1, len(runs) - 1))
            info = infos[runs[j][2]]
            g = (info.get('grade', 'E'), KIND.get(info.get('res'), 2))
        if cur is None:
            cur = g
        piece.append(p)
        if g != cur:
            pieces.append((cur, piece))
            piece, cur = [p], g
    if len(piece) > 1:
        pieces.append((cur, piece))
    return pieces


def build_roads(us_dir, tol, version):
    regions = json.load(open(os.path.join(us_dir, 'index.json'), encoding='utf-8'))['states']
    chains, segs = [], []
    kind_km = {}   # region -> [counted, borrowed, estimated] km
    for reg in sorted(regions):
        for f in sorted(glob.glob(os.path.join(us_dir, reg, '*.json'))):
            c = json.load(open(f, encoding='utf-8'))
            if 'points' not in c:
                continue
            runs, infos = c['data']['runs'], c['data']['infos']
            prof = (infos[runs[0][2]].get('profSrc') if runs else '') or ''
            ci = len(chains)
            kk = kind_km.setdefault(reg, [0.0, 0.0, 0.0])
            for s0, s1, k in runs:
                kk[KIND.get(infos[k].get('res'), 2)] += (s1 - s0) / 1000
            chains.append([reg, c.get('ref') or '', c.get('name') or '', c.get('direction') or '',
                           round(c['length_m'] / 1000, 1), c.get('gradeKm', {}), prof])
            for (g, kind), piece in grade_pieces(c):
                flat = []
                for lat, lon in simplify(piece, tol):
                    flat += [round(lat, 4), round(lon, 4)]
                segs.append([ci, GRADES.index(g) if g in GRADES else 4, flat, kind])
    out = {'version': version,
           'regions': {k: {'km': v['km'], 'chains': v['chains'], 'gradeKm': v.get('gradeKm', {}), 'bbox': v['bbox'],
                           'kindKm': [round(x) for x in kind_km.get(k, [0, 0, 0])]}
                       for k, v in regions.items()},
           'chains': chains, 'segs': segs}
    path = os.path.join(OUT, 'roads.json')
    with open(path, 'w', encoding='utf-8') as fh:
        json.dump(out, fh, separators=(',', ':'), ensure_ascii=False)
    print(f'roads.json: {len(chains)} roads, {len(segs)} pieces, {os.path.getsize(path) / 1e6:.1f} MB')
    return chains_cells(us_dir)


CELL = 0.1   # degrees: a Natural Earth expressway point within one cell of a shipped road counts as covered


def chains_cells(us_dir):
    """Grid cells (CELL degrees) that hold a shipped road point, grown by one cell each way."""
    cells = set()
    for f in glob.glob(os.path.join(us_dir, '*', '*.json')):
        c = json.load(open(f, encoding='utf-8'))
        for lat, lon in c.get('points') or []:
            r, q = int(math.floor(lat / CELL)), int(math.floor(lon / CELL))
            for dr in (-1, 0, 1):
                for dq in (-1, 0, 1):
                    cells.add((r + dr, q + dq))
    return cells


def densify(line, step_km=3.0):
    """[lon, lat] line with extra points so no gap is longer than step_km."""
    out = [line[0]]
    for a, b in zip(line, line[1:]):
        dkm = math.hypot((b[0] - a[0]) * 111.32 * math.cos(math.radians(a[1])), (b[1] - a[1]) * 110.54)
        n = max(1, int(dkm / step_km))
        for i in range(1, n + 1):
            out.append([a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n])
    return out


def uncovered_runs(line, cells):
    """Pieces of a [lon, lat] line whose points are all outside the covered cells, as [lat, lon] lists."""
    runs, cur = [], []
    for lon, lat in densify(line):
        if (int(math.floor(lat / CELL)), int(math.floor(lon / CELL))) in cells:
            if len(cur) > 1:
                runs.append(cur)
            cur = []
        else:
            cur.append([lat, lon])
    if len(cur) > 1:
        runs.append(cur)
    return runs


def build_live(ne_dir, cells, tol):
    feats = json.load(open(os.path.join(ne_dir, 'ne_10m_roads.geojson'), encoding='utf-8'))['features']
    lines, km = [], 0.0
    for f in feats:
        if f['properties'].get('expressway') != 1 or not f.get('geometry'):
            continue
        g = f['geometry']
        parts = [g['coordinates']] if g['type'] == 'LineString' else g['coordinates']
        for part in parts:
            for run in uncovered_runs(part, cells):
                pts = simplify(run, tol)
                for a, b in zip(pts, pts[1:]):
                    km += math.hypot((b[1] - a[1]) * 111.32 * math.cos(math.radians(a[0])), (b[0] - a[0]) * 110.54)
                flat = []
                for lat, lon in pts:
                    flat += [round(lat, 3), round(lon, 3)]
                lines.append(flat)
    path = os.path.join(OUT, 'live.json')
    with open(path, 'w', encoding='utf-8') as fh:
        json.dump({'km': round(km), 'lines': lines}, fh, separators=(',', ':'))
    print(f'live.json: {len(lines)} lines, {km:,.0f} km of road, {os.path.getsize(path) / 1e6:.1f} MB')


def _round(coords, nd):
    if isinstance(coords[0], (int, float)):
        return [round(coords[0], nd), round(coords[1], nd)]
    out = [_round(x, nd) for x in coords]
    if out and isinstance(out[0][0], (int, float)):
        dedup = [out[0]]
        for p in out[1:]:
            if p != dedup[-1]:
                dedup.append(p)
        out = dedup
    return out


def build_base(ne_dir):
    def load(name):
        return json.load(open(os.path.join(ne_dir, name + '.geojson'), encoding='utf-8'))['features']

    def fc(features):
        return {'type': 'FeatureCollection', 'features': [
            {'type': 'Feature', 'properties': {},
             'geometry': {'type': f['geometry']['type'], 'coordinates': _round(f['geometry']['coordinates'], 2)}}
            for f in features]}
    base = {'land': fc(load('ne_50m_admin_0_countries')),
            'adm1': fc([f for f in load('ne_50m_admin_1_states_provinces_lakes')
                        if f['properties']['adm0_a3'] in ('USA', 'CAN', 'AUS')]),
            'lakes': fc([f for f in load('ne_50m_lakes') if (f['properties'].get('scalerank') or 9) <= 4])}
    path = os.path.join(OUT, 'basemap.json')
    with open(path, 'w', encoding='utf-8') as fh:
        json.dump(base, fh, separators=(',', ':'))
    print(f'basemap.json: {os.path.getsize(path) / 1e6:.1f} MB')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--us', required=True, help='folder with index.json + one folder per region')
    ap.add_argument('--version', required=True, help='mod version the data ships in, shown on the page')
    ap.add_argument('--ne', help='folder with the Natural Earth 50m GeoJSON files (rebuilds the base map)')
    ap.add_argument('--tol', type=float, default=80.0, help='line simplification tolerance, metres')
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    cells = build_roads(a.us, a.tol, a.version)
    if a.ne:
        build_base(a.ne)
        build_live(a.ne, cells, a.tol * 4)


if __name__ == '__main__':
    main()
