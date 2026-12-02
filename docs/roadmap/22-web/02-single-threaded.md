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

**Waits for** `22-web:01-one-run-path`.

**Spec.** §15, §16.3.

**Status.** Not started.
