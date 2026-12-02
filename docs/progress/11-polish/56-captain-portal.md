## 11-polish:56-captain-portal — The captain portal

**Plan.** `apps/tour/STORYBOARD.md` §5.8 and §5.9, behind the role
switch on every host: *Request a berth* and *Voyage plan*, whose
submissions reach the harbourmaster's Schedule. Cabin Booking and Voyage
go.

**Done when.** A `Driver` test submits a request as the captain, finds
it in *Requested* as the harbourmaster, confirms it, and sees the
confirmation back in the portal.

**Waits for** `11-polish:55-schedule-and-harbour`.

**Spec.** §19.2.1.

**Status.** Done. The captain portal is
`apps/tour/src/screens/captain_portal.zig`: *Request a berth* (vessel,
arrival date and time with the nearest tide window from
`snapshot.nextTideWindow`, cargo, pilot, tugs held to `minimumTugsAt`
with the reason, fresh water, shore power, dangerous goods with a drop
zone for their manifest, contact, notes as a `textField` since zui has
no `textArea`, the tariff with its link; *Submit* only when valid; *Save
draft*; *My requests* following each request to "Berth N confirmed,
HH:MM" with a tide chart) and *Voyage plan* (route, a calendar range for
the passage, planned speed, progress from the model with a progress bar,
*Report a delay* saying whether she keeps her tide window, planned
against sailed speed in a chart, and the operator's line color for the
Harbour map). The rail follows the role, a strip under the title bar
shows the captain's role with a way back, and the bell counts requests
filed since the harbourmaster last opened it. Cabin Booking and Voyage
are gone. Tour tests rose to 67 (79 with the port's) in all three modes:
a request filed as the captain by pointer and keyboard is confirmed in
the Schedule's *Requested* and shows as confirmed in the portal, in
pixels and cells; validation; drafts; kept and lost tide windows after a
delay; the port keeps running across switches and the bell counts; both
pages fit, declare within limits and audit clean in light and dark.
Raylib cycle: `diagnostics ok: true`. Idle in 10 s: Request a berth 6
frames and 49.7 ms of CPU, Voyage plan 25 frames and 133.7 ms, about 19
of them the progress bar's first ease. The native cycle still panics at
frame 150 on Manifest's `overflow_while_shrinkable`, as before.
