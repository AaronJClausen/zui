# The profile viewer

`zui_profile_viewer` shows a run `zui_profile` recorded: the trace and
the `report.json` `zui-profile report` wrote from it (SPEC.md §19.12).

```zig
const Viewer = zui_profile_viewer.App(.{ .Host = zui_host.Host, .Renderer = zui_gpu_renderer.Default, .Text = zui_truetype.Text, .renderer_name = "gpu" });
```

is an application `zui_app` runs, on any host, renderer and font system.
It imports none of them, reads no file and compiles for
`wasm32-freestanding`: a target reads the trace and the report and hands
their bytes to `initWith`, which builds the whole model in memory
allocated there, and frees neither; the viewer allocates nothing after.
Its `init` alone fails with `error.NoTrace`.

```zig
try app.viewer.initWith(Viewer.startOf(start), .{ .trace = trace_bytes, .report = report_bytes, .trace_name = "harbor.trace" }, options);
```

A report of another schema than 2 is refused with `error.UnknownSchema`,
and a trace `zui_profile.format` cannot read with the error it gives.

## What it shows

| Screen | Shows |
|---|---|
| **Findings** | the report's findings, ranked, each with its cost, the frames it spoiled and its source location; the location opens in the system's handler for `file://` where the host has `open_url`, and a frame opens the frame |
| **Timeline** | each thread a track: zones nested as a flame chart, its I/O and its waits below them, and marks on the run's track, with frames that missed the display frame as ranges on it; zoom in and out, and step frame by frame |
| **Frame** | what `zui-profile query --explain-frame` says of one frame: every zone, I/O and wait in it, in order, with the call site the report names for each wait |
| **Frame times** | the frames' work as a histogram against the display frame, its median and percentiles, and each frame's work over the run |
| **Zones** | the report's zones with their median, 95th percentile and slowest, sortable by calls, total time, self time or cache misses per thousand instructions |
| **Functions** | the sampled functions with their source, sortable by samples, share, own share or calls |
| **Limits** | each capacity's high-water mark against what it allows, the collector's included |

The timeline draws at most 1500 boxes at once and says how many are too
narrow to see; the frame times plot at most 600 frames, each point the
slowest of the frames it stands for.

## Its options

`Options.parse` reads a target's arguments: `<trace> [<report.json>]`,
`--screen <name>` to start on a screen, `--frames <n>` to close after
`n` frames, and `--visit-every-screen <n>` to show each screen for `n`
frames and close, which the native host's `smoke` runs. `runWasClean`
says whether every frame of such a run was declared without diagnostics.

## Building it

`zig build test` here runs its headless tests on a trace of the injected
fixture checked in as `tests/fixture.trace` with its report, and
`zig build check` compiles them for this machine and
`wasm32-freestanding`. The fixture is a thirty-frame run of
`profile/tests/injected.zig` with a blocking read on the UI thread every
tenth frame, and its `report.json` as `zui-profile report` wrote it,
with paths made relative to the repository. The native target is
`zig build profile-viewer` in
[hosts/native/](../../hosts/native/README.md), and
`zui-profile view <trace>` writes the reports and starts it.
