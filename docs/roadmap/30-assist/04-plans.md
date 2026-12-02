## 30-assist:04-plans — Plans, approved and run as scripts

A plan the user approved runs exactly as it was shown, or stops.

**Grounding** (at `46e0842`). `29-agents:06-scripts` runs a script with
no decision left in it; a replay is exact (SPEC.md §6.8).

**Plan.** A plan built from steps and preconditions; its page in the
confirmation layer, each step in words with its reversibility; the hash
the approval binds; the run, halting as the spec says, and its outcome
written to the journal.

**Done when.**

- [ ] a plan approved and run produces the same commands as its script
  run headlessly
- [ ] a plan changed by one byte after it was shown is refused
- [ ] a precondition that no longer holds halts the plan at its step and
  offers to undo the steps before it

**Waits for** `30-assist:03-a-person-first`, `29-agents:06-scripts`.

**Spec.** §19.15.5, §19.14.9.

**Status.** Not started.
