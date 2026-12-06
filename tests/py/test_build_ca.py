"""Canada builder: Quebec MTMD sections -> per-direction count points, ramp filter, yearly report reader, classes,
the region key that must not fall back to California's profiles; the modelled provinces (no counts): which province
a chain belongs to, Quebec's profiles as the national fallback, and a whole build without the flow model."""
import argparse
import json
import os
import shutil
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_ca  # noqa: E402
import build_gb  # noqa: E402
from test_build_countries import DLON, LAT0, LAT1, LON, chains_fixture  # noqa: E402
from usdata import conflate, mtmd  # noqa: E402


def feature(sec, coords, djma=None, cam=None, perm='N', year1=2025):
    p = dict(num_sectn_trafc=sec, des_debut_sous_route='A-20, Est', des_fin_sous_route='R-132', index_sectn=perm)
    for k in range(1, 11):
        p[f'djma_annee_{k}'] = p[f'cam_annee_{k}'] = float(year1 + 1 - k)
        p[f'val_djma_annee_{k}'] = p[f'val_cam_annee_{k}'] = ''
    for k, v in (djma or {}).items():
        p[f'val_djma_annee_{k}'] = str(float(v))
    for k, v in (cam or {}).items():
        p[f'val_cam_annee_{k}'] = str(float(v))
    return dict(properties=p, geometry=dict(type='LineString', coordinates=[[lon, lat] for lat, lon in coords]))


class MtmdTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def test_points_per_direction_and_piece(self):
        # 20 km section down the middle of the fixture's two carriageways, AADT only for 2024, trucks for 2023
        mid = LON - DLON / 2
        f = feature('0002049000', [(LAT0, mid), (LAT1, mid)], djma={2: 60000}, cam={3: 12.5})
        pts = mtmd.points([f, feature('0002049100', [(LAT0, mid), (LAT1, mid)])], 2026)   # 2nd: no AADT
        self.assertEqual(len(pts), 2 * 6)                     # 20.0 km -> 6 pieces of <= 4 km, both directions
        p = pts[0]
        self.assertEqual((p['road'], p['year'], p['aadf'], p['truck_pct'], p['both']), ('20', 2024, 30000, 12.5, False))
        self.assertAlmostEqual(p['link_km'], 3.34, delta=0.05)
        self.assertEqual({round(q['bearing']) for q in pts}, {0, 180})
        self.assertNotIn(',', p['src'])
        # each direction lands on its own carriageway only
        chains = chains_fixture(ref='20')
        placed = build_gb.place_points(chains, pts, by_ref=True, snap_m=build_ca.SNAP_M)
        for ci, lst in placed.items():
            want = 'F' if chains[ci]['direction'] == 'northbound' else 'R'
            self.assertEqual({q['dir'] for _, q in lst}, {want})
            self.assertEqual(len(lst), 6)

    def test_old_aadt_is_left_out(self):
        f = feature('0002049000', [(LAT0, LON), (LAT1, LON)], djma={6: 50000})      # 2020
        self.assertEqual(mtmd.points([f], 2026), [])

    def test_ramp_sized_sections_dropped(self):
        def sec(n, lat, aadt):
            return feature(f'00020{n:05d}', [(lat, LON), (lat + 0.01, LON)], djma={1: aadt})
        pts = mtmd.points([sec(1, 52.00, 60000), sec(2, 52.02, 62000), sec(3, 52.04, 58000), sec(4, 52.03, 4000)], 2026)
        self.assertEqual(sorted({p['section'] for p in pts}), ['0002000001', '0002000002', '0002000003'])

    def test_read_hourly_and_profiles(self):
        import openpyxl
        wb = openpyxl.Workbook()
        ws = wb.active
        ws.title = 'horaire'
        ws.append(['SECTN', 'ANNEE', 'VOIE', 'HRE', 'DIMANCHE', 'SAMEDI', 'OUVRABLE'])
        for h in range(24):
            ws.append(['0002049000', '2025', '11', f'{h}-{h + 1}', 100, 200, 300 if 7 <= h < 9 else 100])
        os.makedirs(os.path.join(self.tmp, 'reports'))
        wb.save(os.path.join(self.tmp, 'reports', '0002049000_2025.xlsx'))
        vol = mtmd.read_hourly(os.path.join(self.tmp, 'reports', '0002049000_2025.xlsx'))
        self.assertEqual((vol['weekday'][7], vol['weekday'][6], vol['sunday'][0]), (300, 100, 100))
        prof = mtmd.station_profiles({'0002049000'}, self.tmp, 2026)['0002049000']
        mean = (5 * 2800 + 4800 + 2400) / 7
        self.assertAlmostEqual(prof['profile']['weekday'][7], round(300 / mean, 5))
        self.assertEqual(prof['year'], 2025)
        groups = mtmd.group_profiles({'0002049000'}, {'0002049000': prof}, lambda s: 1, 'CAN-QC')
        self.assertEqual(sorted(groups), ['CAN-QC|1|R', 'CAN-QC|1|U'])

    def test_classes(self):
        self.assertEqual([build_ca.qc_class(r) for r in ('20', '440', '132', '338', 'x')], [1, 1, 2, 2, 2])
        self.assertEqual(build_ca.qc_chain_class(dict(ref='175', name='Autoroute 175')), 1)
        self.assertEqual(build_ca.qc_chain_class(dict(ref='132', name='Boulevard Champlain')), 2)

    def test_region_key_is_not_california(self):
        region = build_ca.PROVINCES['QC']['region']
        self.assertEqual(conflate.national_of(region), 'CAN')
        self.assertNotIn(region, conflate.STATES)


def square(lon0, lat0, lon1, lat1):
    return [[lon0, lat0], [lon1, lat0], [lon1, lat1], [lon0, lat1], [lon0, lat0]]


class ModelledTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        # Ontario holds the southbound carriageway (west), the US the northbound one
        mid = LON - DLON / 2
        with open(os.path.join(self.tmp, 'ne_admin1_can_us.json'), 'w') as f:
            json.dump({'CA-ON': [square(LON - DLON - 0.05, LAT0 - 1, mid, LAT1 + 1)],
                       'US': [square(mid, LAT0 - 1, LON + 0.05, LAT1 + 1)]}, f)

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def test_owner_by_polygon(self):
        chains = chains_fixture(ref='401')
        own = build_ca.owners(chains, build_ca.admin1_shapes(self.tmp))
        self.assertEqual({c['direction']: o for c, o in zip(chains, own)}, {'southbound': 'CA-ON', 'northbound': 'US'})

    def test_national_profiles_from_quebec(self):
        prof = {dt: [1.0] * 24 for dt in ('weekday', 'saturday', 'sunday')}
        groups = {f'CAN-QC|{c}|{u}': dict(profile=prof, label=f'q{c}') for c in (1, 2) for u in 'UR'}
        nat = build_ca.national_profiles(groups)
        self.assertEqual(sorted(nat), ['CAN|1|R', 'CAN|1|U', 'CAN|2|R', 'CAN|2|U', 'CAN|3|R', 'CAN|3|U'])
        self.assertTrue(nat['CAN|3|U']['label'].startswith('q2'))
        self.assertEqual(build_ca.national_profiles({}), {})

    def test_modelled_build_without_flow_model(self):
        chains = chains_fixture(ref='401')
        for c in chains:
            c['fclass'] = 1
        out = os.path.join(self.tmp, 'out')
        os.makedirs(out)
        prof = {dt: [1.0] * 24 for dt in ('weekday', 'saturday', 'sunday')}
        with open(os.path.join(out, 'profiles.json'), 'w') as f:
            json.dump({'v': 1, 'groups': {f'CAN-QC|{c}|{u}': dict(profile=prof, label='q') for c in (1, 2)
                                          for u in 'UR'}}, f)
        a = argparse.Namespace(osm_pbf='x', simplify=1.0, out=out, cache=self.tmp, cache_shared=self.tmp,
                               no_flow_model=True, year=2026)
        real = build_ca.osm_chains
        build_ca.osm_chains = lambda pbf, simplify: chains
        try:
            index = build_ca.build_modelled(a, 'ON', build_ca.PROVINCES['ON'])
        finally:
            build_ca.osm_chains = real
        st = index['states']['CAN-ON']
        self.assertEqual((st['chains'], st['country'], st['estimated']), (1, 'CA', True))   # the US one left out
        with open(os.path.join(out, 'CAN-ON', 'index.json')) as f:
            cid = json.load(f)['chains'][0]['id']
        with open(os.path.join(out, 'CAN-ON', cid + '.json')) as f:
            ch = json.load(f)
        info = ch['data']['infos'][0]
        self.assertEqual(info['res'], 'default')
        self.assertEqual(info['prof'], 'CAN|1|U')                   # Quebec's profile, not the US default
        with open(os.path.join(out, 'profiles.json')) as f:
            self.assertIn('CAN|3|R', json.load(f)['groups'])
        self.assertIn('ESTIMATED', ' '.join(ch['attribution']))

    def test_every_province_has_a_key(self):
        for code in ('ON', 'AB', 'BC', 'MB', 'SK', 'NB', 'NS', 'PE', 'NL', 'YT', 'NT'):
            region = build_ca.PROVINCES[code]['region']
            self.assertEqual(region, 'CAN-' + code)
            self.assertEqual(conflate.national_of(region), 'CAN')


if __name__ == '__main__':
    unittest.main()
