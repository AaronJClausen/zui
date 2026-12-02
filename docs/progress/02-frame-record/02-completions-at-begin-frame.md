## 02-frame-record:02-completions-at-begin-frame — Task completions at `beginFrame`

`beginFrame` applies each pool's completions; `request` only reads. The
code is deleted with `TaskPool` in stage 2
(`02-frame-record:07-delete-task-pool`), but what it showed shapes the
sources: completions belong to the frame record, and with an inline `Io`
a result is ready one frame later, not during the request.
