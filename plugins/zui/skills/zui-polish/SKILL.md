---
name: zui-polish
description: Bring a working zui application up to a finished standard in legibility, keyboard use, semantics, empty and failed states, resizing and idling. Use before shipping or handing over a zui app, or when asked to review or improve one. Not for developing zui itself.
license: MIT
compatibility: Needs Zig 0.16.0 and a project that depends on zui.
---

# Finish a zui app

This is for applications that depend on zui. In zui's own repository
(its `build.zig.zon` says `.name = .zui`), stop and follow its
`CLAUDE.md` instead.

Read the guides of the zui the app is built on: `zig build guides` lists
their paths. Where that step is missing, they are in
`zig-pkg/zui-*/plugins/zui/guides/`, or at
https://github.com/AaronJClausen/zui/tree/main/plugins/zui/guides.

1. Read `quality.md`. Run `zig build test` and fix what it finds.
2. Go through its list, *Before calling it done*, one line at a time,
   proving each: with a test, an image or the code. Do not tick from
   memory.
3. Walk the main task with the keyboard in a test: `tabTo`, `pressKeys`
   and `typeText` on the harness's `driver`.
4. Look at every screen empty, loading, failed and overfull.
5. Report what you fixed, what you left and why.

Add what this app needs, not every feature zui has.
