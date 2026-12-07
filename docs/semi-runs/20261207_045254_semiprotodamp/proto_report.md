Front damper sweep: lpair = 9000 Ns/m (default), j1 = 15000, j2 = 22000. No effect on the landing pitch; kept 9000.

# runs/20261207_045254_semiprotodamp

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| hwt_light+hwt_light53 | jump | ok | 104.6 | 54.1 | 102.8 | apex cab 1.47 m / box 1.29 m, pitch 8.1/3.3 deg, v after 100 km/h, up end 1.00 | 3.0/2.2 | 10.8/5.1 | 2.1 | 0.000 / no | no / 34 / 1.02 / 0 | 5.44/6.20 | 1.000 |
| hwt_light+hwt_light53 | brake | ok | 102.7 | 54.0 | 102.7 | stop 62.4 m (at 100: 59.1 m, 6.53 m/s2), heading 1.0 deg, drift 0.36 m | 1.0/0.8 | 15.7/5.0 | 0.9 | 0.000 / no | no / 29 / 1.01 / 0 | 5.45/6.32 | 1.000 |
| hwt_light+hwt_light53 | lane | ok | 103.1 | 54.0 | 102.7 | shift 3.39 m, art peaks 11, art end 0.46 | 1.8/1.9 | 7.2/3.8 | 1.6 | 0.000 / no | no / 30 / 1.01 / 0 | 5.47/6.24 | 1.000 |
| light pair, front damper 15000 | jump | ok | 104.6 | 54.0 | 102.7 | apex cab 1.47 m / box 1.29 m, pitch 8.1/3.2 deg, v after 100 km/h, up end 1.00 | 2.6/2.1 | 11.2/4.5 | 1.5 | 0.000 / no | no / 36 / 1.01 / 0 | 5.46/6.21 | 1.000 |
| light pair, front damper 15000 | brake | ok | 102.8 | 54.0 | 102.8 | stop 62.4 m (at 100: 59.1 m, 6.53 m/s2), heading 0.7 deg, drift 0.37 m | 0.9/0.8 | 10.3/5.0 | 1.1 | 0.000 / no | no / 28 / 1.01 / 0 | 5.49/6.29 | 1.000 |
| light pair, front damper 15000 | lane | ok | 103.1 | 54.0 | 102.7 | shift 3.40 m, art peaks 12, art end 0.47 | 1.7/1.9 | 7.4/4.0 | 1.6 | 0.000 / no | no / 29 / 1.01 / 0 | 5.49/6.26 | 1.000 |
| light pair, front damper 22000 | jump | ok | 104.5 | 54.1 | 102.7 | apex cab 1.47 m / box 1.30 m, pitch 7.8/3.2 deg, v after 100 km/h, up end 1.00 | 2.3/2.2 | 11.0/4.6 | 1.2 | 0.000 / no | no / 34 / 1.02 / 0 | 5.43/6.29 | 1.000 |
| light pair, front damper 22000 | brake | ok | 102.7 | 54.0 | 102.7 | stop 62.3 m (at 100: 59.1 m, 6.53 m/s2), heading 1.3 deg, drift 0.37 m | 1.0/0.8 | 10.1/5.6 | 1.0 | 0.000 / no | no / 28 / 1.01 / 0 | 5.50/6.31 | 1.000 |
| light pair, front damper 22000 | lane | ok | 103.1 | 54.0 | 102.8 | shift 3.42 m, art peaks 12, art end 0.46 | 1.7/1.9 | 7.4/3.8 | 1.7 | 0.000 / no | no / 29 / 1.01 / 0 | 5.70/6.58 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- hwt_light+hwt_light53: cab -0.16/0.69 deg, box -0.14/1.03 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- light pair, front damper 15000: cab -0.15/0.64 deg, box -0.13/1.01 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- light pair, front damper 22000: cab -0.15/0.64 deg, box -0.14/1.03 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg

