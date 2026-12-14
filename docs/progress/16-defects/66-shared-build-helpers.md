## 16-defects:66-shared-build-helpers — Packages take core's options and the test card's modules from one place

`CoreOptions` is copied into 21 build files, and five packages re-make
the test-card module `draw/` exports.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
finding 4: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's finding 4.

**Plan.** Items 11 to 14 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, in their
order, each a commit.

**Done when.**

- [ ] every package takes the test card's modules from `zui_draw`
- [ ] after a pilot and its review, every package but the template takes
  `CoreOptions`, `coreModule` and `linkThroughLlvmOnLinux` from
  `core/build.zig`; if the pilot makes a second `zui` module or fetches
  anything, this half is retired with the reason
- [ ] `zig build check-all` and `test-all` pass, and an empty cache
  fetches nothing

**Waits for** `16-defects:64-gpu-test-support`,
`16-defects:67-app-text-adapter`.

**Spec.** §3.3.

**Status.** Done 2026-12-14, plan items 11 to 14 of
`SEAM-PLAN-2026-12-13-a61d5d3a.md`. Every package's `test` passes here,
as do `zig build smoke` in `hosts/native/` and `renderers/terminal/`,
and an empty cache fetches nothing. Opened 2026-12-13. Plan item 11 is
built: `draw/` publishes `test_card_approved_images` beside
`test_card_headless` and `zui_card_check`, and `renderers/gpu`,
`renderers/cpu`, `hosts/web` and `gpu/{gl,vulkan,direct3d}` take them
from `zui_draw`; its suites run at the end of the orchestrated run. Plan
item 12, the pilot, is built: `core/build.zig` exports `CoreOptions`,
`coreModule` and `linkThroughLlvmOnLinux`, and `renderers/webgl` takes
them through `@import("zui_core")`; `check-all` makes one `zui` module,
and an empty cache fetches nothing. Plan item 13, the review, is
written: `renderers/webgl/build.zig` reads whole, its `core_build`
naming core's build file at the top, and core's helper serves all 20
other copies unchanged. Eighteen are the same as core's but for `pub`
and doc comments (`coreModule` in ten, `linkThroughLlvmOnLinux` in
nine); `hosts/native` names `on` `dependencyArguments`, which its 11
calls rename; the template keeps its own copy, with a shorter
`zui-debug` text and no `zui_core` in its `build.zig.zon` to import
from. The root's `build.zig` declares core's options without a
`CoreOptions` and stays as it is. No change to `core/build.zig` was
needed. Plan item 14 is built: the other 19 packages take `CoreOptions`,
and `coreModule` and `linkThroughLlvmOnLinux` where they use them, from
`core/build.zig` through `@import("zui_core")`, `hosts/native`'s
`dependencyArguments` renamed `on`; `check-all` makes one `zui` module,
and an empty cache fetches nothing at the root, in `hosts/native/` and
in `renderers/gpu/`.
