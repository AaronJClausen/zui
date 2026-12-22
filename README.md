<h1><img src="assets/zui-social.svg" alt="zui"></h1>

An immediate-mode UI engine for Zig, in the spirit of
[Clay](https://github.com/nicbarker/clay). Each frame, the application
declares its UI as nested function calls. zui's core computes the layout
and returns a frame of plain data, render commands among it, which a
renderer draws: one of zui's, or the application's own.

**Status:** pre-alpha. The design is specified in [SPEC.md](SPEC.md).
Implemented so far:

- **0.1–0.4:** the `Context`, the layout passes, text wrapping, render
  commands, input, focus, clipping, scrolling, floating elements, idling
  at 0% CPU, and the `zui_widgets`, `zui_reflect` and `zui_testing`
  modules.
- **0.5–0.6 and stage 1:** performance, `zig build bench` and
  `bench-compare`, instruction counts under Callgrind that CI checks,
  and tracing into [Tracy](https://github.com/wolfpld/tracy) through
  `zui_tracy`.
- **Stage 2:** `Context(config)` with the text contract and limits,
  frame records, the environment, and sources, with `zui_async`'s
  defaults.
- **Stage 3:** the renderer and host contracts, checked at compile time
  and by conformance suites, `Config.features`, and `zui_app`.
- **Stage 4:** the first native host, for Windows.
- **Stage 5:** relaying and replaying sessions, `zui_wire` for an
  application in another process, and file watches.
- **Stage 6:** faster text, static styles, `grow` and `grow_equal`,
  aspect ratios, dividers, right-to-left layout and flex wrap.
- **Stage 7:** gestures, and drag and drop.
- **After stage 7:** benchmarks that can be trusted, and the speedups
  they found.
- **Stage 8:** effects: gradients, shadows, backdrop blur, transforms,
  materials, and HDR and wide-gamut color.
- **Stage 9:** `zui_debug`'s inspector, semantics and accessibility,
  safety sweeps, and the tour in a browser.
- **Stage 10:** the Linux host on Wayland and X11, the web host, host
  services, custom title bars, many windows, and who owns the loop.
- **Content streams:** pixels another thread draws on its own schedule,
  on the processor or on zui's GPU device, shown by an element that
  never waits for them.
- **Planned, stages 12 and 14 to 25:** zui's own drawing stage, GPU
  backends, presentation, input, windowing and text; then the web,
  accessibility on every host, mobile and audio.

[docs/feature-tour.html](docs/feature-tour.html) walks through every
shipped feature in the code a consumer writes, with semantic
highlighting; open it in a browser, or read
[docs/feature-tour.md](docs/feature-tour.md).

Next, in the order of SPEC.md §21: the charter and standing defects,
then the drawing stage and its CPU reference, while stage 11's
components continue. [ROADMAP.md](ROADMAP.md) keeps the queue of work in
order, with each item's plan in [`docs/roadmap/`](docs/roadmap/), what
is finished in [`docs/progress/`](docs/progress/PROGRESS.md), and
[ARCHITECTURE.md](ARCHITECTURE.md) shows how the pieces connect.

The loop by hand, which `zui_app.run` runs for you (SPEC.md §6.1):

```zig
const Ui = zui.Context(.{ .Text = MyFonts }); // MyFonts declares zuiMeasure
var ui = try Ui.init(gpa, io, &fonts);
defer ui.deinit(gpa);

comptime zui.checkHostAndRenderer(MyHost, MyRenderer);
var events: [256]zui.Event = undefined;
var text: [256]u8 = undefined;
var builder: zui.RecordBuilder = .init(&events, &text);
while (host.zuiPoll(.main, &builder)) { // the host sets the time, viewport and scale, and appends events
    ui.beginFrame(&builder.record());
    ui.open(.{ .id = .of("toolbar"), .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(40) }, .padding = .all(4) }, .decoration = .{ .background = .rgb(0x202020) } });
    ui.text("Hello, zui", .{ .color = .white });
    ui.close();
    const frame = ui.endFrame();
    try renderer.zuiSubmit(host.zuiSurface(.main), frame);
    host.zuiApply(.main, frame.requests()); // the cursor, the IME window
    ui.release(frame);
    host.zuiWait(ui.nextFrame());
}
```

Between the two, an application that owns its loop keeps `zui_app`'s
turn: which windows are due, the render thread, host requests and
notices. It steps a `zui_app.Session(App)` from its own frame, on a host
that declares neither `zuiWait` nor `zuiRun` (a window it already has).
A host whose platform owns the loop declares `zuiRun`, and `zui_app.run`
hands it a `zui.Driver` to call from the platform's callbacks (SPEC.md
§16.3, §19.5); no shipped host declares it yet:

```zig
var session: zui_app.Session(App) = undefined;
try session.start(.{ .gpa = gpa, .io = io }, .{ .title = "panel" });
defer session.stop();
while (editor.running()) {
    if (try session.step()) |next| editor.redrawAt(next) else break; // never blocks
}
```

With `.Sources = AppSources` in the `Config`, a struct whose fields are
sources (SPEC.md §14), `beginFrame` and `nextFrame` also take
`&app.sources`, the record is `builder.recordWith(Ui.Deliveries)`, and
declaration reads them with `ui.source(.quotes)`:

```zig
const AppSources = struct {
    battery: zui_async.Latest(f32) = .{},
    thumbnails: zui_async.KeyedLoads(u64, LoadError!Texture, .{ .capacity = 128, .owns_resources = true }) = .{},
};

// Any thread:
waker.wakeIf(app.sources.battery.publish(0.8));

// Declaration asks; it starts nothing:
const thumbnail = ui.source(.thumbnails).get(path_hash);

// The loader, after endFrame, starts what was asked for and frees what went unread:
var to_start = app.sources.thumbnails.toStart(waker);
while (to_start.next()) |load| group.async(io, loadThumbnail, .{load});
var to_release = app.sources.thumbnails.toRelease();
while (to_release.next()) |released| if (released) |texture| unload(texture) else |_| {};
```

## Requirements

- Zig **0.16.0**

## Start an app

```sh
git clone --depth 1 https://github.com/AaronJClausen/zui
(cd zui && zig build new -- ../my-app)
cd my-app && zig fetch --save=zui git+https://github.com/AaronJClausen/zui
zig build run
```

`zig build add` then adds tested screens, background work and components
to it, and `zig build look` draws every screen into images. The app
comes with instructions for coding agents; in any other project, add the
skills to Claude Code with
`claude plugin install zui --marketplace AaronJClausen/zui`, and to
other agents as [plugins/zui/](plugins/zui/README.md) says.

## Using zui in your project

```sh
zig fetch --save git+https://github.com/AaronJClausen/zui
```

```zig
// build.zig
const zui = b.dependency("zui", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("zui", zui.module("zui"));
// Optional:
exe.root_module.addImport("zui_async", zui.module("zui_async"));
exe.root_module.addImport("zui_widgets", zui.module("zui_widgets"));
exe.root_module.addImport("zui_widgets_data", zui.module("zui_widgets_data"));
exe.root_module.addImport("zui_widgets_views", zui.module("zui_widgets_views"));
exe.root_module.addImport("zui_reflect", zui.module("zui_reflect"));
exe.root_module.addImport("zui_app", zui.module("zui_app"));
exe.root_module.addImport("zui_wire", zui.module("zui_wire"));
exe.root_module.addImport("zui_debug", zui.module("zui_debug"));
exe.root_module.addImport("zui_motion", zui.module("zui_motion"));
exe.root_module.addImport("zui_color", zui.module("zui_color"));
exe.root_module.addImport("zui_design", zui.module("zui_design"));
exe.root_module.addImport("zui_icons", zui.module("zui_icons"));
// The appearance settings, each drawn as the control its kind deserves.
exe.root_module.addImport("zui_appearance", zui.module("zui_appearance"));
// NURBS, Catmull-Rom and Hermite curves, written onto a path's builder.
exe.root_module.addImport("zui_curves", zui.module("zui_curves"));
tests.root_module.addImport("zui_testing", zui.module("zui_testing"));
// Tracing into Tracy; `.@"zui-tracy" = true` in the options above links it.
exe.root_module.addImport("zui_tracy", zui.module("zui_tracy"));
// The processor's counter, calibrated: the clock of zui's profiler and of its frame statistics.
exe.root_module.addImport("zui_clock", zui.module("zui_clock"));
// zui's own profiler; `.@"zui-profile" = true` in the options above collects.
exe.root_module.addImport("zui_profile", zui.module("zui_profile"));
// Each frame's statistics in a ring another process reads: so far the format, its writer and its reader.
exe.root_module.addImport("zui_stats", zui.module("zui_stats"));
// Message catalogs, one per language, checked at comptime.
exe.root_module.addImport("zui_locale", zui.module("zui_locale"));
// What an application's users bring an agent through: so far the model contract and a recording model.
exe.root_module.addImport("zui_assist", zui.module("zui_assist"));
// Text: what font systems and renderers share, the bundled typefaces, and the default font system.
exe.root_module.addImport("zui_glyphs", zui.module("zui_glyphs"));
exe.root_module.addImport("zui_fonts", zui.module("zui_fonts"));
exe.root_module.addImport("zui_truetype", zui.module("zui_truetype"));
// The tour and the test card, which a renderer's or a host's `tour` and `test-card` targets run, the appearance review and the profile viewer.
exe.root_module.addImport("zui_tour", zui.module("zui_tour"));
exe.root_module.addImport("zui_test_card", zui.module("zui_test_card"));
exe.root_module.addImport("zui_review", zui.module("zui_review"));
exe.root_module.addImport("zui_profile_viewer", zui.module("zui_profile_viewer"));
```

```zig
// An accent alone is a whole design; `zui_design.default` is zui's own.
const app_design: zui.design.Design = .{ .name = "app.design", .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 } } };
var tokens: zui.design.Tokens(Ui, void) = .{};
_ = zui_design.resolve(app_design, .from(ui.environment(), .{}), &tokens);
const widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)) = .{ .skin = .{ .tokens = &tokens } };

if (widgets.button(ui, .of("save"), "Save", .{})) save();
_ = widgets.slider(ui, .of("volume"), &settings.volume, .{ .max = 100 });
_ = zui_reflect.inspector(widgets, ui, .of("settings"), &settings);
```

SPEC.md §19.2 lists the widgets, §16.7 the skin that styles them, and
§19.3 covers the inspector's typed options. [text/](text/README.md)
covers fonts.

## Packages

Renderers and hosts are packages of their own, reached through the `zui`
dependency's builder as `zui.builder.dependency("<name>", …)`, so an
application fetches only the libraries of the renderers it uses. Give
each the same `.@"zui-tracy"` you give `zui`, if any, so they build one
`zui` module and their types match. Each package's README covers its
API, what it draws or reports, its limits, and its build steps.

| Package | Directory | What it is |
|---|---|---|
| `zui` and its modules | `core/`, re-exported by the root | the engine, `zui_async`, `zui_widgets`, `zui_widgets_data`, `zui_widgets_views`, `zui_reflect`, `zui_app`, `zui_wire`, `zui_debug`, `zui_motion`, `zui_color`, `zui_design`, `zui_appearance`, `zui_icons`, `zui_curves`, `zui_testing`, `zui_tracy`, `zui_clock`, `zui_profile`, `zui_stats`, `zui_locale` and `zui_assist` |
| `zui_draw` | [draw/](draw/README.md) | the drawing stage: a frame's commands built into primitives and batches for every output that draws pixels, with run-time lowering reported; the CPU and GPU renderers draw through it |
| `zui_gpu` | [gpu/](gpu/README.md) | the GPU contract: a set of backends of which the first to start is kept, images and materials as zui's handles, its conformance suite, and a recording backend with no GPU |
| `zui_gpu_gl` | [gpu/gl/](gpu/gl/README.md) | zui's GPU backends on OpenGL 3.3 core and OpenGL ES 3.0, through EGL opened at run time, drawing the drawing stage's pipelines into textures of its own and into Wayland and X11 windows; the GPU renderer drives it |
| `zui_gpu_direct3d` | [gpu/direct3d/](gpu/direct3d/README.md) | zui's GPU backend on Direct3D 12, through `d3d12.dll` opened at run time, drawing the drawing stage's pipelines into textures of its own on a GPU or WARP and into Win32 windows through DirectComposition; the GPU renderer drives it |
| `zui_gpu_vulkan` | [gpu/vulkan/](gpu/vulkan/README.md) | zui's GPU backend on Vulkan 1.3, through `libvulkan.so.1` opened at run time, drawing the drawing stage's pipelines into textures of its own and presenting copies of them to Wayland and X11 windows; the GPU renderer drives it |
| `zui_glyphs`, `zui_truetype`, `zui_fonts` | [text/](text/README.md) | the layout that font systems and renderers share, the default font system, reading and rasterizing TrueType fonts in Zig, and the bundled typefaces |
| `zui_gpu_webgl` | [gpu/webgl/](gpu/webgl/README.md) | zui's GPU backend on WebGL 2, for WebAssembly in a page, through a thin executor in JavaScript whose layouts are written from Zig, drawing the drawing stage's pipelines into textures of its own; the browser's renderer, `zui_webgl`, drives it |
| `zui_cpu_renderer` | [renderers/cpu/](renderers/cpu/README.md) | the CPU renderer: zui's CPU reference presenting every frame into a Win32 window through GDI, a Wayland window through `wl_shm` and an X11 window through MIT-SHM or `PutImage`, with `zui_gpu.Image`s for images |
| `zui_gpu_renderer` | [renderers/gpu/](renderers/gpu/README.md) | the GPU renderer: each frame built by `zui_draw` and drawn through a set of `zui_gpu` backends, the first that starts, Direct3D 12 on Windows and Vulkan, then OpenGL, then OpenGL ES on Linux, `ZUI_GPU_BACKENDS` switching any off; offscreen surfaces and Win32, Wayland and X11 windows, with images, materials and backdrop blurs |
| `zui_terminal` | [renderers/terminal/](renderers/terminal/README.md) | a renderer and host on the terminal, in 24-bit-color cells |
| `zui_webgl` | [renderers/webgl/](renderers/webgl/README.md) | the browser's drawing of a frame through WebGL 2 |
| `zui_host` | [hosts/native/](hosts/native/README.md) | the native hosts, for Windows and for Linux on Wayland or X11 |
| `zui_web` | [hosts/web/](hosts/web/README.md) | the web host, the tour on it as the published page, and the thin client over `zui_wire` the checks compare it with |
| `zui_tour` | [apps/tour/](apps/tour/README.md) | Berthline, a harbour management platform on a simulated port that uses every zui feature, for any host and renderer |
| `zui_test_card` | [apps/test_card/](apps/test_card/README.md) | a small, fixed application every backend draws for the checks that run it: seven regions in seven scenes, each a pure function of its state |
| `zui_review` | [apps/review/](apps/review/README.md) | the appearance review: every permutation of an application's components with the audit's findings, judged one at a time into a verdict file, a report of what needs work, and a check for CI |
| `zui_profile_viewer` | [apps/profile/](apps/profile/README.md) | the profile viewer: a run's findings, its timeline of threads with zones nested, I/O, waits and marks, each frame explained, the frame times against the display's frame, the tables of zones and functions, and the limits' high-water marks, from a trace and its `report.json` |
| `zui_themes` | [themes/](themes/) | the design languages of Windows (Fluent), GNOME (libadwaita) and KDE (Breeze), and fifteen designs for kinds of software (professional, tooling, colourful, for children, nerdy, social, angular, boring, hobby, fun, maximalist, niche, futuristic, dystopian, alien), as `zui.design.Design`s |
| `zui-profile` | [profile/](profile/README.md) | the profiler's program: `report` and `query`, which analyze a trace `zui_profile` wrote into `report.md`, `report.json` and answers, and `setup` and `restore`, which put the machine in a steady state for measuring and back |
| `zui_template` | [examples/template/](examples/template/README.md) | the template project: a small app of tested screens, background work and a component on `zui_app`, the native host and the GPU renderer, which `zig build new` makes new apps from |
| — | [plugins/zui/](plugins/zui/README.md) | guides and skills for coding agents that build apps with zui |
| `zui_examples` | [examples/](examples/README.md) | four samples, each an app in a window of its own with headless tests: a settings screen in two designs, a live feed, an inspector in a second window, and an app drawn in another process |

## Development

Run from the root:

| Command | What it does |
|---|---|
| `zig build test` | run core's tests (add `-Doptimize=ReleaseSafe` or `ReleaseFast` to test other modes) |
| `zig build check` | compile core without producing output; add `-Dtarget=wasm32-freestanding` to check another target |
| `zig build test-all` | run `zig build test` in every package's directory |
| `zig build check-all` | run `zig build check` in every package's directory |
| `zig build bench` | run the benchmarks |
| `zig build fmt` | format every Zig source file |
| `zig build fmt-md` | format every Markdown file with mdformat; needs [uv](https://docs.astral.sh/uv/) |
| `zig build gate` | check what the working tree changes, natively and in Debug: formatting, `check` for this machine, Windows and macOS, and the tests of every package it reaches; the check before a push |
| `zig build ci` | rerun CI's Linux jobs for what `HEAD` changes in a container, Windows' and macOS' as cross-checks; `-- --only <regex>` reruns one |
| `zig build hooks` | turn on the checked-in git hooks: format and syntax checks before a commit, the gate before a push |

[docs/development.md](docs/development.md) lists every step and what CI
runs, and how a backend runs the conformance suites;
[docs/benchmarking.md](docs/benchmarking.md) covers profiling and
measuring on a quiet machine. Each package's own steps are in its
README.

## License

MIT; see [LICENSE](LICENSE).

The zui logo is adapted from the
[Zig logo](https://codeberg.org/ziglang/logo) and, like it, is licensed
under CC BY-SA 4.0; see [assets/LICENSE.md](assets/LICENSE.md). zui is
not affiliated with or endorsed by the Zig Software Foundation.

The fonts `zui_fonts` bundles, which `zui_truetype` draws in by default
and the tours use, are under the SIL Open Font License 1.1: Atkinson
Hyperlegible, in regular, bold, italic and bold italic, copyright 2020
Braille Institute of America, Inc. (see
[text/fonts/OFL.txt](text/fonts/OFL.txt)), and Liberation Mono,
copyright 2010 Google Corporation and 2012 Red Hat, Inc. (see
[text/fonts/LiberationMono-LICENSE.txt](text/fonts/LiberationMono-LICENSE.txt)),
and Comic Neue, in regular and bold, copyright 2014 The Comic Neue
Project Authors (see
[text/fonts/ComicNeue-OFL.txt](text/fonts/ComicNeue-OFL.txt)).
