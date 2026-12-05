## 32-stats:08-web-viewer — The viewer on the web

The viewer runs as a page of the application's own site, finds the
applications of that site and shows one live, as natively.

**Grounding** (at `7c29140`).

- The published page and what it loads are listed in `site_scripts` in
  `hosts/web/build.zig`, which `zig build site` and `zig build tour`
  write.
- The tour runs on the web host in a worker
  (`hosts/web/src/tour_worker.zig`), drawn by `zui_webgl.Renderer`.
- A `BroadcastChannel` reaches only pages of one origin, so the viewer
  must be served from the application's site.

**Plan.**

- `stats.html`, the viewer's page, and its worker running `apps/stats/`
  on the web host, written beside `index.html` by the site build only
  when it is built with statistics.
- The transport `32-stats:02-web-transport` chose: the relay worker on
  the application's page and the viewer's end of the channel.
- A check in `hosts/web/`, run under `timeout` in headless Chromium,
  that opens the tour and the viewer and reads the tour's samples in it.

**Done when.**

- [ ] the tour's page and `stats.html` on one site: the viewer lists the
  tour, attaches, and shows its frames live
- [ ] the tour's frame times with the viewer open are within the cost
  `32-stats:02-web-transport` measured
- [ ] a site built without statistics has no `stats.html`

**Waits for** `32-stats:02-web-transport`, `32-stats:04-shared-memory`,
`32-stats:06-viewer`.

**Spec.** The section on `zui_stats`.

**Status.** Not started.
