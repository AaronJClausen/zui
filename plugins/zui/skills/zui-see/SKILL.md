---
name: zui-see
description: Draw a zui application's screens to PNG images without a window, look at them and fix what is wrong, across window sizes, light and dark, high contrast and large text. Use after changing any zui screen, or when asked how one looks. Not for developing zui itself.
license: MIT
compatibility: Needs Zig 0.16.0 and a project that depends on zui.
---

# See a zui app's screens

This is for applications that depend on zui. In zui's own repository
(its `build.zig.zon` says `.name = .zui`), stop and follow its
`CLAUDE.md` instead.

Read the guides of the zui the app is built on: `zig build guides` lists
their paths. Where that step is missing, they are in
`zig-pkg/zui-*/plugins/zui/guides/`, or at
https://github.com/AaronJClausen/zui/tree/main/plugins/zui/guides.

1. `zig build look -- <screen>` draws a screen in every view into
   `zig-out/look/<screen>-<view>.png`.
2. Open `wide`, `wide-dark`, `narrow` and `wide-large-text`, and answer
   the five questions in `quality.md` for each. If you cannot view
   images, say so, and rely on `zig build test`.
3. Fix the worst problem at its cause: the seeds, the kit or the
   arrangement, before the one screen.
4. Draw and look again. Stop when a pass finds nothing, or after three
   passes, and report what is left.

A project without the `look` step can take `src/look.zig` and
`src/harness.zig` from zui's `examples/template/`.
