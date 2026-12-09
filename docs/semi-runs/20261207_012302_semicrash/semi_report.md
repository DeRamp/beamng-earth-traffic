# Semi bench report: 20261207_012302_semicrash

- level /levels/west_coast_usa/main.level.json, game 0.40.6.0.312033, hwTraffic_main loaded: False (must be False), active mods ['beamng_earth', 'hwt_semi_proto', 'hwtraffic', 'hwtrafficdev']
- route 3208 m from node DR311_2 (33.3 m/s), other vehicles at start 0, fps limits on: none (reason {'vsync': False, 'backgroundCap': 30, 'fpsCap': 0, 'windowFocused': True, 'backgroundActive': False, 'foregroundCap': 60, 'vr': False, 'foregroundActive': False})
- engine metric keys (45): AssetSystem, Audio, BookKeeping, Crowd, FPSLimiter, FileWatchers, FramePresent, FrameSecondary, Input, Lua, LuaGC, LuaPre, Middle, Multiplayer, Other, OtherRender, PhysicsAndVLUA, PhysicsBeams, PhysicsLights, PhysicsNodes, PhysicsOther, PhysicsState, Pool, PostRender, PreRender, Render, RenderMisc, RenderReflections, RenderShadows, Replay, SaveData, TextureCooker, ThirdParties, Ticking, UIframeJSmain, UIframeJSvehicles, UIimgui, UImenuCompositor, UImsgLoop, UIpixelsToGPU, WaitNextFrame, physAvailable, physUsed, virtAvailable, virtUsed
- render triangles / draw calls: not exposed by this game build ($GFXDeviceStatistics reads -1, also with the GPU timing overlay on; Engine.Render has no getter): tris and draws columns stay empty

## Crash: car at 100 km/h into a parked stock pair (semi-crash)

| mode | valid | impact km/h | exploded | coupled before/after/throughout | hitch max m | vehicle | broken beams (new / total) | max node rel speed m/s | stretch | NaN | frame ms p95 / max |
|---|---|---|---|---|---|---|---|---|---|---|---|
| rear (aim 0.6 deg, straight True tol 4) | False | 84 | False | False/False/False | 0.49 | car | 45 / 1375 | 27.0 | 1.00 | False | 6.65 / 7.39 |
| rear (aim 0.6 deg, straight True tol 4) | False | 84 | False | False/False/False | 0.49 | tractor | 0 / 6645 | 6.8 | 1.00 | False | 6.65 / 7.39 |
| rear (aim 0.6 deg, straight True tol 4) | False | 84 | False | False/False/False | 0.49 | trailer | 0 / 3945 | 20.2 | 1.00 | False | 6.65 / 7.39 |
| front (aim 0.7 deg, straight True tol 4) | True | 85 | False | False/False/False | 0.49 | car | 26 / 1375 | 49.2 | 1.00 | False | 7.11 / 7.56 |
| front (aim 0.7 deg, straight True tol 4) | True | 85 | False | False/False/False | 0.49 | tractor | 0 / 6645 | 29.7 | 1.00 | False | 7.11 / 7.56 |
| front (aim 0.7 deg, straight True tol 4) | True | 85 | False | False/False/False | 0.49 | trailer | 0 / 3945 | 4.9 | 1.00 | False | 7.11 / 7.56 |

Explosion rule: any NaN, a node > 150 m/s relative to its body, or the 90th-percentile node distance from the origin 1.5x its rest value. valid False (impact < 85 km/h, no impact, or not on a straight): rerun before reading. "coupled" = the engine coupler link and kingpin within 0.15 m.

