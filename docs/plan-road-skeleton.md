# Plan: Earth's road skeleton in hwTraffic

Draft 3, 2026-12-06.

- Draft 1 had a contrarian pass (15 findings, all taken).
- Draft 2 added step 0, which is now done.
- Draft 3:
  - folds in the step 0 results;
  - moves the skeleton into the shared module `earthroads.lua` (see "Where the code lives");
  - rewrites the old steps 1-2 as that module's Stage 2.
  - It had its own contrarian pass (see the end).

No skeleton code yet.

Owner rules apply:

- A failing test first for each step.
- A contrarian pass on each step's code.
- Lanes come live from Earth's data, never from per-corridor data fixes.
- The player never touches a model car, and models never vanish.
- Never draw a car past Earth's loaded ground (owner 2026-12-03).

## Where the code lives

One module: `mod/lua/ge/extensions/hwTraffic/earthroads.lua`. It is built in stages; a separate session builds Stage 1.

| Stage | What | Who |
|---|---|---|
| 1 | A `map.getMap()`-style map from Earth's server graph (`beamngEarth/navgraph`), plus a grid `findClosestRoad` | other session |
| 2 | The route store (Earth's distant-traffic tiles) and chains built on it: the old steps 1 and 2 of this plan | this plan |

Steps 3-5 below consume Stage 1 and Stage 2. Stage 2 adds to the module and does not change Stage 1's API. Where Stage 2 needs "the end of the near road", it takes it from Stage 1's map (or from `map.getMap()` until Stage 1 lands).

## Step 0: measure (done)

Done 2026-12-06 on `claude/skeleton-step0`: see [skeleton-step0-results.md](skeleton-step0-results.md). No stop rule tripped.

Fixtures: `tests/lua/fixtures/earthroads/i405.json` (12 near and 8 far tiles) and `ak2.json` (12 near tiles). Each has major paths only, the server graph within 600 m and the car's `pose`.

## What the skeleton is (corrected by step 0)

Earth's server sends "distant traffic" route tiles to `beamngEarth/trafficvisuals.onMessage`:

- Message types: `traffic_tile` / `traffic_far_tile`, plus `traffic_drop` / `traffic_far_drop`.
  - Earth keys far tiles as `key .. ':far'`. A near tile and a far tile with the same key are different tiles.
- **`msg.data` always arrives already parsed** (154 of 154 and 65 of 65 tiles). No file is read.
  - Earth itself would read `msg.path` only when `data` is missing. We do the same: without `data`, skip the tile and count it.
- Tile: `key`, `frame` = {lat, lon}, `pivot`, `paths`, `v`. Earth ignores a tile whose `data.key ~= msg.key`.
- Path: `id`, `roadClass`, `speed` (m/s), `offset`, `spacing`, `reach`, `surface`, `points`.
- **Points are the line.**
  - `offset` was 0 on every sampled path.
  - Earth shifts points by `offset` only when it prepares a route for drawing.
  - So nothing is removed. If a non-zero `offset` ever appears, Stage 2 stores it and counts it, and leaves the points as they are.
- **`pivot` is the placement height.**
  - Earth places a point as `p' = R p + t + c (p.z - pivot)`.
  - One affine map per (frame, pivot), built from four exact conversions (east, north and up), was exact to 0.000 m (results b).
  - z is the raw road height; Earth adds `LIGHT_HEIGHT_M` 0.65 only to drawn lights.
- **Two-way roads come as two paths, one per direction.**
  - Their ids end `:1` and `:-1` on the same stem (for example `<uuid>:g0c0:1` / `<uuid>:g0c0:-1`).
  - They lie about 3 m apart, each about 1-1.7 m right of the centre.
  - A divided motorway is one path per carriageway.
- **Ids never continue across pieces.**
  - 0 of 801 ends joins a start with its own id.
  - Pieces join end-to-start within 2 m under a new id (65 % of ends on I-405, 88 % on AK-2).
  - The same id can appear in several tiles. Earth keeps one copy, and 9-12 ids had different point counts between copies.
- **Near/far ring.**
  - About 42 % of I-405 ends had no start within 2 m. Their gap to the other ring spread over 0-200 m.
  - AK-2 got no far tiles in 3 minutes.
- Spacing: 50-65 m on major roads. Reach: 10 km for major roads.
- **Requests.**
  - `net.send({type='traffic_visuals', enabled=..., reset=...})` sets one flag per connection. Earth's lights and we share it.
  - Every `reset` makes the server send every held tile again: 74 duplicates in 30 s after Earth's dusk reset.
  - Earth's lights send `enabled=true, reset=<first time>` at dusk and `enabled=false` at dawn (`trafficvisuals.lua` update, about line 407). They send `reset=true` again when their capacity retry fires (`resendDue`).
  - Earth's `M.reset()` (new session) sends `enabled=false` if it was asking.
- **Earth's daytime queue.**
  - By day Earth still admits every tile into `pendingPoints`, which grew about 400 points/s while driving (I-405 peak 47,886).
  - Nothing drains it until Earth's lights ask (`update` returns early while Earth's own `requested` is false).
  - At night Earth drained 47.9k to 0 with `deferredTiles` 0, so Earth was not starved at I-405 levels.
  - Earth's cap is 196,608 points (points + pending).
- **Quality.**
  - Line vs Earth's server graph: p50 0.2-1.4 m, p95 under 1.9 m.
  - z vs rays: p50 under 0.4 m. 2-9 % of samples are over 2 m, at interchanges, where a ray hits another deck.
- **Reach.**
  - The skeleton reaches the car: every 0-450 m sample matched the server graph.
  - The nearest vertex was 0.7-37 m away (vertices are 50-65 m apart).
- **Cost.**
  - Earth's `onMessage`: 0.02-0.05 ms per tile.
  - The probe tap: 0.15-0.30 ms per tile. It did histogram work that Stage 2 does not do.

Today the mod has Earth geometry only from `map.getMap()`, clipped to a few hundred metres. A map-fallback corridor ends where that graph ends: `followMap` rebuilds `MAP_END_M` 250 m before the end (`main.lua:165`, :361). A rebase drops it (`main.lua:1316-1319`). Far cars ride our own line.

## Goal (owner, 2026-12-06)

1. Roads with no data get a long corridor on Earth's real road, out to about 6 km.
2. Lanes on the skeleton:
   - Roads in our data: our lane data placed on the skeleton.
   - Roads without data: lanes implied from what the game shows near the player.
3. Far cars on Earth's line, at Earth's height where Earth has ground.

Decided once: **geometry comes from the skeleton; lanes come from lanefix, then our data, then implied lanes.** Near the player, the live `map.getMap()` lanes (`lanefix`, 450 m) stay the source.

## Stage 2 of `earthroads.lua`: the route store and chains (old steps 1-2)

### Toggle and knobs

- Toggle `config.t.earthRoutes`, default `false` until step 3 passes.
  - It is separate from any Stage 1 toggle. With it off, nothing is wrapped and nothing is sent.
  - Debug-toggle table, like `earthLights` (`config.lua:338`).
- Module constants (tests may change them):

| knob | value | meaning |
|---|---|---|
| `ROUTE_CLASSES` | motorway, trunk, primary | paths kept |
| `ROUTE_CAP_PTS` | 60000 | our own point cap |
| `ROUTE_CELL_M` | 200 | grid cell for piece lookups |
| `EARTH_QUEUE_STOP` / `EARTH_QUEUE_GO` | 0.6 / 0.4 | pause our daytime ask above 0.6 of Earth's caps; resume below 0.4 (see Requests) |
| `STOP_AFTER_S` | 30 | `need` must be false this long before we stop asking (no flapping) |
| `SEND_GAP_S` | 2 | at most one `traffic_visuals` send per 2 s from us |
| `CONVERT_MS` | 0.5 | per-update budget for converting tiles to game coordinates |
| `JOIN_M` | 3 | end-to-start join (copies of one id differ by up to 2 m at their ends) |
| `JOIN_SEARCH_M`, `JOIN_DEG` | 25, 30 | join to a start, or into the middle of a piece, when nothing is within `JOIN_M` |
| `GAP_BRIDGE_M` | 150 | a gap of 25-150 m is bridged straight to the best aligned start ahead (bearing within 30°, lateral under 15 m); a longer gap, or none aligned, ends the chain as `unbuilt` |
| `PAIR_SEARCH_M` | 120 | opposite-direction search when the id stem has no partner |
| `CHAIN_MAX_M` | 6500 | chain length cap |

### API (added to `earthroads.lua`)

- `M.routesUpdate(ctx)` is called about once a second from `main.lua` update, next to `earthlights.update`, inside `pcall`.
  - `ctx = { on = config.t.earthRoutes, need = bool, off = bool, player = {x, y} }`.
  - It installs or removes the tap, runs the request bookkeeping, enforces the cap and converts tiles within `CONVERT_MS`.
- `M.routesRebased()`: from `main.onBeamNGEarthRebased`, next to `earthlights.rebased()`. It clears the frame maps, the game-coordinate copies and the grid. It keeps the tiles.
- `M.routesUnload()`: when the mod or the toggle goes off. It restores the wraps and stops our ask (see the request rules). It keeps the store.
  - The store is cleared only on a session change or a level change. Tiles thrown away are not sent again without `reset`.
- `M.piecesNear(x, y, r)`: pieces with game coordinates near a game point, from the grid. It reads only tiles already converted.
- `M.chainFrom(x, y, hx, hy, opts)`: one carriageway chain from a game point and heading.
  - It returns a copy: `{ xs, ys, zs, ss, n, length, ids = {per vertex}, src = {per vertex: tile key, piece, index}, cls, speed, ends = 'unbuilt' | 'cap' | 'none' }`.
  - `src` lets step 3 place the copy again after a rebase even when the tile was dropped meanwhile: the copy also keeps each piece's frame and pivot.
  - Its line arrays are compatible with `geo.polyline`.
- `M.opposite(chain)`: the chain for the other direction (rules below), also a copy.
- `M.routesSummary()`: tiles, near and far tiles, pieces, points, duplicates, drops, cap drops, skipped (no data), errors, Earth `requested`, whether we ask, sends, and the time since the last tile. Used by the debug UI and `diag`.

Step 2 consumers (step 3) hold only the copies that `chainFrom` / `opposite` return. A tile drop never pulls a line out from under a built carriageway.

### Data

- `tiles[key]`, where key is Earth's key, with `:far` for far tiles:
  - `{ wire, far, frame = {lat, lon}, pivot, v, at, pts, pieces }`.
  - Each piece is `{ id, stem, dir, cls, speed, offset, points }`. `points` is a reference to the array in `msg.data` (no copy, no conversion in the tap).
  - `dir` is +1 for an id ending `:1`, -1 for `:-1`, else 0. `stem` is the id without that suffix.
- `byId[id] = { key, ... }`: every tile that carries the id.
  - Copies can differ (9-12 ids had different point counts; their ends lie 1.6-2.0 m apart).
  - Chains join against every copy and use the longest one. A piece counts once in a chain, whichever copy is used.
  - A drop removes only that tile's copy.
- `frames['lat,lon,pivot']` holds the affine map `{o, e, n, u}`, made the way `skeleton_probe.lua` does it:
  - Use `geodesy.newAnchor(frame):worldToGeodetic` then `world.toGame`, at (0,0,pivot), (1000,0,pivot), (0,1000,pivot) and (0,0,pivot+50).
  - Then `game = o + e x + n y + u (z - pivot)`.
  - This differs from `earthlights` `frameMap`, which maps x and y only, at h = 0. Here z matters.
  - A failed map (for example mid-rebase) is not cached. It is tried again next update.
  - The cache is also keyed on the current game anchor (`pose.anchorLat/Lon`), as the probe does (`skeleton_probe.lua:303-304`), so a missed rebase hook cannot leave stale maps.
- `game[key]`: per tile, per piece, `xs, ys, zs` (and `ss`) in game coordinates. Filled lazily within `CONVERT_MS`; cleared on rebase.
- `grid[cell]`: the pieces whose converted vertices touch the cell, plus their ends. Built as tiles are converted and cleared on rebase.
- Totals: `points` (major points kept), counts for the summary.

### The tap

- Wrap `trafficvisuals.onMessage` on `beamngEarth_core._trafficvisuals` first. Earth's core calls that captured table (core.lua:1668, captured at :4043). Fall back to `package.loaded['beamngEarth/trafficvisuals']`, and log once when the two differ.
- Also wrap `trafficvisuals.session` (pass-through). A new session id clears our store, because Earth resets its own store and the server's `sent` set is new. Any `session()` call also counts as "Earth may have turned the stream off" (see Requests).
- Also wrap `beamngEarth/net.send` (pass-through, same takeover pattern). We see every `traffic_visuals` send, ours and Earth's.
- Install the tap as soon as the toggle is on, before we ever ask, so we see the tiles Earth's own lights ask for too.
- The wrapper:
  1. runs our part in `pcall`;
  2. then always calls Earth's original with the **same** `msg` and returns its results.
  - We never change `msg` and never consume it. An error in our part is counted, not raised.
- Reload and takeover follow `earthlights`:
  - The original is kept on the table as `__hwTrafficOnMessage`.
  - A reloaded copy of the mod takes it over.
  - A reloaded Earth module is wrapped again.
  - `routesUnload` restores it.
- Our part:
  - Drop message: remove the tile and its `byId` claims, grid entries and game copy.
  - Tile message: when `data` is a table with `paths` and `frame` and `data.key == msg.key`, keep the `ROUTE_CLASSES` paths with 2 or more points. The tile replaces any older copy with the same key; a resend counts as a duplicate.
  - No per-point work in the tap. The target is under 0.1 ms per tile.

### Requests

The server has one `enabled` flag per connection, which Earth's lights and we share. Rules:

- **We never send `reset`.**
- `want = on and need and capable and not off`, held for `STOP_AFTER_S` after `need` goes false. `capable` is Earth's `status().capable`.
- `earth` is Earth's own `status().requested == true`, read every update.

- `serverOn` is our belief about the server's flag. It is set from **every** `traffic_visuals` send seen by the `net.send` wrap (ours or Earth's), and cleared by any `session()` call (the server sets `traffic_on=False` on every hello, earthd.py:8910).
  - Earth's own state is not enough. After `session()` Earth's `requested` is nil, and its next update sends `enabled=false` (nil ~= false, trafficvisuals.lua:57-60, :406-407) with no true-to-false step to watch.

| want | earth | serverOn | do |
|---|---|---|---|
| yes | no | no | send `{enabled=true}` (re-assert after Earth's dawn `enabled=false`, a hello or a session) |
| yes | no | yes | nothing |
| yes | yes | (yes) | nothing: Earth's request covers us |
| no | no | yes, and we sent the last `enabled=true` | send `{enabled=false}` |
| no | yes | (yes) | nothing: Earth still asks |
| no | no | yes, Earth sent it | nothing: Earth's own flag, Earth turns it off itself |

- At most one send per `SEND_GAP_S`.
- `EARTH_QUEUE_STOP` / `EARTH_QUEUE_GO`, by day (`earth` false):
  - Pause our ask (`want` false) when Earth's `(points + pendingPoints) / 196,608` or `tiles / 384` passes 0.6, or when `deferredTiles > 0`. Earth's tile cap is distanttraffic.lua:190, :223.
  - Resume below 0.4.
  - By day nothing drains Earth's queue, so once paused we usually stay paused until dusk drains it. The tiles we already hold stay usable. This is accepted: Earth's lights come first.
- `need`: `on`, and the player is on a fast road with no data. That means `S.cor.auto == 'map'`, or the `fastRoadHere` test (as main.lua's map fallback uses it) passes.
  - It is not "the fallback is looking". `mapFallback` runs on every road with no data, city streets included (main.lua:239-240), so that would ask all day.
- Known gap: after Earth's dawn `enabled=false` the server is off until our next update (up to about 1 s). With `enabled=false` the server keeps its `sent` set (earthd.py:8824-8828), so we lose nothing; it just sends new tiles once we re-assert.

**"Never reset" and the server's `sent` set (owner decision).** Only `reset` clears the server's record of what it sent (earthd.py:8824-8828). Without `reset`, a tile is never sent again while the connection lives, unless the server drops it first. That covers:

- tiles sent before our tap was installed (for example Earth's lights asked the night before, with the toggle still off);
- tiles we threw away (cap, toggle off).

On a fresh connection a first ask without `reset` works (`sent` starts empty). Plan:

- Install the tap whenever BeamNG.Earth is loaded and the toggle is on.
- Keep the store when the toggle goes off: `routesUnload` stops asking and unwraps, but clears only on a session or level change.
- Never send `reset`.
- If the in-game check shows holes from this (the store is empty or thin while Earth holds tiles), the owner decides between:
  - one `reset` while our store is empty and Earth's lights do not ask (Earth ignores keys it already holds, distanttraffic.lua:222; the cost is one resend burst);
  - or living with it.

### Cap

- Our cap: `ROUTE_CAP_PTS` 60,000 major points.
- Over the cap, drop whole tiles furthest from the player first. Distance is measured in lat/lon from the tile frame to the player's pose (no frame map needed).
- The tile being added is never dropped.
- A tile we drop is not sent again until the server drops it and sends it again (its `sent` set says we hold it). Dropping the furthest tiles keeps that loss where it matters least.
- Count cap drops in `routesSummary`. A cap drop of a tile within 2 km of the player is logged as a warning.
- Earth's capacity matters more than ours. Stopping our ask when it is not needed, plus `EARTH_QUEUE_STOP`, is what protects it.

### Chains

- **Start:** the piece nearest the given game point (within `JOIN_SEARCH_M`) whose line there is within `JOIN_DEG` of the given heading **or of its reverse**.
  - A piece whose direction is the reverse is used only through `opposite`.
  - The caller's heading picks the direction, not the other way round. On AK-2 the car spawned at 342° beside a road running 103° (step 0, issue #123).
  - In step 3 the point is the end of the Stage 1 / `getMap` carriageway, whose direction is already settled.
  - The skeleton reaches the car, so the near join is a straight blend over metres, not a 350 m bridge.
- **Next piece**, in this order:
  1. Starts within `JOIN_M` of the current end, any id, any copy.
  2. A point in the middle of another piece within `JOIN_M`, running the same way within `JOIN_DEG`: a merge. Continue on that piece from that point.
  3. Starts within `JOIN_SEARCH_M` and `JOIN_DEG`.
  4. A straight bridge over a gap up to `GAP_BRIDGE_M` to the best aligned start ahead.
  - Measured near the I-405 car (1.5 km, 111 ends):

    | how the end joins | ends |
    |---|---|
    | a start within 2 m | 61 |
    | the middle of another piece | 12 |
    | nearest start 2-25 m away | 20 |
    | nothing within 25 m | 18 |

    So rules 2-4 carry real weight, not only ring edges.
  - Among several candidates, take the smallest bearing change. Among those, take the same class or better.
  - Nothing found: the chain ends as `unbuilt`, as today.
  - Open: whether Earth sends link classes (`motorway_link` and so on). The fixtures kept only motorway, trunk and primary (`skeleton_probe.lua:36`). A redump with every class within 1.5 km of the car settles it before Stage 2 code. A missing link class can explain some of the 18 unjoined ends.
- **Never back-track:** no piece twice; each piece must move the end further from the start; no bearing change over 90 degrees at a join.
- A duplicate id from another tile counts as the same piece.
- Stop at `CHAIN_MAX_M` (`cap`).
- **Opposite:**
  1. Piece by piece, the same stem with the other `dir`. A `:-1` exists only on two-way roads: 54 of 496 ids on I-405, 17 of 143 on AK-2.
  2. Else the nearest reverse-bearing piece within `PAIR_SEARCH_M` (the `usdata.opposite` rule). This covers divided roads.
  3. Else nothing: the caller decides.
  - A `:1` suffix does **not** mean two-way: one-way carriageways also end in `:1`.
  - One-way is decided from geometry (no reverse piece within `PAIR_SEARCH_M`) or from Stage 1's server graph (the link's one-way flag). It is never decided from `dir`.
  - Reversing the line is never the fallback.

### Tests (offline, written first; each fails while Stage 2 is missing)

Fixtures: `i405.json` and `ak2.json`. The game frame is an Earth anchor at the fixture's `pose.anchorLat/Lon`; `beamngEarth_api.toGame` uses `geodesy:geodeticToWorld`, as in `test_earthlights.lua`. Fakes:

- `beamngEarth/trafficvisuals`: `onMessage` records calls; `status()` returns a settable `{capable, requested, points, pendingPoints}`.
- `beamngEarth/net`: `send` records messages.

Tests:

1. **Parse:**
   - tile count and major piece count match the fixture;
   - minor classes, paths with fewer than 2 points and `data.key ~= msg.key` are skipped;
   - a tile without `data` is skipped and counted;
   - `stem`/`dir` from `:1` / `:-1`.
2. **Pass-through:**
   - Earth's original gets the same `msg` object, unchanged, for tiles, drops, garbage and a message that makes our part throw;
   - results are returned.
3. **Game mapping:**
   - Tile origin at `pivot` maps to the fixture's `affine` field within 0.5 m. The dump rounded `frame` to 5 decimals, about 0.75 m of longitude, and measured 0.17-0.37 m off.
   - A point 2.4 km out, mapped by the affine map, matches the exact `worldToGeodetic` + `toGame` within 0.01 m (measured 0.0006 m).
   - z follows `p.z - pivot`.
4. **Rebase:** a new game anchor, then `routesRebased`. Tiles and counts are the same; the game coordinates move by the anchor shift; the old frame maps are not used.
5. **Drop:** the tile and its grid entries go; a chain built before the drop is unchanged (it is a copy); `byId` is freed.
6. **Duplicates:** the same id in two tiles is stored once. A resent tile replaces the old one and counts as a duplicate, not as new points.
7. **Requests**, across a scripted sequence, with no message ever having `reset`:
   - asks once when wanted;
   - silent while Earth asks;
   - re-asserts after Earth's dawn `enabled=false` (seen through the `net.send` wrap);
   - re-asserts after `session()` with the same id, followed by Earth's nil-to-false `enabled=false`;
   - stops after `STOP_AFTER_S` (and never while Earth asks);
   - `SEND_GAP_S` holds;
   - `EARTH_QUEUE_STOP` pauses and `EARTH_QUEUE_GO` resumes;
   - `deferredTiles > 0` pauses;
   - a new session id clears the store.
8. **Cap:** with `ROUTE_CAP_PTS` lowered, the furthest tiles go first, the newest tile stays, and points stay at or under the cap.
9. **Chains (i405, ak2):**
   - From a chosen point on the main road (not the pose: on I-405 the pose's piece has no start within 25 m of its end, and on AK-2 the car faces 342° beside a 103° road), the chain makes at least 3 joins.
   - It never repeats a piece, and the end moves away at every join.
   - On AK-2 from the pose, the start piece is the one 3.6 m away, in the direction its own heading is nearest to.
   - No ring-crossing assert: the fixtures hold no near/far join (far pieces start at 4464 m or more, near pieces end by 4079 m). A redump with whole rings would add one.
10. **Chain edge cases (synthetic):**
    - a fork picks the straighter branch;
    - a merge into the middle of a piece continues on it;
    - a 20 m gap joins;
    - a 100 m aligned gap is bridged;
    - a 160 m gap ends `unbuilt`;
    - a U-turn piece is not taken;
    - two copies of one id with ends 2 m apart both join.
11. **Opposite:**
    - every `:1` piece whose `:-1` stem partner is in the fixture pairs with it;
    - a divided motorway pairs by search within 120 m;
    - a `:1` piece with no reverse piece within 120 m returns nil (one-way by geometry).
    - The pairing share is reported, not asserted at 80 % (22-24 % of ids have a stem partner).
12. **Off:**
    - With `earthRoutes` false nothing is wrapped and nothing is sent.
    - `routesUnload` restores `onMessage`, `session` and `net.send`. It sends `enabled=false` only when we sent the last `enabled=true` and Earth does not ask. It keeps the store.
13. **Tap target:** with `beamngEarth_core._trafficvisuals` and `package.loaded` set to different tables, the core's table is wrapped.

Other changes:

- `tools/harness/pick.py`: Stage 1 adds `earthroads.lua`; Stage 2 adds no file.
- `.luacheckrc`: no new globals expected (Earth modules come through `package.loaded`).

### In-game check (Stage 2, owner or harness, AK-2 and I-405, by day and at dusk)

1. With the toggle on:
   - tiles arrive after our first request **without reset**;
   - `routesSummary` shows tiles and pieces;
   - the tap's p95 is under 0.1 ms per tile.
   - If no tile arrives without `reset`, stop and ask the owner: the only fallback is one `reset` while Earth does not ask and we hold no tiles.
2. A chain from the car's road over 3 km ahead on I-405, drawn in the debug map.
3. At dusk:
   - Earth's lights get `requested` true and draw;
   - we send nothing while they ask;
   - `deferredTiles` stays 0.
4. At dawn: we re-assert within about 1 s, and tiles keep coming.
5. After a rebase, the chain lies on the road again with no new tiles needed.
6. Toggle off: no wrap and no sends. Earth's `pendingPoints` stops growing by day.

## Step 3: long corridors on roads with no data (the main win)

Uses Stage 1 (near map) and Stage 2 (chains).

- `buildHere` still starts the corridor.
  - The AK-2 start-direction bug is issue #123 (`fix/issue-123-ak2-short-trace`). The `pn` nil error at `corridorLoad.lua:246` is on the same branch or open PR #122.
  - Step 3 does not touch `corridorLoad.buildHere`/`walk` or `fastRoadHere` until those land.
- `followMap` extends from the chain instead of rebuilding at `MAP_END_M`.
- On rebase, re-place the estimated corridor from the chain (lat/lon tiles survive) instead of `unloadCorridor` (`main.lua:1316-1319`).
- Speed: the chain `speed` replaces the 100 km/h default (`corridorLoad.lua:238`, :274).
- `worldDemand` class: use the chain `roadClass`. This changes traffic volume (AADT), so it gets its own test.
- `fastRoadHere` still decides whether we put traffic on the road at all.
- `need` becomes "a map corridor needs the skeleton".

Tests (in game, AK-2 and I-405, game AI driving):

- Corridor over 3 km ahead.
- Under 1 rebuild per km.
- Car speed over 15 m/s in the samples.
- `worldDemand` class test (offline).
- Each fails on the old build: there the corridor is 416-849 m and the car stops.

## Step 4: lanes on the skeleton (owner, 2026-12-06)

Every chained piece gets a lane count and width from the first source that has one:

1. Live game lanes: `lanefix` / `map.getMap()`, within its 450 m window.
   - This covers every chained piece in the window, not only the road being driven.
2. Our data: US packs and others.
   - Match each pack carriageway to skeleton pieces by distance (under 15 m) and bearing (under 20°).
   - Copy lane count, aux lanes and lane width.
3. Implied lanes, for roads without data:
   - The last live observation on the same chain (same class, continuous, no fork taken).
   - Cached per path id for the session.
   - Changes only at a new observation or a class change.
4. Default: lanes from road width as `linkLanes` does today (`corridorLoad.lua:165-179`); else 2.

Tapers and added lanes come only from sources 1 and 2. Show the lane source per carriageway in the debug UI.

Draft 3 change: each direction is its own path, about 1-1.7 m right of the centre (not a centreline). Lanes are laid from the path's own line for that direction; the 3 m pair gap is not a road width.

Tests:

- Offline:
  - pack-to-skeleton matching with a 5-10 m offset;
  - implied lanes carried, then stopped at a fork and at a class change;
  - default from width.
- In game: extend the `lanes-*` suites past 450 m. Far cars within 0.5 m of the lane centre from their source.

## Step 5: far cars on pack corridors

- Pack corridors switch their geometry to the matched chain, with lanes from step 4.
- Where no match exists, keep our line.
- `s` (distance along the road) is preserved, so cars don't jump.
  - The switch happens only beyond `impostorNear_m`, at a calm moment.
  - Models keep their slot (no vanishing).
- Height: skeleton point z becomes a source for `ground.zShown`, but only where the far ray hit or `farGuess` is already valid, and only where it agrees with the ray within 2 m (interchange decks).
  - Never draw past Earth's loaded ground (`ground.lua` `zShown`, about :533-551, owner 2026-12-03).
  - This is for the 4-10 m height jumps, not for range.
- `earthlights`: hide Earth routes on our roads by the chain's path ids (exact). Keep the sampling (`earthlights.lua:156-184`) as the fallback for unmatched pack corridors.

Tests (in game):

- `diag-skel-i405`: far car to chain line under 1 m.
- z vs ray profile under 1 m.
- No drawn car past loaded ground.
- Slots 0 on our roads.
- No added hitches.
- Fails on the old build: the measured offset from step 0c.

## Later

- Exit and branch choice for far cars.
- The skeleton in the overnight long-session memory tests.
- Why Earth's lights never asked at AK-2 at night (`nightlights` not loaded). Re-check f and g on a second no-data road.

## Risks

- Earth may change the tile format or its request flow. Everything is behind `pcall`, with a fallback to today's behaviour, and `routesSummary` shows errors.
- Asking by day fills Earth's queue: `need` hysteresis plus `EARTH_QUEUE_STOP`.
- Implied lanes can be wrong where the game graph is wrong (I-40 ABQ, 2026-12-03). The debug UI shows the source.
- Server CPU when asking by day: checked in step 0e; no change seen.

## Order and size

| Step | What | Size |
|---|---|---|
| 0 | Measure | done |
| Stage 1 | Near map from the server graph | other session |
| Stage 2 | Route store and chains | about two days |
| 3 | Long corridors on no-data roads | half a day |
| 4 | Lanes on the skeleton | about two days |
| 5 | Far cars on pack corridors | about a day |

Each step is one PR with harness proof, then a test build before main.

## Contrarian findings on draft 1 (all taken)

1. 0.65 m is added only to drawn lights, not to points: use z as is.
2. Skeleton z must not draw cars past loaded ground.
3. Path `offset` / `pivot` / `spacing` / `reach` change the geometry: measured in step 0a. (Draft 3: `offset` is not removed; `pivot` is used.)
4. Requesting by day fills Earth's queue up to the capacity cap: request hygiene in Stage 2.
5. The probe's second JSON read may be the cost: step 0e showed no reads.
6. The skeleton may never reach the car: it does (step 0d); the near join is short.
7. Rebase should keep tiles: only the frame maps are cleared.
8. Tile drops must not pull lines from under drawn cars: chains are copies.
9. Our requests and Earth's lights' requests can fight: the request table.
10. The 5.7 km stop is the ring edge: join by geometry.
11. One geometry rule: skeleton geometry, our lanes.
12. Order: no-data roads (step 3) before pack corrections (step 5).
13. The default lane count comes from width, not class; `worldDemand` changes volume.
14. Implied lanes come from the whole `getMap` window, not only the road being driven.
15. `earthlights` hides Earth routes by path id.

## Contrarian findings on draft 3 (all taken; 2 leaves a choice to the owner)

The reviewer read the plan against the mod, Earth's client (`trafficvisuals.lua`, `distanttraffic.lua`, `core.lua`) and Earth's server (`earthd.py`), and ran the chain rules on the fixtures. Holding references to `msg.data` is safe: Earth never edits path tables, and `prepare` copies the points (distanttraffic.lua:41-82, :236-246).

1. Earth turns our ask off after every hello: `session()` sets `requested=nil`, and Earth's next update sends `enabled=false`; the server also clears `traffic_on`. Requests now follow every send through a `net.send` wrap and a `session()` wrap (`serverOn`).
2. Never sending `reset` means a tile is sent only once per connection (only `reset` clears the server's `sent` set). The tap is installed early, the store survives toggle-off, and the one-reset exception is left to the owner after the in-game check.
3. Test 9 could not pass from the pose. Tests start from a chosen point; the start uses the heading or its reverse; the ring-crossing assert is dropped.
4. Near the car many ends join into the middle of a piece or across 2-25 m and 25+ m gaps, not only ring edges. Merge joins, a bridge rule for 25-150 m and a redump with all classes (link roads) were added.
5. A `:1` suffix is not a two-way marker. One-way comes from geometry or the server graph; the test threshold comes from the data.
6. Test 3's 0.05 m was below the fixture's rounding. The tolerance is now 0.5 m for the fixture origin and 0.01 m for the affine map against the exact conversion.
7. `EARTH_QUEUE_STOP` had no way back and ignored Earth's 384-tile cap and deferred tiles. It now has a resume mark and covers tiles and `deferredTiles`.
8. Earth's core calls its captured `_trafficvisuals` table, so that one is wrapped first. A new session clears our store.
9. `need` was undefined and would have asked on city streets. It is now a fast road with no data.
10. Duplicate copies' ends lie 1.6-2.0 m apart, at the old 2 m join limit. Chains join against every copy, and `JOIN_M` is 3.
11. Chain copies held game coordinates only and could not be placed again after a rebase. They now carry their source (tile, piece, index, frame, pivot), and the frame cache is keyed on the anchor too.
