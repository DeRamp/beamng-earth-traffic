# runs/20261207_031232_semiprotobench

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.22 / 5.48 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 5.22 / 5.44 | 0.00 | 1.000 | - | - | - |
| 2 | stock t82+dryvan | 7.38 / 8.04 | 0.37 | 1.000 | 2/2 | 1.9 | 58.4 |
| 2 | hwt_light+hwt_light53 | 6.36 / 7.13 | 0.07 | 1.000 | 2/2 | 2.0 | 64.1 |
| 2 | hwt_articulated | 6.12 / 7.05 | 0.06 | 1.000 | 0/0 | 2.0 | 64.1 |
| 4 | stock t82+dryvan | 8.98 / 9.75 | 0.72 | 1.000 | 4/4 | 2.9 | 58.4 |
| 4 | hwt_light+hwt_light53 | 7.63 / 8.61 | 0.13 | 1.000 | 4/4 | 3.0 | 63.6 |
| 4 | hwt_articulated | 7.34 / 8.42 | 0.10 | 1.000 | 0/0 | 3.0 | 64.0 |
| 6 | stock t82+dryvan | 10.43 / 11.38 | 1.09 | 1.000 | 6/6 | 3.9 | 58.5 |
| 6 | hwt_light+hwt_light53 | 8.82 / 9.83 | 0.19 | 1.000 | 6/6 | 4.0 | 63.5 |
| 6 | hwt_articulated | 8.34 / 9.47 | 0.14 | 1.000 | 0/0 | 3.9 | 64.1 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.862 / 0.180 / 0.340 / 0.114 / 0.235
- hwt_light+hwt_light53: 0.604 / 0.031 / 0.245 / 0.084 / 0.235
- hwt_articulated: 0.529 / 0.023 / 0.220 / 0.078 / 0.215

