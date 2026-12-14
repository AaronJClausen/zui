## 16-defects:47-diagnostics-check-duplicates — `Diagnostics.check` fails on a duplicate id

A release build's frame with a duplicate id passes `check()` while
`ok()` reports it.

**Grounding** (at `170ade69`, from the comment audit of `core/src`: read
in the code, not reproduced).

- `Diagnostics.ok` (`core/src/context.zig:191`) is false when
  `duplicate_ids` is not zero.
- `Diagnostics.check` (`core/src/context.zig:201`) fails on a limit, a
  refused publish, unordered contexts and an unbalanced tree, but not on
  `duplicate_ids`. Its error set,
  `error{ CapacityExceeded, UnbalancedTree }`, has no error for it.
- `registerId` (`core/src/context.zig:2257`) panics on a duplicate with
  runtime safety, and otherwise counts it (`:2270`), so the gap shows
  only in ReleaseFast and ReleaseSmall.
- "release builds count duplicate ids" (`core/src/tests/memory.zig:384`)
  checks the count, not `check()`.
- SPEC.md §17.1 lists a duplicate id as "reported" in release builds;
  §6.5 says an application that wants an error writes
  `try frame.diagnostics.check()`.

**Plan.** First a failing test beside "release builds count duplicate
ids": a frame with a duplicate id, where `check()` returns an error.
Then decide, from SPEC.md or by asking the owner, whether a duplicate is
`error.CapacityExceeded`, `error.UnbalancedTree` or a new
`error.DuplicateId`; a new error widens the public error set, so SPEC.md
and the callers of `check()` in `gpu/`, `renderers/` and `hosts/web/`
change with it. Make `check()` and `ok()` agree on every field.

**Done when.**

- [ ] the new test failed before the fix and passes after it, in
  ReleaseFast
- [ ] `check()` fails exactly when `ok()` is false, and SPEC.md says so

**Waits for** nothing.

**Spec.** §6.5, §17.1, §17.2.

**Status.** Done: `Diagnostics.check()` returns a new
`error.DuplicateId` for a duplicate id, so it fails exactly when `ok()`
is false; the ReleaseFast test failed before the fix and passes after,
and a new test in `core/src/tests/memory.zig` pins `check()` against
`ok()` for every field. SPEC.md §6.5 and §17.1 say so.
