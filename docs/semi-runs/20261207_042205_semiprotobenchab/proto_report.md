# runs/20261207_042205_semiprotobenchab

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.23 / 5.53 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 5.22 / 5.45 | 0.00 | 1.000 | - | - | - |
| 2 | stock t82+dryvan | 7.34 / 8.19 | 0.36 | 1.000 | 2/2 | 1.9 | 58.5 |
| 2 | hwt_light+hwt_light53 | 6.33 / 7.09 | 0.07 | 1.000 | 2/2 | 2.0 | 63.7 |
| 2 | hwt_light pair, all meshes | 6.36 / 7.14 | 0.08 | 1.000 | 2/2 | 2.0 | 63.9 |
| 2 | hwt_articulated | 6.11 / 7.04 | 0.06 | 1.000 | 0/0 | 2.0 | 64.6 |
| 2 | hwt_articulated, all meshes | 6.18 / 7.10 | 0.06 | 1.000 | 0/0 | 2.0 | 64.2 |
| 4 | stock t82+dryvan | 8.94 / 9.75 | 0.72 | 1.000 | 4/4 | 2.9 | 58.5 |
| 4 | hwt_light+hwt_light53 | 7.53 / 8.51 | 0.13 | 1.000 | 4/4 | 3.0 | 63.7 |
| 4 | hwt_light pair, all meshes | 7.58 / 8.58 | 0.13 | 1.000 | 4/4 | 3.0 | 63.5 |
| 4 | hwt_articulated | 7.24 / 8.18 | 0.10 | 1.000 | 0/0 | 2.9 | 64.1 |
| 4 | hwt_articulated, all meshes | 7.36 / 8.46 | 0.10 | 1.000 | 0/0 | 3.0 | 64.0 |
| 6 | stock t82+dryvan | 10.41 / 11.51 | 1.09 | 1.000 | 6/6 | 3.9 | 58.4 |
| 6 | hwt_light+hwt_light53 | 8.67 / 9.70 | 0.19 | 1.000 | 6/6 | 4.0 | 63.6 |
| 6 | hwt_light pair, all meshes | 8.80 / 9.85 | 0.19 | 1.000 | 6/6 | 4.0 | 63.7 |
| 6 | hwt_articulated | 8.22 / 9.42 | 0.14 | 1.000 | 0/0 | 3.9 | 64.3 |
| 6 | hwt_articulated, all meshes | 8.38 / 9.43 | 0.14 | 1.000 | 0/0 | 4.0 | 64.5 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.858 / 0.182 / 0.333 / 0.063 / 0.233
- hwt_light+hwt_light53: 0.578 / 0.030 / 0.220 / 0.017 / 0.231
- hwt_light pair, all meshes: 0.597 / 0.032 / 0.234 / 0.045 / 0.235
- hwt_articulated: 0.506 / 0.022 / 0.198 / 0.019 / 0.216
- hwt_articulated, all meshes: 0.532 / 0.023 / 0.219 / 0.046 / 0.216

