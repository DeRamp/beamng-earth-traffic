"""Offline checks for the hwt prototype mod.

python validate.py  [game content/vehicles dir]
- every .jbeam parses (strict JSON and the jbcount loose parser)
- node names unique, every beam/triangle/hydro/rail/slidenode/wheel/refNode
  reference points at an existing node
- every flexbody group has nodes (node groups or pressureWheels hub groups)
- every flexbody mesh name exists in a .dae the model can see
  (vehicles/<model>/ and vehicles/common/)
- per-node stiffness check: sqrt(sum beamSpring / nodeWeight) (rad/s)
"""
import json, math, os, re, sys, zipfile, glob

HERE = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.normpath(os.path.join(HERE, '..', 'hwt_semi_proto'))
sys.path.insert(0, HERE)  # jbcount.py copied next to it (semi-companion/tools/jbcount.py)
sys.path.insert(1, os.path.normpath(os.path.join(HERE, '..', '..', 'tools')))
import jbcount  # noqa: E402

GAME = sys.argv[1] if len(sys.argv) > 1 else r'C:\Program Files (x86)\Steam\steamapps\common\BeamNG.drive\content\vehicles'

_dae_cache = {}


def dae_names(model):
    if model in _dae_cache:
        return _dae_cache[model]
    names = set()
    for zp in (os.path.join(GAME, model + '.zip'), os.path.join(GAME, 'common.zip')):
        z = zipfile.ZipFile(zp)
        for n in z.namelist():
            low = n.lower()
            if not low.endswith('.dae'):
                continue
            if not (low.startswith('vehicles/%s/' % model) or low.startswith('vehicles/common/')):
                continue
            txt = z.read(n).decode('utf-8', 'replace')
            for m in re.finditer(r'<node[^>]*?\bname="([^"]+)"', txt):
                names.add(m.group(1))
            for m in re.finditer(r'<geometry[^>]*?\bname="([^"]+)"', txt):
                names.add(m.group(1))
    # our own meshes in the prototype folder (gen.py's hand-built underride bar)
    here = os.path.dirname(os.path.abspath(__file__))
    for fp in glob.glob(os.path.join(here, '..', 'hwt_semi_proto', 'vehicles', model, '*.dae')):
        txt = open(fp, encoding='utf-8').read()
        for m in re.finditer(r'<node[^>]*?\bname="([^"]+)"', txt):
            names.add(m.group(1))
    # meshes semiassets.lua copies on the player's PC into vehicles/us_semi/ (hwt_<stock dryvan mesh>): counted
    # when the stock dryvan.dae holds the source node, so a renamed or missing stock mesh still fails here
    if model == 'us_semi':
        sa = open(os.path.join(here, '..', '..', '..', 'mod', 'lua', 'ge', 'extensions', 'hwTraffic', 'semiassets.lua'), encoding='utf-8').read()
        wanted = re.findall(r"'(dryvan_[A-Za-z0-9_]+)'", sa[sa.find('M.MESHES'):sa.find('}', sa.find('M.MESHES'))])
        z = zipfile.ZipFile(os.path.join(GAME, 'dryvan.zip'))
        txt = z.read('vehicles/dryvan/dryvan.dae').decode('utf-8', 'replace')
        stock = set(re.findall(r'<node[^>]*?\bname="([^"]+)"', txt))
        for w in wanted:
            if w in stock:
                names.add('hwt_' + w)
    _dae_cache[model] = names
    return names


def walk_rows(section):
    for row in section[1:]:
        if isinstance(row, list):
            yield row


def check_part(name, part, model, errors, report):
    # nodes, groups, weights
    pos, groups, weight = {}, {}, {}
    cur_g, cur_w = [], 25.0
    for row in part['nodes'][1:]:
        if isinstance(row, dict):
            if 'group' in row:
                g = row['group']
                cur_g = [] if g == '' else (g if isinstance(g, list) else [g])
            if 'nodeWeight' in row:
                cur_w = row['nodeWeight']
            continue
        nid = row[0]
        if nid in pos:
            errors.append('%s: duplicate node %s' % (name, nid))
        pos[nid] = row[1:4]
        g, w = cur_g, cur_w
        if len(row) > 4 and isinstance(row[4], dict):
            if 'group' in row[4]:
                gg = row[4]['group']
                g = [] if gg == '' else (gg if isinstance(gg, list) else [gg])
            if 'nodeWeight' in row[4]:
                w = row[4]['nodeWeight']
        groups[nid] = g
        if isinstance(w, str):  # "$=60 + $hwt_cargo / 27" -> value at cargo 0
            w = float(re.match(r'\$=\s*([\d.]+)', w).group(1))
        weight[nid] = w
    allgroups = set(g for gs in groups.values() for g in gs)

    def need(n, where):
        if n not in pos:
            errors.append('%s: %s references missing node %s' % (name, where, n))

    # beams + stiffness
    ksum = {n: 0.0 for n in pos}
    spring = 0
    short = []
    for row in part['beams'][1:]:
        if isinstance(row, dict):
            if 'beamSpring' in row:
                spring = row['beamSpring']
            continue
        a, b = row[0], row[1]
        need(a, 'beam'); need(b, 'beam')
        if a in pos and b in pos:
            d = math.dist(pos[a], pos[b])
            if d < 0.03:
                short.append((a, b, round(d, 3)))
            if isinstance(spring, (int, float)):
                ksum[a] += spring
                ksum[b] += spring
    if short:
        errors.append('%s: very short beams %s' % (name, short[:5]))
    for sec in ('triangles',):
        for row in walk_rows(part.get(sec, [[]])):
            for n in row[:3]:
                need(n, sec)
    for row in walk_rows(part.get('hydros', [[]])):
        need(row[0], 'hydro'); need(row[1], 'hydro')
    for rn, r in part.get('rails', {}).items():
        for n in r['links:']:
            need(n, 'rail ' + rn)
    for row in walk_rows(part.get('slidenodes', [[]])):
        need(row[0], 'slidenode')
        if row[1] not in part.get('rails', {}):
            errors.append('%s: slidenode %s on unknown rail %s' % (name, row[0], row[1]))
    for row in walk_rows(part.get('refNodes', [[]])):
        for n in row:
            need(n, 'refNodes')
    wheelgroups = set()
    named_beams = set()
    for row in part['beams'][1:]:
        if isinstance(row, list) and len(row) > 2 and isinstance(row[2], dict) and 'name' in row[2]:
            named_beams.add(row[2]['name'])
    for row in part.get('pressureWheels', [])[1:]:
        if isinstance(row, dict):
            for ab in row.get('axleBeams', []):
                if ab not in named_beams:
                    errors.append('%s: axleBeam %s not a named beam' % (name, ab))
            continue
        wheelgroups.update([row[1], row[2]])
        for n in (row[3], row[4], row[6]):
            need(n, 'wheel ' + row[0])
        if len(row) > 8:
            for k, v in row[8].items():
                if k.endswith(':'):
                    need(v, 'wheel %s %s' % (row[0], k))
    for row in walk_rows(part.get('powertrain', [[]])):
        if len(row) > 4 and isinstance(row[4], dict) and 'breakTriggerBeam' in row[4]:
            if row[4]['breakTriggerBeam'] not in named_beams:
                errors.append('%s: breakTriggerBeam %s missing' % (name, row[4]['breakTriggerBeam']))
    for k in ('mainEngine', 'gearbox'):
        for kk, v in part.get(k, {}).items():
            if kk.endswith(':'):
                for n in v:
                    need(n, k)
    # flexbodies
    meshes = dae_names(model)
    fbn = 0
    for row in part.get('flexbodies', [])[1:]:
        if not isinstance(row, list):
            continue
        fbn += 1
        mesh, gl = row[0], row[1]
        if mesh not in meshes:
            errors.append('%s: mesh %s not found in vehicles/%s or vehicles/common' % (name, mesh, model))
        for g in gl:
            if g not in allgroups and g not in wheelgroups:
                errors.append('%s: flexbody %s group %s has no nodes' % (name, mesh, g))
    # stiffness
    worst = sorted(((math.sqrt(ksum[n] / weight[n]), n) for n in pos if weight[n] > 0), reverse=True)[:12]
    report.append('%s: nodes %d, beams %d, triangles %d, flexbodies %d, mass %.0f kg (+hubs), worst omega %s' % (
        name, len(pos), sum(1 for r in part['beams'][1:] if isinstance(r, list)),
        sum(1 for r in part.get('triangles', [[]])[1:] if isinstance(r, list)), fbn, sum(weight.values()),
        ', '.join('%s %.0f' % (n, w) for w, n in worst)))


def main():
    errors, report = [], []
    files = glob.glob(os.path.join(MOD, 'vehicles', '*', '*.jbeam'))
    for f in files:
        model = os.path.basename(os.path.dirname(f))
        txt = open(f, encoding='utf-8').read()
        try:
            jbcount.loose_json(txt)
        except Exception as e:
            errors.append('%s: loose parse failed %s' % (f, e))
        try:
            d = json.loads(re.sub(r'^\s*//.*$', '', txt, flags=re.M))
        except Exception as e:
            errors.append('%s: strict JSON failed %s' % (f, e))
            continue
        for pn, part in d.items():
            check_part(pn, part, model, errors, report)
    for f in glob.glob(os.path.join(MOD, 'vehicles', '*', '*.pc')) + glob.glob(os.path.join(MOD, 'vehicles', '*', '*.json')):
        try:
            json.load(open(f, encoding='utf-8'))
        except Exception as e:
            errors.append('%s: JSON failed %s' % (f, e))
    print('\n'.join(report))
    print('errors: %d' % len(errors))
    for e in errors:
        print('  ' + e)
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
