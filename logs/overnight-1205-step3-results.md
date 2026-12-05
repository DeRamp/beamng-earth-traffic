# Step 3: cloud build (claude/project-thread-c3kdpu) on Earth 1.11.0-beta
Local test branch test/cloud+harness-1205 in EarthTraffic-1205/cloud = c3kdpu + my harness fixes + local close-up
suite (a37d8b7); from 01:16 also 38b468e (unbuilt lights), merge 3e390c7. Not pushed. Runs in EarthTraffic-1205/cloud/runs.
pick.py --since origin/main lists ~48 suites (config.lua changed); priority ones first.

## earthlights-night-i405 (a37d8b7, before 38b468e) — NOT JUDGEABLE (finding)
Earth trafficvisuals forced on (enabled true, quality high, capable true) but in every phase: cars 0, visible 0,
points 0, traffic "off" (gameplay_traffic state off), "withoutTraffic": false. Our earthlights: checked 0, hidden 0,
state on for ours/all, off for leave. Earth's distant lights never appeared because the game's own traffic was off,
so 'ours' vs 'leave' cannot be compared. Suite needs gameplay traffic on (or Earth's withoutTraffic) before the phases.
Screenshots lights_leave/ours/all.jpg here.

## lights-closeup-i405 (night 22:00) — soft-body headlights ON (3/3); model brake lamps NOT captured
closeups_grid.jpg (top: LOD 0 model close-ups, bottom: soft bodies from the front). All 3 soft bodies
(simple_traffic) have both headlights on. The model-car camera landed at the cars' fronts (model y axis points
forward, my probe guessed backwards), so the brake lamps are not in frame; white round blobs float near some
cars at headlight height (top middle, bottom middle) — possibly the lamp glow/spheres; to check on a rerun.
The game HUD is visible in these shots.

## phase — PASS: 6 launches, phaseCars 0, phaseFrames 0 (contacts with soft bodies 9: real contacts, allowed)
## contact-i405 — PASS: 5 phases, phaseCars 0, phaseFrames 0
## contact2-tour — PARTIAL: i405, i90rural, i80slc failCars 0 / failFrames 0 / afterJump 0; 4th place (I-5 downtown)
   RUN FAILED on the Earth place-load poll (here false after 120 s) — same as the first batch (long tours: the 4th
   Earth teleport does not arrive). tour-b covered I-5/I-40 earlier on 0.10.0.
## jitter-i405, lod-cycle — ran (suite done); numbers in the run folders (no judge in this summary yet)

## unbuilt-i405-control (38b468e) — PASS: unbuilt 0 (no false positive)
checks 1560 -> 1856, near 20, far 0, lod1 0, none 1318, unbuilt 0 both samples. runs/20261205_015257_unbuilti405control

## unbuilt-la-i110 — RUN FAILED: no corridor loaded in 300 s (same as chicago-load)
Earth placed the car (earth_here ok), the old corridor unloaded, then nothing loaded; no warning in log.jsonl.
CA entry was added to the test index from the 0.10.0 zip index (412 chains); IL from tonight's rebuild. NZ added the
same way DID load (nz-bombay). So: US states outside WA/UT/NM do not load a corridor in the test folder tonight —
either my test-folder data setup (CA folder from 2026-12-03, index merged by hand) or a mod-side pick problem.
Not separated. unbuilt > 0 on LA I-110 therefore NOT verified. Question for Aidan below.

## drive-i405-night, contact-noon, stall-i405, drive-ut-i80, world-traffic — suite done (cf09449); no judge (INVALID)

## earthlights-night-i405-wt (Earth lights forced on + setWithoutTraffic(true)) — PASS by the expected pattern
run cloud/runs/20261205_022437_earthlightsnighti405wt. Earth trafficvisuals visible lights / ours:
- leave: Earth cars 935, visible 245 (ours off)
- ours:  Earth cars 930, visible 224; ours checked 936, covered 58, hidden 1519 (drops, not to 0: side streets keep theirs)
- all:   Earth cars 0, visible 0 (hidden 174305)
- leave: Earth cars 923, visible 221 (given back)
Screenshots lights_leave.jpg / lights_ours.jpg / lights_all.jpg here. Note: 'ours' drops visible only ~9 % (245 -> 224).

## lights-closeup-i405 rerun (camera behind models, HUD hidden) — closeups_grid_2.jpg
Top row = LOD 0 model cars from behind (lampglow.lua): tail/brake lamps now read as lamp shapes, not balls. But:
van_beamcom: left rear lamp small red, RIGHT rear lamp a large white-yellow glow and a yellow light pool on the road
behind it (like a headlight pointing backwards); third car (SUV): only the right tail lamp lit, left one dark.
Bottom row = soft bodies (simple_traffic) from the front at 22:00: headlights on in 3/3.

## Other 3c suites (cf09449 / 5524d9e)
lod0, i405-quick, perf-i405, perf-i405-drive, load-i405, drive-i405, semi-hitch, grade-swaps, chaos-i405: suite done (no judge).
i405-busy: RUN FAILED "teleport failed: no carriageway SB" (suite uses the old I-405 pack id SB; the US data names cw A/B) — suite bug.
crash-hold: RUN FAILED poll "no soft body 20-200 m away" within 60 s.

## Reruns at corrected spots (spots were > 450 m from our data: see noload-la-chi.txt / branch claude/noload-logs-1205)
- unbuilt-la-i110 at 34.04315,-118.27255: corridor loads. unbuilt 0 in both samples (checks 2590/2959, near 19/20,
  none 2503/2639). Expected unbuilt > 0 and no models near: NOT seen — at this spot Earth 1.11 appears to have built
  the road (models are drawn near the player). LA "unbuilt" check not confirmed; needs a spot Earth truly lacks.
- chicago-danryan at 41.8213,-87.6300: corridor "I 90 westbound (IL)" built (buildPack 1 ms) from the rebuilt IL data.

## Remaining picked suites (03:32-05:49, cloud build) 
PASS (checker): smoke, reload, swap-stress, lod1.
Suite done, no checker (INVALID = no verdict): materials, drive-i5-am, drive-shoulder-jam, drive-median-jam,
teleport-sweep, beside-road, first-load, drive-i90, drive-i405-noon, drive-i405-early, perf-parked, perf-drive,
perf-pool, perf-parts, perf-probe, i405-reload, first-load-old, long-i405.
RUN FAILED: i405-nightly (a step timed out after 600 s).
Game closed at 05:49; no launches after that.
