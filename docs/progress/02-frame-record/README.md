# 02-frame-record: The frame record

Stage 2 of SPEC.md §21, the breaking change, made once:
`Context(config)` with the text contract; `FrameRecord` with `now`,
scale and zoom; input as events with the pointer table; the environment;
`endFrame` that always returns a frame; `NextFrame`; sources in the
core, `Status`, `Waker`; `zui_async`; `MeasureKey` with letter spacing;
`TaskPool` deleted.

**Done when:** the interaction, widget and testing suites pass on
events; a click inside one frame is kept; the demo's thumbnail grid runs
on `KeyedLoads` with no UI-thread wait and idles at 0% CPU; 100 loads
between two frames cause one wake.

**Status.** Done. `02-frame-record:01-async-audit` and
`02-frame-record:02-completions-at-begin-frame` landed in release 0.6
and shaped the sources. What remains of an item here waits for a later
stage, as its **Status** says.

## Items

| Item | Status |
|---|---|
| `02-frame-record:01-async-audit` The async and parallel audit | done |
| `02-frame-record:02-completions-at-begin-frame` Task completions at `beginFrame` | done |
| `02-frame-record:03-context-config` `Context(config)` and the text contract | done |
| `02-frame-record:04-record-parameters` The frame record's parameters: time, scale and zoom | done |
| `02-frame-record:05-input-event-log` Input as an ordered event log | done |
| `02-frame-record:06-end-frame-always-returns` `endFrame` always returns a frame | done |
| `02-frame-record:07-delete-task-pool` Delete `TaskPool` | done |
| `02-frame-record:08-next-frame` `nextFrame()` | done |
| `02-frame-record:09-letter-spacing` Letter spacing, through a measurement key | done |
| `02-frame-record:10-environment-and-host-requests` The environment and host requests | done |
| `02-frame-record:11-sources-in-core` Sources in the core | done |
| `02-frame-record:12-zui-async` `zui_async` | done |
| `02-frame-record:13-backends-on-stage-2-api` The backends on the stage-2 API | done |
