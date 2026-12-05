"""US pack shrink stage 1 (Aidan 2026-12-05): equal infos become one and the runs they split are merged, with the
meaning of every metre unchanged."""
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
from usdata import conflate  # noqa: E402


def at(runs, infos, s):
    for s0, s1, k in runs:
        if s0 <= s < s1:
            return infos[k]
    return None


class DedupeTest(unittest.TestCase):
    def test_equal_neighbours_merge_and_meaning_is_kept(self):
        a = dict(res='aadt', dirAadt=40000, src='HPMS 2022 WA section')
        b = dict(res='aadt', dirAadt=52000, src='HPMS 2022 WA section')
        infos = [dict(a), dict(a), dict(b), dict(a), dict(b)]
        runs = [[0, 160, 0], [160, 320, 1], [320, 480, 2], [480, 640, 3], [640, 800, 4]]
        out_runs, out_infos = conflate.dedupe(runs, infos)
        self.assertEqual(len(out_infos), 2)
        self.assertEqual([r[:2] for r in out_runs], [[0, 320], [320, 480], [480, 640], [640, 800]])
        for s in range(0, 800, 10):
            self.assertEqual(at(out_runs, out_infos, s), at(runs, infos, s), s)

    def test_unused_infos_are_dropped_and_indexes_stay_in_range(self):
        infos = [dict(x=1), dict(x=2), dict(x=1)]
        runs = [[0, 100, 2], [100, 200, 0]]
        out_runs, out_infos = conflate.dedupe(runs, infos)
        self.assertEqual(out_runs, [[0, 200, 0]])
        self.assertEqual(out_infos, [dict(x=1)])

    def test_key_order_does_not_matter(self):
        out_runs, out_infos = conflate.dedupe([[0, 1, 0], [1, 2, 1]], [dict(a=1, b=2), dict(b=2, a=1)])
        self.assertEqual(len(out_infos), 1)
        self.assertEqual(out_runs, [[0, 2, 0]])


if __name__ == '__main__':
    unittest.main()
