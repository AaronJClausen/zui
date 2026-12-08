# Samples

Four small apps, each in a window of its own, to read and to run. Each
is a user's code: it names zui's modules, a host and a renderer, and
nothing else of this repository. Its screens are written once, generic
over the renderer, and its `main.zig` names the host and the renderer in
one place. Every sample has headless tests that open it without a window
and check each of its states: legible, fitting, hittable, and idle when
nothing changes, in a narrow, a wide, a dark, a high-contrast and a
large-text view.

| Sample | Shows |
|---|---|
| [`settings/`](samples/settings/) | a settings screen made from a struct with `zui_reflect`, kept in a ZON file: a file that is missing, one that is malformed and left untouched until the user replaces it, a design chosen from two that dress the same widgets differently |
| [`feed/`](samples/feed/) | a `zui_async.Stream` filled by a thread, a list that declares only its visible rows, a pause that freezes the view while entries keep arriving, a filter, and every state: connecting, empty, no matches, lost |
| [`windows/`](samples/windows/) | a color mixed in one window and read out in an inspector in another, which reaches it through a source of its own, so each window draws only when it has something new |
| [`remote/`](samples/remote/) | an app that runs in one process and is drawn by a viewer in another over `zui_wire`, with a window of its own for every state of the connection: connecting, waiting for the first frame, closed, refused, and a stream measured with other fonts |

## Run them

Zig 0.16.0. On Linux the host needs the libraries the
[template's README](template/README.md#build-and-run) lists. The host
runs on Windows and Linux; on other systems the tests and the checks
still build.

```sh
zig build settings   # -- --file <path> names the ZON file, .zig-cache/settings.zon by default
zig build feed
zig build windows
zig build remote     # -- --serve <port> or -- --connect <port> runs one end
```

Each takes `-- --frames 120`, which closes the window after 120 frames,
and `zig build smoke` runs all four that way.

| Step | Does |
|---|---|
| `zig build test` | every sample's tests, without a window |
| `zig build check` | compiles the samples and their tests without running them |
| `zig build look` | draws each sample's screens in every view into `zig-out/look/`, through the CPU reference; `-- feed` draws the files whose names contain the word |
| `zig build smoke` | draws a window of each sample for 120 frames and closes it (needs a display) |
| `zig build fmt` | formats the Zig sources |

## Limits

- The remote sample's tests are built over the GPU renderer's types, not
  the CPU reference's, since only the GPU renderer's image handles can
  cross a connection.
- Its viewer connects off the UI thread but does not reconnect; a viewer
  that lost its application shows why and waits to be closed.
- The windows sample publishes the shared color to each window's source
  between frames, so an inspector draws one frame after the main window.
