#!/usr/bin/env python3
"""Rebuilds the data of the coverage map website (docs/map/): where the mod has traffic data.

    python tools/build_coverage_map.py --us mod/hwTraffic/us --version 0.11.0
    python tools/build_coverage_map.py --us <unzipped release>/hwTraffic/us --ne <dir> --version 0.11.0

--us is a folder with index.json and one folder per region (the data shipped in the release zip).
--ne is a folder with Natural Earth 50m GeoJSON (ne_50m_admin_0_countries, ne_50m_admin_1_states_provinces_lakes,
ne_50m_lakes); without it the base map (docs/map/basemap.json) is left as it is.
Writes docs/map/roads.json: each road split where its data grade changes, simplified (Douglas-Peucker, --tol m).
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
    """Splits a chain's points into (grade, points) runs."""
    pts, s = chain['points'], chain['s']
    runs, infos = chain['data']['runs'], chain['data']['infos']
    starts = [r[0] for r in runs]
    pieces, cur, piece = [], None, []
    for k, p in enumerate(pts):
        g = 'E'
        if runs:
            j = max(0, min(bisect.bisect_right(starts, s[k]) - 1, len(runs) - 1))
            g = infos[runs[j][2]].get('grade', 'E')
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
    for reg in sorted(regions):
        for f in sorted(glob.glob(os.path.join(us_dir, reg, '*.json'))):
            c = json.load(open(f, encoding='utf-8'))
            if 'points' not in c:
                continue
            runs, infos = c['data']['runs'], c['data']['infos']
            prof = (infos[runs[0][2]].get('profSrc') if runs else '') or ''
            ci = len(chains)
            chains.append([reg, c.get('ref') or '', c.get('name') or '', c.get('direction') or '',
                           round(c['length_m'] / 1000, 1), c.get('gradeKm', {}), prof])
            for g, piece in grade_pieces(c):
                flat = []
                for lat, lon in simplify(piece, tol):
                    flat += [round(lat, 4), round(lon, 4)]
                segs.append([ci, GRADES.index(g) if g in GRADES else 4, flat])
    out = {'version': version,
           'regions': {k: {'km': v['km'], 'chains': v['chains'], 'gradeKm': v.get('gradeKm', {}), 'bbox': v['bbox']}
                       for k, v in regions.items()},
           'chains': chains, 'segs': segs}
    path = os.path.join(OUT, 'roads.json')
    with open(path, 'w', encoding='utf-8') as fh:
        json.dump(out, fh, separators=(',', ':'), ensure_ascii=False)
    print(f'roads.json: {len(chains)} roads, {len(segs)} pieces, {os.path.getsize(path) / 1e6:.1f} MB')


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
    build_roads(a.us, a.tol, a.version)
    if a.ne:
        build_base(a.ne)


if __name__ == '__main__':
    main()
