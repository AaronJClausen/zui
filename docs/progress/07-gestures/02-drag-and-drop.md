## 07-gestures:02-drag-and-drop — Drag and drop between elements

**Grounding.** `07-gestures:01-gesture-arbitration` arbitrates every
pointer by motion component past the touch slop (`core/src/context.zig`,
`pan` and `panOwner`), and `Gestures` had two spare bits; SPEC.md §11.5
named `dragging`, `dropped` and `startDrag` and the payload's place in
the state table, but no element could declare `drag`.

**Plan.** `dragging`, `dropped` and `startDrag`, with typed payloads in
the state table, arbitrated by `07-gestures:01-gesture-arbitration`.

**Done when:** `zui_testing.Driver.drag` moves an item between two
lists, including out of a list that scrolls by dragging.

**Spec.** §11.5.

**Status.** Done, in one commit. `Gestures.drag` makes an element a drag
source: past the touch slop it takes the pointer on the axes no region
around it pans on for that pointer, after any region inside it that pans
on the axis, so a card in a list that scrolls vertically drags sideways
and scrolls the list vertically, and with the mouse, which scrolls a
list with its wheel, drags on both axes. The source is then neither
pressed by another element, clicked, scrolled nor zoomed.
`ui.dragging(id)` returns a `zui.Drag`: the pointer, its position and
its translation from the press. `ui.startDrag(id, payload)` keeps the
payload in the state table under the source as a type of its own,
`DragPayload(T)`, so it never shares a slot with the application's state
of `T`; called on a source whose press is still down but that nothing
drags, it starts the drag there, taking the pointer from any pan, zoom
or recognizer, which lifts a card after a long press. While a drag
lasts, `beginFrame` touches its payload's slot through
`StateTable.touch`, behind a flag, so the source may go undeclared.
`ui.dropped(id, Payload)` and `ui.draggedOver(id, Payload)` answer for
every region the hit test at the pointer passes through, and only for
the payload's own type. `draggedOver` was added to SPEC.md §11.5, since
a target needs to show it would take a drag before the release and touch
has no hover. The four need `features.gestures`, and `dropped` without
it fails with `"zui: dropped() needs Config.features.gestures = true"`;
a payload above 64 bytes fails with the state table's message, naming
the payload's type.

Tests: in the core, a card dragged sideways out of a list that scrolls
by touch, over the other list (`draggedOver`) and dropped on it; a
vertical drag on a card scrolling its list, and a tap clicking one; the
mouse dragging a card on either axis; a drop yielding its payload to the
list and the card under it and null to other types and lists; a drag
released in the record that started it and a cancelled one dropping
nothing; a payload given once outliving ten frames in which its source
is not declared; a long press and `startDrag` lifting a card that then
drags along its list. In `zui_testing`, `Driver.drag` scrolling a list
that declares `.pan = .vertical`, then moving an item out of it into a
second list and another back, the dragged item drawn as a floating
element with `capture = false`.

`zig build counts` against `8d75b8d`, in a local Docker container: with
the feature off, every scenario within −4 to 0 instructions; with it on,
as the benchmarks run, every declaration within +2 and every `endFrame`
unchanged. `zig build bench -- --check-targets`, over four runs, met
every budget in the last three: the box tree declares in 51.6 to 52.1 µs
and lays out and emits in 92.2 to 92.8 µs, warm text in 90.9 to 97.3 µs;
the first, right after the build, missed the declaration budget at 68.0
µs, as first runs here often do. The 32-bit tests (`-Dtarget=x86-linux`)
pass in the Linux container.
