# 16-defects: Defects

Stage 16 of SPEC.md §21, in wave 0 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.4): the limits the core does
not yet keep; the Windows, Linux and terminal hosts' lost, stranded and
doubled events and settings; the glyph atlas until stage 12 replaces it.
Wrong today whatever else is decided. None depends on anything, and each
is small enough for one sitting.

**Done when:** a frame past `max_render_commands` sweeps clean; a pinch
on a custom recognizer zooms once it declines; the terminal is restored
after a signal or a panic; one oversize glyph costs only itself; core's
unit tests compile and run in under 45 seconds after an edit.

**Status.** In progress: `16-defects:01-core-limits`,
`16-defects:03-linux-host`, `16-defects:04-terminal-host` and
`16-defects:05-glyph-atlas` are done, and so is
`16-defects:06-environment-on-linux-and-web`, added on 2026-11-27;
`16-defects:07-warm-glyphs` to `16-defects:12-scripted-text-on-wayland`,
added on 2026-11-28 and 2026-11-29, are done;
`16-defects:02-windows-host` is done, its tests run on Windows;
`16-defects:13-test-compile-time`, added on 2026-11-28, and
`16-defects:14-builder-glyph-path`, added on 2026-11-28, are done;
`16-defects:17-dashboard-layers`, added on 2026-11-29, is not started;
and `16-defects:15-node-graph-focus-ring-on-an-edge`,
`16-defects:16-wire-payload-check-quota` and
`16-defects:18-idle-check-and-the-minute-wake`, added on 2026-11-29, are
done; `16-defects:19-cells-audit`, added on 2026-11-29, is done; and
`16-defects:20-pipeline-in-stages`, added on 2026-11-29 from an audit of
the testing and CI pipeline, is planned and not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `16-defects:01-core-limits` The limits the core does not yet keep | done |
| `16-defects:02-windows-host` The Windows host | done: 94 tests pass on Windows in Debug and ReleaseSafe; the tour's 300 frames clean |
| `16-defects:03-linux-host` The Linux host | done |
| `16-defects:04-terminal-host` The terminal host | done |
| `16-defects:05-glyph-atlas` The glyph atlas, until it is replaced | done |
| `16-defects:06-environment-on-linux-and-web` The environment the Linux and web hosts leave out | done |
| `16-defects:07-warm-glyphs` A warm text's glyphs laid out once, not every frame | done; its budget moved to `16-defects:14-builder-glyph-path` |
| `16-defects:08-flat-sparkline` A flat sparkline above about 8 draws NaN geometry | done |
| `16-defects:09-tree-row-ids-on-32-bit` A tree row's id is the same on 32-bit and 64-bit targets | done |
| `16-defects:10-tall-scroll-content` A scrolling element's content height is not its preferred height | done |
| `16-defects:11-node-graph-label-contrast` A selected node's port labels pass the contrast audit | done |
| `16-defects:12-scripted-text-on-wayland` Text the test card's script types reaches its field on Wayland | done |
| `16-defects:13-test-compile-time` The tests that take minutes to compile | done |
| `16-defects:14-builder-glyph-path` A warm glyph built into a primitive in a few dozen instructions | done: the text wall in 102 µs, the box tree in 12.6 µs, in benchmarking mode |
| `16-defects:15-node-graph-focus-ring-on-an-edge` A node's focus ring stands out from a selected edge beneath it | done: 36 audits of the selected preview, none with a finding |
| `16-defects:16-wire-payload-check-quota` The wire's payload check takes a source of any size | done: a source of 300 fields, and of 2,000 measured once |
| `16-defects:17-dashboard-layers` The Dashboard draws within the sokol renderer's layers once its trends fill | done: 46 layers at 1440×900 and above, from 1,248 |
| `16-defects:18-idle-check-and-the-minute-wake` The web page's idle check holds while the port's clock turns | done: `test-site` and `test-host` pass 10 runs in 10 |
| `16-defects:19-cells-audit` Dashboard and Harbour map audit clean in cells | done: 0 findings in 19 designs, light and dark, in cells |
| `16-defects:20-pipeline-in-stages` A pipeline that runs each check once, at the stage that can catch it | waiting on CI: every package of `PIPELINE-AUDIT-2026-11-29-c93dd25.md` landed; §7's first runs to read |
| `16-defects:21-profile-tests-under-load` profile's tests judge timings of their own, not the machine's | done: the tests pass 3 runs in 3 with every core busy, and `test-all` runs side by side |
| `16-defects:22-x11-incr-clipboard-race` On X11 the INCR clipboard test answers only the host | done: 60 runs in 60 under load, from 3 failures in 60 |
| `16-defects:23-review-run-by-exit-code` The review's run fails by its exit code | done: a `--frames` run of the review exits with an error when a frame was not clean; CI's step no longer greps |
| `16-defects:24-raylib-smoke` raylib's runs are one smoke step | done: `zig build smoke` in `renderers/raylib/` runs the tour, the test card and the review, and CI calls it |
| `16-defects:25-local-ci-cross-check-of-packages` Local CI checks the snapshot packages for Windows and macOS | done: `check-all -Dpackages=apps/test_card,apps/review` passes for both targets |
| `16-defects:26-affected-packages-matrix-option` The script that picks the jobs has no option without a user | done: `--matrix` is gone, 18 tests pass |
| `16-defects:27-lint-job-name` The lint job is named for what it runs | done: the name lists the scripts' tests |
| `16-defects:28-gate-caches` The gate and test-all share no cache between checkouts and fetch nothing | done: each package uses its own `.zig-cache`; the gate's worktree uses the environment's global cache |
| `16-defects:29-sampled-loads-under-load` core's sampled-loads test holds on a loaded machine | done: a precise-loads event that counted nothing is reported in `CAPS`; three side-by-side gates passed, `test-all` 102 to 107 s from 169 s |
| `16-defects:30-windows-test-runner-exit` core's test runner exits on Windows in ReleaseFast | in progress: a hang of `zui_app` reproduced on Windows, its stacks taken and fixed; three full-matrix runs to pass |
| `16-defects:31-gate-on-windows` The gate runs on Windows | waiting on Windows |
| `16-defects:32-profile-tests-on-windows` profile's tests that name functions fail on Windows | waiting on Windows: `zig build test` in `profile/` passes there, the tests that need symbols skipped |
| `16-defects:33-render-thread-tests-under-load` zui_app's and zui_testing's timing tests fail on a loaded machine | done: 800 runs in 800 of each under load, from 78, 41 and 9 failures |

---

## 16-defects:01-core-limits — The limits the core does not yet keep

Every limit keeps what fits and never corrupts, as SPEC.md §17.2 says.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-25: Differences the core already knows and has not queued.**
  ARCHITECTURE.md §7 lists two with "not yet queued": past
  `max_render_commands` the emitter drops a `clip_end` whose
  `clip_begin` it kept, so the sweep panics (`core/src/emission.zig`),
  and the tour's Break It caps its load below the limit; a pinch that
  begins on an element with a custom recognizer never zooms, since
  `startZoom` runs only on `pointer_down` and a declined pointer only
  pans (`core/src/context.zig`).

**Plan.** Keep room in the command buffer for the clip ends still open.
Arbitrate a declined pointer for zoom as it is for a pan.

**Done when.**

- [ ] a frame past `max_render_commands` sweeps clean, and the tour's
  Break It no longer caps its load
- [ ] a pinch that starts on an element with a custom recognizer zooms
  once the recognizer declines
- [ ] both rows leave ARCHITECTURE.md §7

**Waits for** nothing.

**Spec.** §11.4, §13.2, §17.2.

**Status.** Done (`00c2c96`, landed with its roadmap status). Past
`max_render_commands`, a frame that dropped commands ends every clip and
transform still open: the last commands kept make way for the ends,
appended in their beginnings' layers, so the sweep stays clean; the walk
itself keeps no count, since one cost `endFrame` up to 2.56%. Break It
loads past the limit. A declined pointer and its partner start a zoom
with all the motion since each press. Instruction counts against
`c2ab306`: every `endFrame` +2 instructions a frame (+0.00% to +0.01%),
every `declare` within ±2 instructions, `read` unchanged. Against
`c2986de`, `bench-compare` in benchmarking mode (100 rounds, 3 layouts)
called no change: every scenario's median within −0.4% to +0.4%, every
interval inside the 2% band.

## 16-defects:02-windows-host — The Windows host

No event is stranded, lost or doubled, and the host reports every
setting the OS has.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-19: Lifecycle and environment stop short of mobile.** The Windows
  host never reports `text_scale`, `locale` or `direction`.
- **F-22: The Windows host.** `zuiPoll` resets the one `input_arrived`
  event for whichever window is polled
  (`hosts/native/windows/host.zig:936`), so with two windows an event
  for the first that arrives before the second is polled is stranded
  until another arrives. No `WM_CAPTURECHANGED` is handled, so a release
  lost to another window leaves the capture stuck. A full inbox drops
  the newest event, a release included, and moves are not coalesced
  (`:272`). `WM_SYSCHAR` is unhandled, and the session's end can outrun
  the record that reports it (`:570`).

**Plan.** Give input arrival a meaning that survives polling one window
at a time. Follow capture as the OS moves it. Coalesce moves in the
inbox and never drop a release. Handle system-key characters and the end
of a session in order. Report text scale, locale and reading direction.

**Done when.**

- [x] the host suite posts an event to one window between the polls of
  two, and the next wait ends
- [x] a release lost to another window arrives as `pointer_cancel`, and
  the next press captures
- [x] a flood of moves past the inbox's size keeps every press and
  release
- [x] `text_scale`, `locale` and `direction` arrive in the environment
  and follow a change

**Waits for** nothing.

**Spec.** §7.1, §7.2, §16.3.

**Status.** Done. Input arrival is a flag per window under the host's
lock: an event sets its window's and the shared event, a poll clears its
own and resets the event only when no open window's is set, and a window
whose polls answer false (closed, or after its terminate request) sets
none, so the host suite's case of a key posted between two windows'
polls holds by construction, and no closed window keeps a wait from
waiting. The inbox is `hosts/native/windows/inbox.zig`, which never
drops a press or a release (its rule for moves and leaves is below).
`WM_CAPTURECHANGED` to another window while a button is down ends the
press as `pointer_cancel` and clears the count, so the next press
captures. `WM_SYSCHAR` is swallowed in a window without a native menu
bar, so Alt with a letter arrives as a key alone, types nothing and does
not beep, and is left to `DefWindowProc` for Alt+Space and a menu bar's
mnemonics. The session's end is reported once from `WM_QUERYENDSESSION`
or `WM_ENDSESSION`, and `WM_ENDSESSION` (and the console's close, logoff
and shutdown) returns once a poll has reported the request, or after 5
s, handling sent messages meanwhile. The environment reports
`text_scale` from `TextScaleFactor`, followed through a registry watch
on its key (`registry_watch.zig`), and `locale` and `direction` from
`GetUserDefaultLocaleName` and `LOCALE_IREADINGLAYOUT`, read again on
`WM_SETTINGCHANGE` (`regional.zig`). Cross-checked here:
`zig build check` from `hosts/native/` with `-Dtarget=x86_64-windows`
(Debug and ReleaseSafe) and `-Dtarget=aarch64-windows`, which compile
the host, its unit tests, its conformance tests and the examples; the
pure tests of `inbox.zig` and `regional.zig` run on Linux with
`zig test` (the package's `test` step runs `windows/` only on Windows);
the Linux host's tests unchanged. On Windows 11, from `hosts/native/`,
`zig build test` passed 94 tests of 94 in Debug and in ReleaseSafe (33
unit tests, 61 conformance tests, none skipped), among them zui's host
suite (its flood and two-window cases) on a native and a custom title
bar, and the new tests, run again alone by filter, 10 of 10: "the
session's end is held until the record reporting it is polled, and
reported once", "the session's end waits no longer than it is given, and
is reported without being asked first", "Alt with a letter types nothing
in a window without a menu bar", "a press whose capture another window
takes ends as a cancel, and the next press captures again", "the text
size, locale and reading direction are reported at the first poll, and
again when they change", "without a text size set, the text scale is 1,
and the user's locale is reported", "a key for one window that arrives
after its poll and before another's ends the next wait, and once both
are polled a wait waits", "a window closed by its close button between
the polls of two ends the next wait, and then waits no more".
`zig build tour -- --frames 300 --cycle 30` printed
`drew 300 frames, 0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`;
`zig build conformance` passed 61 of 61; `zig build smoke` passed its
four runs, the theme's check (restyled in frame 2), the tour through
every screen (420 frames), the test card (6 frames) and the review (30
frames), each with diagnostics ok; `material -- --check` and
`hdr -- --measure` (twice SDR white read back at 2.00×, four times at
4.00×) exited 0; `hdr`'s first run through `zig build` exited 1 with its
error not caught, and the three after it and one run of the executable
alone passed.

CI's first run on Windows lost the flood's press in both host-suite
tests: each move re-armed `TrackMouseEvent` while the real cursor was
off the hidden window, so Windows posted a leave after every move, and
once the inbox's 512 events were all leaves it dropped the press. A move
now replaces the moves and leaves of its pointer queued just before it,
a leave replaces a leave, and a full inbox drops its oldest move or
leave, so a drag outside the window under capture cannot flood it
either. Replacing a move with the leave after it lost the suite's first
posted move, so the last move is kept.

The first run of `smoke` on Windows crashed in the theme's check, in
`readTextScale`: the theme, HDR and material examples made their host
with `create` and set only some of its settings, so `init` kept an
undefined `text_scale_key`, and `forced_locale`, `session_end_wait_ms`,
`forced_accent` and `service_fake` with it. `Host.setFieldsToDefaults`
starts every field at its default, and the three examples call it before
their own settings. `zig build check` passes natively; with
`-Dtarget=x86_64-linux` it cannot link here, for want of Linux's
libraries, so CI's Linux jobs check the examples' Linux arm.

## 16-defects:03-linux-host — The Linux host

A window is usable on every compositor the host connects to.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-23: The Linux host.** A decoration is asked for only when the
  compositor offers xdg-decoration
  (`hosts/native/linux/wayland_host.zig:646`), so by the code a
  native-title-bar window has none on a compositor that leaves
  decorations to the client, as GNOME's does; this was not run. A cursor
  shows only with cursor-shape-v1 (`:1257`). The result of dispatching
  pending events is ignored (`:848`). Wheel deltas are not converted to
  layout units (`hosts/native/linux/inbox.zig:88`). The inbox drops as
  Windows' does.

**Plan.** Where the compositor decorates nothing, give a
native-title-bar window a title bar of the host's or the application's
drawing through the chrome regions that exist. Show a cursor without the
cursor-shape protocol. End a window on a protocol error. Convert wheel
deltas as positions are. Keep presses and releases as
`16-defects:02-windows-host` does. It takes the title bar from
`10-reach:01-linux-host`'s remainder.

**Done when.**

- [x] a `.native` window on a compositor without xdg-decoration can be
  moved, resized and closed, checked on one that behaves so
- [x] the pointer shows a cursor on a compositor without cursor-shape-v1
- [x] a protocol error closes the window and does not spin
- [x] the wheel scrolls the same distance at any zoom

**Waits for** nothing.

**Spec.** §7.1, §13.4, §16.3.

**Status.** Done. A native-title-bar window the compositor decorates
nothing of, as Weston and GNOME leave it (or one that answers
client-side), gets a title bar the host draws in a subsurface
(`hosts/native/linux/title_bar.zig`): it moves, maximizes, minimizes,
resizes from its top edge, corners and sides, and closes the window
through `xdg_toplevel`; it shows no title. Without `wp_cursor_shape_v1`
the pointer shows built-in cursor images drawn into shared memory mapped
at `init` (`cursor.zig`, `shm.zig`).
`ZUI_HOST_WAYLAND_IGNORE=xdg-decoration,cursor-shape` and
`ignored_wayland_globals` force both fallbacks, which the host's tests
do on any compositor; on Hyprland the forced bar was seen drawn, and the
tour's cycle with both forced drew 300 frames with diagnostics ok. A
protocol error, provoked in a test by binding a global that does not
exist, delivers a terminate request to every window, and no wait waits
after it. Wheel deltas convert to layout units as positions do. The
inbox, the wire host's, and the web host's merge consecutive moves of
one pointer and drop their oldest move when full, never a press or a
release; the host suite gained two generic cases, a press and release
among 4096 moves, and an event posted to one window between the polls of
two ending the next wait, which the Wayland, X11 and wire hosts pass,
raylib's harness skips (its scripted queue refuses past 16 samples), and
flawed test hosts fail.

## 16-defects:04-terminal-host — The terminal host

The terminal is left as it was found however the process ends, and its
keys are the application's.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-24: The terminal host.** No signal handler or panic hook restores
  the terminal: raw mode, the alternate screen and mouse tracking are
  left on (`renderers/terminal/src/terminal.zig:38`). Ctrl+C and Ctrl+Q
  end the run inside the decoder
  (`renderers/terminal/src/input.zig:80`), so an application cannot bind
  them. A resize is found by reading the size every 250 ms
  (`renderers/terminal/src/terminal.zig:96`). Paste is not bracketed, so
  pasted newlines press Enter. C1 control characters are written through
  (`renderers/terminal/src/cells.zig:213`). Mouse buttons past the third
  decode as the first three (`renderers/terminal/src/input.zig:188`).

**Plan.** Restore the terminal from a signal handler and a panic hook.
Deliver a resize through the wake the host already has. Report Ctrl+C as
a key and a terminate request, and let the application decide. Bracket
paste. Filter C1 controls. Decode every mouse button.

**Done when.**

- [ ] after `SIGTERM`, `SIGHUP` or a panic the terminal echoes, wraps
  and shows its cursor, checked under `script`
- [ ] an idle terminal application makes no periodic wake, and a resize
  redraws at once
- [ ] an application receives Ctrl+C and Ctrl+Q as keys
- [ ] pasted text arrives as text, newlines included

**Waits for** nothing.

**Spec.** §7.1, §16.3.

**Status.** Done (`ef9f8cb`). SIGTERM, SIGHUP, SIGINT and SIGQUIT
restore the terminal from their handler and re-raise; a console event
does on Windows, and `zui_terminal.panic` on a panic. Checked under
`script` with `stty -g` before and after: SIGTERM, SIGHUP, SIGQUIT and a
panic left the settings identical, and SIGKILL, the control, did not.
SIGWINCH writes to the wake pipe, so the 250 ms resize poll is gone: an
idle test card made 0 voluntary context switches in 3 s, and a resize
redrew within 100 ms. Ctrl+C arrives as a key and a terminate request,
Ctrl+Q as a key (`HostWith(.{ .closing_chords })` lets an application
close on it); bracketed paste arrives as one text event; C1 controls
paint as spaces; mouse buttons 8 to 11 are dropped rather than reported
as the first three.

## 16-defects:05-glyph-atlas — The glyph atlas, until it is replaced

One glyph that cannot be placed costs only itself.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-04: Overflow and failure in the renderer are silent.** The glyph
  atlas is `create(...) catch null`
  (`renderers/sokol/src/renderer.zig:139`), so text disappears if it
  fails.
- **F-13: The glyph atlas thrashes and wastes.** The atlas is 1024 ×
  1024, fixed at comptime, keyed by font, whole pixel size and
  codepoint, with no eviction (`text/glyphs/src/atlas.zig:44-95`).
  `addGlyphs` returns at the first `error.Full`, which a single glyph
  box over 320 pixels also raises (`:133`); the retry after `reset`
  fails at the same glyph, so the atlas is wiped, rasterized again and
  uploaded again every frame, and the glyphs after it never appear
  (`:156-176`). Any new glyph uploads the whole image, and sokol makes a
  new 4 MiB texture for it (`renderers/sokol/src/renderer.zig:500`). The
  RGBA layout spends four bytes on one byte of coverage. Each glyph's
  origin is rounded to a whole pixel by itself
  (`text/glyphs/src/pixel_grid.zig:60`).

**Plan.** Skip and count a glyph too large for the atlas. Stop wiping
the atlas when the retry cannot succeed. Make a failed atlas an error at
`init`. `12-font-system:03-runs-and-atlas` replaces the atlas; this is
the fix until then.

**Done when.**

- [ ] a frame with one oversize glyph draws every other glyph and
  rasterizes nothing again in the next frame
- [ ] a frame needing more glyphs than fit reports it once and keeps
  what fit
- [ ] a renderer whose atlas cannot be made fails at `init`

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done (`2184868`). A glyph larger than `max_raster_side` is
kept as an empty glyph and counted in `oversize_glyphs`, once; the atlas
starts over only when a frame's glyphs do not fit beside glyphs it no
longer uses, and otherwise keeps what fit and counts the frame in
`overflows`, so a frame repeated rasterizes and uploads nothing (tested:
nine of twelve 300-pixel glyphs kept, no rasterizing in the next frame).
`zui_sokol.Renderer.init` returns `error{OutOfMemory}!Renderer`, so an
atlas that cannot be made fails at `init`; every renderer's
`glyphOverflows()` and the test card's diagnostics count oversize
glyphs.

## 16-defects:06-environment-on-linux-and-web — The environment the Linux and web hosts leave out

The Linux and web hosts report every setting of the environment their
platform gives them, as the Windows host does.

**Grounding** (at `9647de6`). The Linux host reports the theme,
contrast, reduced motion, reduced transparency, the accent and power
from the desktop's settings portal, UPower and power-profiles-daemon
(`hosts/native/linux/desktop_bus.zig:305` to `:348`), but never
`text_scale`, `locale` or `direction`: the locale is read only for its
compose table (`hosts/native/linux/keyboard.zig:128`). The web host
reports the theme, contrast, reduced motion and transparency, the
locale, the direction, focus and the accent
(`hosts/web/src/host.zig:1160` to `:1167`), but not `text_scale` or
`power`. The Windows host reports all three
(`16-defects:02-windows-host`).

**Plan.** On Linux, `text_scale` from the settings portal's
`org.gnome.desktop.interface` `text-scaling-factor` where the desktop
has it, and `locale` from `LC_ALL`, `LC_MESSAGES` or `LANG` turned into
a BCP 47 tag, with `direction` from the language; the text scale
followed as the portal signals it, and the locale read once at the start
(the owner's decision of 2026-11-28). On the web, `text_scale` from the
page's root font size against the browser's default, and `power` from
the battery where the browser gives it. A setting a platform does not
give stays at its default, and the host's `README.md` lists which.

**Done when.**

- [x] the Linux host's tests report a text scale set on a test session
  bus and follow its change, and report the locale and direction its
  environment variables name
- [x] the web host's tests report the page's text scale and follow its
  change

**Waits for** nothing.

**Spec.** §7.2, §16.3.

**Status.** Done. The Linux host asks the portal's `ReadAll` for
`org.gnome.desktop.interface` beside `org.freedesktop.appearance`,
matches `SettingChanged` for both, and reports `text-scaling-factor` as
`text_scale`, passing over a value not finite and above 0 or not a
double; `hosts/native/linux/locale.zig` turns the first non-empty of
`LC_ALL`, `LC_MESSAGES` and `LANG`, read once when the session opens,
into the locale and its direction (`sr_RS@latin` is `sr-Latn-RS`). The
web host's `PageEnvironment` gains `text_scale`, the root's font size
over the browser's default, followed through two hidden probes'
`ResizeObserver`, and `power`, from `navigator.getBattery()`. Checked:
`hosts/native`'s tests with a test bus, 189 of 193 passing in Debug and
ReleaseSafe (182 of 186 before; the 4 skipped are skipped before too),
the bus daemon's test hearing a text scale in `ReadAll` and its change
signalled; `check` natively and for x86_64-windows and aarch64-windows;
`services -- --check`, `theme -- --check` and the tour's cycle
(`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`);
`hosts/web`'s tests in all three modes, `check`, `test-host`, which sets
the page's root font size to 20 px and hears `text_scale` 1.25, then 1
again, `test-demo` in Debug and ReleaseSafe, and `test-site` in Debug
and ReleaseSmall.

## 16-defects:07-warm-glyphs — A warm text's glyphs laid out once, not every frame

A frame whose texts have not changed finds each one's glyphs where the
last frame left them, and the scene builder meets the warm text wall's
budget.

**Grounding** (at `54dc9bd`). The scene builder lays a frame's text out
twice: `Atlas.addFrameGlyphs` (`text/glyphs/src/atlas.zig:188`), called
from `draw/src/scene_builder.zig:221`, walks every run to rasterize what
the atlas lacks, and `glyphQuads` (`text/glyphs/src/pixel_grid.zig:94`),
called from `draw/src/scene_builder.zig:572`, walks it again to place
each glyph. Each walk decodes UTF-8, asks the erased fonts for every
advance and hashes every glyph's atlas key, about 300 instructions a
warm glyph. On the 1,000-text wall, 34,497 glyphs, they are about 10.4 M
of the builder's 16.5 M instructions a frame, and building primitives
takes 1,857 µs against SPEC.md §20.2's 150 µs
(`17-draw:02-scene-builder`'s Status).

**Plan.** Keep each text's positioned glyphs, its atlas entries among
them, from one frame to the next, keyed by what decides them: the run's
bytes, its style and the pixels per unit. A warm frame then does one
lookup per text and writes its glyphs; a text that changed, or one the
atlas started over without, is laid out again. The store is reserved at
`init`; a text that does not fit is laid out as today and counted, as
SPEC.md §17.2 says. Measure with `draw/`'s `zig build counts` first, to
find what each change saves, then time it.

**Done when.**

- [ ] `draw/`'s `zig build bench -- --check-targets`, in benchmarking
  mode, meets "1,000 texts, warm: building primitives < 150 µs" (left to
  `16-defects:14-builder-glyph-path`)
- [x] the test card's approved images and the tour's draws are
  unchanged, and `zig build counts` grows by no row elsewhere

**Waits for** nothing.

**Spec.** §9.4, §13.6, §17.2, §20.2.

**Status.** Done, by the owner's decision of 2026-11-28, with the
budget's box above unticked: `16-defects:14-builder-glyph-path` carries
the text wall's budget. Proposed by lane B on 2026-11-28, with its
approach approved by the owner.

`zui_glyphs.RunStore` keeps each text's glyphs that cover a pixel, each
its pen and its atlas entry, from one frame to the next, keyed by a hash
of the run's bytes and its style's `font`, `size` and `letter_spacing`
and the pixels per unit, and checked against the bytes it keeps, so a
collision is a miss. Its `addFrameGlyphs` replaces the atlas's in the
scene builder: a text it holds costs one lookup and adds no glyph, one
it lacks is laid out once, its glyphs added to the atlas as it goes, and
one the atlas has started over without (`Atlas.resets`) is laid out
again. When the frame's glyphs do not fit, it counts its texts' glyphs
as used before the atlas decides whether to start over, so the atlas
fills and starts over as it did. Its memory is
`zui_draw.Capacities.text_store`, reserved at `init`; texts no frame
draws any more make way, once a frame, for those it does, and a text
that still does not fit is drawn as `glyphQuads` draws it and counted in
`Diagnostics.texts_not_stored`, which is not a failure. Its quads come
from `glyphQuadAt`, the arithmetic `glyphQuads` uses, so they are the
same bit for bit; the draw tests build the same primitives from a kept
text, a text laid out and a text with no room, and the approved images
and the reference's hashes are unchanged. Counted with `draw/`'s
`zig build counts` against `eff7a0e`, and timed with `zig build bench`
in normal mode (Turbo Boost on, other work on the machine), so the times
are indicative:

| Scenario | Instructions per frame, before | After | Median build, before | After |
|---|---|---|---|---|
| 1,000 texts, warm caches (34,497 glyphs) | 16,602,013 | 9,387,360, −43.5% | 1,774.5 µs | 880.9 µs |
| 4,096 boxes, depth 8 | 268,997 | 263,886, −1.9% | 16.5 µs | 16.0 µs |

What remains, about 245 instructions a glyph, is the builder's own work,
which `16-defects:14-builder-glyph-path`'s Grounding breaks down.

## 16-defects:08-flat-sparkline — A flat sparkline above about 8 draws NaN geometry

A sparkline of a series that does not change draws a level line at any
value.

**Grounding** (at `56ece10`). `zui_widgets_views` widens a flat series'
span by `flat_span`, 1e-6
(`core/zui_widgets_views/zui_widgets_views.zig:364` to `:366`, `:1740`).
In f32, 1e-6 is lost beside a value above about 8, so a series such as
{50, 50} keeps a span of zero, scales by its inverse and makes NaN
geometry, which the frame's safety sweep panics on. The tour's Dashboard
and Vessels avoid it with `.baseline = 0`
(`apps/tour/src/screens/dashboard.zig:518`,
`apps/tour/src/screens/vessels.zig:866`). Found by
`11-polish:57-operations-pages`.

**Plan.** Widen a flat span relative to its magnitude, or draw a flat
series as a level line at its value without dividing by the span; check
the other uses of `flat_span` (`:479`, `:798`, `:1371`) for the same
loss.

**Done when.**

- [x] a test draws sparklines of flat series at 0, 50, 1e6 and -1e6,
  with and without a baseline, and every frame sweeps clean
- [x] the tour's `.baseline = 0` workarounds can be removed without a
  failure

**Waits for** nothing.

**Spec.** §17.2, §19.2.2.

**Status.** Done. A flat scale no longer divides by its span: `Scale.y`
puts every value of a scale whose span is not positive at mid-height, so
the sparkline drops its widening by `flat_span`, and a flat series draws
a level line at any magnitude: mid-height alone or beside a baseline at
its value, at the top or bottom beside a baseline below or above it. The
other uses of `flat_span` lose nothing: the chart's range always holds
0, so it is flat only at 0, and the timeline's ticks and `niceStep` use
it as a share in f64. A test draws flat series at 0, 50, 1e6 and -1e6,
with no baseline and with one at 0 or at the value; each frame sweeps
clean, every command's bounds are finite and the line sits where it
should; without the fix it crashes. With the tour's two `.baseline = 0`
workarounds removed, the tour's 108 tests pass; their removal lands with
the tour's own work. Core's `zig build test` passes in Debug,
ReleaseSafe, ReleaseFast and on x86-linux, and `check` on
wasm32-freestanding.

## 16-defects:09-tree-row-ids-on-32-bit — A tree row's id is the same on 32-bit and 64-bit targets

A tree's rows have the same ids in a wasm32 build as in a native one, so
the web worker's frames match the native tour's on a page with a tree.

**Grounding** (at `56ece10`). `treeRowId`
(`core/zui_widgets_data/zui_widgets_data.zig:2422`) mixes in an extra
`"high"` part when `usize` is narrower than 64 bits, so every row's id
differs between `wasm32-freestanding` and a 64-bit build. The web host's
`test-demo` compares the worker's frames with native ones byte for byte,
so `hosts/web/web/check_worker.mjs` leaves Manifests, the tour's page
with a tree, out of its walk.

**Plan.** Derive a row's id from the full 64-bit key the same way on
every target, as `zui.Id` does for other keys.

**Done when.**

- [x] a test of `treeRowId` passes under
  `zig build test -Dtarget=x86-linux` with the ids a 64-bit build gives
- [x] `check_worker.mjs` walks Manifests and `test-demo` passes

**Waits for** nothing.

**Spec.** §5, §19.2.2.

**Status.** Done. `zui.Id.keyedChild` mixes a full 64-bit key as
`indexedChild` mixes a `usize` one, and `indexedChild` is now
`keyedChild` on its index, so every 64-bit id is unchanged. `treeRowId`
is `tree_id.keyedChild("row", key)`, with no `"high"` part on narrow
targets. A test pins five row ids, keys `0` to `0xdead_beef_0000_0042`,
to the hashes a 64-bit build gave before the change; it failed on
`-Dtarget=x86-linux` with the old `treeRowId` and passes there now.
`check_worker.mjs` walks Manifests, and `hosts/web` `test-demo` matches
the native frames byte for byte in Debug and ReleaseSafe. Core's
`zig build test` passes in Debug, ReleaseSafe and on x86-linux (956 of
958, 2 skipped) and in ReleaseFast (958 of 958); `apps/tour`
`zig build test` 108 of 108. No other widget truncates a 64-bit key into
an id: the toasts' keys are `u32` and every other `indexedChild` takes a
`usize` index.

## 16-defects:10-tall-scroll-content — A scrolling element's content height is not its preferred height

A table of a million rows lays out inside a page as one of a hundred
does.

**Grounding** (at `56ece10`). A scrolling element passes the whole
height of its content up as its preferred size. With a virtual table of
about 800,000 rows or more, the page's f32 sums come out 2 px wrong, and
the sweep at `core/src/sweeps.zig:150` reports
`overflow_while_shrinkable`. Manifests caps its table at
`table_most_height` (`apps/tour/src/screens/manifests.zig:38`, `:826`);
a banner 4 px taller tripped the same check on the old Manifest page at
1440×900 (`11-polish:55-schedule-and-harbour`).

**Plan.** A scrolling axis prefers no more than its parent can give, its
content's extent kept for scrolling only; or sizes are summed in a way
that does not lose whole pixels at this magnitude. Find which first,
with a core test of a scrolling column of 10⁶ rows of 20 units in a
grow-sized page.

**Done when.**

- [x] that test sweeps clean in pixels and cells
- [x] Manifests' `table_most_height` can be removed with the tour's
  tests and cycles passing

**Waits for** nothing.

**Spec.** §9, §17.2.

**Status.** Done. The sizes were summed too coarsely, not preferred
wrongly: a `fit` scroll container prefers its content, as §8.1 says, and
the fix keeps that. A flow that overflows past 2¹⁶ units first holds
each shrinkable child larger than its content box to that box, or to its
minimum, as shrinking would bring it anyway, and sums the flow again
(`holdToContentBox` in `core/src/layout.zig`), so a child as tall as a
million rows leaves none of its rounding in the overflow that shrinking
takes back. `core/src/tests/scrolling.zig` declares a page of a title, a
table of 10⁶ rows of 20 units behind a scrolling body and a footer, at
1440×900 at a scale of 2 and at 640×384 (80×24 cells), scrolled to the
top, the middle and the end; before the fix it broke
`overflow_while_shrinkable`, and now the page, the table and its body
fill the viewport to the unit. With `table_most_height` removed, the
tour's tests (which broke the same invariant at frame 162 without the
fix) and the raylib cycle pass. Counts against `934cba1`: the largest
growth is the depth-64 tree's `endFrame`, +0.65%, the box tree's +0.59%;
every declaration is unchanged. Holding every oversized child in the
distribution loop instead cost the box tree's `endFrame` 3.0%, and
holding on every overflow 3.4%.

## 16-defects:11-node-graph-label-contrast — A selected node's port labels pass the contrast audit

**Grounding** (at `56ece10`). In the default design's light scheme, a
`nodeGraph` node that is selected or hovered draws its port labels
(`node_graph_port_label`,
`core/zui_widgets_views/zui_widgets_views.zig:1037`) in
`on_surface_muted`, #53555a, on #e2e5eb: Lc 70.5, below what
`zui_design.audit` asks of that text.
`apps/tour/src/cargo_flow_tests.zig:125` audits Cargo flow with nothing
selected for this reason.

**Plan.** Give the port label a role that holds its contrast on the
selected and hovered node's surface, in every scheme and density.

**Done when.**

- [x] `nodeGraph`'s previews audit clean with a node selected and
  hovered, in every scheme and density
- [x] Cargo flow's audit test selects a crane before auditing

**Waits for** nothing.

**Spec.** §18.3, §19.9.

**Status.** Done. The label was styled `.idle` whatever the node's
state, and its `on_surface_muted` held only on the idle surface: on the
focused node's, #e2e5eb in the light scheme, it measured Lc 70.5 (Lc 75
asked), and on the hovered node's, #e7ebf0, Lc 73.8. `graphNode` now
styles the title and the port labels in the node's state, and
`node_graph_port_label` takes `on_surface` while hovered, pressed or
focused, the role the state's surface is audited against. A test in
`core/zui_widgets_views/tests.zig` audits the selected preview with the
selected node hovered, another hovered, and the selected one clicked and
Tab pressed past it, in all four schemes and three densities: 36 audits,
none with a finding; it found both pairs before the change. Cargo flow's
audit, with crane 1 clicked and Tab pressed, finds nothing in light or
dark; it found two labels at Lc 70.5 before. The fluent, libadwaita and
breeze designs of `themes/` still audit clean.

## 16-defects:12-scripted-text-on-wayland — Text the test card's script types reaches its field on Wayland

The test card's script passes on the Linux host under Weston, as it does
on the terminal and raylib hosts.

**Grounding** (at `eff7a0e`). CI's "hosts/native: examples and targets"
job runs `zig build test-card -- --script` through the Wayland host
under a headless Weston (`.github/workflows/ci.yml:581`). It failed at
step 16, "type into the text field"
(`apps/test_card/src/script.zig:74`): the step types " ok" and expects
the field to read "zui ok", and it read "zui". That Weston has no input
devices, so it offers no seat (`.github/workflows/ci.yml:544`): no
`wl_keyboard`, so no `keymap` event, and the host's `key_state` stays
null. `WaylandHost.typeKey` (`hosts/native/linux/wayland_host.zig:1439`)
then types nothing, while `keyOf` still names each key from its US
place, which is why Tab, Enter, Escape and Space worked. A compositor
sends `wl_keyboard.keymap` before any key; the script's driver,
`ScriptThroughDisplayServerEvents` in
`hosts/native/examples/test_card.zig`, struck keys without one. The host
offers `useKeymap(null)` (`wayland_host.zig:1333`) for a harness without
a seat, and the host suite already calls it
(`hosts/native/linux/conformance.zig:60`). On a desktop (Hyprland),
whose seat sends a keymap, the script passed, and on X11, whose server
always has a keymap, it passed too.

**Plan.** The driver does what a compositor's seat would: before its
first key or text on Wayland, with no keymap received, it hands the host
the system's default through `useKeymap(null)`. A host test pins the
contract the driver relies on: without a keymap a key types nothing, and
once the default is handed over the same key types its letter. The host
and the script's expectation are unchanged.

**Done when.**

- [x] `zig build test-card -- --script` passes from `hosts/native/`
  under Weston, and with `ZUI_HOST_BACKEND=x11` under `xvfb-run`
- [x] the "hosts/native: examples and targets" leg passes in
  `zig build ci`
- [x] a host test pins that a key types nothing without a keymap and its
  letter once `useKeymap(null)` has handed over the system's default

**Waits for** nothing.

**Spec.** §7, §16.

**Status.** Done. The driver hands over the system's default keymap when
the compositor sent none, as a seat would; the test "without a keymap a
key types nothing, …" in `hosts/native/linux/conformance.zig` pins the
contract. The script passes all 16 steps under the CI container's
headless Weston and under its Xvfb with `ZUI_HOST_BACKEND=x11`, and on
Hyprland and Xwayland here. Found by every lane's local CI on
2026-11-28.

## 16-defects:13-test-compile-time — The tests that take minutes to compile

A change is checked in seconds, not minutes: no test binary takes much
longer to compile than the code it tests.

**Grounding** (at `8f6b96f`, measured on 2026-11-28 in Debug on this
machine, each after a one-line edit to `core/src/id.zig`). Core's
`zig build test` takes 169 s and `test-unit` 149 s, of which the tests
run for about 15 s. Each binary compiles zui again
(`core/build.zig:321`), which costs 1 to 3 s for most of them, but
`zui_widgets`' tests take about 2 minutes, `zui_widgets_views`' 36 s and
`zui_widgets_data`' 19 s, so `test-unit-2` takes 167 s against
`test-unit-1`'s 20 s. In ReleaseSafe, `test-unit` takes 426 s. The cost
is in the tests' own bodies: compiled with `-Dtest-filter`, all 19 of
core's binaries build from an empty cache in under 5 s, and
`zui_widgets`' with one test in under 30 s. The tour's tests,
`apps/tour/src/tests.zig`, take about 78 s to compile even filtered to
one test, since its harness reaches every screen.

**Plan.** Find which tests cost the time, bisecting with `-Dtest-filter`
and reading `zig build test-unit-2 --time-report`; the likely ones
instantiate a widget for every scheme, density and permutation at
comptime (`every input audits clean in every scheme and density` and its
siblings). Turn what need not be comptime into runtime loops over the
same values, and share one instantiation of what must be, without
dropping a case. Then the same for the tour's harness.

**Done when.**

- [x] after a one-line edit to `core/src/id.zig`, core's `test-unit`
  compiles and runs in under 45 s in Debug, and no binary of it takes
  more than 15 s to compile
- [x] the tests check every case they checked before, by count

**Waits for** nothing.

**Spec.** None; CLAUDE.md's *Verifying* says why it matters.

**Status.** Done. The time was not in the tests' bodies but in
`DesignSkin`: `styled` and the sixteen helpers that call it took the
part as a `comptime` parameter, so the compiler analysed `styled` once
per part for every `Ui` a binary declares, 2,136 times in `zui_widgets`'
tests, 94 of their 101 s of semantic analysis, as the compiler's
`--time-report` gives it per declaration. The part is now a runtime
argument, and the one fact `styled` read at comptime, whether a part has
a target, is a set built once. `zui_locale`'s test of CLDR's samples
unrolled an `inline for` over every generated locale, which LLVM took
five minutes to optimize in ReleaseSafe; it now loops at run time over a
table built at comptime. Measured on 2026-11-28 after a one-line edit to
`core/src/id.zig`: in Debug, `test-unit` takes 12 s, from 149 s, its
slowest binary `zui_widgets`' at 9 s to compile, from about 2 minutes,
and `zui_widgets_views`' and `zui_widgets_data`' 3 s; `zig build test`
takes 40 s, from 169 s; the tour's test binary compiles and runs in 12.5
s, from about 78 s. In ReleaseSafe, `test-unit` takes 129 s, from 426 s,
and `zui_locale`'s binary compiles in 17 s, from 5 minutes. Every binary
runs as many tests as before: 954 pass and 2 are skipped in Debug, and
`test-unit-2`'s eight binaries run 61, 36, 19, 18, 147, 56, 29 and 16.
The benchmarks do not reach `zui_widgets`, so the instruction counts
cannot move.

## 16-defects:14-builder-glyph-path — A warm glyph built into a primitive in a few dozen instructions

A warm glyph costs the scene builder a few dozen instructions from its
stored quad to its written record, and the warm text wall meets its
budget.

**Grounding** (at `af17157`, under Callgrind on the 1,000-text wall,
34,497 glyphs, per glyph a frame). The wall takes 9,387,360 instructions
a frame, about 272 a glyph, and 880.9 µs in normal mode against SPEC.md
§20.2's 150 µs. The text store finds a text in about 26 a glyph, mostly
a Wyhash of each text's bytes and its comparison
(`text/glyphs/src/run_store.zig:256`, `:273`), about 300 instructions a
text. The rest is `drawGlyphQuads` (`draw/src/scene_builder.zig:604`):
the quad, `glyphQuadAt` (`text/glyphs/src/pixel_grid.zig:69`) and its
`snapToPixel` (`:17`), about 18; its coverage turned back into pixel
bounds by `pixelBounds` (`draw/src/scene_builder.zig:614`, `:762`) with
`boundsOf` and `finite`'s NaN and limit clamps (`:849`, `:827`) and
culled by `touchesAnyPixel` (`:618`, `:670`), about 65; the record
appended by `addTexturedPrimitive` (`:623`, `:708`), `openBatch`
(`:730`), `appendTo` (`:718`) and `zeroed` (`:817`), about 50, of which
about 7 are Valgrind's client requests in the counts' build alone; the
quad's texture coordinates turned back into texels with four `@round`s
(`:628`), about 25, though the atlas's integers are the same values; and
about 28 on lines Callgrind does not attribute. The budget allows about
4 ns a glyph.

**Plan.** Write each glyph's atlas rectangle from the atlas's integers,
not from its texture coordinates. Cull and bound a glyph more cheaply: a
glyph's coverage is finite and small once its run's reach has passed
`touchesAnyPixel`, so its bounds need neither the NaN nor the limit
clamps, and the clip test can be done once a run where the whole run
lies inside the clip. Append a run's records at once: open the batch and
find its texture slot once a run, check the primitives' room for the
whole run, and write each record whole rather than zeroing it first. If
the store's lookup is still a significant share once those land, find a
text more cheaply, hashing fewer bytes or keeping the last frame's run
for each command in order. The primitives stay the same bit for bit.
Measure each change with `draw/`'s `zig build counts`, then time it.

**Done when.**

- [x] `draw/`'s `zig build bench -- --check-targets`, in benchmarking
  mode, meets "1,000 texts, warm: building primitives < 150 µs"
- [x] the test card's approved images are unchanged, and
  `zig build counts` grows by no row elsewhere

**Waits for** nothing.

**Spec.** §13.6, §20.2.

**Status.** Done. The first slice built the Plan: a text's glyphs are
placed out of line, `placeGlyphs` in `draw/src/scene_builder.zig`, each
record copied from a template and given its bounds and the atlas's
integers, one vector test standing for the clamps and the clip test, and
the run store keeps each glyph's extent in layout units and finds a text
by the last pass's run at its ordinal before hashing it.

The second slice, at the owner's choice of 2026-11-29, keeps what each
text command drew: a key of everything its records are made of (its
run's id, which the store never gives another run, the atlas's resets,
the pixels per unit, the header with its clip and transform, the color
as the device lowers it, its bounds, the clip's box and the transform's
map), where its records are and what was culled. A text whose key is the
last frame's keeps its records where the last frame left them, or copies
them toward the start when a record before it has gone, and skips its
placement and the cull of its reach; its records' texture index is
written again when the atlas's has moved. It is laid out again when its
records moved further on, or when a command taken back this frame may
have written over them. Consecutive texts share one binding: a commit
whose atlas is still in the open batch's slot skips the batch's search.
Tests build each change with records kept and without, the kept records
overwritten after each frame so a copy would show, for a text's run,
bounds, color, clip, transform, the scale, an atlas started over, the
device's lowering, a moved texture or batch, records moved either way
and a command taken back.

The third slice fixed the box tree, which slice one had slowed from 21
µs to 28 µs in benchmarking mode while its instructions fell: its vector
clip test read a rectangle's bounds back before their stores were done,
a blocked store forwarding for each rectangle. A rectangle is now tested
from its unclamped box in registers, as a glyph is, and falls back to
the old tests when that cannot tell; the text key is compared where each
part lies, for the same reason. Each frame's records stay in place, so a
frame like the last copies none.

Measured with `zig build bench` on the i9-10900K in benchmarking mode
(Turbo Boost off, `performance`), fastest build, each commit timed back
to back with the others:

| Scenario | `67c0e86` | `1538c6d` | Done | Budget |
|---|---|---|---|---|
| 4,096 boxes, depth 8 | 20.8 µs | 27.1 µs | 12.6 µs | < 25 µs: met |
| 1,000 texts, warm caches | 1,212.8 µs | 184.2 µs | 102.1 µs | < 150 µs: met |

Instructions a frame under Callgrind:

| Scenario | `eff7a0e` | `2a7dc68` | `1538c6d` | Done |
|---|---|---|---|---|
| 4,096 boxes, depth 8, build | 268,997 | 249,809 | 248,574 | 169,177 |
| 1,000 texts, warm caches, build | 16,602,013 | 3,063,326 | 1,240,203 | 1,090,940 |

The text wall is 32 instructions a glyph, from 481 at `eff7a0e`; nothing
is allocated after `init`, and the kept texts add about 450 KiB to it.

## 16-defects:15-node-graph-focus-ring-on-an-edge — A node's focus ring stands out from a selected edge beneath it

**Grounding** (at `f5d18fd`). In `nodeGraph`'s selected preview, in the
default design's light scheme, clicking an unselected node (node 0) and
pressing Tab focuses node 1, whose focus ring, #2a71d6, is drawn over
the selected edge's accent, #2269cd: 1.12:1, which `zui_design.audit`
reports. Found by `16-defects:11-node-graph-label-contrast`, whose test
clicks the node already selected to avoid it
(`core/zui_widgets_views/tests.zig`, the node graph's audit test).

**Plan.** Find whether the ring or the edge is at fault: a focus ring
that keeps its contrast against whatever lies under it (an outer halo of
the surface's colour), or a selected edge that does not run beneath a
node's ring. Then audit the case.

**Done when.**

- [x] the node graph's audit test clicks an unselected node and tabs to
  the next, and audits clean in every scheme and density

**Waits for** nothing.

**Spec.** §18.3, §19.9.

**Status.** Done. The edge was at fault, not the ring: an edge ran to
its port's centre, which lies on the node's border, so the selected
edge's accent met the focus ring just outside it, where the audit
measures the ring against what lies beneath it. The port's dot is drawn
over the node's border and covers the edge's end, so `nodeGraph` now
runs each edge from the outer rim of its output's dot to the outer rim
of its input's (`outerRimOfPort`), and the graph looks the same with no
edge beneath a node's border. The change stays in `zui_widgets_views`;
the shared focus ring and the design's tokens are unchanged. The node
graph's audit test in `core/zui_widgets_views/tests.zig` now clicks the
unselected node 0 and presses Tab to focus node 1: 36 audits (four
schemes, three densities, three pointers), none with a finding. Before
the change it found the ring, #2a71d6, against the edge's #2269cd at
1.12:1 (3:1 asked) in the light scheme. The edge test now checks that an
edge starts a port's radius beyond its node. The review's scripted
snapshots do not cover the node graph and did not move; Cargo flow's
tests pass.

## 16-defects:16-wire-payload-check-quota — The wire's payload check takes a source of any size

An application's source of a large struct, such as the tour's port
snapshot, compiles over the wire as a small one does.

**Grounding** (at `6a5eb6e`, confirmed at `c63c895`). `zui_wire` checks
every delivered type for pointers in one compile-time pass,
`checkPayloads` and `pointerIn` (`core/zui_wire/zui_wire.zig:621`,
`:649`), under Zig's default limit of 1,000 branches, counted against
the function that names `Encoder(Ui)` or `Decoder(Ui)`. The tour's
`Snapshot` is at that limit: `11-polish:62-port-model-gaps` kept its
yard to a flat `[5]YardPart` to fit, and one more field fails
`hosts/web`'s `check` and `test-demo`, first in `demo-stream` and
`replay-input`.

**Plan.** Give the check a branch quota that grows with the fields it
walks, with `@setEvalBranchQuota`, or walk each type once through a
memo; then a test with a source of a struct of a few hundred fields.

**Done when.**

- [x] a `zui_wire` test delivers a source of a struct of 300 fields
- [x] the tour's `Snapshot` can gain fields without failing
  `hosts/web`'s `check`

**Waits for** nothing.

**Spec.** §15.

**Status.** Done. Each type is searched for a pointer once, in a
declaration of its own, `PointerSearch(T).first_pointer`, which Zig
analyses under a branch limit of its own; the search of a type's fields
raises that limit by ten branches a field, and so do the encoding and
decoding of a struct's fields. So the cost no longer adds up in the
function that names the encoder, and a source of any width compiles. The
check's three compile errors keep their messages
(`zig build test-compile-errors` passes). The test "a source of a struct
of 300 fields round-trips" delivers a `Latest` of a generated struct of
300 fields, of four types, and a null, and passes in Debug, ReleaseFast
and ReleaseSafe; at 2,000 fields, tried once and not kept, the wire
compiled and only the test's own comparison reached the limit. The
tour's `Snapshot` with one more field, tried and not committed, passes
`hosts/web`'s `check`, and fails it without the change in `demo-stream`,
"evaluation exceeded 1000 backwards branches". Found on 2026-11-29 by
`11-polish:62-port-model-gaps`.

## 16-defects:17-dashboard-layers — The Dashboard draws within the sokol renderer's layers once its trends fill

**Grounding** (at `6ddb93f`). The sokol renderer starts a layer at each
clip after drawing and keeps 1,024. A sparkline draws a floating box for
every two units of its width, for its line and again for its shaded
area, so its layers grow with the window. Counted as the renderer starts
them, the Dashboard takes about 1,250 layers at 1440×900 and 1920×1080
after six simulated hours, from its KPI sparklines and charts. The
cycles leave too little time on the Dashboard to build that history, so
they print 0 overflows. Telemetry had the same fault, fixed in `6ddb93f`
with sparklines of a fixed width and a test that counts its layers
(`apps/tour/src/telemetry_tests.zig`).

**Plan.** Count the Dashboard's layers the same way after six hours at
1100×700 to 2560×1440. Then either draw its trends within a fixed number
of layers, or have the sparkline draw its line and area in fewer boxes.
The second is `zui_widgets_views`'s, and it helps every page.

**Done when.**

- [ ] a tour test holds the Dashboard to 512 layers after six simulated
  hours at every window size from 1100×700 to 2560×1440

**Waits for** nothing.

**Spec.** §13.6, §17.2.

**Status.** Done. Found on 2026-11-29 while fixing Telemetry's layers
for `11-polish:58-telemetry`. The Dashboard's test, "the Dashboard draws
in a few hundred layers at any window size once its trends have filled"
(`apps/tour/src/dashboard_tests.zig`), steps six simulated hours, until
each KPI's history holds its 36 samples, and counts layers with
`telemetry_tests.layersStartedAtClips`. Counted so, the Dashboard took
865 layers at 1100×700 and 1,248 at 1440×900, 1920×1080 and 2560×1440;
now it takes 45 at 1100×700 and 46 at the others, under the test's 512.
The 1,248 were the five KPI sparklines, each 83 boxes for its line and
83 for its area, and the tide chart's two lines of 191 boxes, every box
a floating element and so a clip. The fix is the sparkline's and the
chart's, so it helps every page: `zui_widgets_views` lays a line's
columns, an area's and a baseline's dashes out as boxes in flow inside
one floating row, which clips once, instead of a floating box each. The
look is the same, 2 units a column and at most 240, and a sparkline or
chart line is now at most two layers however wide (`tests.zig` counts a
sparkline's clips at widths 120 to 2000). The sparkline is in no counted
scenario of `core/bench/`. A column is now two elements, its column and
its box, where a floating box was one, so a full-width line takes up to
480 elements, which the tour's 16,384 holds.

## 16-defects:18-idle-check-and-the-minute-wake — The web page's idle check holds while the port's clock turns

`hosts/web`'s `test-site` passes every run, as it did before the port
model woke the frame.

**Grounding** (at `07a77ee`). `check_site.mjs` allows 3 frames in a 2 s
idle wait, `idleFramesMost`, sized for the tour's heartbeat, which
refreshes its status bar each whole second. The port feed also wakes the
frame when the shown minute turns: every 2 s of real time at 30×. A
minute's wake that misses a heartbeat's frame makes 4, and the check
fails, as "the tour drew 4 frames in 2 s idle on the Overview, under the
mouse". Measured with a fresh cache each run: 2 failures in 5 at
`f717bb6`, 1 in 5 at `a27fef5`, once in the container at `a27fef5`. A
gate that opens and shuts every simulated minute changes nothing, so the
yard's events are not the cause.

**Plan.** Either the feed's minute wake and the heartbeat share a frame,
so that the port's clock costs no frame of its own, or the check counts
the frames the page's state asks for and allows one for each minute
turned. Prefer the first: it is what an idle page should cost.

**Done when.**

- [x] `test-site` passes ten runs in a row, each with a fresh cache
- [x] a tour test shows a minute's turn and a heartbeat drawn in one
  frame

**Waits for** nothing.

**Spec.** §14, §20.2.

**Status.** Done. Found on 2026-11-29 by local CI's
`hosts/web: test-site`, with its cause measured by
`11-polish:62-port-model-gaps`'s worker, and seen in `test-host` too, as
"the worker took 4 turns in 2 s idle on Clickable Chaos, with reduced
motion". The first of the Plan's ways was taken, and it took two
changes. The port feed is told the heartbeat's phase
(`PortFeed.followHeartbeat`), and the shown minute's turn waits for the
first heartbeat at or after it, both where the frames step the model
(`nextChangeAt`) and where the producer does
(`nanosecondsUntilNextStep`, the web's way): the feed's clock starts at
the first frame, so without that its minutes turned a frame after a
heartbeat, or at any phase on the web, and cost a wake of their own. And
the web host clears a wake after it steps its tasks, not before, since
the frame that turn runs draws what they published; a producer's wake
inside a heartbeat's turn had cost a second turn on the next animation
frame. Measured here by running each check's Node script ten times on
one page built from this commit, the tour unchanged between runs:
`check_host.mjs` 10 passes in 10, from 2 and 5 failures in 10 with only
the frames' minute aligned, and `check_site.mjs` 10 in 10, from 2
failures in 5 at `f717bb6`. The tour's tests show the minute never
waking the frame on its own, on the frames and on the producer.

## 16-defects:19-cells-audit — Dashboard and Harbour map audit clean in cells

**Grounding** (at `304f6db`, with `11-polish:47-design-switcher`'s
changes). Audited with `zui_design.audit` on a renderer that lays text
out in 8×16 cells, after Tab focuses a control, two pages have findings
in every design, zui's default included, in light and dark:

- the Dashboard's berth rows, `dashboard.berth`, are targets 752 by 16,
  under the pointer's floor of 24: a row is `berth_row_height_in_cells`,
  one cell, tall (`apps/tour/src/screens/dashboard.zig:26`, `:685`);
- the Harbour map's wave rows inside `harbour_map.map`, drawn in cells
  by `waveGlyphs` (`apps/tour/src/screens/harbour_map.zig:718`), are
  #53555a on the sea's #4e6068, 1.14:1, in the default's light theme;
- its vessel tags, `harbour_map.vessel`, drawn as arrows in cells by
  `marker` (`:1253`), are 4.38:1 in light (#00823a on #def8e2) and
  2.80:1 in dark (#06823b on #0f3419), and one is #2269cd on itself,
  1:1.

In pixels both pages audit clean in every design. The tour's
every-screen audit leaves the two out in cells,
`screens_not_yet_audited_in_cells` (`apps/tour/src/tests.zig:374`), and
still declares them there with clean diagnostics.

**Plan.** Give a berth row in cells two cells of height, or make the
row's target the floor's height while its text keeps one line. Draw the
Harbour map's waves and arrows in cells in roles that meet their
contrast on the sea and on a vessel's own fill, as the pixel map's
plates do, and keep the 1:1 tag from drawing on its own color.

**Done when.**

- [x] the tour's audit test audits both pages in cells in every design,
  with no finding, and `screens_not_yet_audited_in_cells` is gone

**Waits for** nothing.

**Spec.** §18.3, §19.9.

**Status.** Done. Found on 2026-11-29 by `11-polish:47-design-switcher`.
A berth row in cells is two cells, 32 units, tall, so its target clears
the floor of 24. In cells the sea is its deep color alone, since no text
color keeps its contrast along a whole gradient, and a wave row is drawn
in whichever of the page's surface and text colors has the more contrast
on it. A vessel's arrow in cells sits on a fill of its own, a phase's
color with its partner role for the arrow, so no tag is drawn on its own
color. The pixel drawing is unchanged. The audit test lists both pages
in cells with the rest, in every design, light and dark, and
`screens_not_yet_audited_in_cells` is gone.

## 16-defects:20-pipeline-in-stages — A pipeline that runs each check once, at the stage that can catch it

A push is checked in minutes, and nothing is checked twice: each check
runs at the cheapest stage that can catch what it exists to catch, the
check before a push fits its own limit, and no workflow or document
names what the code can list.

**Grounding** (at `c93dd25`, from `PIPELINE-AUDIT-2026-11-29-c93dd25.md`
§3 and §4, an audit that read the workflows, the hooks, every build
file, GitHub's record of the last 40 runs and local CI's logs, and ran
nothing).

- **F-01, F-02: every check, everywhere, on every push.** A push that
  reaches core starts 96 jobs (`.github/workflows/ci.yml`), 50 nine days
  before, and uses 108 to 220 runner-minutes. GitHub runs 20 at once, so
  the run takes 8 to 15 minutes, and a job waits 159 to 274 s on average
  before it starts. Core's 19 test binaries are compiled 16 times in one
  run, and the 256 compile-error cases run 4 times.
- **F-03, F-04: the check before a push is CI again, and does not fit.**
  `.githooks/pre-push:21` runs `tools/ci/local_ci.py` under
  `timeout 600`; after a core change it needs about 1,100 s, and on
  2026-11-29 it was stopped at the limit with about 15 legs never
  started. It runs no test of a Windows or macOS leg, and seven of the
  nine failed runs failed there.
- **F-05, F-06: checks that have drifted from the code.** `ci.yml:431`
  screenshots `overview`, which `f866997` removed, so the next push
  fails. The tour's runs that "visit every screen" show 12 of 13 screens
  on raylib and 10 of 13 or 14 on the native host (`ci.yml:427`,
  `:569`). The tour's run reports its last frame's diagnostics alone,
  and exits 0 whatever they were (`apps/tour/src/root.zig:448`, `:284`).
- **F-07, F-08: work done twice within a run.** Legs that share a cache
  key save one cache between them (`ci.yml:105`, `:304`). Five of
  `hosts/web`'s legs, and four pairs of jobs, each build one package
  twice.
- **F-09: four descriptions, and no tests.** The pipeline is written in
  `ci.yml`, in `docs/development.md`, in CLAUDE.md's *Verifying*, and
  again in `tools/ci/local_ci.py`'s own reading of the workflow. Neither
  that program nor `.github/scripts/affected_packages.py`, which decides
  which jobs run, has a test.

It carries "The pipeline in stages", under *Made* in
`roadmap/decisions.md`.

**Plan.** The audit's §6: ten packages in four waves, each written to be
handed whole to a worker, with the files it owns, its steps, its checks
and its commits.

- **Wave A,** four side by side: A1, the workflows' first pass and
  `full.yml`; A2, runs of the tour and the test card that count every
  frame and fail by exit code; A3, `test-unit-tracy` and `-Dpackages`;
  A4, the script that picks the jobs, with tests.
- **Wave B,** four side by side: B1 to B3, a `smoke` step in
  `hosts/native/`, `renderers/terminal/` and `examples/template/`; B4,
  `zig build gate` and the `pre-push` hook on it.
- **Wave C:** C1, the workflows call what waves A and B added.
- **Wave D:** D1, CLAUDE.md's *Verifying*, the documents and the
  measurements.

An orchestrated run follows the audit's §2. A package that finds a
failure in code it did not write stops and reports it, and what it found
becomes an item of this group.

**Done when.**

- [ ] `ci.yml` is the audit's §5.2: a change to core starts 28 jobs, and
  `tools/ci/local_ci.py --all --list` prints 20 `container` lines, from
  72; `full.yml` holds every leg that left, and runs each night `main`
  has moved, on demand and on a tag
- [ ] the tour's and the test card's runs count every frame, the tour's
  shows every screen it is offered, and each exits with an error when a
  frame was not clean; no workflow or document names a screen or a count
  of frames for them
- [ ] `zig build gate`, after a one-line edit to `core/src/id.zig`,
  passes in under 5 minutes here, and the `pre-push` hook runs it
- [ ] `affected_packages.py` has tests, CI runs them, and one of them
  fails when a package has no job
- [ ] CLAUDE.md's *Verifying* names stages and steps, and repeats no
  command a step holds
- [ ] on GitHub, each of the first two runs that reach core starts at
  most 30 jobs, uses under 140 runner-minutes and ends within 10
  minutes, and no cache fails to save; the full matrix has run once, and
  each failure in it is an item

**Waits for** nothing. The last box waits on a push, which is the
owner's.

**Spec.** None. Every test of SPEC.md §20.1 still runs, the terminal's
on Linux, Windows and macOS on every push. CLAUDE.md's *Verifying* is
rewritten by the item's last package.

**Status.** All ten packages of the audit's §6 have landed (A1 to D1,
`442e81f..5f104cc`). `ci.yml` is §5.2's 28 jobs, calling steps, and
`full.yml` runs the rest of the matrix each night `main` has moved, by
hand and on a tag. The tour and the test card fail by exit code and go
through every screen and scene; `zig build smoke` runs the windowed
checks of `hosts/native/`, `renderers/terminal/` and
`examples/template/`; `affected_packages.py` lists what a change
reaches, with 19 tests; `zig build gate` is the `pre-push` check; and
CLAUDE.md and `docs/development.md` describe the pipeline by stages and
steps. Measured here: the gate after a one-line change to
`core/src/id.zig` passes in 391 s, warm, against 600 s (about 1,100 s
for the old check), `test-all` 176 s of it; `local_ci.py --all --list`
prints 20 `container` legs, from 72; the small packages' leg passes in
125 s in its container. Found along the way: three of `profile`'s timing
tests fail when other builds load the machine (`16-defects:21`), so
`test-all` runs its packages one at a time; `hosts/native`'s X11 INCR
clipboard test failed once under a full `test-all` here and passed three
times after (`16-defects:22`); raylib's review step in `ci.yml` still
greps `diagnostics ok` (`16-defects:23`). Waiting on CI: for the first
two runs that reach core, at most 30 jobs, under 140 runner-minutes,
under 10 minutes from start to end, no log with "Unable to reserve
cache", and no new failure (F-04's Windows failures excepted); then one
`gh workflow run full.yml`, read the same way; and the first push
reaching `hosts/web/` still publishes Pages, its first job saying
`publish=true`. Record the numbers here.

## 16-defects:21-profile-tests-under-load — profile's tests judge timings of their own, not the machine's

`profile`'s tests pass on a machine as busy as `test-all` side by side
makes it, so `test-all` need not run its packages one at a time for
them.

**Grounding** (at `2a76469`). The tests run the fixture,
`profile/tests/injected.zig`, under the collector and analyze the trace
it wrote. The fixture spins on the wall clock (`spinFor`,
`injected.zig:136-139`), and the collector stamps zones with the real
clock (`core/zui_profile/clock.zig:11`, `rdtsc` or monotonic), so a 500
µs `planBerths` spin pre-empted on a loaded machine is recorded as
several ms and reported. Three tests failed when `test-all` ran packages
side by side: `analyzer_tests.zig:127`, which printed "a clean run found
slow_zone:planBerths@injected.zig:142"; `:181`, whose packed loop must
count under 20 last-level misses per thousand instructions (`:189`); and
`query_tests.zig:80`, which wants the slowest frame to be one of
`chartCourse`'s. Others judge timings the same way: `chartCourse`'s 11
to 20 ms (`analyzer_tests.zig:149`) and median (`query_tests.zig:150`),
`--compare`'s ratios (`:177`, `:202`), the lead of every test that
expects an injected problem to rank first, which a slow `planBerths`
outranks, and the rebuilt module's lead (`analyzer_tests.zig:360`).
Reproduced here before the fix, with two busy loops a core:
`--explain-frame slowest` failed 1 run in 3.

**Plan.** A test whose verdict rests on time retimes the recorded trace
onto a clock it sets before analyzing it, rather than judging the
machine's. Each thread's records keep their order, and across threads
the order the run gave them; every zone and read the test names takes
what it is charged, every other record a step of 1 µs after its thread's
last, and a thread never stamps behind another's latest record, so a
wait spans what it waited for. The collector's measured cost and the
calibration are rewritten to match. Where a verdict rests on hardware
counters as well, the clock charges them too. The fixture's runs stay
real for what they check of the recording: zones, source locations,
capabilities, call stacks, samples and I/O.

**Done when.**

- [x] no test of `profile` judges a duration or a count it did not
  choose, and none was skipped or had a bound widened
- [x] `zig build test` in `profile/` passes 3 runs in 3 with every core
  busy, in Debug, and once in ReleaseSafe
- [x] `test-all` runs its packages side by side, and `zig build gate`
  passes so three times in a row

**Waits for** nothing.

**Spec.** None.

**Status.** Done, with `16-defects:29-sampled-loads-under-load`, which
fixed the last test to fail side by side: `test-all` runs its packages
side by side, and the gate passed three times in a row, its times under
that item. `profile/src/test_clock.zig` retimes a trace onto a `Clock`,
charging the fixture's zones and reads what they spin or read for
(`planBerths` 500 µs, `chartCourse` 12 ms, `sumTideTable` 200 µs, each
`fileReadPositional` 2 ms). The clean run, the slow function, the
blocking read, the cache-hostile loop, the run without counters, the
serial reads, the rebuilt module, `--explain-frame`, `--top time`,
`--zone` and `--compare` are judged on it; the slow function now costs
exactly 12 ms a call, and its median exactly 12,000 µs. The packed
loop's test is now "a loop counted just under 20 last-level misses per
thousand instructions is no finding", on counters the clock charges
(19.99), and its zone's rate shows the collector recorded counters at
the zone's ends. `--compare` judges runs whose charges vary by 1% from
seeds of their own, the slower `chartCourse` charged 30% more, so the
fixture's `--slowdown-percent` is gone. The cache-hostile loop keeps the
counters it read, which load only raises. Measured here: 48 tests in 3
runs of 3 with 40 busy loops on 20 cores, which failed 1 run in 3
before; ReleaseSafe once. The side-by-side `test-all` trial failed, so
`test-all` still runs one package at a time. With `core/src/id.zig`
changed so the gate reaches every package, the gate passed in 384 s one
package at a time, `test-all` 169 s of it, after a warm run of 386 s.
Side by side, its first run failed in 317 s, `test-all` 103 s, in
`hosts/native`: `x11_conformance`'s "on X11 an owner's INCR transfer is
read in chunks, and one past the bound is cut at a character, the rest
counted as left out" got an empty reply in place of the 20,001
characters (`hosts/native/linux/x11_conformance.zig:819`), the flake
under load found by `16-defects:20-pipeline-in-stages`. `profile` and
the other 15 packages passed. Retried side by side once
`16-defects:22-x11-incr-clipboard-race` had landed: two runs passed, in
323 s with `test-all` 104 s and in 317 s with `test-all` 103 s, and the
third failed in 319 s, `test-all` 104 s, in `core`: `zui_profile`'s "a
loop striding across a large array misses the last-level cache far more
often than the same loads from a packed one"
(`core/zui_profile/counters_tests.zig:219`, `:245`) sampled no loads at
all, "0 in the large array, 0 in the packed one". `profile`,
`hosts/native` and the other 14 packages passed.

## 16-defects:22-x11-incr-clipboard-race — On X11 the INCR clipboard test answers only the host

**Grounding** (at `2a76469`). The test "on X11 an owner's INCR transfer
is read in chunks, …" (`hosts/native/linux/x11_conformance.zig:803`)
failed under a full `test-all` here at `:819`, the reply's text empty
instead of 20,001 bytes. Its `OtherClient` owns `CLIPBOARD` (`own`,
`:594`) and answers every `SelectionRequest` it receives with the test's
answer (`answerRequest`, `:675`); for `INCR` it keeps one transfer,
`incremental`, and replaces it with each new request's (`:684`). On this
desktop two other X clients ask every new owner of `CLIPBOARD` for its
targets: Hyprland's XWayland bridge (window `0x200002`, beside its
`_NET_SUPPORTING_WM_CHECK` window `0x200005`), which hands the selection
to Wayland's clipboard history (`wl-paste --watch`), and a second client
(`0x400000`). Traced by printing each request the other client answers:
when both arrive before the host's, the host's request replaces theirs
and the test passes; when one arrives after it, it takes over the
transfer, the host's next chunk never comes, the read ends `.failed` at
the 2 s transfer bound (`x11_selections.zig:158`, `data_device.zig:47`),
inside `pumpUntil`'s 3 s (`:645`), and the test reads its empty text.
The ordering of `own` was not the cause: it already makes a round trip
after `SetSelectionOwner`. Nor the
`wl_registry … wl_compositor … unavailable` line, which a Wayland test
prints in passing runs too.

**Plan.** The other client answers only the window the test names when
it takes a selection, and refuses any other requestor, so no client of
the desktop can replace a transfer or count as answered. The host's
clipboard is read from its selection window, a drop's list from its
window; the tests that own a selection name the one that asks.

**Done when.**

- [x] the INCR test passes 20 runs in 20 idle and under a busy loop on
  every core, where it failed before
- [x] `hosts/native`'s `zig build test` passes with its session bus

**Waits for** nothing.

**Spec.** None.

**Status.** Done. Found on 2026-11-29 by the pipeline audit's
`test-all`. `OtherClient.own` takes the requestor it serves and refuses
every other with a property of `None`; the clipboard tests pass the
host's selection window and the drop tests the host's window. The host
is unchanged: a transfer an owner abandons is `.failed` at its bound, as
the test that never answers shows. Measured here with the test's binary
run directly, under a busy loop on every core: 57 passes in 60 before,
each failure at `:819`, and 60 in 60 after; 20 in 20 idle before and
after, and 40 in 40 under load once the drop tests were changed too.
`hosts/native`'s `zig build test` passes, 190 tests and 4 skipped.

## 16-defects:23-review-run-by-exit-code — The review's run fails by its exit code

**Grounding** (at `2a76469`). The tour's and the test card's runs fail
by their exit code when a frame was not clean
(`apps/tour/src/root.zig:571`, `apps/test_card/src/root.zig:264`), but
the review's did not. Its raylib target called `zui_app.run` directly
(`renderers/raylib/examples/review.zig:31`), so a `--frames` run logged
`diagnostics ok: false` and exited 0, and CI's raylib job, to fail on
it, piped the run through `tee` and grepped the log for
`diagnostics ok: true` (`ci.yml:429-433`), which breaks the rule that a
check fails by its exit code and nothing greps its output. The review's
web target, `hosts/web/examples/review.zig`, runs in a worker through
`zui_app.runWith` with no frame limit and no process to exit, so it has
nothing to change.

**Plan.** The review keeps whether a run with a frame limit was clean,
as the tour does: every frame's and every examination's diagnostics ok,
and no layer or glyph atlas overflow, set when the app ends.
`zui_review.run` runs a target as `zui_app.run` does and fails with
`error.ReviewRunNotClean` when it was not. The raylib target calls it
and forwards `runWasClean`; CI's step is the plain run. The log line
stays, and nothing reads it.

**Done when.**

- [x] a `--frames` run of the review on raylib exits 0 when clean and
  with an error when a frame was not clean
- [x] a headless test shows a clean run clean and an unclean one not
- [x] no workflow greps the review's `diagnostics ok` line

**Waits for** None.

**Spec.** None.

**Status.** Done. `zui_review.App` sets `run_was_clean` in `deinit` of a
run with a frame limit and reports it through `runWasClean`;
`zui_review.run` returns `error.ReviewRunNotClean` after it. The
headless test in `apps/review/src/tests.zig` runs three frames to the
limit on the fake host, and sees the run clean, and not clean once a
frame was not ok; a run without a limit stays clean. The review's tests
pass in Debug, ReleaseSafe and ReleaseFast (15 of 15). On raylib with
`DISPLAY=:0`, `zig build review -- --hidden --frames 30` logged
`diagnostics ok: true` and exited 0, and with the run marked not clean
on purpose exited 1. CI's step is
`xvfb-run --auto-servernum zig build review -- --hidden --frames 30`.

## 16-defects:24-raylib-smoke — raylib's runs are one smoke step

**Grounding** (at `2a76469`, after
`16-defects:23-review-run-by-exit-code`). `hosts/native/`,
`renderers/terminal/` and `examples/template/` have a `smoke` step that
CI calls (`hosts/native/build.zig:174`), but `renderers/raylib/` had
none: its job spelled out four runs as steps of its own, the tour's
visit of every screen, the test card's scenes, the test card's script
and the review (`ci.yml:417-433`), so a person reproducing the job here
had to type each one, and CLAUDE.md's *What the gate cannot run* had no
row for it.

**Plan.** A `smoke` step in `renderers/raylib/build.zig`, as
`hosts/native/build.zig`'s: a table of runs of the installed
executables, each with `--hidden`, each rerun every time and after the
one before. CI's job calls it. The screenshots stay a step of their own:
each takes its own absolute path and screen name, and a flag that takes
a screenshot of every offered screen would add to the tour's options
what only this job uses.

**Done when.**

- [x] `zig build smoke` in `renderers/raylib/` runs the tour through
  every screen, the test card's scenes and script and the review, and
  passes under a display
- [x] CI's raylib job calls it, and CLAUDE.md, `docs/development.md` and
  the package's `README.md` say so

**Waits for** None.

**Spec.** None.

**Status.** Done. `smoke` runs `tour --hidden --visit-every-screen 50`,
`test-card --hidden --frames 6`, `test-card --hidden --script` and
`review --hidden --frames 30`, one after another; each fails by its exit
code. It passes here under `DISPLAY=:0` (the tour drew 650 frames, the
test card 6, the review 30, each with diagnostics ok). CI's raylib job
has one step, `xvfb-run --auto-servernum zig build smoke`, then the
screenshot loop; the job's other steps are as before. The job's first
run under Xvfb is read with `16-defects:20-pipeline-in-stages`.

## 16-defects:25-local-ci-cross-check-of-packages — Local CI checks the snapshot packages for Windows and macOS

**Grounding** (at `2a76469`). For a job on a Windows or macOS runner,
`local_ci.py` runs no job but a leg per `zig build` command in it,
`zig build check -Dtarget=<cross>` with the command's `-D` options
(`zig_build_flags`, `tools/ci/local_ci.py:262`, `legs_of` `:279`). The
snapshots job runs `zig build test-all -Dpackages=...` at the root
(`.github/workflows/ci.yml:335`), so its leg was
`root: check x86_64-windows -Dpackages=apps/test_card,apps/review`,
which compiles only the root's `check`: `-Dpackages` reaches only
`test-all` and `check-all` (`addStepInEveryPackage` in `build.zig`), so
the leg repeated the leg of `zig build check` and compiled neither
package for the target.

**Plan.** A `test-all` or `check-all` given `-Dpackages` becomes a leg
of `zig build check-all`, with the same `-Dpackages` and the cross
target, named by its step.

**Done when.**

- [x] `local_ci.py --all --list` shows
  `root: check-all x86_64-windows -Dpackages=...` and the same for
  macOS, and no leg that repeats the root's `check` with `-Dpackages`
- [x] the leg's command passes here

**Waits for** nothing.

**Spec.** None.

**Status.** Done. `zig_build_cross_checks` names the step with the
flags, and a leg is keyed by directory, step, target and flags. The legs
now are
`root: check-all x86_64-windows -Dpackages=apps/test_card,apps/review`
and the same for `aarch64-macos`, 20 `container` legs as before.
`zig build check-all -Dpackages=apps/test_card,apps/review` passes for
`-Dtarget=x86_64-windows` and for `-Dtarget=aarch64-macos`.

## 16-defects:26-affected-packages-matrix-option — The script that picks the jobs has no option without a user

**Grounding** (at `2a76469`). No workflow passes `--matrix` to
`.github/scripts/affected_packages.py`; `ci.yml` and `full.yml` use
`--list NAME=a,b`. The option stays in the script's usage
(`affected_packages.py:4`), its arguments (`:82`) and `main` (`:111`),
and has a test of its own (`test_affected_packages.py:146`).

**Plan.** Remove `--matrix`, its test and the `json` import, keep the
`--list` half of the test of an unknown name, and read only `--list`
where the every-package-has-a-job test scans the workflow.

**Done when.**

- [x] `--matrix` is named nowhere but the audit's history
- [x] the every-package-has-a-job test still finds a package the
  workflow does not name

**Waits for** nothing.

**Spec.** None.

**Status.** Done. The script has one option, `--list`. The tests are 18
from 19: the test of `--matrix`'s JSON list is gone, and the test of a
name that is no package runs for `--list` alone. The fixture of the test
that finds a package without a job names two with `--list`, as `ci.yml`
does. `local_ci.py --all --list` still prints 20 `container` legs.

## 16-defects:27-lint-job-name — The lint job is named for what it runs

**Grounding** (at `2a76469`). The job `lint` in
`.github/workflows/ci.yml` is named `root: format, docs and check`
(`:81`), and its steps also test the scripts that pick and reproduce
CI's jobs (`:93`). On 2026-11-29 `gh api` answered that `main` has no
branch protection ("Branch not protected", 404) and that its rulesets
are `[]`, so no required check names the job; no other file names it by
this text.

**Plan.** Rename the job's `name:` to
`root: format, docs, check and CI's scripts`, keeping the id `lint`.

**Done when.**

- [x] the name is the new one, the workflows parse, and no live document
  names the old one

**Waits for** nothing.

**Spec.** None.

**Status.** Done. The owner approved the new name. The workflows parse
with PyYAML, and `local_ci.py --all --list` prints 20 `container` legs.

## 16-defects:28-gate-caches — The gate and test-all share no cache between checkouts and fetch nothing

**Grounding** (at `6785050`). When `ZIG_LOCAL_CACHE_DIR` is set,
`runInPackage` in `build.zig` (`:260-266`) gives each package's build a
directory of its own inside that one, so every checkout and worktree on
the machine that has the variable set shares those directories, and
parallel worktrees overwrite each other's entries and can be served a
stale binary. `tools/ci/gate.py` (`:124`) gives the gate's worktree, for
a `--head` that is not the clean working tree, a `ZIG_GLOBAL_CACHE_DIR`
of its own, `.git/local-ci/gate-global-cache`, which starts empty, so
its first run fetches sokol and raylib over the network and fails
offline.

**Plan.** `runInPackage` removes `ZIG_LOCAL_CACHE_DIR` from the
environment of the package's build, with `removeEnvironmentVariable`, so
each package uses its own `.zig-cache` inside the checkout, which
`.gitignore` already names. The gate stops setting
`ZIG_GLOBAL_CACHE_DIR` for its worktree and keeps dropping
`ZIG_LOCAL_CACHE_DIR` there. The paragraphs of `docs/development.md`
that describe both change with them.

**Done when.**

- [x] with `ZIG_LOCAL_CACHE_DIR` set, `test-all` leaves no directory of
  a package in it, and the packages' own `.zig-cache` directories are
  used
- [x] the gate's worktree run uses the environment's global cache and
  creates none of its own
- [x] no live document names `gate-global-cache` or a per-package
  directory of `ZIG_LOCAL_CACHE_DIR`

**Waits for** nothing.

**Spec.** None.

**Status.** Done. With `ZIG_LOCAL_CACHE_DIR` set to an empty directory,
`zig build test-all -Dpackages=themes,text/glyphs` passed, the directory
held only the root build's own `h`, `o`, `tmp` and `z`, and
`themes/.zig-cache` and `text/glyphs/.zig-cache` were written. The gate
run with `--head 17b9821 --base 17b9821~1`, which builds in
`.git/local-ci/gate-worktree` and reaches `profile`, passed all six
commands in 32 s and created no `gate-global-cache`; `profile` has no
lazy dependency, so that run shows no fetch for it, and the first run of
a package with sokol or raylib in that worktree is the one to read.
`.zig-cache/` is ignored in every package. `tools/ci/local_ci.py` names
a local cache of its own inside its container's cache directory for each
package, never one shared with a checkout, and is unchanged. A
`gate-global-cache` directory left by earlier runs, if one exists in a
checkout's `.git/local-ci/`, is no longer read and can be deleted.

## 16-defects:29-sampled-loads-under-load — core's sampled-loads test holds on a loaded machine

`test-all` runs its packages side by side only once no test's verdict
depends on the machine being otherwise idle.

**Grounding** (at `60b33ed`, found by `16-defects:21`'s trial). Of three
runs of `zig build gate -- --base HEAD` after a one-line change to
`core/src/id.zig`, with `test-all` set to `.side_by_side`, two passed
(323 s and 317 s, `test-all` 104 s and 103 s, against 384 s and 169 s
one package at a time) and the third failed in `core`'s `test-unit-1`:
"a loop striding across a large array misses the last-level cache far
more often than the same loads from a packed one"
(`core/zui_profile/counters_tests.zig:167-220`) printed
`loads sampled: 0 in the large array, 0 in the packed one` and failed in
`expectLoadsInTheLargeArray` (`:224-251`), which asks for at least one
precise load sample in the large array, and more there than in the
packed one. With the other packages' tests running beside it, the run
recorded no load sample at all.

**Plan.** Find why the run sampled no load under load: the sampling
period against the loop's length, samples dropped or throttled by the
kernel when other processes count too, or the sampling window ending
before the loop's loads are read back. Make the test's verdict hold
under any load without loosening its bounds (a loop long enough for the
sampling period at any load, a bounded wait for the samples, or a
verdict on samples the test feeds), then retry `16-defects:21`'s trial:
three side-by-side gate runs, each under `timeout 600`.

**Done when.**

- [x] the test passes 3 runs in 3 with every core busy, and its bounds
  are unchanged
- [x] three side-by-side gate runs pass, and `test-all` runs its
  packages side by side, its description, `PackagesRun`'s doc comment
  and `docs/development.md` saying so

**Waits for** nothing.

**Spec.** None.

**Status.** Done. Neither the loop's length nor the sampling period was
the cause, and no sample was lost: the loads ring held no `LOST`,
`LOST_SAMPLES` or `THROTTLE` record, and the test's thread opened its
events unrefused. On this machine (kernel 7.2, an i9-10900K, Comet Lake)
the precise-loads event, on the processor all the time it was enabled,
counted no load at all, read back as a count of 0 over runs of 60 to 180
ms, and fresh events in new runs counted none for up to 5 s, while other
processes' collectors and compiles loaded the machine; busy loops alone
never did it (40 of 40 runs, then 10 of 10, passed with 40 on 20 cores),
nor did `perf record` of the same event beside them. Reproduced with 16
loops of the test's own binary and 20 busy loops: 3 failures in 15, 4 in
12\. The collector now says so: at `deinit` it reads each thread's
precise loads but the writer's, and when they ran and counted no load,
`CAPS` is written again before `END `, `precise_loads` lacking "the
processor counted no load slower than 30 cycles", as when the kernel
refuses the event (`perf_events.LoadsTally`, with a test of its own;
`zui-profile` already reads the last `CAPS`). The two sampled-loads
tests record their run again for up to 1 s while no load was sampled in
either array, then judge the last run on bounds unchanged, or print
"precise loads not checked" with the reason. Measured here under the
same contention: 40 runs in 40 passed, 6 of them not checking precise
loads; 3 in 3 with 40 busy loops and 3 in 3 idle, each checked.
`test-all` runs its packages side by side. With `core/src/id.zig`
changed so the gate reached all 17 packages, three gates passed in a
row: 346 s with `test-all` 107 s, its checks compiled afresh, then 103 s
and 104 s, warm, with `test-all` 102 s and 103 s, against 384 s and 169
s one package at a time.

## 16-defects:30-windows-test-runner-exit — core's test runner exits on Windows in ReleaseFast

The full matrix fails only when a test does.

**Grounding** (at `3683e2b`, from the full matrix's run 46469780373 on
`7841839`). In the job "core: unit tests ReleaseFast, shard 2 of 2
(windows-latest)", `zig build test-unit-2 -Doptimize=ReleaseFast`
started at 17:08:16, and at 17:10:39 one of the shard's eight test
binaries (`core/build.zig:329-344`) failed with "test runner failed to
respond for 1m820.2us", printing no stderr. The summary's "331/331 tests
passed" counts the seven others: a runner that stops responding has its
results dropped (Zig 0.16's `std/Build/Step/Run.zig:1786-1791`), and the
log does not say which binary it was, since every run step is named "run
test". No unit-test timeout is set, so the 60 s limit
(`Run.zig:1844-1847`) applies only while no test runs: before the
runner's first message, between a test's request and its start, or after
the build runner sends `exit`. A hang inside a test would have run to
the job's 10 minutes instead. On `exit` the runner calls
`std.process.exit(0)` (`compiler/test_runner.zig:90-91`), on Windows
`RtlExitUserProcess` (`std/process.zig:858`), which ends the process's
other threads and then runs the loader's shutdown. `Io.Threaded`'s
workers are detached threads (`std/Io/Threaded.zig:2110-2120`), and its
`deinit`, which the runner calls after every test, waits for each to
leave `worker` (`:1725-1733`, `:1787`), not for its thread to end, so
threads can still be exiting when the process does. The shard passed in
ReleaseFast on Windows in the two other full runs of 2026-11-30, and in
ReleaseSafe in all three. No code in shard 2 calls Windows itself.

**Plan.** First name each run step after the module it tests, so a
failure's log says which binary it was. Then, on Windows, run that
binary's ReleaseFast build in a loop with every core busy until it
hangs, and take every thread's stack from the hung process
(`procdump -ma`, or WinDbg's `~*k`), to find whether it hangs starting
or exiting, and on what. Fix the cause where it lies: in zui's tests if
a test leaves a thread behind or holds a lock at its end, or upstream in
Zig, with a reduced case, if the runner's exit races its own pool, in
which case CI keeps the check and the item records the upstream issue.
No timeout is raised and no retry is added.

**Done when.**

- [x] a failing run step names the module it tests
- [x] the hang reproduced on Windows, or 200 runs of every shard-2
  binary in ReleaseFast under load pass without it
- [x] its cause found from the hung process's stacks and fixed, or
  reported to Zig with a reduced case
- [ ] three full-matrix runs pass core's Windows shards

**Waits for** nothing; its runs need Windows.

**Spec.** None.

**Status.** Opened 2026-11-30 from the failure above. The first slice is
done: each of core's unit-test run steps is named after the module it
tests, such as `run test zui_wire`, and the summary lines read
`+- run test zui_widgets 1 pass (1 total)`.

The second slice ran on Windows 11, 20 logical cores, with Zig 0.16.0,
shard 2's eight binaries built in ReleaseFast and copied out of the
cache. A Python driver spoke the build runner's protocol to each
(`--listen=-`: the metadata, every test by index, then `exit`), allowed
60 s for every answer outside a test and 120 s inside one, and took
every thread's stack with `cdb` from a process that passed either.
Without a pinned affinity, 16 drivers beside 20 busy loops ran each
binary 200 times in 157 s, and 381 runs of
`zig build test-unit-2 -Doptimize=ReleaseFast`, six at a time beside 16
busy loops, ran 3,048 binaries in 360 s, a watcher taking the stacks of
any test binary alive 20 s: neither met a timeout or a binary that
outlived its runner. Pinned to four cores, as CI's runner has, with
eight drivers and four busy loops, `zui_app` hung 6 times in about 650
runs, always in "a waited-on loop waits for a frame the render thread
holds no longer than Options.render_thread_answer_ns, and lives on". All
four captures read alike: the main thread was in the test runner's
`mainServer` → `Io.Threaded.deinit` → `join`, waiting for its pool, and
the one worker was `zui_app`'s `submitPending` →
`Queue.getOneUncancelable`, waiting for a frame or the queue's close.
The test had failed under load before its `session.stop()`, the only
call that closes that queue, and returned with its render thread still
running on the session in its dead stack frame. In Debug, a failure
injected at the same place made that thread panic on the overwritten
`frames_let_go` event ("reached unreachable", `std/Io.zig:1842`); in
ReleaseFast the same use after return is undefined, and here ended as
the wait above.

The fix is in `zui_app`'s tests: eleven tests that run a render thread
and stop their session only after their expectations now
`errdefer stopRenderThreadAfterFailure(&session)`, which, while the
render thread runs, lets go of what the scripted renderer holds and
stops the session. With the same failure injected the binary reports the
failure and exits; the pinned run that hung 4 times before ran its 800
runs with no hang, the test's 18 failures under load each reported as
one. `test-unit-2` passes in Debug and in ReleaseFast.

The hang reproduced here was inside a test, where the build runner has
no limit, and CI's failure was the 60 s limit outside one, so this does
not show what CI met: a render thread left on a dead frame can write
into the runner's own state, but no run here showed that. Two tests fail
under the pinned load and pass otherwise: in 800 pinned runs, "a render
thread that does not answer a detach or the stop is waited on no longer
than Options.render_thread_answer_ns" failed 61 times ("expected
.detach, found .release"), "a waited-on loop …" 18 times ("expected 2,
found 3"), and `zui_testing`'s "a host whose wait strands an event
posted to one window between the polls of two fails the suite" 10 times;
each wants its own item. What remains is three full-matrix runs that
pass core's Windows shards.

## 16-defects:31-gate-on-windows — The gate runs on Windows

**Grounding** (at `0f14247`). `zig build gate` fails on Windows before
it checks anything: `tools/ci/gate.py:16` imports `fcntl`, which
Windows' Python does not have, to lock the gate's worktree (`:119`,
`:122`); `tools/ci/local_ci.py:21` does the same for its lock (`:553`,
`:556`). On 2026-12-01 the gate's commands were run by hand on Windows
11 instead, each passing but `test-all`'s profile tests
(`16-defects:32`).

**Plan.** Take the lock in a way both systems have, such as `msvcrt`'s
`locking` on Windows beside `fcntl.flock` elsewhere, chosen at import,
or an exclusive create of a lock file. `local_ci.py` runs Linux
containers through Docker, which Windows has, so its lock is fixed the
same way.

**Done when.**

- [ ] `zig build gate` runs to its end on Windows and on Linux, and a
  second gate started while one runs waits for it on both
- [ ] `zig build ci -- --list` runs on Windows

**Waits for** nothing.

**Spec.** None.

**Status.** Opened 2026-12-01, found when the orchestrated run on
Windows came to push. `tools/ci/exclusive_lock.py` now holds both
scripts' locks (`fcntl.flock` where `fcntl` exists, else
`msvcrt.locking` on one byte, retried every 0.2 s while it waits), and
neither script imports `fcntl`. On Linux, `gate.py --all --list` and
`local_ci.py --list` run, and a second holder of the lock printed its
waiting message and acquired it 4 s later, when the first exited. The
`msvcrt` branch is unrun, and the two Done-when boxes wait on the owner
running them on Windows. `local_ci.py`'s `os.getuid`, `os.killpg` and
`start_new_session` are reached only when a leg runs, not by `--list`.

## 16-defects:32-profile-tests-on-windows — profile's tests that name functions fail on Windows

**Grounding** (at `0f14247`). On Windows 11, `zig build test` in
`profile/` passes 32 tests, skips 13 and fails 3: "a blocking read on
the UI thread leads both reports with the call site of its await"
(`profile/src/analyzer_tests.zig:169`), "a module rebuilt since the run
is refused, and the reports say why" (`:342`) and "the waits on the UI
thread are one query: --top waits" (`profile/src/query_tests.zig:135`,
failing at `:144`, which expects `awaitTideReport`). `report` reads
symbols only from DWARF beside an ELF, and on Windows says the PDB is
not read yet (`profile/README.md`, *Limits*), so every address stays
unnamed and each test's expected name is missing. CI runs `profile`'s
tests on Linux alone, so nothing caught it.

**Plan.** Either read the PDB's public symbols and line table, so
`report` names functions on Windows as it does on Linux, or until then
have each test that needs a name skip on Windows with the reason, as the
tests of counters and sampling skip, and say so in the README's
*Limits*. Which comes first is the item's to settle with the owner.

**Done when.**

- [ ] `zig build test` in `profile/` passes on Windows, every test that
  cannot run there skipped with its reason
- [x] `profile/README.md`'s *Limits* says what Windows' reports name

**Waits for** nothing.

**Spec.** The profiler's section of §19.

**Status.** Opened 2026-12-01 from the hand-run gate on Windows. The
owner chose to skip, not to read the PDB. The three tests that failed
and the test of a function no zone marks skip where `symbols.supported`
is false, which is also what makes `report` refuse with "the PDB is not
read yet"; the README's *Limits* says what Windows' reports name.
Linux's count of passing tests is unchanged. What remains is a run of
`zig build test` in `profile/` on Windows.

## 16-defects:33-render-thread-tests-under-load — zui_app's and zui_testing's timing tests fail on a loaded machine

**Grounding** (at `0f14247`, from `16-defects:30`'s runs). With core's
shard 2 in ReleaseFast pinned to four cores (a CI runner's size) under
eight drivers and four busy loops on Windows 11, in 800 runs: zui_app's
"a render thread that does not answer a detach or the stop is waited on
no longer than Options.render_thread_answer_ns"
(`core/zui_app/tests.zig:477`) failed 61 times, "expected .detach, found
.release", 48 of them in runs with no other failure, and 73 times in 200
unpinned runs under heavy load; "a waited-on loop waits for a frame the
render thread holds no longer than Options.render_thread_answer_ns, and
lives on" (`:721`) failed 18 times, "expected 2, found 3"; zui_testing's
"a host whose wait strands an event posted to one window between the
polls of two fails the suite"
(`core/zui_testing/host_conformance.zig:1164`) failed 10 times. Each
judges an ordering or a count that the scheduler decides under load.
Before `16-defects:30`'s fix, the second hung its runner when it failed.

**Plan.** As `16-defects:21` and `16-defects:29` did for theirs: find
what each assertion takes from the scheduler, and make the test decide
it, by events the scripted renderer and host signal, so its verdict does
not depend on when threads run. No timeout is raised and no retry added.

**Done when.**

- [x] each of the three passes 800 runs of the pinned load above, where
  it failed before

**Waits for** nothing.

**Spec.** None.

**Status.** Done. Each test waited on the render thread, or judged a
wait, for less time than a loaded scheduler can take to run a thread.
The first, with `render_thread_answer_ns` at 20 ms, waited in its second
and third turns for the render thread to release one of the second
window's frames, and reported `.release` unanswered when the thread was
not run in time, before the detach it hangs in. The second ran to close
once its held frames were let go, and a turn that found no frame
released within 20 ms was held back, so it counted three turns, not two
("expected 2, found 3"); and both stopped their session while the render
thread could still be drawing, so `stop` too could go unanswered
("expected 4, found 3" frames drawn). Each zui_app test now decides it:
`runToCloseWithAFrameOfEveryWindowFree` waits, bounded and on the
session's release event, before every turn until each open window has a
frame free, so the only wait that can pass the bound is the one the
scripted renderer hangs in, and the first test judges the time spent in
its turns and its `stop`, not its own waits;
`waitForRenderThreadToFinish` closes the queue and waits for the render
thread to end before the `stop` that must succeed. The step that the
second test judges needs no wait: its two frames are held from their
`endFrame`, the first in the renderer's submit until it is let go. The
third found an earlier check of the suite failing first: with
`prompt_ns` at 100 ms, the wait woken before it began (`WakeNotSticky`)
took longer under load. It now runs the suite's check of many windows,
`expectWindowsKeptApart`, which the other hosts of many windows reach
through `findHostViolation`, and is named for it; the stranded wait
lasts until the rescue at `lost_wake_ns`, 300 ms, whatever the load.
Neither `zui_app` nor the suite changed, and no bound was raised.
Measured here on Linux with shard 2's two binaries in ReleaseFast,
pinned to four cores, eight drivers: under four busy loops the tests
passed 800 runs in 800 before and after, so the load was raised until
they failed, to sixteen busy loops with the tests at `nice 19`. There,
before: the first failed 78 times in 800 (77 `.release`, one a turn held
back), the second 41 (31 turns held back, 10 a `stop` unanswered), the
third 9 (`WakeNotSticky`); after: 800 in 800 for each, and 800 in 800
under four busy loops. `test-unit-2` passes in Debug, 404 tests, and the
three pass under ThreadSanitizer.
