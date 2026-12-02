## 01-measure:01-bench-compare — `zig build bench-compare -- <ref>`

Builds both commits, alternates them locally, and reports the median
ratio and its spread (SPEC.md §20.3).
`zig build bench-compare -- 946405e~1 946405e` reports the box tree's
declaration −26.4% (middle half −27.5% to −26.1%) and calls it faster:
the `depth: u16` store-forwarding stall, which left the instruction
count unchanged. A commit compared with itself calls nothing faster or
slower. `01-measure:05-pinned-runs` to
`01-measure:09-layout-as-random-factor` replaced how it judges a change;
the alternation of each commit's own benchmarks remains.
