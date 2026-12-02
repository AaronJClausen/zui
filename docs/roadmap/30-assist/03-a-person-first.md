## 30-assist:03-a-person-first — Confirmations an agent cannot reach, and interrupts

What only a person may answer is out of an agent's reach, and a person
can stop an agent at any moment.

**Grounding** (at `46e0842`). Floating layers and their hit regions
(SPEC.md §8.4, §13.4).

**Plan.** The confirmation layer: drawn above the application, left out
of every view an agent has, and taking input only of the host's origin;
an indicator while an agent works, with pause and stop; the stop key;
any input of the user's pausing the run until the user resumes it.

**Done when.**

- [ ] every input an agent can send, at every position, leaves a
  confirmation unanswered
- [ ] a run is paused by each of the stop key, the indicator and a click
  of the user's, within one frame

**Waits for** `30-assist:02-grants`.

**Spec.** §19.15.4, §8.4, §16.3's `zuiActivity`.

**Status.** Not started.
