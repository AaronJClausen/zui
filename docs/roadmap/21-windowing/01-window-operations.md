## 21-windowing:01-window-operations — Window operations

An application changes its windows after they open, and a host holds as
many as were declared.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-18: A frame can ask the host for a cursor and a caret, and nothing
  else.** `HostRequests` is `cursor` and `text_input.caret`
  (`core/src/record.zig:250`). A window's title, size and state are
  fixed when it opens (`core/src/host.zig:35`). No host makes a popup:
  every window is top-level, at most four of them
  (`hosts/native/windows/host.zig:53`,
  `hosts/native/linux/x11_host.zig:99`), and the Wayland host binds no
  popup: the positioner request sits in its tables, untyped and unused
  (`hosts/native/linux/wayland.zig:150`).
- **F-28: `zui_app` fixes the renderer in ways a choice at run time
  cannot use.** `contextConfig` copies one renderer type's declarations
  into the context (`core/zui_app/zui_app.zig:32`). A renderer's `init`
  takes a surface and optionally the text, with no allocator, `Io` or
  preference (`:647`, `:1231`). `zui_render_thread` is a comptime
  constant (`:750`). Lowering is decided at comptime alone (SPEC.md
  §13.3). A host holds four windows in fixed slots, the owner's choice
  over a comptime parameter (`docs/roadmap/decisions.md`).

It carries D-07 (*How many windows a host holds*), under *Made* in
`docs/roadmap/decisions.md`.

**Plan.** Title, size and its limits, minimize, maximize, the icon and
the application's id, as requests; fullscreen is
`21-windowing:10-fullscreen`'s. A host's window count is a comptime
parameter.

**Done when.**

- [ ] each operation works on Windows, Wayland and X11, and answers
  "unavailable" where a platform has none
- [ ] a host built for one window holds no storage for more

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.3, §16.3.

**Status.** Not started.
