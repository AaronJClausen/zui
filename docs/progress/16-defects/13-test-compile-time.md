## 16-defects:13-test-compile-time — The tests that take minutes to compile

A change is checked in seconds, not minutes: no test binary takes much
longer to compile than the code it tests.

**Grounding** (at `8f6b96f`, measured on 2026-11-28 in Debug on this
machine, each after a one-line edit to `core/src/id.zig`). Core's
`zig build test` takes 169 s and `test-unit` 149 s, of which the tests
run for about 15 s. Each binary compiles zui again
(`core/build.zig:321`), which costs 1 to 3 s for most of them, but
`zui_widgets`' tests take about 2 minutes, `zui_widgets_views`' 36 s and
`zui_widgets_data`' 19 s, so `test-unit-2` takes 167 s against
`test-unit-1`'s 20 s. In ReleaseSafe, `test-unit` takes 426 s. The cost
is in the tests' own bodies: compiled with `-Dtest-filter`, all 19 of
core's binaries build from an empty cache in under 5 s, and
`zui_widgets`' with one test in under 30 s. The tour's tests,
`apps/tour/src/tests.zig`, take about 78 s to compile even filtered to
one test, since its harness reaches every screen.

**Plan.** Find which tests cost the time, bisecting with `-Dtest-filter`
and reading `zig build test-unit-2 --time-report`; the likely ones
instantiate a widget for every scheme, density and permutation at
comptime (`every input audits clean in every scheme and density` and its
siblings). Turn what need not be comptime into runtime loops over the
same values, and share one instantiation of what must be, without
dropping a case. Then the same for the tour's harness.

**Done when.**

- [x] after a one-line edit to `core/src/id.zig`, core's `test-unit`
  compiles and runs in under 45 s in Debug, and no binary of it takes
  more than 15 s to compile
- [x] the tests check every case they checked before, by count

**Waits for** nothing.

**Spec.** None; CLAUDE.md's *Verifying* says why it matters.

**Status.** Done. The time was not in the tests' bodies but in
`DesignSkin`: `styled` and the sixteen helpers that call it took the
part as a `comptime` parameter, so the compiler analysed `styled` once
per part for every `Ui` a binary declares, 2,136 times in `zui_widgets`'
tests, 94 of their 101 s of semantic analysis, as the compiler's
`--time-report` gives it per declaration. The part is now a runtime
argument, and the one fact `styled` read at comptime, whether a part has
a target, is a set built once. `zui_locale`'s test of CLDR's samples
unrolled an `inline for` over every generated locale, which LLVM took
five minutes to optimize in ReleaseSafe; it now loops at run time over a
table built at comptime. Measured on 2026-11-28 after a one-line edit to
`core/src/id.zig`: in Debug, `test-unit` takes 12 s, from 149 s, its
slowest binary `zui_widgets`' at 9 s to compile, from about 2 minutes,
and `zui_widgets_views`' and `zui_widgets_data`' 3 s; `zig build test`
takes 40 s, from 169 s; the tour's test binary compiles and runs in 12.5
s, from about 78 s. In ReleaseSafe, `test-unit` takes 129 s, from 426 s,
and `zui_locale`'s binary compiles in 17 s, from 5 minutes. Every binary
runs as many tests as before: 954 pass and 2 are skipped in Debug, and
`test-unit-2`'s eight binaries run 61, 36, 19, 18, 147, 56, 29 and 16.
The benchmarks do not reach `zui_widgets`, so the instruction counts
cannot move.
