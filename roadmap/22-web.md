# 22-web: The web

Stage 22 of SPEC.md §21, in wave 6 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.11): one way to run in a
browser, the web host; a single-threaded build; text entry on the
browser's own facility; an address and a document. One way to run in a
browser, on any page, with text entry that works and an address.

**Done when:** the template project runs in a browser through `zui_web`
as a dependency; the tour runs from a plain static server; a phone's
keyboard types, corrects and deletes; back and forward move through an
application's states.

**Status.** Not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `22-web:01-one-way-to-run` One way to run | not started |
| `22-web:02-single-threaded` A single-threaded build | not started |
| `22-web:03-text-and-keys` Text and keys | not started |
| `22-web:04-location-and-documents` An address, and a document | not started |

---

## 22-web:01-one-way-to-run — One way to run

The web host is the one way an application runs in a browser, and any
application can use it.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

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

It carries D-13 (*One way to run in a browser*), under *Made* in
`roadmap/decisions.md`.

**Plan.** Remove the thin client as a way to run, keeping its decoder as
a test of `zui_wire`. The package exports its module. Fonts are fetched,
not embedded, unless the application embeds them.

**Done when.**

- [ ] the template project runs in a browser through `zui_web` as a
  dependency
- [ ] one page and one worker script serve every application
- [ ] the published tour's download is measured before and after

**Waits for** `18-gpu:05-webgl2`, `20-input:04-hosts-adopt`.

**Spec.** §3.2, §16.3.

**Status.** Not started.

## 22-web:02-single-threaded — A single-threaded build

A zui page loads anywhere, with no special headers.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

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

**Plan.** The host runs on one thread by default, its tasks taking turns
as they already do. Shared memory and workers become an option for an
application that wants parallel work and can serve the page isolated.

**Done when.**

- [ ] the tour runs from a plain static server with no service worker
- [ ] its frames are the same as the threaded build's
- [ ] an application that asks for threads gets them where the page is
  isolated, and a clear error where it is not

**Waits for** `22-web:01-one-way-to-run`.

**Spec.** §15, §16.3.

**Status.** Not started.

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

**Waits for** `22-web:01-one-way-to-run`.

**Spec.** §7.1, §7.3, as `20-input:01-contract` writes them.

**Status.** Not started.

## 22-web:04-location-and-documents — An address, and a document

A zui page has a URL the application can read and change, and a crawler
or a reader finds content.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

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

**Plan.** The location and the back button are events; changing the
location is a request. At build time the application's semantic tree for
a location is written as static HTML, which the page shows until the
application starts and which `23-accessibility:03-web`'s mirror then
replaces.

**Done when.**

- [ ] back and forward move through an application's states, and a
  copied URL opens the same state
- [ ] with scripts off, the page shows its headings, text and links
- [ ] the same mechanism opens a deep link on a desktop host

**Waits for** `22-web:01-one-way-to-run`, `23-accessibility:03-web`.

**Spec.** §7; the location is to be written by this item.

**Status.** Not started.
