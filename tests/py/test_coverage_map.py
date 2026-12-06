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
                 'data': {'runs': [[0, 250, 0], [250, 600, 1]], 'infos': [{'grade': 'A'}, {'grade': 'C'}]}}
        pieces = bcm.grade_pieces(chain)
        self.assertEqual([g for g, _ in pieces], ['A', 'C'])
        self.assertEqual(pieces[0][1][-1], pieces[1][1][0])
        self.assertEqual(len(pieces[0][1]) + len(pieces[1][1]), 7)


if __name__ == '__main__':
    unittest.main()
