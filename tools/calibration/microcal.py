# The micro model over the whole corridor vs the macro model and PeMS D8: slow share by hour and jam durations.
# Each corridor (the calib.py ensemble generator): macro warm start to 05:00 as the mod does it, then 05:00-21:00
# with every car simulated (microEverywhere), sampled every 5 min: a 200 m cell is slow when its cars' space-mean
# speed is under 72 km/h. The same corridor and seed through the macro model alone (H.day) for comparison.
# usage: python microcal.py N [overrides json] [procs]   (about 20 min per corridor per core)
import os, sys, json, random, numpy as np
from multiprocessing import Pool
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
from harness import rt
real = json.load(open(HERE + '/real.json')); dpl = json.load(open(HERE + '/dpl.json'))['dpl']
H0, H1 = 5, 21

LUA = r'''
return function(cor, seed, h0, h1)
  local W = model.new(cor, { hour = h0, dayType = 'weekday', seed = seed })
  model.warmStart(W)
  local st, ms, c = W.mac.a, W.mic.a, cor.cways.a.cells
  local out, env = {}, { centre = {}, playerS = {} }
  local per = 5 * 300
  local sumv, cnt = {}, {}
  for step = 1, (h1 - h0) * 3600 * 5 do
    model.update(W, 0.2, env)
    if step % 25 == 0 then          -- every 5 s: space-mean speed per cell
      for i = 1, st.n do sumv[i], cnt[i] = sumv[i] or 0, cnt[i] or 0 end
      for _, d in ipairs(ms.cars) do
        local i = math.floor(d.s / c.len) + 1
        if i >= 1 and i <= st.n and d.lane >= 0 then sumv[i] = sumv[i] + 1 / math.max(d.v, 0.3); cnt[i] = cnt[i] + 1 end
      end
    end
    if step % per == 0 then
      local f = {}
      for i = 1, st.n do
        local v = (cnt[i] or 0) > 0 and cnt[i] / sumv[i] * 3.6 or 100
        f[i] = v < 72 and '1' or '0'
        sumv[i], cnt[i] = 0, 0
      end
      out[#out + 1] = table.concat(f)
    end
  end
  return out, #ms.cars
end
'''

def corridors(N, seed=1):
    rng = random.Random(seed); out = []
    prof = real['profile_free']['weekday']
    for n in range(N):
        o = dict(km=rng.uniform(15, 25), lanes=rng.choice([2, 3, 3, 4]), gap=rng.uniform(1500, 3500),
                 share=rng.uniform(0.04, 0.14), dailyPerLane=rng.choice(dpl))
        o['split'] = o['share']; out.append((o, rng.randrange(1, 10**6)))
    return out, prof

def one(args):
    o, s, prof, over = args
    over = dict(over); h0, h1 = over.pop('H0', H0), over.pop('H1', H1)
    lua = rt(); g = lua.globals()
    for k, v in over.items():
        if k.startswith('t.'): g.config.t[k[2:]] = v
        else: g.config.v[k] = v
    oo = dict(o); oo['profile'] = lua.table_from({'weekday': lua.table_from(prof)})
    cor = g.H.corridor(lua.table_from(oo))
    rows, ncars = lua.execute(LUA)(cor, s, h0, h1)
    micro_rows = list(rows.values())
    cor2 = g.H.corridor(lua.table_from(oo))
    macro_rows = list(g.H.day(cor2, s).values())[h0 * 12:h1 * 12]
    return dict(o=o, micro=micro_rows, macro=macro_rows, cars=ncars)

def stats(rowsets):
    slow = np.zeros(H1 - H0); cnt = np.zeros(H1 - H0); durs = []
    for rows in rowsets:
        M = np.array([[ch == '1' for ch in r] for r in rows])
        for t in range(M.shape[0]):
            h = t // 12
            if h < H1 - H0: slow[h] += M[t].sum(); cnt[h] += M.shape[1]
        for i in range(M.shape[1]):
            col = M[:, i]; t = 0
            while t < len(col):
                if col[t]:
                    u = t
                    while u < len(col) and col[u]: u += 1
                    if u - t >= 4: durs.append((u - t) * 5)
                    t = u
                else: t += 1
    return slow / cnt, (np.percentile(durs, [25, 50, 75, 90]).tolist() if durs else None), len(durs)

if __name__ == '__main__':
    N = int(sys.argv[1]) if len(sys.argv) > 1 else 8
    over = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
    procs = int(sys.argv[3]) if len(sys.argv) > 3 else 4
    cs, prof = corridors(N)
    H0, H1 = over.get('H0', H0), over.get('H1', H1)
    # resumable: corridors already in microcal_out.json (same corridor and overrides) are kept
    out = HERE + '/microcal_out.json' if len(sys.argv) < 5 else sys.argv[4]
    res = json.load(open(out)) if os.path.exists(out) else []
    res = [r for r in res if r.get('over', {}) == over and r['o'] in [o for o, _ in cs]]
    todo = [(o, s, prof, over) for o, s in cs if o not in [r['o'] for r in res]]
    print(f'{len(res)} corridors kept, {len(todo)} to run', flush=True)
    with Pool(procs) as p:
        for r in p.imap_unordered(one, todo):
            r['over'] = over; res.append(r); json.dump(res, open(out, 'w')); print('done', len(res), flush=True)
    real_h = np.array(real['slow_hour_wd'][H0:H1])
    for name in ('macro', 'micro'):
        sh, dur, n = stats([r[name] for r in res])
        rmse = float(np.sqrt(np.mean((sh - real_h) ** 2)))
        print(f'{name:5s} slow % by hour {H0}-{H1}: ' + ' '.join('%4.1f' % (100 * x) for x in sh) + f'  all {100*sh.mean():.2f}%  rmse {100*rmse:.2f} pp')
        print(f'      jam duration p25/50/75/90 {dur} min (n {n})')
    print('real  slow % by hour      : ' + ' '.join('%4.1f' % (100 * x) for x in real_h) + f'  all {100*real_h.mean():.2f}%')
    print('      jam duration p25/50/75/90', real['episodes']['dur'])
    for r in res:
        o = r['o']; mi = np.mean([[c == '1' for c in row] for row in r['micro']]); ma = np.mean([[c == '1' for c in row] for row in r['macro']])
        print(f"  {o['lanes']} lanes {o['dailyPerLane']:.0f}/lane/day {o['km']:.0f} km: slow macro {100*ma:.1f}% micro {100*mi:.1f}%")
