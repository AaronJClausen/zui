## 35-inspector:01-inspector-in-spec — The inspector, in the spec

What the inspector is, before it is rebuilt: a window of its own, marks
on the application's window, and a way to hand an element to a person or
an agent.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- SPEC.md §19.7 is one paragraph: the tree, the hovered element and its
  configs, the diagnostics, and no times.
- Today it is a panel over the application's right edge
  (`core/zui_debug/zui_debug.zig:447`), drawn as plain text, its tree
  indented with spaces (`:707`), with nothing to press. The hovered
  element is above the tree in the same scroller (`:466`), so its length
  moves the tree.
- `zui_app` opens further windows (`core/zui_app/zui_app.zig:502`) and
  `examples/samples/windows/main.zig:40` is one that follows another.
  Windows, Wayland and X11 hold four; the web and the terminal one.
- For statistics the owner chose a viewer in another process over a
  second window (*Made*, 2026-12-05), since a second window shares the
  application's thread. The inspector reads every element, and stops the
  application from nothing it does not already do, so the request is
  planned as a second window of the same process.
  `13-later:03-remote-inspector` stays the way to another process.
- zui has no margin: space around an element is its parent's padding and
  gap, or a floating element's offset (`core/src/style.zig:627`). It has
  one kind of layout, a row or a column, that may wrap, float or scroll.

**Plan.** SPEC.md §19.7, rewritten to say:

- **The snapshot:** the bounded copy of a frame that everything below
  reads, self-contained, so it could later cross to another process.
- **The window:** its tree, its details pane, its toolbar of marks, and
  what it is where a host holds one window: planned, the same view
  docked to an edge.
- **The marks** drawn on the application's window, and picking.
- **The copied text,** in the grammar of `zui-agent`'s views and
  selectors (§19.14.3, §19.14.4), so a person and an agent name an
  element alike.
- **What it costs:** nothing in a build without it, and nothing while it
  is closed.
- **How keys and presses are told apart** from the application's while
  picking; F12 opens it, and Ctrl+Shift+F12 stays the statistics
  viewer's.

**To settle.** Element names, which need `-Dzui-debug` and without which
an id is a number (`core/src/id.zig:4`): planned, on in Debug builds of
any target that has the inspector.

**Done when.**

- [ ] §19.7 says all of the above, and every later item of the group
  names the part it builds
- [ ] the owner has read it, with a drawing of the window

**Waits for** nothing.

**Spec.** §19.7.

**Status.** Not started.
