## 32-stats:04-shared-memory — Shared memory and finding applications

Each host makes the ring's memory where another process can read it,
announces it, and finds the rings others announced.

**Grounding** (at `7c29140`).

- A host's services are optional declarations that `zui_app` finds by
  name behind guards known at compile time (`zui_app.ServicesOf`,
  `core/zui_app/zui_app.zig:273`).
- The native hosts already watch files (`zuiFileWatch`), which the
  viewer can use to see rings announced and withdrawn.
- No host makes memory another process maps. Linux has `memfd_create`
  and files in `$XDG_RUNTIME_DIR`; Windows has named file mappings,
  which cannot be listed, so an announcement beside them is needed; the
  page has `SharedArrayBuffer` when isolated
  (`hosts/web/web/cross_origin_isolation.mjs`).

**Plan.**

- A host service, as the spec names it, that makes a ring of a given
  size and returns its bytes, and closes it.
- Linux: a file in `$XDG_RUNTIME_DIR/zui-stats/`, named by the
  application and its process, mapped by both sides.
- Windows: a named file mapping, `Local\zui-stats-<pid>`, and a small
  announcement in `%LOCALAPPDATA%\zui\stats\` naming it.
- The web: a `SharedArrayBuffer` the page holds, and an announcement on
  the `BroadcastChannel` of `32-stats:02-web-transport`.
- Finding: listing what is announced, and dropping an entry whose
  process has exited or whose announcement has lapsed, as SPEC.md
  §19.18.6 says for each host: an idle application stores no heartbeat.
- A host service check in `hosts/native/`'s `services -- --check`, and
  conformance tests where the host has them.

**Done when.**

- [ ] on Linux and Windows a second process maps a ring the first made
  and reads what it wrote, and lists it while it runs and not after
- [ ] a crashed process's ring is dropped from the list
- [ ] the page's ring is announced on its channel

**Waits for** `32-stats:02-web-transport`,
`32-stats:03-ring-and-format`.

**Spec.** The section on `zui_stats`; the host contract's services.

**Status.** Not started.
