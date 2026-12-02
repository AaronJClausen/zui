## 22-web:01-one-run-path — One way to run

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
`docs/roadmap/decisions.md`.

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
