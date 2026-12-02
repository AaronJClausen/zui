## 24-mobile:02-ios — iOS

The tour runs on iOS unchanged.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`docs/roadmap/14-macos/README.md`), and Metal with it. None of this
  was audited, since there is no code.

**Plan.** As Android, on UIKit and Metal. It waits for the hardware
macOS waits for.

**Done when.**

- [ ] the host passes the pushed host's suite on a simulator
- [ ] the tour runs on a device

**Waits for** `14-macos:05-metal`, `21-windowing:03-touch-and-pen`.

**Spec.** §6.1, §16.3, §16.4.

**Status.** Not started.
