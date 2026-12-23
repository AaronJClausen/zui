## 35-inspector:04-own-window — The inspector in a window of its own

F12 opens the inspector beside the application and leaves the
application's window alone.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- The tour declares for one window (`apps/tour/src/root.zig:321`), and
  so do its native and web targets (`hosts/native/examples/tour.zig:65`,
  `hosts/web/examples/tour.zig:166`). It opens the panel with F12,
  `--zui-debug` or a setting (`apps/tour/src/tour.zig:561`).
- A window is opened from `zuiLoader`, not while declaring, which panics
  (`core/zui_app/zui_app.zig:1508`). Opening one on a host that holds
  one is a compile error (`:515`).
- Both windows have one `Ui` type (`:1786`), so the inspector's would be
  reserved at the tour's own limits. How much that is, is measured
  first.
- A window is redrawn when it is due (`:1174`), so a new snapshot must
  wake it.

**Plan.**

- `zui_app` opens, feeds and closes the inspector for any application
  whose build asks for it, so that none writes the wiring, and the
  tour's own goes.
- It publishes a snapshot when a frame changed what is shown, and an
  idle application leaves both windows idle.
- Its size and place are remembered; closing the application's last
  window closes it.
- On the web and in the terminal the same view is docked to an edge that
  the user picks.

**Done when.**

- [ ] a test opens it, finds a change in the application shown in the
  next of its frames, and finds no frame asked for while both are idle
- [ ] closing either window leaves the other as it should be, on
  Windows, Wayland and X11
- [ ] the docked view opens on the web and in the terminal
- [ ] a build without it has the same `counts` and size as before
- [ ] the template's application has it in Debug with no code of its own

**Waits for** `35-inspector:03-inspector-view`.

**Spec.** §15.4, §19.5, §19.7.

**Status.** Not started.
