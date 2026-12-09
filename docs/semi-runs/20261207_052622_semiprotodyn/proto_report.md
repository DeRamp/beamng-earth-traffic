# runs/20261207_052622_semiprotodyn

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| hwt_light+hwt_light53 | lane | ok | 103.1 | 54.1 | 102.7 | shift 3.38 m, art peaks 11, art end 0.46 | 1.8/1.9 | 7.2/3.8 | 1.6 | 0.000 / no | no / 30 / 1.01 / 0 | 5.26/5.94 | 1.000 |
| hwt_light+hwt_light53 | brake | ok | 102.8 | 54.0 | 102.7 | stop 62.4 m (at 100: 59.1 m, 6.53 m/s2), heading 2.2 deg, drift 0.36 m | 1.4/0.8 | 22.0/6.6 | 0.6 | 0.000 / no | no / 28 / 1.01 / 0 | 5.41/6.19 | 1.000 |
| hwt_light+hwt_light53 | jump | ok | 104.6 | 54.0 | 102.7 | apex cab 1.47 m / box 1.29 m, pitch 7.9/3.3 deg, v after 100 km/h, up end 1.00 | 2.7/2.0 | 9.9/4.5 | 1.6 | 0.000 / no | no / 34 / 1.01 / 0 | 5.34/6.10 | 1.000 |
| hwt_articulated | lane | ok | 103.1 | 55.2 | 102.0 | shift 3.43 m, art peaks 11, art end 0.45 | 1.6/2.1 | 7.7/3.8 | 1.6 | hinge 0.001 | no / 29 / 1.00 / 0 | 5.26/6.05 | 1.000 |
| hwt_articulated | brake | ok | 102.0 | 55.1 | 102.0 | stop 59.8 m (at 100: 57.5 m, 6.71 m/s2), heading 1.7 deg, drift 0.36 m | 0.8/0.8 | 9.9/2.7 | 0.3 | hinge 0.002 | no / 28 / 1.00 / 0 | 5.29/6.17 | 1.000 |
| hwt_articulated | jump | ok | 104.3 | 55.1 | 102.0 | apex cab 1.48 m / box 1.01 m, pitch 5.5/3.5 deg, v after 100 km/h, up end 1.00 | 1.1/0.8 | 6.5/2.9 | 1.2 | hinge 0.012 | no / 35 / 1.00 / 0 | 5.29/6.22 | 1.000 |
| stock t82+dryvan | lane | ok | 102.9 | 58.9 | 102.4 | shift 3.69 m, art peaks 6, art end -0.35 | 1.3/1.0 | 4.8/4.3 | 1.9 | 0.000 / no | no / 30 / 1.02 / 0 | 6.02/6.71 | 1.000 |
| stock t82+dryvan | brake | ok | 102.4 | 58.9 | 102.4 | stop 61.4 m (at 100: 58.6 m, 6.59 m/s2), heading -2.8 deg, drift 0.32 m | 1.3/1.1 | 6.6/5.2 | 4.5 | 0.000 / no | no / 30 / 1.02 / 0 | 6.03/6.88 | 1.000 |
| stock t82+dryvan | jump | ok | 104.0 | 58.6 | 102.4 | apex cab 1.42 m / box 1.23 m, pitch 4.9/2.4 deg, v after 101 km/h, up end 1.00 | 6.3/4.2 | 12.2/6.6 | 3.8 | 0.000 / no | no / 37 / 1.02 / 0 | 6.05/6.96 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- hwt_light+hwt_light53: cab -0.16/0.71 deg, box -0.14/1.03 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- hwt_articulated: cab -0.15/0.70 deg, box -0.15/1.04 deg, ref h 0.74 m, hub gap 0.52/- m, coupled -, nodes 442/None, mass 13337/- kg
- stock t82+dryvan: cab -0.40/0.46 deg, box -0.21/0.77 deg, ref h 0.75 m, hub gap 0.52/0.52 m, coupled yes, nodes 1139/754, mass 6924/6566 kg

