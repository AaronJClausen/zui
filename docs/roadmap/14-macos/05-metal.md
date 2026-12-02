## 14-macos:05-metal — Metal

macOS, and later iOS, draw through zui's own Metal backend.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`docs/roadmap/14-macos/README.md`), and Metal with it. None of this
  was audited, since there is no code.

It carries D-17 (*macOS and Metal*), under *Made* in
`docs/roadmap/decisions.md`.

**Plan.** A backend as the others are. Until there is hardware, its
shaders are compiled and its code type-checked on CI's macOS runners, so
the contract is held to Metal's model from the start.

**Done when.**

- [ ] the backend builds on CI's macOS runners from `18-gpu:02-shaders`
  onward
- [ ] it passes `17-draw:04-conformance-on-the-reference`'s suite on a
  Mac
- [ ] the macOS host of `14-macos:01-macos-host` draws the tour through
  it

**Waits for** `18-gpu:02-shaders`, `14-macos:01-macos-host`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.
