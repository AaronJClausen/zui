# 16-defects: Defects

Stage 16 of SPEC.md §21, in wave 0 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.4): the limits the core does
not yet keep; the Windows, Linux and terminal hosts' lost, stranded and
doubled events and settings; the glyph atlas until stage 12 replaces it.
Wrong today whatever else is decided. None depends on anything, and each
is small enough for one sitting.

**Done when:** a frame past `max_render_commands` sweeps clean; a pinch
on a custom recognizer zooms once it declines; the terminal is restored
after a signal or a panic; one oversize glyph costs only itself.

**Status.** In progress: `16-defects:01-core-limits`,
`16-defects:03-linux-host`, `16-defects:04-terminal-host` and
`16-defects:05-glyph-atlas` are done, and so is
`16-defects:06-environment-on-linux-and-web`, added on 2026-11-27;
`16-defects:07-warm-glyphs`, added on 2026-11-28, is not started;
`16-defects:02-windows-host` is built and cross-checked on Linux, and
waits on Windows for its tests.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `16-defects:01-core-limits` The limits the core does not yet keep | done |
| `16-defects:02-windows-host` The Windows host | waiting on Windows |
| `16-defects:03-linux-host` The Linux host | done |
| `16-defects:04-terminal-host` The terminal host | done |
| `16-defects:05-glyph-atlas` The glyph atlas, until it is replaced | done |
| `16-defects:06-environment-on-linux-and-web` The environment the Linux and web hosts leave out | done |
| `16-defects:07-warm-glyphs` A warm text's glyphs laid out once, not every frame | not started |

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

- [ ] the host suite posts an event to one window between the polls of
  two, and the next wait ends
- [ ] a release lost to another window arrives as `pointer_cancel`, and
  the next press captures
- [ ] a flood of moves past the inbox's size keeps every press and
  release
- [ ] `text_scale`, `locale` and `direction` arrive in the environment
  and follow a change

**Waits for** nothing.

**Spec.** §7.1, §7.2, §16.3.

**Status.** Built, cross-checked on Linux, and waiting on Windows. Input
arrival is a flag per window under the host's lock: an event sets its
window's and the shared event, a poll clears its own and resets the
event only when no open window's is set, and a window whose polls answer
false (closed, or after its terminate request) sets none, so the host
suite's case of a key posted between two windows' polls holds by
construction, and no closed window keeps a wait from waiting. The inbox
is `hosts/native/windows/inbox.zig`, with the Linux inbox's rule:
consecutive moves of one pointer become the last, and a full inbox drops
its oldest move, never a press or a release. `WM_CAPTURECHANGED` to
another window while a button is down ends the press as `pointer_cancel`
and clears the count, so the next press captures. `WM_SYSCHAR` is
swallowed in a window without a native menu bar, so Alt with a letter
arrives as a key alone, types nothing and does not beep, and is left to
`DefWindowProc` for Alt+Space and a menu bar's mnemonics. The session's
end is reported once from `WM_QUERYENDSESSION` or `WM_ENDSESSION`, and
`WM_ENDSESSION` (and the console's close, logoff and shutdown) returns
once a poll has reported the request, or after 5 s, handling sent
messages meanwhile. The environment reports `text_scale` from
`TextScaleFactor`, followed through a registry watch on its key
(`registry_watch.zig`), and `locale` and `direction` from
`GetUserDefaultLocaleName` and `LOCALE_IREADINGLAYOUT`, read again on
`WM_SETTINGCHANGE` (`regional.zig`). Cross-checked here:
`zig build check` from `hosts/native/` with `-Dtarget=x86_64-windows`
(Debug and ReleaseSafe) and `-Dtarget=aarch64-windows`, which compile
the host, its unit tests, its conformance tests and the examples; the
pure tests of `inbox.zig` and `regional.zig` run on Linux with
`zig test` (the package's `test` step runs `windows/` only on Windows);
the Linux host's tests unchanged. Waits on Windows for: from
`hosts/native/`, `zig build test --summary all` and the same with
`-Doptimize=ReleaseSafe`, which run zui's host suite (its flood and
two-window cases) and the new tests: "the session's end is held until
the record reporting it is polled, and reported once", "the session's
end waits no longer than it is given, and is reported without being
asked first", "Alt with a letter types nothing in a window without a
menu bar", "a press whose capture another window takes ends as a cancel,
and the next press captures again", "the text size, locale and reading
direction are reported at the first poll, and again when they change",
"without a text size set, the text scale is 1, and the user's locale is
reported", "a key for one window that arrives after its poll and before
another's ends the next wait, and once both are polled a wait waits", "a
window closed by its close button between the polls of two ends the next
wait, and then waits no more"; and
`zig build tour -- --frames 300 --cycle 30`, which must print
`0 layer overflows, 0 glyph atlas overflows, diagnostics ok: true`.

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
  mode, meets "1,000 texts, warm: building primitives < 150 µs"
- [ ] the test card's approved images and the tour's draws are
  unchanged, and `zig build counts` grows by no row elsewhere

**Waits for** nothing.

**Spec.** §9.4, §13.6, §17.2, §20.2.

**Status.** Not started. Proposed by lane B on 2026-11-28, with its
approach approved by the owner; it closes `17-draw:02-scene-builder`.
