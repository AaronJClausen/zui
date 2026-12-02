## 11-polish:42-scripted-input — Scripted input on the test card

T5 of `docs/plans/test-card.md`: input through each host's own event
path, its effects checked on the card.

**Grounding** (at `cddd4a1`). raylib's `Host.script`
(`renderers/raylib/src/root.zig:187`) feeds sampled state; the terminal
host decodes bytes into events; the native hosts' checks have driven a
real right click (`68d1959`).

**Plan.** A script the card runs with `--script`: hover the button,
press and release it, Tab through the controls, open the dialog and
close it with Escape, drag the slider, type into the field, checking
after each step the value its region prints and the scene's snapshot.
Driven by raylib's `Host.script`, the terminal's bytes, and the native
hosts where they can synthesize input; a host that cannot says so.

**Done when.** The script passes on raylib, the terminal and one native
host, and a widget that ignores its press fails it at that step.

**Waits for** `11-polish:39-frame-snapshots`.

**Spec.** §19.4, §20.1.

**Status.** Done. `zui_test_card.script.steps` is the script, 16 steps
of data: hover, press and release the button, click the page, Tab to the
anchor, open the dialog with Enter and close it with Escape, Tab through
the button, checkbox (unchecked with Space), slider and text field, drag
the slider past its end, click into the field and type ` ok`.
`script.Run` hands out one action a frame and, once a step settles,
checks the values the `controls` region prints, the focus, and, for the
eight steps that land in a scene, the frame command by command against a
reference card in a context of its own drawing that scene with the
step's values; a failing step names itself, what it expected and what it
found, and `zui_test_card.run` exits with `error.ScriptFailed`. In a
scripted run the card keeps the host's input at its own clock, and the
anchor opens the dialog, which Escape, Cancel or Confirm closes; no
scene's snapshot changed. A target's `Config.ScriptDriver` delivers the
input: raylib through `Host.script`, one sample a frame
(`zig build test-card -- --hidden --script` passes); the terminal as SGR
mouse reports and key and text bytes through `InputDecoder`, in
`--dump --script` and in the interactive host (both pass, the latter
under `script`); `zui_host` on Linux through its listeners' handlers,
`onPointerEnter`, `onPointerButton` and `onKey` at evdev codes from its
keymap, on Wayland (Hyprland) and on X11 (Xwayland), both passing, with
no virtual pointer or keyboard asked of the compositor. The Windows host
says it cannot run the script and quits without failing (ARCHITECTURE.md
§7). The headless test runs the script on the four fake renderers, and
with `Card.button_ignores_press` it fails at step 2, "press the button".
It follows `20-input:02-core-and-modules-adopt` when that changes the
record its steps are made of; raylib's `Host.script` leaves with
`17-draw:05-renderers-on-zui-draw`, after which the script runs on the
terminal and the native hosts.
