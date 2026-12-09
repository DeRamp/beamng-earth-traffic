# runs/20261207_024605_semiprotodyn

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| hwt_light+hwt_light53 | lane | ok | 103.1 | 54.0 | 102.7 | shift 3.38 m, art peaks 11, art end 0.46 | 1.8/1.9 | 7.2/4.0 | 1.6 | 0.000 / no | no / 29 / 1.01 / 0 | 5.36/6.18 | 1.000 |
| hwt_light+hwt_light53 | brake | ok | 102.7 | 54.1 | 102.7 | stop 67.2 m (at 100: 63.7 m, 6.05 m/s2), heading 1.1 deg, drift 0.33 m | 1.1/1.1 | 11.3/6.8 | 1.3 | 0.000 / no | no / 28 / 1.01 / 0 | 5.33/6.07 | 1.000 |
| hwt_light+hwt_light53 | jump | ok | 104.6 | 54.1 | 102.8 | apex cab 1.46 m / box 1.29 m, pitch 8.1/3.3 deg, v after 100 km/h, up end 1.00 | 3.1/2.2 | 12.3/5.2 | 2.1 | 0.000 / no | no / 36 / 1.01 / 0 | 5.30/6.02 | 1.000 |
| hwt_articulated | lane | ok | 103.1 | 55.2 | 102.0 | shift 3.43 m, art peaks 10, art end 0.46 | 1.6/2.1 | 7.8/3.8 | 1.6 | hinge 0.001 | no / 29 / 1.00 / 0 | 5.25/5.99 | 1.000 |
| hwt_articulated | brake | ok | 102.0 | 55.2 | 102.0 | stop 63.8 m (at 100: 61.4 m, 6.29 m/s2), heading 0.7 deg, drift 0.34 m | 1.1/1.4 | 10.1/5.2 | 1.4 | hinge 0.002 | no / 28 / 1.00 / 0 | 5.29/6.12 | 1.000 |
| hwt_articulated | jump | ok | 104.3 | 55.2 | 101.9 | apex cab 1.48 m / box 1.01 m, pitch 5.6/3.5 deg, v after 100 km/h, up end 1.00 | 1.1/0.9 | 7.2/2.9 | 1.2 | hinge 0.012 | no / 35 / 1.00 / 0 | 5.27/6.16 | 1.000 |
| stock t82+dryvan | lane | ok | 102.8 | 58.8 | 102.3 | shift 3.68 m, art peaks 5, art end -0.23 | 1.3/1.0 | 4.8/4.3 | 2.0 | 0.000 / no | no / 30 / 1.02 / 0 | 5.96/6.62 | 1.000 |
| stock t82+dryvan | brake | ok | 102.4 | 58.9 | 102.3 | stop 61.3 m (at 100: 58.6 m, 6.59 m/s2), heading -2.0 deg, drift 0.33 m | 1.3/1.0 | 3.7/4.8 | 3.3 | 0.000 / no | no / 30 / 1.02 / 0 | 5.97/6.83 | 1.000 |
| stock t82+dryvan | jump | ok | 103.8 | 58.9 | 102.2 | apex cab 1.42 m / box 1.24 m, pitch 4.8/2.4 deg, v after 101 km/h, up end 1.00 | 6.0/4.0 | 11.0/6.5 | 3.6 | 0.000 / no | no / 35 / 1.01 / 0 | 5.96/6.58 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- hwt_light+hwt_light53: cab -0.16/0.70 deg, box -0.14/1.03 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- hwt_articulated: cab -0.14/0.72 deg, box -0.15/1.04 deg, ref h 0.74 m, hub gap 0.52/- m, coupled -, nodes 442/None, mass 13337/- kg
- stock t82+dryvan: cab -0.46/0.44 deg, box -0.21/0.78 deg, ref h 0.75 m, hub gap 0.52/0.52 m, coupled yes, nodes 1139/754, mass 6924/6566 kg

