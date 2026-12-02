# 10-reach: Reach

Stage 10 of SPEC.md §21: Linux and web hosts; services; window
decorations; many windows.

- **`10-reach:01-linux-host`:** Wayland, then X11; KDE blur where
  offered.
- **`10-reach:02-web-host`:** a canvas surface, on the loop
  `10-reach:06-platform-owned-loop` gives a host that cannot block.
- **`10-reach:03-services`:** clipboard, notifications, file dialogs,
  opening URLs, native menus, each an optional host declaration.
- **`10-reach:04-window-decorations`:** native by default; a custom
  title bar uses chrome regions so the OS still moves, resizes and snaps
  the window.
- **`10-reach:05-many-windows`:** one `Context` per window, with sources
  published into each.
- **`10-reach:06-platform-owned-loop`:** the browser's main thread,
  macOS, iOS and Android, driving `zui_app` from their own callbacks,
  and a surface the platform takes away and gives back.
- **`10-reach:07-x11-ibus`:** the input method on X11, over IBus's D-Bus
  protocol.

**Done when (each):** the host passes
`03-contracts:03-conformance-suites`, and the demo runs on it unchanged.

`14-macos:01-macos-host`, the macOS host, is set aside in
[14-macos](14-macos.md), and stage 10 is done without it.

## Items

| Item | Status |
|---|---|
| `10-reach:01-linux-host` Linux | done |
| `10-reach:02-web-host` Web | done |
| `10-reach:03-services` Services | done |
| `10-reach:04-window-decorations` Window decorations | done |
| `10-reach:05-many-windows` Many windows | done |
| `10-reach:06-platform-owned-loop` Hosts whose platform owns the loop | done |
| `10-reach:07-x11-ibus` The input method on X11 over IBus's D-Bus protocol | done |
| `10-reach:08-ring-edges-agree` WebGL and sokol agree on a ring's inner edge | done |
| `10-reach:09-turned-edges-agree` WebGL and sokol agree on a turned box's edges | done |
| `10-reach:10-light-lab-on-llvmpipe` Break It's line blocks within llvmpipe's tolerance | done |
| `10-reach:11-terminate-while-hidden` A Linux window on a hidden workspace ends on SIGTERM | done |
