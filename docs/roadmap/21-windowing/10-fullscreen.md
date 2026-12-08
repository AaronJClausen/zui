## 21-windowing:10-fullscreen — Fullscreen

An application fills a screen and comes back as it was.

**Grounding** (at `cd746798`).

- SPEC.md §7.3 has `enter_fullscreen` and `leave_fullscreen` as window
  operations, and `Environment.window_state` reports `fullscreen`. In
  the code `HostRequests` has only the cursor and text input
  (`core/src/record.zig:429`), and no host enters fullscreen: the
  Wayland host lists `set_fullscreen` in its tables and never calls it
  (`hosts/native/linux/wayland.zig:219`).
- It was part of `21-windowing:01-window-operations`, and was made an
  item of its own on 2026-12-07, at the owner's request, so that it need
  not wait for the rest.

**Plan.** Borderless fullscreen on Windows, Wayland, X11 and the web,
through `HostRequests.window`:

- the window's own monitor or a chosen one, and a window opened in
  fullscreen; both are put in the record's spec by
  `33-adaptive:01-adaptive-in-spec`
- leaving restores the place, size and maximized state it had
- a custom title bar leaves itself out; bars an application hides come
  back at the screen's edge or on a key, over the content without moving
  it
- in a browser, the request is made while the user's action still allows
  it, and a refusal is reported by the window's state staying as it was;
  the browser's own Escape is followed
- a key, F11 by default, that `zui_app` can bind and an application can
  refuse

Exclusive display modes are not taken: a borderless window on the
present path of stage 19 does as well.

**Done when.**

- [ ] entering, leaving and opening in fullscreen work on Windows,
  Wayland, X11 and in Chromium, checked by each host's suite where it
  can
- [ ] a window that was maximized, and one that was not, each come back
  as they were, on the monitor they were on
- [ ] the monitor unplugged while in fullscreen leaves a usable window
- [ ] a refusal, by a browser or a compositor, leaves the application
  right about its state
- [ ] the tour enters and leaves by its key and its command

**Waits for** `33-adaptive:01-adaptive-in-spec`,
`20-input:04-hosts-adopt`.

**Spec.** §7.2, §7.3, §16.3, §19.5.

**Status.** Not started.
