## 11-polish:57-operations-pages — Dashboard, vessels, manifests, inspections and cargo flow

**Plan.** `apps/tour/STORYBOARD.md` §5.1 and §5.4 to §5.7, each on the
model. Harbor, Harbor X-ray, Manifest, Photo Culling and Bridge go.

**Done when.** Releasing a vessel's containers for discharge moves its
Schedule card's progress; a customs hold cleared in Inspections lets it
depart; each in a `Driver` test.

**Waits for** `11-polish:55-schedule-and-harbour`.

**Spec.** §14, §19.2.1, §19.2.2.

**Status.** Done. Half 1 (330ec06): the Dashboard (§5.1) is the first
page of Operations and the tour opens on it. It reads only `shell.port`:
KPI cards with readouts and six-hour sparklines kept from snapshots,
*Needs you* (forecast wind banner, waiting requests to the Schedule, the
furthest-behind vessel to Vessels), the tide today with a 13 m draft's
windows from `nextTideWindow`, the berths (a row opens her on the
Harbour map through `HarbourMap.showVessel`), an activity feed declared
as a virtual list that keeps events from other pages, and *Export shift
report* as a `Task` with a `progressBar`. Vessels (§5.4) is the
12,400-vessel regional register made row by row, with the model's
vessels and their Δ against the booked ETA, in a sortable, resizable,
multi-select `table` with search and filter chips, and a vessel's page
with Voyage, Ship link (Bridge's log and a fuel chart), Papers
(`KeyedLoads` behind skeletons) and History. Harbor and Harbor X-ray are
retired with their sources. Tour tests went from 79 to 93.
`--measure-idle` on the Dashboard: 6 frames, 0.77% of a core over 10 s;
headlessly it declares at most 3 frames a port minute. *Copy* and
*Export* only toast, because the tour has no path to the host's
clipboard and file dialogs yet (a follow-up through `zuiLoader` and
`ServicesOf(Host)`); `zui_widgets_views.sparkline`'s flat span of 1e-6
is lost in f32 above about 8 and makes NaN geometry, worked around with
`.baseline = 0`, and needs an item of its own. Half 2 (8b1c428):
Manifests, Inspections and Cargo flow, in the Cargo section, retiring
Manifest, Photo Culling and Bridge. Manifests shows each vessel in port
in a holds tree, her containers in a virtual table at a thousand lines a
crane move (1.1 million rows for the Aster Meridian) with ISO 6346 check
digits, a property grid and a status bar of readouts. *Release for
discharge* submits `release_for_discharge`; *Customs hold* submits
`customs_hold` and records the boxes in a customs ledger, a `Latest`
source both pages publish; a `.csv` dropped on Import is parsed in a
`Task` with progress. Inspections shows 4,980 gate captures and the held
boxes in a virtual grid decoded through `KeyedLoads`, with C/D/H, bins,
Ctrl+Z and a loupe; *Clear* submits `clear_customs_hold`. Cargo flow
draws the terminal as a `nodeGraph` with flow-thick, labelled edges and
amber jams, and dragging a crane onto a berth submits `assign_crane`.
Tested: a release moves the vessel's Schedule card (pixels and cells); a
hold set in Manifests keeps her *Working* until Inspections clears it,
then she departs. Tour tests 93 → 108 in all three modes; raylib and
native cycles 0 layer overflows, diagnostics ok; raylib idle 0.785% of a
core. Left for later items: damage claims stay on Inspections (no model
event reaches the vessel's History); a reefer's set point is page state
(no model command); Import does not read the file's contents; yard, gate
and rail flows are derived from the cranes' rates. Found in code this
item did not write: a scrolling element passes its whole content height
up as its preferred size, so a table of about 800,000 rows trips
`overflow_while_shrinkable` (Manifests caps the table's height); a
selected `nodeGraph` node's port labels fail the contrast audit in light
mode (Lc 70.5).
