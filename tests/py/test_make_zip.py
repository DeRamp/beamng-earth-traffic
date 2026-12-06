"""tools/make_zip.py: the test-build label (workflow rules, 2026-12-06)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), 'tools'))
import make_zip  # noqa: E402


class BuildLabel(unittest.TestCase):
    def test_release_zip_has_no_label(self):
        self.assertIsNone(make_zip.build_label())

    def test_prs_label(self):
        lab = make_zip.build_label(prs='86, #87')
        self.assertTrue(lab.startswith(make_zip.mod_version() + '-test+86.87@'), lab)

    def test_explicit_label_wins(self):
        self.assertEqual(make_zip.build_label(prs='1', label='mine'), 'mine')

    def test_version_is_read(self):
        self.assertRegex(make_zip.mod_version(), r'^\d+\.\d+\.\d+')


if __name__ == '__main__':
    unittest.main()
