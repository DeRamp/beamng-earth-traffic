# runs/20261207_030130_semiprotobench

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.22 / 5.45 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 5.23 / 5.52 | 0.00 | 1.000 | - | - | - |
| 2 | stock t82+dryvan | 6.99 / 7.57 | 0.37 | 1.000 | 2/2 | 1.9 | 58.6 |
| 2 | hwt_light+hwt_light53 | 6.02 / 6.84 | 0.08 | 1.000 | 2/2 | 2.0 | 63.6 |
| 2 | hwt_articulated | 5.84 / 6.86 | 0.06 | 1.000 | 0/0 | 2.0 | 64.7 |
| 4 | stock t82+dryvan | 8.25 / 8.91 | 0.71 | 1.000 | 4/4 | 2.9 | 58.3 |
| 4 | hwt_light+hwt_light53 | 6.94 / 7.67 | 0.13 | 1.000 | 4/4 | 3.0 | 63.6 |
| 4 | hwt_articulated | 6.57 / 7.35 | 0.10 | 1.000 | 0/0 | 2.9 | 64.2 |
| 6 | stock t82+dryvan | 9.44 / 10.11 | 1.06 | 1.000 | 6/6 | 3.9 | 58.5 |
| 6 | hwt_light+hwt_light53 | 7.77 / 8.54 | 0.19 | 1.000 | 6/6 | 4.0 | 62.8 |
| 6 | hwt_articulated | 7.29 / 8.17 | 0.14 | 1.000 | 0/0 | 4.0 | 64.0 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.696 / 0.175 / 0.346 / 0.125 / 0.088
- hwt_light+hwt_light53: 0.428 / 0.031 / 0.238 / 0.102 / 0.083
- hwt_articulated: 0.346 / 0.022 / 0.216 / 0.101 / 0.061

