#!/usr/bin/env python3
"""Builds Canadian highway data in the same format as the US data (tools/build_us.py).

  CAN-QC  Quebec: autoroutes and dual-carriageway routes from OpenStreetMap, with the MTMD "Débit de circulation"
          AADT and truck share on every traffic section (newest year, CC BY 4.0), and hourly profiles from the
          ministry's permanent counting stations (their yearly reports).
  CAN-ON, CAN-AB, CAN-BC, CAN-MB, CAN-SK, CAN-NB, CAN-NS, CAN-PE, CAN-NL, CAN-YT, CAN-NT
          every other province and territory: motorways and dual-carriageway trunk roads from OpenStreetMap with
          ESTIMATED volumes (no open counts with locations, below): the flow model (tools/usdata/flowmodel.py,
          trained on FHWA HPMS 2024; Meta HRSL population, Overture places) and Quebec's hourly profiles. Grade D/E
          in game. Before 0.12 these roads had no traffic at all (Aidan, 2026-12-06: "a lot of canadian highways dont
          get any traffic").

    python tools/build_ca.py --province QC --osm-pbf quebec-latest.osm.pbf     # ~5 min, reports cached
    python tools/build_ca.py --province ON --osm-pbf ontario-latest.osm.pbf    # flow model: needs numpy scipy
                                                                                # rasterio pyarrow and the network

OSM extracts: https://download.openstreetmap.fr/extracts/north-america/canada/<province>-latest.osm.pbf
The extracts overlap at the borders; a chain belongs to the province (or US state) most of its length lies in, by the
Natural Earth 1:10m admin-1 polygons (public domain), so no road is in two packs. Quebec keeps its own rule (chains
that took an MTMD count or carry a Quebec route number).
Output: region "CAN-<province>" next to the US data (mod/hwTraffic/us/ by default). Not "CA-QC": the builder takes
the country before the dash for profile fallbacks ("CAN"), and "CA" is California. A non-Quebec build copies the
Quebec profile groups (if CAN-QC is in the output's profiles.json) to the national groups "CAN|<class>|U/R".

Real counts for the other provinces, checked 2026-12-05/06: Alberta's open counts (open.alberta.ca, OGL-Alberta) have
no coordinates, only highway / control section / km, and its map service with geometry (traffic_layers_public) is
licensed for internal use only. Ontario's open AADT CSV ends in 2010 (2016 only from the MTO library); its LHRS base
points could locate them (files.ontario.ca, not reachable from the cloud build). British Columbia's Traffic Data
Program has no open bulk download.
"""
import argparse
import datetime
import json
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_gb import build_region, chain_refs, load_chains, place_points  # noqa: E402
from build_us import load_json, write_json  # noqa: E402
from usdata import flowmodel, mtmd, osm  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAP_M = 80
PROVINCES = {
    'QC': dict(region='CAN-QC', name='Quebec', attribution=[
        'Road geometry, lanes, speed limits, ramps: (c) OpenStreetMap contributors, ODbL 1.0',
        'AADT, truck share and hourly profiles: Ministère des Transports et de la Mobilité durable du Québec, '
        '"Débit de circulation" (Données Québec), CC BY 4.0']),
}
OSM_ATTR = 'Road geometry, lanes, speed limits, ramps: (c) OpenStreetMap contributors, ODbL 1.0'
MODEL_ATTR = ('Volumes ESTIMATED (no open traffic counts): hwTraffic flow model trained on FHWA HPMS 2024, from '
              'Meta HRSL population (CC BY 4.0) and Overture Maps places (CDLA Permissive 2.0); hourly profiles: '
              'MTMD Quebec (CC BY 4.0)')
MODELLED = {   # code: (name, Natural Earth iso_3166_2)
    'ON': 'Ontario', 'AB': 'Alberta', 'BC': 'British Columbia', 'MB': 'Manitoba', 'SK': 'Saskatchewan',
    'NB': 'New Brunswick', 'NS': 'Nova Scotia', 'PE': 'Prince Edward Island', 'NL': 'Newfoundland and Labrador',
    'YT': 'Yukon', 'NT': 'Northwest Territories',
}
for _code, _name in MODELLED.items():
    PROVINCES[_code] = dict(region='CAN-' + _code, name=_name, attribution=[OSM_ATTR, MODEL_ATTR], modelled=True)
NE_ADMIN1 = ('https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/'
             'ne_10m_admin_1_states_provinces.geojson')
OWNER_SAMPLES = 25        # points along a chain tested for which province (or US state) it lies in


def qc_class(route):
    """Quebec autoroutes are numbered 1-99 and 400-999 (A-20, A-440); routes 100-399 are routes nationales etc."""
    try:
        n = int(route)
    except (TypeError, ValueError):
        return 2
    return 1 if n < 100 or n >= 400 else 2


def qc_chain_class(chain):
    if (chain.get('name') or '').lower().startswith('autoroute'):
        return 1
    return qc_class(str(chain.get('ref') or '').split(';')[0].strip())


def build_qc(a, prov):
    region = prov['region']
    print(f'== {region} ({prov["name"]})')
    feats = mtmd.download(a.cache)
    pts = mtmd.points(feats, a.year)
    chains = load_chains(a.osm_pbf, True, a.simplify)
    placed = place_points(chains, pts, by_ref=True, snap_m=SNAP_M)
    # the extract reaches into Ontario and New Brunswick: keep chains that took a count or carry a Quebec route number
    routes = {p['road'] for p in pts}
    keep = [ci for ci, c in enumerate(chains) if ci in placed or any(r in routes for r in chain_refs(c))]
    print(f'  dropped {len(chains) - len(keep)} chains outside Quebec\'s data (other provinces, unnumbered)')
    placed = {keep.index(ci): v for ci, v in placed.items() if ci in keep}
    chains = [chains[ci] for ci in keep]
    on_chain = {p['section'] for lst in placed.values() for _, p in lst}
    perm = {p['section'] for p in pts if p['permanent'] and p['section'] in on_chain}
    profs = {} if a.no_profiles else mtmd.station_profiles(perm, a.cache, a.year)
    dets = mtmd.detectors([p for lst in placed.values() for _, p in lst], profs)
    profiles = load_json(os.path.join(a.out, 'profiles.json'), {'v': 1, 'groups': {}})
    profiles['groups'].update(mtmd.group_profiles(on_chain, profs, lambda s: qc_class(mtmd.route_of(s)), region))
    profiles['built'] = datetime.date.today().isoformat()
    write_json(os.path.join(a.out, 'profiles.json'), profiles)
    return build_region(a, region, dict(country='CA', name=prov['name']), chains, pts, dets, profiles['groups'],
                        prov['attribution'], by_ref=True, snap_m=SNAP_M, cls_of=qc_chain_class,
                        src_fmt=lambda p: f"{p['src']}, {p['year']}")


# ------------------------------------------------------------------ provinces without counts (modelled)
def admin1_shapes(cache_dir):
    """{'CA-ON': [ring, ...], ..., 'US': [...]}: Natural Earth admin-1 rings (lon, lat numpy arrays) for Canada's
    provinces and the US (one key), cached as a small JSON of just those."""
    import numpy as np
    path = os.path.join(cache_dir, 'ne_admin1_can_us.json')
    if not os.path.exists(path):
        os.makedirs(cache_dir, exist_ok=True)
        print('  Natural Earth admin-1 polygons (40 MB, once)...')
        with urllib.request.urlopen(NE_ADMIN1, timeout=300) as r:
            fc = json.load(r)
        out = {}
        for f in fc['features']:
            pr = f['properties']
            if pr.get('adm0_a3') not in ('CAN', 'USA'):
                continue
            key = pr['iso_3166_2'] if pr['adm0_a3'] == 'CAN' else 'US'
            g = f['geometry']
            polys = g['coordinates'] if g['type'] == 'MultiPolygon' else [g['coordinates']]
            out.setdefault(key, []).extend(ring for poly in polys for ring in poly)
        with open(path, 'w') as fo:
            json.dump(out, fo)
    with open(path) as f:
        raw = json.load(f)
    shapes = {}
    for k, rings in raw.items():
        shapes[k] = []
        for ring in rings:
            a = np.array(ring, dtype=float)
            shapes[k].append((a[:, 0], a[:, 1], a[:, 0].min(), a[:, 1].min(), a[:, 0].max(), a[:, 1].max()))
    return shapes


def inside(shape, lon, lat):
    """Even-odd point in polygon for numpy arrays of points against one region's rings."""
    import numpy as np
    hit = np.zeros(len(lon), dtype=bool)
    for xs, ys, x0, y0, x1, y1 in shape:
        m = (lon >= x0) & (lon <= x1) & (lat >= y0) & (lat <= y1)
        if not m.any():
            continue
        px, py = lon[m], lat[m]
        xj, yj = np.roll(xs, 1), np.roll(ys, 1)
        c = ((ys[None, :] > py[:, None]) != (yj[None, :] > py[:, None])) & \
            (px[:, None] < (xj - xs)[None, :] * (py[:, None] - ys[None, :]) / ((yj - ys)[None, :] + 1e-12) + xs[None, :])
        hit[m] ^= (c.sum(axis=1) % 2 == 1)
    return hit


def owners(chains, shapes):
    """The province (or 'US') most of each chain's sample points lie in; None if none (water, abroad)."""
    import numpy as np
    lon, lat, idx = [], [], []
    for ci, c in enumerate(chains):
        n = len(c['points'])
        for k in sorted({round(i * (n - 1) / (OWNER_SAMPLES - 1)) for i in range(OWNER_SAMPLES)}):
            lat.append(c['points'][k][0])
            lon.append(c['points'][k][1])
            idx.append(ci)
    if not chains:
        return []
    lon, lat, idx = np.array(lon, dtype=float), np.array(lat, dtype=float), np.array(idx, dtype=np.int64)
    counts = {}
    for key, shape in shapes.items():
        h = inside(shape, lon, lat)
        counts[key] = np.bincount(idx[h], minlength=len(chains))
    keys = list(counts)
    mat = np.stack([counts[k] for k in keys])
    best = mat.argmax(axis=0)
    return [keys[b] if mat[b, ci] > 0 else None for ci, b in enumerate(best)]


def osm_chains(pbf, simplify):
    """Motorway + dual-carriageway trunk chains, each with fclass 1 (mostly motorway ways) or 3 (trunk: at-grade
    junctions possible; the US packs' class for principal arterials, and the flow model's access_full = 0)."""
    nodes, ways = osm.load_pbf(pbf, True)
    print(f'  OSM: {len(nodes)} nodes, {len(ways)} ways')
    hw = {w['id']: w['tags'].get('highway') for w in ways}
    chains = osm.build_chains(nodes, ways, True, simplify)
    for c in chains:
        mw = sum(1 for w in c['osmWays'] if hw.get(w) == 'motorway')
        c['fclass'] = 1 if mw * 2 >= len(c['osmWays']) else 3
    print(f'  chains: {len(chains)}, {sum(c["length_m"] for c in chains) / 1000:.0f} km')
    return chains


def national_profiles(groups):
    """Quebec's station profiles as the national fallback 'CAN|<cls>|U/R' (class 3, trunk, takes class 2's)."""
    out = {}
    for cls, src in ((1, 1), (2, 2), (3, 2)):
        for ur in ('U', 'R'):
            g = groups.get(f'CAN-QC|{src}|{ur}')
            if g:
                out[f'CAN|{cls}|{ur}'] = dict(g, label=g['label'] + ' (used for all of Canada)')
    return out


def build_modelled(a, code, prov):
    region = prov['region']
    print(f'== {region} ({prov["name"]}): no open counts, flow model')
    chains = osm_chains(a.osm_pbf, a.simplify)
    own = owners(chains, admin1_shapes(a.cache_shared))
    keep = [c for c, o in zip(chains, own) if o == 'CA-' + code]
    print(f'  {len(keep)} of {len(chains)} chains in {prov["name"]} '
          f'({sum(c["length_m"] for c in keep) / 1000:.0f} km); the rest belong to a neighbour or the US')
    if not keep:
        raise SystemExit(f'no motorway or divided highway in {prov["name"]}')
    flow = None
    if not a.no_flow_model:
        try:
            # HRSL has no Canada: always Overture buildings (the grid reaches into the US, where HRSL would win)
            flow = flowmodel.FlowModel(keep, a.cache_shared, motorway=lambda c: c.get('fclass') == 1,
                                       population='buildings')
        except flowmodel.Unavailable as e:
            print(f'  flow model not used ({e}); every road gets the OSM default (lanes x a typical volume)')
    profiles = load_json(os.path.join(a.out, 'profiles.json'), {'v': 1, 'groups': {}})
    nat = national_profiles(profiles['groups'])
    if nat:
        profiles['groups'].update(nat)
        profiles['built'] = datetime.date.today().isoformat()
        write_json(os.path.join(a.out, 'profiles.json'), profiles)
    else:
        print('  no CAN-QC profiles in the output: the game\'s default profile is used (build QC first for Quebec\'s)')
    return build_region(a, region, dict(country='CA', name=prov['name'], estimated=True), keep, [], [],
                        profiles['groups'], prov['attribution'], by_ref=True, cls_of=lambda c: c['fclass'], flow=flow)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--province', default='QC', choices=sorted(PROVINCES))
    ap.add_argument('--osm-pbf', required=True, help='the province\'s .osm.pbf (pip install osmium)')
    ap.add_argument('--no-profiles', action='store_true', help='skip the permanent stations\' yearly reports')
    ap.add_argument('--simplify', type=float, default=1.0)
    ap.add_argument('--out', default=os.path.join(ROOT, 'mod', 'hwTraffic', 'us'))
    ap.add_argument('--cache', default=None, help='default dist/ca_<province>_cache')
    ap.add_argument('--year', type=int, default=datetime.date.today().year)
    ap.add_argument('--no-flow-model', action='store_true', help='modelled provinces: lanes x a typical volume instead '
                    'of the flow model')
    a = ap.parse_args(argv)
    a.cache = a.cache or os.path.join(ROOT, 'dist', f'ca_{a.province.lower()}_cache')
    a.cache_shared = os.path.join(os.path.dirname(a.cache), 'ca_shared_cache')   # polygons, population, places
    if PROVINCES[a.province].get('modelled'):
        return build_modelled(a, a.province, PROVINCES[a.province])
    return build_qc(a, PROVINCES[a.province])


if __name__ == '__main__':
    main()
