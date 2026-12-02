## 30-assist:05-journal — The journal: undoing a run and taking a piece back

A run is undone whole, or any piece of the state from before it is taken
back alone.

**Grounding** (at `d2cd78e`). `zui_reflect` is the inspector: it reads a
struct's fields at comptime to draw editors through `zui_widgets`
(`core/zui_reflect/zui_reflect.zig:70`), and writes no bytes. `zui_wire`
writes a value by position (`core/zui_wire/zui_wire.zig:688`), so a run
taken by an earlier build would not restore into a type whose fields
changed. Neither takes a domain by name.

**Plan.** The journal contract's check, with its compile errors; plain
data written as a schema once and positional values, restored by name; a
domain's state taken before a run's first step that changes it, and
after its last; undoing a run; taking back one domain or one item by
key; compensating actions run in reverse; all in memory fixed at `init`.

**Done when.**

- [x] a run that changed three items is undone whole, and in another
  session only one of them is taken back while the others keep the run's
  values
- [x] a domain of a pointer without `zuiSnapshot` is a compile error
  pinned by a case
- [ ] an irreversible action is never part of a grant, and its step asks
  on every run

**Waits for** `30-assist:01-assist-in-spec`.

**Spec.** §19.15.7, §19.15.8's format, §19.15.13, §19.15.14.

**Status.** Done but for the grant half of its third fact, which
`30-assist:02-grants` checks. `zui_assist.Journal(App, config)` in
`core/zui_assist/journal.zig`, the contract's check and the snapshot
pair in `snapshot.zig`, and plain data in `plain_data.zig`, which
`zui_assist` writes itself, by the owner's decision of 2026-12-01: its
schema once at the head of a domain's whole part, then values without
names, fixed-width and little-endian, read back through tables resolved
by name once and checked whole before any value is read, so a type that
gained and lost fields restores what it still has and reports the rest.
A run is kept in §19.15.8's format, which this item settled: a `DOMB`
and a `DOMA` section per domain, a `STEP` section per step carrying a
compensated step's inverse and parameters, `RUN` with whether the run
can be undone and what it ran, `BACK` after `END`. `zui_assist`'s tests
went from 26 to 47, in shard 1 and on `x86-linux`: the three-items run
undone whole, and in another session, a second `Journal` opening the
same bytes storage would keep, one item taken back while the others keep
the run's values; added and removed rows; a domain of its own pair taken
back by key; a plain domain of one item; an item changed since the run,
listed with its three values and taken back only when confirmed; an item
taken back once not taken back again, across a reopening; inverses
called newest first, before the domains, once; irreversible steps
listed, never undone, and `needsConfirmation` true for them on every
run; the taking back journaled as the person's run and undone in turn;
steps past `max_run_steps` and a domain past `run_bytes` kept and
reported; a run of an earlier build's type. 14 compile-error cases
`assist_journal_*`, `assist_run_bytes`, `assist_max_run_steps`,
`assist_max_run_items` and `assist_max_schema_entries`. Left for others:
no runner calls `touch` and `recordStep` (`30-assist:04-plans`,
`30-assist:09-actions`, which also make inverses actions instead of the
`Compensator` the caller hands `takeBack`); the journal's capacities are
`JournalConfig`'s until `Config` exists (`30-assist:02-grants`), which
also checks that an irreversible action is never part of a grant; the
messages of §19.15.14 that need areas or actions come with
`30-assist:02-grants` and `30-assist:09-actions`; storage,
`30-assist:06-retention`; the history, `30-assist:07-history`.
