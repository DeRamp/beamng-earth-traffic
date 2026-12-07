r"""Prepared move of the light semi into the shipped mod (coordinator 2026-12-07). NOT run yet: the move happens only
after in-game run L1 (semi-proto-assets) proves the runtime-copied dry van meshes load from the user folder.

    python tools/semi_proto/promote_to_mod.py            # dry run: print what would be copied (the default)
    python tools/semi_proto/promote_to_mod.py --apply    # copy it into mod/ (no git commands; review, then commit)
    python tools/semi_proto/promote_to_mod.py --apply --dv   # also the dry van variant hwt_articulated_dv

What --apply does:
  tools/semi_proto/hwt_semi_proto/vehicles/us_semi/{hwt_articulated.jbeam, hwt_articulated.pc, hwt_underride.dae}
      -> mod/vehicles/us_semi/ (unchanged; hwt_underride.dae is our own hand-built mesh, gen.py underride_dae)
  info_hwt_articulated.json -> mod/vehicles/us_semi/ with "Population": 0 (the prototype has 500: shipped, the game's
      own traffic and random spawns would pick it; hwTraffic spawns it by config name, fleet.lua)
  --dv: hwt_articulated_dv.{jbeam,pc} and info_hwt_articulated_dv.json (Population 0) as well. Its meshes
      (hwt_dryvan_*) are not in the zip: tools/semi_proto/semiassets.lua must write them on the player's PC first.
  tools/semi_proto/semiassets.lua -> mod/lua/ge/extensions/hwTraffic/semiassets.lua (require name
      'hwTraffic/semiassets'). Copying it does not call it: wiring M.install(M.gameIO()) into the mod (before the
      pool spawns, main.lua / fleet.start) is a separate change, needed only with --dv.

Never copied: any .dae or texture made from a BeamNG file (project rule). The script refuses when a target exists
and differs (pass --force to overwrite), and checks every source file first.
"""
import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
SRC = os.path.join(HERE, 'hwt_semi_proto', 'vehicles', 'us_semi')
DST = os.path.join(ROOT, 'mod', 'vehicles', 'us_semi')
LUA_SRC = os.path.join(HERE, 'semiassets.lua')
LUA_DST = os.path.join(ROOT, 'mod', 'lua', 'ge', 'extensions', 'hwTraffic', 'semiassets.lua')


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
    out.append((LUA_SRC, LUA_DST, None))
    return out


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
                state = 'same' if f.read() == data else 'DIFFERS'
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
