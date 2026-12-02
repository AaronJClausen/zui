## 11-polish:18-system-accent — The system's accent color

`Environment.accent`, reported by each host, so a design follows the
user's accent.

**Grounding** (at `f31e1ef`). The Linux host's portal settings carry
`accent-color` as `(ddd)`, and the host passes it over: its reader takes
only `u` values (`hosts/native/linux/desktop_bus.zig:299-313`), as its
test shows (`:366-399`). Windows reports its accent through `UISettings`
and `DwmGetColorizationColor`; the web host can read the page's
`AccentColor` system color.

**Plan.** `Environment.accent: ?Color` and its `EnvironmentChange`; the
Windows, Linux and web hosts report it; the host suite checks that a
change reaches the environment; `zui_design.Preferences` takes it as the
accent seed unless the application overrides it.

**Done when.** Core's tests; each host's tests and suite; the Linux host
reports the portal's accent; the Windows host's is waiting on CI if it
cannot be run here.

**Spec.** §7.2, §18.3.

**Status.** Done:

- `zui.Environment.accent: ?zui.Color`, null where the system has none,
  and `EnvironmentChange.accent`, which `Context` applies as every other
  field (`core/src/input.zig`); `core/zui_wire/tests.zig` round-trips
  it. SPEC.md §7.2 and §18.3 already named it.
- The host suite: `expectPostedEvents`, which `expectHostConforms` and
  `expectSteppedHostConforms` run, posts an accent change of `#1f7a5c`
  after the move and expects it in order. A harness that cannot deliver
  one returns false from `post`, as the raylib harness does.
  `expectPushedHostConforms` posts no events, so the web host's accent
  is held by its own tests and `test-host`.
- Linux: the portal's `accent-color` `(ddd)` is read (`dbus.Reader`
  gained `double`) into `DesktopSettings.accent`, an out-of-range
  channel as null, and reported through `ReportedEnvironment` on Wayland
  and X11 alike, so the first record carries 9 environment changes
  beside focus. Tests: the portal's answer and a change, unset
  `(-1, -1, -1)` and a channel of 2 as null (`desktop_bus.zig`); set,
  repeated (nothing sent), changed and unset on Wayland, set and unset
  on X11; both harnesses post the suite's accent through
  `onDesktopReport`. 88 of 89 conformance tests pass on each backend
  (the opt-in shown window skips), in Debug and ReleaseSafe.
- Windows: `DwmGetColorizationColor`'s color, opaque, at the first
  record and again on `WM_DWMCOLORIZATIONCOLORCHANGED`, null when it
  fails; `Host.forced_accent` stands in for the user's in tests. The
  harness posts the suite's accent by setting it and sending the
  message, and a test checks the first record, a change and a repeat
  that sends nothing. Run natively on Windows 11 on 2026-11-23, at
  `556822f`: `hosts/native/`'s `zig build test --summary all` passes 78
  of 78 tests in Debug and ReleaseSafe, among them the host suite on
  both windows and "the accent is reported at the first poll, and again
  when the colorization changes", and `check` passes for
  `x86_64-windows` and `aarch64-windows`.
- Web: `page_environment.mjs` reads the `AccentColor` system color from
  a hidden element's computed `color` as `#rrggbb` (`"none"` where
  `CSS.supports` does not know it) at the start, and again when the
  color scheme or forced colors change, since no event tells of the
  accent alone. `PageEnvironment.accent` parses it; native tests cover a
  change, an unset accent and five malformed values. `test-host` checks
  the page read a color (headless Chromium gives `#0075ff`) and that it
  reached the worker in its first settings.
- `zui_design.Preferences.from` takes `choices.accent` orelse
  `environment.accent`; two tests at the end of
  `core/zui_design/tests.zig`.
- Instruction counts against `f31e1ef`: every one of the 35 instruction
  rows +0.00%.
- Known flake, not this item's: `x11_conformance`'s INCR clipboard test
  failed 1 of 7 ReleaseSafe runs here while other builds loaded the
  machine (the text read back wrong), and passed 3 of 3 on `f31e1ef`;
  the change touches no clipboard code.
