# Semi bench runs (vanilla game)

Summaries of the in-game semi suites (`semi-bench`, `semi-static`, `semi-crash`, `semi-spike`; see
`tools/harness/semi_bench.lua`). Each folder holds `semi.jsonl` (one record per step / phase) and `semi_report.md`
(`python tools/harness/semi_report.py runs/<run>`). Raw per-frame logs (`semi_frames.jsonl`) stay in `runs/`.

2026-12-07 night, West Coast USA, quick mode:
- pass A: `20261207_010337_semibench` (pair_2 invalid: one pair not latched), `_011404_semistatic`,
  `_011737_semicrash` (invalid: no straight, car off-aim), `_011826_semispike`.
- `20261207_012302_semicrash`: crash aim fix check (invalid: pair not latched, impact 84 km/h).
- pass B (read this one): `20261207_012618_semibench`, `_013602_semistatic`, `_013935_semicrash`,
  `_014023_semispike`.

Write-up: `Documents/Claude/semi-companion/overnight-2026-12-07.md`, steps 1 and 2.

Light prototype (`tools/semi_proto`, suites `semi-proto-dyn`, `semi-proto-crash`, `semi-proto-bench`; the prototype
zip is put into the TEST folder's mods for these runs and removed after). `semi.jsonl` here has the 10 Hz `rows` and the route
profile stripped (the full file stays in `runs/`); `proto_report.md` is `python tools/semi_proto/proto_report.py`.
- `20261207_024605_semiprotodyn`: driving, all 9 rig x test valid (event at s 1400, 102-103 km/h).
- `20261207_030959_semiprotocrash`: 6 crashes, all valid (87-89 km/h).
- `20261207_030130_semiprotobench`, `20261207_031232_semiprotobench`: two bench passes, N = 2/4/6.
- Note on the stock passes: every stock run from `20261207_012302_semicrash` on (all of pass B) lists
  `hwt_semi_proto` among the active mods. The prototype zip was left in the TEST mods after a failed proto launch
  at 01:22 and the stock launches mounted it. It replaces no stock file and none of its configs were spawned
  there, so the stock numbers should be unaffected; pass A (without it) agrees with pass B within ~0.03 ms.
Write-up: `semi-companion/overnight-2026-12-07.md`, step 3.
