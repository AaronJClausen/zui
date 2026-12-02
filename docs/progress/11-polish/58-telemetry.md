## 11-polish:58-telemetry — Telemetry and the grid's balance

**Plan.** `apps/tour/STORYBOARD.md` §5.10: the model's feeds through a
`Stream`, in waves the tide and the grid make, and controls that change
the system they report on. Log Tail goes.

**Done when.** Pausing the crane shift lowers the grid's load and stalls
discharge, in a test; a burst past the stream's capacity is refused and
counted on the page.

- [x] Pausing the crane shift lowers the grid's load and stalls
  discharge, in a test.
- [x] A burst past the stream's capacity is refused and counted on the
  page.

**Waits for** `11-polish:52-port-model`, `11-polish:54-tour-shell`.

**Spec.** §14.

**Status.** Done. The Telemetry page
(`apps/tour/src/screens/telemetry.zig`) replaces Log Tail. The feed's
telemetry stream takes many producers: one task per
`port.TelemetrySource`, which the stepper hands its readings through a
mailbox of 512, started while a page reads that source
(`PortView.readingsOf`) and stopped when none does, so a feed chip
turned off stops its producer, and the Harbour map now keeps only the
weather's running. Where no task can start the stepper publishes itself.
A reading the full stream refuses is dropped and counted per source, not
kept, and the page's status line names the burst: "dropped N lines
during the AIS burst at 06:12". The page keeps a 4,096-line ring with
INFO and WARN tags, the grid controller's and the crane shift's events
among the readings, a chip per feed, a filter, follow-tail that holds
while scrolled up, each feed's lines a second as sparklines from a
`Latest` sampled 30 times a second, and the grid's load against its soft
cap in a chart. Its controls change the port: *Pause crane shift*;
*Restore reefers*, a new command, `put_reefers_first`, after which the
controller defers no reefer and sheds working cranes one at a time
instead (`Grid.shed_cranes`, events `reefer_priority_changed` and
`cranes_shed`); and the soft cap's stepper, through `set_rules`. The
breaker's rating falls from 6,500 to 5,000 kW: the most any scenario
draws in two days is 5,088 kW with no cap (Spring tides) and 4,448 kW
under the default rules, so a cap raised past the rating trips it and
the default rules never do, which a test checks. The model's checksum
for a day of Spring tides is now `0xa1428f491a57fa2d` with the grid's
new state hashed. Tests: in the model, the paused shift against a twin
(lower load, no crane moves or readings), reefers first (no deferral,
cranes shed and restored), and a trip over the rating; on the page,
pausing the shift (the load falls to the base and the reefers' draw,
discharge and the crane feed stop), a catch-up of 360 ticks refused and
counted with the notice on the page, a chip stopping its producer,
holding and *Jump to latest*, and the audit and fit in both windows. The
sokol renderer drew the first layout's seven sparklines inside a
scrolling panel with 5,085 layer overflows in the native cycle, so the
rates sit in a strip above the log, outside any scroll. Measured: the
tour's `test` passes, 118 tests, in Debug, ReleaseFast and ReleaseSafe,
and `check` natively and for `x86_64-windows`; the terminal's
`--dump --every-screen` cuts no text short; the raylib cycle drew 600
frames and the native one 300, each with 0 layer overflows, 0 glyph
atlas overflows and `diagnostics ok: true`; and the web host's `check`,
`test-demo` (Debug and ReleaseSafe) and `test-site` pass, the last
starting Telemetry's producers from the command palette and finishing
them on Inspections.
