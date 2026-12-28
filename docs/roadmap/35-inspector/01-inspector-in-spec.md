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

- [x] §19.7 says all of the above, and every later item of the group
  names the part it builds
- [ ] the owner has read it, with a drawing of the window

**Waits for** nothing.

**Spec.** §19.7.

**Status.** Written; it waits for the owner to read it. SPEC.md §19.7
has twelve parts, a table of which item builds each, a drawing of the
window and one of it docked, and the copied text for two elements of the
tour, one of them without an id. The numbers in the drawings and the
example are illustrations, not measured. No code changed, so nothing was
tested or measured; §19.7.11 says what each later item measures.

What was chosen, and why:

- **On in Debug by an option of its own,** `-Dzui-inspector`, which also
  keeps the names of ids, as `-Dzui-agent` does. `-Dzui-debug` stays
  what turns on the check of input queries.
- **A context of its own type** for the inspector's window, since the
  application's would reserve its limits again and need its sources.
- **Docked, it covers the edge** and does not narrow the application,
  whose layout would then be another one. A target compiles one form.
- **Picking lasts until it is ended,** since several elements are often
  chosen. The application keeps getting hovers and the wheel, and no
  presses. Shift+F12 starts it from the keyboard.
- **A transparent layer hides nothing** from the picker, since the
  element seen is what is asked for.
- **Marks are drawn from the frame before,** with one more frame after a
  marked element moves, since they are declared before the layout runs.
- **An element without an id is copied as `#=` and its internal id's
  hash,** which §19.14.4's grammar already has, with its place under the
  nearest named element for a person.
- **A color's role needs the application's tokens,** which it may offer
  by `zuiTokens`; without them the hex stands alone.
- **No budget for an open inspector** until its parts are measured.

Source lines and streams stay open (§19.7.12). What remains is the
owner's reading.
