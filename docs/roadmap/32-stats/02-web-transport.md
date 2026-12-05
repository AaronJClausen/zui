## 32-stats:02-web-transport — The web's transport, measured

A page's application reaches a viewer in a window of its own, at a cost
to the application's worker that is measured, before the ring and the
web viewer are built on it.

**Grounding** (at `7c29140`).

- The tour on the web runs in a worker, stepped by the page
  (`hosts/web/src/tour_worker.zig`, `hosts/web/src/tour_session.zig`),
  and the page and its workers talk by messages
  (`hosts/web/web/worker_port.mjs`).
- The page makes itself cross-origin isolated, reloading once through a
  service worker where its server does not
  (`hosts/web/web/cross_origin_isolation.mjs`), so a `SharedArrayBuffer`
  is available to it and its workers.
- A window opened with `noopener` is a browsing context of its own: it
  may run in another process, and nothing can be posted to it, a
  `SharedArrayBuffer` least of all; a `BroadcastChannel` reaches it when
  it is of the same origin.
- `22-web:02-single-threaded` plans a build that loads with no special
  headers, which has no cross-origin isolation and so no
  `SharedArrayBuffer`.

**Plan.** The owner chose a viewer window opened with `noopener`. Build
a spike in `hosts/web/` for the isolated build: the tour's worker writes
its samples into a `SharedArrayBuffer` ring, and a relay worker of the
page's, not the application's, reads it at the viewer's rate and posts
batches on a `BroadcastChannel`, which a page opened with `noopener`
receives. Measure, on the tour:

- the time the tour's worker spends per frame on statistics, which
  should be its stores alone;
- the delay from a frame's end to the viewer's receipt of its sample;
- whether the relay worker's batches disturb the tour's frame times
  while it animates.

Write in the spec, `32-stats:01-stats-in-spec`'s section, what was
measured and chosen.

**To settle.** The transport of a build without cross-origin isolation
(`22-web:02-single-threaded`), which has no `SharedArrayBuffer`: the
owner asked that it be examined closely when this item is taken.
Default: the application's own thread posts a batch on the
`BroadcastChannel` at a fixed interval, such as every 100 ms, the one
target where sending costs the application more than its stores, and
that cost measured and stated. Weigh against it: no statistics in that
build; a transport that waits for `22-web:01-one-run-path` and
`22-web:02-single-threaded` to shape the web host; and what either does
to the rule that the application never waits and requests no frame.

**Done when.**

- [ ] the isolated transport runs the tour's samples to a `noopener`
  page, with its cost to the tour's worker and its delay measured
- [ ] the build without isolation has a chosen transport, or none, with
  its cost measured or the reason, and the owner has agreed
- [ ] the spec states both

**Waits for** `32-stats:01-stats-in-spec`.

**Spec.** The section on `zui_stats`.

**Status.** Not started.
