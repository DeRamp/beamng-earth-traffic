Round 1 configs (abs, slip, front/drive/trailer Nm per wheel): b1 1 0.08 9000/10000/5500, b2 1 0.08 9000/7000/6500, b3 1 0.15 9000/7000/6500, b4 0 - 8000/6000/6000.

# runs/20261207_034148_semiprotobrakesweep

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| sweep b1 | brake | ok | 102.8 | 54.0 | 102.8 | stop 98.0 m (at 100: 92.8 m, 4.16 m/s2), heading -1.0 deg, drift 1.24 m | 1.2/1.1 | 16.1/5.4 | 1.0 | 0.000 / no | no / 29 / 1.01 / 0 | 5.45/6.25 | 1.000 |
| sweep b2 | brake | ok | 102.7 | 54.1 | 102.7 | stop 120.7 m (at 100: 114.5 m, 3.37 m/s2), heading 1.7 deg, drift 0.69 m | 1.9/2.3 | 11.7/8.2 | 0.7 | 0.000 / no | no / 29 / 1.01 / 0 | 5.44/6.23 | 1.000 |
| sweep b3 | brake | ok | 102.8 | 54.0 | 102.7 | stop 78.6 m (at 100: 74.5 m, 5.18 m/s2), heading 0.7 deg, drift 0.27 m | 1.3/1.5 | 19.2/6.9 | 0.8 | 0.000 / no | no / 28 / 1.01 / 0 | 5.40/6.20 | 1.000 |
| sweep b4 | brake | ok | 102.8 | 53.9 | 102.7 | stop 69.2 m (at 100: 65.6 m, 5.88 m/s2), heading 1.6 deg, drift 0.34 m | 1.1/0.9 | 9.5/4.8 | 2.6 | 0.000 / no | no / 29 / 1.01 / 0 | 5.62/6.45 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- sweep b1: cab -0.10/0.64 deg, box -0.11/1.05 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- sweep b2: cab -0.17/0.60 deg, box -0.14/1.01 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- sweep b3: cab -0.09/0.65 deg, box -0.04/1.04 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- sweep b4: cab -0.17/0.65 deg, box -0.15/1.04 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg

