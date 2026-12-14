## 16-defects:71-shared-test-helpers — Suites and test files share their helpers

The Linux conformance suites, the widget tests and core's tests copy
their helpers, one copy of `auditGlance` prints more than the others,
the CPU renderer's test window repeats its Wayland bindings, and the
tour's schedule copies the dashboard's clock.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
findings 10, 11 and 12: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's findings 10, 11 and 12.

**Plan.** Items 21 to 25 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, in their
order, each a commit.

**Done when.**

- [ ] the helpers live in `zui_testing` and
  `core/src/tests/support.zig`, the seven `auditGlance` copies print
  alike, and the copies are gone
- [ ] the documents of the plan's table are checked against what landed
- [ ] `test-unit-1` and `test-unit-2` pass in `core/`, and `test` in
  `hosts/native/`, `renderers/cpu/` and `apps/tour/`

**Waits for** `16-defects:65-widget-shared-rules`,
`16-defects:69-linux-wait-loop`.

**Spec.** §19.

**Status.** Done 2026-12-14, plan items 21 to 25 of
`SEAM-PLAN-2026-12-13-a61d5d3a.md`. `test-unit-1` and `test-unit-2` pass
in `core/`, and `test` in `hosts/native/`, `renderers/cpu/` and
`apps/tour/`. Opened 2026-12-13. Plan item 24 is built: the schedule
screen uses `dashboard.Clock`. Plan item 22 is built: the CPU renderer
exports its `wayland` and `library` bindings, and its Linux test window
keeps only the display calls and the compositor and surface interfaces
the renderer does not load. Plan item 23 is built:
`zui_testing.frame_queries` holds `nodeOf`, `textCommand`,
`rectangleColorAt`, `rectanglesOf`, `waitFor` and `mouse`; the seven
`auditGlance` copies print alike; `fixedLayout`, `fixedSizing` and
`fixedColumn` are in `support.zig`; the loop suite shares the host
suite's waits and poll check. Plan item 21 is built: `PolledRecord`
gains `typedText`, `reportedEnvironment` and `systemMaterialOf`, and
`harness.zig` holds `secondsWaitedFor`, `instantBefore` and
`titleBarRegions` for the hosts' suites. Plan item 25 is done: of the
removed and renamed terms, `testCardHeadless`, `joinedIfItCanBeNamed`,
`linuxPresentCpus` and `text_without_fingerprint` appear only in
records; `CoreOptions` is core's helper, its aliases and the template's
own copy; `reserveTable` survives only as the backends' `reserveTables`,
`testCardModule` only as local build helpers on draw's modules,
`checkFontSystem` as `zui_app`'s, and `card_drawing` belongs to
`16-defects:59-shared-card-drawing`; every living passage of the plan's
table matches the code.
