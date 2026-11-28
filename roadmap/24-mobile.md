# 24-mobile: Mobile

Stage 24 of SPEC.md §21, in wave 6 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.13): Android and iOS hosts,
pushed, on the contracts of stages 19 and 20 unchanged. Not audited,
since there is no code. The contracts of `19-present` and `20-input` are
written so that these need no change to them.

**Done when:** the tour runs on each, survives the background with its
state, and takes the system keyboard's typing.

**Status.** Not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `24-mobile:01-android` Android | not started |
| `24-mobile:02-ios` iOS | not started |

---

## 24-mobile:01-android — Android

The tour runs on Android unchanged.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-19: Lifecycle and environment stop short of mobile.** `Lifecycle`
  is sleep, wake, a terminate request and low memory
  (`core/src/input.zig:267`). The environment has no safe-area insets,
  no keyboard occlusion, and no word for whether the pointer is coarse
  or can hover. A renderer's `init` needs a surface, so an application
  cannot start before its first surface exists
  (`core/src/host.zig:202`). Dialogs, drops and file watching speak
  paths, not grants (`core/src/services.zig:57`). The Windows host never
  reports `text_scale`, `locale` or `direction`.
- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`roadmap/14-macos.md`), and Metal with it. None of this was audited,
  since there is no code.

**Plan.** A pushed host on the platform's loop, drawing through Vulkan
or OpenGL ES. Its surface comes and goes with the application's
lifecycle. Text entry is the text-input session; insets, the on-screen
keyboard and the back button arrive as the vocabulary says.

**Done when.**

- [ ] the host passes the pushed host's suite on an emulator in CI
- [ ] the tour survives being sent to the background and brought back,
  with its state
- [ ] a text field takes the system keyboard's typing and correction

**Waits for** `18-gpu:06-vulkan`, `19-present:04-loss-and-resize`,
`21-windowing:03-native-touch-and-pen`.

**Spec.** §6.1, §16.3, §16.4.

**Status.** Not started.

## 24-mobile:02-ios — iOS

The tour runs on iOS unchanged.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`roadmap/14-macos.md`), and Metal with it. None of this was audited,
  since there is no code.

**Plan.** As Android, on UIKit and Metal. It waits for the hardware
macOS waits for.

**Done when.**

- [ ] the host passes the pushed host's suite on a simulator
- [ ] the tour runs on a device

**Waits for** `14-macos:05-metal`,
`21-windowing:03-native-touch-and-pen`.

**Spec.** §6.1, §16.3, §16.4.

**Status.** Not started.
