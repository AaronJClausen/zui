## 17-draw:12-reference-paths — Paths in the scene builder and the CPU reference

The scene builder turns path commands into primitives, and the reference
draws them, the same pixels on every machine and in every optimize mode.

**Grounding.** `17-draw:11-paths-in-spec`.

**Plan.** The core's commands and declaration, the builder's lowering,
and the reference's coverage, reusing `zui_truetype`'s accumulation
where the research found it fits; the research's scenes in
`core/bench/bench.zig`, within their budgets.

**Done when.**

- [ ] the test card gains a scene of paths, approved from the reference
- [ ] the research's scenes meet their §20.2 budgets in benchmarking
  mode, and allocate nothing after `init`
- [ ] a path past a limit is left out whole and counted

**Waits for** `17-draw:11-paths-in-spec`.

**Spec.** §13.6, §20.2.

**Status.** Not started.
