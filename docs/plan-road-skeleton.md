# Plan: Earth's road skeleton in hwTraffic

Draft 2, 2026-12-06. Draft 1 had a contrarian pass (15 findings, all taken; see the end). No code yet.

Owner rules apply:

- A failing test first for each step.
- A contrarian pass on each step's code.
- Lanes come live from Earth's data, never from per-corridor data fixes.
- The player never touches a model car, and models never vanish.

## What the skeleton is

Earth's server sends "distant traffic" route tiles:

- Message types: `traffic_tile` / `traffic_far_tile`, plus `*_drop`.
- Each tile has `key`, `frame` (lat, lon), `pivot` and `paths`.
- Each path has `{id, roadClass, speed (m/s), offset, points, ...}`.
- Points are x, y, z in tile ENU metres. z is the raw road height.
  - Earth adds `LIGHT_HEIGHT_M` 0.65 only when it draws a light (`tests/lua/beamngEarth/distanttraffic.lua:104`).
- `offset` is "metres right of its direction of travel" (:42-43), so a path may be a lane line for one direction rather than a road centreline.
- Earth caps tiles at 128 paths and 512 points per path, 8192 points per tile, and 196,608 points in total. The total counts points queued but not yet drawn (`pendingPoints`) (:228-237).

How we get it:

- Ask for tiles with `net.send({type='traffic_visuals', enabled=true, reset=true})`.
- Read them by wrapping `beamngEarth/trafficvisuals.onMessage` (`tools/harness/reach_probe.lua:25-61`).
- `earthlights` already wraps `beamngEarth/distanttraffic.slots` and has `frameMap` (ENU to game, cached per frame) (`earthlights.lua:123-151`).

AK-2 probe, 2026-12-06:

- First tile in 0.2-0.4 s; 161 tiles in 60 s; 0 drops.
- Trunk chained 6.1 km ahead in 9 pieces.
  - The chain stopped at the near/far tile-ring edge (5.7 km), not at a gap in the road.
- No match at the car: "no major route within 25 m running the car's way".
  - Earth's routes are cosmetic and start about 350 m out, so this may be by design (`earthlights.lua:4`).
- pendingPoints reached 66k with Earth drawing nothing by day, so nothing drains that queue.
- Run 1 had 50-59 ms frames after the request. The probe reads every tile's JSON a second time (`reach_probe.lua:43`), so the probe itself may be the cause.

Today:

- The mod has Earth geometry only from `map.getMap()`, clipped to a few hundred metres.
- An estimated corridor ends where that graph ends; `followMap` rebuilds 250 m before the end (`main.lua:165`, `MAP_END_M`).
- Far cars ride our own line.

## Goal (owner, 2026-12-06)

1. Roads with no data get a long corridor on Earth's real road, out to about 6 km.
2. Lanes on the skeleton:
   - Roads in our data: our lane data placed on the skeleton.
   - Roads without data: lanes implied from what the game shows near the player.
3. Far cars on Earth's line, at Earth's height where Earth has ground.

Decided once: **geometry comes from the skeleton; lanes come from lanefix, then our data, then implied lanes.** Near the player, the live `map.getMap()` lanes (`lanefix`, 450 m) stay the source.

## Step 0: measure (harness only, no mod change); this gates everything

New probe `tools/harness/skeleton_probe.lua`, suites `diag-skel-ak2` and `diag-skel-i405`. Both are driven by the game AI, as in diag-reach-quick 5dc2373. Add them to `pick.py`.

Log the following:

- a. Path shape:
  - `offset`, `spacing`, `reach`, `surface` and `pivot` values.
  - Whether a road comes as one path or as one path per direction.
  - How path ids continue across tiles and across the near/far ring edge.
- b. Height: point z vs `ground.zShown` and the far ray profile, where both exist.
- c. Line: the skeleton with offset removed vs the `map.getMap()` centreline and the pack line, per 25 m, by distance band.
- d. The near join:
  - Distance from the car to the nearest skeleton point.
  - Gap from the end of the `getMap` line to the first skeleton point.
  - Check the probe's heading convention (`reach_probe.lua:79`) before trusting "no match".
- e. Cost:
  - Time spent in the tap with JSON parsing on and off.
  - Whether `msg.data` arrives already parsed.
  - Earth's own read time.
- f. Capacity:
  - Run until pendingPoints nears 196,608.
  - Then set dusk and check that Earth's own night lights still get tiles (a `capacity` refusal there is a bug we would cause).
- g. Requests: when Earth's lights are on, who sends `enabled` / `reset`, and whether our request resets theirs.

Exit: a short results note. Stop and report to the owner if any of these is true:

- The line is over 3 m from the game road.
- z is over 2 m from the ray profile.
- The cost can't fit in 1 ms per frame.
- Capacity starves Earth's lights.

## Step 1: `skeleton.lua`, receive and store

- Tap `trafficvisuals.onMessage`. Always pass the message on unchanged and never consume it.
- Use `msg.data` when Earth has parsed it. Otherwise read the file once, at a calm moment.
  - One `jsonReadFile` can't be time-sliced.
  - If step 0e shows the reads are too slow, read Earth's own parsed routes instead.
- Keep motorway, trunk and primary paths: id, class, speed, offset and points (with z). Remove the offset to get the line.
- Requests:
  - Ask only while a map corridor needs the skeleton.
  - Track who asked.
  - Never send `reset` while `tv.status().requested` is already true (Earth's lights).
  - Re-assert our request after Earth turns its own off at dawn.
  - Stop asking when no longer needed, so pendingPoints drains (finding 4).
- Rebase: tiles are in lat/lon frames and survive it. Clear only the frame maps (`earthlights.rebased` pattern).
- Tile drops: a dropped tile only stops new extension. Built carriageways keep their own copy of the line (finding 8).
- Our own cap: stop storing at 60,000 points; drop the furthest tiles behind first.
- Toggle `config.t.skeleton`, off by default until step 3 passes.

Tests (offline Lua, fixtures cut from the step 0 dumps):

- Parse and offset removal.
- Frame mapping round-trip.
- Rebase keeps tiles.
- Drop keeps built lines.
- Request bookkeeping with Earth's lights on and off.
- Cap respected.
- Each fails on the old build because the module is missing.

## Step 2: chain carriageways from the skeleton

- From the end of the `getMap` line, follow pieces that:
  - Continue the same path id, or
  - Start within 25 m of the end with a bearing within 30° and the same class or better.
- Join across the near/far ring by geometry (finding 10).
- A real gap over 150 m marks `unbuilt`, as today.
- Near join: bridge the measured gap from step 0d explicitly. Use a straight blend from the last `getMap` point to the first skeleton point (owner-visible only past `impostorNear_m` 350).
- Opposite carriageway:
  - The path for the other direction (as found in step 0a).
  - Else the nearest reverse-bearing piece within 120 m (the `usdata.opposite` rule).
  - Else the reversed line.

Tests:

- Fixtures with forks, ring edges, a missing near piece and the AK-2 dump.
- Never back-tracks.
- Picks the straighter branch at forks.

## Step 3: long corridors on roads with no data (the main win)

- `buildHere` still starts the corridor.
- `followMap` extends from the chain instead of rebuilding at `MAP_END_M`.
- On rebase, re-place the estimated corridor from the skeleton instead of `unloadCorridor` (`main.lua:1316-1319`).
- Speed: skeleton `speed` replaces the 100 km/h default (`corridorLoad.lua:238`, :274).
- `worldDemand` class (:309): use skeleton `roadClass`.
  - This changes traffic volume (AADT), so it gets its own test.
- `fastRoadHere` still decides whether we put traffic on the road at all.

Tests (in game, AK-2, game AI driving):

- Corridor over 3 km ahead.
- Under 1 rebuild per km.
- Car speed over 15 m/s in the samples.
- `worldDemand` class test (offline).
- Each fails on the old build: there the corridor is 416-849 m and the car stops.

## Step 4: lanes on the skeleton (owner, 2026-12-06)

Every chained piece gets a lane count and width from the first source that has one:

1. Live game lanes: `lanefix` / `map.getMap()`, within its 450 m window.
   - This covers every chained piece in the window, not only the road being driven (finding 14).
2. Our data: US packs and others.
   - Match each pack carriageway to skeleton pieces by distance (under 15 m) and bearing (under 20°).
   - Copy lane count, aux lanes and lane width.
3. Implied lanes, for roads without data:
   - The last live observation on the same chain (same class, continuous, no fork taken).
   - Cached per path id for the session.
   - Changes only at a new observation or a class change.
   - Earth's `offset` per direction is a second live hint of width.
4. Default: lanes from road width as `linkLanes` does today (`corridorLoad.lua:165-179`); else 2.

Tapers and added lanes come only from sources 1 and 2. Show the lane source per carriageway in the debug UI.

Tests:

- Offline: pack-to-skeleton matching with a 5-10 m offset; implied lanes carried, then stopped at a fork and at a class change; default from width.
- In game: extend the `lanes-*` suites past 450 m. Far cars within 0.5 m of the lane centre from their source.

## Step 5: far cars on pack corridors

- Pack corridors switch their geometry to the matched skeleton line, with lanes from step 4.
- Where no match exists, keep our line.
- `s` (distance along the road) is preserved, so cars don't jump. The switch happens only beyond `impostorNear_m`, at a calm moment, and models keep their slot (no vanishing).
- Height: skeleton point z becomes a source for `ground.zShown`, but only where the far ray hit or `farGuess` is already valid.
  - Never draw past Earth's loaded ground (`ground.lua:529-551`, owner 2026-12-03).
  - This is for the 4-10 m height jumps, not for range.
- `earthlights`: hide Earth routes on our roads by the chain's path ids (exact). Keep the sampling (`earthlights.lua:156-184`) as the fallback for unmatched pack corridors.

Tests (in game):

- `diag-skel-i405`: far car to skeleton line under 1 m.
- z vs ray profile under 1 m.
- No drawn car past loaded ground.
- Slots 0 on our roads.
- No added hitches.
- Fails on the old build: the measured offset from step 0c.

## Later

- Exit and branch choice for far cars.
- The skeleton in the overnight long-session memory tests.

## Risks

- Earth may change the tile format: everything behind `pcall`, with a fallback to today's behaviour.
- Implied lanes can be wrong where the game graph is wrong (I-40 ABQ, 2026-12-03); the debug UI shows the source.
- Server CPU when asking by day: checked in step 0e on the Low preset.

## Order and size

| Step | What | Size |
|---|---|---|
| 0 | Measure | about half a day; gates everything |
| 1 | Receive and store | about a day |
| 2 | Chain | about a day |
| 3 | Long corridors on no-data roads | half a day |
| 4 | Lanes on the skeleton | about two days |
| 5 | Far cars on pack corridors | about a day |

Each step is one PR with harness proof, then a test build before main.

## Contrarian findings on draft 1 (all taken)

1. 0.65 m is added only to drawn lights, not to points: use z as is.
2. Skeleton z must not draw cars past loaded ground.
3. Path `offset` / `pivot` / `spacing` / `reach` change the geometry: measured in step 0a, removed in step 1.
4. Requesting by day fills Earth's queue up to the capacity cap: step 0f plus request hygiene in step 1.
5. The probe's second JSON read may be the cost: step 0e.
6. The skeleton may never reach the car: the near gap is bridged explicitly.
7. Rebase should keep tiles: only the frame maps are cleared.
8. Tile drops must not pull lines from under drawn cars: built lines keep their own copy.
9. Our requests and Earth's lights' requests can fight: track who asked.
10. The 5.7 km stop is the ring edge: join by geometry.
11. One geometry rule: skeleton geometry, our lanes.
12. Order: no-data roads (step 3) before pack corrections (step 5).
13. The default lane count comes from width, not class; `worldDemand` changes volume.
14. Implied lanes come from the whole `getMap` window, not only the road being driven.
15. `earthlights` hides Earth routes by path id.
