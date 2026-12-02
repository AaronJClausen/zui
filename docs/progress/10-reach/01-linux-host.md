## 10-reach:01-linux-host — Linux

**Grounding.** `hosts/native/` has one directory per OS, and
`zui_host.Host` is a compile error on anything but Windows
(`hosts/native/zui_host.zig:8-11`); its build links Win32 libraries and
builds the examples only there (`hosts/native/build.zig:17-19`,
`hosts/native/build.zig:43`). The Windows host is the shape to follow:
an `Inbox` of events in physical pixels
(`hosts/native/windows/host.zig:84`), converted to layout units at
`zuiPoll` (`:203`, `:245`), a sticky wake cleared after the wait
(`:272`), and a harness that delivers what the OS would, synchronously,
to the host's own handlers (`hosts/native/windows/conformance.zig:36`,
`:66`). Its message loop runs on a thread of its own (`:348`) only
because Windows runs moves and resizes in a modal loop; a Wayland client
has no such loop, so one thread suffices. SPEC.md §16.4's `wayland`
surface is a display and a surface (`core/src/surface.zig:48`), the
objects of libwayland-client: EGL's and Vulkan's Wayland platforms take
exactly those, so a host that spoke the protocol itself would give a
surface no GPU driver can draw into. sokol-zig links libwayland-client,
libwayland-egl, libxkbcommon and EGL for its own Wayland window (its
`build.zig`, the `wayland` option), so linking them is the ecosystem's
way. `zui_sokol` draws into a native window only on Windows
(`renderers/sokol/src/renderer.zig:29`, `:50`, `:119`), through a
context of its own, as `renderers/sokol/src/wgl.zig` does with WGL; on
Linux sokol_gfx draws with OpenGL, so a `.wayland` surface is an EGL
context on a `wl_egl_window`. The tour on the host
(`hosts/native/examples/tour.zig:171`, `:114`, `:217`) names `.win32`
and reads the process's CPU time and the screen through Win32.

**Plan.** In slices, each passing `03-contracts:03-conformance-suites`
where it can run:

1. **A Wayland window** (`hosts/native/linux/`): libwayland-client with
   xdg-shell's interfaces written in Zig, a `.wayland` surface, integer
   scale from `wl_surface.preferred_buffer_scale`, the pointer, the
   wheel by notch, keys through xkbcommon with modifiers, the evdev code
   and typed text, focus, the close button, the cursor through
   `wp_cursor_shape_v1`, and waits on the display, an `eventfd` wake and
   a deadline. `zui_sokol` draws into `.wayland` through EGL; the tour
   runs on it; the host suite runs against an unmapped window, skipping
   with a message where no compositor runs.
2. **Repeat, lifecycle and the environment:** key repeat from
   `repeat_info`, SIGINT and SIGTERM as `.terminate_requested` (the
   handler sets a flag and wakes), the theme, contrast and reduced
   motion from the XDG desktop portal's settings over D-Bus, and power
   from UPower.
3. **Fractional scale, the clipboard, drops and file watching:**
   `wp_fractional_scale_v1` with `wp_viewporter`, `wl_data_device`'s
   selection as `zuiClipboard` and its drops as `files_dropped`,
   `zuiFileWatch` through inotify; `zig build theme` on Linux.
4. **Services,** `10-reach:03-services`'s shapes on Linux: notifications
   through `org.freedesktop.Notifications`, file dialogs through the
   desktop portal's `FileChooser`, URLs through its `OpenURI`, on the
   host's own D-Bus client; no `zuiMenus`, which Wayland lacks;
   `zig build services` on Linux.
5. **The IME:** `zwp_text_input_v3`, enabled while a frame asks for text
   input, its cursor rectangle at the caret, committed text as `text`.
6. **A custom title bar,** `10-reach:04-window-decorations`'s on Linux:
   `xdg-decoration` asked for client-side, presses on `.title_bar` and
   the edges handed to `xdg_toplevel.move` and `resize`, the caption
   buttons worked by the host, `window_maximized` from the toplevel's
   states; `zig build title-bar` on Linux.
7. **Many windows,** `10-reach:05-many-windows`'s on Linux: the host
   `.many`, a toplevel and a surface per window, and `zui_sokol`
   attaching a `wl_egl_window` and `EGLSurface` per window on one
   `EGLContext`; `zig build many-windows` on Linux.
8. **The material:** an alpha surface, KDE's `org_kde_kwin_blur` where
   KWin offers it, and `ext_background_effect_v1` where a compositor
   offers that, reported as `Environment.system_material`.
9. **X11:** an X11 host with the same reports, and `zui_host.Host`
   choosing Wayland when a compositor answers and X11 otherwise, its
   surface `.wayland` or `.x11`; `zui_sokol` draws both through EGL.

Slices 4, 6 and 7 were added when the Windows host's
`10-reach:03-services`, `10-reach:04-window-decorations` and
`10-reach:05-many-windows` had landed, so that the Linux host makes
every report the Windows host makes.

**Done when:** the host passes `03-contracts:03-conformance-suites` on
Wayland and on X11, in CI under a headless compositor and Xvfb; the tour
runs on it unchanged and idles at 0% CPU; and the theme example restyles
on a file change.

**Spec.** §7, §16.3, §16.4, §21 (stage 10).

**Status.** Slice 1 is done: `aab0e37` (`hosts/native/linux/host.zig`,
`hosts/native/linux/wayland.zig`, `hosts/native/linux/xkb.zig`,
`hosts/native/linux/keys.zig`) and `77e9448`
(`renderers/sokol/src/egl.zig`). On Hyprland with an NVIDIA RTX 2060
SUPER, the host suite and six tests of the host's own pass in Debug,
ReleaseFast and ReleaseSafe against a window the compositor never shows,
and skip with a message without a compositor; the tour drew 1,500 frames
across every screen in a tiled window, seen in a screenshot, with no
layer overflow; and Layout Lab idled at 1.2 to 4.4 ms of CPU over 10 s,
with 0 or 1 frames and no wakes, in five ReleaseSafe runs of six (the
sixth drew 96 frames for the pointer over the window). The native hosts'
CI gains a Linux job under a headless Weston, which passes (`d703a34`).

Slice 2 is done in `hosts/native/` alone, `3bd5c13`
(`hosts/native/linux/host.zig`, `hosts/native/linux/dbus.zig`,
`hosts/native/linux/desktop_bus.zig`), reporting what the Windows host
reports (`hosts/native/windows/host.zig:504`, `:534-544`, `:672-706`,
`:768-777`) where Linux has it. A held key repeats at `repeat_info`'s
rate and delay, each repeat a `key_down` with `repeat` set that types
again, and a wait ends at the next repeat. SIGINT, SIGTERM and SIGHUP
set a flag and wake, and the next poll delivers `.terminate_requested`,
after which the window reports closed; logind's `PrepareForSleep` is
`.suspend` and `.resume`. The theme, contrast and reduced motion come
from the portal's `org.freedesktop.appearance` settings (`ReadAll`, then
`SettingChanged`), and power from UPower's `OnBattery` and
power-profiles-daemon's `ActiveProfile` (`power-saver` is `.saver`),
each change as signalled, the buses' sockets waited on beside the
display. Without a bus, portal or daemon they stay at zui's defaults,
and `environmentSources()` says which answered. On Hyprland, with the
portal, UPower and power-profiles-daemon running, `init` took 1.9 ms in
all and the first record held the dark theme the portal reported; the
host suite and 13 tests of the host's own pass in Debug, ReleaseFast and
ReleaseSafe, 15 unit tests beside them, one of which plays the portal on
a `dbus-daemon` of its own and checks that its answer and signal arrive
and an impostor's signal does not (CI starts such a daemon). The tour
drew 300 frames across every screen with no layer overflow, and Layout
Lab idled at 9.7 to 15.2 ms of CPU over 10 s with 9 to 11 frames and no
wakes in three runs of four (the fourth drew 58 frames for the pointer),
as `d703a34` did the same day (10.6 and 12.8 ms, 9 and 10 frames): a run
counted no reads of either bus while idle, and the frames come from the
compositor's events. Not reported yet: `.low_memory` (the Windows host's
memory notification has no unprivileged counterpart but pressure
triggers), reduced transparency and text scale, which the portal does
not carry.

Slice 3 is done in `hosts/native/` alone, `3f3d57a`
(`hosts/native/linux/data_device.zig`,
`hosts/native/linux/file_watch.zig`). With `wp_fractional_scale_v1` and
`wp_viewporter` both offered, the record's scale is
`preferred_scale / 120` and the buffer `round(size × scale)` with a
buffer scale of 1; one function, `pixelsPerSurfaceCoordinate`, converts
surface coordinates, and `forced_scale` still wins. `zuiClipboard`, in
`10-reach:03-services`'s shape, offers a `wl_data_source` of three text
types and reads the selection through a pipe from the wait loop, each
transfer bounded at 2 s, into 64 KiB with text past it cut at a
character and counted; until another selection is named, a read answers
the last text written. Hyprland names a selection only to the focused
client, so the unshown suite reads its own text, and an opt-in test
(`ZUI_HOST_TEST_SHOWN_WINDOW=1`) shows a window for a moment and reads
back through the compositor; the suite leaves the desktop's clipboard
empty, as the Windows host's overwrites it. Drops of `text/uri-list`
arrive as one `files_dropped` at the drag position, `file://` URIs
percent-decoded. `zuiFileWatch` reads one inotify descriptor in the same
`ppoll`, without threads: 4 roots and 256 directory watches, a
subdirectory watched as it appears and what it already holds reported as
added, overflow published as a rescan. `zig build theme -- --check`
restyled 18.7 ms after the file was rewritten, against 2 to 4 ms on
Windows. The tour idled at 10.3 and 10.8 ms of CPU over 10 s, 9 and 10
frames, no wakes. Not run: a drag from another application, and a
fractional scale on a monitor (the tests convert at 1.25 and 1.5 through
the listeners).

Slice 4 is done in `hosts/native/` alone, `342302e`
(`hosts/native/linux/services.zig`, `hosts/native/linux/dbus.zig`):
`10-reach:03-services`'s shapes on a second session-bus connection of
the host's own, its socket in the same `ppoll`. A call only writes, at
most 100 ms, and answers are published from `zuiPoll` and `zuiWait`.
`zuiNotifications` calls `org.freedesktop.Notifications`' `Notify` with
a `default` action, `ActionInvoked` answering `.notification_activated`
and `NotificationClosed` (or a replacement) `.notification_dismissed`,
from the daemon's unique name only, its match rule added only while one
shows, so an idle host reads no other application's notifications.
`zuiFileDialogs` calls the portal's `FileChooser`, its `Response` match
on the predicted request path added before the call; `file://` URIs are
decoded to paths. `zuiOpenUrl` calls the portal's `OpenURI` without a
reply. No `zuiMenus`. Without a bus a call is `error.Unavailable` at
once; without the daemon or the portal it answers
`.failed = .unavailable`. With `ZUI_HOST_TEST_SESSION_BUS` on a private
`dbus-daemon`, tests play the daemon and the portal: a notification's
arguments and signals, an impostor's ignored, a dialog's paths and
cancel, `OpenURI`'s URL; 57 of 58 tests pass in Debug, ReleaseFast and
ReleaseSafe with both slices, one opt-in skip.
`zig build services -- --check` exits 0, copying and pasting through
slice 3's clipboard; against the real desktop, quickshell numbered a
notification and the portal answered `OpenFile`. Tour idle: 10.2 to 13.9
ms of CPU over 10 s, 9 to 11 frames, no wakes, as without the change.
The Linux check draws nothing: `zui_sokol` drawing a surface the
compositor never shows waits in `eglSwapBuffers` for a frame callback
that never comes, which slice 7's hidden many-windows check will meet.

Slice 5 is done in `hosts/native/` alone
(`hosts/native/linux/text_input.zig`, `hosts/native/linux/wayland.zig`):
`zwp_text_input_v3` at version 1, its interfaces written in Zig, one per
seat. While the seat's text-input focus is on the window and a frame's
`HostRequests.text_input` names a caret, the host enables it and sets
its cursor rectangle at the caret in surface coordinates (layout units
times the last poll's `surface_coordinates_per_unit`, so at 1.5 with a
zoom of 1.25 a caret at 10, 20 is at 12, 25, not the buffer's 15, 30),
floored and ceiled to cover it; a frame without one disables it.
Requests go only when the caret, or whether one is asked for, changes,
so an unchanged or absent request sends nothing; `enter` resends what
the last frame asked for, and `leave` forgets it. `commit_string` is
typed on `done` through the same inbox as keys, ending a wait, whatever
`done`'s serial, as the protocol says a client must apply text; a `done`
that commits nothing ends no wait. `preedit_string` is kept
(`TextInput.preeditText`) and not reported, which is left for
`11-polish:06-text-editing`; no surrounding text or content type is
sent, and `delete_surrounding_text` is ignored. Keys are untouched: an
input method that consumes a key keeps it from the window, and one it
forwards arrives as `wl_keyboard.key`, typed through xkb as before.
Hyprland offers the manager; the host binds it, and `enter` and `leave`
follow keyboard focus. Nine tests drive the handlers (the caret at scale
1 and at a fractional scale and zoom, nothing sent for an unchanged
frame, disabling, committed text as one `text` event, a lagging serial,
composing text alone ending no wait, leave and enter, another surface's
focus), running under a compositor without the manager too, and two unit
tests cover the rectangle's rounding and a string past the capacity; 68
of 69 tests pass in Debug and ReleaseSafe, the opt-in one skipped. Tour
idle: 24.4 to 31.4 ms of CPU over 10 s, 10 to 12 frames, no wakes,
against 25.3 to 26.6 ms and 10 or 11 frames for the commit before it
measured in the same hour on a busier machine than slice 4's runs. Not
run: typing through fcitx5 into a text field, since nothing here can
focus one without a pointer; Tab presses from `wtype` reached the tour
as keys, but did not focus a field.

Slice 6 is done in `hosts/native/` alone
(`hosts/native/linux/chrome.zig`, `hosts/native/linux/host.zig`,
`hosts/native/linux/wayland.zig`,
`hosts/native/examples/title_bar.zig`):
`10-reach:04-window-decorations`'s title bar on Wayland. The host
declares `custom_title_bar` and `zuiChromeRegions`, which copies up to
256 regions into a `WindowChrome` in surface coordinates, the rest
counted as dropped; that one struct holds the window's chrome state, for
slice 7 to move into each window's. `zxdg_decoration_manager_v1` is
written in Zig as the other interfaces are: a `.custom` toplevel asks
for `client_side`, a native one for `server_side`, and without the
manager a window is client-side already. A primary press on the title
bar is `xdg_toplevel.move` with the press's serial, a second within
`zui.Gestures.double_tap_seconds` of the first toggles
`set_maximized`/`unset_maximized`, measured press to press since a moved
window's release never comes back, and a secondary press is
`show_window_menu` at the pointer; a press on a `resize_*` region is
`resize` from its edge, or zui's on a window that is not resizable.
Neither such a press nor its release reaches zui. A caption button's
press does, and its release on the same button arrives as
`pointer_cancel` while the host minimizes, toggles maximized or closes,
as on Windows; released on another, or after the pointer leaves, it
works nothing. `Host.minimize`, `Host.toggleMaximized` and `Host.close`
serve the keyboard. The first record reports `custom_title_bar`, and
`window_maximized` follows the `maximized` state of
`xdg_toplevel.configure`, applied at the `xdg_surface.configure` that
ends it and reported only when it changes. No border band is made: a
Wayland window resizes only from the regions the application declares,
and `zig build title-bar` now declares a grip in its bottom-right
corner. Hyprland answers `server_side` to every request, so there the
window reports `custom_title_bar` false, the example draws no title bar,
and presses on chrome stay zui's; the tests play a compositor that
forces it and one that allows client-side mode. 87 of 88 tests pass in
Debug and ReleaseSafe, the opt-in one skipped: the host suite on a
`.custom` window, and tests that drive presses on the title bar (the
move's serial), each of the eight edges (`xdg_toplevel.resize_edge`'s
numbers), a double click before and after the compositor maximizes, a
secondary click, each caption button's press and release, one released
on another and one left by the pointer, the search field and the content
reaching zui, the regions at a forced scale of 2 and at a fractional 1.5
with a zoom of 1.25 from a buffer overwritten after the call, configures
toggling `window_maximized`, a forced server-side mode, a native window
keeping no chrome, and a real toplevel's handshake.
`zig build title-bar -- --check` builds on Linux too, from
`addTitleBarExample` in `hosts/native/build.zig`, and hit-tests each
part through `Host.chromeKindAt` in a window the compositor never shows,
submitting no frame, as `zig build services -- --check` does, since a
swap there waits for a frame callback that never comes; it exits 0. Tour
idle: 24.1 to 26.1 ms of CPU over 10 s, 10 or 11 frames, no wakes, as
slice 5 measured. Not run, and waiting on a person at
`zig build title-bar` on a compositor that leaves decorations to the
client, such as GNOME or KDE Plasma, since Hyprland does not: dragging
the title bar moves the window, double-clicking it maximizes and
restores it, right-clicking it opens the window menu, the grip resizes
it, the caption buttons show hover and press and each works once, the
maximize button shows restore while maximized, and a monitor at a
fractional scale keeps the parts where they are drawn. The Windows check
now also expects the grip as `HTBOTTOMRIGHT`; it ran natively on Windows
11 on 2026-11-23 and passed.

Slice 7 is done in `hosts/native/` and `renderers/sokol/`
(`hosts/native/linux/host.zig`, `hosts/native/linux/conformance.zig`,
`hosts/native/examples/many_windows.zig`, `hosts/native/build.zig`,
`renderers/sokol/src/egl.zig`, `renderers/sokol/src/renderer.zig`):
`10-reach:05-many-windows`'s windows on Wayland. The host is `.many`,
with `Host.max_windows = 4` slots, a `Host.Window` each, holding its
`wl_surface`, `xdg_surface`, toplevel, fractional-scale and viewport
objects, inbox, requests, applied cursor, configure state, sizes and
scale, `WindowChrome`, reported environment and terminate state; every
call that takes a window finds its slot by id, and the `.main` asserts
are gone. The seat (pointer, keyboard, xkb, repeat), the data device,
the text input, the watches, the buses, the services, the wake and the
signals stay on the host. `wl_pointer.enter`, `wl_keyboard.enter`,
`zwp_text_input_v3.enter` and `wl_data_device.enter` name a surface, and
the window it belongs to takes that device's events until it leaves, or
for a drag until the next one enters. `zuiOpenWindow` round-trips until
the compositor configures the window, then reports the whole environment
to it; `zuiCloseWindow` destroys any window's objects, `.main` included,
and forgets every focus it held. Ids are never given twice. A terminate
request, the system sleeping and waking and each desktop setting reach
every open window's record, and a lost display closes them all. One wait
ends when any window has something to poll. `Host.close`, `minimize` and
`toggleMaximized` act on `.main`, as on Windows, and `chromeKindAt` and
`surfaceCoordinatesPerUnit` take the window. The harness declares
`postTo`, leaving and entering the window an event is posted to as the
compositor would, so the host suite runs its many-windows steps. The
sokol renderer draws many Wayland surfaces: `egl.Device` (display,
configuration, context) is held from `initForSurface` to `deinit`;
`zuiAttachSurface` makes a `wl_egl_window` and an EGL surface on it for
each surface after the first, found by `wl_surface` at submit, with its
own backdrop-blur and offscreen targets, and `zuiDetachSurface` frees
them, leaving the context current without a surface; each frame makes
its surface current first, only when another had the context, and sets a
swap interval of 1 on each new surface. `zig build many-windows` builds
on Linux from `addManyWindowsExample`; its click enters the window
through the host's handlers, and its CPU time is `getrusage`'s. 94 of 95
tests pass in Debug and ReleaseSafe, the opt-in one skipped: the host
suite on both windows, and tests that close one window alone, route the
pointer and the keys to the window each entered, refuse a fifth window
and give a new id after one closes, answer the clipboard and a dialog
over the second window after `.main` has closed, deliver SIGINT to every
window, move one window's buffer scale and the other's fractional scale
apart, and keep each window's chrome regions and its title bar's move
apart. `zig build many-windows -- --check` exits 0 under Hyprland, both
windows shown and drawn; `-- --measure-idle` used 0.9 to 21.3 ms of CPU
over 10 s, 0 to 3 frames, in four runs of five (the fifth 38.5 ms and 75
frames, with other builds running and opening windows);
`-- --measure-animation` drew 71.7 frames a second for one window alone
and 72.0 and 71.7 for two at once. On this 144 Hz monitor the one-window
tour draws at the same half rate, 600 frames in 8.5 s at this slice and
at `42c0b0a` alike, so drawing two windows costs neither its rate; why
the EGL path presents at half the display's rate is not yet known, and
is not queued. Tour idle: 24.1 to 34.6 ms of CPU over 10 s, 10 to 12
frames, no wakes, in five runs of six (the sixth 119.8 ms and 25
frames), against 33.2 to 54.0 ms and 11 or 12 frames for `42c0b0a` in
the same hour, at a load average of 7 to 11. `services`, `theme` and
`title-bar -- --check`, the tour's cycle and `showcase -- --frames 60`
pass; the sokol renderer's tests, its four checks and
`zig build conformance` pass. Not run: dragging, resizing and closing
the windows by hand, and two windows on monitors of different scales.
Slice 8 is next.

Slice 8 is done in `hosts/native/`, `renderers/sokol/` and
`core/src/surface.zig` (`hosts/native/linux/material.zig`,
`hosts/native/linux/host.zig`, `hosts/native/linux/wayland.zig`,
`hosts/native/linux/desktop_bus.zig`,
`hosts/native/linux/conformance.zig`,
`hosts/native/examples/material.zig`, `hosts/native/build.zig`,
`renderers/sokol/src/egl.zig`, `renderers/sokol/src/renderer.zig`): the
system material on Wayland. The host declares `system_material`.
`ext_background_effect_manager_v1` (its `capabilities` event and
`get_background_effect`, then `set_blur_region`), KWin's
`org_kde_kwin_blur_manager` (`create`, then `set_region`, `commit` and
`release`) and `wl_compositor.create_region` with `wl_region.add` are
written in Zig as the other interfaces are. A window opened with
`material` other than `.none`, where the background effect's
capabilities hold `blur` or only KWin's blur is bound (the first
preferred), is chosen at open, after the round trips that bring the
capabilities: `zuiSurface` gives it as `.wayland` with
`transparent = true`, and a region covering the whole window is set,
again whenever a poll finds the surface's size changed, applied at the
renderer's next commit. It reports `system_material` as the blur still
offered and reduced transparency off, on the first record and on every
change, through the same environment path as the other settings, with
`reduced_transparency` beside it; a window without a material, or under
a compositor offering neither blur, or with
`system_material_unavailable`, stays opaque and reports false. No portal
setting carries reduced transparency (`org.freedesktop.appearance` has
`color-scheme`, `accent-color`, `contrast` and `reduced-motion`), so
`desktop_bus.Report.reduced_transparency` is reported only by a harness
and the record says false otherwise. The sokol renderer's `egl.Device`
holds an opaque configuration and, where the display has
`EGL_KHR_no_config_context` and an 8-bit-alpha configuration of the same
samples, an alpha one, with the context made without a configuration;
`initForSurface` and `zuiAttachSurface` make a `transparent` surface in
the alpha configuration, falling back to the opaque one if it cannot be
made current, and every other surface in the opaque one, which
`Renderer.presentsAlpha(surface)` reports. 103 of 104 tests pass in
Debug and ReleaseSafe, the opt-in one skipped: tests play the offers
(`Host.forced_blur_offers`, which leaves the real managers unbound) and
check that a `.window` window under the background effect holds alpha,
covers 320 by 240, then 400 by 300 after a configure and nothing more on
an unchanged poll, and reports true; that a `.transient` one under
KWin's blur alone does the same through it, and the background effect
wins where both are offered; that under neither, or with
`system_material_unavailable`, it stays opaque, sends no region and
reports false; that `.none` never asks; that reduced transparency turns
it false and its end true again, the surface keeping its alpha; that the
background effect losing `blur` turns it false until it blurs again,
while a window opened without one stays opaque; that of three windows
each keeps its own material; and, against the real compositor, that a
toplevel holds alpha and an effect exactly where a blur protocol is
bound. Hyprland offers `ext_background_effect_manager_v1` at version 1,
with `blur`, though `org_kde_kwin_blur_manager` is not offered:
`zig build material -- --check` builds on Linux from
`addMaterialExample` and prints `system material: true`, that the window
presents alpha, and that a second hidden window asked to be transparent
does too, so the NVIDIA driver's EGL has the extension and the
configuration; `-- --frames 300`, shown, drew the wallpaper through the
window with the translucent card over it, and `-- --no-system-material`
a solid background. On this desktop the wallpaper showed unblurred: the
compositor accepts the region, and its blur is its own policy. The tour
idled at 5.2 to 7.9 ms of CPU over 10 s, 1 frame, no wakes, in three
runs at a load average of about 1; its cycle, `showcase -- --frames 60`,
`services`, `theme`, `title-bar` and `many-windows -- --check` pass, as
do the sokol renderer's tests, its four checks and
`zig build conformance`. Not run: KWin, and a compositor that blurs
through `ext_background_effect_v1` by default. Slice 9, X11, is next.

Slice 9 is in sub-slices. The first is done in `hosts/native/` and
`renderers/sokol/` (`hosts/native/linux/x11.zig`,
`hosts/native/linux/x11_host.zig`, `hosts/native/linux/host.zig`,
`hosts/native/linux/session.zig`, `hosts/native/linux/inbox.zig`,
`hosts/native/linux/keyboard.zig`,
`hosts/native/linux/x11_conformance.zig`, `renderers/sokol/src/egl.zig`,
`renderers/sokol/src/renderer.zig`): an X11 window with slices 1 and 2's
reports, and the choice. The Wayland host is now
`zui_host.linux.WaylandHost` (`linux/host.zig` moved to
`linux/wayland_host.zig`), and `zui_host.linux.Host` chooses at `init`:
Wayland where `wl_display_connect` answers, X11 otherwise where
`DISPLAY` is set; `ZUI_HOST_BACKEND=x11` or `wayland` forces one, and
`Host.forced_backend` wins over it. It holds the two hosts in a tagged
union, each call one switch on it, and its declarations are the Wayland
host's: on X11 `zuiClipboard` is `error.Unavailable`, `zuiOpenWindow`
`error.TooManyWindows`, `zuiChromeRegions` keeps nothing, `chromeKindAt`
is null, `minimize` and `toggleMaximized` do nothing, and
`system_material`, `custom_title_bar` and `window_maximized` report
false. What does not depend on the display moved out of the Wayland host
and is shared: `Session` (the eventfd wake, SIGINT, SIGTERM and SIGHUP,
the desktop's buses and settings, the services, the watches), `Inbox`
with the conversion to layout units, the environment's diffing, and the
xkb translation of keys, modifiers and text. `X11Host` opens the display
with `XOpenDisplay`, hands its event queue to xcb
(`XSetEventQueueOwner`), and speaks the protocol through libxcb with its
functions declared in Zig: one window, of the requested size times the
scale, `_NET_WM_NAME`, `WM_NAME`, `WM_CLASS`, `WM_PROTOCOLS` with
`WM_DELETE_WINDOW` as the close button, `WM_NORMAL_HINTS` for one that
is not resizable, unmapped for `visible = false`; its size from
`ConfigureNotify`; the scale from `Xft.dpi` in the root window's
`RESOURCE_MANAGER` (96 is 1), read again on its `PropertyNotify`, 1
without it; buttons 1 to 3 as zui's, 4 to 7 as wheel notches of 40
units, 8 and 9 dropped, since `zui.Button` has no back or forward, as on
Wayland; keys through `xkbcommon-x11`'s keymap and state from the core
keyboard, the modifiers from XKB's `StateNotify`, the keymap reloaded on
`NewKeyboardNotify` and `MapNotify`, the evdev code as the key code less
8; detectable auto-repeat asked through XKB's `PerClientFlags`, so a
press of a key already down is a repeat; `FocusIn` and `FocusOut` as
`window_focused`, those a grab causes ignored; the cursor from
`xcb-cursor`'s theme by its CSS name or the cursor font's, each loaded
once; and the wait on the connection's descriptor beside the session's,
the events xcb queued while waiting for a reply dispatched first. The
sokol renderer draws `.x11`: `egl.NativeWindow` is a Wayland surface or
an X11 window, the device's display `EGL_PLATFORM_X11_KHR` on Xlib's
`Display`, the EGL surface made on the window's id and sized by the
server, `zuiAttachSurface` too; it links nothing new, and the host links
`X11`, `X11-xcb`, `xcb`, `xcb-xkb`, `xcb-cursor` and `xkbcommon-x11`.
119 of 120 tests pass in Debug and ReleaseSafe, with and without
`ZUI_HOST_BACKEND=x11`, the opt-in one skipped: the Wayland ones as
before, the host suite on an X11 window never mapped, under Hyprland's
Xwayland on `DISPLAY=:0`, and tests of the keys with their evdev codes
and XKB's Control, a repeat, the four notches and three buttons, a
resize the server makes through `ConfigureWindow`, `Xft.dpi` at 96, 144
and none, focus with a grab's ignored, `WM_DELETE_WINDOW`, the pointer
leaving and a cursor loaded once, SIGINT, a desktop report, and the
chooser forced to each backend and following the variable, its surface
`.x11` or `.wayland`, a second window and the clipboard refused on X11;
without `DISPLAY` the 12 X11 tests and the chooser's X11 case skip with
a message. CI's `native-linux` job runs the Debug tests again under
`xvfb-run` with `ZUI_HOST_BACKEND=x11`, and the Wayland session's
packages gain the X11 ones and Xvfb. With `ZUI_HOST_BACKEND=x11`, the
tour's cycle drew 300 frames with no layer or glyph atlas overflow and
clean diagnostics, `xprop` showing its X11 window and properties;
`showcase -- --frames 60` and `theme -- --check` (18.4 ms) pass, and
`services -- --check` fails at Copy, as the clipboard is unavailable.
Tour idle on X11: 2.9 to 10.3 ms of CPU over 10 s, 1 or 2 frames, no
wakes, in four runs; on Wayland in the same hour 4.2 to 13.1 ms, 1 or 2
frames, at a load average of 5 to 6 with other builds running. On
Wayland the tour's cycle, `showcase`, `services`, `theme`, `title-bar`,
`material` and `many-windows` `-- --check` pass, as do the sokol
renderer's tests, its four checks and `zig build conformance`. Remaining
sub-slices of slice 9, in order: the clipboard and drops (`CLIPBOARD`
and XDND), file watching already shared; the services, already shared,
checked by `zig build services` on X11 once the clipboard answers; the
IME, through XIM or none, to be decided then; a custom title bar through
`_NET_WM_MOVERESIZE`, with minimize and maximize; many windows; the
material through `_KDE_NET_WM_BLUR_BEHIND_REGION` and an ARGB visual,
with `transparent` on `.x11`. The clipboard and drops are next.

Slice 9's second sub-slice, the clipboard and drops, is done in
`hosts/native/` alone (`hosts/native/linux/x11_selections.zig`,
`hosts/native/linux/x11_host.zig`, `hosts/native/linux/x11.zig`,
`hosts/native/linux/x11_conformance.zig`,
`hosts/native/linux/data_device.zig`), in the Wayland host's shapes and
bounds, its URI lists decoded by the same `pathsFromUriList` and cut by
the same `wholeUriLines` and `wholeCharacters`. `X11Host` declares
`zuiClipboard`, and the chooser passes it on. `write` owns `CLIPBOARD`
at the server time of the last key or button, confirms it with
`GetSelectionOwner` (another owner is `error.Unavailable`), and keeps up
to 64 KiB of UTF-8; `SelectionRequest` is answered for `TARGETS`,
`UTF8_STRING`, `text/plain;charset=utf-8`, `TEXT` (as `UTF8_STRING`) and
`STRING` (Latin-1, `?` past it), into the requestor's property, or the
target for a client that names none, and any other target, or a request
while the window owns nothing, is refused with `None`; `SelectionClear`
drops the text. `read` answers the window's own text at once, so reading
its own selection never waits on itself, and otherwise converts
`CLIPBOARD` to `UTF8_STRING` into `ZUI_CLIPBOARD` on the window:
`SelectionNotify` with `None` answers `""`, as the Wayland host answers
a clipboard without text, a property is read whole, and `INCR` is read
chunk by chunk on each `PropertyNotify` of a new value, deleting each to
ask for the next, until an empty one; text past 64 KiB is read, cut at a
character and counted in `left_out_bytes`, the contract's answer, as on
Wayland. Each step is bounded at 2 s, the Wayland host's transfer bound,
after which the read answers `.failed`; the wait ends at the bound. XDND
version 5: the window carries `XdndAware`; `XdndEnter` learns whether
`text/uri-list` is among its three types or, with its first bit set, the
source's `XdndTypeList`; each `XdndPosition` is translated from the root
to the window and answered with `XdndStatus`, accepting with
`XdndActionCopy` or refusing with `None`; `XdndLeave` forgets the drag;
`XdndDrop` converts `XdndSelection` to `text/uri-list` into `ZUI_DROP`,
read as the clipboard is (whole or `INCR`, 32 KiB, whole lines), then
reports `files_dropped` at the last position in layout units and sends
`XdndFinished` accepted, or unaccepted for a refused drag, a `None`
answer or 2 s without one. Nothing allocates after `init`. The `PRIMARY`
selection is not read or written, and the window drags nothing out. 126
of 127 tests pass in Debug and ReleaseSafe, on Wayland and with
`ZUI_HOST_BACKEND=x11 DISPLAY=:0`, the opt-in one skipped: the host
suite now runs its clipboard steps on X11, and six tests run a second
client on a connection of its own against Xwayland: it reads the
window's text as each of the five targets and is refused `image/png`; it
owns the clipboard and answers the window's reads whole, refused, never
(`.failed` after 2 s) and in `INCR` chunks (20,001 bytes in 4 KiB chunks
whole; 70,002 bytes of three-byte characters cut to 65,535 with 4,467
left out); the window's own text is answered without asking it; its
ownership clears the window's, and a `SelectionClear` drops the text; it
drags a URI list in through `XdndTypeList` and drops it, getting a copy
status and an accepted finish while the window reports the two `file://`
paths and not the `https:` one at 60, 40 at a scale of 2; and a drag
without a URI list is refused and finished unaccepted, and one that
leaves drops nothing and asks for nothing. A unit test covers the
Latin-1 conversion. `ZUI_HOST_BACKEND=x11` with
`zig build services -- --check` now passes, printing every service
answered, the copy and the paste among them; `theme -- --check` passes
on X11 (21.5 ms) and Wayland (30.1 ms), file watching being the shared
session's; the tour's cycle passes on both, `showcase -- --frames 60` on
X11, and tour idle on X11 was 2.7 and 3.3 ms of CPU over 10 s, 1 frame,
no wakes. Not run: a drag from a real file manager, and pasting into
another X application by hand. The services, checked on X11 by
`zig build services`, need no sub-slice of their own; the IME is next.

Slice 9's third sub-slice, the IME, is done as none, with compose, in
`hosts/native/` alone (`hosts/native/linux/keyboard.zig`,
`hosts/native/linux/xkb.zig`, `hosts/native/linux/wayland_host.zig`,
`hosts/native/linux/x11_host.zig`,
`hosts/native/linux/compose_testing.zig`): X11 reports no input method
yet, and typed text on both backends now goes through xkbcommon's
compose sequences. This session runs fcitx5, with `XMODIFIERS=@im=fcitx`
and the root window's `XIM_SERVERS` naming it, so XIM could be tried
here; it was not built, for the reason under *Decided here*. fcitx5 also
owns `org.freedesktop.IBus` and `org.freedesktop.portal.IBus` on the
session bus, so IBus's D-Bus protocol reaches both ibus-daemon and
fcitx5; that path is `10-reach:07-x11-ibus`. `keyboard.Compose` holds
one table and one `xkb_compose_state` for each host, from the locale
`LC_ALL`, `LC_CTYPE` or `LANG` names, or "C", made at `init` and freed
at `deinit`; `composedText` feeds each press's keysym (not its repeats):
a key that starts or continues a sequence types nothing, the key that
completes one types its UTF-8 once, a cancelled sequence types nothing,
and a key the table ignores types as before. Without a table, typing is
as it was. Ctrl, Alt or Super held still type nothing and feed nothing;
losing the keyboard's focus forgets a sequence in progress. Each press
still reaches the record as a `key_down`. 128 of 129 tests pass in Debug
and ReleaseSafe, on Wayland and with `ZUI_HOST_BACKEND=x11 DISPLAY=:0`,
the opt-in one skipped: one test on each backend gives the host a US
international keymap with right Alt as `Multi_key` and a two-sequence
table from text (`Compose.fromText`), so it depends on neither the
machine's keymap nor its locale, and checks that a dead acute and `e`
type "é" once, `Multi_key` `o` `c` types "©", a dead acute and `q` type
nothing, every press is a key, and `e` then types "e". `services` and
`theme` `-- --check` pass on both backends, the tour's cycle on both,
and `showcase -- --frames 60` on X11. Not run: typing through fcitx5
into the tour on X11, which this sub-slice does not reach. The custom
title bar on X11 is next.

Slice 9's fourth sub-slice, the custom title bar on X11 with minimize
and maximize, is done in `hosts/native/` alone
(`hosts/native/linux/chrome.zig`, `hosts/native/linux/x11_chrome.zig`,
`hosts/native/linux/x11_host.zig`, `hosts/native/linux/x11.zig`,
`hosts/native/linux/host.zig`, `hosts/native/linux/x11_conformance.zig`,
`hosts/native/examples/title_bar.zig`). What Wayland and X11 share moved
out of the Wayland host's `WindowChrome` into `chrome.zig`: the
snapshot's hit test (`ChromeSnapshot.windowManagerKindAt`, which drops
`.client` and, for a window that is not resizable, the edges), and
`ChromePresses`, the press and release bookkeeping and the double click
measured press to press, which answers a press with a `ChromeGesture`
(move, resize from an edge, the window menu at a point, or toggle
maximize) that each backend sends in its own protocol; the Wayland
host's behaviour, fields and tests are unchanged. `X11Host` declares
`zuiChromeRegions`, `chromeKindAt`, `minimize` and `toggleMaximized` and
`custom_title_bar` among its capabilities, and `zui_host.Host`
dispatches both backends to them. A `.custom` window sets
`_MOTIF_WM_HINTS` to decorations only, none, before it is mapped, and
reports `custom_title_bar` where the root window's `_NET_SUPPORTED`
lists `_NET_WM_MOVERESIZE` and the window's `_NET_FRAME_EXTENTS` gives
it no border, both read at open and again on their `PropertyNotify`, for
the reasons under *Decided here*. Up to 256 regions are kept in physical
pixels. A primary press on the title bar or an edge ungrabs the pointer
and sends `_NET_WM_MOVERESIZE` to the root window with
`SubstructureRedirect|SubstructureNotify`, at the press's root position
(kept from each `ButtonPress` and `MotionNotify`), with the direction (0
to 7 for the edges, 8 to move), the X button and source 1; a second
within `zui.Gestures.double_tap_seconds` sends `_NET_WM_STATE` adding or
removing `_NET_WM_STATE_MAXIMIZED_VERT` and `_HORZ`, as maximize does; a
secondary press on the title bar sends `_GTK_SHOW_WINDOW_MENU` at its
root position where `_NET_SUPPORTED` lists it, and reaches zui where it
does not; minimize is `WM_CHANGE_STATE` with `IconicState`. Neither a
press handed to the window manager nor its release reaches the record; a
caption button's press does, and its release arrives as `pointer_cancel`
while the host works the button, as on Wayland. `window_maximized` is
true while the window's `_NET_WM_STATE` holds both maximized states.
`zui_host.Host`'s `init` on X11 now clears the test-only
`forced_window_manager_support`, which a `.x11 = undefined` left as
garbage; `title-bar -- --check` found it, and the chooser's test pins
it. The example's `--check` now says when the host reports no custom
title bar, rather than that each part was not drawn. Nothing allocates
after `init`. 143 of 145 tests pass in Debug and ReleaseSafe on Wayland
and with `ZUI_HOST_BACKEND=x11 DISPLAY=:0`, the opt-in one and the
stand-in window manager's skipped; 13 are new: a unit test of
`ChromePresses`' double click, four of `x11_chrome` (`_NET_SUPPORTED`'s
atoms, the moves and the frame deciding `custom_title_bar`, both
maximized states, the directions), and eight on X11, with the window
manager's support forced where they do not stand in for one: the Motif
hint on a `.custom` window and its absence on a native one, which keeps
no chrome and whose presses reach zui; no custom title bar without
`_NET_WM_MOVERESIZE` or with a frame of the window manager's; a press on
the title bar and on each of the eight edges as `_NET_WM_MOVERESIZE`
from its root position, none of them reaching the record; the window
menu where offered and a secondary press reaching zui where not; the
caption buttons iconifying, maximizing, closing, and a release off the
button working nothing; the double click maximizing, then restoring once
`_NET_WM_STATE` says maximized; `window_maximized` following the
`_NET_WM_STATE` a second connection writes and deletes; and a test that
stands in for the window manager from a second connection, which selects
`SubstructureRedirect` on the root, lists `_NET_WM_MOVERESIZE` and
`_GTK_SHOW_WINDOW_MENU` in `_NET_SUPPORTED`, receives each request with
the fields above, and sets `_NET_FRAME_EXTENTS`, after which
`custom_title_bar` is false. Under Hyprland's Xwayland the window
manager holds the redirect, so that test skips with a message
(BadAccess); it ran here against a second, rootless Xwayland on `:57`
with no window manager, where 144 of 145 pass in Debug and ReleaseSafe,
and CI's `xvfb-run` leg runs it. One ReleaseSafe run on `:0` failed the
clipboard's `INCR` test once and passed twice after, with other workers
using `:0`'s `CLIPBOARD` at the time. `title-bar -- --check` passes on
Wayland and X11 (on `:57`, with no window manager, it fails saying the
system keeps its title bar); `services` and `theme` `-- --check`, the
tour's cycle (300 frames, no layer or glyph atlas overflow, clean
diagnostics) and `showcase -- --frames 60` pass on both; the checks pass
for the host, `x86_64-windows` and `aarch64-windows`. Tour idle: X11 4.0
and 6.3 ms of CPU over 10 s, Wayland 7.8 and 9.3 ms, 1 frame, no wakes,
at a load average of about 3 to 5 with other builds running. Not run:
moving, resizing or maximizing a shown window by hand under a window
manager that honours the Motif hint (Hyprland's Xwayland lists
`_NET_WM_MOVERESIZE` but not `_GTK_SHOW_WINDOW_MENU`), and a window
manager that ignores the hint. Many windows on X11 are next.

Slice 9's fifth sub-slice, many windows on X11, is done in
`hosts/native/` alone (`hosts/native/linux/x11_host.zig`,
`hosts/native/linux/x11.zig`, `hosts/native/linux/host.zig`,
`hosts/native/linux/x11_conformance.zig`,
`hosts/native/examples/many_windows.zig`), in the Wayland host's slice-7
shape. `X11Host` is `.many`, with `max_windows = 4` slots, an
`X11Host.Window` each, holding its X window, inbox, size, requests,
applied cursor, `WindowChrome`, XDND drag, origin on the root, focus,
reported environment and terminate state; every call that takes a window
finds its slot by id, and ids are never given twice. The display, XKB's
keymap and state, compose, the pointer's position, the clipboard, the
session and the input context stay on the host. `zuiOpenWindow` creates
the window with `CreateWindow` checked, so an X error is
`error.WindowNotCreated`, sets what `init` sets on `.main` (titles,
class, `WM_DELETE_WINDOW`, `XdndAware`, the Motif hint, size hints),
maps it unless hidden and reports the whole environment to it; past
four, `error.TooManyWindows`. `zuiCloseWindow` destroys any window,
`.main` included, and forgets the pointer, the keyboard and the input
method there. `dispatch` finds the window each event names: buttons and
motion move the pointer to their window, a crossing's `EnterNotify`
enters it, keys and `FocusIn` give it the keyboard, and the input
context follows the focused window's caret, focused once per change; the
input method's answers reach the window the key was taken for.
`WM_DELETE_WINDOW`, `ConfigureNotify`, `Expose`, `_NET_WM_STATE` and
`_NET_FRAME_EXTENTS` reach their window alone, and a terminate request,
sleep and waking, `Xft.dpi` and each desktop setting reach every one.
Since an X selection is owned by a window, the clipboard is owned by an
unmapped `InputOnly` window of the host's, made at `init` and destroyed
at `deinit`, which receives `SelectionRequest`, `SelectionNotify`,
`SelectionClear` and `INCR`'s `PropertyNotify`, so it outlives every
window the application closes. One wait ends when any window has
something to poll, at the earliest of the clipboard's, every drag's and
the input method's deadlines. `zui_host.Host` forwards `zuiOpenWindow`
and `zuiCloseWindow` to both backends. `many-windows`' click goes
through the X11 host's handlers on X11. Nothing allocates after `init`.
In the container (Weston, Xvfb on `:99` without a window manager), 160
of 164 tests pass in Debug and ReleaseSafe with
`ZUI_HOST_BACKEND=x11 DISPLAY=:99`, the two `wl_data_device` tests and
two opt-in shown windows skipped, and 121 of 164 on Weston alone, where
the X11 tests skip without `DISPLAY`; six are new, and the host suite's
many-windows steps now run on X11: a second window with its own X
window, whose `WM_DELETE_WINDOW` closes it alone and whose id then polls
false; a press in the second window and a key in the focused first
reaching each alone, then `FocusOut` and `FocusIn` moving the keys to
the second, and a leave of a window the pointer is not in reporting
nothing; a fifth window refused and a new id after a close; with `.main`
closed, the clipboard written, read and converted by another client, and
a file dialog over the second window answering naming it; SIGINT in both
windows; and each window's chrome regions apart, a press on the second's
title bar reaching zui while the first's moves the first. The chooser's
test now opens a second X11 window. Two windows at two scales does not
apply: the scale is the screen's `Xft.dpi`, so every window shares it.
With `ZUI_HOST_BACKEND=x11`, `many-windows -- --check` passes, as do
`theme -- --check` (restyled in frame 2), the tour's cycle (300 frames,
no layer or glyph atlas overflow, clean diagnostics) and
`showcase -- --frames 60`; `title-bar -- --check` fails, saying the
system keeps its title bar, as it does at the parent commit, since Xvfb
runs no window manager. On Weston the tour's cycle, `showcase` and
`many-windows -- --check` pass; `check` and
`check -Dtarget=aarch64-windows` pass, and natively on Windows 78 of 78
tests and both checks. Not run: windows shown under a window manager,
dragged or closed by hand, and tour idle on X11. The system material on
X11 was last.

Slice 9's sixth and last sub-slice, the system material on X11, is done
in `hosts/native/`, `renderers/sokol/` and `core/src/surface.zig`
(`hosts/native/linux/x11_material.zig`,
`hosts/native/linux/x11_host.zig`, `hosts/native/linux/x11.zig`,
`hosts/native/linux/host.zig`, `hosts/native/linux/x11_conformance.zig`,
`hosts/native/examples/material.zig`, `hosts/native/examples/theme.zig`,
`renderers/sokol/src/egl.zig`, `renderers/sokol/src/renderer.zig`,
`renderers/sokol/build.zig`), in slice 8's shape. `zui.Surface.x11`
carries `transparent`, as `.wayland` does (SPEC.md §16.4). `X11Host`
declares `system_material`. Blur is offered where the root window
announces `_KDE_NET_WM_BLUR_BEHIND_REGION`, as KWin's blur effect does
by setting a property of that name on the root (KWindowSystem's
`isEffectAvailable` looks there, not in `_NET_SUPPORTED`, so either is
taken), and a compositing manager owns `_NET_WM_CM_S<screen>`;
`x11_material.BlurOffers` holds the two, and
`X11Host.forced_blur_offers` plays them in tests as
`forced_window_manager_support` plays `_NET_SUPPORTED`. A window opened
with `material` other than `.none` where both hold, and without
`system_material_unavailable`, is made with the screen's first 32-bit
TrueColor visual, a colormap of its own and `back_pixel` and
`border_pixel` set, so the server does not refuse it with `BadMatch`;
every other window keeps the root's visual, created as before.
`zuiSurface` gives it as `.x11` with `transparent = true`, and
`_KDE_NET_WM_BLUR_BEHIND_REGION` is written as the whole window
(`0, 0, width, height` in its physical pixels) at open and again at a
poll that finds the size changed. `system_material` is reported as on
Wayland: true while the window holds alpha, the blur is still announced
and reduced transparency is off, on the first record and on every
change; a change of the root's announcement or of `_NET_SUPPORTED` reads
the offers again (`X11Host.onBlurOffers`), and each window keeps the
visual it opened with. Each window of many chooses its own at
`zuiOpenWindow`, and its colormap is freed when it closes.
`zui_host.Host` passes `system_material_unavailable` to X11 too. The
sokol renderer draws a `transparent` `.x11` surface in the alpha
configuration whose `EGL_NATIVE_VISUAL_ID` is the window's visual, asked
of Xlib (`XGetWindowAttributes`), since EGL refuses a window surface of
another visual with `EGL_BAD_MATCH`; where none matches, or the display
lacks `EGL_KHR_no_config_context`, it falls back to the opaque
configuration and `presentsAlpha` says false. The Wayland path is
unchanged. `zui_sokol` now links libX11 on Linux, which every CI job
building it already installs. The theme and material examples left
`Host.forced_backend` undefined, which in Debug forced Wayland, so their
`--check` never reached X11 whatever `ZUI_HOST_BACKEND` said; both now
set it null, and the material check prints its backend. Under Hyprland's
Xwayland (`DISPLAY=:0`, NVIDIA RTX 2060 SUPER), 167 of 170 tests pass in
Debug and ReleaseSafe with `ZUI_HOST_BACKEND=x11` and on Wayland alike,
two opt-in shown windows skipped and the stand-in window manager's test
skipped since Hyprland redirects the root; the parent passed 161 of 164.
The new tests: a `.window` window under forced offers has depth 32 and
the screen's alpha visual, a `transparent` surface, the region 0, 0,
320, 240, then 0, 0, 400, 300 after a `ConfigureWindow` resize and
nothing more on an unchanged poll, and reports true; without either
offer, with `system_material_unavailable`, or with `.none`, it keeps the
root's depth and visual, writes no region and reports false; reduced
transparency and an offer withdrawn turn it false and back, the alpha
kept, and a window opened without offers stays opaque when they arrive;
of three windows each keeps its own; against the real desktop, a window
holds alpha exactly where the desktop blurs; and a unit test of the
offers. The INCR clipboard test failed in two of the first cold Debug
runs, each in the first run of a session with other builds competing,
and passed in every run after (six), as it did three times at the
parent; nothing here touches the clipboard. Xwayland offers no KDE blur,
so `zig build material -- --check` with `ZUI_HOST_BACKEND=x11` prints
`system material: false` and a second window the host makes with the
32-bit visual as if the desktop blurred presents alpha, so NVIDIA's EGL
has a configuration of that visual; on Wayland it prints true, as
before. On both backends `services`, `theme` (X11 3.5 ms, Wayland 21.8
ms after the rewrite), `many-windows`, `title-bar` (which passes on
Xwayland, whose window manager moves windows) and `material`
`-- --check` pass, and the tour's cycle draws 300 frames with 0 layer
and 0 glyph atlas overflows and clean diagnostics. Tour idle: X11 5.0 ms
of CPU over 10 s, Wayland 3.4 ms, 1 frame, no wakes. The host's checks
pass for the host, `x86_64-windows` and `aarch64-windows`; the sokol
renderer's 24 tests, its four checks and `zig build conformance` pass;
core's tests in all three modes, its `wasm32-freestanding` and
`powerpc-linux` checks, `test-all` and `check-all` pass, and
`zig build counts` matches the parent in all 175 counts. The showcase
was not run, as it is being removed from `main`. Not run: real blur,
which needs KWin on X11 (or another compositing manager that honours the
property) and waits on a person under KDE Plasma on X11,
`zig build material` showing the blurred desktop through the window and
`xprop` showing `_KDE_NET_WM_BLUR_BEHIND_REGION` on it; the material
tests under CI's Xvfb, which run where its screen lists a 32-bit visual
and skip with a message where it lists none; and CI on this commit,
which is not pushed.

With this sub-slice every part of slice 9 has landed, and the item is
done: the host passes the conformance suites on Wayland and on X11 (CI's
`native-linux` job runs them under a headless Weston and, with
`ZUI_HOST_BACKEND=x11`, under `xvfb-run`), the tour runs on it unchanged
and idles at 0% CPU, and the theme example restyles on a file change.
What waits on a person is listed under each slice's *Not run*.

A fix after the item, in `hosts/native/` and `renderers/sokol/`
(`hosts/native/linux/wayland_host.zig`,
`hosts/native/linux/wayland.zig`, `hosts/native/linux/conformance.zig`,
`hosts/native/examples/check_watchdog.zig`,
`hosts/native/examples/services.zig`,
`hosts/native/examples/title_bar.zig`,
`hosts/native/examples/material.zig`, `renderers/sokol/src/egl.zig`):
the tour on a workspace Hyprland was not showing made Hyprland report it
not responding. Its cause, shown by a backtrace under gdb with the
window moved to a special workspace: the only thread waited in
`eglSwapBuffers`, in NVIDIA's `libnvidia-egl-wayland2`, which with a
swap interval of 1 dispatches its own queue until the compositor sends
`wp_presentation_feedback.presented` for the frame before, and Hyprland
withholds it while the window is hidden; `WAYLAND_DEBUG` showed 23 s
without a dispatch of the default queue, then seven `xdg_wm_base.ping`s
answered at once, and `hyprland-dialog` ("Application Not Responding")
running meanwhile. Mesa waits the same way, for a frame callback, which
is why the checks drew nothing into a surface without a role. The sokol
renderer now gives a Wayland surface a swap interval of 0, so a swap
never waits; an X11 window keeps 1. The Wayland host paces frames
itself: each poll asks for `wl_surface.frame`, which the renderer's next
commit carries, and once the compositor has answered one for a window,
`zuiWait` holds a due frame (`.immediately`, or an `.at` that has come)
until the compositor answers the callback the window's last frame
carried, still reading and dispatching the display; a window left
unanswered for more than 100 ms (`answer_expected_within_ns`), as a
hidden one is, stops holding the others' frames, and a surface never
answered, as one without a role, holds none. Swapping without waiting
also ends the half rate slice 7 could not explain: NVIDIA's interval 1
waited a refresh for the last frame's presentation and another on its
FIFO barrier. Measured under Hyprland at 144 Hz, NVIDIA RTX 2060 SUPER,
against `147639b` in the same hour: the tour's 600-frame cycle took 4.2
and 4.3 s against 8.6 and 8.7 s; `many-windows` `--measure-animation`
drew 144.0 frames a second for one window and 144.3 and 144.0 for two at
once, against 72.0, 72.0 and 71.6; tour idle 3.1 to 7.9 ms of CPU over
10 s, 1 frame, no wakes, against 4.6 to 5.6 ms; two idle windows 1.4 ms
and no frames. With the tour's cycle running on a hidden special
workspace for 30 to 40 s it answered every ping (one every 1.5 s, each
within 0.03 ms), drew nothing and used no CPU, no `hyprland-dialog`
opened, and it drew again at once when moved back; `147639b` opened the
dialog within 30 s. Under Xwayland (`ZUI_HOST_BACKEND=x11`) the same
experiment does not hang: Xwayland completes the hidden window's swaps
about once a second, and the X11 host is not pinged, so X11 is
unchanged. Tests: three in the host's suite, a window the compositor has
answered holding `.immediately` until a key's repeat ends the wait while
a `wl_display.sync` sent before it is answered, and not after an answer;
a surface never answered not held; and of two windows, one unanswered
holding the other's frame for 100 ms and no longer; the first and third
fail with the hold taken out. `services`, `title-bar` and
`material -- --check` now draw every frame into surfaces the compositor
never shows (they drew none before), each under `check_watchdog`, which
fails the process after 20 s with "a frame or a wait blocked the host"
through `_exit`, since libc's `exit` waits in NVIDIA's handlers for the
lock the blocked swap holds; with the interval of 1 put back, all three
fail so after 20 s, and pass in about a second with it at 0, on NVIDIA
and on Mesa's llvmpipe (`__EGL_VENDOR_LIBRARY_FILENAMES` naming Mesa's),
whose buffers Hyprland releases for a surface without a role. 170 of 173
tests pass in Debug and ReleaseSafe on Wayland and with
`ZUI_HOST_BACKEND=x11`, the same three skipped as at the parent; the
INCR clipboard test failed in the first two runs of the session, with
other builds running, and passed in every run after, as before.
`services`, `theme`, `title-bar`, `material` and
`many-windows -- --check` pass, the tour's cycle draws 300 frames with 0
layer and 0 glyph atlas overflows and clean diagnostics, the host's
checks pass for the host, `x86_64-windows` and `aarch64-windows`, the
sokol renderer's 24 tests, its four checks and `zig build conformance`
pass, and `test-all` and `check-all` pass. The decision below that the
Linux many-windows check shows its windows still holds for that check,
but its reason no longer does: a surface without a role can now be
drawn. Not run: CI's headless Weston, which must release the buffers of
a surface without a role for Mesa's swaps at interval 0 not to wait for
one; the owner's own workspace switch, which moves the workspace rather
than the window.

Its remainder, as the platform plan splits it
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §8): a `.native` window on a
compositor that decorates nothing gets a title bar, and a cursor shows
without cursor-shape-v1, in `16-defects:03-linux-host`; IME composition
is reported, which the host keeps and cannot yet send, in
`20-input:04-hosts-adopt`; the semantics reach a screen reader in
`23-accessibility:02-linux`. The X11 host's `PRIMARY` selection is
`21-windowing:08-data-transfer`'s. Low memory, reduced transparency and
text scale stay unreported: no portal setting or unprivileged
notification carries them.

Decided here:

- **libwayland-client, linked,** as sokol-zig links it, since the
  surface must be its objects; xdg-shell's and cursor-shape-v1's
  interfaces are written in Zig rather than generated at build time, so
  the build needs no wayland-scanner or protocol files.
- **One thread:** the host reads and dispatches in `zuiPoll` and
  `zuiWait`; a wait ends on input, a wake, a configure, a new scale or
  the close button, and the compositor's other events (a buffer released
  after each frame) are dispatched without ending it, which is what lets
  the tour idle.
- **The renderer sizes the surface:** `zui_sokol` resizes its
  `wl_egl_window` to each frame's viewport in physical pixels, since a
  Wayland surface has no size until a buffer is attached.
- **An unshown window is a surface without a role,** so the suite runs
  against a real compositor without showing a window.
- **A logical key** is the keysym at the key's first level, or its US
  place where that names no key; `scancode` is the evdev code.
- **A D-Bus client of the host's own,** not libdbus or sd-bus. Slice 1
  linked libwayland because a surface must be its objects for EGL to
  draw into; nothing outside the host shares a D-Bus connection, so no
  such reason holds here. The portal and the daemons need a SASL
  `EXTERNAL` handshake, a few method calls and three signals over a Unix
  socket, about 900 lines beside their tests, read into fixed buffers on
  the polling thread, so the host allocates nothing after `init` and
  waits on the buses in the same `ppoll` as the display. libdbus would
  add a runtime dependency and a `-dev` package, allocate per message,
  need `dbus_threads_init_default` and a watch-and-timeout main-loop
  integration; sd-bus would tie the host to systemd's libraries, which
  musl distributions lack.
- **The first frame has the desktop's settings:** `init` waits up to 250
  ms for the answers, and one that comes later arrives as a change.
  Match rules name the sender, so another client's signal is not taken
  for the portal's.
- **A signal the application handles or ignores is left alone,** and the
  host's handler resets itself as it runs, so a second Ctrl+C ends a
  process the first did not.
- **Repeats keep their own instants,** and a frame late by more than
  four gets four, not a burst.
- **Text input at version 1,** since version 2 adds only actions,
  languages, panel requests and preedit hints, which nothing in the
  record carries. Its cursor rectangle is the caret's covering in
  surface coordinates, and the state follows the harness's events
  without the manager, so the tests run under compositors that lack it.
- **The compositor's decoration mode wins:** a `.custom` window the
  compositor configures `server_side` reports `custom_title_bar` false
  and hands it no press, as the protocol asks a client to follow the
  mode.
- **A title bar's double click is measured press to press,** within
  `zui.Gestures.double_tap_seconds`, since the move the first press
  starts takes its release.
- **No resize band of the host's:** a client-side Wayland window has no
  compositor border, and the Windows host's top band stands in for a
  border the caption took, which Wayland never had; the application
  declares the edges and grips it resizes from.
- **A device's events go to the window its `enter` named,** pointer,
  keyboard, text input and drag each on its own, since a Wayland seat
  reports which surface it entered and nothing per window after it; the
  seat's state stays on the host.
- **The Linux many-windows check shows its windows,** to measure what a
  person sees. A frame drawn into a surface without a role no longer
  waits: every Wayland surface swaps at an interval of 0, paced by the
  host's frame callbacks, so the unshown checks (`services`,
  `title-bar`, `material`) draw every frame and the host's tests may
  submit frames to surfaces without a role.
- **Wayland frames are paced by the host, not by a waiting swap.** A
  swap at an interval of 1 blocks the only thread for as long as the
  compositor withholds the last frame's presentation, which Hyprland
  does for a hidden window, leaving pings unanswered; so the renderer
  swaps a Wayland surface at 0 and the host holds a due frame until the
  compositor answers the last one's `wl_surface.frame`, still
  dispatching the display. X11 keeps vsync.
- **A material is a blur behind an alpha surface, only where one is
  offered:** a window asks for `.window` or `.transient`, and gets an
  alpha surface and a blur region only where the compositor blurs
  through `ext_background_effect_v1` or KWin's blur, the first preferred
  as any compositor may implement it; otherwise it stays opaque and
  reports `system_material` false, so the application draws its own
  background, as on Windows 10. `.window` and `.transient` blur alike,
  since neither protocol has a strength. The choice is made at open and
  kept: reduced transparency, or a background effect that stops
  blurring, turns `system_material` false and leaves the surface's
  alpha, over which the application then draws its background.
- **The host tells the renderer which surfaces hold alpha,** through
  `transparent` on the `.wayland` surface, and the renderer chooses an
  EGL configuration per surface. A compositor blends by the alpha the
  buffer holds, so an alpha configuration for every window would leave
  an opaque window's alpha to its `clear_color` (the material example
  clears to transparent whatever the host gives it) and to every pass
  that writes without blending, any of which would show the desktop
  through it; a configuration without alpha cannot. One context draws
  into both kinds where the display has `EGL_KHR_no_config_context`, as
  Mesa and NVIDIA do; without it, a transparent surface is drawn opaque.
  X11 carries the same field on `.x11` and draws through the same
  `Device`, in the alpha configuration of the window's 32-bit visual.
- **The input method on X11 is IBus's D-Bus protocol, not XIM, and
  compose is on both backends.** XIM opens its input context by waiting
  for the input method's client messages on Xlib's event queue, and
  filters Xlib `XEvent`s, so it needs Xlib to own the queue. The X11
  host hands the queue to xcb, which its event loop and the EGL path on
  `Surface.x11` rely on, so XIM would mean rebuilding the host's loop
  around Xlib. IBus's D-Bus protocol, served by ibus-daemon and by
  fcitx5, needs no change to the queue and reaches the most input
  methods, so the X11 host speaks it (`10-reach:07-x11-ibus`), through
  the portal `org.freedesktop.portal.IBus`. Where no input method
  answers, typed text comes through xkb with xkbcommon's compose
  sequences, shared by both backends.
- **An X11 custom title bar needs the window manager's moves, and gives
  way to its frame.** `custom_title_bar` is true only where
  `_NET_SUPPORTED` lists `_NET_WM_MOVERESIZE`, since a title bar the
  application draws without it would leave the window unmovable, and
  while `_NET_FRAME_EXTENTS` is unset or zero: a window manager that
  ignores the Motif hint and frames the window sets a border there, as a
  compositor that insists on `server_side` takes the title bar back on
  Wayland. A window manager that ignores the hint and sets no extents
  cannot be told apart, and the application's title bar then shows
  beneath its own. Without a window manager, as under a bare Xvfb, there
  is no custom title bar.
- **The X11 window menu only where it is offered:** a secondary press on
  the title bar is `_GTK_SHOW_WINDOW_MENU` where `_NET_SUPPORTED` lists
  it, and otherwise reaches zui, so the application may show its own.
- **Maximize adds or removes, rather than toggling,** each of
  `_NET_WM_STATE_MAXIMIZED_VERT` and `_HORZ`, from the state the window
  last reported, as the Wayland host sets or unsets maximized; a window
  is maximized while both are set.
- **The title bar's gestures are shared, their protocols are not:**
  `chrome.ChromePresses` decides what a press is, and each backend's
  `WindowChrome` sends it, with a Wayland serial or an X11 root position
  and button.
