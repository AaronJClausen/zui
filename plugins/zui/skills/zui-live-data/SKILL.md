---
name: zui-live-data
description: Bring files, network responses, sensors, logs or any slow or continuous work into a zui application without blocking its frames, using zui_async sources. Use when a zui app loads, streams, polls or computes in the background. Not for developing zui itself.
license: MIT
compatibility: Needs Zig 0.16.0 and a project that depends on zui.
---

# Bring data into a zui app

This is for applications that depend on zui. In zui's own repository
(its `build.zig.zon` says `.name = .zui`), stop and follow its
`CLAUDE.md` instead.

Read the guides of the zui the app is built on: `zig build guides` lists
their paths. Where that step is missing, they are in
`zig-pkg/zui-*/plugins/zui/guides/`, or at
https://github.com/AaronJClausen/zui/tree/main/plugins/zui/guides.

1. Read `live-data.md` and choose the source by what may be lost.
2. Add the nearest part: `zig build add -- loaded <name>` for work that
   ends, `zig build add -- live <name>` for work that goes on.
3. Put the real work in `src/work/<name>.zig`. Nothing in a `declare`
   reads a file, waits or locks.
4. Show every state: waiting, failed with a way to retry, empty, ready.
5. Test each state by delivering it, with no threads. Check that closing
   the app while work runs does not hang.
