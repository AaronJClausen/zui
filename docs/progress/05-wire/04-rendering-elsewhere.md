## 05-wire:04-rendering-elsewhere — Rendering somewhere else

**Plan.** A wire renderer and a wire host, so a remote client is a host
plus a renderer. **Done when:** the demo runs in one process and draws
in another, with input going back. **Spec.** §16.4, §19.6.

`zui_wire.Host(Ui)` takes one end of a `std.Io.net` stream with
`attach`, reads the client's header and first record, then reads records
on a task of the `Io`; a poll gives what arrived since the last one (the
newest viewport and scale, every event in order) in the client's clock,
counted on from the last record between records, so `.at` waits and
wakes need nothing from the client. The connection ending closes the
window. It gives a new `wire` surface, the core's only change, into
which `zui_wire.Renderer(Ui)` writes each frame as changes, after a
header with the application's fonts' fingerprint, from `zui_app`'s
render thread. `zui_wire.Client(Ui)` is the other end, over any host and
renderer: it sends a record when it holds events or the viewport or
scale changed, presents the newest frame that came back and applies its
host requests, reading frames on a task that wakes its host; closing it
stops sending first and reads until the application has closed its end,
so the application never writes into a closed connection.

Tests, over loopback TCP: the wire host passes zui's host suite; an
application run by `zui_app` on the wire host and renderer is drawn by a
client on another thread, two clicks going back and the button's cursor
coming back; a client refuses a stream measured with other fonts; the
host closes on bytes that are not a record and reports `Malformed`. They
pass in the three modes on Windows, and on Linux and x86-linux in
Docker. `zig build check` instantiates the three for every target with a
network.

The demo: the native hosts' `zig build remote -- --check tour.bmp`
starts the tour, unchanged, in a second process on the wire host and
renderer, listening on a loopback port it prints, and draws it in a
window of the Windows host with the sokol renderer through a client. It
presses Ctrl+2, Ctrl+4 and Ctrl+9 and waits for frames showing each
screen's tagline, saves the window, and closes it, after which the
tour's process exits with 0. In five runs in a row on the reference
machine, each run took under a second; the welcome screen's first frame
arrived 3 to 5 ms after the client connected, and each screen came back
within the script's 50 ms polling interval of its key.

Decided here:

- **Who makes the connection:** the application, which hands the wire
  host a stream with `attach` (under `zui_app`, in its `init`), since a
  host's `init` takes only the `Io` and the window's options.
- **Whose clock a record carries:** the client's host's; the wire host
  counts on from the last record, so the client sends only records with
  events or a new viewport or scale, never one for time alone.
- **Where host requests go:** with the frame, which already carries
  them, for the client to apply to its own host; the wire host's
  `zuiApply` does nothing.
- **What a client skips:** frames that arrive faster than it presents
  them; each is decoded, since frames are changes, and only the newest
  is drawn.
