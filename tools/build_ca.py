#!/usr/bin/env python3
"""Builds Canadian highway data in the same format as the US data (tools/build_us.py). One province so far:

  CAN-QC  Quebec: autoroutes and dual-carriageway routes from OpenStreetMap, with the MTMD "Débit de circulation"
          AADT and truck share on every traffic section (newest year, CC BY 4.0), and hourly profiles from the
          ministry's permanent counting stations (their yearly reports).

    python tools/build_ca.py --province QC --osm-pbf quebec-latest.osm.pbf     # ~5 min, reports cached

OSM extract: https://download.openstreetmap.fr/extracts/north-america/canada/quebec-latest.osm.pbf
Output: region "CAN-QC" next to the US data (mod/hwTraffic/us/ by default). Not "CA-QC": the builder takes the
country before the dash for profile fallbacks, and "CA" is California.

Other provinces, checked 2026-12-05: Alberta's open counts (open.alberta.ca, OGL-Alberta) have no coordinates, only
highway / control section / km, and its map service with geometry is marked internal use only. Ontario's open AADT
ends in 2016. British Columbia's Traffic Data Program has no open bulk download.
"""
import argparse
import datetime
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_gb import build_region, chain_refs, load_chains, place_points  # noqa: E402
from build_us import load_json, write_json  # noqa: E402
from usdata import mtmd  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAP_M = 80
PROVINCES = {
    'QC': dict(region='CAN-QC', name='Quebec', attribution=[
        'Road geometry, lanes, speed limits, ramps: (c) OpenStreetMap contributors, ODbL 1.0',
        'AADT, truck share and hourly profiles: Ministère des Transports et de la Mobilité durable du Québec, '
        '"Débit de circulation" (Données Québec), CC BY 4.0']),
}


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


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--province', default='QC', choices=sorted(PROVINCES))
    ap.add_argument('--osm-pbf', required=True, help='the province\'s .osm.pbf (pip install osmium)')
    ap.add_argument('--no-profiles', action='store_true', help='skip the permanent stations\' yearly reports')
    ap.add_argument('--simplify', type=float, default=1.0)
    ap.add_argument('--out', default=os.path.join(ROOT, 'mod', 'hwTraffic', 'us'))
    ap.add_argument('--cache', default=None, help='default dist/ca_<province>_cache')
    ap.add_argument('--year', type=int, default=datetime.date.today().year)
    a = ap.parse_args(argv)
    a.cache = a.cache or os.path.join(ROOT, 'dist', f'ca_{a.province.lower()}_cache')
    return build_qc(a, PROVINCES[a.province])


if __name__ == '__main__':
    main()
