# runs/20261207_054340_semiprotobenchab

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.22 / 5.45 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 5.21 / 5.42 | 0.00 | 1.000 | - | - | - |
| 2 | stock t82+dryvan | 6.86 / 7.36 | 0.36 | 1.000 | 2/2 | 1.9 | 59.0 |
| 2 | hwt_light+hwt_light53 | 5.84 / 6.72 | 0.07 | 1.000 | 2/2 | 2.0 | 63.5 |
| 2 | hwt_light pair, all meshes | 5.91 / 6.64 | 0.07 | 1.000 | 2/2 | 2.0 | 63.6 |
| 2 | hwt_light pair, shell only | 5.80 / 6.66 | 0.07 | 1.000 | 2/2 | 2.0 | 63.5 |
| 2 | hwt_articulated | 5.70 / 6.65 | 0.06 | 1.000 | 0/0 | 2.0 | 64.6 |
| 2 | hwt_articulated, all meshes | 5.76 / 6.68 | 0.06 | 1.000 | 0/0 | 2.0 | 64.6 |
| 2 | hwt_articulated, shell only | 5.53 / 6.41 | 0.06 | 1.000 | 0/0 | 2.0 | 64.7 |
| 2 | hwt_articulated, box body | 5.64 / 6.54 | 0.06 | 1.000 | 0/0 | 2.0 | 64.6 |
| 4 | stock t82+dryvan | 8.10 / 8.74 | 0.70 | 1.000 | 4/4 | 2.9 | 58.4 |
| 4 | hwt_light+hwt_light53 | 6.72 / 7.39 | 0.12 | 1.000 | 4/4 | 3.0 | 64.1 |
| 4 | hwt_light pair, all meshes | 6.81 / 7.56 | 0.13 | 1.000 | 4/4 | 3.0 | 61.8 |
| 4 | hwt_light pair, shell only | 6.62 / 7.39 | 0.12 | 1.000 | 4/4 | 3.0 | 63.6 |
| 4 | hwt_articulated | 6.40 / 7.27 | 0.09 | 1.000 | 0/0 | 3.0 | 64.1 |
| 4 | hwt_articulated, all meshes | 6.55 / 7.42 | 0.10 | 1.000 | 0/0 | 3.0 | 64.1 |
| 4 | hwt_articulated, shell only | 6.28 / 7.13 | 0.09 | 1.000 | 0/0 | 3.0 | 64.0 |
| 4 | hwt_articulated, box body | 6.39 / 7.29 | 0.10 | 1.000 | 0/0 | 3.0 | 64.1 |
| 6 | stock t82+dryvan | 9.33 / 9.94 | 1.05 | 1.000 | 6/6 | 3.9 | 58.5 |
| 6 | hwt_light+hwt_light53 | 7.51 / 8.23 | 0.18 | 1.000 | 6/6 | 4.0 | 63.6 |
| 6 | hwt_light pair, all meshes | 7.64 / 8.19 | 0.18 | 1.000 | 6/6 | 4.0 | 63.6 |
| 6 | hwt_light pair, shell only | 7.37 / 8.16 | 0.17 | 1.000 | 6/6 | 4.0 | 63.6 |
| 6 | hwt_articulated | 7.03 / 8.00 | 0.13 | 1.000 | 0/0 | 3.9 | 64.1 |
| 6 | hwt_articulated, all meshes | 7.17 / 7.94 | 0.14 | 1.000 | 0/0 | 4.0 | 64.1 |
| 6 | hwt_articulated, shell only | 6.81 / 7.60 | 0.13 | 1.000 | 0/0 | 4.0 | 64.5 |
| 6 | hwt_articulated, box body | 7.06 / 7.85 | 0.13 | 1.000 | 0/0 | 4.0 | 64.0 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.680 / 0.175 / 0.325 / 0.160 / 0.088
- hwt_light+hwt_light53: 0.388 / 0.028 / 0.204 / 0.109 / 0.080
- hwt_light pair, all meshes: 0.409 / 0.030 / 0.220 / 0.124 / 0.082
- hwt_light pair, shell only: 0.364 / 0.028 / 0.180 / 0.076 / 0.081
- hwt_articulated: 0.307 / 0.021 / 0.178 / 0.082 / 0.058
- hwt_articulated, all meshes: 0.332 / 0.022 / 0.199 / 0.099 / 0.059
- hwt_articulated, shell only: 0.276 / 0.020 / 0.150 / 0.063 / 0.058
- hwt_articulated, box body: 0.314 / 0.021 / 0.181 / 0.070 / 0.062

