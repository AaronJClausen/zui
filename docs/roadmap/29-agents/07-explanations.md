## 29-agents:07-explanations — Why a press missed, and why a size

An agent asks why, and is answered from what the frame decided.

**Grounding** (at `46e0842`). Hit regions and their order are the core's
(SPEC.md §13.4); a gesture's arbitration is the core's (§11.4); layout's
passes size each element (§8.2). None of them keeps why it decided, and
the open question of an element asked about that has no hit region
(`docs/roadmap/decisions.md`, *Open* 1) is one case of it.

**Plan.** `explain hit <selector>`: what lies at its center and above
it, whether it is disabled, clipped, outside the window, not
interactive, or lost its press to a gesture; `explain size <selector>`:
its rule on each axis, its content's size, what its parent gave and what
grew or shrank it. Kept by the core only in builds with the agent,
measured with it off.

**Done when.**

- [ ] a button under a floating panel that captures, a disabled one and
  one clipped by its scroller are each explained as such
- [ ] a text cut short is explained by its parent's fixed width
- [ ] the instruction counts of a build without the agent do not change

**Waits for** `29-agents:03-changes-and-problems`.

**Spec.** As `29-agents:02-attach-and-outline`, §8, §11, §13.4.

**Status.** Not started.
