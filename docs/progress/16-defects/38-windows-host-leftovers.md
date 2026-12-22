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

- [x] each finding has a test that failed before its fix, or a line in
  the Status saying why it is no bug
- [x] the Windows suite passes on Windows in Debug and ReleaseSafe

**Waits for** nothing; it needs Windows.

**Spec.** §16.3.

**Status.** Done. The seven findings are settled on Windows 11, and on
2026-12-22, on Windows 11, `zig build test` in `hosts/native/` passes in
Debug and ReleaseSafe, 187 of 188 tests; the one skipped is the
shown-window pacing check, which passes with
`ZUI_HOST_TEST_SHOWN_WINDOW=1`. Four were bugs, each with a test in
`windows/conformance.zig` that failed before its fix; three were wrong
only in words or not at all.

- **A cancelled session end: fixed.** The owner decided that a request
  already polled still closes the window, and that one not yet polled is
  taken back (SPEC.md §7.1). The host takes back its own request alone,
  so Ctrl+C's stays, and a later session end is reported again and held
  again, where another window's earlier poll would have ended its wait
  at once. Tests: "a session end cancelled before its terminate request
  is polled takes back that request alone, and the next is reported", "a
  session end cancelled after its terminate request was polled still
  closes the window" (which passed before), "after a session end
  cancelled once one window had polled it, the next is held for the
  window that had not, and not for the one that had", and in
  `shared/inbox.zig` "a terminate request that can be taken back leaves
  alone, wherever it was moved, and not once it is drained or dropped".
- **A stale handle: fixed.** `close`, `minimize` and `toggleMaximized`
  do nothing once the main window is closed. Nothing else in the host
  used `main_hwnd`. Test: "with the main window closed, closing,
  minimizing and maximizing it leave a window that took its handle
  alone", which gives the closed window's handle to another by hand.
- **A cut title: fixed.** The window's title and the icon's tip are cut
  at a character, and by UTF-16 units, so 255 and 127 of them fit
  whatever their length in UTF-8. A title that is not UTF-8 is left out
  and the window still opens, as the host shows no other text that is
  not UTF-8. Test: "a title too long for the window and the
  notification's icon is cut at a character, and one that is not UTF-8
  is left out".
- **A dead watch: fixed.** `start` returns `error.DirectoryUnavailable`
  when the first read fails, and publishes nothing. Test: "a watch whose
  first read fails is refused, reports nothing and takes no place",
  which watches a file.
- **More than 32 displays: the comment was wrong.** The monitor stays
  HDR with SDR white taken as 80 nits, which is what the GPU renderer
  then presents it at (`SdrWhite`, 1 in scRGB where it cannot be read),
  so the headroom is that of what is drawn. The comment now says so. Not
  tested: no machine here has 33 displays.
- **A selection's rule: the comment was wrong.** Only a `list_box`
  offers Selection, and one may have nothing selected (a table's rows, a
  calendar), so `IsSelectionRequired` rightly answers no. A selected
  option still cannot be taken away, since zui has no action for it, and
  the comment now gives that reason. Test: "a list may have nothing
  selected, and a selected option cannot be taken out of the selection",
  which passed before.
- **A replaced notification: no bug seen.** On Windows 11 (build 26300),
  a throwaway program showed two balloons of one icon through
  `Shell_NotifyIconW` and logged every callback for 28 s. Replaced after
  2.5 s, the first sent only `NIN_BALLOONSHOW`, and the one
  `NIN_BALLOONTIMEOUT` came 12.2 s after the start. Shown 8 s apart,
  each timed out 6.1 s after it appeared, so the 12.2 s were both
  balloons' time in turn, and the first ended without a message. A
  replaced balloon that the user closes by hand was not tried.

Opened 2026-12-07.
