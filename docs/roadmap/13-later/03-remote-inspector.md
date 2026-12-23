## 13-later:03-remote-inspector — The inspector over the wire

`zui_debug`'s inspector runs in the application's process; a frame on
the wire carries no elements for it (`core/zui_debug/`,
`core/zui_wire/`), where SPEC.md §19.7 has it run in another process.
Entered by `15-charter:02-enter-the-roadmap` from ARCHITECTURE.md §7,
where it was not yet queued. Built only with a demonstrated need: the
inspector already opens in-process on every target, and D-13 (*One way
to run in a browser*) leaves the wire a test and a path between two
native processes, not the browser's way to run. If it is taken, the
elements it needs are sent as a message of their own, so a frame that
does not ask for them carries nothing more;
`35-inspector:02-snapshot-and-picker`'s snapshot is that message.
