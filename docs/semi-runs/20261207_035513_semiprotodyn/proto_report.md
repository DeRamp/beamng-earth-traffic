# runs/20261207_035513_semiprotodyn

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| hwt_light+hwt_light53 | lane | ok | 103.1 | 54.2 | 102.7 | shift 3.38 m, art peaks 11, art end 0.47 | 1.8/1.9 | 7.2/3.9 | 1.6 | 0.000 / no | no / 29 / 1.01 / 0 | 5.48/6.13 | 1.000 |
| hwt_light+hwt_light53 | brake | ok | 102.8 | 54.0 | 102.7 | stop 62.4 m (at 100: 59.2 m, 6.52 m/s2), heading 1.1 deg, drift 0.36 m | 1.0/0.8 | 13.1/5.2 | 0.3 | 0.000 / no | no / 29 / 1.01 / 0 | 5.43/6.13 | 1.000 |
| hwt_light+hwt_light53 | jump | ok | 104.7 | 54.0 | 102.8 | apex cab 1.47 m / box 1.29 m, pitch 8.0/3.3 deg, v after 100 km/h, up end 1.00 | 2.8/2.1 | 11.4/5.2 | 2.0 | 0.000 / no | no / 33 / 1.01 / 0 | 5.56/6.35 | 1.000 |
| hwt_articulated | lane | ok | 103.1 | 55.1 | 101.9 | shift 3.43 m, art peaks 10, art end 0.47 | 1.6/2.1 | 7.8/3.9 | 1.6 | hinge 0.001 | no / 29 / 1.00 / 0 | 5.41/6.24 | 1.000 |
| hwt_articulated | brake | ok | 102.0 | 55.2 | 102.0 | stop 59.8 m (at 100: 57.5 m, 6.71 m/s2), heading 2.1 deg, drift 0.36 m | 1.2/0.7 | 14.2/2.0 | 0.4 | hinge 0.003 | no / 28 / 1.00 / 0 | 5.43/6.37 | 1.000 |
| hwt_articulated | jump | ok | 104.2 | 55.0 | 102.0 | apex cab 1.48 m / box 1.01 m, pitch 5.5/3.5 deg, v after 100 km/h, up end 1.00 | 1.0/0.8 | 6.5/3.0 | 1.2 | hinge 0.012 | no / 34 / 1.00 / 0 | 5.37/6.33 | 1.000 |
| stock t82+dryvan | lane | ok | 102.8 | 58.8 | 102.4 | shift 3.70 m, art peaks 7, art end -0.36 | 1.3/1.0 | 4.8/4.3 | 1.9 | 0.000 / no | no / 30 / 1.02 / 0 | 6.27/7.08 | 1.000 |
| stock t82+dryvan | brake | ok | 102.3 | 58.8 | 102.3 | stop 61.4 m (at 100: 58.6 m, 6.58 m/s2), heading -2.5 deg, drift 0.34 m | 1.3/1.0 | 7.7/7.3 | 4.3 | 0.000 / no | no / 29 / 1.02 / 0 | 6.29/7.17 | 1.000 |
| stock t82+dryvan | jump | ok | 104.0 | 58.5 | 102.4 | apex cab 1.42 m / box 1.24 m, pitch 4.9/2.3 deg, v after 101 km/h, up end 1.00 | 6.0/4.0 | 11.8/6.3 | 3.7 | 0.000 / no | no / 38 / 1.02 / 0 | 6.31/7.08 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- hwt_light+hwt_light53: cab -0.15/0.67 deg, box -0.13/1.03 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- hwt_articulated: cab -0.15/0.70 deg, box -0.15/1.04 deg, ref h 0.74 m, hub gap 0.52/- m, coupled -, nodes 442/None, mass 13337/- kg
- stock t82+dryvan: cab -0.44/0.46 deg, box -0.22/0.77 deg, ref h 0.75 m, hub gap 0.52/0.52 m, coupled yes, nodes 1139/754, mass 6924/6566 kg

