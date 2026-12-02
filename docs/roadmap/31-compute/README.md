# 31-compute: Sharing the GPU with a program's compute

Stage 31 of SPEC.md §21, added at the owner's request of 2026-12-01: zui
as a good tenant on a GPU it shares with a program's own work, such as a
game whose simulations a compute library (the owner's `loom`) places
across every device of the machine. zui draws on a device the program
made, never waits on work that is not its own, says how long its own
work took and how much memory it holds, gives the program each frame's
budget, can draw into the program's frame rather than present its own,
and shows what the program's compute wrote without a copy.

**Done when:** a sample runs a simulation on the program's queues of a
device zui adopted, with zui's UI drawn into the program's frame and a
stream written by a compute kernel, on Direct3D 12 and on Vulkan; the
simulation's queue is never waited on by zui before `zuiStop`; and each
frame's budget reports zui's own CPU and GPU time.

**Status.** In progress: sharing the GPU is in the spec, SPEC.md §16.10
(`31-compute:01-in-spec`); no code is built.

The Direct3D 12 and Vulkan backends (`18-gpu:03-direct3d`,
`18-gpu:06-vulkan`) are not yet written. `31-compute:01-in-spec` goes
ahead of them in the queue, at the owner's request, so they are built to
adopt a device and to wait only on their own fences from the start,
rather than changed to afterwards.

## Items

| Item | Status |
|---|---|
| `31-compute:02-adopt-a-device` A device the program made | not started |
| `31-compute:03-gpu-timing` zui's GPU time | not started |
| `31-compute:04-frame-budget` Each frame's budget | not started |
| `31-compute:05-record-into` Drawing into the program's frame | not started |
| `31-compute:06-compute-streams` Streams a compute kernel writes | not started |
| `31-compute:07-threads` The threads zui runs on | not started |
| `31-compute:08-adopted-loss` Losing a device zui adopted | not started |
| `31-compute:09-sample` The compute sample | not started |
