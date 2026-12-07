Round 2 configs (no ABS; front/drive/trailer Nm per wheel): b1 9000/7000/7000, b2 9000/7500/8000, b3 10000/6500/8000 (chosen), b4 8000/7000/9000.

# runs/20261207_034818_semiprotobrakesweep

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| sweep b1 | brake | ok | 102.8 | 54.1 | 102.7 | stop 63.6 m (at 100: 60.3 m, 6.40 m/s2), heading 1.7 deg, drift 0.36 m | 1.1/0.8 | 8.7/5.4 | 0.8 | 0.000 / no | no / 28 / 1.00 / 0 | 5.26/5.95 | 1.000 |
| sweep b2 | brake | ok | 102.8 | 54.1 | 102.7 | stop 62.4 m (at 100: 59.2 m, 6.52 m/s2), heading 1.5 deg, drift 0.35 m | 1.3/0.8 | 13.1/5.6 | 0.5 | 0.000 / no | no / 29 / 1.01 / 0 | 5.27/5.96 | 1.000 |
| sweep b3 | brake | ok | 102.7 | 54.0 | 102.7 | stop 62.4 m (at 100: 59.2 m, 6.52 m/s2), heading 1.8 deg, drift 0.37 m | 1.0/1.0 | 11.6/6.0 | 0.6 | 0.000 / no | no / 28 / 1.01 / 0 | 5.33/6.11 | 1.000 |
| sweep b4 | brake | ok | 102.7 | 54.0 | 102.7 | stop 67.1 m (at 100: 63.6 m, 6.07 m/s2), heading 0.8 deg, drift 0.35 m | 1.3/1.9 | 8.4/10.7 | 1.3 | 0.000 / no | no / 29 / 1.01 / 0 | 5.45/6.18 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- sweep b1: cab -0.15/0.71 deg, box -0.13/1.04 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- sweep b2: cab -0.15/0.62 deg, box -0.14/1.01 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- sweep b3: cab -0.15/0.62 deg, box -0.14/1.00 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- sweep b4: cab -0.15/0.66 deg, box -0.14/1.03 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg

