Final config, --full (90 s phases).

# runs/20261207_050634_semiprotobench

## Bench

| N | rig | frame ms mean / p95 | physics ms mean | sim/real | coupled at end | in view | km/h mean |
|---|---|---|---|---|---|---|---|
| 0 | empty_a | 5.22 / 5.47 | 0.00 | 1.000 | - | - | - |
| 0 | empty_b | 4.64 / 4.88 | 0.00 | 1.001 | - | - | - |
| 2 | stock t82+dryvan | 7.36 / 8.19 | 0.47 | 1.000 | 2/2 | 2.0 | 72.7 |
| 2 | hwt_light+hwt_light53 | 6.05 / 7.06 | 0.07 | 1.000 | 2/2 | 2.0 | 74.4 |
| 2 | hwt_articulated | 6.00 / 7.02 | 0.06 | 1.000 | 0/0 | 2.0 | 74.6 |
| 4 | stock t82+dryvan | 8.99 / 9.99 | 0.77 | 1.000 | 4/4 | 3.0 | 72.5 |
| 4 | hwt_light+hwt_light53 | 7.23 / 8.40 | 0.12 | 1.000 | 4/4 | 3.0 | 73.8 |
| 4 | hwt_articulated | 7.14 / 8.32 | 0.10 | 1.000 | 0/0 | 3.0 | 74.2 |
| 6 | stock t82+dryvan | 10.57 / 11.77 | 1.16 | 1.000 | 6/6 | 4.0 | 71.5 |
| 6 | hwt_light+hwt_light53 | 8.43 / 9.93 | 0.18 | 1.000 | 6/6 | 4.0 | 72.9 |
| 6 | hwt_articulated | 8.13 / 9.51 | 0.13 | 1.000 | 0/0 | 4.0 | 73.6 |

Marginal cost per rig (slope over N = 0/2/4/6, ms): frame / physics / render CPU / GPU / GE Lua

- stock t82+dryvan: 0.927 / 0.189 / 0.381 / 0.178 / 0.243
- hwt_light+hwt_light53: 0.583 / 0.029 / 0.223 / 0.126 / 0.236
- hwt_articulated: 0.537 / 0.022 / 0.222 / 0.130 / 0.221

