## 11-polish:62-port-model-gaps — Damage claims, reefer set points and the yard's flows in the port model

What Inspections, Manifests and Cargo flow show comes from the port
model rather than from the page.

**Grounding** (at `56ece10`). The port model (`apps/tour/src/port/`) has
no event for a damage claim, so a *Damage* verdict in Inspections stays
on that page and never reaches the vessel's History; no command for a
reefer's set point, so Manifests keeps it as page state; and no yard,
gate or rail flows, so Cargo flow derives the yard-to-gate (70%) and
yard-to-rail split and the gate's 06:00–22:00 hours from the cranes'
rates.

**Plan.** In the model, deterministic in integers and importing only
`std`: a damage-claim event, a set-point command that reefer telemetry
(`11-polish:58-telemetry`) can read, and the yard's flows to the gate
and the rail with the gate's hours; then the three pages read them.

**Done when.**

- [x] the model's tests cover each, and its checksum over a scenario
  stays deterministic
- [x] a *Damage* verdict shows in the vessel's History; a set point
  changed in Manifests reaches the model; Cargo flow's yard, gate and
  rail edges come from the snapshot

**Waits for** `11-polish:57-operations-pages`.

**Spec.** §14.

**Status.** Done. Three things the pages invented are the port model's.
A *Damage* verdict in Inspections sends a new command,
`raise_damage_claim` (the vessel's serial, 0 for a box by road, and the
box's line of her manifest), refused for a vessel not in the port's
care; the model counts it (`damage_claims`) and emits
`damage_claim_raised`, which the vessel's History in Vessels lists with
the box's ISO 6346 id. Manifests keeps no set points of its own: a
reefer box plugs into one of the yard's four reefer stacks, and its
papers show that stack's set point from the snapshot and send a change
as `set_reefer_set_point`, bounded to −30.0 to 20.0 °C
(`reefer_set_point_lowest_decidegrees` and
`reefer_set_point_highest_decidegrees`, which the property grid's slider
also takes) and refused out of range (`set_point_out_of_range`) or for
no stack (`no_such_reefer_stack`); the grid's controller cycles the
stack around it, a reefer reading reports it, and
`reefer_set_point_changed` (a `SetPointChange` packed in its value) is a
line of Telemetry's reefer feed. The page shows the value it sent until
the snapshot has it. The yard is the model's: five parts, the four
blocks the cranes fill in pairs (`yardBlockOfCrane`) and the reefer rows
a reefer ship's boxes go to, each counting its boxes and what it sent to
the gate and the rail; trucks take a box a minute from each part while
the gate is open, trains a box each 150 s from each block at any hour,
and the gate's hours are a rule (`Rules.gate_opens_at` and
`gate_closes_at`, 06:00 and 22:00), with `gate_changed` as it opens and
shuts. The snapshot carries the yard, and Cargo flow's yard-to-gate,
yard-to-rail and reefer-to-gate edges, its road and rail readouts and
the gate's state come from those counts, as rates over its half-hour
history, and from the rules; the 70% split and the page's 06:00–22:00
are gone, and a selected yard block, the reefer stack or the gate says
what it holds or its hours. Each is hashed into the checksum; a day of
Spring tides is now `0xb8a49b3fdabb3698`, re-derived from a run and the
same in Debug, ReleaseFast and ReleaseSafe. Tests: in the model, the
claims (hers, one by road, one refused), a set point the controller
holds the stack to and three refused, and a day of the yard (every
discharged box accounted for, none by road while the gate is shut, rail
at night, the gate's two changes at 06:00 and 22:00, and a rule that
shuts it); the determinism run gives both new commands. On the pages: a
held box judged *Damage* in Inspections shows in her History; a set
point moved in a reefer's papers reads back from the snapshot; Cargo
flow's yard edges are labelled while the gate is open, and its gate
edges empty, with *Out by road (gate shut)*, once a rule shuts it. The
snapshot's yard is an array of `YardPart` and the yard's progress stays
in the model, because `zui_wire`'s payload check walks every delivered
type's fields under Zig's default 1,000 backwards branches: the tour's
deliveries now sit exactly at it, so one more field anywhere in the
snapshot fails `hosts/web`'s `check` (`demo-stream`, `replay-input`).
Measured: the tour's `test` passes, 124 tests, in Debug, ReleaseFast and
ReleaseSafe, and `check` natively and for `x86_64-windows`; the
terminal's `--every-screen` cuts nothing short; the raylib cycle (600
frames) and the native one (300) print 0 layer overflows, 0 glyph atlas
overflows, diagnostics ok: true; `hosts/web`'s `check` and `test-demo`
in Debug and ReleaseSafe pass.
