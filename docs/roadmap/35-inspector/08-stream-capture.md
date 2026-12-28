## 35-inspector:08-stream-capture — Research: the application's streams in the inspector

Whether the inspector should show what the application writes to its
log, its output and its errors, and what it reads. Research, and a
recommendation (open decision 13).

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- **`std.log`** goes through `std_options.logFn`, which only the
  program's root file sets, so an application opts in with one line and
  a module cannot do it alone. The web's worker already sets one, which
  drops what it gets (`hosts/web/src/worker.zig:44`).
- **`std.debug.print`** does not go through it.
- **Standard output and error** can be redirected into a pipe on Linux;
  on Windows, Zig's handle and the C runtime's are two things. A browser
  has neither.
- Redirecting breaks two uses: the terminal renderer draws on standard
  output (`renderers/terminal/src/terminal.zig:23`), and `zui-agent`
  speaks over standard input and output (SPEC.md §19.14).
- **Standard input** can be shown only by standing between it and the
  program.
- `codeView` already colors log levels and follows the tail
  (`core/zui_widgets_views/zui_widgets_views.zig:165`).

**Plan.**

- Ask first who gains over the terminal the application was started
  from. The likely answers: a line tied to the frame and the element
  that caused it; an application started from a desktop, with no
  terminal; and copying a log with an element.
- Prototype a ring of `std.log` lines, each with its frame, level and
  scope, and try it on the tour's own bugs.
- Prototype redirecting on Linux and Windows, with what is lost if the
  program crashes while its last lines are in a pipe.
- Write the options here: nothing, the log alone, or the log with output
  and error; and what each costs. The expected recommendation is the log
  alone.

**Done when.**

- [ ] the options are in this file, with what each prototype showed
- [ ] the owner has chosen, and the item that builds the choice is in
  the roadmap, or this one says why none is

**Waits for** `35-inspector:04-own-window`.

**Spec.** §19.7.12, which leaves it open, and §22.

**Status.** Not started.
