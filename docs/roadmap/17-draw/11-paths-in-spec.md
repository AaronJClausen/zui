## 17-draw:11-paths-in-spec — Paths and their mathematics, in the spec

SPEC.md defines what `17-draw:10-vector-research` recommends: the
commands and primitives for paths, their coverage, their API, their
limits and their budgets.

**Grounding.** `17-draw:10-vector-research`'s report.

**Plan.** As `17-draw:01-primitives-in-spec` did for rectangles: the
path commands and what each lowers to (§13.1, §13.3); the primitives and
the coverage of each as code, with its tolerance (§13.6.2, §13.6.4); the
API in the declaration; `Config`'s limits and what happens past them;
budgets proposed for the owner in §20.2.

**Done when.**

- [ ] SPEC.md states each, and the owner has approved the budgets
- [ ] every new public API is exercised in `core/tests/instantiate.zig`,
  and each configuration mistake's message pinned by a compile-error
  case, as stubs where the code is not yet written

**Waits for** `17-draw:10-vector-research`.

**Spec.** §13.1, §13.3, §13.6, §17.2, §20.2.

**Status.** Not started.
