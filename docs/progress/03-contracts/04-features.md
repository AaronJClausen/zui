## 03-contracts:04-features — `Features`

`Features.semantics` (off), `gestures` (on), `flex_wrap` (off) and
`safety_sweeps` (on in safe builds), as SPEC.md §4 gives them, and the
machinery that makes calling an API whose feature is off a compile error
naming the field: each gated API calls `requireFeature(.field, "api()")`
at comptime, and the field comes from `std.meta.FieldEnum(Features)`, so
a message can never name a field that does not exist. Two gated entry
points pin it, each with its compile-error test:

- `Frame.semantics()`, a `[]const zui.SemanticNode` that is empty until
  `09-seeing-the-ui:02-semantics-and-accessibility` declares semantics:
  "zui: semantics() needs Config.features.semantics = true";
- `ui.manipulation(id)`, a `?zui.Manipulation` that is null until
  `07-gestures:01-gesture-arbitration` recognizes gestures: "zui:
  manipulation() needs Config.features.gestures = true".

`flex_wrap` and `safety_sweeps` gate nothing yet: their code comes with
`06-text-and-layout:12-wrap` and `09-seeing-the-ui:03-safety-sweeps`.
`zig build check` instantiates both stubs with their features on.

Against `0268dbd`, `zig build counts` in a local Docker container: every
scenario identical to the instruction, with today's defaults and with
every feature off (`counts.zig`'s `Config` given `.features` all false
for the run). No feature adds memory to the reservation.

Decided here: `03-contracts:04-features` is the mechanism, and each
feature's item gates its real code behind its field;
`09-seeing-the-ui:02-semantics-and-accessibility`,
`07-gestures:01-gesture-arbitration`, `06-text-and-layout:12-wrap` and
`09-seeing-the-ui:03-safety-sweeps` now say so, and each one's *Done
when* includes `01-measure:03-instruction-counts-in-ci` counts unchanged
with its feature off.
