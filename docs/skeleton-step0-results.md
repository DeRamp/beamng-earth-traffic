# Road skeleton, step 0: results (2026-12-06)

This note covers step 0 of `docs/plan-road-skeleton.md`. It is measurement only, with no mod change.

Tools:

- Probe: `tools/harness/skeleton_probe.lua`.
- Suites: `diag-skel-ak2` and `diag-skel-i405`.
- Report: `python tools/harness/skel_report.py runs/<run> [--fixtures]`.

BeamNG.Earth 1.11.1-beta, mod 0.12.1 (branch `claude/skeleton-step0`). In both suites the game's AI drives.

| run | what | wall time |
|---|---|---|
| `20261206_110325_diagskelak2` | AK-2, first try: stuck at "road graph 0.1 km" for 300 s (see "AK-2 start" below) | batch of two, 9 m 05 s |
| `20261206_110932_diagskeli405` | I-405 Bellevue, complete | (same batch) |
| `20261206_111308_diagskelak2` | AK-2 again, at the same spot, with no corridor wait and with `shortgraph_probe.lua`; complete | 4 m 46 s |

Notes on the runs:

- The harness verdict is INVALID on all three. That is the fps validity check, which does not apply to a diagnostic run.
- Each run has about 110 s of samples with the tiles asked for, then 30 s at night.
- On I-405 the AI stopped after about 1.7 km (from sample p02 on). On AK-2 it drove about 750 m, then slowed to 2-3 m/s.

## Verdict against the stop rules

| rule | I-405 | AK-2 | tripped? |
|---|---|---|---|
| line over 3 m from the game road | vs Earth's server graph: p50 1.0 / 1.4 m, p95 1.7 / 1.7 m, over 3 m 1.1 % / 1.6 % (0-450 / 450-1500 m) | p50 0.23 / 0.33 m, p95 1.7 / 1.8 m, over 3 m 0 / 0.8 % | **no** |
| z over 2 m from the ray | p50 0.08 / 0.27 / 0.31 m; p95 3.5 / 1.5 / 1.5 m; over 2 m 9.2 / 2.3 / 3.0 % | p50 0.04 / 0.15 / 0.39 m; p95 0.23 / 1.07 / 1.25 m; over 2 m 0 / 0 / 3.5 % | **no** (medians); outliers, see b |
| cost over 1 ms per frame | tap per frame's burst: p50 0.03, p95 0.53, max 4.0 ms; 3.4 % of bursts over 1 ms | p50 0.18, p95 1.34, max 3.0 ms; 8.3 % over 1 ms | **no**; this is the probe's tap, which does more work than step 1 will (see e) |
| capacity starves Earth's lights | daytime pendingPoints peak 47,886 (24 % of 196,608); at night Earth's lights got `requested` true, 5192 routes, 973 cars, `deferredTiles` 0 | Earth's lights never switched on (see f) | **no** (I-405); not measured on AK-2 |

None of the four stop rules is tripped. Steps 1-5 can go ahead, with the changes listed at the end.

Bands are distance from the car: 0-450 m, 450-1500 m and 1500-6000 m. The line is measured per 25 m along every motorway, trunk and primary path. A reference piece matches when it is within 30 m and within 20 degrees.

## a. Path shape

- **Fields.** Every path has `id`, `roadClass`, `speed` (m/s), `offset`, `spacing`, `reach`, `surface` and `points`. Each tile has `key`, `frame`, `pivot`, `paths` and `v`.
  - `pivot` is a height. AK-2 tiles have pivot about 136 m, the road's height there; on I-405 it ranges 0-97 m. Earth's placement is `p' = R p + t + c (p.z - pivot)`.
- **`offset` is 0.00 on every path sampled**, at both places and in every class.
- **The offset finding (from Earth's code).** Raw points are the line itself. Earth adds `offset` only when it prepares a route for drawing: `distanttraffic.prepare` shifts the points right of travel. Step 1 must therefore not "remove the offset". Since offset is 0 here, the raw line and Earth's drawn line are the same in every number below.
- **Spacing by class (m):**
  - motorway 55, trunk 65, primary 50, secondary 70, tertiary 100;
  - residential 220 or 1600, service 500 or 1600, track 3000, unclassified 300 or 1600.
- **Reach:** 10000 m for motorway to tertiary; 6000 m for minor roads.
- **Surface:** paved, gravel or dirt.
- **One path or one per direction.**
  - A two-way road comes as **two paths, one per direction**. Their ids end in `:g0c0:1` and `:g0c0:-1`.
  - Each such path already sits 1-1.7 m right of the road's centre, with `offset` 0.
  - Reverse-direction partner gaps (path midpoints): I-405 has 690 of 888 major paths with a reverse partner within 80 m, AK-2 111 of 166. Each peaks at 3 m (122 and 13 paths); the rest spread up to 80 m.
  - A divided motorway is one path per carriageway, on the carriageway.
  - Against the game graph this shows as a signed lateral offset of p50 about ±1.0 m on I-405.
- **Ids across tiles.**
  - A piece never continues under the same id: 0 of 801 path ends joins a start with its own id.
  - Pieces join end-to-start within 2 m under a new id: 518 of 801 ends on I-405, 125 of 142 on AK-2.
  - The same id appears in several tiles: 804 of 5160 ids on I-405, 461 of 2252 on AK-2. Earth keeps one copy.
  - 9 (I-405) and 12 (AK-2) ids have a different point count in different tiles.
- **Near/far ring.**
  - I-405 had 27 far tiles (52 near). 435 ids appear in both near and far tiles, and 35 end-to-start joins cross from near to far.
  - Ends with no start within 2 m: 337 of 801. Their gap to the nearest piece in the other ring is spread over 0-200 m.
  - AK-2 got no far tiles in about 3 minutes.

## b. Height

z here is the skeleton point z, put into the game by Earth's own geodesy. A per-tile affine map was used; its error against the exact conversion was 0.000 m.

| | I-405 0-450 / 450-1500 / 1500-6000 m | AK-2 |
|---|---|---|
| vs a ray from 20 m above the point: p50, p95, share over 2 m | 0.08 / 0.27 / 0.31 m; 3.5 / 1.5 / 1.5 m; 9.2 / 2.3 / 3.0 % | 0.04 / 0.15 / 0.39 m; 0.23 / 1.07 / 1.25 m; 0 / 0 / 3.5 % |
| vs `ground.zShown` on the matched carriageway (I-405 pack) | 0.33 / 0.17 / 0.68 m; 3.3 / 4.3 / 6.2 m; 10.9 / 7.4 / 19.5 % | no mod corridor (map fallback never built) |
| vs the game graph node z (getMap, 0-450 m) | p50 0.17 m, p95 1.8 m | p50 0.04 m, p95 0.15 m |

- The I-405 outliers (up to 9.4 m vs the ray) come from interchanges. There a ray from 20 m above can hit another deck.
- `zShown` is further off than the ray in every band. This is mostly the far profile and the far guess (19.5 % in the far band).
- The skeleton z can be trusted where a ray agrees, as step 5 already plans.

## c. Line

Lateral distance per 25 m: p50 / p95 / share over 3 m.

| reference | I-405 0-450 | I-405 450-1500 | I-405 1500-6000 | AK-2 0-450 | AK-2 450-1500 |
|---|---|---|---|---|---|
| `map.getMap()` edges | 0.99 / 1.67 / 1.7 % (n 351) | 1.37 / 19.6 / 25 % (n 20, edge of the clipped graph) | none | 0.23 / 1.75 / 0 % (n 126) | 0.05 / 0.37 / 2.6 % (n 38) |
| Earth's server graph | 1.00 / 1.66 / 1.1 % (n 359) | 1.44 / 1.75 / 1.6 % (n 579) | 1.65 / 1.75 / 5.9 % (n 17) | 0.23 / 1.74 / 0 % (n 152) | 0.33 / 1.83 / 0.8 % (n 258) |
| mod carriageway lines (I-405 pack, same direction) | 16.1 / 27.5 / 55 % (n 101) | 0.63 / 25.4 / 39 % (n 285) | 0.60 / 23.7 / 40 % (n 1178) | none | none |

- The roughly 1 m against the game graph is the per-direction placement described in a (half the 3 m pair gap). It is not an error.
- The mod line row is not a clean comparison. A match is any major skeleton piece within 30 m running the same way, so ramps and parallel primaries are matched as well. Where the pieces are the same road, the p50 is 0.6 m.
- The pack lines have no heights: `dzLine` against them is 38 m in the far band.

## d. The near join and the heading check

- **Heading convention** (`reach_probe.lua:79`: east = sin, north = cos) is right.
  - vs Earth's velocity: 0-5 degrees while driving straight. Outliers of 87 and 122 degrees occurred at 2-9 m/s in turns.
  - vs the car's game direction vector: 0.0 in every sample.
- **The skeleton reaches the car.**
  - On I-405, every 0-450 m skeleton sample matches the server graph (359 of 359).
  - The nearest skeleton vertex to the car was 1.4-37 m on I-405 and 0.7-33 m on AK-2. This is vertex distance only; points are tens of metres apart.
  - So the AK-2 reach probe's "no match within 25 m" was not caused by routes starting about 350 m out.
- **getMap trace end to the nearest skeleton vertex:** 0.9-27 m on I-405 (mostly 1.5 m). On AK-2 it was 0-31 m; the traces there were only 19-295 m long.

## e. Cost

- **`msg.data` always arrives already parsed.** I-405: 154 of 154 tiles; AK-2: 65 of 65. `msg.path` alone was never seen, and the tap read no files (`reads` 0).
  - So "parsing on" and "parsing off" are the same thing.
  - Plan draft 2's suspicion is wrong: the probe never read a tile's JSON a second time. reach_probe read only when `msg.data` was missing.
- **Earth's own `onMessage`:** mean 0.02-0.05 ms, max 0.31 ms per tile.
- **Our tap:** mean 0.15 ms (I-405) and 0.30 ms (AK-2) per tile; max 3.9 ms. Per frame's burst: p95 0.53 / 1.34 ms.
  - The tap counts histograms over every path of every class, which is probe overhead. Step 1 keeps references to major paths only.
- **Earth's lights at night (I-405), `tv.status`:** meanMs 0.74-1.39 ms, maxMs 9.2 ms. That is Earth's own prepare and draw for 5192 routes, not ours.
- **Frame time (perf.jsonl, p50 / p95):**
  - I-405: 25.6 / 34.8 ms after the request, 21.3 / 30.6 ms at night.
  - AK-2: 18.0 / 33.5 ms and 15.3 / 26.0 ms.
  - Frame time cannot be split out by phase: the car speed and the scene change between phases.
- **Probe sample analysis:** 13-86 ms per sample. This is not part of the tap.

## f. Capacity

- **I-405 by day:** 80 tiles in about 110 s. pendingPoints rose 4.8k, 11.4k, 17.8k, 21.6k, 25.2k, 29.0k, 32.9k, 39.4k, 43.8k, 47.4k, 47.9k. Nothing drains it by day: Earth's update returns early while its own `requested` is false.
- **I-405 at night:** clock 21.5, Earth's lights forced on in memory (`setEnabled`, `setWithoutTraffic`). Within 5 s Earth had `requested` true, `isNight` true, and was preparing the queue.
  - pendingPoints went 47.9k → 27.1k → 0, and points to 39,655.
  - Routes 5192, cars 363 → 973, `deferredTiles` 0 throughout.
  - **Earth's lights were not starved.**
- **AK-2 at night:** `requested` stayed false with lights enabled and `withoutTraffic` on. `isNight` read nil: `beamngEarth/nightlights` was not in package.loaded there.
  - So Earth's lights never asked at AK-2, and f and g could not be measured there.
  - pendingPoints peaked at 28,352.

## g. Requests

- **Senders seen:** our probe (`[C]` = pcall), and Earth's `trafficvisuals.lua:407` once, at dusk on I-405, with `enabled=true, reset=true`. That send came while our request was already active.
- **Every reset makes the server send every held tile again.**
  - After Earth's dusk reset on I-405, 74 duplicate tiles had arrived after 30 s (about 2.5 a second, still going). Earth's `store:tile` takes a duplicate cheaply.
  - After our second reset on AK-2 there were 17 duplicates.
  - No tile was dropped. Earth's routes and cars stayed the same after our second reset (I-405: 5192 / 973).
- **Our reset did not reset Earth's lights.** It did cost one resend of everything already held.
- **On stop:** Earth's lights were still asking (I-405), so the probe did not send `enabled=false`. Restoring the setting lets Earth turn its own request off. Both wraps were restored (`restored` true on both runs).

## AK-2 start: why the game graph gave only 0.1 km

Evidence is in `tests/lua/fixtures/earthroads/ak2_shortgraph.json`, made by `tools/harness/shortgraph_probe.lua`. It replays corridorLoad's `walk()` read-only.

Earth puts the car at 64.8205, -147.6941 facing **191 degrees**. The road there runs east-west and is a **one-way carriageway**: link `ne77c3ee0c724` → `ne19db01e2926`, eastbound, lanes `++`, 24.6 m/s.

1. `buildHere` picks the travel direction from the sign of the car's direction dotted with the edge. The car is almost perpendicular to the road, so it picks westbound, against the one-way link.
2. The forward walk goes about 60 m to `ne77c3ee0c724`. Its only neighbour is "against one-way" (dot 0.999).
3. The backward walk goes about 60 m to `ne19db01e2926` and stops the same way.
4. Both walks are about 60 m, under `MAP_MIN_M` 300, so it reads "road graph only 60 m long" every 3 s.

So the cause is the start direction: walk() never checks the start link's own one-way direction. Earth's server graph continues at both stop nodes (2 edges each), so this is not a clip edge.

- In the reach runs the corridor appeared after 72-110 s, probably once the car had turned. In the first try today it never did (300 s).
- The same run logged a separate mod error 5 times: `corridorLoad.lua:246: attempt to index local 'pn' (a nil value)`. A neighbour from the reverse index is not in `m.nodes`. It was logged, not fixed.

## What changes in steps 1-5

1. **Step 1, read:**
   - Use `msg.data`; it always arrives already parsed. No file reads and no "calm moment" are needed.
   - Do not remove `offset`. Points are the line, and `offset` is 0 in practice.
   - Keep `pivot`; it is the z of the placement.
2. **Step 1, requests:**
   - Every `reset` makes the server send every held tile again.
   - Send `reset` only on the first request of a session, never while Earth's lights ask, and never on a re-assert.
   - Earth's own dusk request carries `reset=true` while ours is active, so expect a resend burst at dusk.
3. **Step 1, cap:** by day pendingPoints grows about 400 points a second while driving (I-405) and nothing drains it. Stopping the request when it is not needed matters more than our own 60k cap.
4. **Step 2, chaining:**
   - "Continue the same path id" never happens, so chain by geometry: end-to-start within 2 m works for most joins.
   - Directions are paired ids (`:1` / `:-1` on the same uuid). Use that pairing for the opposite direction before the 120 m search.
   - Two-way roads are two lines about 3 m apart, not a centreline.
5. **Step 2, near join:** the skeleton reaches the car on both roads, so the planned "explicit bridge" is short (metres, not 350 m).
6. **Step 3:** fix the AK-2 start direction in `buildHere` first. Use the start link's `inNode`/`outNode` when it is one-way. Otherwise the 0.1 km start remains on one-way roads where Earth spawns the car sideways. The `pn` nil error at corridorLoad.lua:246 also needs a guard.
7. **Step 5, heights:** skeleton z only where the ray agrees. 2-9 % of samples are more than 2 m off, at interchanges.
8. **Open:** why Earth's lights did not switch on at AK-2 night (nightlights not loaded). Re-check f and g on a second no-data road before relying on them.

## Fixtures

All in `tests/lua/fixtures/earthroads/`:

- `i405.json`: 20 tiles (12 near, 8 far, major paths only) and the server graph within 600 m.
- `ak2.json`: the same for AK-2 (near tiles only).
- `ak2_shortgraph.json`: the start evidence above.
