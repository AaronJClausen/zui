## 21-windowing:03-touch-and-pen — Touch and pen on native hosts

The gestures built in stage 7 can be reached on Windows and Linux.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-17: Touch and pen reach zui only in the browser.** The Windows
  host reads legacy mouse messages and reports every pointer as a mouse
  (`hosts/native/windows/host.zig:475`, `:1291`); nothing handles
  `WM_POINTER`. The Wayland host takes a seat's pointer and keyboard
  only (`hosts/native/linux/wayland_host.zig:1304`). The X11 host uses
  the core protocol and XKB. Only the web host, through Pointer Events,
  sends touch and pen (`hosts/web/web/input_recorder.mjs:123`).

**Plan.** Pointer messages on Windows; the seat's touch and the tablet
protocol on Wayland; the input extension on X11. Each reports contacts
as the web host already does.

**Done when.**

- [ ] a pan, a pinch and a long press work on a touch screen on Windows
  and on Wayland
- [ ] a pen reports pressure and tilt
- [ ] the host suite injects contacts on each

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.1, §11.4.

**Status.** Not started.
