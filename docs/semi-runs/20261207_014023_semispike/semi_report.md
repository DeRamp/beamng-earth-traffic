# Semi bench report: 20261207_014023_semispike

- level /levels/west_coast_usa/main.level.json, game 0.40.6.0.312033, hwTraffic_main loaded: False (must be False), active mods ['beamng_earth', 'hwt_semi_proto', 'hwtraffic', 'hwtrafficdev']
- route 3208 m from node DR311_2 (33.3 m/s), other vehicles at start 0, fps limits on: none (reason {'vsync': False, 'backgroundCap': 30, 'fpsCap': 0, 'windowFocused': True, 'backgroundActive': False, 'foregroundCap': 60, 'vr': False, 'foregroundActive': False})
- engine metric keys (45): AssetSystem, Audio, BookKeeping, Crowd, FPSLimiter, FileWatchers, FramePresent, FrameSecondary, Input, Lua, LuaGC, LuaPre, Middle, Multiplayer, Other, OtherRender, PhysicsAndVLUA, PhysicsBeams, PhysicsLights, PhysicsNodes, PhysicsOther, PhysicsState, Pool, PostRender, PreRender, Render, RenderMisc, RenderReflections, RenderShadows, Replay, SaveData, TextureCooker, ThirdParties, Ticking, UIframeJSmain, UIframeJSvehicles, UIimgui, UImenuCompositor, UImsgLoop, UIpixelsToGPU, WaitNextFrame, physAvailable, physUsed, virtAvailable, virtUsed
- render triangles / draw calls: not exposed by this game build ($GFXDeviceStatistics reads -1, also with the GPU timing overlay on; Engine.Render has no getter): tris and draws columns stay empty

## Trailer spike (semi-spike)

- setup: route 2351 m, ramp at 1741 m (ramp speed 22.2 m/s, noRamp None); error None
- coupled: True (1 pairs, 4.5 s)
- clearance A_start: worst trailer wheel margin -4.69 m (> 0 = off the road edge), ground gap min/max 0.52 median, 0.53 max m, overlaps {}, rear axle 14.6 m from the tractor (traffic clears 15 m), coupled True, hitch 0.000 m
- AI drive: 1108 samples, reached 2332 of 2351 m
  - ramp: 307 samples; tractor wheels off road 33 (>1 m 2), trailer wheels off road 35 (>1 m 1); worst margin tractor p95 0.37 / max 1.03, trailer p95 0.43 / max 1.03 m; articulation p95 5.5 deg; speed mean 18.7 m/s; hitch max 0.000 m; off-tracking |trailer - tractor| p95 0.85 / max 1.71 m; decoupled samples 0
  - freeway: 771 samples; tractor wheels off road 0 (>1 m 0), trailer wheels off road 0 (>1 m 0); worst margin tractor p95 -0.46 / max -0.17, trailer p95 -0.59 / max -0.38 m; articulation p95 5.1 deg; speed mean 20.1 m/s; hitch max 0.000 m; off-tracking |trailer - tractor| p95 0.58 / max 1.17 m; decoupled samples 0
- pair B on a 25.2 deg bend (heading change over 60 m) at s 2450; error None
- coupled: True (1 pairs, 4.5 s)
- clearance B_bend: worst trailer wheel margin -0.77 m (> 0 = off the road edge), ground gap min/max 0.53 median, 0.53 max m, overlaps {}, rear axle 14.6 m from the tractor (traffic clears 15 m), coupled True, hitch 0.000 m
- teleport: coupled True (registered True), hitch 0.000 m, tractor moved 148.4 m, trailer moved 148.0 m, tractor-trailer 11.3 m, upright z 1.00, ground gap max 0.53 m, trailer active True
- reset: coupled True (registered True), hitch 0.000 m, tractor moved 0.0 m, trailer moved 0.0 m, tractor-trailer 11.3 m, upright z 1.00, ground gap max 0.53 m, trailer active True
- coupled: True (2 pairs, 4.6 s)
- traffic T1: in traffic True, hasTrailer True, coupled True, joined before coupling False
- traffic T2: in traffic True, hasTrailer False, coupled True, joined before coupling True
- traffic T3: in traffic True, hasTrailer False, coupled None, joined before coupling False
  - trailers in traffic table: False, traffic state on
- respawn T1 (#1): hasTrailer True, speed in first 1.5 s -0.8..0.6 m/s (at 0.5/1/2/6 s 0.2/0.2/1.4/6.4), hitch at 0.5/2/6 s 0.00/0.00/0.00 m, coupled at 6 s True (throughout from 0.5 s True), trailer active True, trailer wheel margin -1.20 m, overlaps {}, moved 17 m
- respawn T2 (#1): hasTrailer None, speed in first 1.5 s -0.2..1.1 m/s (at 0.5/1/2/6 s 0.8/0.0/1.6/0.9), hitch at 0.5/2/6 s 0.00/0.00/0.00 m, coupled at 6 s True (throughout from 0.5 s None), trailer active True, trailer wheel margin -0.34 m, overlaps {}, moved 94 m
- respawn T3 (#1): hasTrailer None, speed in first 1.5 s -0.0..3.2 m/s (at 0.5/1/2/6 s 2.9/1.7/2.6/6.0), hitch at 0.5/2/6 s -1.00/-1.00/-1.00 m, coupled at 6 s None (throughout from 0.5 s None), trailer active False, trailer wheel margin - m, overlaps None, moved 330 m
- respawn wait: 8 s, all respawned True
- traffic.deleteVehicles T1: tractor left False, trailer left True
- traffic.deleteVehicles T2: tractor left False, trailer left True
- traffic.deleteVehicles T3: tractor left False, trailer left None

