## 02-frame-record:07-delete-task-pool — Delete `TaskPool`

**Plan.** Remove `src/tasks.zig`, its tests and every reference; the
demo's loads move to `02-frame-record:12-zui-async`'s sources.

**Done when:** nothing in the core or the renderers names a task pool.

**Status.** Done; the backends and the demo's loads moved off it in
`02-frame-record:13-backends-on-stage-2-api`.
