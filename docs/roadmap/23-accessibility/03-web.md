## 23-accessibility:03-web — The web

A zui page is a page to assistive technology.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-20: Accessibility is bridged on one host.** Only the Windows host
  declares `zuiSemantics`. It copies every node and its text each frame,
  client or no client (`hosts/native/windows/accessibility.zig:79`),
  finds an element by a linear scan under a lock (`:250`), and has no
  text, grid, table or tree pattern, no live regions and refuses
  `SetValue` (`:1133`). `zui.SemanticRole` has no tab, grid, row, tree
  or spin button (`core/src/semantics.zig:6`), so widgets report the
  nearest wrong role (ARCHITECTURE.md §7). The Linux host has no bridge,
  and the web page is one canvas (`hosts/web/web/index.html:12`).
- **F-26: The web path.** The host needs cross-origin isolation and
  throws without it (`hosts/web/web/host_page.mjs:30`), though its
  workers take turns one at a time (`hosts/web/src/stepped_io.zig:128`);
  there is no single-threaded build. Every `keydown` on the canvas is
  cancelled (`hosts/web/web/input_recorder.mjs:136`), which traps Tab
  and the browser's shortcuts. Two ways of running exist, a thin client
  over `zui_wire` and the host in a worker, and only the second is
  published (`hosts/web/build.zig:259`). The client is fixed to one
  context's shape (`hosts/web/src/browser.zig:9`), the package exports
  no module (`hosts/web/build.zig:160`), and the drawer's constants are
  copied by hand between Zig and JavaScript
  (`renderers/webgl/web/frame_drawer.mjs:1`). There is no URL, history,
  file dialog or fullscreen, and text entry on a phone is unproven.

**Plan.** A mirror of the semantic tree in the document, kept in step by
changes, over the canvas: roles, names, states, links and form fields.
Its actions come back as action events.

**Done when.**

- [ ] a browser's accessibility tree shows every control of the
  accessibility example
- [ ] a screen reader operates it in Chromium, Firefox and Safari
- [ ] a link in the mirror opens in a new tab as any link does

**Waits for** `23-accessibility:01-semantics`, `22-web:01-one-run-path`.

**Spec.** §13.5, §16.3.

**Status.** Not started.
