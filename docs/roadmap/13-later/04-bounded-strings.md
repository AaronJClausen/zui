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
