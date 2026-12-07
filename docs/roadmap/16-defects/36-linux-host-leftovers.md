## 16-defects:36-linux-host-leftovers — The Linux host's drops, keys, buffers and handlers

What the comment audit suspected of the Linux host is reproduced and
fixed, or shown to be right.

**Grounding** (at `697249cd`, from the comment audit of `hosts/`: read
in the code, not reproduced).

- **A refused drop.** `Drop.onSelectionNotify`
  (`x11_selections.zig:269-275`) keeps `read`, a pointer into
  `self.read`, clears `self.read`, then passes `read.source` to
  `finish`, so `XdndFinished` may go to the wrong window.
- **A key that keeps repeating.** `releaseDevices`
  (`wayland_host.zig:1266`) leaves `key_repeat.held` set, so a keyboard
  the compositor takes away without a `leave` may repeat its key on.
- **Buffers drawn while shown.** Nothing listens for
  `wl_buffer.release`. `host_title_bar.zig:15` and `shm.zig:50` assume
  two buffers are enough, but two quick redraws, as in a resize, can
  write to pixels the compositor still reads.
- **After a failed IBus send.** `send` (`ibus.zig:430`) closes the bus
  without `forgetComposition`, which `lose` calls, so the preedit stays.
- **Keys held across a change of focus.** A held key goes to whatever
  `input_method_window` is when it is delivered
  (`x11_host.zig:970-1010`), which may be another window by then.
- **The Present library's close.** `deinit` closes it after the
  connection and says it must (`x11_host.zig:621-624`); `init`'s error
  path (`:366`, `:420`) closes it before.
- **The application's signal handlers.** `Session.close` puts back the
  handler it replaced (`session.zig:214`), over one the application
  installed after `init`.

**Plan.** Write a failing test for each first, with the fake compositor,
the socket pairs and the X server the suites already use. Fix the ones
that fail. The Present order is settled from libxcb's source, and the
comment or the error path changed to match. A finding that proves wrong
is recorded in the Status with why.

**Done when.**

- [ ] each finding has a test that failed before its fix, or a line in
  the Status saying why it is no bug
- [ ] a title bar's buffer is not written while the compositor holds it

**Waits for** nothing.

**Spec.** §16.3.

**Status.** Not started. Opened 2026-12-07.
