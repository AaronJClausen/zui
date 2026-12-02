## 01-measure:11-across-systems-and-hardware — Measuring across operating systems and hardware

**Grounding.** A result in a commit message records neither the OS, the
CPU nor the power settings it came from, so results from two machines
cannot be set side by side.

**Plan.** Each result keeps the machine it came from, and a report sets
machines side by side, each normalized to its own box tree, to show how
each platform's costs differ rather than which CPU is faster.

**Done when:** one commit's results from two operating systems, or two
CPU architectures, appear side by side in `bench-report`.

Built in `fe4f48e`. `Machine` records the OS and its version, the CPU
vendor, the physical cores, the L1d, L2 and L3 sizes, the target and CPU
model built for, and the commit, on Linux, Windows and macOS; the commit
and the clock stay out of the fingerprint. `bench --results-dir <dir>`
writes `<dir>/<fingerprint>/<commit>.json`, and
`zig build bench-report -- <dir> [<commit>]` names the five scenarios
whose relative cost differs most. README's *Comparing machines* gives
the recipe, cross-built executables included.

Both halves ran at `be96e84` on the reference machine, pinned to core
19, into `cross-os-files/source/repos/AaronJClausen/zui/bench-results`
on the shared data drive: bare-metal Linux 7.2.15 with turbo off and the
`performance` governor (`3b27f9488f36046b`), and Windows 11 10.0.26300
on the High performance plan, boost mode 3, turbo on
(`38f4bf8363de7681`), neither allocating after `init`. The box tree laid
out in 110.1 µs and 83.7 µs. Over each machine's own box tree, every
scenario's frame, declaration and read agree within 4%, but the
documents view's declaration (1.16×) and `depth 64`'s (1.14×), scenes of
a few microseconds where the Windows clock's 0.1 µs steps count. Startup
is where the two operating systems differ: the documents view's first
frame costs 0.56× the box tree on Windows and 0.15× on Linux (3.69×),
`init` 0.70× and 1.01× (1.44×), the first frame of 1,000 texts 3.38× and
2.55× (1.32×). Each touches memory for the first time, which Windows
pays for more. `--counters` builds for ARM Linux but is unverified
there; macOS's counters through kperf are not written.

**Spec.** §20.3.
