## 31-compute:09-sample — The compute sample

A sample a game would start from: a simulation on the program's queues,
zui drawn into its frame, and both a stream and a source fed by the
simulation.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `examples/samples/compute/`: a device the sample makes, with a
compute queue of its own; a simulation written to a stream's texture and
drawn in a zui element; a result read back on the CPU and published into
a source the UI shows; zui's UI recorded into the sample's frame; the
frame's budget shown. It uses only the public API, as a user would.

**Done when.**

- [ ] the stage's *Done when* holds on Windows and on Linux

**Waits for** `31-compute:04-frame-budget`, `31-compute:05-record-into`,
`31-compute:06-compute-streams`, `31-compute:07-threads`,
`31-compute:08-adopted-loss`, `11-polish:10-samples`.

**Spec.** §16.8, §16.9, §19.5.

**Status.** Not started.
