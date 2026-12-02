## 04-native-host:01-windows-host — The Windows host

`zui_host`, in `hosts/native/` (`0731195`), created here, one directory
per OS; `zui_host.Host` is `windows/host.zig` on Windows and a compile
error naming the OS elsewhere. The Windows host:

- runs its window's message loop on a thread of its own, so the window
  keeps drawing while Windows runs a move or resize loop; the window
  thread queues events in physical pixels under a lock, and `zuiPoll`
  converts them with the record's scale and zoom;
- waits on a sticky manual-reset wake event, an input event the poll
  resets, and a high-resolution waitable timer for `.at`;
- reports per-monitor scale (DPI awareness v2, `WM_DPICHANGED`), the
  mouse, the wheel (40 layout units a notch, as raylib and sokol), keys
  with modifiers and scan codes, UTF-8 text with surrogate pairs joined
  and consecutive characters in one event, the environment (dark mode,
  which also darkens the title bar, high contrast, animations, power,
  focus), dropped files (`WM_DROPFILES`), and lifecycle events: console
  control events and `WM_QUERYENDSESSION` are `.terminate_requested`,
  `WM_POWERBROADCAST` gives `.suspend` and `.resume`, and a memory
  resource notification `.low_memory`;
- sets the cursor and places the IME's composition and candidate windows
  at the caret, turning the IME off while no editable asks for text;
- offers the clipboard as text through `zuiClipboard`.

The core gained what such a host reports and the record could not carry
(`d9d279e`): `Event.files_dropped` (`zui.FilesDropped`, paths copied
whole into the new `limits.max_dropped_path_bytes`, `ui.filesDropped()`,
`RecordBuilder.appendFilesDropped`) and `Event.lifecycle`
(`zui.Lifecycle`, `ui.lifecycle()`). `zig build counts` against
`638080d`, in a local Docker container: declaration +1 instruction in
every scenario, `endFrame` unchanged.

The sokol renderer (`05485b5`, `2d11a00`) draws into a `win32` surface
when built with OpenGL (`-Dgl=true`): `Renderer.initForSurface` makes
the window's OpenGL 4.3 core context through WGL and sets sokol_gfx up
on it without sokol_app, and `zuiSubmit` presents with vsync. A D3D11
build does not declare the surface, so pairing it with the host fails to
compile.

It passes `03-contracts:03-conformance-suites`: `expectHostConforms`
against a hidden window, with a harness that sends the messages Windows
would, and ten more tests (DPI changes, text, the wheel, dropped files,
the session ending, Ctrl+C, the clipboard, requests). The demo is the
sokol renderer's tour, whose application the sokol renderer exports as a
module of its own and the native hosts run unchanged under their own
six-line loop; under sokol_app it runs as before (its tour test passes).
Measured on the reference machine in ReleaseSafe with `--measure-idle`
on the Layout Lab screen (heartbeat off): 15.6, 15.6, 31.3 and 62.5 ms
of CPU over 10 s, 0 or 1 frames and 0 wakes; the Welcome screen, which
animates once a second, 15.6 ms and 10 frames. A screenshot through the
compositor (`--screenshot`) shows the tour drawn. The native hosts' CI
checks the format, runs the tests and the host suite on GitHub's Windows
runner in Debug and ReleaseSafe, and cross-compiles from Linux for
x86-64 and ARM64 Windows, which found a function-pointer alignment that
only ARM64 enforces in the sokol renderer's WGL code (`2d11a00`).

Decided here:

- **The demo for a native host is the sokol renderer's tour,** not the
  raylib renderer's demo: raylib owns its window and cannot draw into
  another, so the application that runs unchanged across hosts is the
  one whose renderer can. The tour runs under a loop written by hand,
  not `zui_app`, because `zui_app` gives the context the renderer as its
  text contract and the sokol renderer's text contract is a separate
  `Text`.
- **The window's loop runs on its own thread,** so Windows' modal move
  and resize loops never stop frames; the contract does not change, as
  the host owns its threads.
- **A terminate request closes the window one frame later:** the host
  delivers it, and its next `zuiPoll` returns false, the OS default with
  a frame to react (SPEC.md §7.1).
- **The clipboard service** is `zuiClipboard`, a type with
  `read(host, buffer) ?[]u8` and `write(host, text) !void`, until
  `10-reach:03-services` gives the services one shape.
- **A test may fix the host's scale** (`Host.forced_scale`), so the
  suite's positions in layout units are whole pixels on any monitor.

What remains, and where it went:

- **Touch and pen** (`WM_POINTER`) are not reported yet; nothing in
  `04-native-host:01-windows-host`'s plan asked for them, and
  `07-gestures:01-gesture-arbitration`'s gestures will.
- **IME composition text** is shown by the IME's own window; the
  `composition` event and the IME area's use by an editable are
  `11-polish:06-text-editing`'s.
- **A console close, logoff or shutdown** ends the process when the
  handler returns, so the application's frame for that request may not
  run; `WM_QUERYENDSESSION` gives it the time Windows allows.
- **Seen only on this machine:** one monitor at 125%; a second monitor
  of another DPI was simulated by sending `WM_DPICHANGED`.
