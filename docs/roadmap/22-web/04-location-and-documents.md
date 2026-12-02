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

**Waits for** `22-web:01-one-run-path`, `23-accessibility:03-web`.

**Spec.** §7; the location is to be written by this item.

**Status.** Not started.
