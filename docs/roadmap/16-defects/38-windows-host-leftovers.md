## 16-defects:38-windows-host-leftovers — The Windows host's session end, handles, titles and watches

What the comment audit suspected of the Windows host is reproduced and
fixed, or shown to be right.

**Grounding** (at `697249cd`, from the comment audit of `hosts/`: read
in the code, not reproduced).

- **A cancelled session end.** It clears `session_ending`
  (`host.zig:528`) but not `terminate_delivered`, so once the request
  was polled the application still closes (`:891`).
- **A stale handle.** `close`, `minimize` and `toggleMaximized`
  (`host.zig:1113-1126`) use `self.hwnd` after `zuiCloseWindow(.main)`.
- **A cut title.** The window's title (`host.zig:1289`) and the
  notification's tip (`:794`) are cut by bytes, so a cut inside a
  character leaves them empty. `services.utf16CutToFit` cuts at one,
  given valid UTF-8.
- **A dead watch.** `start` (`file_watch.zig:12`) promises that the OS
  is collecting changes, but `run` signals it even when the first read
  failed (`:100-102`).
- **More than 32 displays.** `display.zig:131` says they are read as
  SDR. The query fails instead, and the monitor stays HDR with an
  assumed white of 80 nits.
- **A selection's rule.** `accessibility.zig:1106` says one choice is
  always made, but `get_IsSelectionRequired` (`:761`) answers no.
- **A replaced notification.** A late hide or timeout of the old balloon
  would dismiss the new one (`services.zig:262-307`). Whether Windows
  sends one is not known.

**Plan.** On Windows, write a failing test for each first, sending the
messages as the suite does, and fix the ones that fail. What a cancelled
session end should do to a polled request is read from SPEC.md, and
asked of the owner if it does not say. The balloon is watched by hand
with two notifications in a row.

**Done when.**

- [ ] each finding has a test that failed before its fix, or a line in
  the Status saying why it is no bug
- [ ] the Windows suite passes on Windows in Debug and ReleaseSafe

**Waits for** nothing; it needs Windows.

**Spec.** §16.3.

**Status.** Not started. Opened 2026-12-07.
