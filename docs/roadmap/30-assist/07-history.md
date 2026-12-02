## 30-assist:07-history — The user's history of agent work

The user sees every run and what it changed, and takes back what they
pick.

**Grounding** (at `46e0842`). `zui_widgets_data` holds the table, the
tree and the property grid (ARCHITECTURE.md §6).

**Plan.** A component listing runs, each with its plan, its steps, what
it changed by domain and item, and buttons to undo it or take back what
the user picks; open from the indicator.

**Done when.**

- [ ] the sample's history shows each run's changes and takes back what
  is picked, and passes `zui_design.audit` in every design

**Waits for** `30-assist:06-retention`.

**Spec.** §19.15.8's history, §19.2.1.

**Status.** Not started.
