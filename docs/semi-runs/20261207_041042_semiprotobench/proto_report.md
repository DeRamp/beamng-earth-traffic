# runs/20261207_041042_semiprotobench

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.22 / 5.44 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 5.22 / 5.44 | 0.00 | 1.000 | - | - | - |
| 2 | stock t82+dryvan | 7.34 / 8.07 | 0.37 | 1.000 | 2/2 | 1.9 | 58.7 |
| 2 | hwt_light+hwt_light53 | 6.30 / 7.08 | 0.07 | 1.000 | 2/2 | 2.0 | 63.8 |
| 2 | hwt_articulated | 6.09 / 7.05 | 0.06 | 1.000 | 0/0 | 2.0 | 64.1 |
| 4 | stock t82+dryvan | 8.87 / 9.65 | 0.70 | 1.000 | 4/4 | 2.9 | 57.6 |
| 4 | hwt_light+hwt_light53 | 7.50 / 8.51 | 0.13 | 1.000 | 4/4 | 3.0 | 63.7 |
| 4 | hwt_articulated | 7.22 / 8.15 | 0.10 | 1.000 | 0/0 | 3.0 | 64.0 |
| 6 | stock t82+dryvan | 10.40 / 11.47 | 1.10 | 1.000 | 6/6 | 3.9 | 58.5 |
| 6 | hwt_light+hwt_light53 | 8.69 / 9.69 | 0.19 | 1.000 | 6/6 | 4.0 | 63.6 |
| 6 | hwt_articulated | 8.19 / 9.30 | 0.14 | 1.000 | 0/0 | 3.9 | 64.2 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.854 / 0.181 / 0.335 / 0.103 / 0.231
- hwt_light+hwt_light53: 0.581 / 0.030 / 0.225 / 0.048 / 0.231
- hwt_articulated: 0.503 / 0.022 / 0.197 / 0.049 / 0.214

