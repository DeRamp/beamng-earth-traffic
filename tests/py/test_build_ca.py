"""Canada (Quebec MTMD) builder: sections -> per-direction count points, ramp filter, yearly report reader, classes,
and the region key that must not fall back to California's profiles."""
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


if __name__ == '__main__':
    unittest.main()
