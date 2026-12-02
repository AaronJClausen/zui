## 22-web:03-text-and-keys — Text and keys

Typing works on a phone and a desktop, and the browser keeps its own
keys.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-15: IME composition is specified and absent.** SPEC.md §7.1 lists
  a `composition` event and an `os_gesture` event, and §11.1 a
  `ui.composition()` query. `core/src/input.zig:224`'s `Event` has
  neither, and ARCHITECTURE.md §7 does not list the difference. The
  Linux host keeps the preedit text and cannot report it, though it
  tells IBus that the client draws it
  (`hosts/native/linux/text_input.zig:10`,
  `hosts/native/linux/ibus.zig:25`). The Windows host handles no
  `WM_IME_*` message. The web host sends only committed text
  (`hosts/web/web/page_text_field.mjs:28`). No host is told the text
  around the caret or what a field is for.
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

**Plan.** The text-input session of `20-input:01-contract` on the
browser's own facility for editable regions, with a hidden field where a
browser lacks it. Only the keys a frame used are cancelled. Clipboard
and opening a link happen inside the user's gesture. The canvas takes
its size in device pixels from the browser.

**Done when.**

- [ ] a text field takes typing, correction and deletion from Android's
  and iOS's keyboards, checked on a device or an emulator
- [ ] Tab leaves the canvas at its last control, and the browser's
  shortcuts work
- [ ] copy, paste and a link work in Safari, Firefox and Chromium

**Waits for** `22-web:01-one-run-path`.

**Spec.** §7.1, §7.3, as `20-input:01-contract` writes them.

**Status.** Not started.
