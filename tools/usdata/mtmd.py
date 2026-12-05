"""Quebec Ministère des Transports et de la Mobilité durable (MTMD) "Débit de circulation" (Quebec, Canada): estimated
AADT (DJMA), summer and winter averages and the truck share (% camions) on every traffic section of the roads the
ministry runs, for the last ten years, with the section's line geometry. Both directions together.

Source: Données Québec dataset "Débit de circulation" (https://www.donneesquebec.ca/recherche/dataset/debit-de-circulation),
licence Creative Commons Attribution 4.0. WFS, no key:
  https://ws.mapserver.transports.gouv.qc.ca/swtq?service=wfs&version=2.0.0&request=getfeature
      &typename=ms:circulation_routier&srsname=EPSG:4326&outputformat=geojson
Fields used: num_sectn_trafc (10 digits, the first 5 are the route number: 00020 = A-20), val_djma_annee_1..10 with
djma_annee_k (the year), val_cam_annee_k (% trucks), index_sectn ('O' = a permanent counting station on this section)
and url_index_section (links to its yearly report <section>_<year>.xlsx).

The permanent stations' yearly reports have a sheet "horaire": the average hourly volume (VOIE 11 = both directions)
for Sunday, Saturday and working days, which gives an hourly profile per station (the same shape for both directions).
"""
import json
import math
import os
import re

from .common import NetError, bearing, dist_m, http_get

WFS = ('https://ws.mapserver.transports.gouv.qc.ca/swtq?service=wfs&version=2.0.0&request=getfeature'
       '&typename=ms:circulation_routier&outfile=DebitCirculation&srsname=EPSG:4326&outputformat=geojson')
REPORT = 'https://ws.mapserver.transports.gouv.qc.ca/donnees/geomatique/CIR/DebitCirculation/{sec}_{year}.xlsx'
PIECE_M = 4000          # long sections get a count point every ~4 km, so one bad snap leaves no hole
DAYCOL = {'weekday': 'OUVRABLE', 'saturday': 'SAMEDI', 'sunday': 'DIMANCHE'}


def download(cache_dir):
    path = os.path.join(cache_dir, 'mtmd_sections.geojson')
    if not os.path.exists(path):
        os.makedirs(cache_dir, exist_ok=True)
        body = http_get(WFS, timeout=900)
        with open(path + '.part', 'wb') as f:
            f.write(body)
        os.replace(path + '.part', path)
    with open(path, encoding='utf-8') as f:
        return json.load(f)['features']


def _num(v):
    try:
        x = float(v)
    except (TypeError, ValueError):
        return None
    return x if x > 0 else None


def latest(props, kind, max_age, now_year, k_max=10):
    """Newest non-empty value of val_<kind>_annee_k -> (value, year), at most max_age years before now_year."""
    for k in range(1, k_max + 1):
        v, y = _num(props.get(f'val_{kind}_annee_{k}')), props.get(f'{kind}_annee_{k}')
        if v is None or y is None:
            continue
        y = int(y)
        if now_year - y > max_age:
            return None, None
        return v, y
    return None, None


def route_of(sec):
    """'0002049000' -> '20' (the route number of a traffic section)."""
    return str(int(sec[:5])) if sec[:5].isdigit() else ''


def parts_of(geom):
    if not geom:
        return []
    if geom['type'] == 'LineString':
        lines = [geom['coordinates']]
    elif geom['type'] == 'MultiLineString':
        lines = geom['coordinates']
    else:
        return []
    return [[(c[1], c[0]) for c in ln] for ln in lines if len(ln) >= 2]


def _along(pts, s):
    """Point and heading at distance s along a polyline of (lat, lon)."""
    acc = 0.0
    for a, b in zip(pts, pts[1:]):
        d = dist_m(a, b)
        if acc + d >= s and d > 0:
            t = (s - acc) / d
            return (a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])), bearing(a, b)
        acc += d
    return pts[-1], bearing(pts[-2], pts[-1])


def sample_points(parts, piece_m=PIECE_M):
    """(lat, lon, heading, piece length km) every ~piece_m along each part of a section."""
    out = []
    for pts in parts:
        L = sum(dist_m(a, b) for a, b in zip(pts, pts[1:]))
        if L < 50:
            continue
        n = max(1, int(math.ceil(L / piece_m)))
        for k in range(n):
            (lat, lon), h = _along(pts, (k + 0.5) * L / n)
            out.append((lat, lon, h, L / n / 1000))
    return out


def ramp_like(rows, ratio=0.35, km=10.0):
    """Indexes of sections whose AADT is under `ratio` x the median of the other sections of the same route within
    `km` (ramps and collector lanes filed under the main route's number, which would otherwise snap onto it)."""
    by_route = {}
    for i, r in enumerate(rows):
        by_route.setdefault(r['road'], []).append(i)
    drop = set()
    for idx in by_route.values():
        for i in idx:
            near = sorted(rows[j]['aadt'] for j in idx if j != i and dist_m(rows[i]['mid'], rows[j]['mid']) < km * 1000)
            if len(near) >= 2 and rows[i]['aadt'] < ratio * near[len(near) // 2]:
                drop.add(i)
    return drop


def points(feats, now_year, max_age=4):
    """Sections -> count points for build_gb.place_points: one per direction (heading and its reverse, half the
    two-way AADT each) at every ~4 km of the section, so each lands only on the carriageway going its way."""
    rows = []
    for ft in feats:
        p = ft.get('properties') or {}
        sec = str(p.get('num_sectn_trafc') or '')
        aadt, yr = latest(p, 'djma', max_age, now_year)
        if not aadt or not sec:
            continue
        cam, _ = latest(p, 'cam', max_age + 2, now_year)
        road = route_of(sec)
        name = f"{p.get('des_debut_sous_route') or ''} - {p.get('des_fin_sous_route') or ''}".replace(',', ' ')
        pts = sample_points(parts_of(ft.get('geometry')))
        if not pts:
            continue
        rows.append(dict(sec=sec, road=road, aadt=aadt, yr=yr, cam=cam, name=name, pts=pts, perm=p.get('index_sectn') == 'O',
                         mid=pts[len(pts) // 2][:2]))
    drop = ramp_like(rows)
    out = []
    for i, r in enumerate(rows):
        if i in drop:
            continue
        sec, road, aadt, yr, cam, name = r['sec'], r['road'], r['aadt'], r['yr'], r['cam'], r['name']
        for k, (lat, lon, h, km) in enumerate(r['pts']):
            for d, b in (('F', h), ('R', (h + 180) % 360)):
                out.append(dict(id=f'{sec}#{k}', section=sec, road=road, dir=d, bearing=b, lat=lat, lon=lon,
                                link_km=km, year=yr, counted=True, aadf=aadt / 2, aadt=aadt,
                                truck_pct=round(cam, 1) if cam is not None else None, semi_pct=None, both=False,
                                permanent=r['perm'],
                                src=f"MTMD section {sec} (route {road}: {name})"))
    print(f'  MTMD: {len(rows)} sections with an AADT since {now_year - max_age}, {len(drop)} dropped as ramp-sized, '
          f'-> {len(out)} count point directions')
    return out


def _hour(v):
    m = re.match(r'\s*(\d+)', str(v))
    return int(m.group(1)) if m else None


def read_hourly(path):
    """'horaire' sheet of a permanent station's yearly report -> {daytype: [24 volumes]} (both directions), or None."""
    import openpyxl
    wb = openpyxl.load_workbook(path, read_only=True)
    if 'horaire' not in wb.sheetnames:
        return None
    rows = wb['horaire'].iter_rows(values_only=True)
    head = [str(h or '').strip().upper() for h in next(rows, ())]
    try:
        ih, iv = head.index('HRE'), head.index('VOIE')
        icol = {dt: head.index(c) for dt, c in DAYCOL.items()}
    except ValueError:
        return None
    by_voie = {}
    for r in rows:
        if not r or r[ih] is None:
            continue
        h = _hour(r[ih])
        if h is None or not 0 <= h < 24:
            continue
        v = by_voie.setdefault(str(r[iv]).strip(), {dt: [None] * 24 for dt in DAYCOL})
        for dt, i in icol.items():
            v[dt][h] = _num(r[i])
    # VOIE 11 is both directions; else add up the per-direction rows (12, 13)
    if '11' in by_voie:
        vol = by_voie['11']
    else:
        dirs = [v for k, v in by_voie.items() if k != '11']
        if not dirs:
            return None
        vol = {dt: [sum(d[dt][h] or 0 for d in dirs) or None for h in range(24)] for dt in DAYCOL}
    if any(x is None for dt in DAYCOL for x in vol[dt]):
        return None
    return vol


def station_profiles(sections, cache_dir, now_year, max_age=3):
    """{section: dict(profile, year)} for the permanent stations in `sections` (newest yearly report within max_age
    years; the profile is normalised to the weekly mean day, so the section's AADT scales it)."""
    out = {}
    os.makedirs(os.path.join(cache_dir, 'reports'), exist_ok=True)
    for sec in sorted(sections):
        for yr in range(now_year - 1, now_year - 1 - max_age, -1):
            path = os.path.join(cache_dir, 'reports', f'{sec}_{yr}.xlsx')
            if not os.path.exists(path):
                if os.path.exists(path + '.none'):
                    continue
                try:
                    body = http_get(REPORT.format(sec=sec, year=yr), tries=2, timeout=120)
                except NetError:
                    open(path + '.none', 'w').close()
                    continue
                with open(path, 'wb') as f:
                    f.write(body)
            try:
                vol = read_hourly(path)
            except Exception as e:  # noqa: BLE001 - a broken report only loses that station's profile
                print(f'  MTMD report {sec}_{yr}: {type(e).__name__}: {e}')
                vol = None
            if vol:
                day = {dt: sum(vol[dt]) for dt in DAYCOL}
                mean = (5 * day['weekday'] + day['saturday'] + day['sunday']) / 7
                if mean > 0:
                    out[sec] = dict(profile={dt: [round(v / mean, 5) for v in vol[dt]] for dt in DAYCOL}, year=yr)
                break
    print(f'  MTMD: hourly profiles for {len(out)} of {len(sections)} permanent stations')
    return out


def detectors(pts, profiles):
    """Count points of sections with a permanent station's profile -> detector dicts (conflate)."""
    out = []
    for p in pts:
        sp = profiles.get(p['section'])
        if not sp:
            continue
        out.append(dict(lat=p['lat'], lon=p['lon'], bearing=p['bearing'], aadt_dir=round(p['aadf']),
                        profile=sp['profile'], src=f"MTMD station {p['section']} (route {p['road']})",
                        date=str(sp['year']), year=p['year'], truck_pct=p['truck_pct'], semi_pct=None, road=p['road']))
    return out


def group_profiles(placed_sections, profiles, cls_of_section, region):
    """Average station profile per class (1 autoroute, 2 other) as groups '<region>|<cls>|U' and '|R'."""
    acc = {}
    for sec in placed_sections:
        if sec in profiles:
            acc.setdefault(cls_of_section(sec), []).append(profiles[sec])
    out = {}
    for cls, ps in acc.items():
        prof = {dt: [round(sum(x['profile'][dt][i] for x in ps) / len(ps), 5) for i in range(24)] for dt in DAYCOL}
        yr = max(x['year'] for x in ps)
        for ur in ('U', 'R'):
            out[f'{region}|{cls}|{ur}'] = dict(
                profile=prof, stations=len(ps), years=sorted({x['year'] for x in ps}),
                label=f"MTMD {yr} Quebec {'autoroute' if cls == 1 else 'highway'} ({len(ps)} stations)")
    return out
