---
name: zui-design-app
description: Decide what a zui application is and how it looks before writing it, from its users and main task to its screens, density, accent and states. Use when planning a new zui app or redesigning one, or when one looks generic. Not for developing zui itself.
license: MIT
compatibility: Needs Zig 0.16.0 and a project that depends on zui.
---

# Design a zui app before building it

This is for applications that depend on zui. In zui's own repository
(its `build.zig.zon` says `.name = .zui`), stop and follow its
`CLAUDE.md` instead.

Read the guides of the zui the app is built on: `zig build guides` lists
their paths. Where that step is missing, they are in
`zig-pkg/zui-*/plugins/zui/guides/`, or at
https://github.com/AaronJClausen/zui/tree/main/plugins/zui/guides.

1. Read `design.md` and `layout.md`.
2. Write the brief: seven short answers, from what you were told. Guess
   where you must, and mark the guesses. Keep it in the project, as
   `DESIGN.md`.
3. For each screen choose its kind and the part it starts from.
4. Turn the three words of character into seeds in `src/design.zig`.
   Change the accent, and at least one of spacing, corners or type
   scale, for a reason in the brief.
5. Build the main screen first, with real-looking content, and look at
   it (`quality.md`) before building the rest.

If someone is there to ask, show them the brief and the first image
before going on.
