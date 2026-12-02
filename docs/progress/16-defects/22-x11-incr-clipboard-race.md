## 16-defects:22-x11-incr-clipboard-race — On X11 the INCR clipboard test answers only the host

**Grounding** (at `2a76469`). The test "on X11 an owner's INCR transfer
is read in chunks, …" (`hosts/native/linux/x11_conformance.zig:803`)
failed under a full `test-all` here at `:819`, the reply's text empty
instead of 20,001 bytes. Its `OtherClient` owns `CLIPBOARD` (`own`,
`:594`) and answers every `SelectionRequest` it receives with the test's
answer (`answerRequest`, `:675`); for `INCR` it keeps one transfer,
`incremental`, and replaces it with each new request's (`:684`). On this
desktop two other X clients ask every new owner of `CLIPBOARD` for its
targets: Hyprland's XWayland bridge (window `0x200002`, beside its
`_NET_SUPPORTING_WM_CHECK` window `0x200005`), which hands the selection
to Wayland's clipboard history (`wl-paste --watch`), and a second client
(`0x400000`). Traced by printing each request the other client answers:
when both arrive before the host's, the host's request replaces theirs
and the test passes; when one arrives after it, it takes over the
transfer, the host's next chunk never comes, the read ends `.failed` at
the 2 s transfer bound (`x11_selections.zig:158`, `data_device.zig:47`),
inside `pumpUntil`'s 3 s (`:645`), and the test reads its empty text.
The ordering of `own` was not the cause: it already makes a round trip
after `SetSelectionOwner`. Nor the
`wl_registry … wl_compositor … unavailable` line, which a Wayland test
prints in passing runs too.

**Plan.** The other client answers only the window the test names when
it takes a selection, and refuses any other requestor, so no client of
the desktop can replace a transfer or count as answered. The host's
clipboard is read from its selection window, a drop's list from its
window; the tests that own a selection name the one that asks.

**Done when.**

- [x] the INCR test passes 20 runs in 20 idle and under a busy loop on
  every core, where it failed before
- [x] `hosts/native`'s `zig build test` passes with its session bus

**Waits for** nothing.

**Spec.** None.

**Status.** Done. Found on 2026-11-29 by the pipeline audit's
`test-all`. `OtherClient.own` takes the requestor it serves and refuses
every other with a property of `None`; the clipboard tests pass the
host's selection window and the drop tests the host's window. The host
is unchanged: a transfer an owner abandons is `.failed` at its bound, as
the test that never answers shows. Measured here with the test's binary
run directly, under a busy loop on every core: 57 passes in 60 before,
each failure at `:819`, and 60 in 60 after; 20 in 20 idle before and
after, and 40 in 40 under load once the drop tests were changed too.
`hosts/native`'s `zig build test` passes, 190 tests and 4 skipped.
