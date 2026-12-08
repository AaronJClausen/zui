---
name: zui-component
description: Write a custom control for a zui application that no zui widget provides, with its look in design roles, keyboard, semantics and a preview. Use when a zui app needs a control or drawing of its own. Not for developing zui itself.
license: MIT
compatibility: Needs Zig 0.16.0 and a project that depends on zui.
---

# Write a component for a zui app

This is for applications that depend on zui. In zui's own repository
(its `build.zig.zon` says `.name = .zui`), stop and follow its
`CLAUDE.md` instead.

Read the guides of the zui the app is built on: `zig build guides` lists
their paths. Where that step is missing, they are in
`zig-pkg/zui-*/plugins/zui/guides/`, or at
https://github.com/AaronJClausen/zui/tree/main/plugins/zui/guides.

1. Check `widgets.md`: is it there already, or two of them together?
2. Read `components.md`, then `zig build add -- component <name>`.
3. Declare its parts in roles. No raw colors.
4. Declare its semantics, and make everything the mouse does possible
   from the keyboard.
5. Preview it in each state, with short text and long.
6. `zig build test`, then `zig build look -- components`, and look.
