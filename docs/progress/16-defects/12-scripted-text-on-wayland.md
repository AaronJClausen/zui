## 16-defects:12-scripted-text-on-wayland — Text the test card's script types reaches its field on Wayland

The test card's script passes on the Linux host under Weston, as it does
on the terminal and raylib hosts.

**Grounding** (at `eff7a0e`). CI's "hosts/native: examples and targets"
job runs `zig build test-card -- --script` through the Wayland host
under a headless Weston (`.github/workflows/ci.yml:581`). It failed at
step 16, "type into the text field"
(`apps/test_card/src/script.zig:74`): the step types " ok" and expects
the field to read "zui ok", and it read "zui". That Weston has no input
devices, so it offers no seat (`.github/workflows/ci.yml:544`): no
`wl_keyboard`, so no `keymap` event, and the host's `key_state` stays
null. `WaylandHost.typeKey` (`hosts/native/linux/wayland_host.zig:1439`)
then types nothing, while `keyOf` still names each key from its US
place, which is why Tab, Enter, Escape and Space worked. A compositor
sends `wl_keyboard.keymap` before any key; the script's driver,
`ScriptThroughDisplayServerEvents` in
`hosts/native/examples/test_card.zig`, struck keys without one. The host
offers `useKeymap(null)` (`wayland_host.zig:1333`) for a harness without
a seat, and the host suite already calls it
(`hosts/native/linux/conformance.zig:60`). On a desktop (Hyprland),
whose seat sends a keymap, the script passed, and on X11, whose server
always has a keymap, it passed too.

**Plan.** The driver does what a compositor's seat would: before its
first key or text on Wayland, with no keymap received, it hands the host
the system's default through `useKeymap(null)`. A host test pins the
contract the driver relies on: without a keymap a key types nothing, and
once the default is handed over the same key types its letter. The host
and the script's expectation are unchanged.

**Done when.**

- [x] `zig build test-card -- --script` passes from `hosts/native/`
  under Weston, and with `ZUI_HOST_BACKEND=x11` under `xvfb-run`
- [x] the "hosts/native: examples and targets" leg passes in
  `zig build ci`
- [x] a host test pins that a key types nothing without a keymap and its
  letter once `useKeymap(null)` has handed over the system's default

**Waits for** nothing.

**Spec.** §7, §16.

**Status.** Done. The driver hands over the system's default keymap when
the compositor sent none, as a seat would; the test "without a keymap a
key types nothing, …" in `hosts/native/linux/conformance.zig` pins the
contract. The script passes all 16 steps under the CI container's
headless Weston and under its Xvfb with `ZUI_HOST_BACKEND=x11`, and on
Hyprland and Xwayland here. Found by every lane's local CI on
2026-11-28.
