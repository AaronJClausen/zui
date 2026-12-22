## 20-input:04-hosts-adopt — The hosts report it

Each existing host sends everything of the new vocabulary its platform
already gives it.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-15: IME composition is specified and absent.** SPEC.md §7.1 lists
  a `composition` event and an `os_gesture` event, and §11.1 a
  `ui.composition()` query. `core/src/input.zig:224`'s `Event` has
  neither, and ARCHITECTURE.md §7 does not list the difference. The
  Linux host keeps the preedit text and cannot report it, though it
  tells IBus that the client draws it
  (`hosts/native/linux/text_input.zig:10`,
  `hosts/native/linux/ibus.zig:25`). The Windows host handles no
  `WM_IME_*` message. The web host sends only committed text
  (`hosts/web/web/page_text_field.mjs:28`). No host is told the text
  around the caret or what a field is for.
- **F-16: Pointer, wheel and key events carry too little.** A pointer
  event has no modifiers and three buttons (`core/src/input.zig:14`,
  `:27`), so a table cannot add to a selection with a click
  (ARCHITECTURE.md §7). `Wheel` is a position and a delta: no unit, no
  phase, no modifiers (`:94`), though SPEC.md §7.1 says "precise or in
  lines". A key is a logical key and an opaque scancode (`:203`), with
  no keypad, media or keys past F12; physical keys are open question 1
  (SPEC.md §22). There are no gamepad events, no relative pointer motion
  and no pointer lock.
- **F-19: Lifecycle and environment stop short of mobile.** `Lifecycle`
  is sleep, wake, a terminate request and low memory
  (`core/src/input.zig:267`). The environment has no safe-area insets,
  no keyboard occlusion, and no word for whether the pointer is coarse
  or can hover. A renderer's `init` needs a surface, so an application
  cannot start before its first surface exists
  (`core/src/host.zig:202`). Dialogs, drops and file watching speak
  paths, not grants (`core/src/services.zig:57`). The Windows host never
  reports `text_scale`, `locale` or `direction`.

**Plan.** Modifiers, buttons, the wheel's unit and phase, physical keys,
composition and the text-input session, on Windows, Wayland, X11, the
web and the terminal. What needs a new protocol or device, touch and
gamepads, is `21-windowing`'s. It takes IME composition on Linux from
`10-reach:01-linux-host`'s remainder. Once the native hosts send the
wheel as `steps`, `wheel_deltas_in` leaves their shared inbox
(`hosts/native/shared/inbox.zig`).

Once the hosts and apps send and read `data_dropped`, `dataDropped()`
and `window_state`, this item removes `files_dropped`, `filesDropped()`
and `Environment.window_maximized` from the core. The wire writes
`Event`'s cases by value, so removing `files_dropped` either keeps its
place among them or raises the wire's version; an environment setting is
written by its name, so removing `window_maximized` changes no other.

**Done when.**

- [ ] each host's conformance checks every event it can report
- [ ] text composed in an IME is shown at the caret on Windows, Wayland,
  X11 and the web
- [x] `11-polish:06-text-editing` can resume

**Waits for** `20-input:02-core-modules-adopt`.

**Spec.** §7, §16.3, as `20-input:01-contract` writes them.

**Status.** In progress: everything is built, the Windows IME last. What
remains is to compose with a real IME on Windows by hand, and to check
that each host's conformance covers every event it reports. The old
names, `wheel_deltas_in` among them, are gone, and the wire is at
version 4.

On Wayland and X11, pointers carry the buttons held and the modifiers,
the wheel its unit, and on Wayland a touchpad's phases, keys their
physical place and the new logical names, and modifiers AltGr and the
locks. `background` and `foreground` follow `suspended` and
`_NET_WM_STATE_HIDDEN`. The input method's preedit is `composition`, its
deletions `text_edit`, and it is sent the session's text, content type
and caret when they change; a key it takes on X11 is no longer reported.
A notch scrolls the core's three lines at any scale and zoom. A drag
from another application is `drag_over` and its drop `data_dropped`:
files as paths and links from a URI list, or text. `window_state` is
normal, maximized or fullscreen, and on X11 minimized. `xdg_wm_base` is
bound up to version 6 and the seat up to 8. Composition was tested by
driving the protocols, not with a real input method.

The web host and the wire client send every button held, the modifiers
with AltGr and the locks, a pen's twist and eraser, a touch's contact,
the wheel's unit, physical and new logical keys, `background` and
`foreground` in place of suspend and resume, `composition` and
`text_edit`. The page's hidden field holds the session's text and
selection at its caret, with the attributes its purpose, hints and Enter
key choose. In headless Chromium a composition reaches the tour's
focused field before its text, which arrives once. A dragged link or
text is `drag_over` and `data_dropped`; files, which have no path in a
browser, are refused until `21-windowing:08-data-transfer`. Not tried:
Firefox, Safari and a phone's keyboard.

The Windows host sends the buttons held and the modifiers with each
mouse event, AltGr and the locks, the wheel as `steps`, the physical key
from the scan code and its extended bit, the new logical keys,
`window_state`, `background` and `foreground` as its windows are
minimized and restored, and dropped files as `data_dropped`. It was
written on Linux, and its tests pass on CI (run 48011212030).
`drag_over`, text and links need an `IDropTarget`, left to
`21-windowing:08-data-transfer`.

On Windows the IME no longer draws the composition in a window of its
own: through IMM32 (`WM_IME_*`), the preedit is `composition` with its
caret and target clause, the committed text is `text`, once, and a key
the IME takes is not reported, nor its release. The window thread keeps
a copy of the session, renewed only when it changes, answers the IME's
document feed and reconversion from it, and cancels the composition when
the field changes or the window loses focus. A range converted again is
the composition's `replace`, and a `text_edit` deletes it before the
text that replaces it. A concealed field has the IME off. It was tested
by sending the window the real messages with the composition scripted
(`Host.ime_fake`), not with a real input method.

Every host sends the keypad's Enter as `numpad_enter`, which the core
and the widgets take wherever they take Enter. An edit that follows
typed text in one record is left out, and a field orders its edits
against its keys by their instants, so none is applied to text that
changed under it.

The terminal's decoder reports the modifiers and the buttons held on
pointer events, buttons 8 to 11 as back, forward and two numbered ones,
the wheel as steps with its modifiers (`wheel_step` is gone), F5 to F20
where a sequence names them, the menu key, the keypad in application
mode and Super. The renderer puts the terminal's hidden cursor at the
session's caret, beside which a terminal shows an IME's window. A
terminal sends no composition, edit, physical key, lock or lifecycle
event but `terminate_requested`; the Windows console's records are units
of the same sequences, so its scan codes, AltGr and locks stay unread.
