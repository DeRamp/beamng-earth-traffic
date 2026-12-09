# runs/20261207_060300_semiprotobenchab

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.21 / 5.42 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 5.22 / 5.49 | 0.00 | 1.000 | - | - | - |
| 2 | stock t82+dryvan | 7.40 / 8.15 | 0.37 | 1.000 | 2/2 | 1.9 | 58.4 |
| 2 | hwt_light+hwt_light53 | 6.37 / 7.28 | 0.08 | 1.000 | 2/2 | 2.0 | 63.8 |
| 2 | hwt_light pair, all meshes | 6.42 / 7.23 | 0.08 | 1.000 | 2/2 | 2.0 | 62.6 |
| 2 | hwt_light pair, shell only | 6.26 / 7.13 | 0.07 | 1.000 | 2/2 | 2.0 | 64.2 |
| 2 | hwt_articulated | 6.14 / 7.13 | 0.06 | 1.000 | 0/0 | 2.0 | 64.1 |
| 2 | hwt_articulated, all meshes | 6.17 / 7.16 | 0.06 | 1.000 | 0/0 | 2.0 | 64.1 |
| 2 | hwt_articulated, shell only | 5.97 / 6.99 | 0.06 | 1.000 | 0/0 | 2.0 | 64.2 |
| 2 | hwt_articulated, box body | 6.06 / 7.02 | 0.06 | 1.000 | 0/0 | 2.0 | 64.2 |
| 4 | stock t82+dryvan | 8.92 / 9.86 | 0.71 | 1.000 | 4/4 | 2.9 | 58.6 |
| 4 | hwt_light+hwt_light53 | 7.57 / 8.63 | 0.13 | 1.000 | 4/4 | 3.0 | 63.6 |
| 4 | hwt_light pair, all meshes | 7.63 / 8.62 | 0.14 | 1.000 | 4/4 | 3.0 | 63.7 |
| 4 | hwt_light pair, shell only | 7.45 / 8.47 | 0.13 | 1.000 | 4/4 | 3.0 | 63.7 |
| 4 | hwt_articulated | 7.21 / 8.38 | 0.10 | 1.000 | 0/0 | 3.0 | 64.5 |
| 4 | hwt_articulated, all meshes | 7.38 / 8.44 | 0.10 | 1.000 | 0/0 | 3.0 | 64.2 |
| 4 | hwt_articulated, shell only | 7.03 / 8.04 | 0.10 | 1.000 | 0/0 | 3.0 | 64.1 |
| 4 | hwt_articulated, box body | 7.21 / 8.13 | 0.10 | 1.000 | 0/0 | 3.0 | 64.1 |
| 6 | stock t82+dryvan | 10.49 / 11.45 | 1.07 | 1.000 | 6/6 | 3.9 | 58.6 |
| 6 | hwt_light+hwt_light53 | 8.63 / 9.71 | 0.19 | 1.000 | 6/6 | 4.0 | 63.5 |
| 6 | hwt_light pair, all meshes | 8.81 / 9.85 | 0.19 | 1.000 | 6/6 | 4.0 | 64.2 |
| 6 | hwt_light pair, shell only | 8.54 / 9.54 | 0.18 | 1.000 | 6/6 | 4.0 | 63.6 |
| 6 | hwt_articulated | 8.12 / 9.27 | 0.14 | 1.000 | 0/0 | 4.0 | 64.0 |
| 6 | hwt_articulated, all meshes | 8.29 / 9.49 | 0.14 | 1.000 | 0/0 | 4.0 | 64.1 |
| 6 | hwt_articulated, shell only | 7.94 / 9.12 | 0.13 | 1.000 | 0/0 | 3.9 | 64.2 |
| 6 | hwt_articulated, box body | 8.21 / 9.38 | 0.14 | 1.000 | 0/0 | 3.9 | 64.1 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.867 / 0.177 / 0.342 / 0.133 / 0.236
- hwt_light+hwt_light53: 0.572 / 0.030 / 0.217 / 0.092 / 0.230
- hwt_light pair, all meshes: 0.600 / 0.031 / 0.235 / 0.114 / 0.236
- hwt_light pair, shell only: 0.557 / 0.029 / 0.195 / 0.086 / 0.236
- hwt_articulated: 0.489 / 0.022 / 0.183 / 0.096 / 0.213
- hwt_articulated, all meshes: 0.522 / 0.023 / 0.209 / 0.120 / 0.216
- hwt_articulated, shell only: 0.461 / 0.021 / 0.160 / 0.076 / 0.214
- hwt_articulated, box body: 0.506 / 0.022 / 0.197 / 0.076 / 0.214

