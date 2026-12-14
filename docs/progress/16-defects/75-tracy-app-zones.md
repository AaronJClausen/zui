## 16-defects:75-tracy-app-zones — An application traces its own zones through zui_tracy

`docs/benchmarking.md` tells an application to declare Tracy's C structs
again by hand, because `zui_tracy` keeps them private, so the two copies
can drift.

**Grounding** (at `fe9f4c3d`, from the documentation audit of `docs/`
(2026-12-13): read in the code, not reproduced).

- `SourceLocation` and `ZoneContext` are private in
  `core/zui_tracy/zui_tracy.zig:50` and `:60`.
- *The application's own zones* in `docs/benchmarking.md` copies both
  structs and the two `extern fn`s into an `AppZone`.

**Plan.** First confirm that nothing public lets an application open a
zone of its own. If so, export a zone helper from `zui_tracy` (void when
Tracy is off, as `Tracer` is), with a test under `-Dzui-tracy=true`, and
replace the copied structs in `docs/benchmarking.md` with its use.

**Done when.**

- [ ] an application opens a named zone through `zui_tracy` alone
- [ ] `docs/benchmarking.md` shows that, with no copied structs
- [ ] `zig build test-unit-tracy -Dzui-tracy=true` passes

**Waits for** nothing.

**Spec.** §20.

**Status.** Done: `zui_tracy.Zone` (`begin(comptime name, @src())`,
`end()`) opens an application's own zone through `zui_tracy` alone, a
zero-size no-op without `-Dzui-tracy`; `docs/benchmarking.md` shows it
and no longer copies Tracy's structs. `test-unit-tracy` passes with
`-Dzui-tracy=true` (4 of 4, `x86_64-linux-gnu`) and without it (4 of 4).
