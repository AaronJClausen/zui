## 16-defects:113-blank-window-at-launch — An application's window opens with its content

The tour, and probably every zui application, shows an empty window for
a moment before its first frame. This item lays out the ways to end it,
and builds the one the owner picks.

**How to take it.** It settles open decision 14, *What a window shows
before its first frame*, in `docs/roadmap/decisions.md`. Its first slice
finds which of the causes below the owner sees, measures each phase of
startup, and writes the measurements beside the options here. Nothing
after it starts until the owner chooses.

**Where it is wrong.** At the source: `zui_app`, which knows when a
frame has been presented, and each host, which shows the window.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- `zui_app` opens the window (`core/zui_app/zui_app.zig:845`), then
  loads the fonts (`:879`), starts the renderer and builds its pipelines
  (`:888`), makes the context (`:904`) and runs the application's `init`
  (`:912`). The first frame comes after all of it.
- **Windows** shows the window as it makes it
  (`hosts/native/windows/host.zig:1598`), with no background brush.
  **X11** maps it as it makes it
  (`hosts/native/linux/x11_host.zig:583`). Both are blank until the
  first present.
- **Wayland** cannot: a surface appears with its first buffer
  (`hosts/native/linux/wayland_host.zig:652`). The owner's machine runs
  Hyprland, so what is seen there is something else: a first frame at
  the default size before the tile's; a transparent window before the
  material (`hosts/native/examples/tour.zig:16`); the parts that arrive
  a frame late (`16-defects:100-last-frame-sizes`); or the compositor's
  opening animation. A `WAYLAND_DEBUG` log beside a capture of each
  frame settles it.
- **The web** clears its loading text when the worker has started, and
  not when a frame has been presented.

**The options.**

| Option | For | Against |
|---|---|---|
| **A. Show the window with its first present** | never blank, on every host as on Wayland | the window appears later, by the time startup takes; Windows needs care to present while hidden |
| **B. Paint the page's color at once** | the window is there at once; a small change | still empty; the wrong color where the theme is not yet known |
| **C. Start faster:** fonts and `init` beside the window, pipelines from a cache | helps every host, and is worth having with any other option | shortens the blank and does not end it |
| **D. A splash or skeleton frame first,** which needs no font or `init` | at once, and not empty | the most work, and one more change on screen |

Recommended: A, with B's color on the web and a limit after which the
window is shown whatever happens, and C where the measurement finds a
slow phase.

**Done when.**

- [ ] the cause on the owner's desktop is known, and each phase's time
  on Wayland, X11, Windows and the web is in this file
- [ ] the owner has chosen
- [ ] a test on each host finds the chosen behavior, and a window shown
  by the limit when the first frame is slow or fails
- [ ] the owner's look on their own desktop

**Waits for** nothing for slice 1.

**Spec.** §16.3, §19.5, §22.

**Status.** Not started; next, slice 1, the cause and the measurements.
