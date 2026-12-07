# Semi bench report: 20261207_013602_semistatic

- level /levels/west_coast_usa/main.level.json, game 0.40.6.0.312033, hwTraffic_main loaded: False (must be False), active mods ['beamng_earth', 'hwt_semi_proto', 'hwtraffic', 'hwtrafficdev']
- route 3208 m from node DR311_2 (33.3 m/s), other vehicles at start 0, fps limits on: none (reason {'vsync': False, 'backgroundCap': 30, 'fpsCap': 0, 'windowFocused': True, 'backgroundActive': False, 'foregroundCap': 60, 'vr': False, 'foregroundActive': False})
- engine metric keys (45): AssetSystem, Audio, BookKeeping, Crowd, FPSLimiter, FileWatchers, FramePresent, FrameSecondary, Input, Lua, LuaGC, LuaPre, Middle, Multiplayer, Other, OtherRender, PhysicsAndVLUA, PhysicsBeams, PhysicsLights, PhysicsNodes, PhysicsOther, PhysicsState, Pool, PostRender, PreRender, Render, RenderMisc, RenderReflections, RenderShadows, Replay, SaveData, TextureCooker, ThirdParties, Ticking, UIframeJSmain, UIframeJSvehicles, UIimgui, UImenuCompositor, UImsgLoop, UIpixelsToGPU, WaitNextFrame, physAvailable, physUsed, virtAvailable, virtUsed
- render triangles / draw calls: not exposed by this game build ($GFXDeviceStatistics reads -1, also with the GPU timing overlay on; Engine.Render has no getter): tris and draws columns stay empty

## Static: 5 vehicles in view (semi-static)

| phase | frames | ms mean | ms p95 | phys mean | GPU | render | tris (M) | shadow tris (M) | draws | in view |
|---|---|---|---|---|---|---|---|---|---|---|
| static_none_run | 3852 | 5.21 | 5.38 | 0.00 | 3.96 | 3.78 | - | - | - | 0.0 |
| static_none_paused | 3842 | 5.21 | 5.39 | 0.00 | 3.94 | 3.80 | - | - | - | 0.0 |
| static_pair_run | 2383 | 8.43 | 8.91 | 0.78 | 4.62 | 5.44 | - | - | - | 5.0 |
| static_pair_paused | 2728 | 7.38 | 7.98 | 0.77 | 4.59 | 4.82 | - | - | - | 5.0 |
| static_van_run | 3538 | 5.68 | 6.33 | 0.16 | 3.99 | 3.61 | - | - | - | 5.0 |
| static_van_paused | 3828 | 5.26 | 5.60 | 0.19 | 3.98 | 3.47 | - | - | - | 5.0 |
| static_none_b_run | 3854 | 5.21 | 5.39 | 0.00 | 3.88 | 3.79 | - | - | - | 0.0 |
| static_none_b_paused | 3859 | 5.21 | 5.38 | 0.00 | 3.85 | 3.81 | - | - | - | 0.0 |

- pair: per vehicle (vs empty view, same camera): tris -, draw calls -, GPU 0.130 ms (paused), frame 0.433 ms paused / 0.644 ms running; in view 5.0/5; spawn errors None
- van: per vehicle (vs empty view, same camera): tris -, draw calls -, GPU 0.010 ms (paused), frame 0.010 ms paused / 0.094 ms running; in view 5.0/5; spawn errors None

