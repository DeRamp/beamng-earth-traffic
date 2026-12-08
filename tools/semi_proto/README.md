# hwt semi prototype (light traffic semi; in-game tested 2026-12-07)

Light-weight semi tractor, 53 ft trailer and a one-body tractor+trailer, built to measure how much physics cost the stock semi pair can lose before it stops behaving. First in-game runs 2026-12-07 (harness suites `semi-proto-dyn`, `semi-proto-crash`, `semi-proto-bench`); results in `semi-companion/overnight-2026-12-07.md`, Step 3.

## Files

Mod folder (unzipped layout): `hwt_semi_proto/`

| File | What |
|---|---|
| `vehicles/us_semi/hwt_semi_light.jbeam` | part `hwt_light_body`: the whole tractor in one part |
| `vehicles/us_semi/hwt_light.pc`, `info_hwt_light.json` | config `hwt_light` (Type Truck, Population 500) |
| `vehicles/dryvan/hwt_trailer_light.jbeam` | part `hwt_light53_body`: the whole 53 ft van in one part |
| `vehicles/dryvan/hwt_light53.pc`, `info_hwt_light53.json` | config `hwt_light53` (Type Trailer, Population 500) |
| `vehicles/us_semi/hwt_articulated.jbeam` | part `hwt_art_body`: tractor and box as one vehicle |
| `vehicles/us_semi/hwt_articulated.pc`, `info_hwt_articulated.json` | config `hwt_articulated` (Type Truck, Population 500) |
| `vehicles/us_semi/hwt_articulated_vbox.jbeam`, `.pc`, `info_...json` | look test: `hwt_articulated` with the common box-truck body (van_cargobox) stretched to 53 ft instead of the container (Population 0) |
| `vehicles/us_semi/hwt_articulated_dv.jbeam`, `.pc`, `info_...json` | look test (2026-12-07 day): `hwt_articulated` with the stock dry van meshes, which `semiassets.lua` copies on the player's PC as `hwt_dryvan_*` (Population 0). Without that copy the box is not drawn |
| `vehicles/us_semi/hwt_underride.dae` | our own hand-built mesh (gen.py `underride_dae`, no game file used): rear underride bar, two posts, rear sill, material `trailer_base` (common) |
| `vehicles/us_semi/hwt_light2.pc`, `vehicles/dryvan/hwt_light53_2.pc` | light pair stop-shake / jump-pitch try: `$hwt_bspring` 150 (brake hold stiffness, default 10), `$hwt_rdamp` 25000 (rear damper, default 15000) |

Runtime module (in the mod since 2026-12-07, `mod/lua/ge/extensions/hwTraffic/semiassets.lua`). Pure part (`plan`, `trimDae`, `material`,
`needsCopy`; tests in `tests/lua/test_semiassets.lua`) and FS part (`install`, `cleanup`, with an injectable `io`
table). It reads `/vehicles/dryvan/dryvan.dae` and `main.materials.json` through the game's FS, keeps the 11 meshes
the 53 ft box uses, renames them `hwt_dryvan_*` and the material `hwt_dryvan` (paint off), writes
`/vehicles/us_semi/hwt_dryvan.dae` + `hwt_dryvan.materials.json` into the user folder, stamps
`/settings/hwTraffic/semiassets.json` (version, source size + hash) and calls `FS:triggerFilesChanged`,
`loadJsonMaterialsFile`, `core_vehicles.clearCache`. Idempotent; a game update (size / hash) or a new `VERSION`
rewrites. `install_test.py --remove` also deletes these runtime files from the TEST folder.

Articulated rear end (2026-12-07 day): 3 underride bar nodes (`tubl`, `tubc`, `tubr`) beamed to the last two floor
stations (breakable at 250 kN). Container / box-truck bodies: rear lamps raised 0.21 m and moved 6 cm back onto the
box's rear face, the bar drawn by `hwt_underride.dae`. Dry van body: lamps at the stock dryvan places on the copied
rear frame, the bar drawn by the copied rear guard.

Build tools (not part of the mod): `build/gen.py` writes every file above; `build/validate.py` checks them. Edit `gen.py` and re-run it; do not hand-edit the generated files.

```
cd tools/semi_proto/build
python gen.py
python -X utf8 validate.py
```

No stock file is replaced. All part names start with `hwt_`. The root parts use their own slot types (`hwt_main`, `hwt_trailer_main`, `hwt_art_main`), not `main`, so they can never become the default part of the stock us_semi or dryvan; the .pc files name them with `mainPartName`.

## Counts (jbeam rows, as `tools/jbcount.py` counts them)

| Config | Nodes | Beams | Triangles | Flexbodies | Mass |
|---|---|---|---|---|---|
| stock `us_semi/t82_base` | 841 | 5231 | 940 | 202 | 7236 kg |
| `hwt_light` | 144 | 802 | 73 | 132 | 7200 kg |
| stock `dryvan/53ft` | 434 | 2519 | 512 | | 6565 kg |
| `hwt_light53` | 124 | 712 | 110 | 90 | 6500 kg (+ `$hwt_cargo`) |
| `hwt_articulated` | 258 | 1511 | 183 | 199 | 13337 kg |

Wheels add generated hub nodes on top: tractor 88 (front 2 x 20, rear 2 x 24), trailer 96 (4 x 24). There are no tyre nodes at all (hub-only wheels).

Tractor + trailer pair: 268 rows / 1514 beams against 1275 / 7750 stock, about 5x fewer.

## Design

Tractor (`hwt_light`, t82_base look, conventional day cab, 4x2):
- One frame + cab + hood cage. Frame: 9 stations of 4 nodes (y -1.90 to 4.18), 0.6 to 1.1 m apart. Cab: 21 nodes. Hood and fenders: 21 nodes. Structure beams are `beamStrength FLT_MAX` with normal `beamDeform`, so it bends but never breaks. Only the front bumper (6 nodes) is bolted on with breakable beams (`breakGroup hwt_bumper`).
- `selfCollision` off everywhere. Engine and gearbox mass sits on the first 3 frame stations (+100 kg per node), tanks on station 4. Frame node weight is solved so the total is 7200 kg.
- Front: solid beam axle with kingpins, knuckles that turn about the kingpin pair, a rigid tie rod and one steering hydro from an anchor on the axle to the left arm (factor 0.08, about 30 degrees). Located by 2 lower links, 2 upper links and a panhard rod. Spring 300 kN/m per side with preload from the computed static load, damper 9 kNs/m, bump stops.
- Rear: solid drive axle, triangulated 4-link (2 lower links, V upper link), spring 700 kN/m per side preloaded for a coupled empty van (2700 kg on the kingpin), damper 15 kNs/m.
- Wheels: hub-as-tyre pressure wheels, no tyre nodes. Front 10 rays, radius 0.52, width 0.255. Rear duals merged into one 0.585 m wide wheel per side, 12 rays.
- Powertrain: us_semi I6 torque curve times a turbo_260 boost ramp (x1.1 at 750 rpm to x1.45 from 1250 rpm; first build x1.22 flat topped out at 91 km/h), no turbo simulation, thermals off, torque converter, 5-speed automatic (stock ratios), open rear diff 4.17. Brakes: fixed torque per wheel from config variables `$hwt_bf` 10000 (front), `$hwt_br` 6500 (drive axle), no thermals; ABS available as `$hwt_abs` (off by default: on these hub-only wheels it released far too much). The brake reaction goes to the kingpin nodes `fa4`/`fa5` (until 2026-12-07 step 4 it went to the steering-arm end `fa6`). Controllers: `vehicleController` and `couplings/fifthwheel` only.
- Fifth wheel: the stock node set (stand `fws1..5`, plate `fw1..3`, `fw13`, guide `ifwk1/2`, pin `fwk1/fwk2`, `fwRig1`, tilt-lock jaws `fwL1/fwL3`), stock beam values, the stock plate triangles, the `fw_axis` rail with `fwk2` as slide node. `fwk2`: `couplerTag fifthwheel_v2`, lock on, strength 1e7, radius 0.1. Coupler nodes are heavy (fwk1 50 kg, fwk2 60 kg).
- Meshes: stock us_semi long-nose day cab, hood, grille, headlights, signals, doors, glass, mirrors, wipers, exhaust stack, frame, fuel and air tanks, axles, leaf springs, wheels, fifth wheel, tail lights, plates. Left out: interior, dash, seats, occupants, beacons, steps, mudflaps, engine pipes; since step 4 also everything hidden from a car (engine, gearbox, radiator, mounts, cab supports, crossmembers, brakes and drums, knuckles, inner rims, shocks, hangers, U-bolts, differential): 132 -> 87 flexbodies, 127k -> 75k triangles. Lights glow through the stock glowMap materials; there are no light-emitter bulbs.

Trailer (`hwt_light53`, stock dryvan 53 ft look):
- Box cage on the 9 stock floor stations: floor 5 nodes per station, walls 4, roof 1 (90 nodes), plus kingpin 3, kingpin plate 7, bogie 20, landing gear 4. All structure `FLT_MAX`.
- Kingpin and kingpin plate copied from stock positions: `kingp3` has tag `fifthwheel_v2`, `importElectrics` for the lights and `importInputs` brake and parkingbrake; `kingp3` slides on the `kingp1-kingp2` rail and the plate nodes on their rail, as in stock. Kingpin node 60 kg.
- Tandem bogie: two solid axles at the stock positions, each on a trailing arm (lower link + V upper link to two link mounts), spring 400 kN/m per side preloaded for the empty van, damper 8 kNs/m, bump stops.
- Wheels: one 0.6 m wide hub wheel per side per axle (stock duals merged), 12 rays, radius 0.525. Brakes: fixed `$hwt_bt` 8000 Nm per wheel, parking 4000 Nm, no air brakes, ABS `$hwt_abs` off.
- Cargo: config variable `$hwt_cargo` (kg, 0 to 20000) spread over the 27 floor top nodes.
- Landing gear legs are fixed in a raised position (no actuator). Coupled clearance about 0.25 m.
- Meshes: stock dryvan floor, walls, roof, front, rear frame, doors, guard, bogie rail; common bogie, wheel, tyre and landing-gear meshes (step 4: without brakes, drums, inner rims, centre block, middle leaf mount, landing-gear control box: 90 -> 79 flexbodies, 72k -> 52k triangles); stock tail, marker and side lamps with the stock glowMap overrides.

Articulated (`hwt_articulated`):
- The tractor above plus the trailer cage in ONE jbeam. The box is beamed straight to the fifth-wheel pin nodes `fwk1` and `fwk2`, the way the stock trailer kingpin nodes are beamed to its floor. Two shared nodes on a vertical line make a hinge: yaw is free, roll is held. Pitch comes from the fifth-wheel plate, which still rocks on the `fws4` axis; its rocking limiters are set wider than stock (0.30 / 0.75 instead of 0.57 / 0.95) so the box can pitch over ramps. No coupler, no fifthwheel controller.
- I found no stock articulated vehicle to copy; this hinge is my own design.
- The dryvan meshes are not visible from `vehicles/us_semi`, so the box uses `vehicles/common` meshes only: `shipping_container_simple_40ft` scaled 1.325 in length (= 53 ft, 2.44 m wide, 2.59 m high) on the cage, the common bogie, wheels, tyres and landing gear, and common halogen tail lamps. The cage is sized to the container (half width 1.22, roof 3.83 m). There is no chassis rail mesh under the container.

## In-game fixes (2026-12-07)

- Trailer: kingpin plate underside triangles (`hwt_dv_kingpin_plate`, kp1l-kp1r-kp3r-kp3l, facing down). Without them nothing held the trailer's nose up: the kingpin sank 0.30 m below the fifth wheel and never latched.
- Tractor: torque boost ramp (above).
- Step 4 (2026-12-07 03:25-06:45): brake reaction on the kingpin nodes; torques 10000 / 6500 / 8000 Nm, no ABS (sweep recorded in `gen.py`, `BRAKE_SWEEP`); `bogie_axle` flexbodies also bound to `hwt_dv_bogie` (fixes `FLEXBODY ERROR ... VY node not found` on the light trailer); meshes that cannot be seen from a car are no longer referenced (`HIDDEN_MESHES` in `gen.py`; `HWT_FULL_MESHES=1` builds the full set).

## Running the in-game suites

```
python tools/semi_proto/install_test.py           # zip into the TEST folder's mods (refuses while BeamNG runs)
python tools/harness/run.py --suite semi-proto-dyn,semi-proto-crash,semi-proto-bench --asked --baseline none
python tools/semi_proto/install_test.py --remove  # take it out again
python tools/semi_proto/proto_report.py runs/<run>
```

`build/jbcount.py` is a copy of `semi-companion/tools/jbcount.py` (validate.py needs it).

## Validation done (offline only)

- Every .jbeam parses as strict JSON and with `jbcount.loose_json`; every .pc and info file parses.
- Node names unique; every beam, triangle, hydro, rail, slide node, wheel node, ref node and powertrain break beam points at an existing node or named beam.
- Every flexbody group has nodes (or is a wheel hub group); every flexbody mesh name exists in a .dae under `vehicles/<model>/` or `vehicles/common/`.
- Per-node stiffness bound sqrt(sum of beam springs / node mass) is at most about 3400 rad/s (the stock fifth-wheel nodes with stock values); everything else is lower. The 2000 Hz step tolerates up to about 4000.
- `jbcount` resolves all three configs with no missing parts.

## Not tested (needs the game)

- Whether it spawns, sits level and holds together at all.
- Steering direction. If the wheels turn the wrong way, flip the sign of `factor` on the one hydro row (`fsa` to `fa6l`).
- Static ride height: spring preloads are computed from node masses, not measured.
- Hub-only wheel grip, rolling and wear at 100 km/h on 10 and 12 rays.
- Whether the AI drives it smoothly (shift points, brake modulation without ABS).
- Coupling: tractor `fwk2` latching on trailer `kingp3`, lights and brakes reaching the trailer, plate contact holding the trailer level.
- Whether the flexbodies line up with the coarse nodes (positions are copied from the stock configs, but each mesh now binds to far fewer nodes, so heavy crashes may stretch meshes oddly).
- The articulated hinge, the container mesh scale, its position and its default skin.

## In-game test list

Run each for `hwt_light` + `hwt_light53` coupled, and for `hwt_articulated`. Compare against stock `t82_base` + `dryvan 53ft` in the same spots.

1. Spawn: no explosion, no jitter, sits level on the wheels, meshes in place, lights work (low, high, signals, brake, reverse).
2. AI drive at 100 km/h on a straight highway for 2 minutes: holds speed, shifts up through 5 gears, no wobble.
3. Hard brake from 100 km/h: stops straight, no jackknife, no wheel lock that does not release.
4. Lane change at 80 to 100 km/h: no trailer sway that grows.
5. 60 m ramp at speed: lands without the trailer leaving the fifth wheel or the hinge folding.
6. Crash a car into it at 100 km/h (side of the box and the cab): deforms, does not explode, does not fall apart.
7. Coupling holds: drive, brake and turn for 5 minutes without the trailer coming off (`hwt_light` + `hwt_light53`).
8. Physics cost: frame time and physics load with 4, 8 and 12 units against the same number of stock pairs.

## Known risks

- AI is not trailer-aware: it plans for the tractor only (the articulated unit counts as one long vehicle and may cut corners with the box).
- Traffic respawn and `hasTrailer` logic were not touched; a respawned tractor may lose its trailer.
- A lone `hwt_light53` has no brake input and no actuated legs; it rests on the fixed legs and may roll unless the parking brake input is set.
- No ABS, fixed brake torques: rear lock-up on an empty solo tractor is possible (rear axle load is low).
- Tilt locks and slider-latch controllers are left out (the stock default state is unlocked too). The trailer is held by the kingpin coupler alone.
- The cab has no interior; the windows show an empty cab.
- Population 500 on all three configs: traffic may pick them once the mod is active. The tractor and articulated unit are Type `Truck`, not `PropTraffic`; change the info files once they pass the tests.

## In the mod (2026-12-07)

After in-game run D1 (20261207_134016: the runtime copy imported, 153/153 flexbodies loaded) the mod ships
`mod/vehicles/us_semi/hwt_articulated{,_dv}.{jbeam,pc}`, their info files (Population 0) and our `hwt_underride.dae`;
`semiassets.lua` is now `mod/lua/ge/extensions/hwTraffic/semiassets.lua`. With `config.t.semis` on (still off),
`fleet.ensureSemiAssets` runs it once a session before the first pool semi spawns and `fleet.semiConfig` spawns
`hwt_articulated_dv` when the meshes are there, else the plain `hwt_articulated`. After gen.py changes the unit:
`python tools/semi_proto/promote_to_mod.py` (dry run) / `--apply --dv --force`. `install_test.py` leaves out of the
prototype zip every file the mod ships.

## In the pool (`semi-pool` suite)

`python tools/harness/run.py --suite semi-pool --asked --baseline none` (no prototype zip needed): I-405 midday, `config.t.semis` on in memory only, the pool resized to
take the two `hwt_articulated`, 5 min of autopilot. `tools/harness/semipool_probe.lua` (tests in
`tests/lua/test_semipool_probe.lua`) judges: both semis in the pool, every model semi in the player's path swapped
in before 10 m bumper gap, no swap with a non-semi on either side, at least 3 semi swaps (else INCONCLUSIVE);
contact_probe.lua: the player never touches a model. Frame time is reported (post-swap frames over 100 ms).
`make_zip.py --prs 135` only labels a zip (`buildinfo.lua`); the harness installs `mod/` unpacked from the
commit, so the run needs no zip.
