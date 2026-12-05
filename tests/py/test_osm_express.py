"""managed() must drop express / HOV lanes beside a road but keep roads named ...Expressway (2026-12-05: SH1 ended at
Bombay NZ because "Waikato Expressway" was dropped; the same cut every US "...Expressway")."""
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
from usdata import osm  # noqa: E402
import build_corridor as bc  # noqa: E402


def line(lat0, lat1, lon, n, nid0):
    return {nid0 + i: (lat0 + (lat1 - lat0) * i / n, lon) for i in range(n + 1)}


class ExpressNamesTest(unittest.TestCase):
    def test_names(self):
        for name, want in [('I-5 Express Lanes', True), ('I-405 Express Toll Lanes', True),
                           ('Kennedy Expressway Express Lanes', True), ('Waikato Expressway', False),
                           ('Dan Ryan Expressway', False), ('Long Island Expressway', False), ('Express Way', False),
                           ('Auckland Southern Motorway', False)]:
            self.assertEqual(osm.managed({'highway': 'motorway', 'name': name}), want, name)
            self.assertEqual(bool(bc.EXPRESS_LANES.search(name)), want, name)

    def test_motorway_runs_on_into_an_expressway(self):
        # Auckland Southern Motorway (5 km) runs on into Waikato Expressway (5 km) at a shared node, as at Bombay
        nodes = line(-37.10, -37.145, 174.98, 50, 1)
        nodes.update(line(-37.145, -37.19, 174.98, 50, 51))
        ways = [dict(id=1, nodes=list(range(1, 52)), tags=dict(highway='motorway', ref='SH 1', oneway='yes',
                                                                name='Auckland Southern Motorway')),
                dict(id=2, nodes=list(range(51, 102)), tags=dict(highway='motorway', ref='SH 1', oneway='yes',
                                                                  name='Waikato Expressway'))]
        chains = osm.build_chains(nodes, ways, trunk=True)
        self.assertEqual(len(chains), 1)
        self.assertAlmostEqual(chains[0]['length_m'], 10000, delta=100)


if __name__ == '__main__':
    unittest.main()
