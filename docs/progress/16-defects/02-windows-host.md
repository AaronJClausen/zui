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
