## 11-polish:61-tour-host-services — Copy, Export and Import through the host

Berthline's *Copy IMO*, *Copy summary*, *Export shift report* and
Manifests' *Import* use the host's clipboard and file dialogs where the
host offers them.

**Grounding** (at `56ece10`). The tour reaches no host service: these
actions end in a toast saying the host gives Berthline no clipboard or
file dialog (`apps/tour/src/screens/dashboard.zig`, `vessels.zig`,
`manifests.zig`), and Import gives the inbound vessel the manifest the
port generates instead of reading the file.

**Plan.** A path from the tour's pages to the host's services through
`zuiLoader` in `apps/tour/src/root.zig`, guarded by `ServicesOf(Host)`
so a host without one keeps today's toast; Import's `.csv` read and
parsed in its `Task` with progress.

**Done when.**

- [x] a headless test with a host that offers a clipboard and file
  dialogs copies the IMO, exports the shift report, and imports a `.csv`
  whose rows reach Manifests
- [x] on a host without them, the toast stays, and the tour still
  compiles for `wasm32-freestanding`

**Waits for** `11-polish:57-operations-pages`.

**Spec.** §16.

**Status.** Done. A page asks for a service while it declares, through
`HostServices` (`apps/tour/src/host_services.zig`), which the shell
hands every page: a copy's text, kept in 1 KiB, or a file dialog, the
report's save dialog or the import's open dialog. `zui_tour.App` sets
what the host offers from `zui_app.ServicesOf(Host)` at `init`, and its
`zuiLoader` makes the calls after the frame, guarded by `has_clipboard`
and `has_file_dialogs`, so a host without them compiles no call. Each
answer comes back through a new source, `Sources.host_replies`, a
`Stream` of four `zui.ServiceReply(1024)`, into which the loader also
answers `.failed` for a call the host refused; the tour hands each reply
to the page that asked, whichever page is shown. *Copy IMO* and *Copy
summary* copy and say so in a toast; *Export shift report* opens the
save dialog when its task finishes and writes the report where it
points, and a dialog closed without a choice keeps the report for the
toast's *Copy*, which copies it whole. Manifests' *Import* opens the
dialog from its drop zone's *choose a file*; the chosen file, or one
dropped, is read in the loader into a 16 KiB buffer, and parsed 32 lines
after each frame in its `Task`, its progress the share of the file
parsed. A line is an ISO 6346 ID with its check digit, a size code, the
gross weight in tonnes and the contents; a first line that names no
container is the header, any other is refused and counted, and lines
past the 256 kept are left out and counted in the toast. The lines kept
take the place of the first lines of the next inbound vessel's manifest
in the table, the container's papers and the status bar's TEU; the rest
stay the port's. A file the host cannot read, one too large and a path
too long each end the import with a toast saying why. Reading and
writing go through `std.Io.Dir` only for a host with file dialogs, not
on `wasm32-freestanding`; a host without services, as in a test of the
tour alone, keeps today's toasts, which no longer say "yet". Tests
(`apps/tour/src/host_services_tests.zig`): `zui_app` runs the tour on a
host with a clipboard and file dialogs, which copies the IMO, exports
the report to a temporary file that matches `report()`, copies the
summary, keeps a cancelled report for *Copy* and copies it, and imports
a `.csv` with a byte-order mark, a header and a line whose check digit
is wrong, whose three lines reach the table; without a host, the toasts
stay and nothing is asked; and a line's parsing. Measured: the tour's
`test` passes, 146 tests, in Debug, ReleaseFast and ReleaseSafe, and
`check` natively and for `x86_64-windows`, which builds the tour for
`wasm32-freestanding`; the terminal's `tour -- --dump --every-screen`
passes; raylib's cycle draws 600 frames and the native host's 300 with 0
layer overflows, 0 glyph atlas overflows and diagnostics ok; the web
host's `check`, `test-demo` (Debug and ReleaseSafe), `test-site`,
`test-host` and `test-draw` pass, the web host's clipboard now taking
the tour's copies.
