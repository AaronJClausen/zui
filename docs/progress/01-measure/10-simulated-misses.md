## 01-measure:10-simulated-misses — Simulated cache and branch misses in `counts`

**Grounding.** Instruction counts cannot see a change to memory layout,
which is most of what the audit proposed.

**Plan.** Callgrind's cache and branch simulation under a fixed cache
geometry, its misses informational. **Done when:** two CI runs give
identical miss counts, and the job stays within 10 minutes.

`counts` runs Callgrind with `--cache-sim=yes --branch-sim=yes` and a
fixed 32 KiB 8-way I1 and D1 and an 8 MiB 16-way LL, so the misses do
not depend on the host. Each `"<scene>, <phase>"` instruction key gains
`I1 misses`, `D1 misses`, `LL misses` and `branch misses`; only the
instructions fail `--compare`. Every instruction count moved by 7 to 13
a frame (at most −0.06%).

The first two CI runs agreed on every count but 21 of 30 D1 misses, by
up to 0.8%: the simulated cache sees real addresses, and the environment
and the executable's path are copied onto the initial stack. Each child
now runs as `./zui-counts` from its own directory with an empty
environment (`9d0ddac`), and two CI runs then agreed on all 150 counts,
in 2.5 to 5 minutes. This machine still differs from CI on 15 D1 counts
by a few misses, through Valgrind's version and its preload path; CI
only ever compares with CI.

**Spec.** §20.3.
