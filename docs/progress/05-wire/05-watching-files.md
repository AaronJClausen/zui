## 05-wire:05-watching-files — Watching files

**Plan.** A source of file changes from the host (`zuiFileWatch`), which
`zui_debug` uses to reload themes and assets. **Done when:** editing a
theme file restyles the running demo. **Spec.** §16.3.

zui (`ad90c3a`) gained the vocabulary: `zui.FileChange`, plain data with
its path inline (255 bytes, relative, `/`-separated), so a source of
them relays, replays and goes over the wire; `.rescan` for changes the
OS lost or a path that does not fit; `zui.FileChangeSink`, a pointer and
a function as `Waker` is, which `.of(&source)` makes from any source
whose `publish` returns `Wake` or `error{Full}!Wake`; and
`zui.FileWatchError`. `checkHost` checks
`zuiFileWatch.watch(host, directory, sink) zui.FileWatchError!void`,
pinned by a compile-error test. Tests: a test host's watch publishes
into a source and wakes once; a too-long path is a `.rescan`; a
`zui_async.Stream` of changes reaches a frame and reports a refusal; a
delivery of changes round-trips through `zui_wire`; `zig build check`
watches on every target. Nothing on a hot path changed.

The Windows host (`0e9690f`) watches up to four directories with their
subdirectories: a thread per directory issues each overlapped
`ReadDirectoryChangesW` and publishes each change, waking the window for
the first since the last frame; `watch` returns once the first read is
pending, so no change after it is missed. Tests against a hidden window
see files added, written, renamed, added in a new subdirectory and
removed, each within 2 s, and a missing directory and a fifth watch
fail.

The demo is the native hosts' `zig build theme`: a window in the colors
of a ZON theme, whose application declares a `Stream(zui.FileChange)`
and a `Latest(Theme)` among its sources; declaration sees the theme's
file among the changes, and the loader reads and parses it into the
`Latest`, so a replay restyles as the live run did. `-- --check` writes
a dark theme, waits for a frame drawing it, writes a light one over it,
and fails unless a frame draws the light background within 10 s. In
three runs on the reference machine each restyled in the second frame
after the first, 2.4 to 3.6 ms after the write.

Decided here:

- **The service's shape:** `watch(host, directory, sink)` until the
  host's `deinit`, subdirectories included, with no `unwatch` until an
  application needs one; a host holds a fixed number of watches.
- **A watch publishes, a source holds:** the host never names the
  source's type; the application chooses it, usually a `Stream`, so a
  full one refuses and is reported like any other source.
- **Who reads the file:** the loader, between frames, into a source of
  its own, since declaration does no I/O; declaration only sees which
  files changed.

Since then, `zui_debug` (`09-seeing-the-ui:01-zui-debug`) reloads its
theme this way (`389e497`). The demo is an example of the native hosts'
rather than the sokol renderer's tour, which was changing under another
item at the time.
