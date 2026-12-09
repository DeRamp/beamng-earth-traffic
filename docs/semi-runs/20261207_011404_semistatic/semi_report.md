# Semi bench report: 20261207_011404_semistatic

- level /levels/west_coast_usa/main.level.json, game 0.40.6.0.312033, hwTraffic_main loaded: False (must be False), active mods ['beamng_earth', 'hwtraffic', 'hwtrafficdev']
- route 3208 m from node DR311_2 (33.3 m/s), other vehicles at start 0, fps limits on: none (reason {'vsync': False, 'backgroundCap': 30, 'fpsCap': 0, 'windowFocused': True, 'backgroundActive': False, 'foregroundCap': 60, 'vr': False, 'foregroundActive': False})
- engine metric keys (45): AssetSystem, Audio, BookKeeping, Crowd, FPSLimiter, FileWatchers, FramePresent, FrameSecondary, Input, Lua, LuaGC, LuaPre, Middle, Multiplayer, Other, OtherRender, PhysicsAndVLUA, PhysicsBeams, PhysicsLights, PhysicsNodes, PhysicsOther, PhysicsState, Pool, PostRender, PreRender, Render, RenderMisc, RenderReflections, RenderShadows, Replay, SaveData, TextureCooker, ThirdParties, Ticking, UIframeJSmain, UIframeJSvehicles, UIimgui, UImenuCompositor, UImsgLoop, UIpixelsToGPU, WaitNextFrame, physAvailable, physUsed, virtAvailable, virtUsed
- render triangles / draw calls: not exposed by this game build ($GFXDeviceStatistics reads -1, also with the GPU timing overlay on; Engine.Render has no getter): tris and draws columns stay empty

## Static: 5 vehicles in view (semi-static)

| phase | frames | ms mean | ms p95 | phys mean | GPU | render | tris (M) | shadow tris (M) | draws | in view |
|---|---|---|---|---|---|---|---|---|---|---|
| static_none_run | 3847 | 5.22 | 5.40 | 0.00 | 3.72 | 3.78 | - | - | - | 0.0 |
| static_none_paused | 3856 | 5.21 | 5.38 | 0.00 | 3.74 | 3.83 | - | - | - | 0.0 |
| static_pair_run | 2400 | 8.36 | 8.90 | 0.77 | 4.44 | 5.38 | - | - | - | 5.0 |
| static_pair_paused | 2745 | 7.32 | 7.93 | 0.76 | 4.40 | 4.74 | - | - | - | 5.0 |
| static_van_run | 3564 | 5.64 | 6.21 | 0.16 | 3.81 | 3.59 | - | - | - | 5.0 |
| static_van_paused | 3825 | 5.26 | 5.68 | 0.18 | 3.79 | 3.52 | - | - | - | 5.0 |
| static_none_b_run | 3857 | 5.21 | 5.39 | 0.00 | 3.59 | 3.75 | - | - | - | 0.0 |
| static_none_b_paused | 3860 | 5.21 | 5.38 | 0.00 | 3.56 | 3.78 | - | - | - | 0.0 |

- pair: per vehicle (vs empty view, same camera): tris -, draw calls -, GPU 0.132 ms (paused), frame 0.422 ms paused / 0.629 ms running; in view 5.0/5; spawn errors None
- van: per vehicle (vs empty view, same camera): tris -, draw calls -, GPU 0.010 ms (paused), frame 0.009 ms paused / 0.085 ms running; in view 5.0/5; spawn errors None

