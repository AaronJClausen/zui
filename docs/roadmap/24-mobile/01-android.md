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
  (`docs/roadmap/14-macos/README.md`), and Metal with it. None of this
  was audited, since there is no code.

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
`21-windowing:03-touch-and-pen`.

**Spec.** §6.1, §16.3, §16.4.

**Status.** Not started.
