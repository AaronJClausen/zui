# 13-later: Later

Only with a measured win or a demonstrated need. None of it is in the
queue.

## Items

| Item | Status |
|---|---|
| `13-later:01-simd-candidates` SIMD candidates | not planned |
| `13-later:02-dedicated-benchmark-machine` A dedicated benchmark machine | not planned |
| `13-later:03-inspector-over-the-wire` The inspector over the wire | not planned |
| `13-later:04-bounded-strings` Limits proved from the strings an application can make | not planned |

Ideas without an item yet:

- **Docking and tear-off panels,** once `10-reach:05-many-windows` has
  more than one window.
- **A grid layout,** if wrap is not enough.
- **Layout islands** (SPEC.md §8.5), with a benchmark above roughly 10k
  elements.
- **Static subtrees:** pre-recorded element records copied in with one
  `@memcpy` and laid out normally.

---

## 13-later:01-simd-candidates — SIMD candidates

Each measured by `01-measure:03-instruction-counts-in-ci` and
`01-measure:01-bench-compare` before it ships.

## 13-later:02-dedicated-benchmark-machine — A dedicated benchmark machine

A self-hosted, bare-metal CI runner set up as
`01-measure:05-pinned-runs` describes, the only way wall-clock times
could gate CI. Until then CI reports times and gates on instruction
counts. A decision for when the hardware exists.

## 13-later:03-inspector-over-the-wire — The inspector over the wire

`zui_debug`'s inspector runs in the application's process; a frame on
the wire carries no elements for it (`core/zui_debug/`,
`core/zui_wire/`), where SPEC.md §19.7 has it run in another process.
Entered by `15-charter:02-enter-the-roadmap` from ARCHITECTURE.md §7,
where it was not yet queued. Built only with a demonstrated need: the
inspector already opens in-process on every target, and D-13 (*One way
to run in a browser*) leaves the wire a test and a path between two
native processes, not the browser's way to run. If it is taken, the
elements it needs are sent as a message of their own, so a frame that
does not ask for them carries nothing more.

## 13-later:04-bounded-strings — Limits proved from the strings an application can make

The owner's idea of 2026-11-27, and the last item if it is ever taken:
size an application's limits from what its strings can provably grow to,
rather than by guessing.

**Grounding** (at `9647de6`). Every limit is a comptime constant of
`Config.Limits` (SPEC.md §4), `max_text_bytes` among them, and its
memory is reserved at `init`; a frame touches only what it uses (SPEC.md
§5), so an unused reservation costs address space on a desktop, and real
memory only where the reservation is a static buffer, as on
`wasm32-freestanding` and embedded targets. Text that comes from files,
the network or the user's typing has no bound a program can prove.

**Plan.** Two parts, each useful alone.
`zui.fmt.bounded(fmt, .{ T... })` gives a buffer whose size is the
longest its format can produce from its argument types (a `u16` at most
5 digits, a float in a fixed format at most its width), worked out at
comptime, so formatting never cuts; with `27-locale`'s catalogs, each
message's longest result across its languages is known the same way.
Then the high-water marks `26-profile:05-analyzer` records give each
limit's peak in real runs, and a report sets the proven bounds beside
the measured peaks for each limit, with a suggested value and the
headroom it leaves.

**Done when.** A test application's suggested limits hold its every
frame in a scripted run with nothing reported in `Diagnostics`, and
`required_bytes` at the suggested limits is reported against the
defaults.

**Waits for** `26-profile:05-analyzer`,
`27-locale:03-plurals-and-formatting`.

**Spec.** §4, §5, §17.2.

---

## Not taken from Clay

Deliberate, and each a reason to choose zui:

- a global current context;
- `void*` payloads and callbacks in the hot path;
- 32-bit ids;
- limits set at run time. zui's are comptime so that `required_bytes` is
  exact and `initBuffer` works with a static buffer.
