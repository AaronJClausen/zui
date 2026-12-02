## 14-macos:01-macos-host — The macOS host

Stage 10, `hosts/native/`: a Cocoa host passing
`03-contracts:03-conformance-suites`, its surface `.cocoa`, its event
loop on the main thread as AppKit requires, driving `zui_app` through
`10-reach:06-platform-owned-loop`'s `zuiRun`; vibrancy through
`NSVisualEffectView` as the system material
(`04-native-host:02-system-material`); many windows, a context each, as
`10-reach:05-many-windows` built on Windows; the EDR headroom that
`08-effects:06-hdr-and-wide-gamut` left unreported; a custom title bar's
chrome regions (`10-reach:04-window-decorations`); and the services of
`10-reach:03-services` (`NSPasteboard`, `NSOpenPanel`, the menu bar,
user notifications, `NSWorkspace`). `zui_sokol` draws into it through
Metal, which also first compiles the Metal that sokol-shdc wrote for
`08-effects:05-materials`' material shader.
