r"""Copies the light semi gen.py builds (tools/semi_proto/hwt_semi_proto) into the shipped mod: done 2026-12-07 after
in-game run D1 (20261207_134016) showed the runtime dry van copy loads. Run it again after gen.py changes the unit.

    python tools/semi_proto/promote_to_mod.py            # dry run: what differs (the default)
    python tools/semi_proto/promote_to_mod.py --apply    # copy into mod/vehicles/us_semi/ (no git commands)
    python tools/semi_proto/promote_to_mod.py --apply --dv --force   # with hwt_articulated_dv, overwriting

  hwt_articulated{,_dv}.{jbeam,pc}, hwt_underride.dae (our own hand-built mesh, gen.py underride_dae) as they are;
  info_*.json with "Population" 0 (hwTraffic spawns them by config name, fleet.lua; the game's own traffic must not).
  semiassets.lua lives in mod/lua/ge/extensions/hwTraffic/ now (no longer copied from here).
Never copied: any .dae or texture made from a BeamNG file (project rule).
"""
import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
SRC = os.path.join(HERE, 'hwt_semi_proto', 'vehicles', 'us_semi')
DST = os.path.join(ROOT, 'mod', 'vehicles', 'us_semi')


def plan(dv=False):
    """[(src, dst, transform)]: transform None = copy as is, 'pop0' = info json with Population 0."""
    names = ['hwt_articulated']
    if dv:
        names.append('hwt_articulated_dv')
    out = []
    for n in names:
        out.append((os.path.join(SRC, n + '.jbeam'), os.path.join(DST, n + '.jbeam'), None))
        out.append((os.path.join(SRC, n + '.pc'), os.path.join(DST, n + '.pc'), None))
        out.append((os.path.join(SRC, 'info_' + n + '.json'), os.path.join(DST, 'info_' + n + '.json'), 'pop0'))
    out.append((os.path.join(SRC, 'hwt_underride.dae'), os.path.join(DST, 'hwt_underride.dae'), None))
    return out


def norm(b):
    return b.replace(bytes([13, 10]), bytes([10]))


def content(src, transform):
    with open(src, 'rb') as f:
        data = f.read()
    if transform == 'pop0':
        info = json.loads(data.decode('utf-8'))
        info['Population'] = 0
        data = (json.dumps(info, indent=2) + '\n').encode('utf-8')
    return data


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument('--apply', action='store_true')
    ap.add_argument('--dv', action='store_true')
    ap.add_argument('--force', action='store_true')
    a = ap.parse_args(argv)
    steps = plan(a.dv)
    missing = [s for s, _, _ in steps if not os.path.isfile(s)]
    if missing:
        sys.exit('missing source: ' + ', '.join(missing))
    bad = 0
    for src, dst, tr in steps:
        data = content(src, tr)
        state = 'new'
        if os.path.exists(dst):
            with open(dst, 'rb') as f:
                state = 'same' if norm(f.read()) == norm(data) else 'DIFFERS'  # git autocrlf
        if state == 'DIFFERS' and not a.force:
            bad += 1
        print(f'{state:8} {os.path.relpath(src, ROOT)} -> {os.path.relpath(dst, ROOT)}' + (' (Population 0)' if tr else ''))
    if not a.apply:
        print('dry run: nothing written (--apply to copy)')
        return 0
    if bad:
        sys.exit(f'refused: {bad} target(s) differ (--force to overwrite)')
    for src, dst, tr in steps:
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, 'wb') as f:
            f.write(content(src, tr))
    print(f'copied {len(steps)} files into mod/ (not committed). Next: python tools/check.py, make_zip.py --prs 135')
    return 0


if __name__ == '__main__':
    sys.exit(main())
