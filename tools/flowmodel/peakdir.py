"""Morning-peak direction rule: does the direction heading toward more people carry the morning peak?"""
import json, glob, math, sys, numpy as np
from collections import defaultdict
sys.path.insert(0,'/home/user/beamng-earth-traffic/tools')
from usdata import flowmodel
region, stations, pack, popf = sys.argv[1:5]
chains = {}
for f in glob.glob(f'{pack}/{region}/{region}[0-9]*.json'):
    c = json.load(open(f)); chains.setdefault((c.get('ref') or '', round(c['length_m'])), []).append(c)
z = np.load(popf); pop = flowmodel.Grid(z['a'].astype(float), float(z['lon0']), float(z['lat1']))
def popsum(lon, lat, km):
    return pop.box(np.array([lon]), np.array([lat]), km)[0] if hasattr(pop, 'box') else None
def heading(c, s):
    S = c['s']; P = c['points']
    k = max(1, min(len(S) - 1, int(np.searchsorted(S, s))))
    a, b = P[k - 1], P[k]
    return math.atan2((b[1] - a[1]) * math.cos(math.radians(a[0])), b[0] - a[0])  # radians from north
st = defaultdict(list)
for l in open(stations):
    r = json.loads(l)
    if r.get('profile') and not r.get('both'): st[r['id']].append(r)
res = []; prs = []
for sid, rs in st.items():
    if len(rs) != 2: continue
    am = [sum(r['profile']['weekday'][6:9]) for r in rs]
    pm = [sum(r['profile']['weekday'][16:19]) for r in rs]
    score = []
    for r in rs:
        cs = [c for (ref, L), cc in chains.items() for c in cc if ref == r.get('chainRef') and abs(L - r['chainLength']) < 2]
        if not cs: score.append(None); continue
        h = heading(cs[0], r['s'])
        v = 0.0
        for d in (10, 20, 40):
            for sg in (1, -1):
                lat = r['lat'] + sg * d / 111.0 * math.cos(h); lon = r['lon'] + sg * d / (111.0 * math.cos(math.radians(r['lat']))) * math.sin(h)
                v += sg * math.log1p(pop.box(np.array([lon]), np.array([lat]), 5)[0])
        score.append(v)
    if None in score: continue
    truth = 0 if am[0] - pm[0] > am[1] - pm[1] else 1   # direction whose AM-minus-PM share is larger
    pred = 0 if score[0] > score[1] else 1
    clear = abs((am[0] - pm[0]) - (am[1] - pm[1])) > 0.03
    P=[np.array(r['profile']['weekday']) for r in rs]; res.append((truth == pred, clear)); prs.append((P[truth],P[1-truth],pred==truth))
res = np.array(res)
print(region, 'pairs', len(res), 'correct %.0f%%' % (100 * res[:, 0].mean()), 'clear', int(res[:, 1].sum()), 'correct where clear %.0f%%' % (100 * res[res[:, 1], 0].mean()))

A=np.array([p[0]-(p[0]+p[1])/2 for p in prs]); delta=np.median(A,0)
def mis(p,q): return 0.5*np.abs(p-q).sum()
sym=[];orc=[];gs=[]
for a,b,ok in prs:
    m=(a+b)/2
    for t,sg in ((a,1),(b,-1)):
        sym.append(mis(m,t)); orc.append(mis(m+sg*delta,t)); gs.append(mis(m+(sg if ok else -sg)*delta,t))
print('misallocated: symmetric %.1f%%  rule %.1f%%  known inbound %.1f%%'%(100*np.mean(sym),100*np.mean(gs),100*np.mean(orc)))
