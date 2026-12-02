## 30-assist:06-retention — Keeping the journal for days

The journal outlives the run that made it, for the retention the
application sets.

**Grounding** (at `46e0842`). No host service keeps data between runs
(`core/src/services.zig:12`).

**Plan.** A storage service: a file in the application's data directory
on native hosts, IndexedDB on the web; the journal written there by run,
expired by the retention, and bounded as the spec says.

**Done when.**

- [ ] a run journaled, the application closed and opened again with the
  clock seven days on, is taken back; at the retention's end it is gone
  and the history says so
- [ ] a journal at its size drops its oldest run and reports it

**Waits for** `30-assist:05-journal`.

**Spec.** §19.15.8, §16.3's `zuiStorage`.

**Status.** Not started.
