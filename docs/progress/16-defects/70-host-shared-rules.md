## 16-defects:70-host-shared-rules — The hosts count visibility and keep chrome regions by one rule

Three hosts count application visibility, and the Linux and Windows
hosts keep title-bar regions, by the same rules in their own code.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
findings 8 and 9: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's findings 8 and 9.

**Plan.** Item 20 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, as one commit
or more.

**Done when.**

- [x] `hosts/native/shared/` holds both rules, with tests
- [x] `zig build test` passes in `hosts/native/`, and on Windows

**Waits for** `16-defects:69-linux-wait-loop`.

**Spec.** §16.4.

**Status.** Done. Opened 2026-12-13. Plan item 20 is built:
`ApplicationVisibility.Windows.count` counts every host's windows by its
own "seen" predicate, and `shared/chrome_regions.zig` holds the capacity
with drops counted, the last region on top and `windowManagerKind`,
which both `ChromeSnapshot`s and the Windows hit test use. Both rules'
tests pass on Windows: on 2026-12-22, on Windows 11, `zig build test` in
`hosts/native/` passes in Debug and ReleaseSafe, 187 of 188 tests; the
one skipped is the shown-window pacing check, which passes with
`ZUI_HOST_TEST_SHOWN_WINDOW=1`.
