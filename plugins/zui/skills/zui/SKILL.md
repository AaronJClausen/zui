---
name: zui
description: Build or change a desktop application with zui, the immediate-mode UI engine for Zig. Use when starting a new zui app, adding a screen or feature to one, or fixing one, in a project whose build.zig.zon depends on zui. Not for developing zui itself.
license: MIT
compatibility: Needs Zig 0.16.0 and a project that depends on zui.
---

# Build an app with zui

This is for applications that depend on zui. In zui's own repository
(its `build.zig.zon` says `.name = .zui`), stop and follow its
`CLAUDE.md` instead.

Read the guides of the zui the app is built on: `zig build guides` lists
their paths. Where that step is missing, they are in
`zig-pkg/zui-*/plugins/zui/guides/`, or at
https://github.com/AaronJClausen/zui/tree/main/plugins/zui/guides.

1. Look at the project first: `src/screens.zig`, `src/kit.zig` and one
   screen. A project laid out another way keeps its own ways; the guides
   still describe zui.
2. No app yet? Read `start.md` and make one with `zig build new`. Then
   write the brief in `design.md` before adding screens.
3. Read `mental-model.md` once. It lists the mistakes that cost the most
   time.
4. Add the nearest part with `zig build add -- <part> <name>`, then change
   it. Do not write a screen from an empty file.
5. Build with widgets (`widgets.md`), lay out by room (`layout.md`), and
   look up each signature in the module's source rather than guessing.
6. Run `zig build test`, then `zig build look -- <screen>`, and look at the
   images. Finish with the list at the end of `quality.md`.

| The task | Guide |
|---|---|
| deciding what the app is and looks like | `design.md` |
| files, network, sensors, anything slow | `live-data.md` |
| a control no widget gives | `components.md` |
| it works but is not good yet | `quality.md` |
