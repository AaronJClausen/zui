## 16-defects:16-wire-payload-check-quota — The wire's payload check takes a source of any size

An application's source of a large struct, such as the tour's port
snapshot, compiles over the wire as a small one does.

**Grounding** (at `6a5eb6e`, confirmed at `c63c895`). `zui_wire` checks
every delivered type for pointers in one compile-time pass,
`checkPayloads` and `pointerIn` (`core/zui_wire/zui_wire.zig:621`,
`:649`), under Zig's default limit of 1,000 branches, counted against
the function that names `Encoder(Ui)` or `Decoder(Ui)`. The tour's
`Snapshot` is at that limit: `11-polish:62-port-model-gaps` kept its
yard to a flat `[5]YardPart` to fit, and one more field fails
`hosts/web`'s `check` and `test-demo`, first in `demo-stream` and
`replay-input`.

**Plan.** Give the check a branch quota that grows with the fields it
walks, with `@setEvalBranchQuota`, or walk each type once through a
memo; then a test with a source of a struct of a few hundred fields.

**Done when.**

- [x] a `zui_wire` test delivers a source of a struct of 300 fields
- [x] the tour's `Snapshot` can gain fields without failing
  `hosts/web`'s `check`

**Waits for** nothing.

**Spec.** §15.

**Status.** Done. Each type is searched for a pointer once, in a
declaration of its own, `PointerSearch(T).first_pointer`, which Zig
analyses under a branch limit of its own; the search of a type's fields
raises that limit by ten branches a field, and so do the encoding and
decoding of a struct's fields. So the cost no longer adds up in the
function that names the encoder, and a source of any width compiles. The
check's three compile errors keep their messages
(`zig build test-compile-errors` passes). The test "a source of a struct
of 300 fields round-trips" delivers a `Latest` of a generated struct of
300 fields, of four types, and a null, and passes in Debug, ReleaseFast
and ReleaseSafe; at 2,000 fields, tried once and not kept, the wire
compiled and only the test's own comparison reached the limit. The
tour's `Snapshot` with one more field, tried and not committed, passes
`hosts/web`'s `check`, and fails it without the change in `demo-stream`,
"evaluation exceeded 1000 backwards branches". Found on 2026-11-29 by
`11-polish:62-port-model-gaps`.
