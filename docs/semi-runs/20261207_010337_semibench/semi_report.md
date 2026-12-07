# Semi bench report: 20261207_010337_semibench

- level /levels/west_coast_usa/main.level.json, game 0.40.6.0.312033, hwTraffic_main loaded: False (must be False), active mods ['beamng_earth', 'hwtraffic', 'hwtrafficdev']
- route 3208 m from node DR311_2 (33.3 m/s), other vehicles at start 0, fps limits on: none (reason {'vsync': False, 'backgroundCap': 30, 'fpsCap': 0, 'windowFocused': True, 'backgroundActive': False, 'foregroundCap': 60, 'vr': False, 'foregroundActive': False})
- engine metric keys (45): AssetSystem, Audio, BookKeeping, Crowd, FPSLimiter, FileWatchers, FramePresent, FrameSecondary, Input, Lua, LuaGC, LuaPre, Middle, Multiplayer, Other, OtherRender, PhysicsAndVLUA, PhysicsBeams, PhysicsLights, PhysicsNodes, PhysicsOther, PhysicsState, Pool, PostRender, PreRender, Render, RenderMisc, RenderReflections, RenderShadows, Replay, SaveData, TextureCooker, ThirdParties, Ticking, UIframeJSmain, UIframeJSvehicles, UIimgui, UImenuCompositor, UImsgLoop, UIpixelsToGPU, WaitNextFrame, physAvailable, physUsed, virtAvailable, virtUsed
- render triangles / draw calls: not exposed by this game build ($GFXDeviceStatistics reads -1, also with the GPU timing overlay on; Engine.Render has no getter): tris and draws columns stay empty

## Bench: N vehicles driving under AI (semi-bench)

Empty road baseline (mean of 2 empty phases): frame 5.03 ms mean, 5.31 ms p95, physics 0.00 ms, GPU 3.55 ms. Drift between the two empty phases: 5.21 -> 4.86 ms

| phase | frames | ms mean | ms p95 | sim | phys mean | phys p95 | phys+VLua | GE Lua | render | GPU | GPU wait | tris (M) | draws | coupled | speed m/s | in view | +ms / vehicle | +phys / vehicle | flags |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| empty_a | 5773 | 5.21 | 5.39 | 1.00 | 0.00 | 0.00 | 0.00 | 0.54 | 3.84 | 3.80 | 0.92 | - | - | - | - | 0.0 | - | - |  |
| pair_2 | 5024 | 6.00 | 6.61 | 1.00 | 0.33 | 0.36 | 0.06 | 0.95 | 3.71 | 3.96 | 0.28 | - | - | 1/2 | 10.4 | 1.0 | 0.48 | 0.16 | ! coupled 1/2, out of view, registered 1/2 |
| bobtail_2 | 5036 | 5.97 | 6.83 | 1.00 | 0.26 | 0.30 | 0.05 | 0.91 | 3.85 | 4.12 | 0.28 | - | - | - | 20.7 | 2.0 | 0.47 | 0.13 |  |
| van_2 | 5556 | 5.43 | 6.06 | 1.00 | 0.09 | 0.11 | 0.03 | 0.88 | 3.56 | 3.83 | 0.36 | - | - | - | 21.3 | 2.0 | 0.20 | 0.04 |  |
| car_2 | 5637 | 5.33 | 5.90 | 1.00 | 0.10 | 0.12 | 0.03 | 0.86 | 3.49 | 3.83 | 0.39 | - | - | - | 21.2 | 2.0 | 0.15 | 0.05 |  |
| pair_4 | 3847 | 7.82 | 8.62 | 1.00 | 0.67 | 0.74 | 0.13 | 1.18 | 4.76 | 4.20 | 0.29 | - | - | 4/4 | 18.5 | 3.0 | 0.70 | 0.17 | ! out of view |
| bobtail_4 | 4220 | 7.13 | 7.81 | 1.00 | 0.50 | 0.56 | 0.08 | 1.11 | 4.42 | 4.04 | 0.28 | - | - | - | 20.7 | 3.0 | 0.52 | 0.13 | ! out of view |
| van_4 | 4921 | 6.12 | 6.92 | 1.00 | 0.15 | 0.18 | 0.04 | 1.09 | 3.80 | 3.77 | 0.28 | - | - | - | 21.3 | 3.0 | 0.27 | 0.04 | ! out of view |
| car_4 | 5020 | 5.99 | 6.65 | 1.00 | 0.18 | 0.21 | 0.04 | 1.07 | 3.68 | 3.82 | 0.27 | - | - | - | 21.2 | 3.0 | 0.24 | 0.04 | ! out of view |
| pair_6 | 3243 | 9.29 | 10.09 | 1.00 | 1.01 | 1.20 | 0.19 | 1.42 | 5.46 | 4.40 | 0.30 | - | - | 6/6 | 18.5 | 4.0 | 0.71 | 0.17 | ! out of view |
| bobtail_6 | 3569 | 8.43 | 9.18 | 1.00 | 0.78 | 0.92 | 0.13 | 1.33 | 5.06 | 4.13 | 0.30 | - | - | - | 20.7 | 4.0 | 0.57 | 0.13 | ! out of view |
| van_6 | 4372 | 6.87 | 7.61 | 1.00 | 0.23 | 0.27 | 0.07 | 1.29 | 4.15 | 3.79 | 0.29 | - | - | - | 21.1 | 4.0 | 0.31 | 0.04 | ! out of view |
| car_6 | 4487 | 6.71 | 7.42 | 1.00 | 0.27 | 0.31 | 0.06 | 1.28 | 3.99 | 3.80 | 0.28 | - | - | - | 21.1 | 4.0 | 0.28 | 0.04 | ! out of view |
| empty_b | 6196 | 4.86 | 5.22 | 1.00 | 0.00 | 0.00 | 0.00 | 0.58 | 3.46 | 3.30 | 0.77 | - | - | - | - | 0.0 | - | - |  |

