## 03-contracts:02-host-contract — The host contract

`zui.checkHost(Host)`: `zuiPoll`, `zuiWaker`, `zuiWait`, `zuiSurface`,
`zuiApply` and `zui_surfaces` required; `zui_capabilities`
(`zui.HostCapabilities`: one window or many, a system material) and the
services (`zuiClipboard` and the rest, each a type until
`10-reach:03-services` defines them) optional; each mistake a compile
error with its message, pinned by five compile-error tests.
`zui.checkHostAndRenderer(Host, Renderer)` checks both and fails, naming
both and listing each one's kinds, when the host gives no surface kind
the renderer draws into; a sixth test pins it. `zui.WindowId`, and
`zui.RecordBuilder`, which a host fills in `zuiPoll` in memory the
application reserved: `begin` sets what the host measures (`now`,
viewport, scale) and keeps the application's zoom, `append` keeps events
in arrival order and drops the newest that do not fit, `appendText`
copies committed text and cuts it at a character boundary, and each drop
is counted on the builder; `record()` and `recordWith(Ui.Deliveries)`
make the record for a context without and with sources.

A test host in `core/src/tests/hosts.zig` runs the loop of SPEC.md §6.1
with a `Context` and a renderer on its offscreen surface: a click and
typed text queued as the OS's events arrive through the builder, the
frame's cursor request is applied, and the loop ends when the window
closes. Its wake is an `Io.Event` reset after the wait, never before,
and tests show it sticky (a wake before the wait ends it at once), ended
by a wake from another thread, and honoring `.immediately` and `.at`;
every wait has a deadline. `zig build check` instantiates a host and the
builder on every target.

Nothing on a hot path changed, so there is nothing to count or compare.

What remains, and where it went:

- **A host suite and a real host.** "The raylib adapter
  (`03-contracts:06-raylib-adapter-host`) passes
  `03-contracts:03-conformance-suites`'s host suite" is
  `03-contracts:06-raylib-adapter-host`'s *Done when*;
  `03-contracts:03-conformance-suites`'s plan now builds
  `expectHostConforms` from this test host's checks.
