Stopped by me after the articulated brake test (ABS on, slip 0.15, 9000/10000/5500 Nm, reaction still on fa6): both rigs braked longer and shook more than without ABS.

# runs/20261207_032534_semiprotodyn

## Driving

| rig | test | valid | vmax km/h | t to 97 | ev km/h | result | max roll cab/box | max yaw rate cab/box deg/s | max art deg | hitch max m / link lost / hinge m | NaN / max node m/s / stretch / broken | frame ms p50/p95 | sim |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| hwt_light+hwt_light53 | lane | ok | 103.1 | 54.1 | 102.7 | shift 3.38 m, art peaks 12, art end 0.44 | 1.8/1.9 | 7.3/4.1 | 1.6 | 0.000 / no | no / 29 / 1.01 / 0 | 5.32/6.19 | 1.000 |
| hwt_light+hwt_light53 | brake | ok | 102.7 | 54.2 | 102.7 | stop 70.9 m (at 100: 67.2 m, 5.74 m/s2), heading -0.3 deg, drift 1.06 m | 1.4/1.5 | 15.2/4.3 | 0.6 | 0.000 / no | no / 29 / 1.01 / 0 | 5.34/6.29 | 1.000 |
| hwt_light+hwt_light53 | jump | ok | 104.6 | 54.1 | 102.7 | apex cab 1.47 m / box 1.30 m, pitch 8.3/3.4 deg, v after 100 km/h, up end 1.00 | 3.1/2.3 | 11.1/5.8 | 2.3 | 0.000 / no | no / 34 / 1.01 / 0 | 5.37/6.25 | 1.000 |
| hwt_articulated | lane | ok | 103.1 | 55.1 | 101.9 | shift 3.44 m, art peaks 12, art end 0.43 | 1.6/2.1 | 7.8/3.9 | 1.7 | hinge 0.001 | no / 30 / 1.00 / 0 | 5.30/6.25 | 1.000 |
| hwt_articulated | brake | ok | 102.0 | 55.2 | 101.9 | stop 67.8 m (at 100: 65.3 m, 5.91 m/s2), heading 2.8 deg, drift 0.82 m | 1.9/3.9 | 18.8/4.1 | 1.1 | hinge 0.003 | no / 29 / 1.00 / 0 | 5.33/6.11 | 1.000 |

Parked settle (after 6 s): cab roll/pitch, box roll/pitch, ref height, hub gap mean, coupled, nodes/mass

- hwt_light+hwt_light53: cab -0.17/0.68 deg, box -0.14/1.03 deg, ref h 0.74 m, hub gap 0.51/0.52 m, coupled yes, nodes 232/220, mass 7200/6500 kg
- hwt_articulated: cab -0.15/0.71 deg, box -0.15/1.04 deg, ref h 0.74 m, hub gap 0.52/- m, coupled -, nodes 442/None, mass 13337/- kg

