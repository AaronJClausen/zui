## 10-reach:07-x11-ibus — The input method on X11 over IBus's D-Bus protocol

**Grounding** (at `6c188d9`). The X11 host reports typed text through
xkb only, with compose sequences (`hosts/native/linux/keyboard.zig`,
`Compose` and `composedText`), and declares no input method; why XIM
does not fit its xcb-owned event queue is under *Decided here* in
`10-reach:01-linux-host`. In this session fcitx5 owns
`org.freedesktop.IBus`, `org.freedesktop.portal.IBus`,
`org.fcitx.Fcitx5` and `org.freedesktop.portal.Fcitx` on the session
bus, so the IBus protocol reaches fcitx5 as it reaches ibus-daemon. The
portal's `org.freedesktop.IBus.Portal.CreateInputContext(s) → o` makes
an `org.freedesktop.IBus.InputContext` with `FocusIn`, `FocusOut`,
`Reset`, `SetCapabilities(u)`, `SetCursorLocation(iiii)` and
`ProcessKeyEvent(uuu) → b`, and the signals `CommitText(v)`,
`UpdatePreeditText(vub)`, `HidePreeditText` and `ForwardKeyEvent(uuu)`.
Text arrives as an `IBusText`, a variant holding the struct
`(sa{sv}sv)`: its name, its attachments, the text and its attributes.
The host's own D-Bus client (`hosts/native/linux/dbus.zig`), which the
desktop's settings and the services use over `session.zig`, reads
strings, integers, arrays, variants and structs; a struct inside a
variant is read by hand, as the accent's `(ddd)` is in
`desktop_bus.zig`, with no reader that checks the variant holds the
struct asked for. (Checked again at `cff955e`: fcitx5 still owns the
four names, and a context made through the portal introspects with the
methods and signals above, and goes when the connection that made it
closes.) Keys reach the window as the server sends them
(`X11Host.onKey`), typing at once, so nothing holds a key until an input
method has answered for it.

**Plan.**

1. **The context:** on the session bus the services use, ask the portal
   for an input context at `init`, without waiting past `init`'s 250 ms
   bound, and set its capabilities (preedit text, focus). While a
   frame's `HostRequests.text_input` names a caret and the window has
   focus, `FocusIn` and `SetCursorLocation` at the caret in root
   coordinates; otherwise `FocusOut`, each sent only when it changes, as
   the Wayland host's text input does.
2. **Keys held until answered:** a press, while the context is focused,
   goes to `ProcessKeyEvent` with its keysym, key code and state, and is
   held, in order, until the reply: consumed, it reaches the record as a
   key but types nothing; not consumed, it types through xkb and compose
   as today. A reply later than a bound (100 ms, to be measured)
   releases the keys held, typed through xkb, and the input method is
   then ignored until it answers again. `ForwardKeyEvent` types the key
   it names.
3. **Text:** `CommitText` as `text`, through the window's inbox, once;
   `UpdatePreeditText` kept as the Wayland host keeps preedit, for
   `11-polish:06-text-editing`; `IBusText` read by a struct-in-variant
   reader added to `dbus.zig`.
4. **Tests:** a harness plays the input method on the private test bus
   (`ZUI_HOST_TEST_SESSION_BUS`), as the services' tests play the
   portal: the context's creation, focus and cursor location following
   frames, a consumed key typing nothing, an unconsumed one typing, a
   late reply releasing the keys in order, a commit typed once, and an
   input method that never answers or leaves the bus leaving typing to
   xkb. An opt-in test types through the session's real input method
   into a shown window.

**Done when:** on X11, a frame asking for text input focuses an input
context at the caret, committed text reaches the record once, consumed
keys type nothing, and typing falls back to xkb within the bound when
the input method is slow or gone; the host suite and the tests above
pass in Debug and ReleaseSafe here and in CI under Xvfb; and the tour's
cycle passes on X11.

**Spec.** §7, §16.3, §16.6.

**Status.** Done, in `hosts/native/` alone, and confirmed by CI's Xvfb
leg. `hosts/native/linux/ibus.zig` holds `ibus.InputContext`, on a
connection of its own to the session bus: `X11Host.init` opens it within
the same 250 ms as the desktop's settings (`Session.readDesktopUntil`),
says `Hello`, watches the portal's `NameOwnerChanged` and sends
`CreateInputContext("zui")` with `no_auto_start`, waiting for no answer;
the answer, read by the host's wait, makes the context ready, watches
its signals by path and sender, and sets its capabilities (preedit text
and focus). `zuiApply`, focus and `ConfigureNotify` focus it with the
caret in root coordinates (the window's origin from
`xcb_translate_coordinates`, kept until the window is configured) or
unfocus it, each request sent only when it changes. `X11Host.onKey`
reads each key's keysym, evdev code, X modifier mask and what it would
type (`keyboard.PressedKey`) as it goes down, and hands it to `takeKey`,
which holds it in order, behind up to 64 entries, until
`ProcessKeyEvent` answers: consumed, it reaches the record as a key and
types nothing; not consumed, it types through xkb and compose as before.
Past 100 ms (`answer_bound_ns`, which `zuiWait` wakes for) every key
held is typed and the input method is passed over until a reply of its
arrives; an error reply, the input method leaving the bus or the bus
hanging up types the keys at once, and a new owner of the portal is
asked for a context again. `CommitText` is typed through the inbox once,
behind the keys held before it (4 KiB held); `ForwardKeyEvent` reaches
the record as a key and types its keysym's text; the preedit
(`UpdatePreeditText`, `UpdatePreeditTextWithMode`, `Show`/`Hide`) is
kept with its cursor in bytes for `11-polish:06-text-editing`. What does
not fit counts in the record's dropped events and text bytes. `dbus.zig`
gained `Reader.beginVariantStruct`, which `ibus.readText` reads
`IBusText` with. Measured: fcitx5 here answers `ProcessKeyEvent` in a
median of 0.1 ms and at most 1.7 ms over 100 keys, so the 100 ms bound
stands; the idle tour on X11 drew 1 frame and woke 0 times in 10 s (3.8
ms of CPU). Six unit tests in `ibus.zig` run over a socket pair, with
one more in `dbus.zig`, and five tests in `x11_conformance.zig` run on
`ZUI_HOST_TEST_SESSION_BUS`, four playing the input method there (the
context's creation with focus and the caret following frames, consumed
and unconsumed keys and a commit typed once, keys past the bound typed
in order and the input method asked again once it answers, and one
leaving the bus) and one with none; the host reads no other service from
that bus (`X11Host.input_method_bus`), so the services' and desktop's
tests, running beside them, keep their names. The opt-in test, with
`ZUI_HOST_TEST_SHOWN_WINDOW`, typed "zui" through fcitx5 into a shown
window, each key answered within the bound (Hyprland did not focus the
Xwayland window, so the test stands in for the server's `FocusIn`). The
host suite passes in Debug and ReleaseSafe on Wayland and with
`ZUI_HOST_BACKEND=x11` on `:0`, 155 of 158 with the bus (the stand-in
window manager and the two opt-in tests skipped), `check` passes for
this target, `x86_64-windows` and `aarch64-windows`, and `services`,
`theme`, `title-bar`, the tour's cycle and the showcase pass on both
backends. Not done: a real input method's commit (fcitx5 ran in its
keyboard layout, so it consumed nothing). CI's Xvfb leg was run on
2026-11-23, at `0127e6f`, in the `tools/ci` image (Ubuntu 26.04) under
Docker on Windows, with Xvfb, a headless Weston and a private session
bus: `ZUI_HOST_BACKEND=x11 zig build test --summary all` passes 154 of
158, the five bus tests among them, skipping the two tests that need a
seat Weston lacks and the two opt-in shown windows. Run from a checkout
bind-mounted from Windows, the file-watching test misses its
subdirectory's events, since inotify does not see every change through
that mount; from a copy on the container's own disk it passes.
