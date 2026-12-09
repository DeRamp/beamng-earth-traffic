# Semi bench report: 20261207_012618_semibench

- level /levels/west_coast_usa/main.level.json, game 0.40.6.0.312033, hwTraffic_main loaded: False (must be False), active mods ['beamng_earth', 'hwt_semi_proto', 'hwtraffic', 'hwtrafficdev']
- route 3208 m from node DR311_2 (33.3 m/s), other vehicles at start 0, fps limits on: none (reason {'vsync': False, 'backgroundCap': 30, 'fpsCap': 0, 'windowFocused': True, 'backgroundActive': False, 'foregroundCap': 60, 'vr': False, 'foregroundActive': False})
- engine metric keys (45): AssetSystem, Audio, BookKeeping, Crowd, FPSLimiter, FileWatchers, FramePresent, FrameSecondary, Input, Lua, LuaGC, LuaPre, Middle, Multiplayer, Other, OtherRender, PhysicsAndVLUA, PhysicsBeams, PhysicsLights, PhysicsNodes, PhysicsOther, PhysicsState, Pool, PostRender, PreRender, Render, RenderMisc, RenderReflections, RenderShadows, Replay, SaveData, TextureCooker, ThirdParties, Ticking, UIframeJSmain, UIframeJSvehicles, UIimgui, UImenuCompositor, UImsgLoop, UIpixelsToGPU, WaitNextFrame, physAvailable, physUsed, virtAvailable, virtUsed
- render triangles / draw calls: not exposed by this game build ($GFXDeviceStatistics reads -1, also with the GPU timing overlay on; Engine.Render has no getter): tris and draws columns stay empty

## Bench: N vehicles driving under AI (semi-bench)

Empty road baseline (mean of 2 empty phases): frame 5.21 ms mean, 5.40 ms p95, physics 0.00 ms, GPU 3.73 ms. Drift between the two empty phases: 5.22 -> 5.21 ms

| phase | frames | ms mean | ms p95 | sim | phys mean | phys p95 | phys+VLua | GE Lua | render | GPU | GPU wait | tris (M) | draws | coupled | speed m/s | in view | +ms / vehicle | +phys / vehicle | flags |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| empty_a | 5772 | 5.22 | 5.42 | 1.00 | 0.00 | 0.00 | 0.00 | 0.56 | 3.82 | 3.91 | 0.89 | - | - | - | - | 0.0 | - | - |  |
| pair_2 | 4540 | 6.62 | 7.31 | 1.00 | 0.34 | 0.39 | 0.07 | 0.99 | 4.23 | 4.39 | 0.28 | - | - | 2/2 | 18.5 | 2.0 | 0.70 | 0.17 |  |
| bobtail_2 | 4992 | 6.02 | 6.79 | 1.00 | 0.26 | 0.29 | 0.05 | 0.91 | 3.91 | 4.30 | 0.28 | - | - | - | 20.7 | 2.0 | 0.40 | 0.13 |  |
| van_2 | 5566 | 5.41 | 6.03 | 1.00 | 0.09 | 0.11 | 0.03 | 0.87 | 3.57 | 4.15 | 0.37 | - | - | - | 21.2 | 2.0 | 0.10 | 0.04 |  |
| car_2 | 5621 | 5.36 | 5.88 | 1.00 | 0.11 | 0.12 | 0.03 | 0.87 | 3.50 | 4.11 | 0.35 | - | - | - | 21.3 | 2.0 | 0.07 | 0.05 |  |
| pair_4 | 3781 | 7.95 | 8.66 | 1.00 | 0.67 | 0.74 | 0.13 | 1.19 | 4.86 | 4.54 | 0.29 | - | - | 4/4 | 18.5 | 3.0 | 0.68 | 0.17 | ! out of view |
| bobtail_4 | 4144 | 7.26 | 7.99 | 1.00 | 0.51 | 0.57 | 0.09 | 1.12 | 4.50 | 4.36 | 0.29 | - | - | - | 20.7 | 3.0 | 0.51 | 0.13 | ! out of view |
| van_4 | 4895 | 6.14 | 6.96 | 1.00 | 0.15 | 0.18 | 0.05 | 1.10 | 3.81 | 4.07 | 0.28 | - | - | - | 21.3 | 3.0 | 0.23 | 0.04 | ! out of view |
| car_4 | 4984 | 6.04 | 6.70 | 1.00 | 0.19 | 0.21 | 0.04 | 1.08 | 3.70 | 4.09 | 0.27 | - | - | - | 21.2 | 3.0 | 0.21 | 0.05 | ! out of view |
| pair_6 | 3214 | 9.36 | 10.03 | 1.00 | 1.03 | 1.20 | 0.20 | 1.42 | 5.51 | 4.62 | 0.30 | - | - | 6/6 | 18.5 | 4.0 | 0.69 | 0.17 | ! out of view |
| bobtail_6 | 3574 | 8.43 | 9.29 | 1.00 | 0.78 | 0.89 | 0.13 | 1.34 | 5.06 | 4.33 | 0.30 | - | - | - | 20.7 | 4.0 | 0.54 | 0.13 | ! out of view |
| van_6 | 4374 | 6.88 | 7.66 | 1.00 | 0.23 | 0.26 | 0.07 | 1.30 | 4.15 | 4.05 | 0.29 | - | - | - | 21.3 | 4.0 | 0.28 | 0.04 | ! out of view |
| car_6 | 4444 | 6.77 | 7.53 | 1.00 | 0.27 | 0.31 | 0.06 | 1.29 | 4.04 | 4.06 | 0.29 | - | - | - | 21.2 | 4.0 | 0.26 | 0.04 | ! out of view |
| empty_b | 5774 | 5.21 | 5.38 | 1.00 | 0.00 | 0.00 | 0.00 | 0.61 | 3.76 | 3.54 | 1.06 | - | - | - | - | 0.0 | - | - |  |

