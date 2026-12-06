#!/usr/bin/env python3
"""Packs the mod into dist/hwTraffic.zip (the game's folders at the zip's top) for <BeamNG user folder>/mods/.

    python tools/make_zip.py              # also regenerates the puppet meshes first
    python tools/make_zip.py --prs 86,87  # a TEST build: labelled 0.12.1-test+86.87@<commit> in game
    python tools/make_zip.py --label X    # a test build with a label of your own

Workflow rules (Aidan 2026-12-06): every test build carries a label, shown on the ESC Traffic page and in the debug
window title, so it is clear what is being driven. The label goes into the zip only (lua/ge/extensions/hwTraffic/
buildinfo.lua), never into mod/. A release zip is built with neither option and shows the plain version.
"""
import argparse
import json
import re
import os
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOD = os.path.join(ROOT, 'mod')


def git_sha():
    try:
        sha = subprocess.run(['git', '-C', ROOT, 'rev-parse', '--short=7', 'HEAD'], capture_output=True, text=True,
                             check=True).stdout.strip()
        dirty = subprocess.run(['git', '-C', ROOT, 'status', '--porcelain', '--', 'mod'], capture_output=True,
                               text=True, check=True).stdout.strip()
        return sha + ('-dirty' if dirty else '')
    except (OSError, subprocess.CalledProcessError):
        return 'nogit'


def mod_version():
    with open(os.path.join(MOD, 'lua', 'ge', 'extensions', 'hwTraffic', 'config.lua'), encoding='utf-8') as f:
        m = re.search(r"^M\.VERSION = '([^']+)'", f.read(), re.M)
    return m.group(1) if m else '?'


def build_label(prs=None, label=None):
    """The test-build label, or None for a release zip."""
    if label:
        return label
    if prs:
        nums = [p.strip().lstrip('#') for p in prs.split(',') if p.strip()]
        return f"{mod_version()}-test+{'.'.join(nums)}@{git_sha()}"
    return None


def main(argv=None):
    ap = argparse.ArgumentParser(description='Pack mod/ into dist/hwTraffic.zip')
    ap.add_argument('--prs', help='a test build: the PR numbers in it, comma separated (label version-test+PRs@commit)')
    ap.add_argument('--label', help='a test build with this exact label')
    a = ap.parse_args(argv)
    label = build_label(a.prs, a.label)
    subprocess.check_call([sys.executable, os.path.join(ROOT, 'tools', 'make_meshes.py')])
    os.makedirs(os.path.join(ROOT, 'dist'), exist_ok=True)
    out = os.path.join(ROOT, 'dist', 'hwTraffic.zip')
    n = 0
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for base, _, files in os.walk(MOD):
            for f in sorted(files):
                if f.endswith(('.cdae', '.pyc')) or f.startswith('.'):
                    continue
                full = os.path.join(base, f)
                z.write(full, os.path.relpath(full, MOD).replace(os.sep, '/'))
                n += 1
        if label:
            z.writestr('lua/ge/extensions/hwTraffic/buildinfo.lua',
                       'return { label = %s }\n' % json.dumps(label))
    print(f'wrote {os.path.relpath(out, ROOT)} ({n} files)' + (f', test build {label}' if label else ', release (no label)'))


if __name__ == '__main__':
    main()
