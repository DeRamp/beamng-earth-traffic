# runs/20261207_043543_semiprotobenchab

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.21 / 5.44 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 5.22 / 5.47 | 0.00 | 1.000 | - | - | - |
| 2 | stock t82+dryvan | 7.24 / 7.86 | 0.36 | 1.000 | 2/2 | 1.9 | 58.7 |
| 2 | hwt_light+hwt_light53 | 6.30 / 7.13 | 0.07 | 1.000 | 2/2 | 2.0 | 63.7 |
| 2 | hwt_light pair, all meshes | 6.34 / 7.12 | 0.07 | 1.000 | 2/2 | 2.0 | 63.7 |
| 2 | hwt_light pair, shell only | 6.35 / 7.29 | 0.08 | 1.000 | 2/2 | 2.0 | 63.8 |
| 2 | hwt_articulated | 6.07 / 6.98 | 0.06 | 1.000 | 0/0 | 2.0 | 64.2 |
| 2 | hwt_articulated, all meshes | 6.33 / 7.25 | 0.06 | 1.000 | 0/0 | 2.0 | 64.2 |
| 2 | hwt_articulated, shell only | 6.11 / 7.03 | 0.06 | 1.000 | 0/0 | 2.0 | 64.2 |
| 4 | stock t82+dryvan | 8.92 / 9.86 | 0.72 | 1.000 | 4/4 | 2.9 | 58.5 |
| 4 | hwt_light+hwt_light53 | 7.58 / 8.63 | 0.13 | 1.000 | 4/4 | 3.0 | 63.6 |
| 4 | hwt_light pair, all meshes | 7.64 / 8.59 | 0.13 | 1.000 | 4/4 | 3.0 | 63.6 |
| 4 | hwt_light pair, shell only | 7.40 / 8.34 | 0.13 | 1.000 | 4/4 | 3.0 | 63.2 |
| 4 | hwt_articulated | 7.22 / 8.21 | 0.10 | 1.000 | 0/0 | 3.0 | 64.0 |
| 4 | hwt_articulated, all meshes | 7.35 / 8.28 | 0.10 | 1.000 | 0/0 | 3.0 | 64.1 |
| 4 | hwt_articulated, shell only | 7.03 / 8.03 | 0.09 | 1.000 | 0/0 | 3.0 | 64.6 |
| 6 | stock t82+dryvan | 10.45 / 11.40 | 1.09 | 1.000 | 6/6 | 3.9 | 58.5 |
| 6 | hwt_light+hwt_light53 | 8.70 / 9.76 | 0.19 | 1.000 | 6/6 | 4.0 | 63.5 |
| 6 | hwt_light pair, all meshes | 8.87 / 9.98 | 0.20 | 1.000 | 6/6 | 4.0 | 63.6 |
| 6 | hwt_light pair, shell only | 8.51 / 9.61 | 0.18 | 1.000 | 6/6 | 4.0 | 63.7 |
| 6 | hwt_articulated | 8.20 / 9.33 | 0.14 | 1.000 | 0/0 | 4.0 | 64.1 |
| 6 | hwt_articulated, all meshes | 8.41 / 9.59 | 0.15 | 1.000 | 0/0 | 4.0 | 64.0 |
| 6 | hwt_articulated, shell only | 8.00 / 9.18 | 0.13 | 1.000 | 0/0 | 3.9 | 64.2 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.868 / 0.182 / 0.349 / 0.104 / 0.231
- hwt_light+hwt_light53: 0.586 / 0.031 / 0.228 / 0.055 / 0.233
- hwt_light pair, all meshes: 0.613 / 0.032 / 0.247 / 0.082 / 0.237
- hwt_light pair, shell only: 0.546 / 0.029 / 0.193 / 0.049 / 0.232
- hwt_articulated: 0.505 / 0.022 / 0.201 / 0.064 / 0.215
- hwt_articulated, all meshes: 0.530 / 0.023 / 0.221 / 0.088 / 0.215
- hwt_articulated, shell only: 0.463 / 0.021 / 0.166 / 0.057 / 0.212

