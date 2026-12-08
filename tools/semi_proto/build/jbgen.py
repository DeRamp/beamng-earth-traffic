"""Small helpers to write JBeam parts from Python.

All positions are absolute vehicle coordinates (BeamNG frame: x+ = left,
y+ = rear, z+ = up). Mirrored nodes get an 'l' (x > 0) or 'r' (x < 0) suffix.
"""
import json, math

def r4(v):
    return round(v, 4) if isinstance(v, float) else v


class Part:
    def __init__(self, name):
        self.name = name
        self.nodes = []      # rows and modifier dicts
        self.pos = {}        # node name -> (x, y, z)
        self.weight = {}     # node name -> kg (filled by node())
        self.groups = {}     # node name -> list of groups
        self._w = 25.0
        self._g = []
        self.beams = []
        self.beamset = set()
        self.tris = []
        self.flex = []
        self.extra = {}      # other sections, in insertion order

    # ---- nodes ----
    def nmod(self, **kw):
        """Node modifier row. 'wnum' (not written) gives the numeric weight
        to book when nodeWeight is a "$=" expression."""
        wnum = kw.pop('wnum', None)
        if 'nodeWeight' in kw:
            self._w = wnum if wnum is not None else kw['nodeWeight']
        if 'group' in kw:
            g = kw['group']
            self._g = [] if g == '' else (g if isinstance(g, list) else [g])
        self.nodes.append(kw)

    def node(self, name, x, y, z, opts=None):
        assert name not in self.pos, 'duplicate node ' + name
        self.pos[name] = (x, y, z)
        w = self._w
        g = list(self._g)
        if opts:
            if 'nodeWeight' in opts:
                w = opts['nodeWeight']
                if isinstance(w, str):
                    w = opts.pop('wnum')
            if 'group' in opts:
                gg = opts['group']
                g = [] if gg == '' else (gg if isinstance(gg, list) else [gg])
        self.weight[name] = w
        self.groups[name] = g
        row = [name, r4(float(x)), r4(float(y)), r4(float(z))]
        if opts:
            row.append(opts)
        self.nodes.append(row)
        return name

    def sym(self, base, x, y, z, opts=None):
        """Left/right pair: base+'l' at +x, base+'r' at -x."""
        self.node(base + 'l', abs(x), y, z, opts)
        self.node(base + 'r', -abs(x), y, z, opts)

    # ---- beams ----
    def bmod(self, **kw):
        self.beams.append(kw)

    def beam(self, a, b, opts=None):
        assert a in self.pos and b in self.pos, 'beam to unknown node %s-%s' % (a, b)
        assert a != b
        key = tuple(sorted((a, b)))
        row = [a, b]
        if opts:
            row.append(opts)
        self.beams.append(row)
        self.beamset.add(key)

    def beam_once(self, a, b, opts=None):
        key = tuple(sorted((a, b)))
        if key in self.beamset:
            return
        self.beam(a, b, opts)

    def dist(self, a, b):
        pa, pb = self.pos[a], self.pos[b]
        return math.sqrt(sum((pa[i] - pb[i]) ** 2 for i in range(3)))

    def brace(self, names, dmax, dmin=0.05):
        """Beam every pair of the given nodes closer than dmax (skips existing)."""
        names = list(names)
        for i in range(len(names)):
            for j in range(i + 1, len(names)):
                d = self.dist(names[i], names[j])
                if dmin <= d <= dmax:
                    self.beam_once(names[i], names[j])

    def connect(self, set_a, set_b, dmax, dmin=0.05):
        for a in set_a:
            for b in set_b:
                if a == b:
                    continue
                d = self.dist(a, b)
                if dmin <= d <= dmax:
                    self.beam_once(a, b)

    # ---- triangles ----
    def tmod(self, **kw):
        self.tris.append(kw)

    def tri(self, a, b, c, centre):
        pa, pb, pc = self.pos[a], self.pos[b], self.pos[c]
        u = [pb[i] - pa[i] for i in range(3)]
        v = [pc[i] - pa[i] for i in range(3)]
        n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
        m = [(pa[i] + pb[i] + pc[i]) / 3 - centre[i] for i in range(3)]
        if sum(n[i] * m[i] for i in range(3)) < 0:
            b, c = c, b
        self.tris.append([a, b, c])

    def quad(self, a, b, c, d, centre):
        self.tri(a, b, c, centre)
        self.tri(a, c, d, centre)

    def centre(self, names):
        ps = [self.pos[n] for n in names]
        return [sum(p[i] for p in ps) / len(ps) for i in range(3)]

    # ---- flexbodies ----
    def fb(self, mesh, groups, pos=None, rot=None, scale=None, extra=None):
        opts = {}
        if pos is not None:
            opts['pos'] = {'x': r4(float(pos[0])), 'y': r4(float(pos[1])), 'z': r4(float(pos[2]))}
        if rot is not None:
            opts['rot'] = {'x': rot[0], 'y': rot[1], 'z': rot[2]}
        if scale is not None:
            opts['scale'] = {'x': scale[0], 'y': scale[1], 'z': scale[2]}
        if extra:
            opts.update(extra)
        row = [mesh, groups if isinstance(groups, list) else [groups], []]
        if opts:
            row.append(opts)
        self.flex.append(row)

    def fbmod(self, **kw):
        self.flex.append(kw)

    # ---- output ----
    def total_weight(self):
        return sum(self.weight.values())

    def to_dict(self, head):
        d = dict(head)
        for k, v in self.extra.items():
            d[k] = v
        if self.flex:
            d['flexbodies'] = [['mesh', '[group]:', 'nonFlexMaterials']] + self.flex
        d['nodes'] = [['id', 'posX', 'posY', 'posZ']] + self.nodes
        d['beams'] = [['id1:', 'id2:']] + self.beams
        if self.tris:
            d['triangles'] = [['id1:', 'id2:', 'id3:']] + self.tris
        return d


def dumps_jbeam(parts, comment=None):
    """Write {partName: partDict} as JSON with one table row per line."""
    out = []
    if comment:
        for line in comment.strip().splitlines():
            out.append('// ' + line)
    out.append('{')
    pn = list(parts.items())
    for pi, (name, part) in enumerate(pn):
        out.append('%s: {' % json.dumps(name))
        items = list(part.items())
        for ki, (k, v) in enumerate(items):
            sep = ',' if ki < len(items) - 1 else ''
            if isinstance(v, list) and v and all(isinstance(r, (list, dict)) for r in v):
                out.append('    %s: [' % json.dumps(k))
                for ri, row in enumerate(v):
                    rs = ',' if ri < len(v) - 1 else ''
                    out.append('        ' + json.dumps(row) + rs)
                out.append('    ]' + sep)
            elif isinstance(v, dict) and k in ('glowMap',):
                out.append('    %s: {' % json.dumps(k))
                ks = list(v.items())
                for ri, (kk, vv) in enumerate(ks):
                    rs = ',' if ri < len(ks) - 1 else ''
                    out.append('        %s: %s%s' % (json.dumps(kk), json.dumps(vv), rs))
                out.append('    }' + sep)
            else:
                out.append('    %s: %s%s' % (json.dumps(k), json.dumps(v), sep))
        out.append('}' + (',' if pi < len(pn) - 1 else ''))
    out.append('}')
    return '\n'.join(out) + '\n'
