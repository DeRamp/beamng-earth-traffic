"""Coverage map website (docs/map/): grade splitting and line simplification in tools/build_coverage_map.py."""
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import build_coverage_map as bcm  # noqa: E402


class CoverageMapTest(unittest.TestCase):
    def test_simplify_keeps_ends_and_corners(self):
        line = [[0, i * 0.001] for i in range(11)] + [[0.01, 0.01]]
        out = bcm.simplify(line, 20)
        self.assertEqual(out[0], line[0])
        self.assertEqual(out[-1], line[-1])
        self.assertIn([0, 0.01], out)
        self.assertEqual(len(out), 3)

    def test_pieces_split_where_grade_changes_and_share_the_join(self):
        chain = {'points': [[0, i * 0.001] for i in range(6)], 's': [i * 100.0 for i in range(6)],
                 'data': {'runs': [[0, 250, 0], [250, 600, 1]],
                          'infos': [{'grade': 'A', 'res': 'detector'}, {'grade': 'C', 'res': 'transfer'}]}}
        pieces = bcm.grade_pieces(chain)
        self.assertEqual([g for g, _ in pieces], [('A', 0), ('C', 1)])
        self.assertEqual(pieces[0][1][-1], pieces[1][1][0])
        self.assertEqual(len(pieces[0][1]) + len(pieces[1][1]), 7)

    def test_estimated_kind_splits_even_at_the_same_grade(self):
        chain = {'points': [[0, i * 0.001] for i in range(4)], 's': [i * 100.0 for i in range(4)],
                 'data': {'runs': [[0, 150, 0], [150, 400, 1]],
                          'infos': [{'grade': 'D', 'res': 'aadt'}, {'grade': 'D', 'res': 'model'}]}}
        self.assertEqual([g for g, _ in bcm.grade_pieces(chain)], [('D', 0), ('D', 2)])

    def test_live_roads_skip_covered_cells(self):
        cells = {(0, 0)}
        line = [[0.05, 0.05], [0.35, 0.05]]   # [lon, lat]: starts inside the covered cell, runs east out of it
        runs = bcm.uncovered_runs(line, cells)
        self.assertEqual(len(runs), 1)
        self.assertTrue(all(lon >= 0.1 for _, lon in runs[0]))


if __name__ == '__main__':
    unittest.main()
