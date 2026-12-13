## 16-defects:62-windows-watched-names — The Windows file watch reports only UTF-8 names

Windows passes a lone surrogate through as WTF-8, which `zui.FileChange`
forbids; Linux reports such a name as `.rescan`.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
finding 2: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's finding 2.

**Plan.** Item 02 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, as one commit
or more.

**Done when.**

- [ ] `hosts/native/shared/watched_name.zig` holds the rule, and both
  file watches call it
- [ ] `zig build test` passes in `hosts/native/`, and on Windows its
  file-watch test of a lone surrogate

**Waits for** nothing.

**Spec.** §16.4.

**Status.** Built in the orchestrated run of 2026-12-13:
`hosts/native/shared/watched_name.zig` holds the rule
(`joinedPathIfNameable`), both file watches call it, and Windows
converts strictly from UTF-16, a lone surrogate a `.rescan`;
`zig build check` passes in `hosts/native/` for Windows. Waiting on
Windows: its file-watch test of a lone surrogate runs only there.
