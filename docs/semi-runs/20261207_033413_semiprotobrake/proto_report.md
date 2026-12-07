Prototype: ABS on (slip 0.15) 9000/10000/5500 Nm; 'no ABS' = same torques, ABS off. Brake reaction already on the kingpin nodes.

# runs/20261207_033413_semiprotobrake

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| hwt_light+hwt_light53 | brake | ok | 102.8 | 54.0 | 102.7 | stop 67.8 m (at 100: 64.3 m, 6.00 m/s2), heading 0.9 deg, drift 0.39 m | 1.7/1.9 | 17.8/7.2 | 1.0 | 0.000 / no | no / 28 / 1.01 / 0 | 5.60/6.35 | 1.000 |
| hwt_light+hwt_light53, no ABS | brake | ok | 102.8 | 54.0 | 102.7 | stop 59.1 m (at 100: 56.1 m, 6.88 m/s2), heading -4.2 deg, drift 0.38 m | 1.8/1.0 | 51.3/11.7 | 3.4 | 0.000 / no | no / 29 / 1.01 / 0 | 5.43/6.22 | 1.000 |
| hwt_articulated | brake | ok | 102.1 | 55.0 | 102.0 | stop 74.2 m (at 100: 71.3 m, 5.42 m/s2), heading -1.2 deg, drift 0.98 m | 1.2/1.5 | 18.2/3.1 | 1.2 | hinge 0.004 | no / 28 / 1.00 / 0 | 5.38/6.31 | 1.000 |
| hwt_articulated, no ABS | brake | ok | 102.0 | 55.1 | 102.0 | stop 57.8 m (at 100: 55.6 m, 6.94 m/s2), heading -17.7 deg, drift 2.44 m | 2.4/2.3 | 39.9/9.4 | 11.5 | hinge 0.008 | no / 27 / 1.00 / 0 | 5.36/6.26 | 1.000 |
| stock t82+dryvan | brake | ok | 102.3 | 58.8 | 102.3 | stop 61.4 m (at 100: 58.6 m, 6.58 m/s2), heading -2.5 deg, drift 0.32 m | 1.2/1.0 | 8.9/6.8 | 4.0 | 0.000 / no | no / 29 / 1.02 / 0 | 6.26/7.14 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- hwt_light+hwt_light53: cab -0.08/0.62 deg, box -0.07/1.06 deg, ref h 0.74 m, hub gap 0.51/0.51 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- hwt_light+hwt_light53, no ABS: cab -0.16/0.65 deg, box -0.14/1.04 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- hwt_articulated: cab -0.15/0.71 deg, box -0.15/1.04 deg, ref h 0.74 m, hub gap 0.52/- m, coupled -, nodes 442/None, mass 13337/- kg
- hwt_articulated, no ABS: cab -0.15/0.71 deg, box -0.15/1.04 deg, ref h 0.74 m, hub gap 0.52/- m, coupled -, nodes 442/None, mass 13337/- kg
- stock t82+dryvan: cab -0.40/0.46 deg, box -0.22/0.78 deg, ref h 0.75 m, hub gap 0.52/0.52 m, coupled yes, nodes 1139/754, mass 6924/6566 kg

