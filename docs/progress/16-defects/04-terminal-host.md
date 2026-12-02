## 16-defects:04-terminal-host — The terminal host

The terminal is left as it was found however the process ends, and its
keys are the application's.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-24: The terminal host.** No signal handler or panic hook restores
  the terminal: raw mode, the alternate screen and mouse tracking are
  left on (`renderers/terminal/src/terminal.zig:38`). Ctrl+C and Ctrl+Q
  end the run inside the decoder
  (`renderers/terminal/src/input.zig:80`), so an application cannot bind
  them. A resize is found by reading the size every 250 ms
  (`renderers/terminal/src/terminal.zig:96`). Paste is not bracketed, so
  pasted newlines press Enter. C1 control characters are written through
  (`renderers/terminal/src/cells.zig:213`). Mouse buttons past the third
  decode as the first three (`renderers/terminal/src/input.zig:188`).

**Plan.** Restore the terminal from a signal handler and a panic hook.
Deliver a resize through the wake the host already has. Report Ctrl+C as
a key and a terminate request, and let the application decide. Bracket
paste. Filter C1 controls. Decode every mouse button.

**Done when.**

- [ ] after `SIGTERM`, `SIGHUP` or a panic the terminal echoes, wraps
  and shows its cursor, checked under `script`
- [ ] an idle terminal application makes no periodic wake, and a resize
  redraws at once
- [ ] an application receives Ctrl+C and Ctrl+Q as keys
- [ ] pasted text arrives as text, newlines included

**Waits for** nothing.

**Spec.** §7.1, §16.3.

**Status.** Done (`ef9f8cb`). SIGTERM, SIGHUP, SIGINT and SIGQUIT
restore the terminal from their handler and re-raise; a console event
does on Windows, and `zui_terminal.panic` on a panic. Checked under
`script` with `stty -g` before and after: SIGTERM, SIGHUP, SIGQUIT and a
panic left the settings identical, and SIGKILL, the control, did not.
SIGWINCH writes to the wake pipe, so the 250 ms resize poll is gone: an
idle test card made 0 voluntary context switches in 3 s, and a resize
redrew within 100 ms. Ctrl+C arrives as a key and a terminate request,
Ctrl+Q as a key (`HostWith(.{ .closing_chords })` lets an application
close on it); bracketed paste arrives as one text event; C1 controls
paint as spaces; mouse buttons 8 to 11 are dropped rather than reported
as the first three.
