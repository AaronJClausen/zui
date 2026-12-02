## 05-wire:02-zui-wire — `zui_wire`

**Plan.** A versioned encoding of records and frames, as deltas;
payloads serialized when plain data and otherwise through
`zuiSerialize`; the text contract's fingerprint. **Done when:** round
trips are tested for every event, delivery and command kind, and a delta
stream of the demo is measured against full frames. **Spec.** §19.6.

A new module, `zui_wire`: `writeHeader` and `readHeader` (magic,
version, the fonts' fingerprint), `Encoder(Ui)` with `writeRecord`,
`writeFrame` and `writeKeyFrame`, and `Decoder(Ui)`, whose `next` gives
a record that `beginFrame` takes or a frame a renderer takes. Values are
written by one comptime codec: integers as LEB128, floats by their bits,
unions by tag, slices by length, errors by name, and a type with
`zuiSerialize` by itself. A record's parameters are written as changes
from the last record's; a frame's commands as runs kept, skipped,
inserted or changed in the fields that differ, against the last frame
written, resynchronized by element id and kind within 32 commands.
`zui_async`'s `Stream` and `KeyedLoads` deliveries serialize only the
items taken. The text contract's `zuiFingerprint` is checked for its
signature (`fn (*const Text) u64`).

`core/zui_wire/tests.zig` round-trips every `Event` and
`EnvironmentChange` kind, every delivery of `zui_async` and one holding
a pointer that sends a number instead, and every command kind whole and
as changes; checks that a key frame lets a reader join, that a message
beyond the decoder's capacity fails, that other fonts and other versions
are rejected; and encodes a live session whose decoded frames are the
frames drawn and whose decoded records replay to the same commands.
Compile-error tests pin a delivery and an `ImageHandle` holding a
pointer, `zuiSerialize` without `zuiDeserialize`, and a wrong
`zuiFingerprint`; `zig build check` encodes and decodes a record and a
frame on every target.

Measured on the sokol renderer's tour at `9b616d5`, declared headlessly
as its tour test does, with real fonts: 120 frames on each of its ten
screens at 1440×900, the mouse crossing each screen, every frame written
whole by one encoder and as changes by another, and each decoded frame
checked equal to the one drawn:

| Screen | Commands | Whole frame | Changes, mean |
|---|---|---|---|
| welcome | 306 | 16,406 B | 206 B |
| layout_lab | 364 | 18,605 B | 147 B |
| box_storm | 4,359 | 201,585 B | 91,408 B |
| gallery | 578 | 28,982 B | 278 B |
| mission_control | 428 | 21,085 B | 254 B |
| window_manager | 388 | 19,272 B | 151 B |
| robot_workshop | 375 | 18,868 B | 177 B |
| pixel_pad | 1,425 | 66,919 B | 695 B |
| typography | 318 | 16,626 B | 139 B |
| classic | 273 | 13,857 B | 107 B |

Over all 1,200 frames: 42,221 bytes a frame whole, 9,356 as changes
(median 20, largest 198,951, the first frame of a screen); without
`box_storm`, whose thousands of boxes all move every frame, 24,514
against 240, a hundredth. The records, relayed from the same session,
took 40 bytes a frame. The core's code is unchanged but for a comptime
check, so instruction counts and budgets are as they were.

Decided here:

- **What a frame on the wire holds:** what a renderer and a host need
  (number, parameters, host requests, commands). Hit regions and
  semantics stay with the context; the inspector over the wire, which
  `09-seeing-the-ui:01-zui-debug` left unqueued, adds what it needs
  then.
- **A message that does not fit the decoder** fails with
  `error.CapacityExceeded` rather than keeping what fits, since a delta
  applied in part would corrupt every frame after it.
- **How `zuiSerialize` is reached:** `serializer.write(value)` and
  `deserializer.read(T)`, taken as `anytype`, so a source that declares
  them, as `zui_async`'s do, never imports `zui_wire`. Slices are
  allowed inside it, and in zui's own vocabulary (typed text, dropped
  paths, command text), but not in a payload that serializes
  automatically, since a decoded slice lives only until the next
  message.
- **The fingerprint** is checked only when both sides declare one.
