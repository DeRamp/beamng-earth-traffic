r"""Put the light semi prototype into the TEST user folder's mods as hwt_semi_proto.zip, or take it out again.

    python tools/semi_proto/install_test.py            # zip tools/semi_proto/hwt_semi_proto -> <test mods>/hwt_semi_proto.zip
    python tools/semi_proto/install_test.py --remove   # delete that zip (and nothing else)
    python tools/semi_proto/install_test.py --src DIR  # zip another unpacked copy

Only the harness TEST folder (local.json user_root, never %LOCALAPPDATA%\BeamNG) is written. No stock file is
replaced: every part, slot and config of the prototype has its own hwt_ name. Refuses while BeamNG runs.
"""
import argparse, json, os, subprocess, sys, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
NAME = 'hwt_semi_proto.zip'


def mods_dir():
    with open(os.path.join(ROOT, 'tools', 'harness', 'local.json'), encoding='utf-8') as f:
        cfg = json.load(f)
    d = cfg.get('mods_dir') or os.path.join(cfg['user_root'], 'current', 'mods')
    la = os.environ.get('LOCALAPPDATA', '')
    if la and os.path.normcase(os.path.abspath(d)).startswith(os.path.normcase(os.path.join(la, 'BeamNG'))):
        sys.exit('refused: mods folder is in the player folder: ' + d)
    return d


def game_running():
    out = subprocess.run(['tasklist'], capture_output=True, text=True).stdout.lower()
    return 'beamng' in out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--remove', action='store_true')
    ap.add_argument('--src', default=os.path.join(HERE, 'hwt_semi_proto'))
    a = ap.parse_args()
    if game_running():
        sys.exit('refused: BeamNG is running')
    dst = os.path.join(mods_dir(), NAME)
    if a.remove:
        if os.path.exists(dst):
            os.remove(dst)
            print('removed', dst)
        else:
            print('not installed', dst)
        return
    if not os.path.isfile(os.path.join(a.src, 'vehicles', 'us_semi', 'hwt_light.pc')):
        sys.exit('refused: no prototype in ' + a.src)
    n = 0
    with zipfile.ZipFile(dst, 'w', zipfile.ZIP_DEFLATED) as z:
        for base, _, files in os.walk(a.src):
            for fn in files:
                p = os.path.join(base, fn)
                z.write(p, os.path.relpath(p, a.src).replace(os.sep, '/'))
                n += 1
    if n < 9:
        os.remove(dst)
        sys.exit(f'refused: only {n} files in {a.src}')
    print(f'installed {n} files -> {dst}')


if __name__ == '__main__':
    main()
