# hwTraffic overnight 2026-12-05: summary

Test folder C:\BeamNGTest only. One game at a time. BeamNG.Earth **1.11.0-beta** (API 1.13) for every Earth run.
Downloaded at 00:13 from the official release, after Aidan's "test on the latest version of earth". SHA-256 = the release digest.
Nothing merged, tagged or released. Branches pushed: `claude/harness-fixes-1205`, `claude/noload-logs-1205`.
Details per step: step1-results.md, step2-results.md, step3-results.md. Bug reports: issue39.md, issue40.md.

## Step 1: released 0.10.0 (main 633ffda + harness fixes)
- Harness fixes (`claude/harness-fixes-1205`, d6a1ae2):
  - teleport700 lands on the ground (no more z=0).
  - The two wrong-way launches use different carriageways.
  - modEnabled is forced true.
  - New suites: welcome, mirror.
  - Contrarian pass done; open points are in step1-results.md.
- contact2-i405, tour-a, tour-b: PASS. 0 phase cars at every place. Wrong-way launches now go B then A, I-80 included.
- welcome (first-boot stats popup): PASS. It opens by itself and nothing is saved while it is open.
- PROP_MIRROR: no visible difference, off or on. The rims face outward on both sides; the default (off) looks right. See mirror_grid.jpg.
- lanes-ut-i80: **93.9 %** of cars within 0.3 m (98.0 % on 2026-12-04, Earth 1.10.1, drive25 build). This is a finding.

## Step 2: PR 48 (ramp lanes)
- contact2-i405: PASS.
- lanes-ut-i80: **86.9 %**, worse than main's 93.9 %. 84 cars found no lane. This is a finding.
- The two diag-ramps suites ran (diagnostic only).

## Step 3: cloud build (claude/project-thread-c3kdpu up to 2277118, plus local harness suites)
- phase, contact-i405, contact2-tour (3 of 4 places): PASS, 0 phase cars.
- Earth distant lights (earthlights), with Earth's lights forced on without the game's own traffic:
  - leave: 245 visible.
  - ours: 224 visible, so only ~9 % hidden.
  - all: 0.
  - leave again: 221.
  - The first run could not be judged: the game's traffic was off and Earth drew 0 lights.
- Unbuilt-road lights:
  - I-405 control: unbuilt 0, so no false positive.
  - LA I-110 at a spot on our data: unbuilt 0, and 20 models near. Earth seems to have built that road. Not confirmed.
- Soft-body headlights at night: on in 3 of 3 close-ups (closeups_grid*.jpg).
- Model-car brake lamps (lampglow): they now look like lamps, not balls. But they are uneven:
  - The van's right rear lamp is a big white-yellow glow and casts a yellow pool on the road.
  - One SUV has only one tail lamp lit.
- Suite bugs:
  - i405-busy uses carriageway 'SB' (the data now says A/B).
  - crash-hold found no soft body within 60 s.
- Remaining picks: smoke, reload, swap-stress, lod1 PASS; 18 more ran with no checker (step3-results.md); i405-nightly RUN FAILED (600 s timeout). Game closed 05:49.
- Long tours: the 4th Earth teleport in one game does not arrive (the place-load wait times out). Seen twice.

## Data
- NZ: the Waikato Expressway was missing. Correction to what I said at 00:27: it was a **builder bug**, not an incomplete download. Roads with "express" in their name were dropped; fixed in c71eaeb.
  - Rebuilt from the Geofabrik pbf: 188 chains, 1320 km.
  - In game, SH1 at Bombay has traffic (45 cars).
  - The rebuilt data is in the test folder only.
- IL: rebuilt with the fixed builder: 136 chains, 7655 km (was 6674). The Kennedy, Edens, Eisenhower, Stevenson and Calumet are back. The Chicago Dan Ryan loads in game.
  - Grades: the old pack was mostly B, the new one mostly C, from the same inputs. The newer builder grades differently.
- "LA / Chicago load nothing": the test spots were more than 450 m from the data. Not a loader bug. Logs are on `claude/noload-logs-1205`.
- Canada pack: not started. The app would not open a separate session from Remote Control.

## Bug reports (#39, #40)
- #39 FPS while weaving: no frame data, because the spike log fills up during loading. Best read: physics-slot churn while weaving. See issue39.md.
- #40 "little balls": these were the brake-lamp spheres of 0.9.5. The cloud build replaces them (see the lamp notes above).
- 536bb5eb.jpg is a report that was never sent.

## Questions
- lanes-ut-i80 went from 98 % to 93.9 % (and 86.9 % on PR 48). Should I separate Earth 1.11 from 0.10.0 by running 0.10.0 on Earth 1.10.1 too?
- Worker report inbox: not read. The permission check here blocked using a key stored on this PC. Do you want that?
- Canada data: start it in the desktop app, or give it to the cloud thread?
