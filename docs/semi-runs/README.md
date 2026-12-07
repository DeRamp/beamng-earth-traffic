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
