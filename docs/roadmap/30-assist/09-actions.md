## 30-assist:09-actions — Actions an application offers

A developer offers tasks an agent does for the user, each run as a plan
the user approves.

**Grounding** (at `46e0842`). The application's declarations, as
`29-agents:08-probes` adds them.

**Plan.** Scripted actions, plans of the developer's, run on the user's
approval; drafted actions, a prompt and a model making a plan, then the
same approval.

**Done when.**

- [ ] the sample offers one of each, and each runs only after its plan
  is approved

**Waits for** `30-assist:04-plans`, `30-assist:08-models`,
`29-agents:08-probes`.

**Spec.** §19.15.6, §19.14.13.

**Status.** Not started.
