## 16-defects:48-driver-stop-twice — a second `Driver.stop` after one that did not finish

`Driver.stop` promises that a second call does nothing, but after a
first stop the render thread did not answer, the second tries again.

**Grounding** (at `170ade69`, from the comment audit of `core/src`: read
in the code, not reproduced).

- `Driver.stop`'s doc (`core/src/host.zig:222-224`) says a second call,
  or one without `start`, does nothing; SPEC.md §16.3 says the same
  ("again, or before start, nothing").
- `zui_app`'s `stop` for the driver (`core/zui_app/zui_app.zig:717-721`)
  sets `started = !self.session.stopKeepingHost()`, so `started` stays
  true when `stopKeepingHost` (`:1838`) returns false: the render thread
  did not answer within `Options.render_thread_answer_ns` and nothing
  was freed.
- `Session.stop`'s doc (`core/zui_app/zui_app.zig:1814-1827`) says that
  then "a later `stop` tries again". So the code may be right and the
  `Driver.stop` doc wrong, or a pushed host may not expect a second stop
  to block for up to `render_thread_answer_ns` again.

**Plan.** First a failing test in `core/zui_app/tests.zig`: a pushed
host whose render thread does not answer the stop, then a second
`Driver.stop`, checking what the doc promises. Then decide, from SPEC.md
§16.3 and §19.5 or by asking the owner, which is right: a retry, with
the doc and SPEC.md saying so, or a second stop that does nothing, with
the session left allocated as `run` leaves it.

**Done when.**

- [ ] `Driver.stop`'s doc, SPEC.md §16.3 and `zui_app` agree on a second
  stop, and a test pins it

**Waits for** nothing.

**Spec.** §16.3, §19.5.

**Status.** Done: the code already retried, as SPEC.md §19.5 and
`Session.stop`'s doc said; `Driver.stop`'s doc and SPEC.md §16.3 now say
it too: a stop the render thread did not answer within
`render_thread_answer_ns` frees nothing and a later stop tries again,
which `run`'s last stop relies on, and a stop after one that freed
everything, or before `start`, does nothing. A test in
`core/zui_app/tests.zig`, a pushed host holding a frame in the renderer,
pins both. No code changed.
