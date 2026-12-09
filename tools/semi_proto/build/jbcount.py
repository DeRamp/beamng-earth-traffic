"""Count JBeam nodes/beams for a .pc config, resolving part selection.
usage: jbcount.py <zip>[,<zip>...] <model> <pc-name> [more pc-names]
Zips are read in place (never extracted). Parts come from vehicles/<model>/ and vehicles/common/."""
import json, re, sys, zipfile

TOK = re.compile(r'"(?:[^"\\]|\\.)*"|//[^\n]*|/\*.*?\*/|[\[\]{}:,]|[^\s\[\]{}:,"/]+|/|\s+', re.S)

def loose_json(txt):
    # tokenize, drop comments/whitespace, fix missing/extra commas
    toks = [t for t in TOK.findall(txt) if t and not t.isspace() and not t.startswith('//') and not t.startswith('/*')]
    out = []
    for t in toks:
        if t in ('nan', 'NaN', 'inf', '-inf', 'Infinity', '-Infinity', 'FLT_MAX', '-FLT_MAX'): t = '0'
        elif re.fullmatch(r'[+-]?\d[\d.eE+-]*', t):
            try: t = repr(float(t)) if any(c in t for c in '.eE') else str(int(t))
            except ValueError: pass
        prev = out[-1] if out else None
        if t in (']', '}'):
            while out and out[-1] == ',': out.pop()
        elif t == ',':
            if prev in (None, ',', '[', '{', ':'): continue
        elif t == ':':
            pass
        else:  # value start
            if prev is not None and prev not in ('[', '{', ',', ':'): out.append(',')
        out.append(t)
    s = ''.join(out)
    return json.JSONDecoder(strict=False).raw_decode(s)[0]

def load_parts(zips, model):
    parts, src, bad = {}, {}, []
    for zp in zips:
        z = zipfile.ZipFile(zp)
        for name in z.namelist():
            low = name.lower()
            if not low.endswith('.jbeam'): continue
            if not (low.startswith(f'vehicles/{model.lower()}/') or low.startswith('vehicles/common/')): continue
            try:
                d = loose_json(z.read(name).decode('utf-8', 'replace'))
            except Exception as e:
                bad.append((name, str(e)[:80])); continue
            for k, v in d.items():
                if isinstance(v, dict):
                    parts[k] = v; src[k] = name
    return parts, src, bad

def read_pc(zips, model, pc):
    for zp in zips:
        z = zipfile.ZipFile(zp)
        for name in z.namelist():
            if name.lower() == f'vehicles/{model.lower()}/{pc.lower()}.pc':
                return loose_json(z.read(name).decode('utf-8', 'replace'))
    raise SystemExit(f'no pc {pc}')

def slots_of(p):
    res = []
    for row in p.get('slots2', [])[1:] if p.get('slots2') else []:
        if isinstance(row, list) and len(row) >= 4:
            res.append((row[0], row[3] if isinstance(row[3], str) else ''))
    for row in p.get('slots', [])[1:] if p.get('slots') else []:
        if isinstance(row, list) and len(row) >= 2:
            res.append((row[0], row[1] if isinstance(row[1], str) else ''))
    return res

def count_rows(sec, need):
    n = 0
    if not isinstance(sec, list): return 0
    for row in sec[1:]:
        if isinstance(row, list) and len(row) >= need and all(isinstance(x, str) for x in row[:need]):
            n += 1
    return n

def resolve(parts, pcd):
    sel = pcd.get('parts', {})
    main = pcd.get('mainPartName') or next((k for k, v in parts.items() if v.get('slotType') == 'main'), None)
    used, missing, q = [], [], [main]
    while q:
        pn = q.pop(0)
        if not pn: continue
        if pn not in parts: missing.append(pn); continue
        used.append(pn)
        for slot, default in slots_of(parts[pn]):
            choice = sel[slot] if slot in sel else default
            if choice: q.append(choice)
    return main, used, missing

if __name__ == '__main__':
    zips = sys.argv[1].split(',')
    model = sys.argv[2]
    parts, src, bad = load_parts(zips, model)
    for pc in sys.argv[3:]:
        pcd = read_pc(zips, model, pc)
        main, used, missing = resolve(parts, pcd)
        nodes = sum(count_rows(parts[p].get('nodes'), 1) for p in used)
        beams = sum(count_rows(parts[p].get('beams'), 2) for p in used)
        tris = sum(count_rows(parts[p].get('triangles'), 3) for p in used)
        common = [p for p in used if src[p].lower().startswith('vehicles/common/')]
        print(f'{model}/{pc}: main={main} parts={len(used)} nodes={nodes} beams={beams} triangles={tris} '
              f'commonParts={len(common)} missing={missing[:8]}')
    if bad: print('parse failures:', bad[:5])
