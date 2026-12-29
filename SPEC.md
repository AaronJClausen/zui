# zui: specification

zui is an immediate-mode UI engine for Zig 0.16. Each frame, the
application declares its UI as nested function calls. zui's core lays it
out, resolves interaction, and returns a frame of plain data: render
commands, hit regions, semantics and requests to the host. The core
draws nothing and calls no OS. Beneath it, zui owns the rest of the path
to the screen: its hosts, which own windows and input, its drawing
stage, its GPU backends and its text. Each layer is reached only through
a contract checked at compile time, so the application can replace any
of them with its own. Threads and the application's own work stay the
application's.

The whole system fits in one line:

```
Frame = endFrame(declare(beginFrame(state, FrameRecord, Sources)))
```

A **frame record** comes in: time, the viewport, events, and whatever
outside data the application's sources received. A **frame** goes out:
everything a renderer, a host, an accessibility bridge and the
application's loader need. Between the two, declaration reads only what
came in, and nothing changes under it. Every feature in this document is
either part of one of those two values, or part of the state that
carries from one frame to the next.

This document is the contract. Where it states a number, it is a
**budget** the implementation is measured against (§20). §21 orders the
work; ROADMAP.md says what exists today and where each stage stands, and
ARCHITECTURE.md maps where each feature lives across the layers and
packages.

---

## 1. Principles

1. **The core produces data; zui's own layers draw it.** The core
   returns data that describes what to draw and what was hit, and draws
   nothing. zui owns everything beneath the frame: its windowing, its
   GPU backends, its drawing and its text. Nothing third-party stands
   between zui and the system. What remains outside is the system's own:
   its kernel, its libraries and its GPU drivers. Because every layer is
   a contract, a renderer, host or font system that does not exist yet
   can still be written against the core.
2. **One frame boundary.** Everything from outside a frame is applied at
   `beginFrame`, and everything leaving it is produced by `endFrame`.
   Declaration never sees data change under it, so any frame can be
   recorded, relayed, replayed or computed in another process.
3. **Determinism by construction.** A frame is a function of the
   previous frame's persistent state and the frame record. zui reads no
   clock, no environment and no callback during a frame that the record
   did not carry. The application's side of this is documented in §6.8.
4. **Memory fixed at compile time.** All of zui's memory is one
   reservation whose size is a comptime constant. A frame allocates
   nothing, and exceeding a limit is defined, reported behavior, never
   corruption. *(Planned: `28-embed:07-cpu-producers`)* The pixels of a
   content stream are apart: taken at once when an application makes the
   stream, and freed after it ends (§16.9.4).
5. **Linear time, data-oriented.** Every pass is O(n) in elements and
   text wrapping O(n) in bytes. Elements live in structure-of-arrays in
   declaration order, and no pass recurses.
6. **Plain data in, plain data out.** Configuration is structs with
   defaults. Output is slices of tagged unions. There are no callbacks
   in the hot path, no inheritance and no style cascade.
7. **Comptime proves, precomputes and prunes.** Comptime is used where
   it turns a run-time mistake into a compile error, moves work out of
   the frame, or removes code the application did not ask for. It is not
   used to specialize the layout engine per tree, because that
   multiplies code size for no measured gain.
8. **Contracts, never implementations.** Every dependency on the outside
   world is a comptime contract defined in the core: text, renderers,
   hosts, sources, tracers. The core names no concrete backend. Every
   default zui ships, from a module to a host or a GPU backend, is built
   on the public API and the contracts, and is replaceable by the
   application's own.
9. **zui owns no application work.** It starts nothing, cancels nothing,
   and never runs application code on another thread. Outside data
   arrives through sources; what the UI wants goes out as demand.
10. **Pay only for what you declare.** A feature that is off, a payload
    type that is `void` or a source struct that is empty generates no
    code, no memory and no per-frame cost.
11. **Nothing is silent.** Exceeded limits, refused publishes, lowered
    commands and fallbacks in effect are all reported, by name, in terms
    of the `Config` field or contract declaration that changes them.
12. **Every target at its best.** A feature a target can do is done
    there natively. A fallback is the exception, is chosen in one place,
    and is reported. Which backends a build has is decided at comptime,
    and only those compile; which one starts, and what this device
    cannot do, is found at run time.

### Non-goals

| Not in zui | Why | Where it goes instead |
|---|---|---|
| drawing, OS calls or threads of its own in the core | the core behaves the same on every target, and a frame stays data | hosts, the drawing stage, GPU backends and text, behind contracts (§3.1, §16) |
| a third-party layer between zui and the system: a windowing, graphics or font library | each ties zui to its stack and its limits, and stands between a target and the best it can do | zui's own hosts, GPU backends, drawing stage and text (§3.1); raylib, sokol and stb_truetype have left (stages 17, 18 and 12, §21) |
| a Linux build without libc | the vendors' GPU drivers need its loader | libc stays; the rest of the system's libraries are loaded at run time |
| a general-purpose graphics library | zui's GPU contract is only as wide as its drawing stage needs | applications that need more use the GPU contract's materials, or their own renderer |
| a retained widget tree | immediate mode is the model | the keyed state table (§12) |
| a style cascade | it costs time per element and hides where values come from | themes and skins as plain structs (§18) |
| a task runner or scheduler | work belongs to the application and its `Io` | sources and demand (§14) |
| reactive data flow | operators and derived streams hide when values change | sources deliver plain values to a frame (§14) |
| a model, or a request to a network | which model, from which provider, is the application's choice and its user's | the user's own agent, and the model an application supplies through `zui_assist`'s contract (§19.15.9) |

---

## 2. Glossary

| Term | Meaning |
|---|---|
| **Context** | owns all of zui's memory for one independent surface (a window, an offscreen panel). Not thread-safe. |
| **Frame record** | everything inbound for one frame: parameters, events and source deliveries (§6.2). |
| **Frame** | everything outbound from one frame: commands, hit regions, semantics, host requests, diagnostics (§6.5). Immutable after `endFrame`. |
| **Declaration** | the application's calls between `beginFrame` and `endFrame`. |
| **Element** | a node declared with `open`/`close`, or a leaf such as `text`. |
| **Id** | a 64-bit hash naming an element across frames. Required for anything interactive or stateful. |
| **Contract** | a set of `zui`-prefixed declarations a type provides to play a role: text, renderer, host, source, tracer, skin (§16). |
| **Source** | application memory that producers publish into from any thread, swapped into the frame at `beginFrame` (§14). |
| **Demand** | what declaration read from sources, reported after `endFrame` (§14.5). |
| **Loader** | application code that runs between frames, reads demand, and starts or releases work. |
| **State slot** | per-id, per-type memory that survives across frames while its element is declared (§12). |
| **Lowering** | replacing a command the renderer did not declare with one it can draw (§13.3). |

---

## 3. System shape

### 3.1 Layers

| Layer | Holds | Bound |
|---|---|---|
| **Core** (`zui`) | layout, interaction, state, the frame boundary, sources and demand, the shared vocabulary, every contract and its checks | no OS calls, no drawing, no threads of its own beyond `Io` it is given; identical behavior on every target |
| **Modules** (`zui_*`, in `core/`) | defaults built on the public API: async sources, widgets, data components, views, reflection, testing, tracing, the app runner, wire, debug, motion, color, icons, design | the public API only, enforced by the module boundary (§3.3) |
| **Draw** (`zui_draw`) *(planned: stage 17)* | a frame's commands turned into primitives and batches for every output that draws pixels, and the CPU reference renderer that executes them exactly (§13.6) | pure Zig, for every target the core builds for; memory fixed at `init`; one implementation, which every pixel output uses |
| **GPU** (`zui_gpu`) | the GPU contract (§16.8): devices, swapchains, buffers, textures, a fixed list of pipelines, passes, read-back, and what this device can do; images and materials as zui's handles; a recording backend with no GPU; *(planned: stage 18)* a backend for each API: Direct3D 12, OpenGL and OpenGL ES, WebGL 2, Vulkan, WebGPU and Metal | implement the GPU contract; only the backends a build names compile, and the first that starts at run time is used; the system's drivers are loaded at run time |
| **Text** | faces, shaping, rasterizing and the glyph atlas; typefaces; the layout of a run that font systems and renderers share | implement the text contract; never import a renderer. Today zui's own face and a per-codepoint pen; zui's runs and shaper replace the pen (stage 12) |
| **Renderers** | one for each output family: GPU (`zui_draw` over a set of backends), CPU (the reference), the terminal's cells and the wire. Today the GPU and CPU renderers, the browser's on the GPU renderer, and the terminal's | implement the renderer contract, and may implement the text contract; never import a host |
| **Hosts** | windows and surfaces, the frame clock, the event loop, input and text input, OS events and services, the accessibility bridge: Windows, Wayland, X11, the terminal and the web; later macOS, Android and iOS | implement the host contract; never import a renderer; each speaks the system's own ABI or wire, with no adapter hosts |
| **Audio** *(planned: stage 25)* | an output device that asks for buffers on its own thread, and a mixer | implement the audio contract; nothing on the audio thread allocates or waits |
| **Theme packs** | design languages as `zui.design.Design`s (§18) | data only; import only `zui` |

```
                          application
                               │
                    zui_app (optional runner)
                               │
        ┌───────── core: a record in, a frame out ─────────┐
        │                                                  │
      record                    commands     semantics   requests
        ▲                          │             │           │
        │                      zui_draw          │           │
        │              ┌───────────┼────────┐    │           │
        │          primitives    cells    wire   │           │
        │          ┌───┴────┐      │             │           │
        │       zui_gpu    CPU     │             │           │
        │      backends  reference │             │           │
        │          └───┬────┘      │             │           │
        │           present        │             │           │
        │              ▼           ▼             ▼           ▼
   hosts: surfaces and the frame clock, input, text input, services,
          the accessibility bridge
          (Windows, Wayland, X11, terminal, web; later macOS, mobile)
```

The diagram is the plan's (§21, stages 12 and 14 to 25). Today the CPU
and GPU renderers draw through the drawing stage, the GPU renderer on
backends for Direct3D 12, Vulkan, OpenGL, OpenGL ES and WebGL 2, and the
terminal's renderer draws its cells by itself.

- **The core depends on nothing,** and owns the vocabulary every layer
  speaks: `FrameRecord`, `Event`, `RenderCommand`, `Color`, `Rect`,
  `Instant`, `Surface`, `Waker`, `Status`, the capability sets. A
  renderer that imports `zui` only for those types pays nothing for the
  engine, because Zig analyzes only what is used.
- **Hosts and renderers meet at one type,** `zui.Surface` (§16.4).
- **The application, or `zui_app`, is the composition root.** It is the
  only place that names a concrete host and renderer.

### 3.2 The repository

zui is one repository, `zui`, of packages. A directory marked *planned*
does not exist yet; the stage that adds it is named.

| Directory | Holds |
|---|---|
| the root | the package `zui`, which re-exports core's modules and those of `zui_glyphs`, `zui_fonts`, `zui_tour` and `zui_test_card` |
| `core/` | the core, the contracts, and the modules, as the package `zui_core` |
| `draw/` *(planned: `17-draw:02-scene-builder`)* | `zui_draw`: the primitive format, the coverage mathematics and the blending model (§13.6), the scene builder and the CPU reference |
| `gpu/` *(planned: `18-gpu:01-contract`)* | `zui_gpu`: the GPU contract and its checks, and a backend in each directory: `direct3d/`, `gl/`, `vulkan/`, `webgpu/` and `metal/` |
| `text/` | text, one package each: `glyphs/` (`zui_glyphs`, what font systems and renderers share), `truetype/` (`zui_truetype`, the default font system) and `fonts/` (`zui_fonts`, the bundled typefaces). `truetype/` reads fonts with zui's own face (`12-font-system:02-own-face`); its shaper and atlas (`12-font-system:03-runs-and-atlas`) replace `glyphs/`' pen |
| `apps/` | the tour (`zui_tour`) and the test card (`zui_test_card`), which every renderer and host runs; *(planned: `32-stats:06-viewer`)* `stats/`, the viewer of live frame statistics and its panel, `zui_perf` (§19.18) |
| `themes/` | the OS design languages as `Design`s (`zui_themes`) |
| `examples/` | samples and the template project |
| `renderers/` | renderers, one package each: today `cpu/` (`zui_cpu_renderer`, the CPU reference presenting into a window), `terminal/` (`zui_terminal`), `webgl/` (`zui_webgl`, the browser's drawing: the GPU renderer on the WebGL 2 backend, `gpu/webgl/`) and `gpu/` (`zui_gpu_renderer`, the GPU renderer) |
| `profile/` *(planned: stage 26)* | `zui-profile`, the profiler's analyzer, a native program; the collector it reads is the module `zui_profile`, in `core/zui_profile/` (§19.12) |
| `agent/` *(planned: stage 29)* | `zui-agent`, the agents' program, which starts and attaches to applications, sends them requests, runs and exports scripts, audits and serves MCP tools, and the headless targets of zui's apps; the side inside the application is the module `zui_agent`, in `core/zui_agent/` (§19.14) |
| `hosts/` | hosts, one package each: native hosts in `native/` (`zui_host`), one directory per OS, and the web host in `web/` (`zui_web`). `native/` gains its own Wayland and X11 wire clients (`21-windowing:04-wayland-wire`, `21-windowing:05-x11-wire`), and the mobile hosts join it (stage 24) |

### 3.3 The module boundary

Each module's root file is named after it
(`core/zui_widgets/zui_widgets.zig`), because Zig names types after
their file and users read those names in compile errors. A module can
import only files in its own directory, so it reaches zui only through
`@import("zui")` and the modules beneath it: **the compiler keeps them
on the public API.** Anything a module does, application code can do,
and any module can be replaced by the application's own.

Which modules a module may import is declared in `core/build.zig` as a
graph: each module names the modules its code imports, and those only
its tests import. The build gives a module only the imports the graph
names, so an `@import` of any other module fails to compile, and it
refuses a graph with a cycle or a name it does not declare. So
`zui_design` takes its color math from `zui_color`, and
`zui_widgets_data` and `zui_widgets_views` name the
`zui_widgets.Widgets` they draw through, and *(planned: stage 29)*
`zui_app` names `zui_agent`, which names `zui_testing`, `zui_design`,
`zui_reflect` and `zui_wire` (§19.14), and *(planned: stage 30)*
`zui_assist`, which names `zui_agent`, `zui_widgets` and
`zui_widgets_data` (§19.15), and `zui_appearance`, which names
`zui_design`, `zui_widgets` and `zui_widgets_data`, its tests
`zui_testing` too (§19.17), and `zui_profile` and `zui_stats` name
`zui_clock`, which names no module, and *(planned:
`32-stats:05-collection`)* `zui_app` names `zui_stats` (§19.18), and
*(planned: `33-adaptive:04-kept-panes`)* `zui_adaptive` names
`zui_widgets` and `zui_widgets_data`, its tests `zui_testing` and
`zui_design` too, and no module names `zui_adaptive` (§19.19). A module
may also import its own build options (`zui_tracy_options`,
`zui_profile_options`, `zui_stats_options`) and a third-party library it
binds, never another part of zui.

### 3.4 Build options

| Option | Default | Effect |
|---|---|---|
| `-Dzui-debug=bool` | `false` | `Id.of` keeps its name, so panics and diagnostics name elements, and each frame reports the input queries (§11.3) asked of an element with no hit region. Off, those paths are never analyzed. It is a build option, not a `Config` field, because ids are created outside any `Context`. |
| `-Dzui-profile=bool` | `false` | `zui_profile` collects (§19.12): its `Tracer` records zones, `zone(@src())` and `mark` record the application's, and `zui_app` writes a trace. Off, `zui_profile.Tracer` is `void` and every call compiles to nothing. |
| `-Dzui-agent=bool` *(planned: stage 29)* | `true` in Debug, `false` in the release modes | `zui_agent` builds (§19.14): `zui_app` attaches an agent when the run asks (`--agent`, `ZUI_AGENT`), and ids keep their names as with `-Dzui-debug`. Off, nothing of `zui_agent` is analyzed and `zui_app` opens no channel, so a release build reaches agents only through `zui_assist`'s grants. |
| `-Dzui-stats=off\|basic\|detailed` *(planned: `32-stats:05-collection`)* | `off` | `zui_app` writes each frame's statistics into a ring of shared memory that the viewer `zui-stats` reads (§19.18): `basic` what `zui_app` knows of the frame, `detailed` also each zone's time and the renderer's statistics. Off, nothing of them is compiled. |

Everything else is per-`Context` configuration (§4), the idioms and the
viewing distances a build includes among it (§19.19.1).

### 3.5 Targets

The core builds for every target Zig does, including 32-bit, big-endian,
`wasm32-freestanding` and freestanding embedded. It uses no OS API,
keeps no global state, never assumes `usize` is 64 bits, and can run
with `frames_in_flight = 1` on an `Io` that has no threads (§15). CI
builds a full frame for each of these classes.

---

## 4. Configuration

```zig
pub fn Context(comptime config: Config) type

pub const Config = struct {
    limits: Limits = .{},

    /// The text contract (§9.4). `void` removes `text` from the API.
    Text: type = void,
    /// The application's sources (§14). `void` generates nothing.
    Sources: type = void,
    /// Optional commands the renderer draws; the rest are lowered (§13.3).
    commands: CommandSet = .initEmpty(),

    ImageHandle: type = void,     // the renderer's image, e.g. a texture id; `void` removes `image`
    CustomData: type = void,      // what a self-drawn element carries, e.g. a 3D viewport's camera
    MaterialHandle: type = void,  // the renderer's shader or material
    FontId: type = u16,           // the renderer's font identifier, passed back in `MeasureKey`
    Color: type = zui.Color,      // `zui.Color` (RGBA8) or `zui.ExtendedColor` (HDR)
    extended_color: bool = false, // the renderer's `zui_extended_color`; without it the commands carry `zui.Color`
    /// Corner shapes the renderer draws; the rest are drawn round (§18.7).
    corner_shapes: CornerShapeSet = .initOne(.round),
    /// How the renderer shows a content stream (§16.9); empty removes `stream`.
    stream_paths: StreamPaths = .initEmpty(),

    /// How the application behaves (§19.19.2); with one, the choice is made at comptime.
    idioms: IdiomSet = .initOne(.desktop),                  // std.EnumSet(zui.Idiom)
    /// How far away it is looked at from (§19.19.3).
    distances: ViewingDistanceSet = .initOne(.desk),        // std.EnumSet(zui.ViewingDistance)

    features: Features = .{},
    /// Frames alive at once: one being declared plus those a renderer holds.
    frames_in_flight: u8 = 2,
};

pub const Limits = struct {
    max_elements: u32 = 4096,               // declared per frame
    max_depth: u16 = 64,                    // nesting of `open` inside `open`
    max_text_bytes: u32 = 64 * 1024,        // UTF-8 bytes of all `text` content, and of semantic labels and values and service calls, per frame
    max_render_commands: u32 = 8192,        // per frame
    max_effects: u32 = 256,                 // elements with effects per frame; past it, drawn without them
    state_slots: u32 = 1024,                // persistent `(id, type)` entries (§12); a power of two
    state_frames_until_eviction: u8 = 2,    // counted from the last frame its element was declared
    max_kept_subtrees: u8 = 0,              // hidden subtrees whose state is kept at once (§12); 0 compiles keeping out
    measure_cache_entries: u32 = 4096,      // the segment cache (§9.3); a power of two
    string_cache_entries: u32 = 1024,       // the whole-string cache (§9.3); a power of two
    max_input_contacts: u8 = 10,            // e.g. fingers, pens and mice touching or hovering at once
    max_events_per_frame: u16 = 256,        // input events kept from one record
    max_text_input_bytes: u16 = 256,        // typed and IME-committed text kept from one record
    max_dropped_path_bytes: u32 = 4096,     // paths of dropped files kept from one record; 0 keeps none
    parallel_measure_threshold: u32 = 256,  // cache misses in one frame before measuring in parallel
    parallel_measure_capacity: u32 = 4096,  // distinct misses one cold frame can batch
    exit_ghost_commands: u32 = 0,           // commands kept for exit animations, with up to max_text_bytes of their text; 0 compiles them out
    max_streams: u8 = 8,                    // content streams placed per frame (§16.9); ignored without stream_paths
    max_path_points: u32 = 0,               // points of all paths per frame, with as many verbs and weights, and kept for hit testing (§10.4); 0 compiles paths out
    max_paths: u32 = 256,                   // paths per frame (§10.4); ignored without max_path_points
    max_service_calls: u16 = 0,             // service calls per frame (§7.3), what they point to counted in max_text_bytes; 0 compiles `call` out
    max_glyphs: u32 = 64 * 1024,            // glyphs of one frame's text commands and `textRun`s (§9.4)
    run_cache_entries: u32 = 1024,          // the run cache (§9.3, §9.4); a power of two
    run_cache_glyphs: u32 = 64 * 1024,      // glyphs of the runs the run cache keeps
};

pub const Features = struct {
    semantics: bool = false,                          // the accessibility tree (§13.5)
    gestures: bool = true,                            // pan, zoom, drag, long press, double tap (§11.4)
    flex_wrap: bool = false,                          // `wrapChildren()` (§8.1)
    chrome_regions: bool = false,                     // `Frame.chromeRegions()`, a custom title bar (§13.4)
    safety_sweeps: bool = std.debug.runtime_safety,   // invariant checks at the end of `endFrame` (§20.1)
    nested_corners: bool = false,                     // `Decoration.nested_corners` (§18.7)
    trails: bool = false,                             // `Stroke.widths` and `Stroke.colors`, a width and a color at each point (§10.4)
    steady_place: bool = true,                        // `Element.steady`: what is pressed holds still (§8.3)
    directional_focus: bool = false,                  // a D-pad's and a remote's directions move focus (§11.2)
    /// The tracer contract (§16.5). `void` compiles tracing out.
    Tracer: type = void,
};
```

### 4.1 What comptime derives from `Config`

| Derived | From | Effect |
|---|---|---|
| element index type | `max_elements` | the smallest whole-byte unsigned integer that holds it (`u16` by default) |
| memory plan | every limit, every payload type | the offset of every array in the reservation, and `required_bytes`, as constants (§5) |
| `RenderCommand` | `commands`, `ImageHandle`, `CustomData`, `MaterialHandle`, `Color`, `stream_paths` | a union with exactly the variants this renderer draws (§13.1) |
| `FrameRecord`, `Deliveries`, `SourceField` | `Sources` | one delivery field per source, and a `FieldEnum` for `ui.source` (§14) |
| API surface | payload types, `Text`, `stream_paths`, `max_path_points`, `max_service_calls`, features | `image`, `custom`, `stream`, `streamInput`, `path`, `beginPath`, `call`, `text`, `semantics`, `chromeRegions`, `wrapChildren` and the gesture queries exist only when their type, paths, limit or feature is set; calling one that does not is a compile error naming the field to set |
| `Ui.Idiom`, `Ui.ViewingDistance` | `idioms`, `distances` | enums of exactly the tags included, so a `switch` over `ui.idiom()` names each and no other; with one tag, `ui.idiom()` is a constant and nothing resolves it (§19.19.2) |
| contract checks | `Text`, `Sources`, `Tracer` | run once, at instantiation, with exact messages (§16.1) |

### 4.2 Validation

Every check is a `@compileError` with an exact message, pinned by a
compile-error test:

- `"zui: limits.state_slots must be a power of two, got 1000"` (also
  `measure_cache_entries`, `string_cache_entries`);
- `"zui: frames_in_flight must be at least 1"`;
- `"zui: Color must be zui.Color or zui.ExtendedColor, got [4]u8"`;
- `"zui: commands includes .material but MaterialHandle is void"`;
- `"zui: corner_shapes does not include .round, which every other shape is drawn as"`;
- `"zui: stream() needs Config.stream_paths set to the paths your renderer shows a stream by"`,
  likewise `streamInput()`, and the rules of `stream_paths` (§16.9.8);
- `"zui: Decoration.nested_corners needs Config.features.nested_corners = true"`,
  inside Zig's error for the struct initialization (§18.7);
- `"zui: path() needs Config.limits.max_path_points above 0"`, likewise
  `beginPath()` (§10.4);
- `"zui: call() needs Config.limits.max_service_calls above 0"` (§7.3);
- `"zui: Stroke.widths needs Config.features.trails = true"`, likewise
  `Stroke.colors`, inside Zig's error for the struct initialization
  (§10.4);
- `"zui: a dash pattern has at most 8 lengths, got 9"`, from `Dashes.of`
  (§10.4);
- each API whose feature is off, naming the field to set:
  `"zui: semantics() needs Config.features.semantics = true"`,
  `"zui: manipulation() needs Config.features.gestures = true"`,
  `"zui: doubleTapped() needs Config.features.gestures = true"`,
  `"zui: pointerEvents() needs Config.features.gestures = true"`,
  `"zui: dropped() needs Config.features.gestures = true"`,
  `"zui: wrapChildren() needs Config.features.flex_wrap = true"`,
  `"zui: chromeRegions() needs Config.features.chrome_regions = true"`,
  `"zui: announce() needs Config.features.semantics = true"`,
  `"zui: semanticsUpdate() needs Config.features.semantics = true"`;
- the rules of `idioms`, `distances` and `max_kept_subtrees`
  (§19.19.10);
- every contract violation, in the form of §16.1.

Limit names in diagnostics come from `std.meta.FieldEnum(Limits)`, so a
message can never name a field that does not exist.

---

## 5. Memory

```zig
pub fn init(gpa: Allocator, io: Io, text: *config.Text) Allocator.Error!Self
pub fn initBuffer(buffer: []align(cache_line) u8, io: Io, text: *config.Text) error{BufferTooSmall}!Self
pub fn deinit(self: *Self, gpa: Allocator) void
pub const required_bytes: usize   // the size of the one reservation; what `initBuffer` needs
```

When `Text` is `void`, the `text` parameter is absent.

- **One reservation.** `init` makes exactly one allocation, of
  `required_bytes`, and `initBuffer` makes none, so a UI can live in a
  static buffer. The memory plan is a comptime table of offsets, so
  carving the buffer is a handful of constant additions.
- **What it holds:** `frames_in_flight` frame arenas, the state table,
  the measurement caches, the previous frame's interaction results, the
  pointer table, the relay buffer, and scratch stacks.
- **What `io` is for:** only zui's own work: waiting for a frame a
  renderer holds (§15.2) and measuring cold text in parallel (§15.3). An
  application with `frames_in_flight = 1` and no thread-safe text passes
  any `Io`, and nothing is called on it.
- **A frame touches only what it uses.** Arenas are reserved for the
  worst case, and reset in O(1) by resetting counters. The cost of a
  frame is proportional to what was declared, not to the limits.

### 5.1 Element storage

Per-frame elements are stored as structure-of-arrays in declaration
(pre-) order, so each pass streams only the fields it needs and the tree
needs no child or sibling links:

| Array | Type | Used by |
|---|---|---|
| `id` | `u64` | interaction, state, duplicate detection |
| `parent` | `ElementIndex` | every pass |
| `subtree_end` | `ElementIndex` | walking children, emission |
| `child_counts` | two `ElementIndex`: all children and those in the flow, side by side so declaration zeroes and counts them in one store | sizing, ids |
| `layout`, `decoration` | config reference (§10.3) | sizing, positioning, emission |
| `content` | tagged reference: none, text, image, custom, stream | text, emission |
| `flags` | `packed struct(u16)` | every pass |
| `size`, `min_size`, `position`, `content_size` | `[2]f32` each | layout, hit testing |

A parent's first child is the next element, and each child's next
sibling is `subtree_end[child]`:

```zig
var child = parent + 1;
while (child < frame.subtree_end[parent]) : (child = frame.subtree_end[child]) {
    visit(child);
}
```

Configs are stored once per kind and referenced, so an element without a
decoration costs no decoration memory.

---

## 6. The frame boundary

### 6.1 The loop

With `zui_app` (§19.5), the loop is one call:

```zig
pub fn main(init: std.process.Init) !void {
    try zui_app.run(App, init, .{ .title = "zui demo", .size = .{ 1280, 720 } });
}
```

Written by hand, it is the same steps, in this order:

```zig
while (host.zuiPoll(window, &builder)) {   // builder: a zui.RecordBuilder (§16.3)
    ui.beginFrame(&builder.recordWith(Ui.Deliveries), &app.sources);
    app.declare(&ui);
    const frame = ui.endFrame();
    try renderer.zuiSubmit(host.zuiSurface(window), frame);
    host.zuiApply(window, frame.requests());
    ui.release(frame);              // or from the render thread
    app.load(&ui, io);              // the loader: demand → work
    host.zuiWait(ui.nextFrame(&app.sources));
}
```

The loader runs after `endFrame`, so it sees the demand of the frame
just declared, and before the wait, so work it starts can wake the next
one. With many windows, each window is a context of its own, and the
loop polls each and waits once for all (§19.5).

**Who turns the loop.** The steps from the poll to the loader are one
turn, which never blocks; only the wait does. A host says who waits by
its loop half (§16.3): zui waits on a host that declares `zuiWait`, the
platform runs the loop of a host that declares `zuiRun` and calls zui
from its callbacks, and the application's own loop turns a host that
declares neither. `zui_app` gives each the same turn,
`zui_app.Session(App).step()`, which returns when it next wants to run:

```zig
while (try session.step()) |next| session.wait(next);            // zui owns the loop: what run does
const next = try driver.step() orelse return driver.stop();      // the platform owns it: in rAF, CADisplayLink, SDL_AppIterate
schedule(next);
if (try session.step()) |next| editor.redrawAt(next);            // the application owns it: in its own frame
```

### 6.2 The frame record

```zig
pub const FrameRecord = struct {   // a Context's is `Ui.FrameRecord`; `zui.FrameRecord` when Sources is void
    params: FrameParams,
    /// In arrival order. Valid until beginFrame returns.
    events: []const Event = &.{},
    /// Where the application's and an agent's events begin (§7.5); every event is the host's by default.
    origin_starts: OriginStarts = .{},
    /// Set to replay: each source takes its recorded delivery instead of swapping.
    deliveries: ?*const Deliveries = null,   // present only when Sources != void
    pub fn originOf(self: *const FrameRecord, index: usize) EventOrigin   // host, application or agent
};

pub const FrameParams = struct {
    now: Instant,              // the host's monotonic clock, read when the record was polled
    viewport: [2]f32,          // width and height, in layout units
    scale: [2]f32 = .{ 1, 1 }, // device steps per layout unit on each axis: a display's pixels, or a terminal's cells
    zoom: f32 = 1,             // the application's zoom, multiplied into layout
    predicted: ?Instant = null,   // when the host expects this frame on screen, from the surface's frame clock (§16.3)
    pub fn expectedOnScreen(self: FrameParams) Instant   // predicted, or now from a host that keeps no frame clock
};
```

- **Time is an instant, not a delta.** `ui.dt()` is derived from two
  records' instants. Deadlines (§6.6), velocities and gesture timers are
  in the same clock, so replay reproduces them exactly.
- **Two instants.** `now` is when the record was polled; `predicted` is
  when the frame drawn from it is expected on screen, which the host
  reads from the surface's frame clock (§16.3). Animation reads the
  predicted instant, through `expectedOnScreen()`: a tween, a spring and
  `ui.dt()` place each frame where it will be seen, so motion is even
  whenever input was polled. Timers, gestures and deadlines keep `now`,
  since they measure what the user did and when, not when it shows. A
  host without a frame clock leaves `predicted` null, and both read
  `now`. Both are in the record, so a replay moves as the run did.
- **Scale and zoom are parameters,** not callbacks, so a recorded frame
  carries everything its pixels depended on. Layout is in logical units;
  text is measured at `size × zoom`; snapping uses `scale × zoom`.
- **The scale is a step on each axis.** A display's pixels are square,
  so its host gives both axes the same scale. A terminal's step is its
  cell: its host declares `.{ 1.0 / 8.0, 1.0 / 16.0 }`, a cell of 8 × 16
  units, so the layout rounds to cells as it rounds to pixels, and the
  cell size has that one source.
- **The record is borrowed.** zui copies what it keeps (at most
  `max_events_per_frame` events and `max_text_input_bytes` of text);
  overflow is dropped and reported (§17.2).
- **Each event has an origin,** the host, the application or an agent,
  which the record builder sets and relay, replay, the wire and a
  recording keep (§7.5).

### 6.3 `beginFrame`

```zig
pub fn beginFrame(self: *Self, record: *const FrameRecord, sources: *config.Sources) void
pub fn tryBeginFrame(self: *Self, record: *const FrameRecord, sources: *config.Sources) error{NoFreeFrame}!void
```

With `Sources = void`, the `sources` parameter is absent; the variant is
chosen at comptime.

In order:

1. **Take a frame arena.** `beginFrame` waits for one if a renderer
   holds all of them (§15.2), which is zui's only wait. `tryBeginFrame`
   returns `error.NoFreeFrame` instead, for hosts that cannot block, and
   `hasFreeFrame()` says beforehand whether one would, so a loop that
   cannot block leaves input it could not declare with its host. Only
   the thread that begins frames takes one, so the answer holds until it
   begins one.
2. **Advance the state table's generation** and evict slots past their
   TTL (§12).
3. **Apply events in arrival order** (§7): environment changes, then
   pointer, key, text and action events against the previous frame's hit
   regions.
4. **Swap each source,** in `Sources` field order, in an `inline for`;
   or, when `record.deliveries` is set, inject each recorded delivery
   instead (§14.3). Refusals are added to the diagnostics.
5. **Relay.** If a relay listener is attached, it receives the applied
   record, with deliveries filled in (§6.8).

### 6.4 Declaration

The application calls the declaration API (§10). Declaration only
appends to arrays and reads: the previous frame's interaction results,
the current frame's swapped sources, and the state table. No layout
runs, and nothing it reads changes until the next `beginFrame`.

### 6.5 `endFrame` and the frame

```zig
pub fn endFrame(self: *Self) *const Frame
pub fn release(self: *Self, frame: *const Frame) void
```

`endFrame` checks the tree's balance, runs layout (§8), emits (§13),
sweeps the frame with `features.safety_sweeps` (§20.1), settles source
demand (§14.5), and returns the frame. **It always returns a usable
frame.** If a limit was exceeded, the part that fit was laid out, and
`frame.diagnostics` says what to raise; an application that wants an
error writes `try frame.diagnostics.check()`, which fails exactly when
`diagnostics.ok()` is false: `error.CapacityExceeded` for a limit, a
refused publish or unordered stacking contexts, `error.UnbalancedTree`
for an unbalanced tree, and `error.DuplicateId` for a duplicate id.

```zig
pub const Frame = struct {
    pub fn commands(self: *const Frame) []const RenderCommand
    pub fn hitRegions(self: *const Frame) []const HitRegion
    pub fn semantics(self: *const Frame) []const SemanticNode     // features.semantics: every node
    pub fn semanticsUpdate(self: *const Frame) *const SemanticsUpdate // features.semantics: what changed since the last update (§13.5)
    pub fn chromeRegions(self: *const Frame) []const ChromeRegion // features.chrome_regions: title bar, caption buttons, resize edges
    pub fn requests(self: *const Frame) HostRequests              // cursor, text input, window, popups, pointer lock, streams' placements (§7.3)
    pub fn inspect(self: *const Frame, index: ElementIndex) ElementView   // by declaration order, for inspectors
    pub fn elementCount(self: *const Frame) ElementIndex
    pub fn sweep(self: *const Frame) ?SweepFailure               // the first invariant broken (§20.1)
    diagnostics: Diagnostics,
    number: u64,                // frames since `init`, from 0
    params: FrameParams,        // the record's: what a renderer needs to draw at the right size and scale
};
```

Everything a frame references lives in its arena and stays valid until
`release`, which is a single atomic store and callable from any thread.

### 6.6 When the next frame is needed

```zig
pub const NextFrame = union(enum) {   // declared soonest first
    immediately,
    next_display_frame,   // when the surface's frame clock next takes a frame
    at: Instant,
    on_event,      // sleep until input or a `Waker` wakes the host
    pub fn sooner(self: NextFrame, other: NextFrame) NextFrame   // the one that comes first
};
pub fn nextFrame(self: *const Self, sources: *const config.Sources) NextFrame   // `sources` absent when Sources is void
pub fn requestFrame(self: *Self) void
pub fn requestFrameAt(self: *Self, instant: Instant) void   // e.g. the caret's next blink
```

`nextFrame` is `.immediately` when a source has something not yet
swapped (§14.4); otherwise `.next_display_frame` when a frame was
requested, as a running animation requests one each frame; otherwise
`.at` the earliest of every `requestFrameAt`, running momentum, and
pending long-press and double-tap timers; otherwise `.on_event`. The
host sleeps accordingly, so an idle UI uses no CPU, a blinking caret
costs one frame per blink, and an animation draws one frame for each
display refresh and no more.

- **At the next display frame.** A host with a frame clock (§16.3) ends
  a `.next_display_frame` wait when the surface can next take a frame:
  when the frame before it has been shown, or the display's next refresh
  for a surface with none in flight. It waits no longer than that, and a
  hidden surface, which takes no frames, waits as for `.on_event`. A
  host without a frame clock treats it as `.immediately`.
- **Input waits for the surface.** Input draws no faster than the
  display shows frames. While a surface cannot take a frame, because the
  frame before is not yet shown, input that arrives for it stays in its
  record, moves merged as §7.1 coalesces them, and ends the wait only
  when the surface can take a frame, whatever `NextFrame` the wait was
  given (§16.3). With no frame in flight, any input, a press, a release,
  a key or text as much as a move, ends an idle wait at once, so input
  is never shown more than one refresh late; a press and a release that
  arrive within one refresh are one record and still make a click.
- **The soonest of several.** A loop that waits on more than one, as a
  host with many windows does, or a host that folds in when its `Io`'s
  tasks next wake (§16.3), keeps `sooner` of them. The next display
  frame counts as sooner than any instant, since a frame drawn before it
  would not be seen before it; so a wake folded in as `.at` may be late
  by up to one refresh.
- **A redraw request is an event.** When the platform asks for the
  surface to be drawn again, as after it was uncovered or its contents
  were lost, the host appends `.redraw` to the next record (§7.1) and
  ends the wait, so the frame is declared and drawn like any other and
  relays and replays with it.

`nextFrame` takes the sources, as `beginFrame` does, because zui holds
no pointer into them between frames (§14.1), and it is called after the
loader, whose publishes must count.

### 6.7 One frame of latency

Interaction queries answer for the **previous** frame's layout, because
a click is resolved against what was on screen when the user clicked.
Declaration therefore never waits for layout, and styles can depend on
interaction before the element is declared. What adapts to its size does
not read `rectOf`, which has no answer in its first frame and last
frame's after a resize: `zui_adaptive` hands each pane its exact width
and height before its content is declared (§19.19.4), and a panel beside
another element names the sides it may take, `Floating.beside`, for the
layout to choose from once it knows the panel's size (§8.4). A mark
along a length is a `percent` or a weight of it, room for a scrollbar is
asked for with `padWhenOverflowing`, and a list keeps its field's width
with `keepAsWideAs` (§8.1), each settled in the frame that declares it.
What is left for `rectOf` is pointer mathematics, revealing a row and
choosing the rows a list declares.

### 6.8 Relay, replay and determinism

```zig
pub fn relayTo(self: *Self, listener: ?Ui.Relay) void   // Ui.Relay is zui.Relay(Ui.FrameRecord); null detaches

pub fn Relay(comptime Record: type) type {   // as `Waker`: the listener's pointer, passed back
    return struct { context: *anyopaque, relayFn: *const fn (*anyopaque, *const Record) void };
}
```

- **Relay.** A listener receives each applied record during
  `beginFrame`, after the sources swap: its parameters, the events zui
  kept (at most `max_events_per_frame`), and the deliveries each source
  reported through `zuiDelivery`, or, in a replay, the record's own. The
  record is valid only during the call; a listener copies what it keeps,
  and a slow listener buffers on its own side. With no listener, nothing
  is copied; the deliveries are filled in the context's reservation, so
  relaying allocates nothing either way.
- **Replay.** Feeding recorded records back, with `deliveries` set,
  drives declaration to the same commands. No loader runs during replay,
  and declaration starts no work (§14.1), so replay does no real I/O.
- **The application's side.** Replay is exact if declaration reads the
  outside world only through the record and its sources: no clock,
  random number or file read that bypasses them, and no state its own
  work keeps outside its sources, such as a count of loads finished. A
  source delivers whatever its view shows that the loader changed
  between frames, as `KeyedLoads` delivers the keys loading. This is
  documented, not enforced. Text measurement is the one outside call
  during a frame; it is deterministic for a given set of fonts, which
  the wire format fingerprints (§19.6).
- **Windows.** Opening and closing windows is in no record: each
  window's context relays and replays its own records, and a replay
  opens no window.

---

## 7. Input and environment

*The vocabulary of the second breaking change (`20-input:01-contract`).
The core, the modules and the wire adopt it in
`20-input:02-core-modules-adopt`, the hosts in
`20-input:04-hosts-adopt`, and the settings came with
`20-input:05-system-settings`; ARCHITECTURE.md §7 lists what the code
does not carry yet.* Each part names the facility it maps to on Windows,
Wayland, X11, the web, Android and iOS. A host reports what its platform
gives and leaves the rest at its default; nothing here needs a later
change to the record's shape for a desktop, a phone or a game.

### 7.1 Events

```zig
pub const Event = union(enum) {
    pointer_down: PointerButton,
    pointer_up: PointerButton,
    pointer_move: PointerMove,      // with coalesced history, and the device's relative motion
    pointer_cancel: PointerId,      // the OS took the pointer
    pointer_leave: PointerId,       // a hovering pointer left the surface
    wheel: Wheel,                   // a delta in layout units, lines, pages or wheel steps, with its phase
    os_gesture: OsGesture,          // a touchpad's pinch, swipe or hold that the OS recognized
    key_down: KeyEvent,
    key_up: KeyEvent,
    text: []const u8,               // committed UTF-8, put at the caret over the selection
    composition: Composition,       // IME preedit text, its caret and the clause being converted
    text_edit: TextEdit,            // a change the host made to the text-input session's field (§7.4)
    gamepad: GamepadEvent,          // a pad connected or gone, or a button or an axis that changed
    action: ActionEvent,            // an assistive technology's request, naming an element id (§13.5)
    environment: EnvironmentChange,
    drag_over: DragOver,            // data from outside the window entering, moving over or leaving it
    data_dropped: DataDropped,      // files, granted files, text or links dropped from outside
    popup_placed: PopupPlaced,      // where the host put a popup surface (§7.3)
    popup_closed: u64,              // the host closed a popup surface, by its element's id hash
    lifecycle: Lifecycle,           // suspend, resume, background, foreground, terminate request, low memory
    redraw,                         // the platform asks for the surface again (§6.6)
};

pub const Pointer = struct {
    id: PointerId,
    kind: PointerKind,              // mouse, touch, pen, or eraser: a pen's other end
    position: [2]f32,               // layout units, from the surface's top-left
    at: Instant,                    // when the host received it, not when zui applied it
    buttons: Buttons = .{},         // every button held once this event has applied
    modifiers: Modifiers = .{},     // as held at this event
    pressure: f32 = 1,              // 0 to 1; 1 for devices without pressure
    tilt: [2]f32 = .{ 0, 0 },       // a pen's tilt from vertical, in radians, on x and y
    twist: f32 = 0,                 // a pen's rotation about its own axis, in radians, clockwise
    contact: [2]f32 = .{ 0, 0 },    // a touch's width and height, in layout units; 0 where unknown
};
pub const PointerButton = struct { pointer: Pointer, button: Button = .primary };
pub const PointerMove = struct { pointer: Pointer, relative: ?RelativeMotion = null };
/// The device's own motion since the last move, which keeps coming at a screen's edge and while the pointer is locked (§7.3).
pub const RelativeMotion = struct { delta: [2]f32, accelerated: bool };   // layout units; whether the system's pointer acceleration is in it
/// Past `forward`, numbered as the platform numbers them; a pen's barrel button is `secondary`.
pub const Button = enum(u5) { primary, secondary, middle, back, forward, _ };
pub const Buttons = packed struct(u32) { mask: u32 = 0 };   // of(&.{ .primary }), contains, with, without, isEmpty

pub const Wheel = struct {
    position: [2]f32,               // layout units, from the surface's top-left
    delta: [2]f32,                  // positive moves the view down and to the right
    unit: WheelUnit = .units,       // units: layout units, precise; lines; pages; steps: a wheel's notches, fractions on a high-resolution wheel
    phase: WheelPhase = .none,      // none, began, moved, ended, momentum, momentum_ended: a touchpad's, where the platform says
    device: WheelDevice = .unknown, // unknown, wheel or touchpad
    modifiers: Modifiers = .{},
    at: Instant,
};

pub const OsGesture = struct {
    kind: enum { pinch, swipe, hold },
    phase: enum { began, changed, ended, cancelled },
    position: [2]f32,               // the fingers' centroid, in layout units
    fingers: u8,
    scale: f32 = 1,                 // a pinch's, since it began
    rotation: f32 = 0,              // a pinch's, since it began, in radians, clockwise
    translation: [2]f32 = .{ 0, 0 },   // the centroid's motion since the last event, in layout units
    modifiers: Modifiers = .{},
    at: Instant,
};

pub const KeyEvent = struct {
    key: Key,                       // logical: what the keyboard's layout makes of it
    physical: PhysicalKey = .unidentified,   // where it is: by its position on a US keyboard, whatever the layout
    modifiers: Modifiers = .{},     // as held at this event
    repeat: bool = false,           // made by the platform's key repeat, or the host's where it repeats keys itself
    scancode: u32 = 0,              // the platform's own code, opaque, for a key neither enum names
    at: Instant,                    // when the host received it
};
pub const Modifiers = packed struct(u8) {
    shift: bool = false, control: bool = false, alt: bool = false, super: bool = false,
    alt_graph: bool = false,        // AltGr, which a Windows layout reports as Control and Alt together
    caps_lock: bool = false, num_lock: bool = false,   // locks on, not keys held
    _: u1 = 0,
    pub fn held(self: Modifiers) Modifiers   // shift, control, alt and super alone: what a chord compares
};
```

```zig
pub const GamepadEvent = struct {
    pad: GamepadId,                 // enum(u8): the host's number for a pad while it stays connected
    change: union(enum) {
        connected: GamepadInfo,     // its vendor and product, whether it has the standard layout, and whether it rumbles
        disconnected,
        button: struct { button: GamepadButton, value: f32 },   // 0 to 1; a digital button only 0 or 1
        axis: struct { axis: GamepadAxis, value: f32 },         // −1 to 1, positive right and down
    },
    at: Instant,
};
pub const GamepadInfo = struct { vendor: u16 = 0, product: u16 = 0, standard: bool, rumble: bool };
pub const GamepadButton = enum(u8) { south, east, west, north, left_shoulder, right_shoulder, left_trigger, right_trigger,
    back, start, left_stick, right_stick, dpad_up, dpad_down, dpad_left, dpad_right, guide, misc, _ };
pub const GamepadAxis = enum(u8) { left_x, left_y, right_x, right_y, _ };

pub const DragOver = struct {
    phase: enum { entered, moved, left },
    position: [2]f32,               // layout units, from the surface's top-left
    kinds: DataKinds,               // std.EnumSet(DataKind): what the drag offers
    modifiers: Modifiers = .{},     // which the platform reads as copy, move or link
    at: Instant,
};
pub const DataDropped = struct {
    position: [2]f32,
    items: []const u8,              // each item: its DataKind as one byte, its UTF-8, then a 0 byte
    at: Instant,
    pub fn iterator(self: DataDropped) DataItems   // next() ?DataItem: .{ .kind, .bytes }
};
/// A path; a grant, the host's name for a file the platform lent the application, opened through the host; text; a link.
pub const DataKind = enum(u8) { path, grant, text, uri };
pub const PopupPlaced = struct { id: u64, origin: [2]f32, size: [2]f32 };   // in the window's layout units
pub const Lifecycle = enum { @"suspend", @"resume", background, foreground, terminate_requested, low_memory };

pub fn dataDropped(self: *const Self) []const DataDropped     // this frame's, in order
pub fn gamepadEvents(self: *const Self) []const GamepadEvent  // this frame's, in order
pub fn osGestures(self: *const Self) []const OsGesture        // this frame's, in order
pub fn lifecycle(self: *const Self) std.EnumSet(Lifecycle)    // what the OS reported this frame
```

`Key` names what a layout makes of a key: the letters, digits and
punctuation of a US layout, which other layouts map their own onto as
each platform does; Tab, Enter, Escape, Space, Backspace, Delete,
Insert; the arrows, Home, End, Page Up and Page Down; the modifiers and
the locks; the keypad's digits, operators, decimal, Enter and Equals; F1
to F24; Print Screen, Scroll Lock, Pause, the menu key; the media keys,
play and pause, stop, next and previous track, volume up, down and mute;
the browser's back and forward; and `unidentified`. `PhysicalKey` is
`enum(u16)`, each value the key's USB HID usage on the keyboard page and
each name the UI Events `code` in snake case (`key_w`, `digit_1`,
`shift_left`, `numpad_enter`, `intl_backslash`), so a binding by
position holds across layouts and is the same number on the wire on
every platform.

The rules:

- **Events apply in order.** A press and release in one frame is a
  click; "release, then a new touch" is handled in that order.
- **Moves coalesce per pointer.** Only the last move before another
  event of the same pointer is hit-tested; earlier ones are history, for
  velocity, and their relative motion is summed. A mouse reporting at 8
  kHz costs one hover hit test per pointer per frame.
- **Velocity uses the events' instants,** never a clock read in the
  frame.
- **Touch never hovers.** Mouse and pen hover while over the surface.
- **The pointer table** has `max_input_contacts` slots. A contact beyond
  it is ignored until a slot frees, as digitizers do.
- **Every button counts.** `click(id)` (§11.1) reports a click of any
  button, with the button and the modifiers held at its press, so a
  table adds to a selection with Control and selects a range with Shift;
  `clicked` and `pressed` stay the primary button's, and a secondary
  click is also a context request (§11.3). The core counts a second
  click within `Environment.double_click_seconds` and
  `double_click_distance` as a double click; no host counts clicks.
- **A wheel is scaled by the core.** `units` scroll as given; `steps`
  scroll `Environment.wheel_scroll` lines or a page each; `lines` are
  the system's UI font's line height, taken as 4/3 of its size, since
  the core does not measure the system's own face, and 40/3 layout units
  while the host reports no UI font, so three lines a step scroll 40 as
  before; `pages` are the scroll container's viewport. A wheel that
  reports its phases is not given the core's own momentum: the platform
  sends its own as `momentum`. Control held over a region that accepts
  zoom scales the innermost one about the wheel, as a touchpad's pinch
  arrives on a platform that sends it as a wheel: by 1.2
  (`Wheel.zoom_per_step`) for a step, three lines or a page, and by a
  factor of e for 100 `units`, as a browser writes a pinch. One event of
  `units` is at most a step unless its device is a touchpad or it has a
  phase, since a mouse's notch may arrive as a hundred units. Momentum
  never zooms, and over nothing that zooms Control and the wheel scroll.
- **An OS gesture is touchpad input.** A pinch zooms the innermost
  region under its position that accepts zoom, as two touches would: the
  region it began on takes its scale, rotation and translation until it
  ends, wherever its position goes. The event that ends or cancels it
  changes nothing, since a platform may not repeat its scale there. A
  hold or a pinch stops momentum under it; `osGestures()` gives every
  one for the application's own use, a three-finger swipe among them.
  Touches the OS did not recognize stay pointer events.
- **Keys carry both names.** `key` is for shortcuts and text navigation,
  `physical` for games and bindings by position. The keypad's Enter is
  `numpad_enter`, and activates, submits and adds a line wherever Enter
  does: `keyPressed` and `chordPressed` asked for `enter` match it too,
  and asked for `numpad_enter` match it alone. `chordPressed` compares
  `key` and the four modifiers shift, control, alt and super, never the
  locks, and `physicalKeyPressed` compares `physical` alone. A key the
  input method took is not reported; what it makes arrives as `text`,
  `composition` or `text_edit`.
- **Gamepads are devices, and still navigate.** A pad's buttons and axes
  arrive as their values change, which a host that samples the device,
  as XInput and the browser's Gamepad API have it, makes by comparing
  samples, as `zui.InputSampler` does. The core keeps no pad's state; a
  game keeps what it needs in `state(id, T)`. On a pad of the standard
  layout, a press of the D-pad moves focus as the arrow keys do, `south`
  activates as Enter does and `east` dismisses as Escape does, each
  press once (§11.2, §11.3), so the widgets work from a sofa.
- **Sampled input** (a library that reports only current state) goes
  through `zui.InputSampler`, which turns successive states into events.
- **A drop is data, not only paths.** While data from outside is dragged
  over the surface, `drag_over` reports it, and the frame says what a
  drop there would do (`HostRequests.drop`, §7.3). Every `entered` is
  followed by a `left`, a drop's too: the drag ends before its
  `data_dropped`, whose data may come later, or never. A drop's items
  are copied whole into `max_dropped_path_bytes`; an item that does not
  fit is dropped and reported (§17.2). zui does not hit-test a drop: the
  application compares its position with `rectOf`. A `grant` is opened
  through the host, never as a path.
- **Lifecycle.** `background` is sent when no window of the application
  can be seen, and `foreground` when one can again: on a phone the
  process may be ended without another event after `background`, so it
  is the last moment to keep state. `suspend` and `resume` are the
  machine sleeping and waking, and `low_memory` asks the application to
  free what it can. Losing keyboard focus is
  `Environment.window_focused`, not a lifecycle event.
- **A terminate request ends the window.** The host delivers
  `.terminate_requested` in one record, so the application can save, and
  its next `zuiPoll` returns false: the OS default, with one frame to
  react. When the system calls off what caused the request, such as a
  session's end, a request not yet polled is taken back and the window
  goes on, while one already polled still ends it.
- **A record builder copies.** `RecordBuilder.append` copies the bytes
  an event points to, text cut at a character and dropped items whole,
  into the builder's text buffer, so a host appends from its own
  buffers.

| Event | Windows | Wayland | X11 | The web | Android | iOS |
|---|---|---|---|---|---|---|
| pointer, buttons and modifiers | `WM_POINTER*`, with `GetKeyState` | `wl_pointer`, `wl_touch`, `zwp_tablet_v2` | XInput2 `XI_ButtonPress`, `XI_Motion`, `XI_Touch*` | Pointer Events, `buttons`, `getModifierState` | `MotionEvent`, `getButtonState`, `getMetaState` | `UITouch`, `UIEvent.buttonMask`, `modifierFlags` |
| relative motion | raw input, `WM_INPUT` | `zwp_relative_pointer_v1` | XInput2 `XI_RawMotion` | `movementX`, `movementY` | `AXIS_RELATIVE_X` under pointer capture | `GCMouse` |
| wheel, unit and phase | `WM_MOUSEWHEEL`, `WM_MOUSEHWHEEL` in steps of 120 | `wl_pointer.axis_value120`, `axis_source`, `axis_stop` | buttons 4 to 7, XInput2 scroll valuators | `WheelEvent.deltaMode` | `AXIS_VSCROLL`, `AXIS_HSCROLL` | `UIPanGestureRecognizer` with `allowedScrollTypesMask` |
| OS gesture | a precision touchpad's pinch as Control and wheel; `WM_GESTURE` | `zwp_pointer_gestures_v1` | XInput 2.4 `XI_GesturePinch*`, `XI_GestureSwipe*` | Safari's `gesturechange`; Chromium's pinch as Control and wheel | none: touches stay pointers | `UIPinchGestureRecognizer`, `UIRotationGestureRecognizer` on a trackpad |
| logical key | `WM_KEYDOWN`'s virtual key, `ToUnicodeEx` | xkbcommon's keysym | xkbcommon's keysym, XKB | `KeyboardEvent.key` | `KeyEvent.getKeyCode` | `UIKey.charactersIgnoringModifiers`, `keyCode` |
| physical key | the scan code in `lParam`, with its extended bit | the evdev code | the X keycode less 8 | `KeyboardEvent.code` | `KeyEvent.getScanCode` | `UIKey.keyCode`, a HID usage |
| text, composition, edits | TSF; IMM32's `WM_IME_COMPOSITION` | `zwp_text_input_v3` | IBus over D-Bus, or XIM | `EditContext`, or a hidden field's `beforeinput` and `composition*` | `InputConnection` | `UITextInput` |
| gamepads | GameInput, or XInput and Windows.Gaming.Input | evdev, found by udev | evdev, found by udev | the Gamepad API | `InputDevice.SOURCE_GAMEPAD`, `KEYCODE_BUTTON_*`, `AXIS_*` | GameController's `GCExtendedGamepad` |
| drag over and drop | `IDropTarget` | `wl_data_device` | XDND | `dragenter`, `dragover`, `drop`, `DataTransfer` | `View.OnDragListener`, `DragEvent` | `UIDropInteraction` |
| popup placed and closed | the host's own placement | `xdg_popup.configure`, `popup_done` | the host's own placement | none: popups stay layers | `PopupWindow` | none: popups stay layers |
| lifecycle | `WM_POWERBROADCAST`, `WM_SIZE` minimized, `WM_CLOSE`, `CreateMemoryResourceNotification` | logind's `PrepareForSleep`, `xdg_toplevel`'s `suspended`, `close` | logind's `PrepareForSleep`, `_NET_WM_STATE_HIDDEN`, `WM_DELETE_WINDOW` | `visibilitychange`, `freeze`, `resume`, `pagehide` | `onStop`, `onStart`, `onTrimMemory`, `onDestroy` | `sceneDidEnterBackground`, `sceneWillEnterForeground`, `didReceiveMemoryWarning`, `applicationWillTerminate` |
| redraw | `WM_PAINT` | a configure, or a buffer released unshown | `Expose` | a lost and restored WebGL context | `surfaceRedrawNeeded` | `setNeedsDisplay` from the system |

### 7.2 Environment

```zig
pub const Environment = struct {
    theme: Theme = .light,                          // enum { light, dark }
    contrast: Contrast = .normal,                   // enum { normal, high }
    reduced_motion: bool = false,   // the system asks for less motion: `ReducedMotion.all` while `reduced_motion_choice` is null
    reduced_transparency: bool = false,
    text_scale: f32 = 1,            // the user's text size preference, e.g. 1.25; applied by skins, not by layout
    locale: Locale = .default,      // a BCP 47 tag of up to 23 bytes, e.g. "fr-CA"; zui_locale reads it (§19.13)
    direction: ReadingDirection = .left_to_right,   // the language's, which the root's `mirrored = .inherit` follows
    hour_cycle: ?HourCycle = null,  // h12 or h23, where the user chose one over the locale's
    first_weekday: ?Weekday = null, // where the user chose one over the locale's
    hdr_headroom: f32 = 1,          // display peak over SDR white, e.g. 4; 1 is an SDR display
    power: Power = .plugged,                        // enum { plugged, battery, saver }
    accent: ?Color = null,          // the user's accent color in the OS, where it has one
    ui_font: UiFont = .{},          // the system's UI font: a family name of up to 63 bytes and a size in layout units; empty for the skin's

    window_focused: bool = true,    // the OS window has keyboard focus, not an element
    window_state: WindowState = .normal,   // normal, maximized, fullscreen or minimized
    system_material: bool = false,  // the window shows the system's material where nothing is drawn
    system_material_range: ?ColorRange = null, // .{ .darkest, .lightest }: what the material may come to over any desktop; null for any color (§16.3)
    custom_title_bar: bool = false, // the application draws the title bar (§13.4)
    popup_surfaces: bool = false,   // the host makes a popup a surface of its own (§7.3)
    pointer_lock: PointerLock = .none,      // the lock the host holds now: none, locked or confined (§7.3)
    stream_layers: StreamLayers = .{},      // .{ .above, .below }: the content streams' layers the host can place now (§16.9)

    safe_area: Insets = .{},        // from each edge, in layout units: what cutouts, rounded corners and the system's bars cover
    keyboard_area: ?Rect = null,    // what an on-screen keyboard covers, in the surface's layout units; null while none shows
    pointing: Pointing = .{},       // how the user points: the primary pointer's accuracy and hover, and any pointer's
    device: Device = .unknown,              // a guess: unknown, computer, phone, tablet, handheld or television
    device_mode: DeviceMode = .unknown,     // how its user has set it up: unknown, desk, slate or console
    idiom_choice: ?Idiom = null,            // the user's, sent by the application and never by a host (§19.19.2)
    viewing_distance: ViewingDistance = .desk,   // hand, desk or room
    fold: ?Fold = null,                     // the fold or hinge across the window; null where there is none
    monitors: Monitors = .{},               // how many there are, and which the window is on
    assistive_technology: bool = false,     // a screen reader or another client of the accessibility API listens (§13.5)

    double_click_seconds: f32 = 0.3,        // the longest wait between two clicks or taps of one double click
    double_click_distance: f32 = 8,         // layout units the second may land from the first
    drag_threshold: f32 = 8,                // layout units a press moves before it drags or pans
    long_press_seconds: f32 = 0.5,
    caret_blink_seconds: f32 = 0,           // each half of a blink; 0 holds the caret steady
    wheel_scroll: WheelScroll = .{ .lines = 3 },   // what a wheel step scrolls: a number of lines, or a page
    key_repeat_delay_seconds: f32 = 0.5,    // for what the application repeats itself, as a held stepper
    key_repeat_interval_seconds: f32 = 0.033,      // 0 where keys do not repeat
    scroll_bars: ScrollBars = .overlay,     // always, or overlay: shown while scrolling
    reduced_motion_choice: ?ReducedMotion = null,  // the user's degree, sent by the application and never by a host; null follows `reduced_motion`

    pub fn reducedMotion(self: *const Environment) ReducedMotion  // the choice, else `all` or `none` as the system asks
    pub fn dropsMotion(self: *const Environment, pace: zui.motion.Pace) bool  // a motion of `pace` lands at once (§19.9)
};
/// How much motion the user drops: `some` drops `slow` motion, `most` `standard` too, `all` every motion.
pub const ReducedMotion = enum(u8) { none, some, most, all };   // drops(pace)
pub const Insets = struct { top: f32 = 0, right: f32 = 0, bottom: f32 = 0, left: f32 = 0 };
pub const Pointing = packed struct(u8) {
    fine: bool = true,              // the primary pointer is a mouse, a touchpad or a pen; false for a finger or none
    hover: bool = true,             // the primary pointer can hover
    any_fine: bool = true, any_coarse: bool = false, any_hover: bool = true,
    _: u3 = 0,
};
pub const Device = enum(u8) { unknown = 0, computer = 1, phone = 2, tablet = 3, handheld = 4, television = 5 };
/// desk: a keyboard attached, or docked; slate: the keyboard detached or folded away; console: a mode driven by a controller or a remote.
pub const DeviceMode = enum(u8) { unknown = 0, desk = 1, slate = 2, console = 3 };
pub const Idiom = enum(u8) { desktop = 0, touch = 1, controller = 2 };
pub const ViewingDistance = enum(u8) { hand = 0, desk = 1, room = 2 };
pub const Fold = struct {
    area: Rect,                     // what it covers, in the surface's layout units; zero across for a crease that hides nothing
    half_open: bool = false,        // bent, as a book or a laptop; false while flat
    separates: bool = false,        // the two sides read as two screens: a hinge between panels, or a screen that is bent
    pub fn parts(self: Fold) enum { side_by_side, above_and_below }   // above_and_below where the area is wider than tall
};
/// A monitor by its place in the host's order, the primary first where the platform has one; it may change when one is plugged in.
pub const MonitorIndex = enum(u8) { first = 0, _ };
pub const Monitors = struct { count: u8 = 1, current: MonitorIndex = .first };

/// One field's new value: `.{ .environment = .{ .theme = .dark } }`.
pub const EnvironmentChange = union(enum) { theme: Environment.Theme, contrast: Environment.Contrast, ... };

pub fn environment(self: *const Self) *const Environment
pub fn mirrored(self: *const Self) bool   // the element open now, as layout will resolve its `mirrored`
```

The environment is state the core keeps; `EnvironmentChange` events
update it, one field each, so a record carries only what changed, and
the change applies before the declaration of the frame that carries it.
`ui_font`'s change, a `UiFontChange` of `family` and `size`, carries the
family name as a slice, which the record builder copies, so no event
holds the name inline; a longer name is cut at a character. Skins,
motion and widgets read the environment, which is how a theme follows
the system's dark mode and an animation honors reduced motion.
`ReadingDirection` holds only left to right and right to left, so it is
not `Layout`'s `Direction`, which also flows top to bottom. An
application on `zui_locale` declares its root's `mirrored` from the
language it shows, which need not be the system's (§19.13.5). So a
widget that places or steers by arithmetic of its own, a sliding thumb
or the arrow keys of a calendar, never reads the environment's
`direction`: it reads `mirrored()`, the innermost `mirrored` that is not
`.inherit` among the open element and its ancestors, or else the
environment's `direction`, so it mirrors exactly where its layout does.

- **The settings are the user's.** The core's gestures read the double
  click, the drag threshold and the long press from here (§11.4), and
  the widgets the caret's blink, the wheel's step, key repeat, the
  scroll bars and the UI font, so an application follows the system
  without code of its own. *(Planned for the UI font:
  `12-font-system:06-system-font-fallback`.)* Each default is what zui
  used before the host reported one, so a host that reports none changes
  nothing, and a host sends no setting its platform does not give. A
  focused field's caret blinks while its window has focus and nothing is
  being composed, starting again, shown, at each edit or move, and asks
  for a frame only when it flips; a steady one asks for none. A held
  stepper button steps again after the key repeat's delay and at each
  interval. `11-polish:51-follow-the-system` lets the user fix any of
  them.
- **Insets and the keyboard.** `safe_area` is what an application keeps
  its controls out of, as a phone's notch; `keyboard_area` is what an
  on-screen keyboard covers, so the focused field can be scrolled into
  the rest. Both are zero or null on a desktop without them.
- **How the user points** is CSS's `pointer`, `hover`, `any-pointer` and
  `any-hover`: a skin makes targets larger when `fine` is false and
  shows on press what it would show on hover when `hover` is false.
- **What the device is, and how it is set up,** are two facts. `device`
  is the host's guess, which sets defaults and chooses no layout;
  `unknown` is a good answer. `device_mode` changes only when the user
  does something to the device on purpose: detaches its keyboard, docks
  it, enters a console's mode. It is state, as every field here is, and
  not an event of its own, so a frame that starts late still knows it. A
  host turns its platform's signals into the one value, and never
  derives it, or `device`, from a window's size, a zoom or which pointer
  was used last. A host that knows either reports it in the window's
  first record, with `pointing`, so the first frame is right. An
  application that knows more than its host, as one that links a
  platform's SDK does, appends the fact itself (§7.5). The core resolves
  the idiom from them (§19.19.2). *(Planned: the idiom and the hosts'
  reports, `33-adaptive:02-device-facts`.)*
- **The viewing distance** is `hand` for a phone, a tablet or a handheld
  in use, `room` for a television, and `desk` otherwise.
- **The fold** is one: where a device has two, the host reports one that
  separates over one that does not, then the one nearest the window's
  middle.
- **Monitors** are for choosing where fullscreen goes (§7.3). A host
  that cannot count them reports one.
- **What a design follows.** `zui_design` reads the theme, contrast,
  reduced transparency, text scale, reduced motion, accent and pointing
  as the needs of §18.3, each as a description in `zui_design.settings`
  says (§18.10), so a field the environment gains that a need follows is
  described there once. Reduced motion follows `reduced_motion` as `all`
  where the system asks and `none` where it does not. `contrast` stays
  the two levels a system reports; the dial a user turns is
  `zui_design`'s. Until the environment reports pointing, the pointer
  need follows `fine`.
- **The window's own state.** A custom title bar shows restore while
  `window_state` is `maximized`, and leaves itself out while it is
  `fullscreen`. A minimized window is `minimized` whatever it will be
  restored to, and a fullscreen one `fullscreen` also while maximized.
  Wayland never says that a window is minimized.

| Field | Windows | Wayland | X11 | The web | Android | iOS |
|---|---|---|---|---|---|---|
| `theme`, `contrast`, `reduced_motion`, `reduced_transparency`, `accent` | `UISettings`, `SPI_GETHIGHCONTRAST`, `SPI_GETCLIENTAREAANIMATION`, `EnableTransparency` | the settings portal's `color-scheme`, `contrast`, `accent-color`; GNOME's `enable-animations` | the settings portal, as on Wayland | `prefers-color-scheme`, `prefers-contrast`, `prefers-reduced-motion`, `prefers-reduced-transparency` | `Configuration.uiMode`, `isHighTextContrastEnabled`, `ANIMATOR_DURATION_SCALE` | `UITraitCollection`, `UIAccessibility.isReduceMotionEnabled`, `isReduceTransparencyEnabled` |
| `text_scale`, `ui_font` | `UISettings.TextScaleFactor`; `SPI_GETNONCLIENTMETRICS`'s message font | GNOME's `text-scaling-factor`, `font-name` | as on Wayland | none: zoom is the page's | `Configuration.fontScale` | `preferredContentSizeCategory`, `UIFont.preferredFont(forTextStyle:)` |
| `locale`, `direction`, `hour_cycle`, `first_weekday` | `GetUserDefaultLocaleName`, `LOCALE_STIMEFORMAT`, `LOCALE_IFIRSTDAYOFWEEK` | the locale's environment, GNOME's `clock-format`, `LC_TIME`'s `first_weekday` | as on Wayland | `navigator.language`, `Intl.Locale`'s `getWeekInfo`, `hourCycles` | `LocaleList`, `DateFormat.is24HourFormat`, `Calendar.getFirstDayOfWeek` | `Locale.current`, `DateFormatter.dateFormat(fromTemplate: "j")`, `Calendar.firstWeekday` |
| `hdr_headroom`, `power` | `DXGI_OUTPUT_DESC1`, `GetSystemPowerStatus` | `wp_color_management_v1`; UPower | UPower | `dynamic-range`; the Battery API where offered | `Display.getHdrSdrRatio`, `PowerManager.isPowerSaveMode` | `UIScreen.potentialEDRHeadroom`, `isLowPowerModeEnabled` |
| `window_focused`, `window_state` | `WM_ACTIVATE`, `WM_SIZE` | `xdg_toplevel.configure`'s states | `_NET_WM_STATE`, `FocusIn` | `focus`, `blur`, `fullscreenchange` | `onWindowFocusChanged`, multi-window mode | `sceneDidBecomeActive`, `sceneWillResignActive` |
| `popup_surfaces`, `pointer_lock` | true; `ClipCursor` held | true with `xdg_popup`; `zwp_pointer_constraints_v1`'s `locked` or `confined` | true; a grab held | false; `pointerlockchange` | true with `PopupWindow`; `onPointerCaptureChange` | false; `prefersPointerLocked` granted |
| `stream_layers` | DirectComposition visuals, above and below | `wl_subcompositor`'s subsurfaces, below only on a surface that keeps alpha | child windows, above only | elements over the canvas, above and below | `SurfaceControl` children | `CALayer` sublayers |
| `safe_area` | none | none | none | `env(safe-area-inset-*)` | `WindowInsets` of the system bars and the display cutout | `safeAreaInsets` |
| `keyboard_area` | `InputPane.OccludedRect` | none: the protocol has no geometry | none | the VirtualKeyboard API's `boundingRect`, or `visualViewport` | `WindowInsets.Type.ime()` | `keyboardLayoutGuide`, `UIKeyboardWillChangeFrameNotification` |
| `pointing` | `GetSystemMetrics(SM_DIGITIZER)`, `SM_MOUSEPRESENT` | `wl_seat`'s capabilities | XInput2's device classes | `pointer`, `any-pointer`, `hover`, `any-hover` | `Configuration.touchscreen`, `InputDevice` sources | `userInterfaceIdiom`, `UIPointerInteraction` on a trackpad |
| `device` | `PowerDeterminePlatformRoleEx`: desktop, mobile and workstation a computer, slate a tablet; a handheld, none | `hostname1`'s `Chassis`: `desktop` and `laptop` a computer, `tablet`, `handset` a phone; a handheld, none documented | as on Wayland | a guess from `navigator.userAgentData` and the user agent; a Mac with `maxTouchPoints` above 1 is a tablet, as iPadOS presents itself | `getCurrentModeType`'s `UI_MODE_TYPE_TELEVISION`; else the shorter side of the maximum window metrics, a tablet from 600 dp, never the window's | `userInterfaceIdiom`: `phone`, `pad`, `tv` |
| `device_mode` | `SM_CONVERTIBLESLATEMODE` and its `WM_SETTINGCHANGE`, read only where `GetAutoRotationState` has neither `AR_NOT_SUPPORTED` nor `AR_NOSENSOR`, since it says nothing on a desktop PC: 0 is `slate`, unless `AR_DOCKED` or `AR_LAPTOP`, which are `desk`; `console`, none | `login1`'s `Docked` is `desk`; `slate`, none: no protocol tells a client; `console`, none documented | as on Wayland | none | `getCurrentModeType`: `UI_MODE_TYPE_DESK` is `desk`, `UI_MODE_TYPE_TELEVISION` `console` | none; `console` on `tv` |
| `idiom_choice` | none: the application's | none: the application's | none: the application's | none: the application's | none: the application's | none: the application's |
| `viewing_distance` | `hand` while `device_mode` is `slate` | from `device`: `hand` on a tablet or a handset not docked | as on Wayland | from `device`: `hand` on a phone or a tablet | from `device` and `device_mode` | from `device` |
| `fold` | none | none | none | the gap between two of `window.viewport.segments`, which separate; `navigator.devicePosture.type`, `folded` being `half_open`; null with one segment | WindowManager's `FoldingFeature`: `bounds`, `state`, `isSeparating` | none |
| `monitors` | `EnumDisplayMonitors`, `MonitorFromWindow` | `wl_output`s as announced, `wl_surface.enter`; no primary | RandR's monitors and primary | `getScreenDetails` where the user has allowed it, else one | none: one | none: one |
| `assistive_technology` | `SPI_GETSCREENREADER`, `UiaClientsAreListening` | AT-SPI's `org.a11y.Status` | as on Wayland | none: true while the mirror is in the document | `AccessibilityManager.isEnabled` | `UIAccessibility.isVoiceOverRunning` |
| double click, drag, long press | `GetDoubleClickTime`, `SM_CXDOUBLECLK`, `SM_CXDRAG` | GNOME's `double-click`, `drag-threshold` | as on Wayland | none | `ViewConfiguration`'s `getDoubleTapTimeout`, `getScaledTouchSlop`, `getLongPressTimeout` | none: UIKit's constants |
| caret blink, key repeat | `GetCaretBlinkTime`, `SPI_GETKEYBOARDDELAY`, `SPI_GETKEYBOARDSPEED` | GNOME's `cursor-blink`, `cursor-blink-time`; `wl_keyboard.repeat_info` | GNOME's; XKB's repeat controls | none | `getKeyRepeatDelay`, `getKeyRepeatTimeout` | none |
| wheel step, scroll bars | `SPI_GETWHEELSCROLLLINES`, `DynamicScrollbars` under `HKCU\Control Panel\Accessibility` | GNOME's `overlay-scrolling` | as on Wayland | none | none: overlay | none: overlay |

### 7.3 Host requests

Some outputs are for the host, not the renderer. They are part of the
frame, so they replay and relay like commands:

```zig
pub const HostRequests = struct {
    cursor: Cursor = .default,                 // of what the pointer holds, or else is over
    text_input: ?TextInputSession = null,      // the focused editable's session (§7.4); null hides the host's text input
    window: WindowRequests = .{},              // title, application id, icon, size limits and one operation
    pointer_lock: PointerLock = .none,         // none, locked or confined
    popups: []const PopupRequest = &.{},       // floating elements that may become surfaces of their own
    drop: DropAnswer = .refuse,                // what a drop where data is dragged over would do: refuse, copy, move or link
    rumble: []const Rumble = &.{},             // .{ .pad, .low, .high, .seconds }: a pad's two motors, 0 to 1
    haptic: ?Haptic = null,                    // selection, light, medium, heavy, success, warning or failure
    services: []const RecordedServiceCall = &.{},   // calls declaration made, carried out after the frame
    streams: []const StreamPlacement = &.{},   // each content stream's placement, in paint order (§16.9.3)
};
pub const Cursor = enum { default, none, pointer, text, vertical_text, crosshair, cell, move, all_scroll, grab, grabbing,
    not_allowed, no_drop, copy, alias, context_menu, wait, progress, help, zoom_in, zoom_out,
    resize_horizontal, resize_vertical, resize_nwse, resize_nesw, resize_column, resize_row };

pub const WindowRequests = struct {
    title: []const u8 = "",                    // empty keeps the one it has
    app_id: []const u8 = "",                   // empty keeps the one it has
    icon: ?WindowIcon = null,                  // RGBA8 pixels and their size, in the frame that changes them
    min_size: ?[2]f32 = null,                  // layout units; null for none
    max_size: ?[2]f32 = null,
    operation: ?WindowOperation = null,
};
pub const WindowOperation = union(enum) { minimize, maximize, restore, enter_fullscreen: FullscreenOn, leave_fullscreen,
    activate, request_attention, resize: [2]f32 };
pub const FullscreenOn = union(enum) { own_monitor, monitor: MonitorIndex };   // the one the window is on, or one of Environment.monitors
pub const PopupRequest = struct {
    id: u64,                       // the floating element's id hash
    parent: u64 = 0,               // the popup it opens from, or 0 for the window
    anchor: Rect,                  // its target's rectangle, in the window's layout units
    anchor_point: AnchorPoint,     // `Floating.anchor` and `attach_point`, as declared (§8.4)
    attach_point: AnchorPoint,
    offset: [2]f32,
    size: [2]f32,                  // as laid out
    adjust: PopupAdjust,           // per axis: flip, slide, resize, when it would leave the screen
    grab: bool,                    // takes the keyboard and closes on a press outside it, as a menu; a tooltip does not
    commands: [2]u32,              // its stacking context's range in Frame.commands()
};

pub fn setWindow(self: *Self, window: WindowRequests) void   // the window's title, id, icon and limits this frame
pub fn requestPointerLock(self: *Self, lock: PointerLock) void
pub fn requestDrop(self: *Self, answer: DropAnswer) void      // while drag_over reports data over a target
pub fn rumble(self: *Self, rumble: Rumble) void
pub fn haptic(self: *Self, haptic: Haptic) void
pub fn call(self: *Self, service_call: ServiceCall, comptime answer: ?SourceField) ServiceRequest   // limits.max_service_calls > 0

pub const ServiceCall = union(enum) {
    write_clipboard: []const u8,          // answered only when it fails, as open_url
    read_clipboard,
    show_notification: Notification,
    show_file_dialog: FileDialog,
    open_url: []const u8,
    show_popup_menu: PopupMenu,           // .{ .items, .position }
    set_menu_bar: []const MenuItem,       // empty removes it
    read_time_zone: []const u8,           // an IANA name; empty for the system's own zone
};
/// A call as its frame holds it.
pub const RecordedServiceCall = struct {
    request: ServiceRequest,
    answer_source: ?u16,                  // the index of the field in Config.Sources; null drops the answer
    call: ServiceCall,
};
```

- **The cursor** is that of the innermost element under the hovering
  pointer (the mouse or a pen) that sets `Element.cursor`, so a button
  inside a draggable panel shows the button's. Only interactive elements
  are hit-tested, so a cursor elsewhere has no effect. Touch never
  hovers and never sets one. `none` hides it.
- **A held pointer keeps the cursor of what it holds**, wherever it
  goes: while a button is down, the element holding it is a drag's
  source, else the pan's owner, else a recognizer that claimed it, else
  what was pressed. Its cursor is its own, else that of the nearest
  region around it, as at the press, that has one, else `default`. It
  follows a change while the element is declared, stays when it no
  longer is, and ends with the release. Meanwhile `grab` is shown as
  `grabbing`, from the press on and over any target, so an element that
  can be dragged asks only for `grab`. A press on nothing, or one Escape
  cancelled, holds nothing, and the cursor follows the hover.
- **Text input** is the text-input session of §7.4. A frame without one
  tells the host to hide its text input and its on-screen keyboard.
- **State, and what happens once.** The cursor, the session, the
  window's title, id and limits, the pointer lock, the popups, the drop
  answer and the streams are state: each frame says what holds, and the
  host changes only what differs from the frame before. A window
  operation, a new icon, a rumble, a haptic and a service call happen
  once, in the frame that asks; a second operation in one frame replaces
  the first. A replay applies no request unless a host is given its
  frames.
- **Window operations.** What the window becomes is reported back in
  `Environment.window_state` and the viewport, not assumed: a tiling
  window manager may refuse a size or a maximize. One a platform lacks
  is ignored, as a browser page cannot be minimized.
- **Fullscreen** is a window without borders that fills one monitor,
  never a display mode of its own. `enter_fullscreen` names the window's
  own monitor or one by its index; an index past
  `Environment.monitors.count` is the window's own, and in a window
  already fullscreen it moves it there. `leave_fullscreen` gives back
  the monitor, the place, the size and the maximized state the window
  had, kept by the host; when that monitor is gone, the window is placed
  whole on one that remains. A window is opened in fullscreen by
  `WindowOptions.fullscreen` (§16.3), and then leaves to its `size`. A
  refusal leaves `Environment.window_state` as it was and is not tried
  again. A browser grants it only within a user's action, so a page is
  never opened in it, and its own Escape is reported as any change is. A
  Wayland compositor may choose another monitor, which
  `Environment.monitors` then says. *(Planned:
  `21-windowing:10-fullscreen`.)*
- **Popup surfaces.** A floating element that declares `Floating.popup`
  (§8.4) is listed with its anchor and its stacking context's commands.
  Where `Environment.popup_surfaces` is true, the host makes it a
  surface of its own, placed by the window system's own rules against
  the anchor, so a menu at a window's edge extends past it; the renderer
  draws its commands there and leaves them out of the window's; the host
  reports where it went as `popup_placed`, in the window's layout units,
  and the core places and hit-tests it there from the next frame.
  Pointer events over a popup arrive in the window's layout units. Where
  it is false, as in a browser or a terminal, the popup stays a layer,
  and the core flips and slides it inside the viewport by the same
  `adjust`. That part needs no window system and is built, for every
  floating element, as `Floating.beside` (§8.4): its sides and its
  `slide`. A host that closes a grabbing popup, on a press outside it or
  for its own reasons, sends `popup_closed`, which `dismissed(id)`
  reports (§11.3). The application's code is the same either way.
  *(Planned: `21-windowing:02-popup-surfaces`.)*
- **Pointer lock.** `locked` holds the pointer where it is and hides it;
  only relative motion arrives. `confined` keeps it inside the window.
  The host reports the lock it holds as `Environment.pointer_lock`, and
  releases it on Escape, on losing focus, or when the platform takes it;
  it locks again only after a frame that asks for `none`, so a released
  lock is not taken back unasked. A browser grants a lock only during
  the user's press, which the host's next record answers.
- **Rumble and haptics** go to a pad that reported `rumble` and to the
  device's own actuator; a host without one ignores them.
- **Content streams.** Each stream the frame shows is listed with its
  placement in the window's pixels (§16.9.3). A host that places layers
  makes, moves, crops and removes one for each placement that is a
  layer, in the commit of the frame it came from; a host without them
  ignores the list, and the core makes no placement a layer
  (`Environment.stream_layers` is zero).
- **Service calls in the frame.** `ui.call` records a call to a host
  service (§16.3) with an id the core makes at run time, the same in a
  replay, and names the source field its answer is published into, as
  `ServiceSink.of` would. A null field drops the answer, as copying text
  or opening a link needs none, so an application without sources can
  call too. A field that takes no `zui.ServiceReply(n)` is a compile
  error:
  `` "zui: call() answers into a source whose publish takes a zui.ServiceReply(n), but `quotes` is zui_async.Stream(u64,.{ .capacity = 4, .producers = .one })" ``.
  What a call points to, its strings, filters and menu items, is copied
  into the frame against `max_text_bytes`. A call that does not fit
  there, or is past `max_service_calls`, is left out whole, reported
  (§17.2) and never answered. `zui_app` carries the frame's calls out
  after `zuiApply`, in order, on the UI thread and for the frame's
  window, so declaration does no work, and two calls of one kind have
  answers of their own. A call the host refuses, or has no service for,
  is answered `failed` with `unavailable`, and each kind's first is
  reported. An answer the source refuses is reported as any refusal is
  (§14.7). A replay carries none out: the answers arrive as the recorded
  deliveries. The wire sends none, since they are carried out where the
  application runs.

| Request | Windows | Wayland | X11 | The web | Android | iOS |
|---|---|---|---|---|---|---|
| cursor | `SetCursor`, `LoadCursor` | `wp_cursor_shape_v1`, or a cursor theme's image | the cursor font, Xcursor | `canvas.style.cursor` | `PointerIcon` | `UIPointerStyle` on a trackpad |
| text-input session | TSF's `ITextStoreACP2`, its input scopes; IMM32's `ImmSetCompositionWindow`, `ImmSetCandidateWindow` | `zwp_text_input_v3.set_surrounding_text`, `set_content_type`, `set_cursor_rectangle` | IBus's `SetSurroundingText`, `SetContentType`, `SetCursorLocation`; XIM's `XNSpotLocation` | `EditContext.updateText`, `updateSelection`, `updateControlBounds`; a hidden field's `inputmode`, `enterkeyhint`, `autocapitalize` | `EditorInfo`, `InputMethodManager.updateSelection`, `updateCursorAnchorInfo`, `restartInput` | `UITextInputTraits`, `inputDelegate` |
| title, application id, icon | `SetWindowTextW`, the AppUserModelID property, `WM_SETICON` | `xdg_toplevel.set_title`, `set_app_id`; `xdg_toplevel_icon_v1` | `_NET_WM_NAME`, `WM_CLASS` before the window maps, `_NET_WM_ICON` | `document.title`, the page's icon link | `setTaskDescription` | `UIScene.title` |
| size limits and operations | `WM_GETMINMAXINFO`, `ShowWindow`, `SetWindowPos`, `FlashWindowEx` | `set_min_size`, `set_max_size`, `set_minimized`, `set_maximized`, `set_fullscreen`; `xdg_activation_v1` | `WM_NORMAL_HINTS`, `_NET_WM_STATE`, `_NET_ACTIVE_WINDOW`, `_NET_WM_STATE_DEMANDS_ATTENTION` | `requestFullscreen`; the rest ignored | `Activity` multi-window bounds; the rest ignored | `UISceneSizeRestrictions`; the rest ignored |
| fullscreen's monitor | `SetWindowPos` to `GetMonitorInfoW`'s `rcMonitor`, without borders | `set_fullscreen`'s `wl_output`, a preference | `_NET_WM_FULLSCREEN_MONITORS`, the one monitor for all four edges, with `_NET_WM_STATE_FULLSCREEN` | `requestFullscreen({ screen })`, a screen of `getScreenDetails` | none: its own, the bars hidden by `WindowInsetsController` | none: its own, by `prefersStatusBarHidden` |
| popup surfaces | an owned `WS_POPUP` window, `SetWindowPos` against the work area | `xdg_popup` with `xdg_positioner`, `grab` | an override-redirect window and a grab | none: a layer | `PopupWindow` | none: a layer |
| pointer lock | `ClipCursor`, raw input, `ShowCursor` | `zwp_pointer_constraints_v1` | `XGrabPointer` with `confine_to`, XFixes's `HideCursor` | `requestPointerLock({ unadjustedMovement })` | `View.requestPointerCapture` | `prefersPointerLocked` |
| drop answer | `IDropTarget::DragOver`'s effect | `wl_data_offer.accept`, `set_actions` | XDND's `XdndStatus` | `dropEffect`, `preventDefault` | `DragEvent`'s result | `UIDropProposal` |
| a content stream's layer | `IDCompositionVisual::SetOffsetX`, `SetClip`, committed with the window's frame | `wl_subsurface.set_position`, `wp_viewport.set_destination` and `set_source` | `XConfigureWindow` on a child window | the element's style, set in the animation frame that draws the canvas | `SurfaceControl.Transaction.setPosition`, `setCrop` | `CALayer.frame` in the transaction of the present |
| rumble, haptic | `XInputSetState`, GameInput's rumble; no haptic | evdev's `EV_FF`; no haptic | evdev's `EV_FF`; no haptic | `GamepadHapticActuator.playEffect`; `navigator.vibrate` | `VibratorManager`, `View.performHapticFeedback` | `GCController.haptics`; `UIFeedbackGenerator` |

### 7.4 The text-input session

A focused editable tells the host what it holds, and the host tells it
what to change, so an IME composes at the caret, an on-screen keyboard
predicts and corrects from the text around it and offers the keys the
field is for, and a platform's own editing (a deletion of a word, a
replaced correction) changes the field as it means to.

```zig
pub fn requestTextInput(self: *Self, request: TextInputRequest) void   // each frame, by the focused editable

pub const TextInputRequest = struct {
    editable: Id,
    caret: Id,                     // the element drawn as its caret: where the IME's window goes
    text: []const u8,              // the field's whole text; the core sends the part around the selection
    selection: [2]u32,             // anchor and active end, as UTF-8 byte offsets in `text`
    composing: ?[2]u32 = null,     // the range shown as being composed
    revision: u32,                 // advanced by the field whenever its text or selection changes but by the host's edit
    purpose: TextPurpose = .text,
    hints: TextHints = .{},
    enter: EnterKey = .default,
};
/// What the frame carries: `HostRequests.text_input`.
pub const TextInputSession = struct {
    field: u64,                    // the editable's id hash
    caret: Rect,                   // as laid out in this frame
    bounds: Rect,                  // the editable's own: an on-screen keyboard keeps it in view
    surrounding: []const u8,       // up to surrounding_capacity bytes of the text around the selection, cut at characters
    surrounding_start: u32,        // where it starts in the field's text
    selection: [2]u32,             // in the field's text
    composing: ?[2]u32,
    revision: u32,
    purpose: TextPurpose,
    hints: TextHints,
    enter: EnterKey,
    pub const surrounding_capacity = 1024;
    pub fn surroundingRange(text: []const u8, selection: [2]u32) [2]u32   // the part of `text` a session sends
};
pub const TextPurpose = enum { text, multiline, name, email, url, phone, number, decimal, pin, password, search, date, time, one_time_code, address };
pub const TextHints = packed struct(u8) {
    autocorrect: bool = true, spellcheck: bool = true, predict: bool = true,
    capitalize: enum(u2) { none, sentences, words, characters } = .sentences,
    concealed: bool = false,       // what is typed is not shown, learned or offered back: implied by password and pin
    _: u2 = 0,
};
pub const EnterKey = enum { default, newline, done, go, next, previous, search, send };

pub const TextEdit = struct {
    field: u64,
    revision: u32,                 // the session's revision it was made against
    replace: [2]u32,               // a byte range of the field's text
    text: []const u8,              // what takes its place; empty deletes
    selection: ?[2]u32 = null,     // the selection after, in the new text; null puts the caret after `text`
    at: Instant,
};
pub const Composition = struct {
    field: u64,
    text: []const u8,              // the preedit; empty ends the composition without committing
    caret: u32,                    // a byte offset in `text`
    target: [2]u32 = .{ 0, 0 },    // the clause being converted, which the field highlights
    replace: ?[2]u32 = null,       // the field's range it is shown in place of, when it composes over text already there
    at: Instant,
};

pub fn composition(self: *const Self) ?Composition    // the focused field's, as it stands this frame
pub fn textEdits(self: *const Self) []const TextEdit  // this frame's, for the focused field, in order
```

- **One session a window,** the focused editable's: the editable
  requests it each frame it is focused, as it did the caret alone. Focus
  moving ends one session and starts another.
- **Offsets are bytes of the field's text.** The host converts from its
  platform's units (UTF-16 on Windows, the web, Android and iOS, bytes
  on Wayland and IBus, characters for XIM) through the surrounding text,
  so it can name positions only inside it, which every platform's own
  editing stays within. A concealed field sends no surrounding text.
- **Revisions keep edits honest.** The host applies its own edits to its
  copy and keeps sending them, each naming the revision it last saw. A
  field applies, in order, every edit that names its current revision,
  and does not advance its revision for them; an edit that names an
  older one is dropped, since the field changed under it, and the host
  takes the new text from the next frame's session, as Android's
  `restartInput` and Wayland's commit serial do. Typed text and a key
  that changes the field advance its revision, so an edit that arrives
  after either in one record is dropped too: `textEdits()` leaves out
  one that follows typed text, and a field orders the others against its
  keys by `at`. A host that deletes around text still unpolled sends the
  edit ahead of that text.
- **What a host sends.** Committed text at the caret is still `text`, as
  a host without the session sends it; a preedit is `composition`, and
  every other change, a deletion around the caret, a correction, a
  selection moved by the keyboard's own cursor control, is `text_edit`.
  Enter, with the session's `enter` action, arrives as Enter's
  `key_down`. Keys the input method did not take arrive as keys.
- **The purpose and hints** choose the keyboard and what it offers: an
  `email` field gets an @ key and no capital, a `one_time_code` field
  gets the code a message just brought, and `concealed` turns learning
  off and tells the platform that the field is sensitive.
- **The core passes the session through.** It copies the surrounding
  text into the frame, against `max_text_bytes`, and the events, against
  `max_text_input_bytes`; editing is the widget's (§19.2), so a field of
  the application's own works the same way.

### 7.5 Origin

Every event in a record has an origin: who put it there.

```zig
pub const EventOrigin = enum(u2) { host, application, agent };
pub const EventOrigins = std.EnumSet(EventOrigin);

pub const FrameRecord = struct {   // §6.2, with:
    origin_starts: OriginStarts = .{},   // where the application's and the agent's events begin; all the host's by default
    pub fn originOf(self: *const FrameRecord, index: usize) EventOrigin
};
pub const OriginStarts = struct { application: u32 = no_events, agent: u32 = no_events };   // clamped to the events' count; originOf(index), startOf(origin)

pub fn handTo(self: *RecordBuilder, origin: EventOrigin) void   // RecordBuilder: host, then application, then agent; never back
pub fn inputOrigins(self: *const Self, id: Id) EventOrigins    // the origins of this frame's events that pressed, clicked, focused, typed into, adjusted or acted on `id`
```

- **The record builder sets it, and only forward.** `zui_app` gives the
  builder to the host's `zuiPoll` as `host`, hands it to the
  application's `zuiRecord` as `application`, and to `zui_agent` or
  `zui_assist` as `agent` (§19.14.10). An origin is where its events
  begin, so each origin's events are together, in that order, and no
  party can append an event of an origin before its own: handing the
  builder back is a programmer error (§17.1). A record made by hand, as
  a test's, is the host's unless it says otherwise, and
  `zui_testing.Driver` makes the host's events unless it is told to act
  as the application or an agent.
- **It is kept.** The core keeps each kept event's origin, a relay
  listener receives it, the wire writes it (§19.6), and a session's
  recording keeps it, so a replay knows whose input each event was.
- **It changes nothing but where a layer asks.** The core applies an
  event the same whatever its origin, except in a person-only subtree,
  which takes only the host's (§19.15.4). `inputOrigins(id)` and
  `Click.origin` (§11.1) tell an application, and an agent's view, whose
  input acted.
- **A host's injected input is the host's.** An event `zuiInject` makes
  (§16.3) comes through the host's own path and is of the `host` origin,
  which is what it exists to check; `zui_assist` never serves it
  (§19.15.3).

### 7.6 Moving to it

The second breaking change lands in one release
(`20-input:02-core-modules-adopt`, with the wire's version 3; the names
it replaced left with version 4, `20-input:04-hosts-adopt`). An
application changes:

- `ui.requestTextInput(editable, caret)` to
  `ui.requestTextInput(.{ .editable, .caret, .text, .selection, .revision })`
  with the field's purpose, and applies `textEdits()` and
  `composition()` as well as `typedText()`; `zui_widgets`' fields do
  this for it;
- what it asked of a maximized window to
  `Environment.window_state == .maximized`;
- its handling of dropped files to `data_dropped` and `dataDropped()`,
  whose `iterator()` gives each item's kind and bytes;
- `KeyEvent.scancode` used as a position to `KeyEvent.physical`;
- `Environment.reduced_motion` read to decide whether to animate, to
  `Environment.dropsMotion(pace)`, since the user's degree of reduced
  motion is `reduced_motion_choice` (`11-polish:90-motion-feel`), and a
  reduced motion it fixed, sent as `reduced_motion`, to
  `reduced_motion_choice`; `reduced_motion` stays the system's;
- `Gestures.touch_slop`, `double_tap_seconds` and `long_press_seconds`,
  where it read them, to the environment's settings;
- an exhaustive `switch` over `Event`, `Key`, `Cursor`, `Lifecycle` or
  `SemanticRole`, which gains the new cases, each a compile error until
  handled.

A host changes:

- `zuiSemantics` to take a `*const zui.SemanticsUpdate` (§13.5), a
  compile error otherwise;
- its poll, to report each pointer's buttons and modifiers, the wheel's
  unit and phase, the physical key, composition and edits, and every
  environment field its platform gives, each by the tables above; every
  event goes through `RecordBuilder.append`, which copies;
- its `zuiApply`, to apply the new requests, ignoring what its platform
  lacks;
- `zui_testing.expectHostConforms`'s checks, which cover each event it
  declares it reports.

---

## 8. Layout

### 8.1 The model

Every element is a box with a direction, padding, a gap between its
children, alignment on both axes, and a sizing rule per axis.

```zig
pub const Layout = struct {
    direction: Direction = .left_to_right,   // how children flow: .left_to_right, .right_to_left, .top_to_bottom
    sizing: Sizing2 = .{},
    padding: Edges = .{},                    // logical: `left` is the start side, on the right when mirrored
    child_gap: f32 = 0,                      // between adjacent children, not around them
    child_alignment: Alignment2 = .{},       // where the children as a group sit, on each axis
    mirrored: Mirrored = .inherit,           // .yes, .no; .inherit: the parent's, and the root the environment's
};

pub const Mirrored = enum(u8) { inherit, yes, no };   // one byte: a `?bool` is two, and `Layout` would grow

pub const Sizing = struct {
    rule: enum(u32) { fit, grow, grow_from_min, aspect_ratio, fixed, percent } = .fit,   // four bytes: no padding to copy
    /// fixed: the size. percent: fraction of the parent's content box. grow, grow_from_min: the weight.
    /// aspect_ratio: width / height. fit: a preferred size, 0 for none.
    amount: f32 = 0,
    min: f32 = 0,                                   // layout units, for every rule
    max: f32 = std.math.inf(f32),

    pub const fit: Sizing = .{};
    pub const grow: Sizing = .{ .rule = .grow, .amount = 1 };                   // a content basis
    pub const grow_equal: Sizing = .{ .rule = .grow_from_min, .amount = 1 };    // a zero basis
    pub fn fixed(size: f32) Sizing
    pub fn percent(fraction: f32) Sizing
    pub fn growWeighted(weight: f32) Sizing   // 2: twice the free space of a `.grow` sibling
    pub fn fitBetween(min: f32, max: f32) Sizing
    pub fn fitPreferring(preferred: f32) Sizing   // a width: fit, at least `preferred` while the room allows
    pub fn aspectRatio(width_over_height: f32) Sizing   // a height: .height = .aspectRatio(16.0 / 9.0)
};
```

`Sizing` is a struct with declarations rather than a union so that decl
literals stay short:
`.sizing = .{ .width = .grow, .height = .fixed(48) }`.

The meanings, which follow CSS where CSS has an answer:

- **`fit`** is the size of the content, clamped to `min` and `max`. With
  a preferred width in `amount` (`fitPreferring`), it is the larger of
  that and the content's size, still clamped, as CSS `flex-basis`: a
  parent that fits it counts the preferred size, and when the room runs
  out it shrinks from it toward the content's minimum like any child. A
  dropdown prefers the width of its widest option, so it holds that
  width whichever is chosen, and narrows only when its room does.
  Without one (`amount` 0) nothing changes.
- **`grow`** has a content basis: it starts from its content and shares
  free space by weight, as `flex: auto`. **`grow_from_min`** has a zero
  basis: it starts from `min` and shares the content box by weight, as
  `flex: 1`, which gives equal columns while keeping weights; it is
  never narrower than its content's minimum, and the others share what
  that leaves. The basis is a rule rather than a field of its own
  because `Sizing` has no room for one without padding: two two-byte
  fields made the box tree's declaration 3.8% more instructions.
- **`percent`** is a fraction of the parent's content box, not counting
  gaps. It contributes nothing to a `fit` parent, whose size would
  otherwise depend on it in a cycle.
- **Shrinking.** When children overflow, the largest shrinkable child
  shrinks first until it matches the next largest, never below its
  minimum. Percent children shrink like the others.
- **`aspect_ratio`** is a height derived from the settled width, under
  whichever rule set the width, clamped to `min` and `max`. Deriving
  width from height would need a second width pass and is not supported,
  so on a width, or with a ratio that is not positive, it takes the
  content's size. Children do not stretch it; they overflow it, and a
  parent neither stretches nor grows it. It is a rule rather than a
  field of `Layout` for the reason the basis is: a field made every
  `Layout` eight bytes larger, and the box tree's declaration 6.6%
  slower.
- **Direction** is logical. A mirrored element (`mirrored`, inherited
  from the parent, and at the root from the environment's `direction`)
  places its children from the right: a row flows from its right edge,
  `.start` alignment on either axis is the right, its padding's `left`
  is its start side and lies on the right, its floating children's
  anchors, attach points and offsets are reflected across the box they
  attach to, a text's `.start` and `.end` lines swap, and a horizontal
  scroll offset grows to the left, so the wheel moves it the way the
  pointer does. `right_to_left` does the same for an element's own
  children alone, as CSS `row-reverse` does, so in a mirrored element it
  flows from the left. Positions in a frame are physical, and borders
  stay physical. A frame in which no element mirrors, in a left-to-right
  environment, does no mirroring work. `mirrored` is a one-byte enum
  rather than a `?bool`, which is two bytes and would make every
  `Layout` four bytes larger, as the aspect ratio's field did.
  Bidirectional text inside a run is the text contract's (§9.4).
- **A text's own padding.** `ui.paddedText(content, style, padding)`
  (§9.1) declares a text whose element is larger than its lines by
  `padding`, on the sides a `Layout`'s padding takes, so its lines lie
  where those of a text alone in an element with that padding would, and
  no such element is declared. The padding counts toward its minimum
  width, and its lines wrap, are cut and are aligned in what it leaves.
  It is held as the padding of the element's own layout: in the text's
  record it made a text without any up to 11% more instructions to lay
  out.
- **Wrap** moves each child that would overflow a row onto a new line,
  for a row that opts in with `ui.wrapChildren()` after its `open`
  (§10.1), with `features.flex_wrap` on; without it the call is a
  compile error,
  `"zui: wrapChildren() needs Config.features.flex_wrap = true"`, and
  none of the work below is compiled. A child goes on the current line
  if it fits at the size its rule asks for before free space is handed
  out (a `grow_from_min` child at its minimum, a `percent` one
  resolved), and each line then grows and shrinks its children as a row
  would, so a child wider than the row takes a line of its own and
  shrinks to it. A wrapping row is as wide as its children on one line
  but no narrower than its widest child's minimum, and as tall as its
  lines, each as tall as its tallest child and `child_gap` apart. A
  growing height stretches to its line. `child_alignment.y` places the
  lines as a group and each child within its line, and `.x` each line
  along the row; mirroring reflects them as it does a row. A column does
  not wrap, since its heights would have to settle before its widths.
  Dividers sit between the children of a line, as tall as the line, and
  between lines, across the row. Wrap is a call rather than a `Layout`
  field because a field's value is not known at compile time, so it
  could not fail as a gated API does, and because `Layout` has no byte
  free: a field would make it 60 bytes, the size that made the box
  tree's `endFrame` 6.7% slower. The row keeps it in an element flag.
- **A width track** gives elements with different parents one width: the
  controls of a settings page, a form's labels, the cells of a column.
  An element joins one with `ui.shareWidth(track, width)` after its
  `open` (§10.1), naming the track by an `Id` of its own choosing. The
  track is as wide as its widest member, each measured as it fits its
  content within its own `min` and `max`, and every member takes that
  width, again within its own `min` and `max`, in the frame it is
  declared: nothing is learned from the frame before. A member's minimum
  stays its content's, so it still shrinks when its own row lacks the
  room, and the others do not follow it. A member that is `fixed`,
  `percent` or growing keeps its width whatever it asks; a growing one
  counts as its content's width and a `percent` one as nothing, since
  its parent is not sized yet. `TrackWidth` says how the two widths
  meet: `.shared` takes the track's, `.own` keeps the member's own and
  counts it, and `.own_uncounted` keeps it and does not. A track inside
  another's member is resolved first. A member inside another counted
  member of its track keeps its own width, since widening it would widen
  the one around it. Tracks inside each other's members are resolved
  together, once, so the outer members may end wider than their track.
  An element keeps the first track it joins. It is a call rather than a
  `Layout` field because `Layout` has no byte free.
- **A followed size** gives an element a length that depends on how
  another came out, in the frame both are declared.
  `ui.padWhenOverflowing(view, axis, padding)`, after the element's
  `open`, pads it by `padding` more while the content of `view` is at
  least half a unit longer than `view` along `axis`: at its end for
  `.y`, at its bottom for `.x`, where that axis's scrollbar lies. So
  content keeps clear of a bar from the frame it first overflows, and so
  does a heading outside the view. `ui.keepAsWideAs(target)` makes an
  element whose width is `fit` or grows at least as wide as `target`,
  within its own `max`; the target is any element outside it, declared
  before or after. An id that no element of the frame has is followed as
  nothing. Room for one bar may make the other axis overflow, so padding
  taken while a frame settles is kept until the next frame. At most
  `max_elements` lengths are followed in a frame; one past them is
  reported on that limit (§17.2).

### 8.2 Passes

| # | Pass | Order | Work |
|---|---|---|---|
| 0 | measure text | each text | look up whole strings, then segments, through the caches (§9.3) |
| 1 | fit widths | reverse | each `fit` width from its children, plus padding and gaps; each element adds itself into its parent, so no child list is walked; a wrapping row walks its children instead |
| 2 | distribute widths | forward | fixed and percent first, then free space by weight, then shrinking; a wrapping row breaks its children into lines first, then distributes each line |
| 3 | wrap text | each text | lines from the widths pass 0 recorded, looking up a long cached string's segments only if it wraps |
| 4 | fit heights | reverse | as 1; `aspect_ratio` heights, and images' natural heights, from the settled widths; a wrapping row sums its lines |
| 5 | distribute heights | forward | as 2; a wrapping row stretches each line's growing children to the line |
| 6 | position | forward | a cursor per parent from its content box, alignment, direction and scroll offset, reflected across the parent when it is mirrored; a wrapping row line by line; floating elements from their targets (§8.4) |
| 7 | emit | forward, then by layer | commands, clips, hit regions, semantics (§13) |

Widths settle before heights because wrapping needs the width and the
height depends on the wrap. That is the one ordering constraint, and why
the passes come in pairs. Each pass is its own tight loop: fusing passes
was measured slower, so they stay separate.

A frame in which an element shares its width runs pass 1 again before
pass 2, once for each level of tracks inside tracks: each run holds the
members of the tracks resolved so far at their track's width, so their
ancestors fit them. A frame without a track tests one bit and does no
other work for it.

A frame in which an element follows a size (§8.1) runs passes 1 to 5,
compares each followed length with what the element took, and runs them
again, at most four times, while one differs. Each element starts from
the length it ended the last frame with, so a frame is sized twice only
when a followed length changes: when a view first overflows, a list
opens or its field is resized. A frame in which nothing follows a size
tests one bit.

**Every box lies on whole device steps.** A step is one pixel of the
frame's `scale × zoom`, or one cell in a terminal, whose two axes
differ. The passes round lengths, never edges, so parts that are
declared equal are drawn equal wherever they land:

- **Declared lengths** are rounded before pass 1, each on its axis, to
  the nearest step, a half up: a fixed length, a preferred one, a `min`,
  a `max`, a padding, a gap and a floating offset. One under half a step
  is nothing. A text's width and height, an image's natural size and an
  `aspect_ratio` height are rounded when they are known.
- **Shares** of a space, `percent`, `grow` and what shrinking takes, are
  rounded in order, each taking up what the ones before it left over.
  They fill the space exactly, and two equal shares differ by a step at
  most.
- **Positions are sums** of those lengths, so siblings that touch meet,
  equal gaps and equal insets are equal, and a box fitted to its content
  holds its content's and its padding's steps. A child that stretches
  has the same inset on every side with the same padding.
- **The odd step goes after centered content:** to its right, to its
  left in a mirrored row, below it on the vertical axis. Text in its box
  follows the same rule. Content centered in an element that draws
  nothing and is itself centered takes up the half step that element
  lost, so nesting leaves one odd step in all. This is worked out only
  in a frame that has a length off the steps.
- **A terminal's rows are tall,** so a line of text and a border's line
  each take exactly one, whatever height they are declared (§9.1), and
  texts beside each other share theirs. Content under a border with a
  line above and none below, and no row of padding between, is centered
  in the rows that line leaves, so its odd row goes before it. A
  column's padding beside a border's line is at least a row, unless it
  is none.
- **Rounding can fill a box past its end:** fixed children and padding
  that add up to a fixed box as declared may come out a step longer. An
  overflow that small is split before and after them, as free space is.
- **A label stays in the middle of a box too small for it.** A text, or
  undrawn elements that each hold only one, that is the only child of a
  parent that centers it reaches as far past the space's end as past its
  start, by any length, the odd step after it as with free space.
  Anything else longer than its space starts where the space does: a
  drawn box, a child among others, and what its parent scrolls or clips
  on that axis, which is read from its start.
- **Scrolled content** moves by whole steps: the offset is rounded where
  the content is placed, once for all of it, so rows keep their height
  and their gaps at every offset. The offset the state holds keeps its
  fraction.
- **A wrapping row** breaks its lines by the rounded widths and places
  each as a row. Its gap is rounded on each axis: to whole columns
  between its children, to whole rows between its lines. **Members of a
  track** are one rounded width.
- **A transform** (§13) is applied to the steps, after layout: what it
  turns or scales is on whole steps in its own space only.

`Frame.position` and `Frame.size` hold these boxes, and hit testing,
`rectOf`, semantics and scrolling read them, so what is pressed is what
is drawn. A run of many short lengths can come out longer or shorter
than declared: eight lines 1.5 pixels wide are 2 pixels each.

At a whole scale, whole lengths are laid out as declared, and pass 6
checks that each box is on a step. Rounding a share or a place could put
a box on one though the length it is part of is not, so wherever a pass
rounds either, it checks that length. A frame that finds a box or a
length off is laid out again, rounded; the next frame looks for one
among its declared lengths first, and most often is laid out once. What
the frame before held never changes a box. At any other scale every
frame is rounded.

### 8.3 Clipping and scrolling

- **`clip`** on either axis clips descendants. `clip_begin` carries a
  rectangle already intersected with every enclosing clip, so a renderer
  needs only a scissor stack. Elements and lines entirely outside the
  active clip are not emitted.
- **`scroll`** makes an element scroll on its axes, and clips them. It
  needs an id, because the offset is kept in the state table as a
  `zui.ScrollState`; without one, safe builds panic and release builds
  clip without scrolling.
- **Scrolled children are not shrunk** along the scrolled axis; they
  keep their size, which is what makes them scrollable.
- **The offset is clamped** to `[0, content − size]` at layout time and
  written back. `ui.scrollOffset(id)` and
  `ui.setScrollOffset(id, offset)` read and set it.
- **Routing.** Wheel and pan go to the innermost scroll container under
  the pointer that accepts that axis and still has room, then outward:
  the same rule as every other gesture (§11.4).

**The steady place** *(planned: `33-adaptive:03-steady-place`)*. What
the user pressed stays under the hand while content changes around it
(§19.19.5 gives the contract). Compiled out without
`features.steady_place`, which leaves `Element.steady` ignored; a frame
that declares no group does no work for it.

```zig
pub const Steady = enum(u2) { none, group, item };   // Element.steady; either needs an id
pub fn releasePlace(self: *Self) void                // what this frame changes is meant to move: a sort, a new page
```

- **A group** is what the user works through, such as a list, and its
  **items** are the steps, such as its rows. Its **absorber** is the
  group itself where it scrolls, and otherwise the innermost scroll
  container around it, on each axis that scrolls. A group with no
  absorber is not corrected; what is around it reserves its room.
- **The anchor** of an absorber is, in this order: the item a pointer
  last pressed in it, or the group when the press was on no item, while
  the hold lasts; the item under a mouse or pen resting over it; and,
  where its offset is above zero, the first item wholly in view. An
  absorber at its start with neither of the first two has no anchor, so
  a feed shows what arrives at its top.
- **The correction.** Once the absorber's content is placed, the anchor
  is compared with where it was in the window last frame, transforms
  left out. A difference goes into the scroll offset and the absorber's
  subtree is placed again, before anything is emitted, so no frame shows
  the move. An animated change is corrected in each of its frames.
- **Blank space.** Where the offset would leave `[0, content − size]`,
  the range is widened by as much as is missing for as long as the hold
  lasts, and never shrinks past where the user has scrolled back to.
- **A removed item hands over.** The absorber remembers the items before
  and after its anchor. When the anchor is not declared, the leading
  edge of the one after takes its place, or, with none after, the one
  before; it is then the anchor.
- **A hold begins** at a pointer's press in the group and lasts through
  everything that arrives later. It ends when the user scrolls the
  absorber; when a mouse or pen leaves the group, or a touch presses
  outside it; at input by direction (§11.2); at `setScrollOffset` on the
  absorber; at `releasePlace`; and when a drag moves an item. Blank
  space left over goes with it, but for a scroll, which uses it up.
- **A window's own change is not held back.** In a frame whose viewport,
  scale, zoom, safe area, keyboard area or fold changed, nothing is
  corrected, and where the anchor lands is its place from then on.
- **It is checked.** With `features.safety_sweeps`,
  `Diagnostics.place_moved`, a
  `?struct { group: u64, item: u64, by: [2]f32 }`, names the first item
  of a held group that moved all the same; `ok()` does not count it.
- **Its memory** is one state slot for each absorber (§12). Without
  room, the place is not held and the limit is reported.

### 8.4 Floating elements

```zig
.floating = .{
    .attach_to = .parent,            // .root, or .{ .element = id }
    .anchor = .top_center,           // this point of the floating element
    .attach_point = .bottom_center,  // goes on this point of the target
    .offset = .{ 0, 4 },             // layout units, after anchoring
    .beside = null,                  // or a side the layout chooses, in place of the three above
    .z = 1,                          // order in its stacking context; its content is 0
    .capture = true,                 // false: the pointer passes through
    .clip = .none,                   // .target: clipped to the attach target's clip
    .stack = .context,               // .frame: ordered in the root's context instead
    .popup = null,                   // .{ .grab = true }: may become a surface of its own (§7.3)
},
```

- **They take no space** in their parent's flow.
- **They lie on whole device steps** (§8.2), and one centered on its
  target leaves the odd step after it. In a fixed parent, a fixed one
  keeps the nearer of its two insets, rounded, so a thumb at either end
  of its track is as far from that end.
- **`grow` and `percent`** resolve against the viewport for `.root`, and
  against the parent otherwise.
- **`.beside` lets the layout choose its side,** in the frame it is
  declared, since pass 6 knows its size, its target's place and the
  viewport:
  ```zig
  .beside = .{
      .sides = .around(.below),    // tried in order: below, above, trailing, leading; or .of(&.{ .above, .below })
      .alignment = .start,         // along the side it takes
      .gap = 4,                    // from its target
      .margin = 8,                 // from the viewport's edges
      .slide = true,               // moves onto the viewport where it would still leave it
      .at = null,                  // a point of the target, from its top left, that stands for it
      .short_by = 0,               // how far short of its place it is drawn while it enters
      .grows_from_target = false,  // its transform's origin is where it meets its target
  },
  ```
  It takes the first side with room for it whose length along the
  viewport it fits; else the first with room; else the one it runs over
  least. There it lines up by `alignment`, or by the opposite edges
  where only those keep it whole, and then slides. One longer than the
  viewport keeps its top and its leading edge in view. `leading` and
  `trailing` follow the reading direction, and so does `alignment` above
  and below. At a point, a target of no size, it also runs the other way
  where neither way has room but that one has more. `anchor`,
  `attach_point` and `offset` as declared are ignored, and hold the
  layout's choice in the finished frame, from which emission takes the
  origin it grows from. `Sides.of` of no side, or of one twice, is a
  compile error, as
  `"zui: Sides.of() takes each side once, got .below twice"`.
- **An element target may be declared later.** A floating subtree whose
  target comes later is placed against its parent in pass 6, then placed
  again, with its subtree (`index..subtree_end`, contiguous), once pass
  6 has placed the target. These subtrees are placed in declaration
  order, so one nested in another follows it; a target inside a floating
  subtree that is itself placed later is taken where pass 6 left it. A
  target inside the floating element's own subtree, or an id no element
  has, falls back to the parent, since the subtree's position would
  depend on itself.
- **Each starts a stacking context,** as the root does, and an element
  declaring `.isolate = true` (§10.1). A layer, when it comes
  (`17-draw:21-layers`), will start one too. A context paints its own
  content at 0, in declaration order, and the contexts it encloses by
  their `z`, sorted stably: those with a negative `z` beneath its
  content, those at 0 where they are declared, and those with a positive
  `z` above it. A context's commands are contiguous in
  `Frame.commands()`, enclosed contexts with them, so a part floating at
  `z = 1` inside a dialog paints above the dialog, with no layer counted
  from the dialog's.
- **`.stack = .frame` orders it in the root's context,** by its `z`
  there, wherever it is declared: a scrim, a dialog, a toast or a
  tooltip that must paint above everything, even from inside an isolated
  card. It still starts a context of its own, so what floats inside it
  counts from it. Its place among the root's at the same `z` is where it
  is declared.
- **They escape the clips between them and their context** when their
  context moves them, unless `.clip = .target`, which cuts them off
  where their target's children are: for `.parent`, as a child in the
  flow; for an element, by that element's own clip within its
  ancestors'; for `.root`, by the viewport. That clip, merged with the
  floating element's own, is pushed before it draws, since sorting moves
  it away from its ancestors' clips. One at `z = 0` stays where it is
  declared, inside those clips. The clips open around its context still
  hold it: what floats in an isolated card inside a scrolled list is cut
  off by the list, unless it declares `.stack = .frame`.
- **Sorting keeps its fast paths.** A frame whose floating elements all
  sit at `z = 0` sorts nothing, and a context whose moved elements
  already come in order moves nothing. Emission keeps track of 64 moved
  at once; past that, the root's are given up and the frame is sorted
  whole by each command's `z`, which orders the root's context the same
  and is reported as `Diagnostics.sorted_whole_frame`, and a context
  inside it leaves the rest where they are declared, reported as
  `Diagnostics.unordered_contexts`, which `ok()` counts.
- **They win the hit test** over what they paint over when `capture` is
  true, and their tree ancestors still count as hovered, so a menu stays
  hovered while the pointer is over its dropdown. With `capture = false`
  the element has no hit region of its own, so a tooltip lets the
  pointer through to what it covers; interactive elements inside it
  still take it.

### 8.5 Layout islands *(later, measured)*

An element sized `fixed` on both axes with no floating descendants
attached outside it cannot affect anything outside it, so passes 1–6 may
run for such islands in parallel. It ships only if a benchmark above
roughly 10k elements shows a win (§20).

---

## 9. Text

### 9.1 Style

```zig
pub const TextStyle = struct {
    font: config.FontId = 0,
    size: f32 = 16,                       // layout units, not points; planned, the em (§9.4)
    letter_spacing: f32 = 0,              // layout units added after each glyph
    line_height: f32 = 0,                 // 0: the font's own
    color: config.Color = .black,
    wrap: enum(u8) { words, newlines, none, ellipsis } = .words,   // at break opportunities; only at newlines; never; never, cut to fit
    alignment: enum(u8) { start, center, end } = .start, // of each line in the box; start follows direction
    decoration: TextDecoration = .none,   // a line under each line, or through it
};

pub const TextDecoration = struct {
    line: enum(u8) { none, underline, strike } = .none,
    color: ?config.Color = null,          // null: the text's own
    thickness: f32 = 0,                   // layout units; 0: the font's own
    skips_ink: bool = true,               // an underline breaks around the letters that cross it (§13.1)

    pub const underline: TextDecoration = .{ .line = .underline };   // `.decoration = .underline`
    pub const strike: TextDecoration = .{ .line = .strike };
};

pub fn MeasureKey(comptime FontId: type) type {   // a Context's is `Ui.MeasureKey`
    return struct {
        font: FontId,
        size: f32,              // already multiplied by zoom
        letter_spacing: f32,    // likewise
    };
}
```

`MeasureKey` is generic because `font` has the renderer's own `FontId`
type, so a text contract names it with that type: `zui.MeasureKey(u16)`.

Text is UTF-8 and is copied into the frame arena, so the caller's buffer
may be reused at once.

`ui.text(content, style)` declares a text that is as large as its lines.
`ui.paddedText(content, style, padding)` holds them off its edges
(§8.1), such as to center a label by its ink (§19.2), as one element. It
is a call of its own, so `ui.text` neither takes nor tests a padding:

```zig
ui.paddedText(photo.file_name, caption_style, .{ .left = 8, .right = 8, .bottom = 2 });
```

`Frame.inspect` reports the padding in the element's `layout`.

**Among a terminal's cells a line is one row,** whatever `line_height`
declares, so a taller line is not drawn there. A terminal draws text of
every size one cell tall, and leading is a share of a row, which could
only be drawn as a whole empty one: body text's 24 units would take two
rows of 16. An application that wants the space gives it as a gap or a
padding.

**A decoration** changes how text is drawn and never how it measures or
wraps, so it is in no `MeasureKey` and no cache's key: a text underlined
on hover is not measured again. Each wrapped line is decorated on its
own, from its first glyph's pen to the end of its last glyph's advance,
spaces between words and at its start included. The spaces a line ends
with are left bare, and so is the letter spacing after its last glyph; a
line of nothing but spaces has no decoration. The rule is the same for a
line read right to left, whose ending spaces hang at its left. §13.1
says where the line is drawn, §9.4 where a font says it lies.

### 9.2 Wrapping

1. **Segment** each text into break opportunities: ASCII spaces and
   newlines by default, or the text contract's own segmentation (§9.4),
   which is how CJK, Thai and UAX #14 line breaking work.
2. **Measure** each distinct segment once per cache lifetime.
3. **Lay segments into lines** greedily, adding their widths.

- **The fast path.** A text with no paragraph break whose unwrapped
  width fits its box is emitted as one line without walking its
  segments.
- **Segments are never broken.** A text's minimum width is its widest
  segment, and no pass makes an element narrower than its minimum, so an
  over-wide segment gets a line of its own and overflows, as in CSS.
- **An `.ellipsis` text is one line that can narrow.** Its width is the
  whole text's, as `.none`, but its minimum is the ellipsis's, so a
  narrow parent shrinks it; given less room than the text, the layout
  cuts it at the last character boundary where the start and "…" still
  fit, or shows "…" alone, measuring each try through the segment cache.
  The cut is written after the frame's text, against `max_text_bytes`;
  without the room it overflows uncut and is reported. A text in the
  other modes never takes this path.
- **One command per line,** so renderers never wrap.
- **Spaces before a break hang.** A line that breaks after a segment
  leaves the spaces that end it past its right edge, so they neither
  count toward its width nor push it onto another line; the last line of
  a paragraph keeps them.

### 9.3 Caches

| Cache | Key | Holds | Why both |
|---|---|---|---|
| strings | `(hash(bytes), MeasureKey, zoom, wrap)` | the whole text's metrics (unwrapped width, widest segment, has break), the widths of up to 16 segments, and the lines of its last wrap if there were at most 4, with the width it was wrapped at | a warm text costs one probe, not one per word, even when it wraps, and is not wrapped again at the same width |
| segments | `(hash(bytes), MeasureKey)` | one segment's size | text that changes every frame (`"Frame 1234"`) measures only its new segments |
| runs | `(hash(bytes), MeasureKey)` | one line's run, its glyphs in a pool of `run_cache_glyphs` (§9.4) | a warm line is copied into the frame, not shaped again |

Both are open-addressed, sized by `Limits`, persistent across frames,
and evict the least recently used entry in the probe window. Hashing is
one wyhash of the bytes, seeded with the key; a string's key also holds
the zoom and the wrap mode, because its metrics are in layout units and
its segments depend on how it wraps. A string of more than 16 segments
is cached by its metrics alone, and its segments are looked up only if
it wraps. A string's lines are kept from the second frame that finds it,
and reused only at exactly the same width. Steady-state frames make
almost no calls to the text contract.

### 9.4 The text contract

The text contract measures and shapes: it gives a run's size, and the
glyphs that draw it, with the face, the position and the bytes of each.
A line is shaped once, kept by the core, and drawn from what it gave.
*(Runs are planned: `12-font-system:03-runs-and-atlas`. Until then a
contract declares no `zuiShape`, a command carries no run, and each
renderer lays a command's bytes out with `zui_glyphs`' pen.)*

```zig
const Fonts = struct {
    /// Required. Size of `run` in layout units.
    pub fn zuiMeasure(self: *Fonts, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 { ... }
    /// Required. `run` shaped into `glyphs`, in visual order, at the size `zuiMeasure` gives it.
    pub fn zuiShape(self: *Fonts, run: []const u8, key: zui.MeasureKey(u16), glyphs: []zui.ShapedGlyph(u16)) zui.Shaped { ... }

    /// Optional. Break opportunities in one paragraph; without it, after ASCII spaces.
    pub fn zuiSegment(self: *Fonts, paragraph: []const u8, breaks: *zui.BreakSink) void { ... }
    /// Optional. `zuiMeasure` and `zuiShape` may be called from several threads at once (§15.3).
    pub const zui_thread_safe = true;
    /// Optional. Identifies the fonts and how they shape, so a frame measured elsewhere can be checked (§19.6).
    pub fn zuiFingerprint(self: *const Fonts) u64 { ... }
};
```

```zig
pub fn ShapedGlyph(comptime FontId: type) type {   // a Context's is `Ui.ShapedGlyph`
    return struct {
        glyph: u32,      // the glyph's number in its face
        font: FontId,    // the face it is drawn from: the style's, or one the contract fell back to
        cluster: u32,    // the first byte of the characters it was shaped from, in the run
        x: f32,          // its pen from the run's start, along the baseline
        y: f32 = 0,      // its offset from the baseline, downward, as a mark's
    };
}

pub const Shaped = struct {
    size: [2]f32,        // exactly what `zuiMeasure` returns for the same run and key
    glyph_count: u32,    // the run's glyphs, all of them, whether `glyphs` held them or not
};

pub const BreakSink = struct {
    /// A line may break before byte `offset` of the paragraph. Offsets come
    /// in increasing order; any other, or one not inside the paragraph, is ignored.
    pub fn add(self: *BreakSink, offset: usize) void
};
```

**Shaping.** `zuiShape` decides which face draws each character, which
of its glyphs, and where each stands: kerning, ligatures, marks,
contextual forms and a face fallen back to are all its own. Its glyphs
come in visual order, left to right, each naming its cluster: the first
byte of the characters it was shaped from, several for a ligature, and
shared by every glyph a character decomposes into. A cluster starts at a
character of `run`, an invalid byte being a character of its own
(U+FFFD), and every byte belongs to the cluster that starts at or before
it; in a run of one direction, clusters never decrease. Positions are in
the units `zuiMeasure` returns. It writes at most `glyphs.len` glyphs
and returns how many the run has, so a caller with too little room
learns what it needed and nothing past the slice is touched. It is
called on the thread that declares the frame, once for each line
`endFrame` emits or `textRun` asks for whose run is not cached, and,
with `zui_thread_safe`, from several threads at once on a cold frame, as
`zuiMeasure` is (§15.3).

**Measuring and drawing are one run.** `zuiShape(run, key, glyphs).size`
is `zuiMeasure(run, key)`, bit for bit, and the run is what is drawn: no
renderer lays text out again. Text measured one way and drawn another
overflows its box or leaves a gap that no cache can tell from a correct
one, so the font systems' conformance suite,
`zui_glyphs.expectFontsConform`, holds the two to each other.

**Measurement is additive at break opportunities, and nowhere else.**
Where a paragraph may break (§9.2), what comes before and what comes
after are shaped as if apart: for a run split there into `a` and `b`,
`zuiMeasure(a ++ b)[0]` is `zuiMeasure(a)[0] + zuiMeasure(b)[0]` to
within rounding, and `zuiShape(a ++ b)`'s glyphs are `zuiShape(a)`'s
followed by `zuiShape(b)`'s, each of `b`'s moved right by `a`'s width
and its cluster by `a`'s length. zui caches segments and wraps by
adding, and a line's run is its segments' runs end to end. Within a
segment nothing need be additive: a glyph's advance may depend on its
neighbours, so `AV` may measure less than `A` and `V`. A contract with
letter spacing counts the spacing after every glyph, including the last.
Kerning across a break opportunity is the one effect this cannot
express, and is usually negligible there.

**A size is the em** *(planned: `12-font-system:08-sizes-and-families`;
until then a font is scaled so that its ascent − descent is the size)*.
`size` is what CSS's `font-size` is: the em of the face, in layout
units, so a size taken from a page, a design file or a system's setting
is drawn as it was there, and a glyph from another face has the em of
its neighbours. `FontMetrics` carries `units_per_em`. A line with no
`line_height` is the face's own ascent and descent tall, which is
usually more than `size`.

**Families** *(planned: `12-font-system:10-font-families`)*. An
application declares each family once, by its files, and asks for a face
by a weight, a number from 100 to 900, and a slant. The answer is a
`FontId`, so the text contract, a style and a command know nothing of
families. Each file's weight and slant are read from the file at
comptime, and a face the family lacks is a compile error that says what
it has and which file declares it. A family whose files arrive at run
time declares its weights, which the compiler checks calls against, and
fails as it is loaded if a file for one is missing. A system's font, or
a typeface the user chose (§18.6), takes the nearest weight by CSS's
rule, reported in `Diagnostics`; zui does this itself, and an
application has no call for it.

**Where a font underlines and strikes** is a fact of the face, which the
renderer asks of its fonts as it asks for their coverage, and not of the
text contract, which measures nothing by it. A font system may give
`zui_glyphs` a face's `DecorationMetrics`:

```zig
/// Optional. Null for a font it has no face for.
pub fn decorationMetrics(self: *const Fonts, font: u16) ?zui_glyphs.DecorationMetrics { ... }

pub const DecorationMetrics = struct {   // in font units, upward from the baseline
    underline: Stroke,
    strike: Stroke,

    pub const Stroke = struct { top: f32, thickness: f32 };
};
```

`zui_truetype` reads them from the font's `post` table
(`underlinePosition`, `underlineThickness`) and its `OS/2` table
(`yStrikeoutPosition`, `yStrikeoutSize`), each position the top of its
line. A line whose table is missing or cut short, or gives a thickness
of zero or less, and both lines of a font system without the
declaration, are estimated from the face's `FontMetrics`: a twentieth of
the ascent and descent together thick, the underline one and a half
thicknesses under the baseline, the strike centred on half the x-height.

**Where a glyph's ink is** says where an underline breaks (§13.1). A
font system whose `rasterize` writes its glyphs' own shapes says so for
each such font, and the ink is then read from the coverage the glyph
atlas already holds:

```zig
/// Optional. False, as without it, keeps the font's underlines solid.
pub fn coverageIsInk(self: *const Fonts, font: u16) bool { ... }
```

`zui_truetype` says it of every font it has. The conformance suite
refuses it of a font whose `o` fills its whole box.

zui splits a text at newlines itself, so `zuiSegment` sees one paragraph
at a time and never a newline. It is called on the thread that runs
layout, for each paragraph of a text that wraps at words, when the text
is measured and again when it does not fit on one line. Its breaks are
held in a scratch buffer of `limits.max_text_bytes` offsets, reserved
only for a contract that declares it, which no paragraph can overflow.

**Runs.** The core shapes each line a frame emits once and keeps its run
in the run cache, beside the strings (§9.3): keyed as a segment is, by
`(hash(bytes), MeasureKey)`, its glyphs in a pool reserved at `init`,
evicting the least recently used run in the probe window and compacting
the pool as runs leave. A frame copies each of its lines' runs into its
own glyphs, in layout units, so it owns everything it references (§15.2)
and a render thread reads them while the next frame shapes. A warm line
costs one probe and one copy, and no call to the text contract. Three
limits join `Limits` (§4):

```zig
max_glyphs: u32 = 64 * 1024,         // glyphs of one frame's text commands and `textRun`s
run_cache_entries: u32 = 1024,       // runs kept across frames (the run cache); a power of two
run_cache_glyphs: u32 = 64 * 1024,   // glyphs of the runs kept
```

They fail as every limit does (§17.2). The core gives `zuiShape` what is
left of the frame's glyphs, and a line whose run does not fit is left
out whole, its command with it, and `max_glyphs` recorded. A run larger
than the cache's pool is drawn from the frame's copy but not kept, so it
is shaped again in each frame that has it, and `run_cache_glyphs` is
recorded. A `run_cache_entries` that is not a power of two does not
compile:
`"zui: limits.run_cache_entries must be a power of two, got 1000"`.

**Carets and hit tests are questions asked of a run.**

```zig
pub fn TextRun(comptime FontId: type) type {   // a Context's is `Ui.TextRun`
    return struct {
        content: []const u8,
        glyphs: []const ShapedGlyph(FontId),   // in layout units
        size: [2]f32,

        /// Where a caret before byte `offset` of `content` stands, from the run's start.
        pub fn caretX(self: @This(), offset: usize) f32
        /// The byte offset whose caret stands nearest `x`; the earlier on a tie.
        pub fn offsetAt(self: @This(), x: f32) usize
    };
}

pub fn textRun(self: *Self, content: []const u8, text_style: TextStyle) Ui.TextRun   // one line, as `text` would draw it
pub fn glyphs(self: *const Frame) []const Ui.ShapedGlyph       // every text command's run
pub fn run(self: *const Frame, text: RenderCommand.Text) Ui.TextRun
```

A caret at a cluster's first byte stands at the leftmost `x` of its
glyphs, and one at `content.len` at `size[0]`. Inside a cluster of
several characters, as a ligature has, the cluster's advance, from its
`x` to the next cluster's, is divided evenly among its characters; an
offset inside a character stands at the character's start. `offsetAt`
gives 0 left of the run and `content.len` past its end. A field finds
its caret, a selection its edges and a click its offset this way, never
by measuring prefixes, so a caret moves through a ligature or a kerned
pair as it is drawn. `ui.textRun` is shaped and cached as a `text` line
is, its glyphs copied into the frame against `max_glyphs`, and is valid
until `endFrame`; past the limit it has no glyphs, every caret stands at
0, and the limit is recorded.

**Where runs are not read.** A renderer that draws cells, the semantics
(§13.5) and the wire read a command's bytes. `zui_wire` sends a text
command's bytes, style and line and not its run, and the side that draws
shapes them again with its own fonts into a run cache of its own: the
stream's fingerprint has checked that those fonts are the application's,
so the run is the one the application measured. `zuiFingerprint`
therefore covers everything that changes a run: the fonts, their order,
the placement they lay text out for, and the shaper's own version.

Compile errors, each pinned by a test:

- `` "zui: MyFonts does not implement zui.Text: missing `zuiShape`" ``,
  and `zuiShape` of another signature by name, with the expected type
  (§16.1);
- `"zui: textRun() needs Config.Text set to a text contract"`;
- `"zui: glyphs() needs Config.Text set to a text contract"` and
  `"zui: run() needs Config.Text set to a text contract"`.

---

## 10. Declaration

### 10.1 Elements

```zig
pub fn open(self: *Self, element: Element) void
pub fn close(self: *Self) void
pub fn box(self: *Self, element: Element) void                                        // a leaf
pub fn text(self: *Self, content: []const u8, style: TextStyle) void                  // Text != void
pub fn image(self: *Self, image: Image, element: Element) void                        // ImageHandle != void
pub fn custom(self: *Self, data: config.CustomData, element: Element) void            // CustomData != void
pub fn stream(self: *Self, stream: Stream, element: Element) void                     // stream_paths not empty (§16.9.2)
pub fn wrapChildren(self: *Self) void                    // the open row wraps (§8.1); features.flex_wrap
pub fn shareWidth(self: *Self, track: Id, width: TrackWidth) void   // the open element joins a width track (§8.1)
pub fn padWhenOverflowing(self: *Self, view: Id, axis: Axis, padding: f32) void   // the open element keeps clear of view's bar (§8.1)
pub fn keepAsWideAs(self: *Self, target: Id) void        // the open element is at least as wide as target (§8.1)

pub const TrackWidth = enum { shared, own, own_uncounted };   // the track's width; its own, counted by the track or not

pub const Image = struct {
    handle: config.ImageHandle,
    natural_size: ?[2]f32 = null,       // layout units: a `fit` image takes this size
    tint: config.Color = .white,        // multiplied into the pixels; white leaves them unchanged
    corner_radius: CornerRadius = .{},
    corner_shape: CornerShape = .round, // as a decoration's (§18.7)
};
```

An image's natural size is its content, inside its padding. Its width
may shrink below the natural width, as any leaf does when its parent is
narrower; its height then keeps the natural proportions, unless the
height's rule is `aspect_ratio`, `fixed` or `percent`, which take
precedence. A content stream's element is sized the same way, by its
`natural_size`; what it shows is drawn elsewhere, on its producer's
schedule (§16.9).

```zig
pub const Element = struct {
    id: Id = .none,                     // needed for queries, state, scrolling and focus
    style: ?Static(Style) = null,       // comptime-built, zero-copy (§10.3)
    layout: ?Layout = null,             // overrides style.layout
    decoration: ?Decoration = null,     // background, border, corner radius, material
    effects: ?*const Effects = null,    // gradient, shadow, backdrop blur and transform, copied when declared
    clip: Axes = .none,                 // the axes on which descendants are cut off, e.g. .vertical
    scroll: ?Scroll = null,
    floating: ?Floating = null,
    isolate: ?bool = null,              // starts a stacking context without floating (§8.4)
    interactive: ?bool = null,          // takes hover, press and click, and blocks them below it
    focusable: ?bool = null,            // implies interactive
    focus_scope: ?bool = null,          // Tab cycles inside this subtree, as in a dialog
    focus_group: bool = false,          // features.directional_focus: focus by direction resumes where it left (§11.2)
    own_directions: Directions = .{},   // features.directional_focus: the directions it uses itself, as a slider its axis
    steady: Steady = .none,             // features.steady_place: a group, or an item of one, that holds still (§8.3)
    keep_state: bool = false,           // limits.max_kept_subtrees: its subtree's state can be kept while hidden (§12)
    disabled: ?bool = null,             // no hover, press or focus; queries report `.disabled`
    gestures: Gestures = .{},           // features.gestures, ignored without it; makes it interactive (§11.4)
    cursor: ?Cursor = null,             // the pointer's shape while this element is hot
    hit_size: ?[2]f32 = null,           // the least width and height it is hit across, its hit region grown about its box (§11.1)
    chrome: ?ChromeKind = null,         // features.chrome_regions: a title bar, caption button or resize edge (§13.4)
    semantics: ?Semantics = null,       // features.semantics (§13.5)
    exit: ?Exit = null,                 // limits.exit_ghost_commands, ignored without it; needs an id (§19.9)
};

pub const Exit = struct {
    seconds: f32,
    fade: ExitFade = .linear,
};

pub const ExitFade = enum(u8) { none, linear, ease_in, ease_out, ease_in_out }; // `none` holds, then vanishes
```

```zig
pub const Decoration = struct {
    background: ?config.Color = null,  // also the material's fallback
    border: ?Border = null,
    corner_radius: CornerRadius = .{},
    corner_shape: CornerShape = .round,      // enum { round, continuous, chamfer } (§18.7)
    nested_corners: ?NestedCorners = null,   // concentric with the parent's corners; needs `features.nested_corners` (§18.7)
    material: ?config.MaterialHandle = null, // drawn in place of the background; `void` without a handle
};

pub const Border = struct {
    color: config.Color,
    widths: Edges = .{},
    between_children: f32 = 0,   // a divider of this width between each two adjacent children in the flow
    offset: f32 = 0,             // above zero, the outline is drawn this far outside the element
};
```

`Element`, `Decoration` and `Style` are each context's own,
`Ui.Element`, `Ui.Decoration` and `Ui.Style`, and are the same types as
`zui.Element`, `zui.Decoration` and `zui.Style` unless the config's
`MaterialHandle` or `Color` is set or `features.nested_corners` is on.
Without a handle `material` is `void`, and without the feature
`nested_corners` is zero-sized, so every context without them shares one
set of types and stores nothing more. So are the types that hold a
color, `Ui.Border`, `Ui.Effects`, `Ui.Gradient`, `Ui.Shadow`,
`Ui.BackdropBlur` and `Ui.TextStyle`, each `zui`'s own unless `Color` is
`ExtendedColor`. A helper that builds an element for a context with
materials names `Ui.Element`, since a literal passed through `anytype`
is not converted to it.

```zig
pub const Effects = struct {
    gradient: ?Gradient = null,   // painted over the background
    shadow: ?Shadow = null,       // painted under it; with no offset, a glow
    backdrop_blur: ?BackdropBlur = null, // over the shadow, under the background
    transform: ?Transform = null, // moves the element, its effects and its subtree as painted
};

pub const Gradient = struct {
    from: config.Color,
    to: config.Color,
    angle: f32 = 0,               // radians clockwise from left to right
};

pub const Shadow = struct {
    color: config.Color,
    offset: [2]f32 = .{ 0, 0 },   // right and down
    blur: f32 = 0,                // how far the edge fades, outward
    spread: f32 = 0,              // how far the shape grows before it is blurred
};

pub const BackdropBlur = struct {
    radius: f32,                  // the blur's standard deviation, as CSS's blur() takes it
    tint: config.Color,           // drawn over the blurred backdrop, and alone where it is lowered
};

pub const Transform = struct {
    translation: [2]f32 = .{ 0, 0 }, // layout units, right and down
    scale: [2]f32 = .{ 1, 1 },
    rotation: f32 = 0,                // radians clockwise
    origin: [2]f32 = .{ 0.5, 0.5 },   // a fraction of the element's box
    pub fn affine(self: Transform, bounds: Rect) Affine; // scale, then rotate, about the origin, then translate
};
```

Effects take the shape of the element's box and its decoration's corner
radius, and paint from the bottom as shadow, backdrop blur, background,
gradient, then the element's content. A backdrop blur blurs what zui
drew beneath the element, averaging the pixels as the target stores them
and sampling only inside the element's box, its edges extended, then
draws its tint over them; it has one tint, which is also what a renderer
without blur draws. A gradient is interpolated in OKLab along a line
through the element's center at `angle`, just long enough that the two
corners farthest along it take `from` and `to`. A shadow is culled by
what it paints, not by its element's box. Effects are a pointer, not a
value in `Element` or `Decoration`, and not part of a static `Style`: as
a value in `Element`, every declaration copied them and the interactive
box tree's declaration was 22% slower; in `Decoration`, every decorated
element copied them; in `Style`, every styled element looked for them,
3.5% of the static box tree's declaration. Their copies have a limit of
their own, `max_effects`, since one for every element made each frame
160 KiB larger and `init` 21% slower. A frame that declares no effects
is emitted by a walk that never looks for them; one that does pays for
the look at every element.

A transform applies when painting only: layout, `rectOf` and the
element's neighbours are as if it were absent. Its `transform_begin`
comes before the element's shadow and its `transform_end` after its
subtree, border and clip, so the element's own clip is transformed with
it; a floating element's clip, which holds its target's, comes first and
is not. A floating element its context moves begins again every
transform between it and its context, outermost first, since the sort
moves its commands out of theirs; one declaring `.stack = .frame` begins
every transform around it again. Culling inside a transform uses the box
around the clip in the element's units, so an element laid out outside
the clip but moved into it is drawn. Hit testing inverts it: each
transformed element enters a space, a region inside it is hit where the
pointer lands in that space's units, and only inside the clip around
every transformed element enclosing it. A transform that scales to
nothing draws nothing and is never hit.

A divider is centered in the gap between two children and spans the
element across its flow, inside the border's widths. Floating children
take no part. Dividers are `rectangle` commands in the border's color,
emitted inside the element's clip, so they scroll and are cut off with
the children they separate, and they paint over the children and under
the border. A border whose widths are all zero emits no `border`
command, so `.border = .{ .color = line, .between_children = 1 }` draws
dividers alone. A border with an `offset` above zero is drawn outside
its element, as a focus ring that must not touch a filled control: its
`border` command's bounds are the element's snapped rectangle grown on
each side by the offset and the width, each rounded to whole pixels
(§13.2), and each rounded corner's radius by the same, so the ring is
concentric with the element and as far from its fill on every side; a
square corner stays square. A negative offset draws the ring inside the
element, its outer edge that far in from the element's edge, each radius
shrunk by the same to no less than 0. A corner keeps its shape and
follows the element's at the ring's distance, as nested corners do
(§18.7): `round` and `continuous` radii change by the distance,
`chamfer` by (2 − √2) times it. It takes no space and changes no hit
testing, and the clips around the element, its own included, cut it off
where it passes them. An offset of zero emits the command as before.

The four switches are written as booleans, `.focusable = true`, and null
means false. They are optional because Zig stores a `bool` field as one
bit and loads it as a byte, which LLVM cannot fold: with `bool`, every
`open` stored its four defaults to the stack and loaded them back, 14%
of the box tree's declaration (§20.2). `Axes` is a byte for the same
reason.

Only the config kinds that are set are stored. Nesting follows the code,
with `defer`:

```zig
fn toolbar(ui: *Ui, app: *App) void {
    ui.open(.{ .id = .of("toolbar"), .style = styles.toolbar });
    defer ui.close();

    toolButton(ui, .of("save"), "Save", app);
    toolButton(ui, .of("export"), "Export", app);
}
```

A component is a function that declares elements. zui has no component
type, registry or lifecycle.

### 10.2 Ids

```zig
pub const Id = struct {
    hash: u64,
    pub fn of(comptime name: []const u8) Id                              // .of("save")
    pub fn indexed(comptime name: []const u8, index: usize) Id           // a list row: .indexed("row", i)
    pub fn dynamic(name: []const u8) Id                                  // a run-time name, e.g. a file path
    pub fn child(parent: Id, comptime name: []const u8) Id               // inside a repeated component
    pub fn indexedChild(parent: Id, comptime name: []const u8, index: usize) Id
    pub fn keyedChild(parent: Id, comptime name: []const u8, key: u64) Id   // a 64-bit key, the same id on every target
    pub const none: Id;                                                  // zui assigns an internal id
};

pub fn ids(comptime names: anytype) IdSet(names)
```

- **64-bit FNV-1a, by content.** 32-bit ids collide in practice: at
  8,000 ids a frame the birthday bound is about 1% per frame, against
  about 2 × 10⁻¹² at 64 bits.
- **`of` and `indexed` hash at compile time.** At run time `of` is a
  constant and `indexed` one mix.
- **Ids are never mixed with their parent implicitly,** so moving an
  element in the tree never silently resets its state. Repeated
  components use `child` and `indexedChild` explicitly.
- **Elements without an id** get an internal one from their parent and
  sibling index. They cannot be queried or hold state.
- **`zui.ids(.{ "save", "export" })`** returns a struct with one `Id`
  field per name, checked at comptime for duplicates and collisions.
  Across a frame, duplicates are detected at run time (§17.1).

### 10.3 Static styles

```zig
pub const Style = struct {
    layout: Layout = .{},
    decoration: Decoration = .{},
};

pub fn Static(comptime T: type) type   // a pointer to a value in read-only memory
pub fn static(comptime value: anytype) Static(@TypeOf(value))

const styles = struct {
    const toolbar = zui.static(zui.Style{
        .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(40) }, .padding = .all(4), .child_gap = 4 },
        .decoration = .{ .background = theme.panel },
    });
};
```

A `Static(T)` can only be made at comptime, so the value lives in
read-only memory for the life of the program. An element with a static
style stores a reference to it instead of copying it: declaration writes
one pointer, not a whole config, and it is safe under any number of
frames in flight. A `layout` or `decoration` set on the element itself
replaces the style's.

Config references in element storage are therefore pointers, either into
the frame arena or to static memory. The extra width on 64-bit targets
is paid for by never copying a static config; the box tree's declaration
budget (§20.2) is measured with it.

### 10.4 Paths

*Planned: `17-draw:12-reference-paths` builds what this section says;
until it does, no context has these declarations.*

A path is content of an element, as its text is: lines, curves, shapes
and trails drawn in the element's content box, in its units, from the
box's top left. The element's layout sizes it and a path never sizes its
element; its clip, its transform and its stacking context hold for the
path as for everything it draws. Paths exist only in a context whose
`Config.limits.max_path_points` is above 0 (§4), which reserves their
memory; in any other, `path` and `beginPath` are compile errors naming
the limit.

```zig
pub fn path(self: *Self, points: []const [2]f32, style: PathStyle) void   // limits.max_path_points > 0
pub fn beginPath(self: *Self, style: PathStyle) PathBuilder               // limits.max_path_points > 0

pub const PathStyle = struct {         // Ui.PathStyle: its colors are the context's
    fill: ?PathFill = null,            // painted first
    stroke: ?Stroke = null,            // painted over the fill
    closed: bool = false,              // `path` only: a last piece from the last point back to the first
    hit: PathHit = .box,
};

pub const PathFill = struct {
    color: config.Color,
    rule: FillRule = .non_zero,
};

pub const FillRule = enum(u8) { non_zero, even_odd };

pub const Stroke = struct {            // Ui.Stroke
    width: f32 = 1,                    // layout units, centred on the line
    color: config.Color,
    join: Join = .round,
    mitre_limit: f32 = 4,              // the longest mitre, in widths; a longer one is drawn as a bevel
    cap: Cap = .butt,                  // at each end of an open subpath, and of each dash
    dashes: Dashes = .none,
    dash_offset: f32 = 0,              // layout units into the pattern where each subpath starts
    widths: []const f32 = &.{},        // features.trails: a width at each point of `path`
    colors: []const config.Color = &.{}, // features.trails: a color at each point of `path`
};

pub const Join = enum(u8) { round, mitre, bevel };
pub const Cap = enum(u8) { butt, round, square };

pub const Dashes = struct {
    lengths: [8]f32 = @splat(0),       // layout units: on, off, on, …; an odd count is repeated once
    count: u8 = 0,                     // 0 draws the line whole
    pub const none: Dashes = .{};
    pub fn of(comptime lengths: []const f32) Dashes   // .dashes = .of(&.{ 4, 2 })
};

pub const PathHit = union(enum) {
    box,
    stroke: f32,                       // the element is hit within this many layout units of the line
};
```

`ui.path` copies a slice of points into the frame with one copy: a
polyline, or with `closed` a polygon. `ui.beginPath` returns a builder
that writes each verb straight into the frame's columns, for curves,
arcs and more than one subpath; `end` finishes the path:

```zig
ui.open(.{ .id = .of("p95"), .semantics = .{ .role = .image, .label = "p95 latency" }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(32) } } });
ui.path(history_points, .{ .stroke = .{ .width = 1.5, .color = line } });
ui.close();

var edge = ui.beginPath(.{ .stroke = .{ .width = 2, .color = wire, .cap = .round }, .hit = .{ .stroke = 4 } });
edge.moveTo(output);
edge.cubicTo(.{ output[0] + reach, output[1] }, .{ input[0] - reach, input[1] }, input);
edge.end();
```

```zig
pub const PathBuilder = struct {       // Ui.PathBuilder
    pub fn moveTo(self: *PathBuilder, point: [2]f32) void
    pub fn lineTo(self: *PathBuilder, point: [2]f32) void
    pub fn quadraticTo(self: *PathBuilder, control: [2]f32, point: [2]f32) void
    pub fn cubicTo(self: *PathBuilder, first: [2]f32, second: [2]f32, point: [2]f32) void
    pub fn conicTo(self: *PathBuilder, control: [2]f32, point: [2]f32, weight: f32) void
    pub fn rationalCubicTo(self: *PathBuilder, first: [2]f32, second: [2]f32, point: [2]f32, weights: [2]f32) void
    pub fn arc(self: *PathBuilder, centre: [2]f32, radii: [2]f32, start: f32, sweep: f32) void
    pub fn close(self: *PathBuilder) void
    pub fn end(self: *PathBuilder) void
};
```

- **The verbs.** A path is the frame's columns of points, a `[2]f32`
  each, verbs, a `zui.PathVerb` byte each (`move`, `line`, `quadratic`,
  `cubic`, `conic`, `rational_cubic`, `close`), and weights, an `f32`
  each, which only `conic` and `rational_cubic` take. A `move` takes one
  point and starts a subpath; a `line` one; a `quadratic` and a `conic`
  two, the control and the end, and a conic one weight, its control's,
  its ends' being 1; a `cubic` and a `rational_cubic` three, and a
  rational cubic two weights, its inner controls', its ends' being 1; a
  `close` none, joining the subpath's last point to its first. A verb
  other than `move` with no subpath open starts one at the origin. A
  `rational_cubic` is a rational Bézier in that standard form, so any
  positive weights of a cubic are written as it, each weight divided by
  `w₀^((3 − i)/3) · w₃^(i/3)` for control i, which keeps its curve.
- **Arcs are conics.** `arc` draws the elliptical arc about `centre`
  with `radii`, from the angle `start`, in radians clockwise from the
  positive x axis (y down), through `sweep`, clamped to ±2π. It begins
  with a `line` from the current point to its start, or a `move` when no
  subpath is open, and is written as n = @max(1, @ceil(@abs(sweep) / (π
  / 2))) conics, so an application never writes a weight: with θ = sweep
  / n and αₖ = start + k·θ, conic k ends at
  `centre + radii · (cos αₖ₊₁, sin αₖ₊₁)`, its control is
  `centre + radii · (cos(αₖ + θ/2), sin(αₖ + θ/2)) / cos(θ/2)` and its
  weight is `cos(θ/2)`. Its sines and cosines are `@sin` and `@cos`,
  which a build that links a C library may take from the platform's, so
  an arc's points may differ in their last bit there, as a mixed color
  may (§13.6.1).
- **The other curves are converted** on the public API by `zui_curves`
  (§19.16) into these verbs, so the frame and the scene builder know no
  more kinds: a NURBS curve split at its knots into lines, conics or
  rational cubics, and Catmull-Rom, Hermite and uniform B-spline spans
  into cubics, each exactly.
- **A trail** is a `path` whose stroke gives a width at each point,
  `widths`, a color at each point, `colors`, or both, one for each of
  its points, which replace `width` and `color` there; between two
  points a piece's width changes linearly and its color as
  `zui.Gradient` mixes, in OKLab. Its joins are round whatever `join`
  says. Only with `Config.features.trails` is a stroke given them:
  without it the two fields are zero-sized, and setting one is a compile
  error naming the feature.
- **Hit testing a stroke.** On an interactive element, a path with
  `.hit = .{ .stroke = reach }` makes the element's hit region the
  points within `reach` layout units of its line, as the previous frame
  flattened it (§13.6.2), inside the element's clip, in place of its
  box; with more than one such path, within reach of any. Its dashes are
  ignored. The core tests a pointer against each such path's bounds
  grown by its reach first, then against its pieces, so a node graph's
  500 edges cost a lookup of bounds. The points are kept from one frame
  to the next for it, at most `max_path_points` of them (§4).
- **Semantics.** A path has no role of its own: its element's semantics
  name it, as a chart's `.image` and label do.
- **Paint order.** An element's paths paint after its background and
  gradient and before its children, in the order they were declared,
  each path's fill before its stroke. A path is clipped by its element's
  clips and culled by its own bounds, not by its element's box. A shape
  between elements (`17-draw:16-anchored-shapes`) is a path of the
  element that declares it, so it paints in that element's stacking
  context at its place in it (`docs/roadmap/decisions.md`, *Made*).
- **Precision.** Points are `f32` in the element's units from its
  content box's top left, so a chart maps its domain to units in `f64`
  before it declares a point: a Unix time in seconds as an `f32` is
  minutes off.
- **What is left out.** A path whose points, verbs or weights do not fit
  the frame's columns, or past `max_paths`, is left out whole and
  counted by the limit's name (§17.2); the paths after it are still
  drawn if they fit. A path that is open when its element closes, or
  when another is begun, is a programmer error (§17.1). A `path` or
  `beginPath` with no element open is too.

---

## 11. Interaction

### 11.1 Queries

Every query answers for the previous frame, by id:

```zig
pub fn hovered(self: *const Self, id: Id) bool
pub fn pressed(self: *const Self, id: Id) bool
pub fn clicked(self: *const Self, id: Id) bool
pub fn click(self: *const Self, id: Id) ?Click                  // which button, how many, with which modifiers, by whom
pub fn focused(self: *const Self, id: Id) bool
pub fn widgetState(self: *const Self, id: Id) WidgetState
pub fn rectOf(self: *const Self, id: Id) ?Rect                  // as laid out last frame
pub fn pointerLocal(self: *const Self, id: Id) ?[2]f32          // the primary pointer, from the element's top-left
pub fn requestFocus(self: *Self, id: Id) void                  // .none leaves no element focused
pub fn focusedId(self: *const Self) Id                          // .none when nothing is focused
pub fn focusVisible(self: *const Self) bool                     // the focused element shows its ring (§11.2)

pub fn primaryPointer(self: *const Self) ?Pointer               // the mouse, or the first touch still down
pub fn lastPressDevice(self: *const Self) ?PressDevice          // what made the last press, a key or a pointer of one kind, kept until the next
pub fn keyPressed(self: *const Self, key: Key) bool
pub fn chordPressed(self: *const Self, chord: Chord) bool
pub fn physicalKeyPressed(self: *const Self, key: PhysicalKey) bool
pub fn keyEvents(self: *const Self) []const KeyEvent            // this frame's, in order
pub fn typedText(self: *const Self) []const u8                  // committed text this frame, for the focused element
pub fn composition(self: *const Self) ?Composition              // the focused field's preedit (§7.4)
pub fn textEdits(self: *const Self) []const TextEdit            // the host's edits to the focused field this frame (§7.4)
pub fn inputOrigins(self: *const Self, id: Id) EventOrigins     // whose events acted on `id` this frame (§7.5)
pub fn streamInput(self: *const Self, id: Id) StreamInput       // a content stream's input, in its element's coordinates (§16.9.5)
pub fn dt(self: *const Self) f32                                // seconds between this record's expectedOnScreen() and the last's
pub fn now(self: *const Self) Instant                           // the record's now: timers, gestures and deadlines
pub fn expectedOnScreen(self: *const Self) Instant              // the record's params.expectedOnScreen(): animation (§6.2)
pub fn viewport(self: *const Self) [2]f32
pub fn pixelsPerUnit(self: *const Self) [2]f32                  // the record's scale × zoom on each axis, to round an inset to whole steps
pub fn measureText(self: *Self, content: []const u8, style: TextStyle) [2]f32   // through the caches
```

- **Hover.** The hot element is the topmost interactive element under a
  hovering pointer: the one painted last (§13.2), so what paints over an
  element also takes the pointer from it. It and each interactive
  ancestor containing the pointer are hovered.
- **A hit size grows the region, not the element.** An element that
  declares `hit_size` is hit across at least that width and height: its
  hit region grows evenly about its box to it, cut by the clips around
  it, so a control at a scroll view's edge is not hit outside the view.
  What it draws and how it is laid out do not change, and the layout
  keeps no room for the growth: the gaps the design's spacing gives are
  all that lie between neighbours. A point on an element's drawn box
  goes to that element as above; the growth takes a point only where it
  lies inside the element the point is on, or on none, so it reaches
  over its containers and the page but never over a neighbour's box.
  Where two grown regions hold the point, the element whose box is
  nearer, by the distance from the point to the box, takes it, a tie
  going to the one painted last. Every query of the pointer, hover,
  press, click, the wheel and the gestures, reads the grown region; the
  audit's target check (§18.8) and the accessible bounds (§13.5) read it
  too. An element without one is hit across its box, as before, and
  costs nothing more.
- **Press and click** go to the hot element. A click is a press and a
  release on the same element by the same pointer, and lasts one frame.
  `click(id)` says more of it:
  `Click = struct { button: Button, count: u8, modifiers: Modifiers, kind: PointerKind, origin: EventOrigin }`,
  `count` 2 for a second click of the same button on the same element
  within the environment's double-click interval and distance (§7.2) of
  the last, measured between the releases, 3 for a third, and so on, and
  `modifiers` those held at the press, so a table adds a row to its
  selection on a click with Control and a range on one with Shift. A
  click by Enter, Space or an `invoke` action has the primary button, a
  count of 1, the key's modifiers and the mouse's kind. Two clicks of
  one button on one element in one frame are one, the later. `pressed`
  is true while any pointer whose press began on the element is down.
  Escape ends every press still down without a click.
- **Keyboard and accessibility activation.** Enter or Space on the
  focused element, and an `invoke` action naming the element, also count
  as `clicked`, so everything clickable works without a pointer.
- **`widgetState`** is `.disabled`, `.pressed`, `.hovered`, `.focused`
  or `.idle`, checked in that order, and `.focused` only while
  `focusVisible` (§11.2): a control a click focused is `.idle` once the
  pointer leaves it. Skins index it with `std.EnumArray`, so a new state
  is a compile error in every skin until it is handled.
- **The answers come from a compact copy** of the previous frame's
  rectangles, hit regions and tab order, kept in the `Context` so they
  survive `frames_in_flight = 1`.

### 11.2 Focus

Pressing a focusable element focuses it; pressing elsewhere clears
focus; an element that stops being declared loses it. Tab and Shift-Tab
move in declaration order among focusable, enabled elements, and a
`focus_scope` keeps focus inside its descendants. `requestFocus` takes
effect at the next `beginFrame`. `focusedId` names the focused element,
so an overlay can give focus back to what had it when it closes.

`focusVisible` says whether the focused element shows its ring, as
browsers decide `:focus-visible`, from the record's events: the kind of
input decides, not the device. It turns on at an input that navigates
without a pointer, Tab and Shift-Tab, an arrow, a gamepad's directional
pad (§7.1) or a remote's, which a host sends as the arrow keys, and an
accessibility action that moves focus, and at any other key but a
modifier alone or one pressed with Ctrl, Alt or the system key held, so
Space on a clicked button shows its ring and a shortcut does not. It
turns off at a pointer's release, a click or a tap, not its press, and a
press that Escape cancelled leaves it on. Hover, the wheel and
`requestFocus` leave it as it is; it is off until the first such input.
A focused control keeps its ring while hovered or pressed, its state's
fill and the ring drawn together, and a control that takes typed text
shows its ring however it was focused. A custom control follows the same
rule:

```zig
.border = if (ui.focused(id) and ui.focusVisible()) focus_ring else null,
```

**The input of the moment** *(planned:
`33-adaptive:08-adaptive-components`)*. `lastInput` says what the user
last acted with, for what is not yet on screen, a hint or a menu about
to open, and never for moving what is:

```zig
pub const InputMeans = enum { pointer, touch, keyboard, directions };   // pointer: a mouse or a pen
pub fn lastInput(self: *const Self) InputMeans   // of the last press, wheel, key or pad button; before any, touch where pointing.fine is false
```

`lastPressDevice` (§11.1) already answers for presses alone, telling a
mouse, a pen and an eraser apart.

**The steady route** *(planned: `33-adaptive:09-steady-route`)*. With
`features.directional_focus`, a direction moves focus, and its opposite
goes back. A direction is a press of a pad's D-pad in every idiom, and
of an arrow key, which is how a host sends a remote's, in the
`controller` idiom alone, so arrows on a desktop do what they did.
`navigated` and `adjusted` answer an element only for the directions it
lists in `own_directions`
(`Directions = packed struct(u4) { left, right, up, down: bool = false }`);
the rest move focus. Without the feature nothing here is compiled, and
every direction is the focused element's.

For each press, in order, the first that applies:

1. **Back along the route.** The core keeps the last 32 moves, each the
   element left and the direction. When the press is the opposite of the
   last one and that element can still be focused, focus returns to it
   and the move is forgotten. The oldest are forgotten past 32. A
   pointer's press, Tab and `requestFocus` empty the route.
2. **Within the innermost group.** Of the focusable, enabled elements of
   the same `focus_group` and focus scope whose center lies that way:
   those that overlap the focused one across the direction, the nearest
   first; then the rest, by distance along the direction plus twice the
   distance across it. A tie goes to the first declared. An element
   scrolled out of view counts inside its own group only.
3. **Out of the group,** by the same rule among the elements and groups
   around it, outward. A group entered takes focus where it was left, or
   at the element nearest when it was never entered.
4. **At an edge,** focus stays.

With nothing focused, a direction focuses the element that last had
focus, or the first in the scope.

- **The ring or the content.** A group that fits its scroll container
  moves the ring. In a longer one the content scrolls beneath a ring
  that stays where focus entered, until an end of the content, where the
  ring moves. Which of the two is decided as focus enters and kept until
  it leaves.
- **What changes around it.** Focus is an element's, not a position's,
  so items inserted or loaded leave it where it is. When the focused
  element is no longer declared, focus goes to the one beyond it in the
  direction last pressed, else to the one before it, else to the group's
  nearest. The route drops elements that are gone and leads to the next
  it remembers. A new element never takes focus, and is reached in the
  direction it appeared.
- **Quick presses** go by the last frame's layout, with transforms left
  out, so an animation's place is never aimed at. Two presses in one
  record are two moves.
- **A resting mouse** hovers nothing from a direction's press until it
  moves, so content that passes beneath it takes no selection.
- **The rules follow the input.** A press by touch or pointer holds the
  steady place (§8.3), and a direction the route, on one device in one
  session.

### 11.3 Intents

Queries that merge devices into what the user meant:

| Query | From |
|---|---|
| `clicked(id)` | click, tap, Enter/Space, `invoke` action |
| `manipulation(id) ?Manipulation` | drag, pinch, rotate, wheel, momentum, `scroll` action: translation, scale, rotation and pivot, summed over the frame; `translation` moves the content with the pointer, and against the wheel |
| `contextRequested(id)` | right click, long press, the menu key on the focused element, `show_menu` action |
| `doubleTapped(id)` | a second tap within the double-tap window, on an element with `double_tap` |
| `dismissed(id)` | Escape, back, a gamepad's `east` button, a popup the host closed (§7.3), while `id` or an element in its focus scope is focused; a `dismiss` action naming one of them |
| `adjusted(id) ?i32` | arrows on a focused slider, a dial, `adjust` action: right and up +1, left and down −1, and an action's own steps |
| `backRequested() bool` *(planned: `33-adaptive:05-shell`)* | `browser_back`, which is how a host sends the system's back; a mouse's back button; Alt and Left; and, but in the `desktop` idiom, Escape and a gamepad's `east`; never while focus is in a focus scope, whose overlay it dismisses |
| `navigated(id) ?NavigationDirection` | arrows, D-pad, on the focused element: `left`, `right`, `up` or `down`, the last this frame |

`navigated` returns a `NavigationDirection`, not `Layout`'s `Direction`,
which has no up or left. Only `doubleTapped` and `manipulation` need
`features.gestures`; the others come from keys and buttons too, so a
long press is the only part of `contextRequested` the feature adds.

An element has a hit region only when it declares interaction, focus,
gestures, scrolling, `disabled` or pointer capture; a query about any
other answers false forever. With `-Dzui-debug`, `clicked`, `pressed`,
`click`, `contextRequested`, `doubleTapped` and `manipulation` record
the id they were asked about, in memory fixed at `init`, and at the end
of the frame each recorded id whose element was declared that frame
without a hit region is counted once in
`Diagnostics.silent_input_queries` and listed by
`Frame.silentInputQueryIds`, which `zui_debug`'s panel names. It is not
a failure: `ok` and `check` ignore it. Ids past the record's capacity
are counted in `Diagnostics.unchecked_input_queries` and not checked
(§17.2). Without `-Dzui-debug` both fields are `void` and the queries do
nothing more.

### 11.4 Gestures

*Compiled out without `features.gestures`. `Element.gestures` is then
ignored rather than a compile error, so a widget declares its gestures
once for every context.*

Elements declare what they accept, as a packed set (`zui.Gestures`, one
byte) stored in their hit region:

```zig
.gestures = .{
    .pan = .vertical,   // the axes it scrolls or pans on, with any pointer: .horizontal, .vertical, .both
    .zoom = true,       // two-pointer scale and rotation
    .drag = true,       // moves a drag-and-drop payload (§11.5), not the view
    .long_press = true,
    .double_tap = true, // delays this element's single tap
    .custom = true,     // the application's recognizer claims or declines
},
```

Declaring any gesture makes an element interactive, as `focusable` does:
a map that pans is hovered, pressed and tapped like a button. A scroll
container accepts pan on its scrolled axes by default, with touch and
pen; the mouse scrolls it with the wheel, so a mouse drag in a list
stays with what it pressed, unless the container declares `pan` itself.

- **One rule decides.** Once a pointer passes the drag threshold
  (`Environment.drag_threshold`, 8 layout units unless the system says
  otherwise (§7.2), measured from where it pressed), its axis locks to
  the larger component of the motion, and the pointer goes to the
  innermost region under its press that accepts that motion component
  and still has room to move that way. That rule is also scroll
  chaining. The region that takes it keeps it until it lifts, and takes
  the other axis too if it pans on both, and the cursor is its own
  meanwhile (§7.3). Any other element it pressed loses the press, so it
  is neither `pressed` nor clicked. The motion is reported by
  `manipulation`, from where the pointer pressed, and a scroll container
  scrolls by it itself. The wheel goes to the innermost region that
  scrolls with room on its axis, or pans on it, likewise. With two
  pointers, scale and rotation go to the innermost region that accepts
  zoom: a pointer pressed while another is down, both inside such a
  region, makes the pair zoom it, taking both from what they pressed or
  panned, so a pinch that starts on a list inside a map zooms the map.
  `scale`, `rotation` (clockwise) and the centroid's `translation` are
  summed over the frame, and `pivot` is where the centroid ended. When
  one lifts, the other pans the region if it pans. A release nothing
  claimed is a tap.
- **Delays are opt-in and local.** Only an element with `double_tap`
  delays its single tap until the double-tap window passes
  (`Environment.double_click_seconds`, 0.3 s unless the system says
  otherwise, from the first tap's release to the second's); it is then
  `clicked`, and a second tap in time is `doubleTapped` instead. A press
  on an element with `long_press` held within the slop for
  `Environment.long_press_seconds` (0.5 s unless the system says
  otherwise) is `contextRequested` and not a tap. Both are timed by the
  events' instants and the record's `now`, and set the next frame's
  deadline (§6.6), so a replay fires them in the same frames.
- **Momentum** is state in the state table under the element, so it ends
  when the element is no longer declared, and it sets the next frame's
  deadline (§6.6). A pan released faster than `Gestures.fling_speed` (50
  layout units a second, measured over the events of the last 0.1 s
  before the release, by their instants) coasts on its axes, slowing by
  a factor of e every `Gestures.momentum_seconds` (0.325 s), so it
  travels about the release speed times that; each frame moves it to the
  record's `now`, before the record's events, as `manipulation` and a
  scroll container's offset. It stops below 10 units a second, at the
  end of a scroll container's content, or when a pointer presses on it,
  and asks for frames `Gestures.momentum_frame_seconds` (1/120 s) apart
  meanwhile. At most `max_input_contacts` elements coast at once; a
  fling beyond them does not coast and is reported on that limit.
- **Custom recognizers are code in declaration.** `ui.pointerEvents(id)`
  returns the frame's events of pointers pressed on or claimed by `id`,
  in order, as an iterator (`zui.PointerEvents`). A recognizer keeps its
  state in `state(id, T)`. An element with `custom` holds itself and its
  ancestors off a pointer, with every built-in gesture, until it calls
  `ui.claim(pointer)` or `ui.decline(pointer)`; the decision applies at
  the next `beginFrame`, a frame late, and no events are lost meanwhile:
  a declined pointer is arbitrated over all its motion since the press,
  and a claimed one takes its press from whatever else it pressed and is
  never a tap. A pointer released undecided is a tap. A module ships a
  recognizer as a plain function, as `zui_widgets`' `lasso` does.

### 11.5 Drag and drop

*Compiled out without `features.gestures`, like the gestures it is
arbitrated with.*

```zig
pub fn dragging(self: *const Self, source: Id) ?Drag                       // the pointer, where it is, and how far from its press
pub fn startDrag(self: *Self, source: Id, payload: anytype) void
pub fn dropped(self: *Self, target: Id, comptime Payload: type) ?Payload   // released on `target` this frame
pub fn draggedOver(self: *Self, target: Id, comptime Payload: type) ?Payload  // over `target` now
```

A drag source declares `.gestures.drag`, so §11.4 decides between
dragging, scrolling and clicking: past the touch slop, a source takes
the pointer on the axes no region around it pans on for that pointer, so
a card in a list that scrolls vertically drags sideways and scrolls the
list vertically, and with the mouse, which scrolls the list with its
wheel, drags on both axes. A region inside the source that pans on the
axis is nearer and takes it first. The source stays where it is laid out
and is neither scrolled nor clicked; `dragging` reports the pointer, and
the application draws what follows it, as a floating element with
`capture = false`. The cursor stays the source's until the release
(§7.3), so a source declares `.cursor = .grab` and the hand closes by
itself.

`startDrag` gives the drag its payload, called once `dragging` reports
it. Called while a pointer's press on the source is still down but
nothing drags it, it starts the drag with that pointer, taking it from
whatever else it pressed or panned: this is how a long press, or a
custom recognizer that claims the pointer, lifts a card out of a list
that pans on both axes. The payload lives in the state table under the
source, typed, and stays while the drag lasts, so dropping one type on a
target that expects another yields `null`, never a reinterpretation, and
the source may stop being declared while it is dragged. A drag released
in the record that started it, before declaration could give it a
payload, drops nothing, and neither does a cancelled pointer.

A target is any element with a hit region: `dropped` and `draggedOver`
answer for each region the hit test at the pointer passes through, the
topmost and those around it, so a list and the row a card was released
on both receive it. Data from outside the window is a `data_dropped`
event (§7.1), not this.

---

## 12. Persistent state

```zig
pub fn state(self: *Self, id: Id, comptime T: type) *T              // zeroed on first use
pub fn stateIfPresent(self: *Self, id: Id, comptime T: type) ?*T   // null instead of creating it
```

- **Keyed by `(id, type)`.** The same id can hold a `ScrollState` and an
  application's `Expanded` flag in separate slots, and asking for
  another type never returns the wrong one.
- **Fixed slots.** `@sizeOf(T) <= 64` and `@alignOf(T) <= 16`, checked
  at comptime; the error says to store an index to the application's own
  storage instead.
- **Eviction.** A slot untouched for `state_frames_until_eviction`
  frames is freed at the next `beginFrame`, with backward-shift
  deletion, so the table accumulates no tombstones. An element that
  disappears loses its state: the immediate-mode equivalent of
  unmounting.
- **Full table.** `state` returns zeroed scratch memory and the frame
  reports the `state_slots` limit (§17.2). Nothing is corrupted.
- **Kept while hidden** *(planned: `33-adaptive:04-kept-panes`)*. An
  element with `keep_state` and an id owns every slot used by its
  subtree, the application's own among them, and
  `ui.keepState(id: Id) void`, called in each frame it is not declared,
  keeps them from eviction, with those of subtrees kept inside it. It
  also remembers which of its elements was focused: when it is declared
  again and nothing else is focused, focus returns there. Momentum and a
  drag end as they would unkept. Each such element takes one slot, and
  kept slots count against `state_slots`. Past `max_kept_subtrees` in
  one frame, the first kept stay, the rest are evicted as ever, and the
  limit is reported (§17.2). At its default of 0 no slot records an
  owner, `Element.keep_state` is ignored and nothing is compiled.

Scroll offsets, focus, caret positions, gesture and momentum state,
motion and drag payloads all live here.

---

## 13. Output

### 13.1 Render commands

```zig
pub const RenderCommand = struct {
    bounds: Rect,       // layout units, snapped to physical pixels
    id: u64,            // the declaring element's id hash, for custom renderers and inspectors
    z: i16,             // `floating.z` of the outermost context around it but the root's, or 0
    payload: Payload,   // generated from Config
};
```

**Base commands** exist for every renderer: `rectangle`, `border`,
`text` (one per line), `clip_begin`, `clip_end`, plus `image` when
`ImageHandle` is set, `custom` when `CustomData` is set and `stream`
when `stream_paths` names a path. An `image` carries its handle, tint
and corner radius, as declared (§10.1); a `stream` its stream's id, its
corners, the path it takes this frame and what its placement is made of
(§16.9.2). **Optional commands** exist only when `Config.commands`
includes them: `gradient`, `shadow`, `backdrop_blur`,
`transform_begin`/`transform_end`, `material`, `path`.

`Payload` is a union built with `@Union` from exactly those variants, so
a renderer's exhaustive `switch` covers what it draws and nothing else.
Adding an optional command to zui never breaks an existing renderer;
adding a base command always does, at compile time.

A `text` command is one wrapped line (§9.2): its bytes, its style, its
index among its text's lines, where its decoration is, and its run, a
range of the frame's glyphs, which `Frame.glyphs()` returns, shaped once
by the text contract and kept by the core (§9.4). A renderer that draws
pixels sets each glyph of the run at the left of the command's bounds
plus its `x`, on the line's baseline plus its `y`, and lays nothing out;
one that draws cells, the semantics and the wire read the bytes, and the
wire sends them without the run, to be shaped again where they are
drawn.

```zig
pub const Text = struct {             // RenderCommand.Text: one wrapped line
    content: []const u8,              // its UTF-8, which cells, semantics and the wire read
    style: UndecoratedTextStyle,      // a `TextStyle` (§9.1) without its decoration
    line: u16,                        // its index among its text's lines; the 65,535th stands for every later one
    decoration: u16 = undecorated,    // into Frame.textDecorations(); u32 where a frame can decorate more texts
    first_glyph: u32,                 // into Frame.glyphs(): its run, in visual order
    glyph_count: u32,

    pub fn decorationIn(self: *const Text, decorations: []const TextDecoration) TextDecoration   // `.none` when undecorated
};
```

A decorated line (§9.1) is still one command. Few texts are decorated
and a frame moves and copies every command, so a decoration is not in
the command: `Frame.textDecorations()` returns one for each decorated
text of the frame, valid as long as its commands, which each of the
text's lines indexes. Whatever takes a frame's commands and draws,
hashes, prints or sends text takes these decorations beside them. A
renderer that draws pixels draws it as solid rectangles over the line's
decorated run: an underline beneath the line's glyphs, in the pieces
left between the letters that cross it, and a strike over them, always
in one. It lies where the line's font says, measured from the line's
baseline on the pixel grid, in whole device pixels: its thickness is the
style's, or the font's, rounded and at least one pixel; its ends are
rounded each on its own; an underline keeps its top, so a thicker one
grows downward, and a strike its middle. Inside a transform it is
rounded in the text's own space and then turned with the glyphs. A
renderer that draws cells sets the cells' underline or strike attribute,
whole, thickness aside.

**An underline's gaps.** With `skips_ink`, in a font whose
`coverageIsInk` (§9.4), an underline is left out where a glyph's
coverage reaches a quarter in the line's own rows of pixels, and for a
clearance of the line's thickness, so at least a pixel, on each side of
it. What crosses the line decides and nothing else does: not the glyph's
box, nor which letter it is, so a comma or the tail of a `Q` breaks a
line it reaches, and a line below every descender is whole. Gaps that
meet are one, and a piece no wider than the clearance with a gap at
either end is left out. A line whose pieces do not all fit beside its
glyphs is left out whole, its text drawn and the line reported (§17.2),
since part of it would look like more gaps.

A `path` (§10.4) carries no points itself. Its payload says where its
data starts in the frame's columns, which `Frame.paths()` returns, and
its bounds are the box of its points, controls included, grown by its
stroke's reach: half its width, or a trail's largest, times the larger
of √2 and, with mitre joins, its `mitre_limit`. They are layout units
and not snapped. A path with a fill and a stroke is two commands, the
fill's first.

```zig
pub const Path = struct {             // RenderCommand.Path
    origin: [2]f32,                   // the element's snapped content box's top left; every point is from here
    tolerance: f32,                   // layout units a flattened piece may stray from its curve (§13.6.2)
    first_point: u32,                 // into PathData.points, and a trail's widths and colors
    point_count: u32,
    first_verb: u32,
    verb_count: u32,
    first_weight: u32,
    paint: u32,                       // into PathData.paints
};

pub const PathData = struct {         // Frame.paths(): the columns every path of the frame shares
    points: []const [2]f32,
    verbs: []const PathVerb,          // enum(u8) { move, line, quadratic, cubic, conic, rational_cubic, close }
    weights: []const f32,
    widths: []const f32,              // features.trails; empty otherwise
    colors: []const Color,            // features.trails; empty otherwise
    paints: []const PathPaint,
};

pub const PathPaint = union(enum) {
    fill: struct { color: Color, rule: FillRule },
    stroke: struct {
        width: f32,
        color: Color,
        join: Join,
        mitre_limit: f32,
        cap: Cap,
        dashes: Dashes,
        dash_offset: f32,
        trail: enum(u8) { none, widths, colors, widths_and_colors },
    },
};
```

### 13.2 Order and snapping

`Frame.commands()` is in paint order: each stacking context's commands
together, its own in declaration order with the contexts it encloses
sorted around them by `z` (§8.4). So `z` never decreases across the
commands: a command's is that of its outermost context but the root's. A
border and its dividers are emitted after its element's subtree, inside
the element's own clip, which leaves them whole since both lie in its
box, except a border with an offset, which lies outside it. The focused
element's border, its focus ring when shown, is kept aside and drawn
after the rest of its stacking context's own commands, with the clip and
transforms it was declared in begun again around it, so a later
sibling's hover never covers it and a context the ring's encloses at a
higher `z` still does: one kept command a frame.

An element's rectangle is drawn where the layout placed it, on whole
device steps (§8.2): physical pixels on a display, cells in a terminal.
Emission rounds only what the layout does not place:

- **A line of text:** its width, and its top and its bottom, so lines of
  a fractional height still meet. A centered line leaves the odd step
  after it, on the left when its text is mirrored.
- **A length that grows or shrinks a rectangle,** so it moves both sides
  on its axis alike: a ring's offset and widths, a divider's thickness
  and the border widths it spans inside, and a shadow's offset and
  spread. A line's width is at least one step across its axis, so a
  hairline at a fractional scale still shows, and a one-unit divider in
  a terminal is one cell.
- **A divider's place** in its gap, with the odd step after it.
- **A clip,** and the origin of an element's paths, each edge on its
  own.

`Ui.pixelsPerUnit()` gives a widget the steps of a unit, for one that
works out a position from a length it also declares, as the scrollbar
does its thumb's from its inset. A path is not snapped: its points, its
widths and its bounds stay as declared, and a stroke is as wide as it
says, however thin, so one a quarter of a pixel wide covers a quarter of
each pixel it crosses (§13.6.4).

### 13.3 Lowering

Emission replaces what the renderer did not declare, so the renderer
never sees it:

| Optional | Lowered to |
|---|---|
| gradient | a rectangle in its mean color, in OKLab |
| shadow, glow | nothing |
| backdrop blur | a rectangle in its tint |
| transform | the untransformed element; its hit region stays untransformed |
| material | the element's fallback background |
| a corner shape outside `Config.corner_shapes` | the same corners, round, listed in `Diagnostics.lowered_corner_shapes` |
| `ExtendedColor` without `zui_extended_color` | the color clamped to `Color`, and `Diagnostics.clamped_colors` set when that changed it |
| path | rectangles: dots along each stroke, rows across each fill |

A path is lowered through the flattening the scene builder uses
(§13.6.2), at the frame's scale. Each piece of a stroke becomes dots,
rectangles of side s = max(its width, one device step) and corner radius
s / 2, centred at its start and every s / 2 along it to its end, in its
color there, a trail's width and color at that point. A fill becomes,
for each row of device steps its outline crosses, a rectangle one step
tall from each crossing of the row's middle to the next where its rule
finds the winding inside, in its color. A path whose rectangles do not
all fit `max_render_commands` is left out whole and counted on it
(§17.2).

Capabilities are comptime-known, so lowering costs nothing when the
renderer supports everything, and each lowering is listed in the frame's
diagnostics for the inspector. A widget asked for an icon its skin has
no font for draws none and counts it, with `ui.countMissingIcon()`, in
`Diagnostics.missing_icons`; like a lowering, it is not a failure.

### 13.4 Hit regions and chrome

Hit regions carry the id, rectangle, clip, layer, flags and accepted
gestures of every interactive element, and of every floating element
with `capture = true`. An element with a path that declares
`.hit = .{ .stroke = reach }` is hit along that path instead of across
its rectangle (§10.4).

*With `features.chrome_regions`.* A window opened with
`WindowOptions.title_bar = .custom` leaves its title bar to the
application, and `Environment.custom_title_bar` says whether it did. The
application marks the parts it draws with `Element.chrome`: a
`title_bar`, which a press drags, a double click maximizes and a
secondary click opens the window menu on; the `minimize_button`,
`maximize_button` and `close_button`, which the host works itself when a
press and its release land on them, as the system's own; and `resize_*`
edges and corners. `Frame.chromeRegions()` lists them in tree order,
each with its id and its bounds as laid out:

```zig
pub const ChromeKind = enum(u8) { title_bar, minimize_button, maximize_button, close_button,
    resize_top, resize_bottom, resize_left, resize_right, resize_top_left, resize_top_right, resize_bottom_left, resize_bottom_right, client };
pub const ChromeRegion = struct { id: u64, bounds: Rect, kind: ChromeKind };
```

Each title bar is followed by a `client` region for every interactive,
disabled or scrolling element inside it that declares no chrome, so a
search field or a tab in the title bar stays the application's. Where
regions overlap, the later one is on top. Each element adds at most one
region, so the list never overflows. `zui_app` hands the list to the
host's `zuiChromeRegions` with every frame (§16.3). The host answers the
window manager from its copy (`WM_NCHITTEST` on Windows,
`xdg_toplevel.move` and `resize` on Wayland), and still forwards the
pointer over the caption buttons, so they show hover and press. A press
the host works ends as `pointer_cancel`, not a release, so zui reports
no click and an application that works the buttons on `clicked`, for the
keyboard and assistive technologies, never works one twice. Chrome
changes nothing about an element's interaction, and a frame without the
feature lists none and costs nothing.

### 13.5 Semantics

*With `features.semantics`. The vocabulary below is the second breaking
change's (§7); `23-accessibility:01-semantics` builds what it adds.*

`.semantics = .{ .role = .button, .label = "Save" }` adds an entry to
`Frame.semantics()`: id, role, label, description, value, bounds, state,
supported actions, a heading's or a tree item's level, its place in a
set or a grid, its relations and its live setting, in tree order, each
with the index of the nearest entry around it and the ids of the entries
inside it, and, for an element that scrolls, where its view lies over
its content (`SemanticScroll`: offset, content and viewport sizes, and
the axes it scrolls on, as the frame's layout placed them). A host that
declares `zuiSemantics` (§16.3) is handed what changed after each
`endFrame` and bridges it to the platform's accessibility API; the
window is opened with room for it (`WindowOptions.semantics`). Actions
come back as `action` events naming the id, answered by the same queries
as other input (§11.3). An element's flags and gestures are the actions
it reports, beyond those it declares: `invoke` when it is interactive,
`focus` when focusable, `scroll` when it scrolls or pans, `show_menu`
when it takes a long press; a disabled element reports and takes none.
An element's bounds are its hit region (§11.1): its box, grown about its
middle to its `hit_size`.

```zig
pub const Semantics = struct {
    role: SemanticRole,
    label: []const u8 = "",        // copied
    description: []const u8 = "",  // copied: read after the label, as a hint
    value: SemanticValue = .none,  // .text (copied), or .range: value, min, max, step
    selection: ?[2]u32 = null,     // a text value's selection, anchor and active end, as byte offsets
    state: SemanticState = .{},    // see below; zui adds disabled and focused
    actions: Actions = .initEmpty(),
    level: u8 = 0,                 // a heading's level, or a tree item's depth, 1 for the topmost; 0 for none
    live: Live = .off,             // off, polite or assertive: a change to its label, value or text is announced
    set: ?SetPosition = null,      // .{ .index, .count }: its place, from 1, among items a view shows only some of
    cell: ?GridCell = null,        // .{ .row, .column, .row_span, .column_span }, from 0; on a grid, its row and column counts
    relations: Relations = .{},    // labelled_by, described_by, controls, error_message: element ids
    agent: AgentExposure = .inherit,  // with features.assist: hidden, read, act, irreversible (§19.15.2)
    area: AgentArea = .none,          // with features.assist: the area an agent is granted (§19.15.2)
};
pub const SemanticState = packed struct {
    checked: SemanticChecked = .none,    // none (cannot be checked), unchecked, checked or mixed; .of(?bool)
    expanded: SemanticExpanded = .none,  // none (neither expands nor collapses), collapsed or expanded; .of(?bool)
    selected: bool = false, pressed: bool = false,   // pressed: a toggle button that is on
    disabled: bool = false, focused: bool = false,
    concealed: bool = false,       // a text field whose text is not shown, as a password's
    read_only: bool = false, required: bool = false, invalid: bool = false,
    busy: bool = false,            // its content is changing; read it when it is not
    modal: bool = false,           // a dialog that keeps focus inside it
    multiline: bool = false, multiselectable: bool = false,
};
pub const Action = union(ActionKind) { invoke, focus, adjust: i32, scroll: [2]f32, show_menu, dismiss,
    set_text: []const u8, set_selection: [2]u32 };

pub fn announce(self: *Self, text: []const u8, politeness: Live) void   // ui.announce("Saved", .polite)
```

The roles:

| Group | Roles |
|---|---|
| controls | `button`, `toggle_button`, `link`, `checkbox`, `toggle` (a switch), `radio`, `slider`, `spin_button`, `progress_bar`, `scroll_bar`, `splitter`, `text_field`, `search_field`, `combo_box` |
| choices | `radio_group`, `list_box`, `option`, `list`, `list_item`, `tab_list`, `tab`, `tab_panel`, `tree`, `tree_item` |
| tables | `grid`, `table`, `row`, `column_header`, `row_header`, `cell` |
| menus and bars | `menu`, `menu_bar`, `menu_item`, `menu_item_checkbox`, `menu_item_radio`, `toolbar`, `status_bar` |
| windows and messages | `dialog`, `alert_dialog`, `alert`, `status`, `tooltip` |
| content | `group`, `label`, `heading`, `paragraph`, `image`, `separator`, `scroll_area`, `document`, `figure` |
| landmarks | `region`, `navigation`, `main`, `search`, `banner`, `content_info`, `complementary`, `form` |

- **Text.** A `text_field` or `search_field` reports its text as its
  value and its selection; `set_text` and `set_selection` come back from
  an assistive technology that edits it, as Narrator's and TalkBack's
  editing does, and are answered by `textEdits()`, as a host's edit is
  (§7.4). A concealed field reports `state.concealed`, and the core
  copies none of its text into the frame: its value is as many bullets
  as it has characters. Its agent exposure, left to `.inherit`, is
  `hidden` (§19.15.2).
- **Where a field's characters are** *(planned:
  `23-accessibility:01-semantics`)*. While assistive technology listens,
  a field that is not concealed also reports each of its lines in view,
  with its box and bytes, and where each character stands in it, as its
  caret would (§9.4). A host answers the rectangles of a range and the
  character at a point from them, on any thread. A concealed field
  answers with its bounds and its caret, since its characters' widths
  would hint at what it holds, and any other text with its bounds.
- **Live regions.** A node whose `live` is not `off` has a change to its
  label, value or text read out, politely after what is being read or at
  once, as a toast's or an error's. `ui.announce` reads a message no
  element shows. Both go out in the update's `announcements`.
- **Relations** name elements by id: the label a field is labelled by,
  the text that describes it, the panel a tab controls and the message
  that says a value is invalid. An id no node has is left out.
- **Agents.** With `features.assist`, each node carries its exposure and
  area, resolved by inheritance, and whether it is `person_only`, as
  §19.15.2 and §19.15.4 state them: 8 bytes more a node.

**Sent as changes.** `Frame.semanticsUpdate()` is what changed since the
last update a host was handed:

```zig
pub const SemanticsUpdate = struct {
    whole: bool,                         // forget every node first: the first update, and one after a host dropped any
    nodes: []const SemanticNode,         // each node added or changed, parents before children
    removed: []const u64,                // the ids of nodes gone
    focus: u64 = 0,                      // the focused node's id; 0 for none
    announcements: []const Announcement, // .{ .text, .politeness }, in order
    pub fn isEmpty(self: *const SemanticsUpdate) bool
};
```

A node changed when any of its fields did, its children's ids among
them, so a host that keeps nodes by id stays a copy of the tree. The
core makes an update only while `Environment.assistive_technology` is
true, and `zui_app` calls `zuiSemantics` only with one that is not
empty: a frame whose semantics did not change, or one no client listens
to, hands the host nothing. The update that follows
`assistive_technology` turning true is whole. `Frame.semantics()` still
lists every node, for an inspector and for `zui_agent`'s views.

`invoke` is a click, `focus` moves focus as Tab would, `adjust` adds its
steps to `adjusted`, `scroll` moves a scroll container as the wheel does
and is reported by `manipulation`, `show_menu` is a context request,
`dismiss` a dismissal, and `set_text` and `set_selection` are text
edits. Labels, descriptions and text values are copied into the frame,
counted against `max_text_bytes`; one that does not fit is cut at a
character and reported (§17.2). Without the feature, `Element.semantics`
is ignored, `action` events are dropped, and none of this is compiled;
`ui.announce` and `Frame.semanticsUpdate` are compile errors,
`"zui: announce() needs Config.features.semantics = true"` and
`"zui: semanticsUpdate() needs Config.features.semantics = true"`.

| Part | Windows | Wayland and X11 | The web | Android | iOS |
|---|---|---|---|---|---|
| the bridge | UI Automation: `IRawElementProviderFragment`, `IRawElementProviderFragmentRoot` | AT-SPI over D-Bus: `org.a11y.atspi.Accessible`, `Component` | a mirror of the tree in the document over the canvas | `AccessibilityNodeProvider`, `AccessibilityNodeInfo` | `UIAccessibilityElement` in a `UIAccessibilityContainer` |
| roles | `UIA_*ControlTypeId`, with `LandmarkType` | `ATSPI_ROLE_*`, with landmarks as `ATSPI_ROLE_LANDMARK` and an attribute | ARIA's `role` | `className` and `roleDescription`, `CollectionInfo`, `CollectionItemInfo` | `accessibilityTraits`, `accessibilityContainerType` |
| value, range and text | `ValuePattern`, `RangeValuePattern`, `TextPattern` | `Value`, `Text`, `EditableText` | `aria-valuenow`, `aria-valuetext`; a mirrored field's value and selection | `setText`, `setTextSelection`, `RangeInfo`, `ACTION_SET_TEXT`, `ACTION_SET_SELECTION` | `accessibilityValue`, `UIAccessibilityTraitAdjustable`, `UITextInput` |
| state | `TogglePattern`, `ExpandCollapsePattern`, `SelectionItemPattern`, `IsPassword`, `IsRequiredForForm`, `IsDataValidForForm` | `ATSPI_STATE_*` | `aria-checked`, `aria-expanded`, `aria-selected`, `aria-pressed`, `aria-required`, `aria-invalid`, `aria-busy`, `aria-modal`, a password field | `setChecked`, `setSelected`, `setPassword`, `setContentInvalid`, `setStateDescription` | `UIAccessibilityTraitSelected`, `NotEnabled`, `accessibilityViewIsModal` |
| set, grid and relations | `GridPattern`, `GridItemPattern`, `TablePattern`, `PositionInSet`, `SizeOfSet`, `LabeledBy`, `DescribedBy`, `ControllerFor` | `Table`, `TableCell`, `ATSPI_RELATION_*` | `aria-posinset`, `aria-setsize`, `aria-rowindex`, `aria-colindex`, `aria-labelledby`, `aria-describedby`, `aria-controls`, `aria-errormessage` | `CollectionItemInfo`, `setLabeledBy` | `accessibilityRowRange`, `UIAccessibilityContainerDataTable` |
| live regions and announcements | `LiveSetting`, `UiaRaiseNotificationEvent` | the `live` attribute, the `Announcement` signal | `aria-live`, a live region's text | `setLiveRegion`, `TYPE_ANNOUNCEMENT` | `UIAccessibility.post(.announcement)` |
| changes | `UiaRaiseStructureChangedEvent`, `UiaRaiseAutomationPropertyChangedEvent` | `ChildrenChanged`, `PropertyChange`, `StateChanged` signals | the mirror's elements changed in place | `TYPE_WINDOW_CONTENT_CHANGED` with its change types | `UIAccessibility.post(.layoutChanged)`, `.screenChanged` |
| actions | `InvokePattern`, `SetFocus`, `RangeValuePattern.SetValue`, `ScrollPattern`, `ValuePattern.SetValue` | `Action`, `Component.GrabFocus`, `EditableText.SetTextContents` | the mirror's `click`, `focus`, `input` | `performAction` with `ACTION_CLICK`, `ACTION_FOCUS`, `ACTION_SCROLL_*`, `ACTION_SET_TEXT` | `accessibilityActivate`, `accessibilityIncrement`, `accessibilityScroll`, `accessibilityPerformEscape` |
| listening | `UiaClientsAreListening` | `org.a11y.Status.IsEnabled` | assumed | `AccessibilityManager.isEnabled` | `isVoiceOverRunning` |

### 13.6 Drawing *(planned: stage 17)*

`zui_draw` (§3.1) is the one consumer of a frame's commands for every
output that draws pixels. Its **scene builder** turns the commands into
**primitives** in paint order, grouped into **batches**; a GPU backend
executes them through the GPU contract, and the **CPU reference**
executes them on the processor. This section is what "correct" means for
a pixel: the CPU reference computes it exactly as written here, the same
on every machine and in every optimize mode, and a GPU backend is held
to the reference within the renderer suite's tolerances
(`17-draw:04-conformance-on-the-reference`). Today no renderer draws
this way; ARCHITECTURE.md §7 lists how each differs.

#### 13.6.1 Pixels and arithmetic

- **Device pixels.** A target is W × H pixels, its origin at the top
  left, x to the right and y down. Pixel (i, j) covers \[i, i + 1) ×
  \[j, j + 1), and its one sample point is its centre, (i + 0.5, j +
  0.5). Every shape's coverage is a function of that point; nothing is
  multisampled and nothing is tessellated. A target is at most 16,384
  pixels on a side.
- **From layout units.** The builder multiplies layout units by the
  frame's `scale × zoom` (§13.2), after the bounds were snapped, so a
  snapped edge lies on a pixel boundary.
- **Arithmetic.** Every formula is IEEE-754 binary32, each operation
  rounded to nearest, ties to even, evaluated in the order written (left
  to right, as Zig evaluates it), and never contracted into a fused
  multiply-add; on 32-bit x86 it is SSE2's arithmetic, never x87's.
  `@sqrt` is correctly rounded. `pow` and `cbrt` are `std.math`'s, the
  ones `zui.Color` and `zui.ExtendedColor` mix with; a build that links
  a C library may take their `@exp` and `@log` from the platform's, so a
  color mixed through them may differ in its last bit there. A
  conversion to `f16` rounds to nearest, ties to even.
  `clamp(x, low, high)` is `@min(@max(x, low), high)`. The scene builder
  keeps the same rules, so the same frame gives the same primitives on
  every target. The formulas guard every quantity a GPU might flush to
  zero.

#### 13.6.2 Primitives

A primitive is one record, the same size for every kind, so one array
holds a frame's primitives in paint order and one draw can execute a run
of any kinds. Each is an `extern struct`, 4-byte aligned, and a
`Primitive` is the `extern union` of the six. Its colors are the
context's color type as declared (§18.4): `zui.Color`, 4 bytes, makes a
record 64 bytes; `zui.ExtendedColor`, 8 bytes, makes it 72. Every byte a
kind does not name is zero.

```zig
pub const Kind = enum(u8) { rectangle, glyph, image, shadow, segment, fill };
pub const Fill = enum(u8) { solid, linear_gradient };

pub const Header = extern struct {          // 8 bytes, at offset 0 of every kind
    kind: Kind,
    corner_shape: zui.CornerShape,          // round 0, continuous 1, chamfer 2
    fill: Fill,                             // a rectangle's; solid in every other kind
    reserved: u8 = 0,
    clip: u16,                              // into the frame's clips; 0 is the whole target
    transform: u16,                         // into the frame's transforms; 0 is none
};

pub const Rectangle = extern struct {
    header: Header,
    bounds: [4]f32,                         // 8: left, top, right, bottom
    radii: [4]f32,                          // 24: top left, top right, bottom right, bottom left
    edge: extern union {                    // 40
        border_widths: [4]f32,              // solid: left, top, right, bottom; zero for a fill alone
        gradient: [4]f32,                   // linear_gradient: step_x, step_y, start, 0
    },
    first: Color,                           // 56: solid: the fill; linear_gradient: from
    second: Color,                          // 56 + @sizeOf(Color): solid: the border; linear_gradient: to
};

pub const Glyph = extern struct {
    header: Header,
    bounds: [4]f32,                         // 8: the glyph's coverage, left, top, right, bottom
    atlas: [4]u16,                          // 24: x, y, width, height, in texels of its atlas page
    reserved: [24]u8 = @splat(0),           // 32
    color: Color,                           // 56
    texture: u16,                           // 56 + @sizeOf(Color): into the frame's textures
};

pub const Image = extern struct {
    header: Header,
    bounds: [4]f32,                         // 8
    radii: [4]f32,                          // 24
    source: [4]f32,                         // 40: left, top, right, bottom, from 0 to 1 of the image
    tint: Color,                            // 56
    texture: u16,                           // 56 + @sizeOf(Color): into the frame's textures
};

pub const Shadow = extern struct {
    header: Header,
    bounds: [4]f32,                         // 8: the shape that casts it, moved and spread
    radii: [4]f32,                          // 24
    blur: f32,                              // 40
    reserved: [12]u8 = @splat(0),           // 44
    color: Color,                           // 56
};

/// How a segment ends at `from` or at `to`: a cap, where its line or
/// one of its dashes ends, or a joint with the piece before or after it.
pub const End = enum(u8) { butt, round, square, round_join, mitre_join, bevel_join };

pub const SegmentHeader = extern struct {   // Header's layout, its bytes 1 and 2 the ends
    kind: Kind,                             // segment
    start: End,                             // at from
    finish: End,                            // at to
    reserved: u8 = 0,
    clip: u16,
    transform: u16,
};

pub const Segment = extern struct {
    header: SegmentHeader,
    points: [4][2]f32,                      // 8: before, from, to, after; before is zero when start is a cap, after when finish is
    half_widths: [4]f32,                    // 40: at each of points, zero at one that is zero
    from_color: Color,                      // 56
    to_color: Color,                        // 56 + @sizeOf(Color)
};

pub const FillHeader = extern struct {      // Header's layout, its byte 1 the rule
    kind: Kind,                             // fill
    rule: zui.FillRule,                     // non_zero 0, even_odd 1
    reserved: [2]u8 = @splat(0),
    clip: u16,
    transform: u16 = 0,                     // always 0: a band's edges are on the device
};

pub const FillBand = extern struct {
    header: FillHeader,
    bounds: [4]f32,                         // 8: the band, on whole device pixels
    first_edge: u32,                        // 24: into the frame's edges
    edge_count: u32,                        // 28
    reserved: [24]u8 = @splat(0),           // 32
    color: Color,                           // 56
};
```

Beside the primitives, a frame has three tables, each indexed by a
`u16`: **clips**, each `[4]f32` left, top, right, bottom in device
pixels, entry 0 the whole target; **transforms**, each a pair of affine
maps `[6]f32` (a, b, c, d, e, f, mapping (x, y) to (a·x + c·y + e, b·x +
d·y + f)), `to_device` and its inverse `to_local`, entry 0 the identity;
and **textures**, entry by entry the glyph atlas's pages and the images
the frame draws, each image handle given an entry the first time it is
drawn, and the content streams it draws, each an entry naming the
stream, which the executor binds to the stream's newest finished frame
when it executes, its source mapped to the part that frame drew
(§16.9.4). A fourth table, indexed by a `u32`, holds the frame's
**edges**, each a `[4]f32` x0, y0, x1, y1: one straight edge of a fill's
outline in device pixels, 16 bytes, one `RGBA32F` texel, which a band
reads as the run from `first_edge`, `edge_count` long.

**What the builder guarantees,** so an executor checks none of it:

- every `f32` is finite and within ±2²⁴; radii and blurs are at most
  16,384 pixels;
- bounds are in the primitive's own pixels: the device's when its
  transform is 0, and otherwise those of the frame it was declared in,
  which `to_device` maps to the device;
- left < right and top < bottom, and a command with no area makes no
  primitive;
- each radius is at least 0 and at most half the shorter side of its
  bounds; border widths and blurs are at least 0;
- every index names an entry of its table, and a band's run of edges
  lies in the edge table;
- a segment's four points are each at least 1/1024 of a pixel from the
  next that is not zero, its half widths are from 0 to 16,384, and the
  two records of a joint hold the same three points, the same half
  widths at them and the same end there; every segment and band of a
  path has its clip, and every segment its transform;
- a band's bounds lie on whole pixels, at most 8 rows apart, and none of
  its edges is horizontal;
- a primitive whose touched pixels (§13.6.4) are empty, or whose colors
  are all transparent, is not made; that is culling, not overflow.

**From commands.** Each command becomes primitives, in its order:

| Command | Primitives |
|---|---|
| `rectangle` | a solid rectangle, its color first, its border widths zero |
| `border` | a solid rectangle, transparent first, its color second, its widths |
| `gradient` | a `linear_gradient` rectangle: with d = (cos angle, sin angle), the bounds' width w and height h in pixels and their centre (x, y), length = abs(w·d.x) + abs(h·d.y); step = d / length and start = 0.5 − (step_x·x + step_y·y), or step 0 and start 0.5 when length is 0 |
| `text` | a glyph for each glyph of the command's run (§9.4, §13.1) that covers a pixel, in the style's color; bounds are its coverage's rectangle and `atlas` its texels; for a decorated line (§13.1) also a solid `rectangle` for each piece of an underline, before the glyphs, or one for a strike, after them |
| `image` | an image, its tint and corners, source 0, 0, 1, 1 |
| `shadow` | a shadow: the bounds moved by the offset and grown by the spread on every side, the spread first raised to at least minus half the shorter side; each radius grown by the spread times m (§13.6.4), then clamped to half the shorter side |
| `clip_begin`, `clip_end` | none: the clip stack; an entry is the device bounding box of the clip through its transforms, intersected with the enclosing entry |
| `transform_begin`, `transform_end` | none: the transform stack; an entry composes the scale, the enclosing transforms and this one |
| `backdrop_blur` | on a device whose `zui_draw.Device.backdrop_blurs` is true, a batch of its own: one solid rectangle, its tint first, even a clear one, its corners, clip and transform, naming its command, beneath which the renderer first draws what lies there blurred, inside the same shape; on any other device the same rectangle among the others, listed as lowered |
| `material` | a batch of its own: one solid rectangle, its fallback first, its corners, clip and transform, which the material's pipeline draws in its place (§16.8); on a device whose `zui_draw.Device.materials` is false, the same rectangle among the others, listed as lowered |
| `custom` | a batch boundary that hands the command to the renderer in its place |
| `path` | a fill's bands, then a stroke's segments, as *A path's primitives* says below; on a device whose `zui_draw.Device.paths` is false, the rectangles of §13.3's lowering, listed as lowered |
| `stream` | by its path (§16.9.2): `texture`, an image of the stream's texture entry, tint white, its corners, source 0, 0, 1, 1; `layer_below`, a batch of its own, one solid rectangle, transparent, square, over its bounds, which the renderer draws with `replace` blending, so the window's pixels there are cleared; `layer_above`, none |

**A path's primitives.** A path (§10.4) is drawn as **segments**, one
for each straight piece of its stroke, and **bands**, `fill` primitives,
each a strip of its fill 8 device pixels tall. A segment holds the
points before and after its piece on its line, so it knows its two
joints and covers its side of each; a band reads its edges from the
frame's edge table. The builder makes them so:

1. **Points.** Each point is `origin + point` in layout units. A
   coordinate that is not finite, or whose pixels pass ±2²⁴, and a
   weight that is not finite and above 0, end the subpath before the
   verb that names it, and the next verb whose end point is finite
   starts a new subpath there, as a `move` does: a gap in a series.
2. **Flattening.** Every curve is cut into straight pieces of equal
   parameter, `pieceCount` of them, each from `curvePoint` at k / count
   to (k + 1) / count, within the command's `tolerance`, in layout
   units; then each point is multiplied by the frame's `scale × zoom`,
   into the primitive's own pixels. The core computes the tolerance when
   it emits the path, 0.25 / (scale × zoom × `stretch` of the linear
   part of the transforms around the element, composed, or 1 with none):
   a quarter of a device pixel. It is the core's own flattening,
   `zui.paths`, which its hit test (§10.4) and its lowering (§13.3) also
   use, so a stroke is hit and lowered where it is drawn. A point within
   1/1024 of a pixel of the one before it on its subpath is dropped, so
   every piece has a length; a subpath left with one point draws a dot,
   a disc of the stroke's width, when its cap is round, and nothing
   otherwise; a fill's subpath of fewer than three points fills nothing.

```zig
const most_pieces = 1024;

/// How many pieces flatten a curve of 3 or 4 controls within
/// `tolerance`: Wang's formula, with every weight 1 for a polynomial
/// curve, and for a rational one bounded by its lightest weight and how
/// its weights bend. The curve stays within the tolerance of its pieces
/// below `most_pieces`.
fn pieceCount(controls: []const [2]f32, weights: []const f32, tolerance: f32) u32 {
    var low = controls[0];
    var high = controls[0];
    for (controls[1..]) |control| {
        low = .{ @min(low[0], control[0]), @min(low[1], control[1]) };
        high = .{ @max(high[0], control[0]), @max(high[1], control[1]) };
    }
    const centre: [2]f32 = .{ (low[0] + high[0]) * 0.5, (low[1] + high[1]) * 0.5 };
    var reach: f32 = 0;
    var lightest = weights[0];
    for (controls, weights) |control, weight| {
        const from_centre: [2]f32 = .{ control[0] - centre[0], control[1] - centre[1] };
        reach = @max(reach, @sqrt(from_centre[0] * from_centre[0] + from_centre[1] * from_centre[1]));
        lightest = @min(lightest, weight);
    }
    var bend: f32 = 0;
    for (0..controls.len - 2) |i| {
        var second: [2]f32 = undefined;
        for (0..2) |axis| second[axis] = (weights[i] * (controls[i][axis] - centre[axis]) -
            2 * (weights[i + 1] * (controls[i + 1][axis] - centre[axis]))) +
            weights[i + 2] * (controls[i + 2][axis] - centre[axis]);
        const weight_second = (weights[i] - 2 * weights[i + 1]) + weights[i + 2];
        bend = @max(bend, @sqrt(second[0] * second[0] + second[1] * second[1]) + reach * @abs(weight_second));
    }
    const degree: f32 = @floatFromInt(controls.len - 1);
    const count = @ceil(@sqrt((degree * (degree - 1)) * bend / ((8 * tolerance) * lightest)));
    return @intFromFloat(clamp(count, 1, most_pieces));
}

/// The point at t of a rational Bézier curve of 3 or 4 controls.
fn curvePoint(controls: []const [2]f32, weights: []const f32, t: f32) [2]f32 {
    const s = 1 - t;
    const basis: [4]f32 = if (controls.len == 3)
        .{ s * s, 2 * (s * t), t * t, 0 }
    else
        .{ (s * s) * s, 3 * ((s * s) * t), 3 * (s * (t * t)), (t * t) * t };
    var x: f32 = 0;
    var y: f32 = 0;
    var w: f32 = 0;
    for (controls, weights, 0..) |control, weight, i| {
        const b = basis[i] * weight;
        x += b * control[0];
        y += b * control[1];
        w += b;
    }
    return .{ x / w, y / w };
}

/// How far a linear map stretches any length: its largest singular
/// value, for (x, y) to (a·x + c·y, b·x + d·y).
fn stretch(a: f32, b: f32, c: f32, d: f32) f32 {
    const p = a * a + b * b;
    const q = c * c + d * d;
    const r = a * c + b * d;
    return @sqrt((p + q + @sqrt((p - q) * (p - q) + 4 * (r * r))) * 0.5);
}
```

The bound is Wang's for a polynomial curve, and for a rational one it
holds because the curve is the projection of a polynomial curve in (w·x,
w·y, w): its chord's error there is at most count⁻² · degree·(degree −
1\) / 8 times the largest second difference of the weighted controls,
with the origin anywhere in the controls' hull, which `reach` bounds,
and projecting divides it by a weight no smaller than the lightest. A
quarter of a circle of radius 100 pixels, a conic of weight √½, takes 15
pieces and strays 0.15 pixels; the same controls at a weight of 0.01 or
of 50 take 119. 3. **Strokes.** Each piece is a segment, with the points
before and after it on its subpath, a closed subpath's last piece
followed by its first. An end of an open subpath, and each end of a
dash, is the stroke's cap; every other end is its join, the same in both
records of a joint: `round_join`, `mitre_join`, or `bevel_join` for a
bevel and for a mitre past its limit, where @sqrt(dot(s, s)) ×
`mitre_limit` < 2 for s the sum of the two pieces' unit directions; a
trail's are `round_join`. Its half widths are half the width, or a
trail's width at each point, times `scale × zoom`, a width that is not
finite or below 0 taken as 0, at most 16,384; its colors are the
stroke's, or a trail's at each point. Dashes are measured along the
flattened line in layout units times `scale × zoom`, from each subpath's
start, `dash_offset` into the pattern, each piece's length added in
order; a dash's ends split the pieces they fall in, and a dash of length
0 is a dot when the cap is round and nothing otherwise. A pattern with a
length that is not finite or below 0, or that sums to less than the
shortest piece, 1/1024 of a pixel, draws the line whole. A segment's
painted area is the box of `from` and `to` grown by the larger of its
two half widths times the larger of √2 and, at each `mitre_join` end, 2
/ @sqrt(dot(s, s)). 4. **Fills.** Every subpath is closed, flattened,
and each point taken through `to_device` onto the device. Each piece is
an edge, but for one with no height, which crosses nothing. Rows 8k to
8k + 8 of the device, for each k from the outline's top to its bottom,
are each a band: its edges are those whose rows overlap it, in the order
the pieces were made, an edge crossing several bands stored once in
each, cut to its rows, so that a band adds no winding to the next band's
rows, which its touched pixels reach; its bounds are, left and right,
the least and greatest x of those edges within its rows, rounded out to
whole pixels, and top and bottom its rows within the outline's, rounded
out. A band with no edges is not made. Its painted area is its bounds.

**Limits.** The builder's memory is fixed at `init`: its primitives,
clips, transforms, textures, batches and edges each have a capacity, the
tables but edges at most 65,535. A command whose primitives do not all
fit is left out whole, a line of text with all its glyphs, and counted
in the frame's diagnostics by the capacity's name (§17.2); the commands
after it are still drawn if they fit. A clip or a transform that does
not fit leaves out every command inside it, counted the same way, so
nothing is drawn outside its clip.

A path is a command like any other: its segments, bands and edges all
fit, or it is left out whole. `zui_draw.Capacities.edges` is 65,536 by
default, 1 MiB, and a builder whose command type has no `path` reserves
no edge table. Segments share `Capacities.primitives`, 65,536 by
default, with every other kind, and a curve's pieces grow with the
square root of the scale, as Wang's formula does: the node graph's 500
edges are 19,350 segments at a scale of 1 and 27,267 at 2, and the
sparklines' areas 26,800 edges and 33,200. So which paths fit can depend
on the display, and on the order they were declared in: an application
sizes its capacities for its densest display, from
`zui_draw.Diagnostics.peak_needed`, the most each capacity was asked of
by any frame since `init`, at whatever scale, beside `needed`, this
frame's, and `segments` and `bands`, the primitives this frame's paths
made. A device whose `zui_draw.Device.paths` is false, as a GPU
backend's before `17-draw:13-gpu-paths`, gets each path as the
rectangles of §13.3, listed in `Diagnostics.lowered` as `path`.

#### 13.6.3 Batches and layers

- **Order.** Primitives are in the commands' paint order (§13.2): each
  stacking context's together, sorted by `z` around its own content. The
  builder never reorders them, and a context is not a boundary:
  primitives of every context share batches.
- **A batch** is a run of consecutive primitives that one draw executes.
  Within it, each primitive blends over everything drawn before it, as
  if drawn alone and in order.
- **What ends a batch:** a primitive that needs a texture when the
  batch's 8 texture slots are full of others; a batch boundary (a
  backdrop blur, a custom command); a material, whose rectangle is a
  batch alone, binding no texture and naming its command; a content
  stream's hole, a batch alone drawn with `replace` blending; and
  nothing else.
- **A clip is carried by each primitive,** as its index, so a clip never
  ends a batch; nor does a transform, a kind, a corner shape or a color.
  A batch's clip would end it at every clip the frame begins and ends,
  and a scrolling list begins one for each of its containers.
- **The edge table is bound with every batch,** as the clip and
  transform tables are, so a band ends no batch, and a frame's paths
  share its batches.
- So a frame with one atlas page and no image, material, backdrop blur
  or custom command is one batch, one draw.

#### 13.6.4 Coverage

A primitive's coverage at a pixel is the fraction of the pixel's area
its shape covers, from 0 to 1, computed from the shape at the pixel's
centre, then multiplied by the clip's and quantized to 8 bits.

**The pixels touched.** A primitive's painted area is its bounds, a
blurred shadow's grown by its reach (below), and a segment's as §13.6.2
says. Its touched pixels are those whose centre lies in the device
bounding box of the painted area through `to_device`, grown by one pixel
on every side, rounded out to whole pixels, and intersected with its
clip and the target. Every other pixel's coverage is 0, so a GPU's quad
and the reference's loop agree.

**The local point and distances.** p is the pixel's centre through
`to_local`, or the centre itself when the transform is 0. Every distance
d below is in the primitive's own pixels, positive outside, with n the
unit normal of the edge; through a transform it is measured on the
device as `deviceEdge` does.

```zig
const sqrt_half: f32 = 0.70710677;        // √½ as an f32
const chamfer_inset: f32 = 0.58578646;    // 2 − √2 as an f32

/// The exact area of the pixel inside a straight edge at distance d from
/// its centre: the convolution of the pixel with a half-plane.
fn edgeCoverage(d: f32, n: [2]f32) f32 {
    const a = @max(@abs(n[0]), @abs(n[1]));
    var b = @min(@abs(n[0]), @abs(n[1]));
    if (b < 0x1p-12) b = 0;
    const outer = (a + b) * 0.5;
    const inner = (a - b) * 0.5;
    if (d <= -outer) return 1;
    if (d >= outer) return 0;
    if (@abs(d) <= inner) return 0.5 - d / a;
    if (d < 0) return 1 - (d + outer) * (d + outer) / (2 * a * b);
    return (outer - d) * (outer - d) / (2 * a * b);
}

/// edgeCoverage on the device: the gradient of d through to_local's
/// linear part gives the device's distance and normal.
fn deviceEdge(d: f32, n: [2]f32, transform: u16) f32 {
    if (transform == 0) return edgeCoverage(d, n);
    const m = transforms[transform].to_local;
    const g: [2]f32 = .{ m[0] * n[0] + m[1] * n[1], m[2] * n[0] + m[3] * n[1] };
    const length = @sqrt(g[0] * g[0] + g[1] * g[1]);
    if (length < 0x1p-20) return if (d <= 0) 1 else 0;
    return edgeCoverage(d / length, .{ g[0] / length, g[1] / length });
}

/// The distance of the corner's curve and its normal there. q is the point
/// from the corner's centre, the point r in from both of its sides,
/// toward the corner, so q > 0 on both axes in the corner's quadrant.
fn cornerDistance(shape: zui.CornerShape, q: [2]f32, r: f32) struct { f32, [2]f32 } {
    switch (shape) {
        .round => {
            const length = @sqrt(q[0] * q[0] + q[1] * q[1]);
            if (length < 0x1p-10) return .{ -r, .{ sqrt_half, sqrt_half } };
            return .{ length - r, .{ q[0] / length, q[1] / length } };
        },
        .continuous => {
            const squares: [2]f32 = .{ q[0] * q[0], q[1] * q[1] };
            const norm = @sqrt(@sqrt(squares[0] * squares[0] + squares[1] * squares[1]));
            if (norm < 0x1p-10) return .{ -r, .{ sqrt_half, sqrt_half } };
            const cubes: [2]f32 = .{ squares[0] * q[0], squares[1] * q[1] };
            const gradient = @sqrt(cubes[0] * cubes[0] + cubes[1] * cubes[1]);
            return .{ (norm - r) * (norm * norm * norm) / gradient, .{ cubes[0] / gradient, cubes[1] / gradient } };
        },
        .chamfer => return .{ (q[0] + q[1] - r) * sqrt_half, .{ sqrt_half, sqrt_half } },
    }
}

/// q for each corner, in the order of radii.
fn fromCorner(corner: usize, p: [2]f32, bounds: [4]f32, r: f32) [2]f32 {
    const left, const top, const right, const bottom = bounds;
    return switch (corner) {
        0 => .{ (left + r) - p[0], (top + r) - p[1] },
        1 => .{ p[0] - (right - r), (top + r) - p[1] },
        2 => .{ p[0] - (right - r), p[1] - (bottom - r) },
        else => .{ (left + r) - p[0], p[1] - (bottom - r) },
    };
}

/// The fraction of the pixel inside a rectangle with shaped corners.
fn shapeCoverage(p: [2]f32, bounds: [4]f32, radii: [4]f32, shape: zui.CornerShape, transform: u16) f32 {
    const left, const top, const right, const bottom = bounds;
    if (!(left < right and top < bottom)) return 0;
    const across = @max(0, deviceEdge(left - p[0], .{ 1, 0 }, transform) + deviceEdge(p[0] - right, .{ 1, 0 }, transform) - 1);
    const down = @max(0, deviceEdge(top - p[1], .{ 0, 1 }, transform) + deviceEdge(p[1] - bottom, .{ 0, 1 }, transform) - 1);
    var coverage = across * down;
    for (radii, 0..) |r, corner| {
        if (r == 0) continue;
        const q = fromCorner(corner, p, bounds, r);
        if (!(q[0] > 0 and q[1] > 0 and q[0] < r + 1 and q[1] < r + 1)) continue;
        const d, const n = cornerDistance(shape, q, r);
        const curve = deviceEdge(d, n, transform);
        coverage = if (shape == .chamfer) (@min(coverage, curve) + coverage * curve) * 0.5 else @min(coverage, curve);
    }
    return coverage;
}
```

Two edges that meet are combined as the angle between them asks: a box's
sides by their product, exact for an axis-aligned box; a round or
continuous corner, which meets its sides with no angle, by the smaller;
a chamfer's cut, which meets them at 135°, by the mean of the two.

**Each kind:**

- **A solid rectangle.** Its outer shape is its bounds and radii. Its
  inner shape is the bounds moved in by each border width, each radius r
  becoming clamp(r − m × the larger of its two sides' widths, 0, half
  the inner shape's shorter side), where m is 1 for `round` and
  `continuous` and `chamfer_inset` for `chamfer`, which moves a cut
  parallel to itself (§18.7); an inner shape with no area covers
  nothing. The fill covers c_fill = shapeCoverage(inner) and the border
  c_border = @max(0, shapeCoverage(outer) − c_fill), the area between
  the two, so a fill and its border meet with no seam and a hairline at
  a fractional position keeps its weight.
- **A linear gradient** covers shapeCoverage(outer). Its amount at the
  pixel is t = clamp((step_x · p.x + step_y · p.y) + start, 0, 1), and
  its color is `first.mixOklab(second, t)` in the context's color type,
  as `zui.Gradient` defines it: a `zui.Color`, rounded to 8 bits per
  channel, or a `zui.ExtendedColor`, encoded as any color is (§13.6.5).
- **A glyph** covers its atlas texels sampled at the pixel: with its
  atlas rectangle's width w and height h, u = (p.x − left) × w / (right
  − left) − 0.5 and v = (p.y − top) × h / (bottom − top) − 0.5, column =
  @floor(u), row = @floor(v), x = u − column and y = v − row. A texel
  outside its rectangle is 0. Then top = T(column, row) + (T(column + 1,
  row) − T(column, row)) × x, bottom likewise on row + 1, and the
  coverage is (top + (bottom − top) × y) / 255. A glyph placed on whole
  pixels at its atlas size samples each texel exactly.
- **An image** covers shapeCoverage(outer), and its color is its texels
  sampled as a glyph's are, each of the four channels, at u =
  (source.left + (source.right − source.left) × ((p.x − left) / (right −
  left))) × the image's width − 0.5 and v likewise, a texel index
  outside the image clamped to its nearest edge; the sample is
  multiplied by the tint, channel by channel.
- **A shadow** fades out from its shape by its blur. With blur 0 it
  covers shapeCoverage of its shape, with exact edges. Otherwise its
  reach is @max(blur, 1) and its coverage is 1 − smoothstep(x), with x =
  clamp(shadowDistance(p) / reach, 0, 1) and smoothstep(x) = x × x × (3
  − 2 × x): solid within the shape, falling to nothing at the reach,
  with no step at either end. It is `zui.Shadow`'s blur as declared,
  "how far the edge fades, outward from where it would end unblurred",
  in closed form; it is not a Gaussian. *(Planned:
  `17-draw:20-css-shadows`)* The blur becomes CSS's: a Gaussian of
  standard deviation blur / 2, clipped to outside the element.

```zig
/// The distance from the shape, from its nearest corner: exact outside a
/// round corner, the first-order distance of a continuous one, and the
/// mitred distance of a chamfer, as the shape grown by d would be.
fn shadowDistance(p: [2]f32, bounds: [4]f32, radii: [4]f32, shape: zui.CornerShape) f32 {
    const left, const top, const right, const bottom = bounds;
    const is_left = p[0] < (left + right) * 0.5;
    const is_top = p[1] < (top + bottom) * 0.5;
    const corner: usize = if (is_top) (if (is_left) 0 else 1) else (if (is_left) 3 else 2);
    const r = radii[corner];
    const q = fromCorner(corner, p, bounds, r);
    const sides = @max(q[0], q[1]) - r;
    if (!(q[0] > 0 and q[1] > 0)) return sides;
    return @max(sides, cornerDistance(shape, q, r)[0]);
}
```

- **A segment** is one straight piece of a stroke, and the pixels on its
  side of each of its joints. Its coverage is the exact area of the
  pixel inside the stroke there, found by clipping the pixel, as a
  polygon, by the straight edges of the piece and of its two neighbours:
  their sides, their ends, the line between two pieces at each joint and
  a bevel's cut. A round end, a cap or a join, is a disc, whose edge is
  the line touching it nearest the pixel's centre, as `edgeCoverage`
  takes a round corner's. Each pixel near a joint belongs to one of its
  two pieces, by the side of the line between them its centre is on, and
  that piece covers the whole stroke there, its neighbour's part and the
  join's included, so the two never both or neither draw it, and a
  mitre's or a bevel's two pieces meet with no seam. Far from its ends a
  piece of half width w covers
  `edgeCoverage(d − w, n) − edgeCoverage(d + w, n)`, d the distance of
  the pixel's centre from its line and n its normal: a strip's exact
  area, so a stroke narrower than a pixel keeps its weight. A piece
  whose half widths differ, a trail's, has straight sides touching the
  discs at its two ends, the exact outline of a capsule whose width
  changes along it.

```zig
/// A half-plane: the points r, measured from the pixel's centre, with
/// dot(normal, r) ≤ offset.
const Plane = struct { normal: [2]f32, offset: f32 };

fn dot(a: [2]f32, b: [2]f32) f32 {
    return a[0] * b[0] + a[1] * b[1];
}

fn through(normal: [2]f32, point: [2]f32, outset: f32) Plane {
    return .{ .normal = normal, .offset = dot(normal, point) + outset };
}

fn flipped(plane: Plane) Plane {
    return .{ .normal = .{ -plane.normal[0], -plane.normal[1] }, .offset = -plane.offset };
}

/// The fraction of the pixel inside every plane of `planes`, then of
/// `cuts`, in that order, at most 8 in all: the pixel's corners from its
/// centre, clipped by each plane in turn, and the area of what is left.
/// `pixel` is (−0.5, −0.5), (0.5, −0.5), (0.5, 0.5), (−0.5, 0.5), each
/// through to_local's linear part when the transform is not 0, and
/// `area_scale` 1, or 1 / @abs(m[0] * m[3] − m[2] * m[1]) of to_local's m.
fn clippedArea(pixel: [4][2]f32, area_scale: f32, planes: []const Plane, cuts: []const Plane) f32 {
    var polygon: [12][2]f32 = undefined;
    @memcpy(polygon[0..4], &pixel);
    var count: usize = 4;
    for (0..planes.len + cuts.len) |index| {
        const plane = if (index < planes.len) planes[index] else cuts[index - planes.len];
        var clipped: [12][2]f32 = undefined;
        var kept: usize = 0;
        for (0..count) |i| {
            const p = polygon[i];
            const q = polygon[if (i + 1 == count) 0 else i + 1];
            const p_outside = dot(plane.normal, p) - plane.offset;
            const q_outside = dot(plane.normal, q) - plane.offset;
            if (p_outside <= 0) {
                clipped[kept] = p;
                kept += 1;
            }
            if ((p_outside < 0 and q_outside > 0) or (p_outside > 0 and q_outside < 0)) {
                const t = p_outside / (p_outside - q_outside);
                clipped[kept] = .{ p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t };
                kept += 1;
            }
        }
        if (kept < 3) return 0;
        polygon = clipped;
        count = kept;
    }
    var twice_area: f32 = 0;
    for (0..count) |i| {
        const p = polygon[i];
        const q = polygon[if (i + 1 == count) 0 else i + 1];
        twice_area += p[0] * q[1] - q[0] * p[1];
    }
    return @abs(twice_area) * 0.5 * area_scale;
}

/// A piece from a to b, from the pixel's centre, with its half widths.
const Piece = struct {
    a: [2]f32,
    b: [2]f32,
    half_width_a: f32,
    half_width_b: f32,
    along: [2]f32,
    across: [2]f32,
    /// The sine of the angle its sides lean in by toward b.
    tilt: f32,

    fn of(a: [2]f32, b: [2]f32, half_width_a: f32, half_width_b: f32) Piece {
        const d: [2]f32 = .{ b[0] - a[0], b[1] - a[1] };
        const length = @sqrt(dot(d, d));
        const along: [2]f32 = .{ d[0] / length, d[1] / length };
        return .{
            .a = a,
            .b = b,
            .half_width_a = half_width_a,
            .half_width_b = half_width_b,
            .along = along,
            .across = .{ -along[1], along[0] },
            .tilt = clamp((half_width_a - half_width_b) / length, -1, 1),
        };
    }
};

/// The earlier piece's side of the line between two pieces at their
/// joint, later.a. The pixel belongs to the earlier piece when its
/// centre is strictly inside, offset > 0, and to the later otherwise.
/// Both records compute it from the same three points and half widths,
/// in this order, so one and only one of them takes each pixel.
fn earlierSide(earlier: Piece, later: Piece) Plane {
    const sum: [2]f32 = .{ earlier.along[0] + later.along[0], earlier.along[1] + later.along[1] };
    const length = @sqrt(dot(sum, sum));
    const normal: [2]f32 = if (length < 0x1p-12) later.along else .{ sum[0] / length, sum[1] / length };
    return through(normal, later.a, later.half_width_a * ((earlier.tilt + later.tilt) * 0.5));
}

/// A bevel's cut: the line through the joint's two outer corners, or
/// none where the pieces do not turn.
fn bevelCut(earlier: Piece, later: Piece) ?Plane {
    const turn: [2]f32 = .{ earlier.along[0] - later.along[0], earlier.along[1] - later.along[1] };
    const length = @sqrt(dot(turn, turn));
    if (length < 0x1p-12) return null;
    const sum: [2]f32 = .{ earlier.along[0] + later.along[0], earlier.along[1] + later.along[1] };
    return through(.{ turn[0] / length, turn[1] / length }, later.a, later.half_width_a * (@sqrt(dot(sum, sum)) * 0.5));
}

/// A disc's edge near the pixel: the line touching it at the point
/// nearest the pixel's centre.
fn discEdge(centre: [2]f32, radius: f32) Plane {
    const distance = @sqrt(dot(centre, centre));
    const normal: [2]f32 = if (distance < 0x1p-10) .{ 1, 0 } else .{ -centre[0] / distance, -centre[1] / distance };
    return through(normal, centre, radius);
}

const EndShape = enum { butt, square, round, open };

fn endShape(end: End) EndShape {
    return switch (end) {
        .butt => .butt,
        .square => .square,
        .round, .round_join => .round,
        .mitre_join, .bevel_join => .open,
    };
}

/// The area of the pixel inside a piece: between its sides, ended at
/// each end as `start` and `finish` say, and inside each of `cuts`.
fn pieceArea(pixel: [4][2]f32, area_scale: f32, piece: Piece, start: EndShape, finish: EndShape, cuts: []const Plane) f32 {
    if (@abs(piece.tilt) == 1) {
        const larger_a = piece.half_width_a >= piece.half_width_b;
        const centre = if (larger_a) piece.a else piece.b;
        const radius = if (larger_a) piece.half_width_a else piece.half_width_b;
        return clippedArea(pixel, area_scale, &.{discEdge(centre, radius)}, cuts);
    }
    const lean = @sqrt(1 - piece.tilt * piece.tilt);
    const back: [2]f32 = .{ -piece.along[0], -piece.along[1] };
    const outward: [2]f32 = .{ -piece.across[0], -piece.across[1] };
    var planes: [4]Plane = undefined;
    planes[0] = through(.{ piece.along[0] * piece.tilt + piece.across[0] * lean, piece.along[1] * piece.tilt + piece.across[1] * lean }, piece.a, piece.half_width_a);
    planes[1] = through(.{ piece.along[0] * piece.tilt - piece.across[0] * lean, piece.along[1] * piece.tilt - piece.across[1] * lean }, piece.a, piece.half_width_a);
    var count: usize = 2;
    var discs: f32 = 0;
    switch (start) {
        .butt => {
            planes[count] = through(back, piece.a, 0);
            count += 1;
        },
        .square => {
            planes[count] = through(back, piece.a, piece.half_width_a);
            count += 1;
        },
        .round => {
            planes[count] = through(back, piece.a, -piece.half_width_a * piece.tilt);
            count += 1;
            discs += clippedArea(pixel, area_scale, &.{
                through(piece.along, piece.a, piece.half_width_a * piece.tilt),
                through(piece.across, piece.a, piece.half_width_a),
                through(outward, piece.a, piece.half_width_a),
                discEdge(piece.a, piece.half_width_a),
            }, cuts);
        },
        .open => {},
    }
    switch (finish) {
        .butt => {
            planes[count] = through(piece.along, piece.b, 0);
            count += 1;
        },
        .square => {
            planes[count] = through(piece.along, piece.b, piece.half_width_b);
            count += 1;
        },
        .round => {
            planes[count] = through(piece.along, piece.b, piece.half_width_b * piece.tilt);
            count += 1;
            discs += clippedArea(pixel, area_scale, &.{
                through(back, piece.b, -piece.half_width_b * piece.tilt),
                through(piece.across, piece.b, piece.half_width_b),
                through(outward, piece.b, piece.half_width_b),
                discEdge(piece.b, piece.half_width_b),
            }, cuts);
        },
        .open => {},
    }
    return clippedArea(pixel, area_scale, planes[0..count], cuts) + discs;
}

fn isJoin(end: End) bool {
    return end == .round_join or end == .mitre_join or end == .bevel_join;
}

/// A segment's coverage. `p` is the pixel's centre through to_local,
/// and every point is taken from it.
fn segmentCoverage(segment: Segment, p: [2]f32, pixel: [4][2]f32, area_scale: f32) f32 {
    var points: [4][2]f32 = undefined;
    for (segment.points, 0..) |point, i| points[i] = .{ point[0] - p[0], point[1] - p[1] };
    const half_widths = segment.half_widths;
    const start = segment.header.start;
    const finish = segment.header.finish;
    const own: Piece = .of(points[1], points[2], half_widths[1], half_widths[2]);
    var own_cuts: [4]Plane = undefined;
    var own_cut_count: usize = 0;
    var earlier_area: f32 = 0;
    var later_area: f32 = 0;
    if (isJoin(start)) {
        const earlier: Piece = .of(points[0], points[1], half_widths[0], half_widths[1]);
        const side = earlierSide(earlier, own);
        if (side.offset > 0) return 0;
        var cuts: [2]Plane = .{ side, undefined };
        var cut_count: usize = 1;
        own_cuts[own_cut_count] = flipped(side);
        own_cut_count += 1;
        if (start == .bevel_join) if (bevelCut(earlier, own)) |cut| {
            cuts[1] = cut;
            cut_count = 2;
            own_cuts[own_cut_count] = cut;
            own_cut_count += 1;
        };
        earlier_area = pieceArea(pixel, area_scale, earlier, .round, endShape(start), cuts[0..cut_count]);
    }
    if (isJoin(finish)) {
        const later: Piece = .of(points[2], points[3], half_widths[2], half_widths[3]);
        const side = earlierSide(own, later);
        if (!(side.offset > 0)) return 0;
        var cuts: [2]Plane = .{ flipped(side), undefined };
        var cut_count: usize = 1;
        own_cuts[own_cut_count] = side;
        own_cut_count += 1;
        if (finish == .bevel_join) if (bevelCut(own, later)) |cut| {
            cuts[1] = cut;
            cut_count = 2;
            own_cuts[own_cut_count] = cut;
            own_cut_count += 1;
        };
        later_area = pieceArea(pixel, area_scale, later, endShape(finish), .round, cuts[0..cut_count]);
    }
    const own_area = pieceArea(pixel, area_scale, own, endShape(start), endShape(finish), own_cuts[0..own_cut_count]);
    return @min(1, (own_area + earlier_area) + later_area);
}
```

Its color at the pixel is `from_color` where the two colors are equal,
and otherwise `from_color.mixOklab(to_color, t)` in the context's color
type, as a gradient's is, with t = clamp(dot(p − from, along) / length,
0, 1). A neighbour's far end is taken as round, which matters only where
a line turns back within its width (below).

- **A fill** is one band of a filled path: rows 8 pixels tall on the
  device, crossed by the straight edges of the path's outline that the
  band names in the frame's edge table. Its coverage is the mean, over
  the pixel, of the outline's winding, summed edge by edge in the
  table's order from the exact area each edge's crossings make, and then
  the fill rule: non-zero takes its magnitude, at most 1, and even-odd
  its distance from the nearest even number. Its pixels are on the
  device, so it has no transform and `pixel_left` and `pixel_top` are
  the pixel's own (i, j).

```zig
/// The mean over a line from u0 to u1 of clamp(u, 0, 1): the part of a
/// pixel's row left of an edge whose distance from the row's left side
/// runs from u0 to u1.
fn meanCovered(u0: f32, u1: f32) f32 {
    if (u0 >= 1 and u1 >= 1) return 1;
    if (u0 <= 0 and u1 <= 0) return 0;
    if (@abs(u1 - u0) < 0x1p-12) return clamp((u0 + u1) * 0.5, 0, 1);
    return (rampIntegral(u1) - rampIntegral(u0)) / (u1 - u0);
}

fn rampIntegral(u: f32) f32 {
    if (u <= 0) return 0;
    if (u >= 1) return u - 0.5;
    return u * u * 0.5;
}

/// The winding an edge adds to the pixel, averaged over its area: each
/// point of the pixel whose rightward ray crosses the edge counts +1 for
/// an edge going down and −1 for one going up.
fn edgeWinding(pixel_left: f32, pixel_top: f32, edge: [4]f32) f32 {
    const x0, const y0, const x1, const y1 = edge;
    if (y0 == y1) return 0;
    const direction: f32 = if (y1 > y0) 1 else -1;
    const upper = @max(@min(y0, y1), pixel_top);
    const lower = @min(@max(y0, y1), pixel_top + 1);
    if (!(upper < lower)) return 0;
    const run = (x1 - x0) / (y1 - y0);
    const at_upper = (x0 + (upper - y0) * run) - pixel_left;
    const at_lower = (x0 + (lower - y0) * run) - pixel_left;
    return direction * ((lower - upper) * meanCovered(at_upper, at_lower));
}

fn fillCoverage(band: FillBand, pixel_left: f32, pixel_top: f32) f32 {
    var winding: f32 = 0;
    for (edges[band.first_edge..][0..band.edge_count]) |edge| winding += edgeWinding(pixel_left, pixel_top, edge);
    return switch (band.header.rule) {
        .non_zero => @min(@abs(winding), 1),
        .even_odd => @abs(winding - 2 * @floor(winding * 0.5 + 0.5)),
    };
}
```

Its color is its one color. A fill's loop is bounded by its record's
count, and a segment's has none but the fixed clipping above, so a
shading language runs both as written.

**The clip** covers the overlap of the pixel and its rectangle, in
device pixels, at the pixel's centre c: the product of
`clamp(@min(c.x + 0.5, right) - @max(c.x - 0.5, left), 0, 1)` and the
same down. A clip on whole pixels, which every clip outside a transform
is (§13.2), covers each pixel wholly or not at all, as a scissor does.

**Quantized.** A shape's coverage times its clip's, clamped to 0 and 1,
becomes k = @floor(coverage × 255 + 0.5), an integer from 0 to 255, and
κ = k / 255 is what blends. A solid rectangle quantizes its fill and its
border each by itself.

**Tolerance against the exact area.** Measured on 4,000 random pixels
for each case against 64 × 64 samples of the pixel (itself within
0.008), before quantization, which adds at most 1/510:

| Edge | Largest difference in coverage |
|---|---|
| a straight edge at any angle | none: the formula is its area |
| a square corner of an axis-aligned box | none |
| a square corner under a rotation | 0.025 |
| a round corner of radius r pixels | 0.10 at r = 1, 0.06 at 2, 0.03 at 4, 0.014 at 8, 0.008 from 16 |
| a continuous corner | 0.08 at r = 1, 0.12 at 2, 0.07 at 4, 0.033 at 8, 0.016 at 16, 0.008 at 64 |
| a chamfered corner | 0.051, at the ends of its cut; none along it |
| a border | at most the sum of its outer and inner edges', at their radii |
| a segment's sides, butt and square caps, and mitre and bevel joins, at any angle and width | none: the pixel is clipped by them exactly |
| a stroke narrower than a pixel, away from its ends | none, even at a quarter of a pixel |
| a round cap or join, by its half width w in pixels | 0.10 at w ≤ 0.5, 0.034 at 2, 0.011 at 8 |
| a trail's tapered piece | its sides none; its round ends and joins as a round join's |
| a fill's band | none where the winding across the pixel is 0 and one other value; where its edges cross inside the pixel, its mean winding: 0.17 non-zero and 0.35 even-odd at a star's crossings |

A shadow's and a gradient's coverage and color are defined as their
value at the centre, and a glyph's and an image's as their bilinear
sample, so they have no tolerance of their own.

A segment's and a band's rows were measured by a model of this code in
binary64, on 250 pixels near each of 5 turns, from 10° to 170°, at 4
widths, against 64 × 64 samples; `17-draw:12-reference-paths` measures
the reference itself.

**What a path does not promise.** A pixel near a joint belongs to one of
its two pieces, and that piece covers its neighbours' parts there, so a
line blends once at every joint. A piece sees only its two neighbours,
so where a line turns back within its own width over a few pieces, as a
dense series zig-zags, pieces further apart along it each cover their
part of the same pixels, and a translucent line blends twice there;
where a line crosses itself, both crossings draw, as two layers do. The
joint's line and each piece's own edges are computed in the same order
on every device, but a GPU and the reference may still round them
differently: each draws a joint watertight, and the two agree within the
renderer suite's tolerance, not to the bit.

#### 13.6.5 Blending

One model serves SDR and HDR targets: **every target blends in the sRGB
encoding**, extended past SDR white for HDR, with premultiplied alpha.

- **The working color** of a `zui.Color` is each channel / 255; of a
  `zui.ExtendedColor`, linear scRGB, it is encode(channel), where
  encode(x) = sign(x) × (abs(x) × 12.92 when abs(x) ≤ 0.0031308,
  otherwise 1.055 × pow(abs(x), 1 / 2.4) − 0.055), with no clamp, so 1
  is SDR white either way and a brighter or wider color stays brighter
  or wider. Alpha is straight, from 0 to 1. An image's texels are taken
  as stored, sRGB-encoded with straight alpha.
- **The target** holds working colors, premultiplied by alpha. An SDR
  target is 8 bits per channel with no conversion by the GPU. An
  `scrgb_fp16` target draws into a half-float image of the same working
  colors, and its present pass turns each pixel into the swapchain's
  linear scRGB: decode(color / alpha) × alpha × the display's SDR white,
  or 0 where alpha is 0, with decode(x) = sign(x) × (abs(x) / 12.92 when
  abs(x) ≤ 0.04045, otherwise pow((abs(x) + 0.055) / 1.055, 2.4)). A
  target is cleared to its clear color as a working color.
- **The source** at a pixel, premultiplied: for a glyph, a gradient or a
  shadow with working color (r, g, b) and alpha a, α = a × κ and the
  color (r, g, b) × α; for an image, the tint times the sample, channel
  by channel, alpha included, then the same; for a solid rectangle, the
  fill's and the border's sum, α = @min(1, fill.a × κ_fill + border.a ×
  κ_border) and the color fill × (fill.a × κ_fill) + border × (border.a
  × κ_border), since the two cover different parts of the pixel.
- **Over:** each channel of the target becomes source + target × (1 −
  α), alpha included. The reference stores the result after each
  primitive: in an SDR target, @floor(clamp(value, 0, 1) × 255 + 0.5);
  in an `scrgb_fp16` target, the value as an `f16`, its color unclamped
  and its alpha clamped to 0 and 1.
- **Replace,** for a content stream's hole alone (§16.9.2): each channel
  of the target becomes target × (1 − κ), so a pixel the hole covers
  whole is cleared to 0, alpha included, and an edge pixel in part.

This is today's SDR appearance, kept exactly, and it makes an HDR frame
the same frame with only its brightness above SDR white added. **What
changes on screen from today's drawing** (that of the renderers the
drawing stage replaced):

| Today | With the drawing stage |
|---|---|
| edges smoothed by 4× multisampling, so an edge pixel takes one of five values, and not smoothed at all where a surface offers no samples | the exact area in 256 values, on every surface; an axis-aligned box on whole pixels is unchanged |
| round and continuous corners traced as 8 segments | the curve itself: a corner's middle moves out by under 0.5% of its radius, 0.08 pixels at a radius of 16 |
| a shadow as its shape and six rings of fading triangles, its fade linear between rings | the smoothstep fade in closed form: alpha differs by at most 1.8% of the shadow's alpha; a shadow with no blur gains smooth edges |
| a gradient in bands 4 units long, its color interpolated between their ends in the target's blending space | the OKLab color at each pixel: in SDR within one 8-bit step of today; in HDR, now the same as in SDR |
| an `scrgb_fp16` target blends in linear light | it blends as SDR does: a translucent color, an edge, a shadow and text are as on an SDR display. Black at 50% over white is #808080 where today's HDR shows #bcbcbc; light text on a dark surface is thinner and dark text on a light one heavier than today's HDR, as in SDR |
| a clip inside a transform scissors to its bounding box on whole pixels | the same bounding box, its fractional edge pixels partly covered |
| an image sampled by the application's sampler, its rounded corners a fan | sampled bilinearly, clamped to its edges, as above; its corners exact |

Text keeps its quads and its atlas, sampled bilinearly as today; its
coverage, quantized to 8 bits, moves by at most 1/510.

#### 13.6.6 Where effects attach

A backdrop blur on a device that declares backdrop blurs is a batch of
its own, its tint's rectangle, before which the renderer blurs what lies
beneath the rectangle and draws that inside its shape; on a device that
does not, it is its tint alone (§13.6.2). A blur of 8 pixels or more is
drawn on a reduced copy of what lies beneath (§16.8). A material is a
batch of its own, whose one rectangle its pipeline draws (§16.8). Each
covers its shape with the same `shapeCoverage` and clip as any
rectangle. `17-draw:21-layers` adds a group's opacity, blur and
blending, and `17-draw:07-vocabulary` rounded and rotated clips, more
gradient stops, radial gradients and image source rectangles, which
`Image.source` already carries, each as a field, a fill or a kind with
its own coverage written here first. Paths are §13.6.2's segments and
bands.

---

## 14. Sources: data in, demand out

### 14.1 Principles

1. **zui starts nothing, cancels nothing,** and never runs application
   code on another thread. Work belongs to whoever started it, on the
   `Io` they chose.
2. **Nothing on the UI thread waits for outside work.** The only wait in
   a frame is a renderer's backpressure (§15.2).
3. **Declaration never starts work; it expresses demand.** Reading a
   source records that it was read. The loader starts work between
   frames, from that demand. This keeps replay free of I/O and keeps an
   inline `Io` from blocking declaration.
4. **Sources are swapped at `beginFrame`,** so declaration never sees
   them change and every delivery is in the frame record.
5. **The handoff calls no `Io`.** Publishing is plain atomics over
   memory reserved up front, so it behaves the same from a thread pool,
   a fiber, a single-threaded `Io`, an OS thread or a C callback.
6. **Registration is comptime.** Sources are the fields of one struct
   type. There is no run-time registry, no stored pointer into
   application memory between frames, and no source that can be
   forgotten.
7. **The core holds the contract; modules hold the data structures.**
   Anything that implements §14.2 is a source.

### 14.2 The source contract

```zig
const MySource = struct {
    /// Required. What one swap received, as a value: `?T` for `Latest(T)`.
    pub const Delivery = ...;
    /// Required. The read-only handle declaration gets: `.get()`, `.items()`, `.status()`.
    pub const View = ...;

    /// Required. UI thread, in beginFrame: make what was published readable.
    pub fn zuiSwap(self: *MySource) void { ... }
    /// Required. UI thread, in declaration.
    pub fn zuiView(self: *MySource) View { ... }
    /// Required. UI thread, after a swap: what it received, for the relay.
    pub fn zuiDelivery(self: *const MySource, delivery: *Delivery) void { ... }
    /// Required. UI thread, instead of zuiSwap: make a recorded delivery readable.
    pub fn zuiInject(self: *MySource, delivery: *const Delivery) void { ... }

    /// Optional. Any thread: published and not yet swapped.
    pub fn zuiPending(self: *const MySource) bool { ... }
    /// Optional. UI thread, in endFrame: settle this frame's demand.
    pub fn zuiEndFrame(self: *MySource, info: zui.EndFrameInfo) void { ... }
    /// Optional. UI thread, after zuiSwap: publishes refused since the last swap.
    pub fn zuiRefusedCount(self: *MySource) u32 { ... }
};

pub const EndFrameInfo = struct {
    frame_number: u64,
    frames_in_flight: u8,   // a value read this frame may be in use until this many frames pass
};
```

| Optional | Without it |
|---|---|
| `zuiPending` | the source never makes `nextFrame` immediate; its producers' wakes still end a wait |
| `zuiEndFrame` | nothing is called at `endFrame` |
| `zuiRefusedCount` | refusals are not reported |

### 14.3 The core's API

```zig
pub const SourceField = std.meta.FieldEnum(config.Sources);
pub const Deliveries = zui.Deliveries(config.Sources);

pub fn source(self: *Self, comptime field: SourceField) SourceView(field)          // ui.source(.quotes)
pub fn framesSinceRead(self: *const Self, comptime field: SourceField) u64       // frames, not time (§14.5)
```

- **`source`** records the frame's demand for the field and returns its
  `View`. Every read in a frame sees what the swap made readable.
  Outside a frame it panics, in every build: zui holds the sources only
  from `beginFrame` to `endFrame`, so there is no view to read.
- **Without sources** (`Sources = void`), `source` and `framesSinceRead`
  are compile errors naming the field to set, and `beginFrame`,
  `tryBeginFrame` and `nextFrame` take no `sources` parameter.
- **`Deliveries`** is a struct built with `@Struct`, one field per
  source, named as in `Sources`, typed as that source's `Delivery`.
- **Replay** sets `FrameRecord.deliveries`, and `beginFrame` calls
  `zuiInject` instead of `zuiSwap` (§6.3). There is one entry point for
  live and recorded frames.

### 14.4 Waking

```zig
pub const Waker = struct {
    context: *anyopaque,                     // the host's own pointer, passed back to `wakeFn`
    wakeFn: *const fn (*anyopaque) void,
    pub fn wake(self: Waker) void
    pub fn wakeIf(self: Waker, wake_needed: Wake) void   // wakes only for `.needed`: `waker.wakeIf(source.publish(value))`
};
pub const Wake = enum {
    needed,             // this publish made the source fresh: call `wake`
    already_pending,    // an earlier publish since the last swap already did
};
```

`Waker` is core vocabulary: a host makes one (§16.3), and any source can
use it without depending on a module. Every publish reports whether it
moved the source from swapped to fresh; only that publish wakes, so a
hundred loads finishing between two frames cost one wake. A `Waker` is
called at most once per source per frame, so its indirect call costs
nothing that matters, and it keeps producers free of the host's type.

A host's wake must be **sticky**: one that arrives while the loop is not
waiting ends its next wait. Otherwise a publish between `nextFrame` and
the wait is lost. The host conformance suite checks it (§19.4).

### 14.5 Demand

- **Per source:** `framesSinceRead(.field)` is 0 when the last completed
  frame read it (or the frame being declared has), 1 when the one before
  did, and `maxInt(u64)` when none has. It counts frames, not time, so a
  sleeping UI never looks as if no one were watching. A read costs one
  store, of the frame's number into a per-source counter, so a frame
  settles nothing for sources it did not read.
- **Per key:** keyed sources record the keys their view was asked for,
  and settle them in `zuiEndFrame`.
- **Abandoning.** Keyed and task sources carry an atomic abandon flag
  the UI sets when demand lapses and the producer reads at its own pace.
  It is written only when demand changes, and nothing waits on it.
- **Flicker is free.** A policy counts unread frames before letting go,
  so a tab switch or a collapsed section reopened next frame costs
  nothing.

### 14.6 Status

```zig
pub fn Status(comptime Result: type) type
pub fn StatusWithProgress(comptime Result: type, comptime Progress: type) type
```

| Tag | Payload | When |
|---|---|---|
| `.idle` | none | nothing started |
| `.running` | `Progress` | started, not finished |
| `.ready` | the payload of `Result` | finished with a value |
| `.failed` | the error set of `Result` | **only when `Result` is an error union with an error other than `Canceled`** |
| `.canceled` | none | the producer gave up with `error.Canceled` |

`Status` is plain core data, so a widget can take one without knowing
where it came from, and an infallible result has no `.failed` prong to
handle. `Status(R).fromResult(result)` makes `.ready`, `.failed` or
`.canceled` from what the work returned, and always turns
`error.Canceled` into `.canceled`. The `.failed` payload still has
`Canceled` in its type, because Zig cannot build an error set at
comptime, but `fromResult` never puts it there.

### 14.7 Refusals

A full source refuses the newest publish; the item stays the producer's,
so nothing leaks. After each swap, the count from `zuiRefusedCount` is
added to the frame's diagnostics: `refused_publishes` sums every
source's, and `first_refusing_source` names the field whose capacity to
raise (`"quotes"`). A refusal makes `diagnostics.check()` return
`error.CapacityExceeded`, as any exceeded limit does (§17.2).
Drop-oldest is not offered: it would have the producer advance the
reader's tail, which races with the read.

### 14.8 Limits zui cannot remove

- **A source outlives its producers.** The application joins its work on
  its own `Io` (an `Io.Group`) before freeing its sources.
- **One reader.** A source is swapped by one `Context`; safe builds
  assert it in the source, since the core keeps nothing in the source to
  tell two contexts apart. `zui_async`'s sources assert that the frame
  numbers `zuiEndFrame` sees only increase.
- **Large data travels by handle.** A publish copies its value once, so
  a catalog or decoded image is published as a handle to immutable data,
  and handed back for release by the source.
- **A producer that may run on the UI thread never waits for space.** On
  a single-threaded `Io`, the swap that would free space runs on the
  same thread; it handles `error.Full` instead.
- **Pointers mean nothing in another process.** `zui_wire` requires each
  `Delivery` to be plain data or to declare `zuiSerialize` and
  `zuiDeserialize`, checked when it is instantiated (§19.6).

### 14.9 What is checked

| Mistake | Caught |
|---|---|
| `Sources` not a struct, or a field that is not a source | compile error naming the field and the missing declaration |
| a misspelled optional declaration | compile error (§16.1) |
| reading a source not in `Sources` | impossible: `field` is a `FieldEnum` |
| a source never swapped | impossible: every field is swapped |
| a missing `Status` prong, or `.failed` on an infallible result | compile error from the exhaustive switch |
| two contexts swapping one source; two producers on a single-producer source; a run finished twice | safe-build assertion in `zui_async`'s sources |
| a full source; a forgotten release | diagnostics naming the field |

---

## 15. Concurrency

### 15.1 Threading contract

| Object | Contract |
|---|---|
| `Context` | one thread at a time from `beginFrame` through `endFrame`; the thread may change between frames |
| `*const Frame` | immutable after `endFrame`; readable from any thread until `release` |
| `release` | any thread; one atomic store |
| a source | published into from any thread; swapped, read and settled by its one `Context` |
| `Waker.wake` | any thread; sticky |
| the text contract | the UI thread, and also zui's measuring tasks when `zui_thread_safe` |
| zui's own tasks | no thread of zui's own: `zui_app`'s render task and the measuring tasks run through the program's `Io`, and `Session.threads()` says where they last ran (§16.10.8) |

### 15.2 Frames in flight

With `frames_in_flight = 2`, the UI thread declares frame N+1 while a
render thread submits frame N. `beginFrame` takes the next released
arena, or waits on an `Io.Event` that `release` sets: the only place zui
blocks, and the backpressure that keeps the UI at most
`frames_in_flight` frames ahead. The event is reset before a second
check for a free arena, which closes the race with a `release` between
the check and the wait. Each arena owns everything its frame references,
so the threads share no mutable memory.

### 15.3 Parallel measurement

With `zui_thread_safe` text, text is measured inline until a frame has
made `parallel_measure_threshold` calls. The frame is then evidently
cold (the first frame, a font or zoom change), so zui collects the rest
of the frame's distinct misses, measures them in batches across an
`Io.Group`, stores them in the cache, and continues inline on hits. Warm
frames never pay for the check. A cancelation of the frame's task keeps
the measurements made and passes the cancelation on.

### 15.4 Many contexts

Contexts share nothing, so separate windows, an offscreen panel or a
thumbnail render run their frames concurrently with no code in zui. Each
context has its own sources; data shared between windows is published
into each. `zui_app` runs one context per window (§19.5). Opening a
window makes its context, which allocates as `init` does; its frames
allocate nothing.

---

## 16. Contracts

### 16.1 How every contract is checked

A type implements a contract by declaring `zui`-prefixed members.
Everything else on the type is its own business, so a contract never
collides with its API, and one type may implement several (a renderer
may also be the text contract).

**The exceptions are types the application names directly,** which keep
their plain names because they are the implementer's own API as much as
the contract's:

| Contract | Unprefixed declarations | Why |
|---|---|---|
| Source | `Delivery`, `View` | the application writes `Source.View`; the wire format names `Delivery` |
| Renderer | `ImageHandle`, `MaterialHandle`, `CustomData`, `FontId` | they are the renderer's real types, which `contextConfig` copies into `Config` |
| Application (`zui_app`) | `Host`, `Renderer`, `Text` | the composition root names its host, its renderer and, when the renderer does not measure, its text contract; `zui_app` reads them to open the window, measure and draw |

These are the only plain names a contract reads. They are checked like
the prefixed ones: a missing required one is a compile error, and an
optional one that is absent takes its documented default (`void` for the
payload types, `u16` for `FontId`).

- **A missing required declaration** is a compile error naming the type,
  the contract and the declaration:
  `` "zui: GpuRenderer does not implement zui.Renderer: missing `zuiSubmit`" ``.
- **A wrong signature** is reported by name, with the expected type.
- **An unknown `zui`-prefixed declaration** (one that belongs to no zui
  contract) is a compile error, so a misspelled optional one is never
  silently ignored:
  `` "zui: AppSources.quotes declares unknown `zuiPendng`" ``.
- **Every optional declaration has a documented default.**
- Each message is pinned by a compile-error test.

### 16.2 Renderer

```zig
const GpuRenderer = struct {
    pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow });              // optional commands it draws
    pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();                             // corner shapes it draws; always .round
    pub const zui_surfaces: zui.SurfaceKinds = .initMany(&.{ .win32, .cocoa, .wayland, .x11 }); // native windows it can draw into
    pub const zui_extended_color = false;                                                      // accepts HDR colors
    pub const zui_output_formats: zui.OutputFormats = .initOne(.sdr);                          // targets it draws into; .scrgb_fp16 needs zui_extended_color
    pub const zui_render_thread = true;                                                        // zuiSubmit may run on zui_app's render thread
    pub const zui_stream_paths: zui.StreamPaths = .initEmpty();                                // optional: how it shows content streams (§16.9)
    pub const ImageHandle = Texture;
    pub const MaterialHandle = void;
    pub const FontId = u16;

    pub fn zuiSubmit(self: *GpuRenderer, surface: zui.Surface, frame: anytype) !void { ... }   // frame: *const Ui.Frame
    pub fn zuiMeasure(self: *GpuRenderer, run: []const u8, key: zui.MeasureKey(FontId)) [2]f32 { ... }
};
```

`frame` is `anytype` because a renderer is not generic over the
`Context` that made the frame. What checks that it draws what the frame
holds is its exhaustive `switch` over each command's payload: a command
the renderer did not declare is a compile error at that `switch`.
`zui.checkRenderer(Renderer)` checks the rest of the contract.

A text command's decoration (§9.1) is part of the base `text` command,
so it is not declared and never lowered: every renderer draws it, as
§13.1 says. One with no room for the decoration's rectangle draws the
line without it and counts it among what it left out.

`zui_render_thread` (default `false`) says that `zuiSubmit` may be
called on a thread other than the one that made the renderer and its
surface, so `zui_app` may submit from a render thread of its own. A
renderer bound to its thread's graphics context leaves it out.

`init` (optional) starts a renderer before its first frame. `zui_app`
calls it once, after the host has opened its first window, as
`init(self, setup) !void`, or, for a renderer that draws the
application's text, `init(self, setup, text) !void`, `text` a
`*const Text`, a `*Text`, or `anytype` for a renderer that draws any
text's fonts:

```zig
pub const RendererSetup = struct {
    gpa: std.mem.Allocator,     // the renderer's memory is fixed from it here
    io: std.Io,
    surface: ?Surface,          // the window drawn first; null when it starts before any exists
    preferences: RendererPreferences = .{},
    device: ?AdoptedDevice = null,   // a device the program made, to draw on (§16.10.1)
};
pub const RendererPreferences = struct {
    power: PowerPreference = .default,
    validation: bool = false,   // the graphics API's validation layers, where it has them
    queue_priority: QueuePriority = .high,   // §16.10.3
    memory_budget_bytes: ?u64 = null,
    timing: bool = false,                    // §16.10.4
};
pub const PowerPreference = enum { default, low_power, high_performance };

pub fn init(self: *GpuRenderer, setup: zui.RendererSetup, text: anytype) !void {
    self.backend = try .start(text, setup.surface orelse return error.SurfaceRequired);
}
```

A renderer started with `surface` null is given its first window by
`zuiAttachSurface`; one that cannot start without a window returns
`error.SurfaceRequired`. `PowerPreference` has
`zui_gpu.PowerPreference`'s cases, so a GPU renderer passes it on to its
backend. `zui_app` passes its allocator and `Io`, the main window's
surface and `Options.renderer_preferences` (§19.5). A renderer whose
`init` takes another shape is a compile error naming it:
`"zui_app: GpuRenderer.init must be fn (*GpuRenderer, zui.RendererSetup) !void, found fn (*GpuRenderer, surface.Surface) !void"`;
with the application's text,
`"zui_app: GpuRenderer.init must be fn (*GpuRenderer, zui.RendererSetup, *const Text) !void, found ..."`,
or, when it takes its text as `anytype` after another parameter,
`` "zui_app: GpuRenderer.init must be fn (*GpuRenderer, zui.RendererSetup, *const Text) !void, or take its text as `anytype`" ``.

`zuiAttachSurface(self, surface) !void` and
`zuiDetachSurface(self, surface) void` (optional, declared together)
give a renderer each window after the first that `zui_app` opens, and
take back each window before it closes, the first included, on the
thread that submits. Around a surface loss (§19.5) they are called for
every window, the first included: each surface is detached when the
platform takes it away and attached again, as the host then names it,
when it returns. A renderer that keeps a swapchain per window makes and
frees it there. Without them a renderer draws any surface it is given as
it is. One without the other is a compile error:
`` "zui: GpuRenderer declares `zuiAttachSurface` without `zuiDetachSurface`; a renderer that keeps something per window declares both" ``.

`zuiReadBack(self, surface, origin, size, into) error{Unavailable}!void`
(optional, *planned: stage 29*) copies the pixels of the last frame
drawn into `surface`, `size` pixels from `origin`, into `into`, sRGB
with straight alpha and the top row first, on the thread that submits,
after that frame is drawn. `zui_agent`'s `picture` reads it (§19.14.3);
a renderer without it draws as before, and a picture of its frames is
unsupported.

`zuiStats(self: *const Renderer) zui.RendererStats` (optional, *planned:
`32-stats:05-collection`*) gives what the renderer counts and times of
its own: the ticks its last frame took to draw, when it times them, and
how often its glyph atlas and its layers ran out of room. It is called
on the thread that submits, or once nothing is being submitted
(§19.18.3). A renderer without it counts nothing.

`zui_stream_paths` (optional, default none) names the paths by which the
renderer shows a content stream; with any, it declares the calls that
make and serve streams, `zuiMakeStream`, `zuiDestroyStream`,
`zuiStreamProducer`, `zuiExportStream` and `zuiStreamReport`, and with
`.layer` also `zuiStreamSurface`, each checked by `checkRenderer`
(§16.9.7, §16.9.8). `contextConfig` copies it into
`Config.stream_paths`.

**Conformance.** A renderer passes `zui_testing.expectRendererConforms`
(§19.4). Held to the CPU reference (§13.6), its pixels are within
`zui_testing.reference_tolerances` of the reference's at scales of 1,
1.25, 1.5 and 2, for each kind of primitive that drew a pixel:

| Kind | Tolerance, in 8-bit levels of the sRGB encoding | Why |
|---|---|---|
| a rectangle's interior | 1 | its coverage is exactly 1, so only the blend rounds, which a GPU does in its own fixed-function unit |
| a rectangle's edge, a border | 4 | the blend's level, a corner's coverage within 0.008 of the exact area from a radius of 16 pixels (§13.6.4: 2 levels), as a backend computing the exact area may, and the quantization's half level |
| a gradient | 2 | the blend's level, and an OKLab mix in binary32 with a GPU's own `pow`, within one 8-bit step |
| a glyph, an image | 2 | the blend's level, and a GPU's bilinear weights in steps of 1/256 |
| a shadow | 2 | the blend's level, and its smoothstep and distance in binary32 with fused operations |

A pixel several kinds drew takes the largest of their tolerances, and a
backdrop blur counts as its tint's rectangle. In a `.scrgb_fp16` target
each channel is compared in the same levels, encoded, past 255 above SDR
white.

`zui_app.contextConfig(Renderer, .{ ... })` builds a `Config` from a
renderer's declarations (commands, payload types, and text unless the
overrides name a `Text`), so the renderer's vocabulary and the core's
never disagree.

### 16.3 Host

```zig
const Win32Host = struct {
    pub const zui_capabilities: zui.HostCapabilities = .{ .windows = .many, .system_material = true }; // material: Mica, vibrancy
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.win32);
    pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });         // an FP16 swapchain on an HDR display
    pub const zui_present_paths: zui.PresentPaths = .initOne(.native_window);                     // optional: by default its surface kinds' paths (§16.4)

    pub fn zuiPoll(self: *Win32Host, window: zui.WindowId, record: *zui.RecordBuilder) bool { ... } // false: the window closed
    pub fn zuiWaker(self: *Win32Host) zui.Waker { ... }
    pub fn zuiWait(self: *Win32Host, next: zui.NextFrame) void { ... }   // the loop half: this, or zuiRun, or neither
    pub fn zuiSurface(self: *Win32Host, window: zui.WindowId) zui.Surface { ... }
    pub fn zuiApply(self: *Win32Host, window: zui.WindowId, requests: zui.HostRequests) void { ... } // cursor, text input, window, popups, pointer lock (§7.3)
    pub fn zuiOpenWindow(self: *Win32Host, options: zui.WindowOptions) zui.OpenWindowError!zui.WindowId { ... } // with .many
    pub fn zuiCloseWindow(self: *Win32Host, window: zui.WindowId) void { ... }                                  // with .many
    pub fn zuiSemantics(self: *Win32Host, window: zui.WindowId, update: *const zui.SemanticsUpdate) zui.SemanticsDropped { ... } // optional: the accessibility bridge
    pub fn zuiChromeRegions(self: *Win32Host, window: zui.WindowId, regions: []const zui.ChromeRegion) void { ... } // optional: a custom title bar
    pub fn zuiFrameClock(self: *Win32Host, window: zui.WindowId) zui.FrameClock { ... }                  // optional, with zuiPresenting: the frame clock
    pub fn zuiPresenting(self: *Win32Host, window: zui.WindowId, frame: zui.PresentedFrame) void { ... } // on the thread that submits
    pub fn zuiStreamSurface(self: *Win32Host, window: zui.WindowId, stream: zui.StreamId) ?zui.Surface { ... } // with stream_layers: a stream's layer (§16.9)

    pub const zuiClipboard = struct { ... };       // optional services: write(host, text); read(host, request, sink)
    pub const zuiNotifications = struct { ... };   // show(host, request, notification, sink)
    pub const zuiFileDialogs = struct { ... };     // show(host, window, request, dialog, sink)
    pub const zuiOpenUrl = struct { ... };         // open(host, url)
    pub const zuiMenus = struct { ... };           // popup(host, window, request, items, position, sink); setBar, optional
    pub const zuiFileWatch = struct { ... };       // watch(host, directory, sink): file changes into a source
    pub const zuiTimeZones = struct { ... };       // read(host, request, name, sink): a zone's rules from the system's database
    pub const zuiStorage = struct { ... };         // read, write, remove: named bytes kept between runs (planned: stage 30)
    pub const zuiActivity = struct { ... };        // show(host, window, request, text, items, sink); clear: an agent at work (planned: stage 30)
    pub const zuiStatsRings = struct { ... };      // publish, withdraw, find, attach, isPublished, detach: statistics' shared memory (planned: stage 32)
};
```

```zig
/// Names one call to a service, so its answer can be told from others'.
pub const ServiceRequest = enum(u32) { _, pub fn of(comptime name: []const u8) ServiceRequest };
/// What one call answered, borrowed for the publish.
pub const ServiceAnswer = struct {
    request: ServiceRequest,
    window: WindowId = .main,
    outcome: union(enum) { clipboard_text: []const u8, files_chosen: []const u8, menu_item_chosen: MenuItemId,
                           notification_activated, notification_dismissed, time_zone: TimeZoneAnswer, canceled, failed: ServiceFailure },
    left_out_bytes: u32 = 0,        // what the host itself could not hold
};
/// A TZif file (RFC 9636), and the latitude and longitude of the zone's representative place where the host has one.
pub const TimeZoneAnswer = struct { name: []const u8, coordinates: ?[2]f32 = null, tzif: []const u8 };
/// Where a host publishes answers, as `FileChangeSink` is a pointer and a function.
pub const ServiceSink = struct {
    context: *anyopaque,
    publishFn: *const fn (*anyopaque, *const ServiceAnswer) Wake,
    pub fn of(source: anytype) ServiceSink   // any source whose publish takes a ServiceReply(n)
};
/// The answer as plain data, `n` bytes of text, paths or a time zone inline: text cut at a character, paths and a zone whole, the rest counted.
pub fn ServiceReply(comptime n: u32) type   // .request, .window, .kind, .menu_item, .failure, .left_out_bytes; text(), paths(), timeZone()
pub const ServiceError = error{ Busy, TooLarge, InvalidUtf8, InvalidUrl, InvalidTimeZone, Unavailable };
pub const ServiceFailure = enum(u8) { unavailable, denied };
pub const Notification = struct { title: []const u8, body: []const u8 = "" };
pub const FileDialog = struct { kind: Kind = .open_file, title, directory, file_name: []const u8 = "", filters: []const FileFilter = &.{} };   // open_file, open_files, save_file, choose_folder
pub const FileFilter = struct { name: []const u8, extensions: []const []const u8 };   // .{ .name = "Themes", .extensions = &.{"zon"} }
pub const MenuItem = struct { id: MenuItemId, label: []const u8 = "", submenu: []const MenuItem = &.{}, enabled: bool = true, checked: ?bool = null, shortcut: ?Chord = null };   // MenuItem.separator
pub fn isOpenableUrl(url: []const u8) bool   // a scheme of two letters or more, and not `file:`
pub fn isTimeZoneName(name: []const u8) bool   // "Europe/Paris": letters, digits, _, - and + between slashes, 64 bytes at most
```

`checkHost` checks each function's type exactly:

| Service | Function | Type (`Host` is the host) |
|---|---|---|
| `zuiClipboard` | `write` | `fn (*Host, []const u8) zui.ServiceError!void` |
| | `read` | `fn (*Host, zui.ServiceRequest, zui.ServiceSink) zui.ServiceError!void` |
| `zuiNotifications` | `show` | `fn (*Host, zui.ServiceRequest, zui.Notification, zui.ServiceSink) zui.ServiceError!void` |
| `zuiFileDialogs` | `show` | `fn (*Host, zui.WindowId, zui.ServiceRequest, zui.FileDialog, zui.ServiceSink) zui.ServiceError!void` |
| `zuiOpenUrl` | `open` | `fn (*Host, []const u8) zui.ServiceError!void` |
| `zuiMenus` | `popup` | `fn (*Host, zui.WindowId, zui.ServiceRequest, []const zui.MenuItem, [2]f32, zui.ServiceSink) zui.ServiceError!void` |
| | `setBar`, optional | `fn (*Host, zui.WindowId, zui.ServiceRequest, []const zui.MenuItem, zui.ServiceSink) zui.ServiceError!void` |
| `zuiFileWatch` | `watch` | `fn (*Host, []const u8, zui.FileChangeSink) zui.FileWatchError!void` |
| `zuiTimeZones` | `read` | `fn (*Host, zui.ServiceRequest, []const u8, zui.ServiceSink) zui.ServiceError!void` |
| `zuiStorage` *(planned: `30-assist:06-retention`)* | `read` | `fn (*Host, zui.ServiceRequest, []const u8, []u8, zui.ServiceSink) zui.ServiceError!void` |
| | `write` | `fn (*Host, zui.ServiceRequest, []const u8, []const u8, zui.ServiceSink) zui.ServiceError!void` |
| | `remove` | `fn (*Host, zui.ServiceRequest, []const u8, zui.ServiceSink) zui.ServiceError!void` |
| `zuiActivity` *(planned: `30-assist:03-a-person-first`)* | `show` | `fn (*Host, zui.WindowId, zui.ServiceRequest, []const u8, []const zui.MenuItem, zui.ServiceSink) zui.ServiceError!void` |
| | `clear` | `fn (*Host, zui.WindowId) void` |
| `zuiStatsRings` *(planned: `32-stats:04-shared-memory`)* | `publish`, `withdraw`, `find`, `attach`, `isPublished`, `detach` | in §19.18.6 |

A service that is not a struct, a function missing or of another type,
is a compile error:
`` "zui: demo.Host.zuiClipboard is missing `read`, which must be fn (*demo.Host, zui.ServiceRequest, zui.ServiceSink) zui.ServiceError!void" ``.
A service may declare more functions than these, which are not checked.

```zig
/// One change in a watched directory; plain data, so it relays and replays.
pub const FileChange = struct {
    kind: Kind,                     // added, removed, modified, renamed_from, renamed_to, rescan
    path: Path = .{},               // relative to the directory, `/`-separated, up to 255 bytes inline
    pub fn of(kind: Kind, path: []const u8) FileChange   // `.rescan` when the path does not fit
};
/// Where a watch publishes: any source with `publish(change)`, as `Waker` is a pointer and a function.
pub const FileChangeSink = struct {
    context: *anyopaque,
    publishFn: *const fn (*anyopaque, FileChange) Wake,
    pub fn of(source: anytype) FileChangeSink   // .of(&app.sources.theme_files)
};
pub const FileWatchError = error{ TooManyWatches, DirectoryUnavailable };
```

```zig
pub const WindowId = enum(u32) { main = 0, _ };   // `init` opens `.main`; ids are never given twice in a run
pub const OpenWindowError = error{ TooManyWindows, WindowNotCreated };
pub const HostCapabilities = struct {
    windows: enum { one, many } = .one,   // .many: the host declares zuiOpenWindow and zuiCloseWindow
    system_material: bool = false,
    custom_title_bar: bool = false,   // leaves the title bar to the application; needs `zuiChromeRegions`
    stream_layers: StreamLayers = .{},   // .{ .above, .below }: the content streams' layers a window holds; needs `zuiStreamSurface`
};
pub const StreamLayers = struct { above: u8 = 0, below: u8 = 0 };
/// What a host opens a window with (`zui_app` passes it to the host's `init`, and to `zuiOpenWindow`).
pub const WindowOptions = struct { title: [:0]const u8 = "zui", size: [2]u32 = .{ 1280, 720 }, visible: bool = true, resizable: bool = true, material: SystemMaterial = .none, semantics: SemanticsCapacity = .{}, title_bar: TitleBar = .native, fullscreen: ?FullscreenOn = null };   // fullscreen: opened in it, on that monitor (§7.3)
/// Who draws a window's title bar: the system, or the application (§13.4).
pub const TitleBar = enum { native, custom };
/// Room for a window's accessibility bridge; zero nodes opens it with none.
pub const SemanticsCapacity = struct { nodes: u32 = 0, text_bytes: u32 = 0 };
/// What `zuiSemantics` had no room for: nodes cut from the end, and text bytes cut at a character.
pub const SemanticsDropped = struct { nodes: u32 = 0, text_bytes: u32 = 0 };
/// The backdrop a window asks for, by role: Mica and Acrylic on Windows 11, vibrancy on macOS.
pub const SystemMaterial = enum { none, window, transient };

/// Filled by `zuiPoll`, in buffers the application reserved, so polling allocates nothing.
pub const RecordBuilder = struct {
    params: FrameParams,          // the host sets now, viewport and scale; zoom is the application's
    dropped_events: u32,          // refused since `begin`: the newest are dropped, so order holds
    dropped_text_bytes: u32,
    pub fn init(events: []Event, text: []u8) RecordBuilder
    pub fn begin(self: *RecordBuilder, host_params: HostParams) void   // .{ now, viewport, scale, predicted }; forgets the last record, keeps zoom; the host's origin
    pub fn append(self: *RecordBuilder, event: Event) void             // copies the bytes it points to: text cut at a character, dropped items whole
    pub fn handTo(self: *RecordBuilder, origin: EventOrigin) void      // zui_app's: what is appended next is the application's, then an agent's (§7.5)
    pub fn record(self: *const RecordBuilder) FrameRecord              // valid until the next `begin`
    pub fn recordWith(self: *const RecordBuilder, comptime Deliveries: type) FrameRecordWith(Deliveries)
};

/// What a surface's frame clock says, read after each wait.
pub const FrameClock = struct {
    ready: bool = true,                  // false while the last frame committed is not yet shown, or the window is hidden
    predicted: ?Instant = null,          // when a frame committed now is expected on screen
    refresh_ns: u64 = 0,                 // the display's refresh interval; 0 when unknown or variable
    refresh_range_ns: ?[2]u64 = null,    // the shortest and longest interval, when the refresh is variable (§16.10.5)
    shown: ?FrameShown = null,           // the last frame the platform showed
    unacknowledged_size: ?[2]u32 = null, // the pixel size the platform asked for, which no frame has been presented at yet
};
pub const FrameShown = struct { frame: u64, at: Instant };          // by the number zuiPresenting gave it
pub const PresentedFrame = struct { frame: u64, pixel_size: [2]u32 }; // `Frame.number`, and the size it was drawn at

pub fn checkHost(comptime Host: type) void
pub fn checkHostAndRenderer(comptime Host: type, comptime Renderer: type) void   // also: a present path and a surface kind both share
```

- **Two halves.** The *window half* is what every host gives:
  `zui_surfaces`, `zuiPoll`, `zuiWaker`, `zuiSurface`, `zuiApply`, and
  the optional declarations below. The *loop half* says who turns the
  loop (§6.1), and a host declares at most one of its calls: `zuiWait`,
  and zui waits on it (*pulled*); `zuiRun`, and the platform runs the
  loop (*pushed*); neither, and only the application's own loop steps it
  (*stepped*). Both is a compile error:
  `` "zui: Win32Host declares both `zuiWait` and `zuiRun`; zui pulls a host's loop or the platform pushes it, never both" ``.

- **`zuiPoll`** starts the record with `begin`, appends what the OS
  reported since the last poll in arrival order, and returns false when
  the window has closed. It is a drain: it never blocks, never presents
  and never begins drawing, so a turn may poll without declaring, and a
  loop that is not zui's may poll whenever it turns.

- **The device's facts** *(planned: `33-adaptive:02-device-facts`)*. A
  host reports `device`, `device_mode`, `viewing_distance`, `fold` and
  `monitors` as §7.2's table says, the first two in a window's first
  record when it knows them, and each again only when it changes. The
  host suite resizes, zooms and presses, and fails a host whose `device`
  or `device_mode` changed. A wire host passes on its client's, so an
  application drawn elsewhere behaves as the device in the user's hands.

- **`zuiWait`** returns at once for `.immediately`, at the instant for
  `.at`, and on input or a wake for `.on_event`. Its wake is sticky: it
  clears the wake after the wait returns, never before, so a wake
  between `nextFrame` and the wait ends the wait.

  Input ends a wait only when the surface it came to can take a frame
  (§6.6). While that surface's last frame is not yet shown, its input
  stays in its record, moves merged (§7.1), and the wait goes on until
  the surface can take a frame, or until the host has waited as long as
  it expects the platform to answer a frame, so a platform that never
  answers stalls no input; then the wait ends. With no frame in flight,
  input ends the wait at once. A host whose surface's present itself
  waits for the display, as a swap with a sync interval of one on the
  thread that polls does, keeps this rule by that present: the turn that
  draws cannot begin the next before the display has taken the frame.

- **`zuiRun(self, io, window, driver) !void`**, or `noreturn` on a
  platform whose loop never returns (`[NSApp run]`), is the whole life
  of a pushed host: it opens the window when the platform allows, calls
  `driver.start(io)` once `zuiSurface(.main)` names its surface, calls
  `driver.step()` from the platform's callbacks and schedules the next
  as the `NextFrame` it returns says, and calls `driver.stop()` before
  the window closes. A pushed host declares no `init` or `deinit`, a
  compile error naming `zuiRun`. Any other type is a compile error:
  `"zui: Win32Host.zuiRun must be fn (*Win32Host, std.Io, zui.WindowOptions, zui.Driver) !void, or noreturn, found fn (*Win32Host, host.Driver) void"`.
  The `io` it passes to `start` is the one the application's tasks run
  on, which may be its own; such a host steps that `Io` before each turn
  and folds the `Io`'s next wake into what it schedules with
  `NextFrame.sooner`.

  ```zig
  /// What zui_app hands a pushed host, as a host hands out its Waker: a pointer and five calls, made on the thread that polls.
  pub const Driver = struct {
      context: *anyopaque,
      calls: *const Calls,   // start, step, suspendSurfaces, resumeSurfaces, stop
      pub fn start(self: Driver, io: std.Io) anyerror!void      // the window is open: makes the text, renderer, contexts, application
      pub fn step(self: Driver) anyerror!?NextFrame             // one turn; null once every window has closed
      pub fn suspendSurfaces(self: Driver) void                 // the platform took the surfaces away
      pub fn resumeSurfaces(self: Driver) anyerror!void         // zuiSurface names each again
      pub fn stop(self: Driver) void                            // frees what start made; after a stop that freed it, or before start, nothing; a render thread that did not answer in time freed nothing, and a later stop tries again
  };
  pub fn sooner(self: NextFrame, other: NextFrame) NextFrame    // on NextFrame: the one that comes first
  ```

- **A stepped host** declares `init` and `deinit` and neither loop call:
  it is a window the application already owns (an editor's panel, a
  game's overlay, a page's canvas behind a host package's exports), its
  surface is the embedder's target, `.embedded` (§16.4), and its waker
  is the application's to forward to that loop.

- **`zuiApply`** takes the frame's `HostRequests` (§7.3): the cursor,
  the text-input session, the window's title and operations, popups, the
  pointer lock, the drop answer, rumble and haptics, and the content
  streams' placements. It applies what its platform has and ignores the
  rest. It says nothing about when the frame is shown: that is the frame
  clock's.

- **Content streams' layers** *(planned:
  `28-embed:04-compositor-layers`)*. A host whose
  `zui_capabilities.stream_layers` is not zero reports those free now in
  `Environment.stream_layers` and declares
  `zuiStreamSurface(window, stream) ?zui.Surface`, the child surface
  (§16.4) it placed for a stream's layer, or null when it placed none.
  `zuiApply` makes a child surface for each placement that is a layer in
  the first frame that has it and removes it in the first that has none,
  and the commit `zuiPresenting` prepares carries each layer's position,
  size and crop from the same frame as the window's pixels; a layer's
  own frames reach the screen by its producer's commits, at its rate
  (§16.9.7). A layer takes no input: the window receives every event
  over it. A host that offers layers below opens its windows' surfaces
  `transparent`. One without the other, or `zuiStreamSurface` of another
  type, is a compile error (§16.9.8).

- **The frame clock.** Each surface has one, which a host keeps with the
  best its platform offers: a compositor's frame callbacks and
  presentation feedback, a waitable swapchain, the X Present extension,
  the page's animation frame, or a fixed rate for a terminal. A host
  that keeps one declares `zuiFrameClock` and `zuiPresenting` together,
  each a compile error without the other:
  `` "zui: Win32Host declares `zuiFrameClock` without `zuiPresenting`; a host that keeps a frame clock declares both" ``.

  - **When the next frame can be.** `zuiPoll` sets the record's
    `predicted` to when a frame drawn now would be shown (§6.2), and
    `zuiWait(.next_display_frame)` returns when the surface can next
    take a frame, and no later (§6.6). `zuiFrameClock(window)` gives the
    same for each window: whether it is `ready` for a frame, the
    `predicted` instant and the display's `refresh_ns`, so that a loop
    with many windows draws each at its own display's rate.
  - **When a frame was shown.** `zuiPresenting(window, frame)` is called
    just before the renderer presents the frame numbered `frame.frame`
    to that window, on the thread that submits, which may be a render
    thread (§19.5): the host must take it there. It prepares the commit
    the present makes: on Wayland it requests the frame callback and the
    presentation feedback, and acknowledges the configure the frame's
    size answers, all of which must be in the same commit as the frame.
    When the platform reports the frame on screen, `zuiFrameClock`'s
    `shown` names it with the instant it appeared.
  - **A resize is acknowledged by the frame drawn for it.** When the
    platform asks a window to take a new size, the host reports the new
    viewport in the next record and the size in pixels as
    `unacknowledged_size`, and acknowledges it only in the commit of the
    first frame drawn at that size, as `zuiPresenting` says
    `frame.pixel_size`. A frame drawn for the old size is shown at the
    old size, never stretched or cut; the window takes the new one with
    the frame made for it.
  - **Who commits** follows the surface's present path (§16.4): the
    renderer through the GPU API's present on a native window, the host
    on buffers it lends or cells it flushes, the other process on the
    wire, and the embedder on its target. Whoever commits, the host has
    prepared the commit in `zuiPresenting`.
  - **Without a frame clock** a host keeps time as it can: `predicted`
    is null, so motion reads `now`, and `.next_display_frame` waits as
    `.immediately`. `zui_testing.expectHostConforms` checks a frame
    clock with its `pacing` option (§19.4).

- **Many windows.** A host whose `zui_capabilities.windows` is `.many`
  declares `zuiOpenWindow` and `zuiCloseWindow`; one whose windows are
  `.one` declares neither, each a compile error otherwise:
  `` "zui: Win32Host declares zui_capabilities.windows = .many but not `zuiOpenWindow`, which must be fn (*Win32Host, zui.WindowOptions) zui.OpenWindowError!zui.WindowId" ``.
  `init` opens `.main`. `zuiOpenWindow` opens another, on the thread
  that polls, with an id the host never gives again in the run, and
  returns `error.TooManyWindows` past the windows it holds. Each window
  has its own events, viewport, scale and requests, polled with its id;
  `zuiWaker` and `zuiWait` are the host's, so a wake or input in any
  window ends the one wait. `zuiCloseWindow` closes any window, `.main`
  included, after its last frame has been submitted; its id then polls
  false. Lifecycle events reach every open window, since each window's
  context reacts to them.

- **`zuiSemantics`**, optional, is handed `Frame.semanticsUpdate()` on
  the UI thread after `endFrame` and before the frame is submitted, so a
  render thread never races it, and only when the update is not empty
  (§13.5); the update is valid only during the call. The host applies it
  to its copy of the tree, kept by id in room it took when the window
  opened with `WindowOptions.semantics`, which `zui_app` sizes from
  `Config.limits`, so it allocates nothing after `init`, and raises the
  platform's change events from it. What does not fit is left out and
  returned in `SemanticsDropped`, and the next update is whole;
  `zui_app` reports it once. The platform's requests are appended to the
  next record as `action` events, so they relay and replay as other
  input does. A window opened without room is left to the OS's default
  accessibility. `checkHost` checks its signature:
  `"zui: Win32Host.zuiSemantics must be fn (*Win32Host, zui.WindowId, *const zui.SemanticsUpdate) zui.SemanticsDropped, found fn (*Win32Host, zui.WindowId, []const zui.SemanticNode) zui.SemanticsDropped"`.

- **`zuiChromeRegions`**, optional, is handed `Frame.chromeRegions()` at
  the same point, valid only during the call. A host whose capabilities
  include `custom_title_bar` must declare it, or `checkHost` fails with
  `"zui: Win32Host.zui_capabilities.custom_title_bar is true but Win32Host does not declare zuiChromeRegions, so the OS could not move its window"`.
  It keeps a copy in fixed room, keeping the regions that fit from the
  first, and answers the window manager from that copy on whatever
  thread the OS asks on. `checkHost` checks its signature.

- **`zuiInject(window, event) bool`**, optional *(planned: stage 29)*,
  makes `event` arrive as the host's own input does, through the path
  its own events take (a display server's, or a terminal's decoder), so
  `zui_agent`'s `via host` checks the host's translation too (§19.14.7).
  What it makes is of the `host` origin (§7.5). It returns false for an
  event the host cannot make. `checkHost` checks its signature.

- **The composition root checks the pair.** `checkHostAndRenderer` is
  called by the application or `zui_app`, the one place naming both:
  `"zui: TerminalHost and GpuRenderer share no present path: the host offers .cells, the renderer accepts .native_window, .target"`.
  Two that share a path but no surface kind on it are a compile error
  too:
  `"zui: X11Host and Win32Renderer share no surface kind: the host gives .x11, the renderer draws into .win32"`.

- **Native hosts** own the window, one per OS, and pull the loop where
  the OS lets a thread block (Windows, Wayland), or push it where the OS
  owns it (macOS and iOS, whose `zuiRun` is `noreturn`).

- **System materials.** A host with `system_material` asks the OS for
  the window's `material`, and reports whether it shows as
  `Environment.system_material`: false on a system without one (Windows
  10), with transparency turned off, or for `.none`. The renderer clears
  to transparent and keeps the alpha it draws, and the application's
  root leaves its background off while `system_material` is true, so the
  same code shows the material or its own solid background.
  `Environment.system_material_range` bounds what the material may come
  to over any desktop, channel by channel. It is null, any color, for a
  material that only blurs, as a Linux compositor's, or whose recipe the
  host does not know, as Acrylic's. Mica gives the blurred wallpaper the
  luminosity of a gray, #202020 in dark and #F3F3F3 in light, and mixes
  that gray over it at 0.8 and 0.5, values WinUI's own Mica publishes,
  so over any wallpaper it lies between #1A1A1A and #2F244D in dark and
  #E5EFC2 and #F9F9F9 in light; the Windows host reports those with 8
  added at each end. The range is of the system's theme, so an
  application drawn in the other theme finds it on the wrong side.

- **Signal handlers** only set an atomic flag and wake; the lifecycle
  event arrives in the next record. SIGKILL and SIGSTOP cannot be
  caught, so they are not values of `Lifecycle`.

- **Services** are optional nested declarations, each a struct of
  functions taking the host first. They are work, so declaration never
  calls one (§14.1): it records the call in the frame with `ui.call`,
  which `zui_app` carries out after `zuiApply` (§7.3), or the
  application calls it between frames, usually from `zuiLoader`, through
  `zui_app.ServicesOf(Host)` and its `has_*` guards (§16.6).

- **Every call returns at once.** One that may take the user's time (a
  dialog, a menu, a notification) or the OS's (reading the clipboard,
  which is asynchronous on Wayland and the web) names a
  `zui.ServiceRequest` and a `zui.ServiceSink`, and a call that returns
  without an error publishes exactly one answer for its request into the
  sink later, never from two threads at once, waking for it; a menu bar
  answers once for each choice. The sink is usually a
  `zui_async.Stream(zui.ServiceReply(n), ...)` in the application's
  `Sources`, so answers are deliveries that relay and replay, and a
  replayed session sees the file the user chose without opening a
  dialog. An answer that does not fit `n` bytes keeps what fits, text
  cut at a character and paths whole, and counts the rest.

- **Calls that attach to a window** (dialogs, menus) name it. A host
  shows one dialog or menu at a time, and refuses another with
  `error.Busy`, as it refuses a call of a kind it is still answering.
  Positions are in layout units from the window's top-left. `setBar`
  replaces the window's menu bar, or removes it given no items; a choice
  the user made from a bar before it was replaced is still answered, to
  that bar's request.

- **Opening a URL** hands it to the system's handler for its scheme. A
  path, or a `file:` URL, is refused with `error.InvalidUrl`, since
  opening it would run what it names (`zui.isOpenableUrl`). A URL the
  system then fails to open is not answered: the system shows its own
  error.

- **Clipboard text** is copied by `write` at once, into the OS's memory
  or, on a host that serves the selection itself, into its own fixed
  buffer (`error.TooLarge` past it). Where the platform offers no
  clipboard, as a compositor without a data device does, `write` and
  `read` are refused with `error.Unavailable`.

- **Text the system cannot show whole,** such as a notification's title
  past its length, is cut at a character, as a label is.

- **Time zones** come from the system's own database; zui bundles none.
  `zuiTimeZones.read` takes an IANA name, or `""` for the system's zone,
  and answers with the zone's TZif file, which
  `zui_widgets_data.TimeZone.fromTzif` reads (§19.2.1), and with the
  coordinates of the zone's representative place where the database has
  them. A `ServiceReply` keeps the zone whole or leaves it out; 4 KiB
  hold any zone of the IANA database. A name `zui.isTimeZoneName`
  refuses is `error.InvalidTimeZone`, so none leaves the database's
  directory, and a zone the system lacks is answered `failed` with
  `unavailable`. Linux reads `/usr/share/zoneinfo`, or `TZDIR`, off the
  UI thread. A browser gives offsets and no rules, so the web host's
  file has the changes from ten years before now to twenty after, and
  the last offset holds from then on. Windows does not have the service
  yet.

- **Watching files** is the service that is a source:
  `zuiFileWatch.watch(host, directory, sink)` watches a directory and
  its subdirectories until the host's `deinit`, and publishes each
  change into `sink` from a thread of the host's, waking for the publish
  that made the source fresh. The sink is usually a
  `zui_async.Stream(zui.FileChange, ...)` in the application's
  `Sources`, so the changes are deliveries that relay and replay, and a
  full stream refuses and is reported as any source is (§14.7). Changes
  the OS lost, or a path that does not fit, arrive as `.rescan`.
  Declaration sees which files changed; reading them is the loader's,
  since declaration does no I/O (§14.1), and what it reads reaches a
  frame through a source of its own, such as a `Latest(Theme)`, so a
  replayed session restyles as the live one did. `checkHost` checks
  `watch`'s signature.

### 16.4 Surface

A surface is what a host hands a renderer to draw one window into: the
window's id, its size in pixels, its scale, its output format, and a
present path, the way its frames reach the screen, which says who
commits them.

```zig
pub const Surface = struct {
    window: WindowId,
    pixel_size: [2]u32,         // the size the host's platform gave it, not round(viewport × scale × zoom); a .cells surface's grid in cells
    scale: f32,                 // physical pixels per layout unit
    format: OutputFormat = .sdr,
    path: Path,
    child: ?ChildPlacement = null,     // set for a surface placed in a window's surface

    pub const Path = union(PresentPath) {
        native_window: NativeWindow,   // a handle for the GPU API's own window integration
        host_buffers: HostBuffers,     // pixel buffers the host lends for a native window, as shared memory or a GPU's shared buffers
        cells: Cells,                  // the writer the host gives for a character grid
        wire: Wire,                    // a connection to another process (§19.6)
        target: Target,                // an embedder's target: .offscreen, an image of the renderer's own; .embedded, the framebuffer the embedder bound; or .recorded, the image and command list the program gives each frame (§16.10.6)
    };
    pub const NativeWindow = union(enum) {
        win32: struct { hwnd: *anyopaque },
        cocoa: struct { view: *anyopaque },
        wayland: struct { display: *anyopaque, surface: *anyopaque, transparent: bool = false },
        x11: struct { display: *anyopaque, window: u64, transparent: bool = false },
        web: struct { canvas: u32 },
    };
    pub fn kind(self: Surface) SurfaceKind { ... }                        // what zui_surfaces names it as
    pub fn offscreen(options: TargetOptions) Surface { ... }              // and embedded(options), cells(window, columns, rows, output)
};
pub const PresentPath = enum { native_window, host_buffers, cells, wire, target };
pub const PresentPaths = std.EnumSet(PresentPath);
pub const ChildPlacement = struct { parent: WindowId, origin: [2]i32, size: [2]u32, clip: ?PixelRect = null, stacking: enum { above, below } = .above };   // clip: the part shown, in the parent's pixels
```

| Path | The renderer | Who commits |
|---|---|---|
| `native_window` | a GPU renderer makes a swapchain on the window's handle (§16.8) and draws into it | the renderer, by the GPU API's present, carrying what the host prepared in `zuiPresenting` (§16.3) |
| `native_window`, by a CPU renderer | draws into pixels of its own and writes them into the window with the platform's own 2D call: GDI's `SetDIBitsToDevice` on Windows, the `PutImage` request (MIT-SHM's `ShmPutImage` where offered) through the XCB connection under the host's `Display` on X11, a `wl_shm` buffer on Wayland | the renderer, by that call, which commits the frame as a GPU API's present does |
| `host_buffers` | draws into the buffer the host lends for the frame | the host, which then owns the commit, the scale and the frame callback in one place |
| `cells` | writes the grid's cells through the host's writer | the host, flushing the writer inside the terminal's synchronized output |
| `wire` | writes the frame to the connection | the other process, which shows it and reports it back |
| `target` | draws into the embedder's target, its own image or the framebuffer the embedder bound | the embedder; zui commits nothing |

- **Present paths are negotiated.** A host declares the paths it offers
  and a renderer the paths it accepts, each as
  `zui_present_paths: zui.PresentPaths`. Without it, a party's paths are
  those of its surface kinds (`zui.presentPathsOf(zui_surfaces)`), so
  only a party that offers more, as a Wayland host that also lends
  buffers to a CPU renderer, declares it. A declaration that leaves out
  a path its own surface kinds take is a compile error:
  `"zui: WaylandHost.zui_surfaces includes .wayland, which presents through .native_window, but WaylandHost.zui_present_paths does not include .native_window"`.
  `checkHostAndRenderer` refuses a pair that shares no path (§16.3).
  `zui.sharedPresentPaths(Host, Renderer)` is what both share; the host
  gives each window a surface on one of them.
- **The pixel size is the host's.** The renderer draws at the size the
  platform gave the surface, which at a fractional scale may differ by a
  pixel from the viewport times the scale, and a frame drawn at that
  size acknowledges a resize to it (§16.3).
- **A child surface** is placed in a window's surface, at `origin`
  pixels from the parent's top-left, above or below the parent's own
  pixels, shown at `size` and cropped to `clip`, and its placement is
  committed with the parent's frame, so the two always move together: a
  Wayland subsurface with a viewport, a DirectComposition visual, a
  `CALayer`, an Android `SurfaceControl`, an element over a page's
  canvas. A content stream's layer is one (§16.9): its placement moves
  with the parent's frames, and its producer presents to it at its own
  rate, a swapchain of its own whose pixels the platform scales to
  `size`. No host makes one yet.

**A surface's kind** is what `zui_surfaces` names, `surface.kind()`,
each kind on one path (`SurfaceKind.presentPath()`): `win32`, `cocoa`,
`wayland`, `x11` and `web` are native windows, by their handle's tag;
`offscreen`, an image of the renderer's own, and `embedded`, the
framebuffer an application that embeds zui has bound, which the renderer
draws into and the embedder presents, are targets; `embedded` is a
stepped host's surface (§16.3). `terminal` is cells, with the
`*std.Io.Writer` the host gives its renderer to write the grid through;
and `wire` is a connection to another process that `zui_wire`'s host
makes and only its renderer writes into (§19.6). A `host_buffers`
surface is of its window's kind. A host and renderer whose
`zui_surfaces` share no kind are a compile error naming both, from
`checkHostAndRenderer` (§16.3).

- **A cells surface's size is in cells.** A terminal has no pixels a
  renderer can address, so its `pixel_size` is the grid, columns by
  rows, and its `scale` is 1; the cells a layout unit covers on each
  axis are the record's scale (§6.2).
- **The scale is one number.** A platform scales both axes alike; the
  one output whose axes differ, a terminal's cells, carries its scale
  for each axis in the record, not in the surface.

**Output formats** (an FP16 swapchain for HDR) are negotiated through
it, and fall back to SDR unless both sides support them: a host and a
renderer each declare `zui_output_formats: zui.OutputFormats`, which
must include `.sdr` (SDR alone when left out), and a renderer that names
`.scrgb_fp16` must also declare `zui_extended_color`, each a compile
error. The window is opened with `WindowOptions.output_formats`, the
formats both declare (`zui.sharedOutputFormats(Host, Renderer)`); the
host picks the best its display shows, and a surface of pixels carries
the one it chose in `format`; a surface of cells or a wire is `.sdr`. A
`wayland` or `x11` native window also carries `transparent`, true for a
window that shows the system's material (§16.3): a Wayland compositor
blends a surface over what is behind it by the alpha its buffer holds,
as an X11 compositing manager blends a window made with a 32-bit visual,
so the renderer keeps alpha only there and presents every other surface
opaque, whatever alpha its blended draws leave.

### 16.5 Tracer

```zig
const TracyTracer = struct {
    pub fn zuiBegin(comptime zone: zui.TraceZone) Span { ... }   // zone: e.g. .fit_widths, .emit, .swap_sources
    pub fn zuiEnd(span: Span) void { ... }
};
```

With `Features.Tracer` set, every pass, emission step and `beginFrame`
step is a zone. With `void`, no tracing code is analyzed, so an off
build's instruction counts are unchanged.

| Zone | Encloses |
|---|---|
| `begin_frame` | `wait_for_frame`, `evict_state`, `apply_events`, `swap_sources` when `Sources` has a field, `relay` while a listener is attached (§6.3) |
| `end_frame` | `measure_text`, `fit_widths`, `distribute_widths`, `wrap_text`, `fit_heights`, `distribute_heights`, `position` (§8.2), then `emit`, and `sort_layers` when a frame draws outside layer 0 |

- **`zuiBegin` and `zuiEnd` are plain functions,** with no tracer value,
  because profilers keep their state per thread. Both are called on the
  thread running the frame, and zones nest.
- **`zuiBegin` takes the zone at comptime,** so a binding can make one
  static source location per zone, as Tracy requires.
- **`Span`** is whatever `zuiBegin` returns; `zuiEnd` takes exactly that
  type.
- **`zui_tracy`** is the Tracy binding (§19.10).
- **`zui_profile`** is zui's own profiler (§19.12): its `Tracer` records
  the core's zones beside the application's own, and `TracerOver(Inner)`
  passes each on to another tracer, such as `zui_tracy.Tracer`.

### 16.6 When something is missing

| Case | Absence is | Examples |
|---|---|---|
| zui needs it | **a compile error** naming it | `zuiMeasure`; a base command a renderer cannot draw; a host without `zuiPoll` |
| zui uses it implicitly | **a documented fallback** | no material: the fallback background; no blur: the tint; an unhandled lifecycle event: the OS default; no `zuiSemantics`: an assistive technology sees only the window |
| the application asks for it by name | **a compile error at the call**, unless guarded by `has_*` | notifications on a target without them; a second window on a host with one |
| the target has it, this machine does not | **a returned status** | Mica on Windows 10; notifications the user denied |

`zui_app` reports every fallback in effect at run time, and the
inspector lists them, so none is silent to a developer who looks.

The guards are `zui_app.ServicesOf(Host)`'s `has_clipboard`,
`has_notifications`, `has_file_dialogs`, `has_open_url`, `has_menus`,
`has_menu_bar`, `has_file_watch`, `has_time_zones` and *(planned: stage
32)* `has_stats_rings`, each known at compile time, so a call inside one
is not compiled for a host without the service; a call outside its guard
on such a host fails naming the guard:
`` "zui_app: zui_terminal.Host has no `zuiNotifications`; guard the call with `if (zui_app.ServicesOf(zui_terminal.Host).has_notifications)`" ``.
`zui_app.Windows(App).has_many_windows` guards opening a window:
`"zui_app: zui_terminal.Host opens one window (its zui_capabilities.windows is .one), so demo.App cannot open another"`.

### 16.7 Skin

```zig
const QuietSkin = struct {
    accent: zui.Color = .rgb(0x5b8cff),

    pub fn zuiStyle(skin: *const QuietSkin, part: zui_widgets.Part, state: zui.WidgetState, environment: *const zui.Environment) zui_widgets.Style(Ui) { ... }
};

const widgets: zui_widgets.Widgets(Ui, QuietSkin) = .{ .skin = .{} };
```

`zui_widgets` checks the skin once, when `Widgets(Ui, Skin)` is
instantiated. A skin is a struct that declares `zuiStyle`, optionally
`zuiIcon(skin, name: zui.design.Icon) ?zui.design.IconGlyph` to draw
icons, and no other `zui`-prefixed declaration.

- **`part`** is one element a widget draws: `button`, `checkbox_box`,
  `checkbox_mark`, `slider_thumb`, `text_field_caret`, `dropdown_option`
  and the rest of `zui_widgets.Part`. A checked box
  (`checkbox_box_checked`) and the selected option
  (`dropdown_option_selected`) are parts of their own, so `state` stays
  `WidgetState`.
- **`state`** is the element's `widgetState`, or `.disabled` from the
  frame a control is declared disabled. A skin that indexes
  `std.EnumArray(WidgetState, T)` fails to compile when a state is
  added.
- **`environment`** is the context's (§7.2). A skin follows the theme,
  the contrast and `text_scale` by reading it, so no widget reads them.
- **`Style(Ui)`** holds the background, the border, the focus ring, the
  corner radius and shape, a popup's shadow, the text style, a fixed
  size, the padding, the gap, an indicator glyph and a popup's layer, in
  the context's color and font types. Each `Part` reads only the fields
  its doc comment lists.
- **The focus ring is `Style.focus_ring`.** It is drawn in place of the
  border while the element has focus and `focusVisible` (§11.2), which
  it keeps while hovered or pressed, so it is a field and not a state. A
  control that takes typed text (a text field, a search field, a number
  stepper) draws it whenever focused, and takes the `.focused` style
  then while the pointer is not on it.
- **A skin of data** holds its tables and returns from them:
  `parts: std.EnumArray(Part, std.EnumArray(WidgetState, Style(Ui)))`
  answers `return skin.parts.get(part).get(state);`. A theme pack
  (`zui_themes`) is not a skin but a `Design` (§18), which `DesignSkin`
  draws once the application resolves it.
- **No cost beyond the call.** `Skin` is a comptime type and `zuiStyle`
  a direct call, so `Widgets` is exactly as large as its skin and has no
  vtable.
- **`zui_widgets.DesignSkin(Ui)`** is zui's own skin (§19.2): each
  `Part` declares its appearance (§18.2), and `zuiStyle` answers from
  the `Tokens` (§18.1) it points at, which the application resolves
  again when a preference changes; `DesignSkinWith(Ui, ExtraRoles)`
  points at tokens with the application's own roles. A button's variant,
  `primary`, `secondary`, `tonal`, `tertiary` or `danger`, is a `Part`
  of its own, `button` and `button_<variant>`.

The messages: `"zui_widgets: a skin must be a struct type, got u32"`;
`` "zui_widgets: demo.Skin does not implement the skin contract: missing `zuiStyle`" ``;
`"zui_widgets: demo.Skin.zuiStyle must be fn (*const demo.Skin, zui_widgets.Part, zui.WidgetState, *const zui.Environment) zui_widgets.Style(Ui), found …"`;
`"zui_widgets: demo.Skin.zuiIcon must be fn (*const demo.Skin, zui.design.Icon) ?zui.design.IconGlyph, found …"`;
`` "zui_widgets: demo.Skin declares unknown `zuiStlye`" ``.

### 16.8 GPU

A **GPU backend** executes the drawing stage's work (§13.6) through one
graphics API: it starts a device, keeps the textures, buffers,
swapchains and pipelines it is told to make, and runs passes of draws.
It holds no drawing of its own: the scene builder has already made the
primitives, and the shaders (`18-gpu:02-shaders`) compute their pixels.
The GPU renderer (`18-gpu:09-gpu-renderer`) drives a set of backends
through `zui_gpu.Gpu`, below. Nothing is here that the drawing stage
does not need.

The contract's vocabulary is the module `zui_gpu` (`gpu/`), and its
check is the core's: `zui.checkGpu(Backend, zui_gpu)`. The core never
imports `gpu/`, since a package the core named could not name the core
back, so the check takes the vocabulary as its second argument and
compares each signature with that vocabulary's types; it names them as
`zui_gpu.…` in its messages. `zui_gpu.check(Backend)` passes its own.

```zig
const VulkanBackend = struct {
    pub const zui_api: zui_gpu.Api = .vulkan;
    pub const zui_surfaces: zui.SurfaceKinds = .initMany(&.{ .win32, .wayland, .x11 }); // what it makes swapchains for
    pub const zui_render_thread = true;                                                // optional: any one thread at a time
    pub const zui_sharing: zui_gpu.SharingKinds = .initEmpty();                         // optional: content drawn elsewhere
    pub const zui_tenancy: zui_gpu.TenancyKinds = .initEmpty();                         // optional: sharing the GPU with a program (§16.10)

    pub fn zuiStart(self: *VulkanBackend, gpa: std.mem.Allocator, options: *const zui_gpu.StartOptions) zui_gpu.StartError!void { ... }
    pub fn zuiStop(self: *VulkanBackend) void { ... }
    pub fn zuiCapabilities(self: *const VulkanBackend) zui_gpu.Capabilities { ... }
    pub fn zuiCreatePipeline(self: *VulkanBackend, pipeline: zui_gpu.Pipeline, description: *const zui_gpu.PipelineDescription) zui_gpu.PipelineError!void { ... }
    pub fn zuiCreateTexture(self: *VulkanBackend, texture: zui_gpu.Texture, description: zui_gpu.TextureDescription) zui_gpu.ResourceError!void { ... }
    pub fn zuiWriteTexture(self: *VulkanBackend, texture: zui_gpu.Texture, region: zui_gpu.PixelRegion, texels: []const u8) zui_gpu.WriteError!void { ... }
    pub fn zuiDestroyTexture(self: *VulkanBackend, texture: zui_gpu.Texture) void { ... }
    pub fn zuiCreateBuffer(self: *VulkanBackend, buffer: zui_gpu.Buffer, description: zui_gpu.BufferDescription) zui_gpu.ResourceError!void { ... }
    pub fn zuiWriteBuffer(self: *VulkanBackend, buffer: zui_gpu.Buffer, offset: u32, bytes: []const u8) zui_gpu.WriteError!void { ... }
    pub fn zuiDestroyBuffer(self: *VulkanBackend, buffer: zui_gpu.Buffer) void { ... }
    pub fn zuiCreateSwapchain(self: *VulkanBackend, swapchain: zui_gpu.Swapchain, surface: zui.Surface, description: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void { ... }
    pub fn zuiResizeSwapchain(self: *VulkanBackend, swapchain: zui_gpu.Swapchain, size: [2]u32) zui_gpu.SwapchainError!void { ... }
    pub fn zuiDestroySwapchain(self: *VulkanBackend, swapchain: zui_gpu.Swapchain) void { ... }
    pub fn zuiExecute(self: *VulkanBackend, passes: []const zui_gpu.Pass) zui_gpu.ExecuteError!void { ... }
    pub fn zuiPresent(self: *VulkanBackend, swapchain: zui_gpu.Swapchain) zui_gpu.PresentError!void { ... }
    pub fn zuiReadTexture(self: *VulkanBackend, texture: zui_gpu.Texture, region: zui_gpu.PixelRegion, into: []u8) zui_gpu.ReadError!void { ... }
};
```

Every declaration above but `zui_render_thread`, `zui_sharing` and
`zui_tenancy` is required. Each function's type is exactly the one
shown, its error set the vocabulary's own, so a backend never returns an
error the front end does not handle. A backend's fields all have
defaults: `Gpu` makes it with `.{}` and starts it.

- **Starting.** `zuiStart` finds a driver, an adapter and a device, and
  reserves everything the backend will need from `gpa`:
  `options.capacities` bounds the textures, buffers, pipelines,
  swapchains and fences by handle, the passes and draws of one
  `zuiExecute`, the bytes written between two (`staging_bytes`) and the
  executes in flight. Nothing is allocated after it, and `zuiStop` frees
  it all; a backend may be started again after it stops. A failure is
  one of `StartError`: `DriverMissing` (the system's library is not
  there or not loadable), `NoSuitableAdapter`, `FeatureMissing` (the
  device lacks something the contract needs), `OutOfMemory` and
  `DeviceLost`. With `options.adopt`, it starts on a device the program
  made instead of making one (§16.10.1), and on any device it waits only
  on its own work (§16.10.2). An API that starts asynchronously, as
  WebGPU's `requestDevice` does, is started by its page before
  `zuiStart`, which then takes the device it was given.
- **Handles.** `Texture`, `Buffer`, `Pipeline`, `Swapchain` and `Fence`
  are indices below their capacity, chosen by the caller, which never
  makes one that exists or names one that does not; the backend keeps a
  table of each, fixed at `zuiStart`. So a handle means the same on
  every backend, and an image or a material can be named before it is
  known which backend started.
- **Pipelines** are a fixed list made right after `zuiStart`: the
  drawing stage's, then each material's (below). None is made, and no
  shader is compiled, while frames are drawn, and they last until
  `zuiStop`. A `PipelineDescription` holds its shader in each language
  (`hlsl`, `spirv`, `msl`, `wgsl`, `glsl` and `glsl_es`, each a vertex
  and a fragment stage, as source or bytecode as the language has it),
  the format of the target it draws into, a target of any other format
  refused, the stride of one instance (a primitive's 64 or 72 bytes) and
  its blending: `premultiplied_over` (§13.6.5) or `replace`. Every
  pipeline has the same bindings, so one layout serves them all: up to
  16 textures, read by texel or through the one sampler, bilinear and
  clamped to the edge; up to 4 ranges of uniforms, each at a multiple of
  256 bytes and at most 16,384 long; and the instances. No vertex
  buffer: each draw is a triangle strip of `vertex_count` vertices for
  each instance, made in the vertex shader from the vertex and instance
  indices. `PipelineError` is `ShaderMissing` (no code in this backend's
  language), `PipelineRejected` (the driver refused it), `OutOfMemory`
  or `DeviceLost`. `replace` makes each channel of the target target ×
  (1 − α), alpha included, so the drawing pipeline made with it writes
  its coverage κ as α. The drawing stage's pipelines are
  `zui_gpu.pipelines`: the clips at texture slot 0 and the transforms at
  1, each `rgba32_float` in rows of 1,024 texels; a batch's 8 textures
  at 2 to 9; the texture a pass reads whole, of its target's size, at
  10; the draw's uniforms at range 0 and a pass's own at range 1; and
  each primitive record an instance, read at its own offsets. A backdrop
  blur on a device that blurs is two passes, a Gaussian along rows and
  then along columns with `zui_draw.BlurTaps`' taps for its radius in
  pixels: the scene's pass ends before the blur's batch;
  `blurHorizontally` blurs the scene into an intermediate texture,
  scissored to the region, the rectangle's touched pixels (§13.6.4); and
  when the scene's pass resumes, `blurredBackdrop` blurs that along
  columns and draws it times the rectangle's coverage over the scene,
  before `primitives` draws the tint. Each tap's sample is clamped to
  the region's first and last pixel centres and interpolated linearly
  between the two pixels either side, so no sample is taken outside the
  region. A blur whose radius is 8 pixels or more is drawn on a reduced
  copy, so its cost does not grow with its radius:
  `zui_draw.BackdropReduction` gives a factor f, the least power of 2
  that leaves the radius under 8 reduced pixels, at most 64, a radius
  past 512 drawn as 512. `reducedBackdrop` makes each reduced pixel the
  mean of f × f of the region's, its edges repeated for one reduced
  pixel past each; `blurHorizontally` and `blurVertically` blur the
  copy, by the radius less what the mean and the interpolation blur; and
  `enlargedBackdrop`, in the resumed pass, interpolates it linearly back
  to the scene's pixels in `blurredBackdrop`'s place. `present` writes a
  scene drawn into a texture into a swapchain's image: as it is in SDR,
  and in `scrgb_fp16` as §13.6.5's present pass.
- **Textures** are `rgba8_unorm`, holding sRGB-encoded values with no
  conversion by the GPU, `rg8_unorm` (the glyph atlas), `rgba16_float`
  (an HDR target) or `rgba32_float` (tables), and are sampled, drawn
  into, read back, or any of those, as `TextureDescription.uses` says.
  `zuiWriteTexture` updates a region in part, its texels in rows from
  the top, packed. A texture past `Capabilities.max_texture_side`, or in
  a format or use the device lacks, is refused with `error.Unsupported`.
- **Buffers** hold `instances` or `uniforms`. Tables (§13.6.2's clips
  and transforms) are textures, since OpenGL ES 3 and WebGL 2 have no
  storage buffers.
- **Writes** are seen by every `zuiExecute` after them and by none
  before, so the frame being drawn is never changed under the GPU; the
  backend stages them in memory reserved at `zuiStart`, and a write that
  does not fit returns `error.StagingFull`, which the caller reports and
  does not ignore.
- **Passes.** `zuiExecute` runs its passes in order. A `Pass` has a
  `target`, a texture made to be drawn into or a swapchain's next image,
  its `load` (`keep` or `clear` to a premultiplied working color) and
  its draws; a texture drawn into in one pass and sampled in a later one
  is read as it was left, the backend placing whatever barrier its API
  needs, so a pass never samples its own target. A `Draw` names its
  pipeline, its instances, its uniforms, its textures by slot and an
  optional `scissor` in pixels. A swapchain's image is acquired by the
  first pass that targets it in an execute. Executes in flight past
  `capacities.frames_in_flight` wait for the oldest.
- **Swapchains.** `zuiCreateSwapchain` makes one for a surface of a kind
  in `zui_surfaces`, at a size in pixels, in the surface's output format
  (an `scrgb_fp16` swapchain holds linear scRGB, which §13.6.5's present
  pass writes) and `transparent` or opaque, as the surface says (§16.4).
  `zuiResizeSwapchain` changes its size, and `zuiPresent` shows what was
  drawn into it, waiting for the display no longer than the API's own
  present does. A swapchain that no longer matches its window is
  `error.OutOfDate`, to be resized, and one whose window is gone is
  `error.SurfaceLost`; neither result is ever discarded. When frames are
  shown, and how they are paced, are the host's frame clock's (§16.3);
  the swapchain is the `native_window` present path (§16.4).
- **Read-back.** `zuiReadTexture` waits for every execute before it and
  copies a region of a texture made with `.read_back` into `into`, as
  `zuiWriteTexture` takes it. It is for conformance and screenshots, not
  frames. A device that cannot wait for the GPU, as WebGPU in a page
  cannot, reports `Capabilities.read_back` false and returns
  `error.Unsupported`.
- **What this device can do,** `zuiCapabilities`, once started and the
  same until stopped: its `api` and adapter's name, `max_texture_side`
  (at least 2,048), the formats it samples and draws into, the output
  formats its swapchains present, the corner shapes its drawing
  pipelines draw, `read_back`, its `sharing`, and
  `prefers_narrow_programs`: the device runs every branch of a program
  at every pixel, taken or not, as the software rasterizers a browser
  falls back to do, so it draws faster through a narrow program for each
  kind of primitive, in more draws (WebGL 2 sets it; a GPU, which pays
  for each draw instead, does not). The renderer makes it the scene
  builder's `zui_draw.Device` (§13.6): `corner_shapes` as given,
  `extended_range` when it draws into `rgba16_float`, and `materials`
  when the materials' pipelines were made, and `paths` when its drawing
  pipelines draw segments and bands, so what this device cannot draw is
  lowered at run time and listed in `Diagnostics` (D-04).
- **A lost device.** Every call that can fail has `DeviceLost` in its
  error set. Once a backend returns it, every later call returns it too
  and the calls that return nothing do nothing, until `zuiStop`; the
  backend never crashes, waits forever or carries on silently. Getting
  the device back, by stopping, starting again and making everything
  again, is `19-present:04-loss-and-resize`'s.
- **Threads.** A backend is called on one thread at a time. Without
  `zui_render_thread` (default `false`), only on the thread that started
  it, as an OpenGL context requires; with it, on any.

**Failures follow §17.2.** A backend refuses what does not fit, by the
error its call returns, and never draws part of a frame silently: no
call's result is dropped by `Gpu` or the renderer, each counted in
`zui_gpu.Diagnostics` by its capacity's name with the peak it needed.

**A set of backends, chosen at run time.** A renderer names its backends
at comptime, in order, and only those compile:

```zig
var gpu: zui_gpu.Gpu(.{ zui_gpu.Vulkan, zui_gpu.OpenGl }) = .{};
try gpu.start(gpa, .{ .pipelines = &drawing_pipelines, .materials = &app_materials });
const report = gpu.report(); // .started: which; .attempts: each tried, started or why it failed
```

`Gpu.start` starts each backend in turn, making its pipelines, and keeps
the first that starts; one that fails, or refuses a drawing pipeline, is
stopped and the next is tried. `report()` lists every attempt with its
API and its outcome, `started` or the error, and which one started; with
none, `start` returns `error.NoBackendStarted` and the renderer turns to
the CPU reference, saying why. `Gpu` hands out the handles, so a
texture, buffer, swapchain or fence past its capacity is refused with
`error.CapacityExceeded` and counted, and it remembers a lost device:
`gpu.lost()`.

**Images and materials are zui's handles.** A context drawing through
`zui_gpu` sets `Config.ImageHandle = zui_gpu.Image` and
`Config.MaterialHandle = zui_gpu.Material`, so an application names no
backend's types:

```zig
const portrait = try gpu.makeImage(.{ .size = .{ 64, 64 }, .rgba = &pixels }); // sRGB, straight alpha
const aurora: zui_gpu.Material = .{ .description = 0, .parameters = .{ phase, 0, 0, 0, 0, 0, 0, 0 } };
ui.image(.{ .handle = portrait });
ui.open(.{ .decoration = .{ .background = .rgb(0x10304a), .material = aurora } });
```

An `Image` is its texture and size, made from pixels and updated in part
with `gpu.updateImage`. A `Material` names one of the
`MaterialDescription`s given to `start`, each a pipeline description of
the application's own, and carries 8 `f32` parameters that its shader
reads from its uniforms. A material's command is a batch of its own
(§13.6.2): one rectangle, its fallback as its fill, which the material's
pipeline draws in its place with the same `shapeCoverage`, clip and
blending as any rectangle, so its shader computes only a color:
`zui_gpu.pipelines.material` wraps the application's GLSL function
`vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback)`, given the
pixel's place in the rectangle and its size in pixels, the fallback as a
working color and the parameters as `material_parameters[0]` and `[1]`,
at uniform range 1, and returning a working color with straight alpha. A
material's pipeline is made for each format in
`material_target.formats`, and one this device could not make is not an
error: `gpu.materialPipeline` is null for it, and the renderer draws its
batch's rectangle, the fallback, with the drawing pipeline, counting it
in `zui_gpu.Diagnostics.lowered_materials`. An executor with no material
pipelines at all, as the CPU reference, builds with
`zui_draw.Device.materials` false, and the scene builder lowers every
material as before.

**Layers and shading** *(planned: `18-gpu:12-slang-proof` to
`18-gpu:14-application-shaders`, `17-draw:20-css-shadows` to
`17-draw:24-material-quads`)*. zui's shaders and an application's are
written in Slang and compiled offline to what each backend takes, naga
making the GLSL. An application's material then has a CPU version from
the same source, which the CPU reference draws; a backend is within 2
levels a channel of it, and noise a material marks is judged by its
strength, mean and spread instead of pixel by pixel. An element may be a
layer: its subtree drawn into a texture at a scale zui picks, blurred,
and composited with an opacity and a blend mode. A material may sample
what lies beneath it and draw above its element's children, and many
quads of one material are one instanced draw. Any primitive may add its
light, `plus_lighter`, without ending a batch.

**Lent upload memory** *(planned: `28-embed:07-cpu-producers`)*. A
backend that has it, Vulkan and Direct3D 12, makes a buffer the CPU
writes and the GPU reads, host-visible, coherent and cached, which stays
mapped until it is destroyed, and copies a texture from it in a pass; a
fence says when the GPU has read it. OpenGL and WebGL 2 have none, and
take pixels through `zuiWriteTexture`. It ships only if it is measured
faster on both.

**Content drawn elsewhere** (§16.9). OpenGL, OpenGL ES, Vulkan, Direct3D
12 and the recording backend share `.within_device`, and only where
`StartOptions.sharing` asks: a start that does not makes no queue,
context or fence for a producer, and `Capabilities.sharing` says what
was asked for and given. WebGL 2 shares nothing, and no backend shares
`.across_processes` yet. A backend that declares `zui_sharing` with
`.within_device` also declares
`zuiCreateFence(self, Fence) ResourceError!void`,
`zuiDestroyFence(self, Fence) void` and
`zuiFenceCompleted(self, Fence) u64`, the highest value the GPU has
reached; a `Pass` then `waits` for and `signals` `FenceValue`s, so a
producer on another thread draws into a `zui_gpu.TextureRing` and
signals each texture finished, and the renderer samples the newest
finished one without waiting. A value waited for is signalled by no pass
of the same execute, and each value of a fence is more than the last.
Since a backend is called on one thread at a time, a producer draws with
the API itself: `.within_device` also declares these, whose objects are
the API's own as integers, pointers or handles:

```zig
pub fn zuiNativeDevice(self: *VulkanBackend) zui_gpu.NativeDevice { ... }
pub fn zuiNativeTexture(self: *VulkanBackend, texture: zui_gpu.Texture) zui_gpu.NativeTexture { ... }
pub fn zuiNativeFence(self: *VulkanBackend, fence: zui_gpu.Fence) u64 { ... }   // 0 on OpenGL, whose producer makes a sync object for each frame
pub fn zuiProducerFinished(self: *VulkanBackend, signal: zui_gpu.FenceValue, producer_fence: u64) bool { ... } // never waits

pub const NativeDevice = union(enum) {
    direct3d12: struct { device: u64, queue: u64 },   // a direct queue of the producers' own
    vulkan: struct {
        get_instance_proc_addr: u64,
        instance: u64,
        physical_device: u64,
        device: u64,
        queue_family: u32,
        queue: u64,                                    // a second queue of the family, or zui's own
        queue_lock: ?QueueLock = null,                 // held around each submission where the family has one queue
    },
    egl: struct { get_proc_address: u64, display: u64, config: u64, context: u64, surface: u64 }, // a context in zui's share group, for one thread
    recording,
};
pub const QueueLock = struct {
    context: *anyopaque,
    lock: *const fn (context: *anyopaque) void,
    unlock: *const fn (context: *anyopaque) void,
};
pub const NativeTexture = struct { texture: u64 };     // an ID3D12Resource, a VkImage or an OpenGL name
```

`zuiNativeFence` is an `ID3D12Fence` or a timeline `VkSemaphore`.
`zuiProducerFinished` says whether a producer's work for a fence's value
is done, given what the producer signalled it with: OpenGL asks that
sync object and deletes it once it has passed; every other API asks the
fence. A texture of the ring is made with `.sampled` and `.drawn_into`,
which no pass targets. Metal's backend, when built, adds its device,
textures and `MTLSharedEvent`s. The renderer signals a fence of its own
in each frame's last pass, by which a ring knows when a texture it lent
a frame is free again: `TextureRing.acquire` never hands the producer a
texture a frame in flight still samples, and returns null when every one
is held. With `.across_processes`, which needs `.within_device`, it also
declares `zuiExport(self, Shareable) ShareError!SharedHandle` and
`zuiImport(self, Shareable, SharedHandle) ShareError!void`, a
`Shareable` being a texture with its description or a fence, and a
`SharedHandle` a Windows `HANDLE` (DXGI's shared handles and shared
fences), a file descriptor with a dma-buf's modifier, stride and offset
or a sync file (Vulkan's external memory and semaphores, and OpenGL's
`EXT_memory_object` and `EXT_semaphore`), or an `IOSurface` and a Mach
port (Metal); and `Capabilities.adapter`, 16 bytes naming the adapter (a
LUID on Direct3D 12, Vulkan's `deviceUUID`, OpenGL's
`GL_DEVICE_UUID_EXT`, Metal's `registryID`), which two processes compare
before they share. Without `zui_sharing` none of these is declared. For
a stream's layer, `zuiCreateSwapchain` takes a surface whose `child` is
set (§16.4): a swapchain for composition bound to the host's visual on
Direct3D 12, a subsurface's `wl_surface` on Vulkan and EGL, a sublayer
on Metal. A stream's hole is drawn by the drawing pipeline made a second
time with `replace` blending (§13.6.5).

**Each API's model,** side by side, so that none is bent to fit:

| The contract | Direct3D 12 | Vulkan | Metal | WebGPU | OpenGL 3.3, OpenGL ES 3, WebGL 2 |
|---|---|---|---|---|---|
| `zuiStart` | a DXGI factory and adapter, a device and a direct queue | an instance, a physical device, a device and a graphics queue, loaded at run time | the system's device and a command queue | the device the page was given | an EGL display and context, or the canvas's context |
| a texture | a committed resource and its views | an image, its memory and its view | a texture | a texture | a texture, and a framebuffer to draw into it |
| a buffer | a resource in the upload heap | a buffer and host-visible memory | a buffer | a buffer | a buffer object |
| the fixed list of pipelines | one root signature; a pipeline state for each | one pipeline layout; a pipeline for each | a render pipeline state for each | one bind group layout; a render pipeline for each | a program for each, with one vertex array |
| a pass | a command list's render targets, with resource barriers between passes | a render pass, with image barriers between passes | a render command encoder | a render pass encoder | a framebuffer bound and cleared |
| a draw's textures and uniforms | a descriptor table and root constant buffer views | a descriptor set, or push descriptors | argument indices | a bind group | texture units and uniform blocks |
| `scissor` | `RSSetScissorRects` | `vkCmdSetScissor` | `setScissorRect` | `setScissorRect` | `glScissor` |
| a swapchain | a flip-model swapchain, for a window or composition | a swapchain for a surface | a `CAMetalLayer`'s drawables | the canvas's configured context | an EGL window surface, or the canvas |
| read-back | a copy into the readback heap, and a fence waited on | a copy into host-visible memory, and a fence waited on | a blit into a shared buffer, and `waitUntilCompleted` | a copy into a mappable buffer, waited on only outside a page | `glReadPixels` |
| a lost device | `DXGI_ERROR_DEVICE_REMOVED` | `VK_ERROR_DEVICE_LOST` | a command buffer's `DeviceRemoved` error | `device.lost` | a lost context, and `webglcontextlost` |
| a fence | a fence, shared by handle | a timeline semaphore, exported as a sync file or a handle | a shared event | none: the queue's order | a sync object, and `EXT_semaphore` |
| a shared texture | a shared handle | external memory, a dma-buf on Linux | an `IOSurface` | none | `EXT_memory_object` |

Direct3D 12 is the Windows backend (`18-gpu:03-direct3d`).
`zui_gpu.Recording` is a backend with no GPU: it records each call,
keeps textures, buffers and swapchain images in memory reserved at
start, answers read-back from what was written and cleared (it
rasterizes nothing), and can be made to fail at start, to refuse a
pipeline by name or to lose its device. It passes
`zui_gpu.expectGpuConforms`, the contract's conformance suite, which
every backend runs.

The messages: `"zui: a GPU backend must be a struct type, got u8"`;
`"zui: checkGpu takes the GPU contract's vocabulary, zui_gpu, as its second argument, got u8"`;
`` "zui: VulkanBackend does not implement zui.Gpu: missing `zuiStart`" ``;
`"zui: VulkanBackend.zuiStart must be fn (*VulkanBackend, std.mem.Allocator, *const zui_gpu.StartOptions) zui_gpu.StartError!void, found fn (*VulkanBackend) void"`,
and so for every function;
`"zui: VulkanBackend.zui_api must be a zui_gpu.Api, found @EnumLiteral()"`;
`"zui: VulkanBackend.zui_surfaces names no surface kind, so it can make no swapchain"`;
`` "zui: VulkanBackend declares unknown `zuiExecuet`" ``;
`` "zui: VulkanBackend.zui_sharing includes .within_device but VulkanBackend does not declare `zuiCreateFence`, which must be fn (*VulkanBackend, zui_gpu.Fence) zui_gpu.ResourceError!void" ``,
and so for each call `.within_device` and `.across_processes` need;
`"zui: VulkanBackend.zui_sharing includes .across_processes but not .within_device, whose fences it shares"`;
`` "zui: VulkanBackend declares `zuiCreateFence`, but its zui_sharing does not include .within_device" ``,
and so for each.

### 16.9 Content streams

A **content stream** is pixels another thread, another process or
another GPU queue draws on its own schedule, which an element of zui's
layout shows, as a game's minimap drawn at 20 frames a second beside a
HUD drawn at the display's rate. zui never waits for the producer and
the producer never waits for zui: each frame shows the newest frame the
producer has finished, or the system's compositor combines the
producer's surface with zui's. Streams of a producer in this process are
shown, on the CPU and the GPU renderers; a producer in another process
(`28-embed:03-across-processes`) and a layer the system composites
(`28-embed:04-compositor-layers`) are planned. The application makes a
stream with its renderer, or with `zui_app`'s `Start(App).streams`
(§19.5), declares the element that shows it each frame, and reads each
frame's placement of it, which the producer draws by.

#### 16.9.1 The stream

```zig
pub const StreamId = enum(u32) { _ };   // given by the renderer that made it; never given twice in a run

pub const StreamOptions = struct {
    producer: StreamProducerKind,       // gpu, cpu, other_process_gpu or other_process_cpu
    max_pixel_size: [2]u32,             // the largest frame it draws, which its textures are made for
    ring: u8 = 4,                       // frames kept: one shown, the rest finished or being drawn; 2 to 16, and 3 more than a GPU producer keeps queued
    layer: StreamLayer = .none,         // none, below or above: asks for a layer the system composites (§16.9.6)
    opaque_pixels: bool = false,        // every pixel it draws has alpha 1; a layer below needs it
    format: OutputFormat = .sdr,
    waker: ?Waker = null,               // the host's: a finished frame wakes it, so an idle UI shows it
    storage: bool = false,              // a compute kernel writes its frames (§16.10.7)
    sync: StreamSync = .newest_finished, // or .this_frame: each frame shows its own result, waited for on the GPU
};
pub const StreamProducerKind = enum { gpu, cpu, other_process_gpu, other_process_cpu };
pub const StreamLayer = enum { none, below, above };

/// What the element declares: the stream, and the layer it may be here.
pub const StreamHandle = struct { id: StreamId, layer: StreamLayer };
pub const StreamError = error{ TooManyStreams, RingOutOfRange, TooLarge, Unsupported, OutOfMemory, DeviceLost };

const minimap = try renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = .{ 512, 512 }, .layer = .below, .opaque_pixels = true, .waker = host.zuiWaker() });
```

- **Made with the renderer.** A stream is the renderer's: it makes the
  stream's ring of textures, or of pixel buffers, on its device, and
  names it by a `StreamId`. `zuiMakeStream` is called on the thread that
  submits, as `zuiAttachSurface` is, before the first frame that
  declares the stream; `zuiDestroyStream` after the last frame that did
  is released. The renderer reserves its streams' memory when it starts,
  so making one allocates nothing: past the streams it holds,
  `error.TooManyStreams`; a `max_pixel_size` past what its device makes,
  `error.TooLarge`; a ring under 2 or over 16, `error.RingOutOfRange`; a
  producer this renderer has no path for, `error.Unsupported`.
  *(Planned: `28-embed:07-cpu-producers`)* A stream of pixels takes its
  own memory when it is made, all of it or `error.OutOfMemory`, and a
  program that makes none holds none (§16.9.4).
- **The handle says what the element may be.** `StreamHandle.layer` is
  the layer asked for, or `.none` when this stream cannot be one here:
  the renderer has no `.layer` path, a layer below was asked of a stream
  that is not `opaque_pixels`, or the producer is in another process on
  a platform that shares no surface between processes (§16.9.6).
- **A stream's texture path is chosen when it is made,** since the
  producer must know where it draws: the first of §16.9.6's texture
  paths that the producer's kind and the device allow. The renderer
  reports it (§16.9.6). Whether a stream is a layer is chosen again in
  every frame, by its element.
- **Waking.** A finished frame wakes `waker` at most once between two
  frames zui draws with the stream in them, so a producer faster than
  the display costs zui no more frames than the display shows, and an
  idle UI still shows the producer's frames. A frame that finds a newer
  texture still being drawn by the GPU, or every texture of a ring held,
  wakes it again, so zui draws at the display's rate until that texture
  is done; so does, once, a copy refused for lack of staging. A stream
  that is a layer does not wake it: the compositor shows the producer's
  frames itself.

#### 16.9.2 The element

```zig
pub fn stream(self: *Self, stream: Stream, element: Element) void   // Config.stream_paths not empty

pub const Stream = struct {
    handle: StreamHandle,
    natural_size: ?[2]f32 = null,       // layout units: a `fit` element takes this size
    corner_radius: CornerRadius = .{},
    corner_shape: CornerShape = .round,
    stands_for: ?ColorRange = null,     // the darkest and lightest color it shows, for the audit
};

ui.stream(.{ .handle = minimap, .natural_size = .{ 192, 192 } }, .{ .id = .of("minimap"), .interactive = true });
```

- **An element content of its own,** beside text, an image and a custom
  payload (§5.1), sized as an image is (§10.1). It exists only when
  `Config.stream_paths` names a path, which `contextConfig` copies from
  the renderer's `zui_stream_paths`: a context whose renderer shows no
  stream has no `stream` and no `stream` command, so a renderer that has
  none is checked, by its exhaustive `switch`, to draw none.
- **The command.** A `stream` command (§13.1) carries the stream's id,
  its corners and the path this frame takes, `texture`, `layer_below` or
  `layer_above`, the same as its placement's, with why it is not a
  layer, the part of its bounds inside every clip and how far the
  transforms around it stretch it:
  `zui.streamPlacementOf(command, params)` makes its placement (§16.9.3)
  of these alone, or null for a second element's. The scene builder
  makes of it an image primitive whose texture names the stream, which
  the renderer binds to the newest finished frame when it draws; a hole
  for a layer below; or nothing for a layer above (§13.6.2).
- **Declaring never waits.** The element names the stream and nothing of
  its frames, so declaration, layout and emission are the same whatever
  the producer is doing, and a replay of the frame draws the same
  commands. Until the producer finishes its first frame, the element
  shows what is beneath it.
- **An exit animation draws no stream.** Once its element is no longer
  declared a stream may be destroyed, so a leaving element's copy
  (§19.9) is drawn without it.
- **One element shows a stream.** A second element declaring the same
  stream in one frame is drawn from its textures, never as a layer, and
  has no placement: its producer draws at the first's size.
- **A limit.** A frame places at most `Limits.max_streams` streams; an
  element past them draws nothing and is reported on that limit (§17.2).
- **The audit cannot see its pixels.** `stands_for` is the darkest and
  the lightest color the stream shows, `.only(color)` for one; text over
  the stream is measured against each, as §18.8 says. A stream that
  declares none is unknown paint, as an image is.

#### 16.9.3 The placement report

```zig
pub const StreamPlacement = struct {
    stream: StreamId,
    element: u64,                   // the declaring element's id hash
    bounds: PixelRect,              // the element's box in the surface's pixels, snapped, without its transforms
    clip: PixelRect,                // the part of bounds shown, inside every clip around it; empty when none is
    scale: f32,                     // the frame's scale × zoom, times the largest axis scale of the transforms around it
    pixel_size: [2]u32,             // what fills bounds pixel for pixel: its size times the transforms' scale, rounded up
    path: StreamPlacementPath,      // texture, layer_below or layer_above
    not_layer: StreamNotLayer = .none,   // why this frame's is not a layer; none when it is one
};
pub const PixelRect = struct { origin: [2]i32 = .{ 0, 0 }, size: [2]u32 = .{ 0, 0 } };
pub const StreamPlacementPath = enum { texture, layer_below, layer_above };
pub const StreamNotLayer = enum { none, not_asked, no_layer_free, corners, transformed, effect, covered, in_popup, second_element };
```

- **Every frame reports every stream it shows,** in paint order, as
  `Frame.requests().streams` (§7.3): plain data, so it relays, replays
  and goes over the wire with the frame (§19.6). A stream no element
  showed has no placement, and its producer may stop drawing.
- **The producer reads it,** through `StreamProducer.placement()`
  (§16.9.4), which the renderer publishes when it submits the frame. A
  producer that draws at `pixel_size` before each frame is drawn at the
  size its element had when the frame was declared, one frame late at
  worst: a resize shows the producer's last frame scaled into the new
  bounds until the producer finishes one at the new size.
- **A frame smaller than its placement is drawn stretched to it.** The
  element shows the part the producer drew, from the top-left, over its
  whole box, whatever size the frame was finished at, so a producer may
  draw below `pixel_size`, such as at one pixel to a layout unit on a
  denser display, to afford its per-pixel work.
- **The host places a layer with it** (§16.3): `bounds` is where the
  layer goes, `clip` what of it shows, and both move in the commit of
  the frame they came from, so a layer follows its element through a
  scroll and a resize with no frame between them.
- **The core decides the layer.** A placement is a layer only when its
  handle asks for one, the environment has a layer of that kind free
  (`Environment.stream_layers`, §7.2), counted in paint order, and the
  element keeps everything a layer can: its clips are rectangles in
  pixels, which a layer is cropped to, and it has no rounded corner, no
  transform on it or around it, no effect around it or over it, no
  command painted after it over its clip when the layer is above, and it
  is not in a popup that is a surface of its own. Otherwise the
  placement's path is `texture`, and `not_layer` says the first of these
  that failed. Finding what is painted over a layer above costs one pass
  over the commands after it, made only for a stream that asks for one.

#### 16.9.4 The producer's side

```zig
/// Given by the renderer for a producer in this process; used on one thread of the producer's.
pub const StreamProducer = struct {
    context: *anyopaque,
    calls: *const Calls,                                       // the renderer's, one for each function below
    pub const none: StreamProducer                             // of a stream destroyed or never made: no placement and no frame
    pub fn placement(self: StreamProducer) ?StreamPlacement   // the newest frame's; null when it placed none
    pub fn acquire(self: StreamProducer) ?StreamFrame          // where to draw next; null when every frame of the ring is held
    pub fn finish(self: StreamProducer, frame: StreamFrame, drawn: [2]u32) void   // the pixels from the top-left it drew
    pub fn close(self: StreamProducer) void                    // the element keeps the last frame finished
};
pub const StreamFrame = union(enum) {
    pixels: struct { bytes: []u8, stride: u32 },       // cpu: rows from the top, sRGB, straight alpha
    texture: NativeStreamTexture,                      // gpu: the API's texture, and the fence and value its last pass signals
    layer: Surface,                                    // gpu or cpu, as a layer: the child surface the host placed, to present to
};
/// The API's own objects, as integers: a pointer, a Vulkan handle or an OpenGL name.
pub const NativeStreamTexture = struct { texture: u64, fence: u64, value: u64 };

/// What a producer in another process is sent: the shared region, the fence, then each texture of the ring.
pub const StreamExport = struct {
    handles: [18]OsHandle,
    count: u8,
    pub fn slice(self: *const StreamExport) []const OsHandle
};
pub const OsHandle = union(enum) { fd: i32, windows: usize };   // a file descriptor, or a Windows HANDLE
```

- **The ring.** A stream's frames are a ring of `ring` textures, or
  pixel buffers, with a fence. `acquire` hands the producer the oldest
  frame that is not the newest finished and that no frame zui is drawing
  still samples; `finish` marks it finished, for pixels at once and for
  a texture when its fence passes. The renderer samples the newest
  finished frame when it draws, and holds it until the frame that
  sampled it is done. No side waits: when every frame of the ring is
  held, `acquire` returns null and the producer skips a frame or waits
  on its own side, which the report counts. `zui.StreamRing` is that
  order, by index and without a lock, for pixels and textures alike.

- **A producer on the GPU** draws with the graphics API itself, on the
  device and a queue the renderer's backend gives it (§16.8), into the
  texture `acquire` names, and signals its fence at the value given in
  its last submission. It submits in the order it acquired, and finishes
  its GPU work before its stream is destroyed or the renderer stops. It
  needs no type of zui's beyond these and the device's.

- **What a GPU producer leaves in its texture** is what pixels are:
  sRGB-encoded values in `rgba8_unorm`, straight alpha, the top row at
  texel row 0, so on OpenGL the top row is drawn at y = 0. Each API's
  state on both sides of the hand-over:

  | API | The texture, when acquired and when finished | What marks it finished |
  |---|---|---|
  | Vulkan | `SHADER_READ_ONLY_OPTIMAL` | the timeline semaphore `frame.texture.fence`, signalled at `value` |
  | Direct3D 12 | `COMMON` | the `ID3D12Fence` `fence`, signalled at `value` |
  | OpenGL, OpenGL ES | no state | a sync object the producer makes after its last draw, flushes, and puts in `fence` before `finish`; one that `acquire` hands back there, not 0, was never used, and the producer deletes it |

- **A frame smaller than its texture, scaled up,** blends half a texel
  at its right and bottom edges with the texels beyond what was drawn.
  For pixels the renderer copies the edge texels outward; a GPU producer
  that draws less than `max_pixel_size` draws one row and one column
  more than it passes to `finish`.

- **A producer on the CPU** writes pixels, which the renderer copies
  into a texture when it next draws, once for each finished frame.

- **Pictures a program computes itself** *(planned:
  `28-embed:07-cpu-producers`)*. A program that already has its pixels
  hands them over with `write`, and one that paints uses `acquire` and
  `finish`, both over the stream's one ring:

  ```zig
  // StreamOptions
  pixels: PixelLayout = .rgba8,           // or .bgra8, .planar_rgb8, .nv12, .i420: 8 bits a channel
  producer_waker: ?Waker = null,          // wakes the producer: shown again, a new size, or a refused frame now free
  // StreamPlacement
  shown_at: Instant,                      // when the frame is expected on screen
  // StreamFrame.pixels
  age: u8,                                // how many pictures ago the slot was painted, 0 for unknown contents
  // StreamProducer
  pub fn write(self: StreamProducer, picture: Picture) bool   // false when every slot is held: nothing was taken
  pub fn ended(self: StreamProducer) bool

  pub const Picture = struct {
      size: [2]u32,
      planes: []const Plane,
      changed: []const PixelRect = &.{},  // none named: all of it
  };
  pub const Plane = struct { bytes: []const u8, stride: u32 };
  ```

  - **`write` copies during the call,** on the program's thread, so the
    program's arrays are its own again when it returns. zui never keeps
    a pointer to a program's memory.
  - **`acquire` lends memory the GPU reads itself** where the backend
    has it, cached, on Vulkan and Direct3D 12, so the thread that
    submits copies nothing; a slot is free again when the GPU's fence
    has passed the last frame that read it. Elsewhere zui copies the
    pixels as it does today.
  - **A stream's memory lives as long as the stream.** It is taken when
    the stream is made, with the staging its copies need, or the call
    fails. It is freed by the thread that submits, at the start of a
    frame, once the stream has ended, no slot is lent and the GPU has
    passed the last frame that read it. Ending a stream asks for frames
    until then, so an idle UI frees it too. A handle kept past its
    stream gets null and `ended`.
  - **The threads are the program's.** zui gives a producer the frame's
    time and a waker, and neither threads nor an `Io`. State reaches it
    from the UI through a `zui_async.Latest` in the other direction
    (§19.1).
  - **Only the newest picture is shown.** Pictures that must each be
    shown, in order, are no picture stream.

- **A producer in another process** is handed the stream by the
  application: `zuiExportStream` gives the handles of its ring, its
  fence and a shared region holding the ring's state and the newest
  placement, which the application sends over a connection of its own (a
  Unix socket's `SCM_RIGHTS`, `DuplicateHandle` on Windows). A small
  library the producer links opens them and gives it the same
  `placement`, `acquire`, `finish` and `close`. Where the producer's
  adapter is not the renderer's, it draws into pixels in the shared
  region instead, reported. A producer process that exits or closes the
  connection is reported lost; the element keeps its last frame.

- **A stalled producer** costs nothing: the element shows its last
  finished frame for as long as the producer takes, and the UI's frames
  are drawn as if it had none.

- **On a layer,** `acquire` gives the child surface the host placed
  (§16.4), and the producer presents to it with its own API and its own
  frame clock, at its own rate. In a frame whose placement is not a
  layer, `acquire` gives a frame of the ring again; the element shows
  nothing of the stream until one is finished, so a stream that may stop
  being a layer draws into its ring whenever its placement says
  `texture`.

#### 16.9.5 Input

The element takes input as any element does: it is hovered, pressed,
focused and hit-tested by its region, and a layer over it takes no input
of its own (an empty input region, a visual or an element that takes no
pointer), so the window receives every event. What the producer should
see is the application's to pass on, by a channel of its own:

```zig
pub fn streamInput(self: *const Self, id: Id) StreamInput   // Config.stream_paths not empty

var events = ui.streamInput(.of("minimap"));
while (events.next()) |event| game.minimap_input.push(event);
```

`StreamInput` iterates this frame's pointer events over the element or
pressed on it, and its key and text events while it is focused, in
order, each pointer's position in layout units from the element's
top-left, through the transforms around it as hit testing inverts them
(§10.1); `pixelsPerUnit()` takes it into the placement's pixels. Without
an id, or for an element that is not interactive, it yields nothing.

#### 16.9.6 The paths

A renderer tries the paths for an element in this order, and takes the
first that holds:

| Path | Taken when | How it is composited | What applies to it |
|---|---|---|---|
| `layer` | the handle asks for one, the element keeps it (§16.9.3), and the host has one free | the producer presents to a child surface the host places in the window (§16.4); below zui's surface, zui clears a hole through its own pixels; above, it covers them | its clip, as a crop; no corner, transform or effect; a layer below shows through what zui draws over it, and only an opaque stream is one |
| `texture_on_device` | a producer on the GPU, on a device whose backend shares `.within_device` | the renderer samples the newest finished texture of the ring | everything an image takes: clips, corners, transforms, effects |
| `texture_across_processes` | a producer in another process on the same adapter, on a backend that shares `.across_processes` | as above, the ring and its fence imported by handle | as above |
| `pixels_copied` | a producer on the CPU, in this process or another, or on another adapter | the renderer copies the newest finished pixels into a texture of its own, then as above | as above |

```zig
pub const StreamPath = enum { layer, texture_on_device, texture_across_processes, pixels_copied };
pub const StreamPaths = std.EnumSet(StreamPath);
pub const StreamReport = struct {
    path: StreamPath,                   // its texture path, chosen when it was made
    reason: StreamPathReason,           // why not an earlier texture path
    frames_finished: u64 = 0,
    acquires_refused: u32 = 0,          // times every frame of its ring was held
    producer_lost: bool = false,
    late: u32 = 0,                      // with .this_frame: frames shown with an earlier result (§16.10.7)
};
pub const StreamPathReason = enum { first, cpu_producer, device_shares_nothing, device_shares_within_only, other_adapter };
```

- **What is taken, and why,** is reported each frame. A placement says
  whether its stream is a layer this frame and, if it asked for one and
  is not, why (`StreamNotLayer`). `zuiStreamReport` says the texture
  path it was made on and why not an earlier one, and how its producer
  is doing. `zui_draw.Diagnostics.streams` lists, for each stream the
  frame drew, its path and both reasons, as it lists each lowering
  (§13.6.2), and `zui_app` logs each stream's path once when it changes.
- **Where each is.** A layer is a Wayland subsurface, a
  DirectComposition visual, a sublayer of a `CAMetalLayer`'s, an Android
  `SurfaceControl` child, an element over the canvas in a browser (a
  second canvas, a video, or a canvas a worker draws through
  `OffscreenCanvas`), and on X11 a child window, above only. A layer
  from another process is possible only on Windows, where
  DirectComposition shares a surface by handle
  (`DCompositionCreateSurfaceHandle`). Shared textures follow §16.8's
  table: a texture on the device everywhere but WebGL 2 and WebGPU, and
  across processes on Direct3D 12, Vulkan, OpenGL with
  `EXT_memory_object` and Metal. Pixels copied work everywhere a
  renderer draws pixels: in a browser from a worker's `ArrayBuffer`, a
  `SharedArrayBuffer` or an `ImageBitmap`.
- **The terminal and the wire** show no stream: their renderers declare
  no `zui_stream_paths`.

#### 16.9.7 What each contract provides

**The renderer.** A renderer that shows streams declares the paths it
can take and the calls that serve them, each on the thread that submits
but for the producer's own calls:

```zig
pub const zui_stream_paths: zui.StreamPaths = .initMany(&.{ .layer, .texture_on_device, .pixels_copied }); // optional: none by default

pub fn zuiMakeStream(self: *GpuRenderer, options: zui.StreamOptions) zui.StreamError!zui.StreamHandle { ... }
pub fn zuiDestroyStream(self: *GpuRenderer, stream: zui.StreamId) void { ... }
pub fn zuiStreamProducer(self: *GpuRenderer, stream: zui.StreamId) zui.StreamProducer { ... }
pub fn zuiExportStream(self: *GpuRenderer, stream: zui.StreamId) zui.StreamError!zui.StreamExport { ... }
pub fn zuiStreamReport(self: *const GpuRenderer, stream: zui.StreamId) zui.StreamReport { ... }
pub fn zuiStreamSurface(self: *GpuRenderer, stream: zui.StreamId, surface: ?zui.Surface) void { ... } // with .layer
```

`zuiSubmit` publishes each placement of the frame to its stream's
producer before it draws, binds each stream's newest finished frame
where the scene names it, holds that frame until the GPU is done with
it, and copies pixels where the path is `pixels_copied`. A stream that
is a layer below is drawn as a hole: one rectangle, transparent, over
the element's clip, drawn with `replace` blending, so the window's
pixels there are cleared and the compositor shows the layer through
them. `zuiStreamSurface` gives the renderer the child surface a host
placed for a stream, or null when the host took it away, which the
producer's next `acquire` hands on. The CPU renderer, executing the
reference, takes `pixels_copied` and draws a layer's hole; the GPU
renderer takes `pixels_copied` and, as its `Options.streams` asks,
`texture_on_device` (`on_device` above 0, on a backend that shares) and
a layer's hole (`layers_below`), so a program that shows no such stream
makes no queue, context or pipeline for one; its `nativeDevice()` is
what a `.gpu` producer draws with. When its device is lost and made
again, a stream of pixels goes on, and one on the device is closed and
reported `producer_lost`, to be destroyed and made again. Its producer
stops before the device is made again. `zui_app` calls
`zuiStreamSurface` with each layer `zuiApply` placed or removed, before
the frame that shows it is submitted.

**The GPU contract** (§16.8), for each path:

- `texture_on_device`: `.within_device`, its fences and a pass's `waits`
  and `signals`; textures made with `.sampled` and `.drawn_into` for the
  ring; and, for a producer on another thread, `zuiNativeDevice`,
  `zuiNativeTexture`, `zuiNativeFence` and `zuiProducerFinished`
  (§16.8). The renderer signals a fence of its own in each frame's last
  pass, by which the ring knows when a frame it held is done.
- `texture_across_processes`: `.across_processes`, its `zuiExport` and
  `zuiImport`, and `Capabilities.adapter`, the adapter's identity (a
  LUID on Direct3D 12, Vulkan's `deviceUUID`, OpenGL's
  `GL_DEVICE_UUID_EXT`, Metal's `registryID`), which the two processes
  compare before they share.
- `pixels_copied`: `zuiWriteTexture`, with `staging_bytes` to hold one
  finished frame of each stream that copies; a stream whose frame could
  never fit beside a scene's own uploads is `error.TooLarge` when made;
  a copy that does not fit leaves the element on its last frame and is
  counted, never drawn in part. *(Planned: `28-embed:07-cpu-producers`)*
  `staging_bytes` bounds the scene's uploads alone, a stream bringing
  its own memory, and a backend with upload memory the CPU reads fast
  lends it to the stream (§16.8).
- `layer`: a swapchain for a surface whose `child` is set (§16.4): a
  swapchain for composition on Direct3D, bound to the visual the host
  made; a Wayland subsurface's `wl_surface` on Vulkan and EGL; a
  sublayer on Metal. The producer may make it on its own device. The
  hole needs the drawing pipeline made a second time with `replace`
  blending, and a window surface that keeps alpha.

**The present contract** (§16.3, §16.4), for each path:

- `layer`: a host declares the layers it can place,
  `zui_capabilities.stream_layers`, reports those free now as
  `Environment.stream_layers`, and declares
  `zuiStreamSurface(window, stream) ?zui.Surface`. `zuiApply` makes a
  child surface for each placement that is a layer in the first frame
  that has it, and removes it in the first that has none. The commit
  `zuiPresenting` prepares carries each layer's position, size and crop
  from the same frame as the window's pixels, so the two move together;
  the producer's frames reach the screen by the layer's own commits, at
  its rate. On Wayland the subsurface is desynchronized for the
  producer's commits and synchronized for a frame that moves it, the two
  committed under one lock held only for the commit; elsewhere the
  platform's own transaction holds both. A host that offers layers below
  opens its windows' surfaces `transparent` (§16.4), since a swapchain's
  alpha is fixed when it is made. A layer has no frame clock of the
  host's: its producer paces by its own surface.
- The texture paths need nothing of the present contract: what they show
  is in zui's own frame, committed as any other.

#### 16.9.8 Compile errors

Each is pinned by a compile-error test:

- `"zui: stream() needs Config.stream_paths set to the paths your renderer shows a stream by"`;
- `"zui: streamInput() needs Config.stream_paths set to the paths your renderer shows a stream by"`;
- `"zui: stream_paths includes .layer but no texture path, which a stream takes when its element cannot be a layer"`;
- `"zui: stream_paths includes .texture_across_processes but not .texture_on_device, whose ring and fences it shares"`;
- the renderer's own, from `checkRenderer`, on its `zui_stream_paths`:
  `"zui: GpuRenderer.zui_stream_paths includes .layer but no texture path, which a stream takes when its element cannot be a layer"`,
  and so for the rule before it;
- `` "zui: GpuRenderer.zui_stream_paths is not empty but GpuRenderer does not declare `zuiMakeStream`, which must be fn (*GpuRenderer, zui.StreamOptions) zui.StreamError!zui.StreamHandle" ``,
  and so for `zuiDestroyStream`, `zuiStreamProducer`, `zuiExportStream`
  and `zuiStreamReport`;
- `` "zui: GpuRenderer.zui_stream_paths includes .layer but GpuRenderer does not declare `zuiStreamSurface`, which must be fn (*GpuRenderer, zui.StreamId, ?zui.Surface) void" ``;
- `` "zui: GpuRenderer declares `zuiMakeStream`, but its zui_stream_paths is empty" ``,
  and so for each of the calls above;
- `"zui: GpuRenderer.zuiMakeStream must be fn (*GpuRenderer, zui.StreamOptions) zui.StreamError!zui.StreamHandle, found fn (*GpuRenderer) void"`,
  and so for each;
- `` "zui: Win32Host.zui_capabilities.stream_layers is not zero but Win32Host does not declare `zuiStreamSurface`, which must be fn (*Win32Host, zui.WindowId, zui.StreamId) ?zui.Surface" ``;
- `` "zui: Win32Host declares `zuiStreamSurface`, but its zui_capabilities.stream_layers is zero" ``;
- for the GPU contract, `.within_device` adds `zuiNativeDevice`,
  `zuiNativeTexture`, `zuiNativeFence` and `zuiProducerFinished` to the
  calls it requires, each with §16.8's messages.

### 16.10 Sharing the GPU *(planned: stage 31)*

*The Direct3D 12 and Vulkan backends draw on a program's device today;
ARCHITECTURE.md §7 lists what of this section is not built.*

A program may do heavy work of its own on the GPU zui draws with: a
game's renderer, its simulations, or an image or video tool's filters.
zui is then one tenant of the device among several. It may draw on a
device the program made, it submits only to its own queue and waits only
on its own work, it says how much memory it holds and how long its work
took, it gives the program each frame's budget, it can record its passes
into the program's frame instead of presenting one of its own, and it
shows what a compute kernel wrote with no copy. Each of these is
declared by the backend that does it and asked for by the program, so a
program that asks for none pays for none.

A backend declares what it does as a tenant:

```zig
const VulkanBackend = struct {
    pub const zui_api: zui_gpu.Api = .vulkan;
    pub const zui_tenancy: zui_gpu.TenancyKinds = .initMany(&.{ .adopt, .timing, .record_into, .compute_streams }); // optional
    // ...
};
pub const Tenancy = enum { adopt, timing, record_into, compute_streams };
pub const TenancyKinds = std.EnumSet(Tenancy);
```

Without `zui_tenancy`, a backend does none of them, and the calls each
needs are not declared. Direct3D 12 and Vulkan declare `.adopt`, and
will declare the other three (`31-compute:03-gpu-timing` to
`31-compute:06-compute-streams`); OpenGL will declare `.timing` alone;
the other backends declare none.

#### 16.10.1 A device the program made

```zig
/// A device the program made, for zui to draw on. The API's objects are integers, as in NativeStreamTexture.
pub const AdoptedDevice = union(enum) {
    direct3d12: struct {
        device: u64,                       // an ID3D12Device; zui makes a direct queue of its own on it
    },
    vulkan: struct {
        get_instance_proc_addr: u64,       // the program's vkGetInstanceProcAddr, so zui calls the same loader
        instance: u64,
        physical_device: u64,
        device: u64,
        api_version: u32,                  // the version the instance and device were made for
        queue_family: u32,                 // a family with graphics and, for a window, present
        queue_index: u32,                  // the queue zui submits to; the program submits to it only under queue_lock
        queue_lock: ?QueueLock = null,     // given when the program must share zui's queue: its family has one
        extensions: []const [*:0]const u8, // the device's enabled extensions
        features: u64,                     // the VkPhysicalDeviceFeatures2 chain it was made with
    },
};
pub const QueueLock = struct {
    context: *anyopaque,
    lock: *const fn (context: *anyopaque) void,
    unlock: *const fn (context: *anyopaque) void,
};
/// The adapter a device runs on, as the API names it: a LUID on Direct3D 12, a deviceUUID on Vulkan.
pub const AdapterId = struct { bytes: [16]u8 };   // a LUID's eight bytes first, the rest zero
```

- **Asked for in `RendererSetup.device`** (§16.2) and passed to the
  backend as `zui_gpu.StartOptions.adopt`. `zui_app` asks the
  application for it through `zuiDevice` (§16.10.9).
- **Checked when it starts.** `zuiStart` on an adopted device checks
  that it has everything zui's own drawing needs: its API version, the
  extensions and features its pipelines use, and a queue that can
  present to `options.surface`. A device that lacks one fails with
  `FeatureMissing`, and `zui_gpu.Diagnostics.missing` names it as the
  API does (`"D3D_FEATURE_LEVEL_11_0"`, `"VK_KHR_swapchain"`,
  `"dynamicRendering"`), so the program can make its device with it. A
  Vulkan device whose queue cannot present to the surface fails with
  `CannotPresent`; Direct3D 12 presents from any adapter.
- **A backend reports beside its errors.** A backend with `.adopt`
  declares `zuiDeviceReport(self: *Backend) zui_gpu.DeviceReport`: what
  the device lacks, the capacity that did not fit the memory budget, and
  the memory held (§16.10.3). `Gpu` copies it into its `Diagnostics`
  after a start, failed or not, after each execute and after a call that
  ran out of memory.
- **The device stays the program's.** zui makes its own objects on it,
  and `zuiStop` destroys only those. A power preference is ignored on an
  adopted device; the program chose the adapter.
- **One queue is zui's.** On Direct3D 12, zui makes a direct queue of
  its own on the device, which costs nothing the program would notice.
  On Vulkan, the program reserves a queue for zui and submits to it only
  under `queue_lock`; when the family has only one queue, the program
  gives `queue_lock`, and zui takes it around each submission and each
  present. zui never submits to another queue.
- **A set of backends adopts by its API.** With `adopt`, `Gpu.start`
  tries only the backends whose `zui_api` is the union's case and whose
  `zui_tenancy` includes `.adopt`; each other is reported as an attempt
  that failed with `CannotAdopt`.
- **Which adapter drives a window.** A host may declare
  `zuiSurfaceAdapter(self, window: zui.WindowId) ?zui.AdapterId`, the
  adapter driving the display the window is on most, so a program makes
  its device there rather than paying a copy to present from another.
  `zui_app` gives it to `zuiDevice`. The Windows host asks DXGI, which
  is no graphics API. The Linux host declares none: Wayland and X11 name
  at most a DRM device, and only a Vulkan instance
  (`VK_EXT_physical_device_drm`) turns one into a `deviceUUID`, which a
  host that links no graphics API cannot ask.

`zui_gpu.StartError` gains `CannotAdopt` (no backend of the set adopts a
device of that API) and `CannotPresent`.

#### 16.10.2 Waiting only on its own work

On a device it shares, a wait for the whole device or a whole queue
would stall the program's work too. Every backend, adopted or not:

- **waits for no device or queue to empty** but in `zuiStop`: no
  `vkDeviceWaitIdle` or `vkQueueWaitIdle`, and on Direct3D 12 no
  signal-and-wait for a queue's last work outside `zuiStop`;
- **recreates a swapchain,** for a resize or a loss, waiting only for
  the fences of that swapchain's own frames;
- **frees and reuses** staging memory, textures, buffers and descriptors
  by its own fence values, never by a wait.

`zui_gpu.expectGpuConforms` checks it: a second queue of the same device
runs a job of a second's length while the backend resizes, presents,
frees textures and reads back. The check fails if the job has ended when
the backend has done all of it, since a call that waited for the other
queue returns only then, or if any call but `zuiReadTexture`, which
waits for zui's own executes, takes longer than a frame in every round,
one slow round being the machine's. The job is the test's, as only the
program that made the device has a second queue. `Recording` passes it
by recording every wait it makes, each on an execute of its own.

A driver may wait where zui does not. NVIDIA's on Windows empties every
queue of a Vulkan device when a mailbox or immediate swapchain is made
again, or presented to a window that is not shown, and does neither with
FIFO, so on an adopted device the Vulkan backend presents to a Win32
window with FIFO. NVIDIA's on X11 empties every queue of the process
when a swapchain is retired, by `vkCreateSwapchainKHR` given the old one
or by `vkDestroySwapchainKHR`, with FIFO and immediate alike and with
`VK_EXT_swapchain_maintenance1` too, so there a resize, and the
destruction of a swapchain, may take as long as the work the program has
submitted. Direct3D 12's software adapter, WARP, empties every queue of
the device when a swapchain that has presented is resized. So the check
of a second queue is left out for NVIDIA's driver on X11, and on
Direct3D 12 runs on hardware adapters alone.

#### 16.10.3 Priority and memory

```zig
pub const StartOptions = struct {
    // ... as §16.8
    adopt: ?zui.AdoptedDevice = null,       // §16.10.1
    queue_priority: QueuePriority = .high,
    memory_budget_bytes: ?u64 = null,       // the most device memory zui may reserve
    timing: bool = false,                   // §16.10.4
};
pub const QueuePriority = enum { normal, high };
```

- **zui's queue is made at high priority** where the API has one:
  `D3D12_COMMAND_QUEUE_PRIORITY_HIGH`, or `VK_EXT_global_priority`'s
  `HIGH` on Vulkan, on the queue zui makes or, adopted, as the program
  made it. A UI frame is small and late frames show, so the program's
  background work yields to it. A priority the system refuses is not an
  error: `Capabilities.queue_priority` says what was given, and `normal`
  for a queue the program made, whose priority Vulkan does not say.
- **zui's device memory is counted, and bounded by
  `memory_budget_bytes`.** `zuiStart` reserves the staging and read-back
  memory, which `Capabilities.device_memory_bytes` gives; textures and
  buffers take theirs when they are made, as their sizes are not known
  before. All of it is `Diagnostics.memory.held_bytes`, so a program can
  plan the rest of the device's memory around it. A start, a texture or
  a buffer that would pass the budget fails with `OutOfMemory`, and
  `Diagnostics.over_budget` names the capacity that did not fit
  (`.staging_bytes`, `.textures`, `.buffers` or `.swapchains`). The
  images of a window's swapchain are the system's, and not counted.
- **The system's budget is watched.** Where the API reports one
  (`QueryVideoMemoryInfo`, `VK_EXT_memory_budget`), zui reads it at most
  once a second, as frames are executed, into
  `Diagnostics.memory.system_budget_bytes`;
  `memory.exceedsSystemBudget()` says when it falls below what zui
  holds, and `zui_app` passes it on through its notify
  (`31-compute:08-adopted-loss`): what the program does about it is the
  program's.

`RendererPreferences` (§16.2) gains `queue_priority`,
`memory_budget_bytes` and `timing`, which a GPU renderer passes on and
other renderers ignore.

#### 16.10.4 zui's GPU time

A backend with `.timing` brackets each `zuiExecute`, and each
`zuiRecordInto`, with timestamp queries, and reports them once the GPU
has written them, a frame or two later, never waiting for one:

```zig
pub const ExecuteTiming = struct {
    execute: u64,              // the execute's number, counted from 0 at zuiStart
    begin: zui.Instant,        // on the program's monotonic clock
    end: zui.Instant,
};
pub fn zuiTimings(self: *Backend, into: []zui_gpu.ExecuteTiming) usize   // those resolved since the last call, oldest first
```

- **On the program's clock.** Each GPU's timestamps are put on the
  monotonic clock of the program's `Io` by the API's calibration,
  `ID3D12CommandQueue::GetClockCalibration` or
  `VK_EXT_calibrated_timestamps`, taken again each second, so zui's GPU
  time lies on one timeline with the program's CPU work, its own GPU
  work and `zui_profile`'s zones. OpenGL's `GL_TIMESTAMP` is put on it
  by one query against the clock each second.
- **Per frame, through the renderer.** A GPU renderer that times
  declares `zuiGpuTimes(self, into: []zui.GpuTime) usize`, each with the
  frame's number, from the executes of its submission: `zui_app` gives
  them to `zuiFrameBudget` (§16.10.5) and `zui_profile` records them as
  zones of a GPU track.
- **Off, it is nothing.** Without `timing` no query is made, and a
  backend without `.timing` declares no `zuiTimings`.

```zig
pub const GpuTime = struct { frame: u64, begin: Instant, end: Instant };
```

#### 16.10.5 Each frame's budget

A program that does work of its own on the CPU and the GPU plans it
around what zui leaves. `zui_app` gives it each frame's budget, after
the frame clock's wait and before `zuiDeclare`, through the optional
`zuiFrameBudget(app, budget)` (§19.5):

```zig
pub const FrameBudget = struct {
    frame: u64,                        // the number the frame about to be declared will have
    predicted_on_screen: ?zui.Instant, // the frame clock's
    refresh_ns: u64,                   // the frame clock's; 0 when unknown or variable
    refresh_range_ns: ?[2]u64,         // the shortest and longest interval, when the display's refresh is variable
    paced_below_display: bool,         // zui_app is pacing slower than the display could show
    gpu_deadline: ?zui.Instant,        // the latest the drawing GPU may finish and the frame still be shown when predicted
    ui_cpu_ns: u64,                    // the last frame's time from the record to the submission, on the UI and render threads
    ui_gpu: ?zui.GpuTime,              // the newest frame zui's GPU work was timed for, with timing on
};
```

- **`gpu_deadline`** is `predicted_on_screen` less the time the newest
  timed frame took from its GPU work's end to being shown, as the host's
  frame clock reported it (`FrameShown`); null until both are known.
- **`refresh_range_ns` and `paced_below_display`** tell a program
  whether time left in a frame can be filled or should be left idle: a
  display that waits for the next frame, or a cap below its rate, makes
  spare time free, and filling it costs power and nothing else.
- `zui.FrameClock` (§16.3) gains `refresh_range_ns`, which a host fills
  where the display's refresh is variable.

#### 16.10.6 Drawing into the program's frame

A game draws its world into an image of its own and shows it; its UI
should cost no second swapchain, submission or copy. A backend with
`.record_into` records a frame's passes into the program's command list,
drawing onto the program's image:

```zig
pub fn zuiRecordInto(
    self: *Backend,
    target: zui_gpu.ExternalTarget,
    commands: zui_gpu.ExternalCommands,
    passes: []const zui_gpu.Pass,
    done: zui_gpu.FenceValue,   // a fence of the program's, imported (§16.10.7), and the value it signals after this list
) zui_gpu.ExecuteError!void

pub const ExternalTarget = union(enum) {
    direct3d12: struct { resource: u64, state: u32, format: u32, size: [2]u32 },        // the D3D12_RESOURCE_STATES it is in
    vulkan: struct { image: u64, view: u64, layout: u32, format: u32, size: [2]u32 },   // the VkImageLayout it is in
};
pub const ExternalCommands = union(enum) {
    direct3d12: struct { list: u64 },     // an ID3D12GraphicsCommandList, recording, of a direct queue
    vulkan: struct { buffer: u64 },       // a VkCommandBuffer, recording, of a family with graphics
};
```

- **A pass targets it** as `.external`, a case of `Pass.target`, with
  `keep` to draw over what the program drew or `clear`. Intermediate
  textures, for a blur or an effect, stay zui's.
- **The image is left as it was found:** in the state or layout given,
  with every barrier zui needed recorded in the list and undone.
- **Its format** is an 8-bit unsigned normalized one or a 16-bit float,
  viewed without an sRGB conversion, since zui writes encoded values
  itself (§13.6); a view that converts, or another format, is refused
  with `error.Unsupported`.
- **The program submits and presents.** zui knows its resources are free
  once `done`'s fence passes its value; nothing of zui's waits for it.
  Recording into a list is the program's thread's, and zui's backend is
  called on it as on any (`zui_render_thread`).
- **In `zui_app`**, a window drawn this way has no swapchain: its
  surface's present path is `target` (§16.4), as `.recorded`, a target
  the program gives each frame, and the program presents it, as an
  embedder commits its own target. Its host is the stepped host, and a
  `Session` (§19.5) runs it, since the program owns the loop: the
  program calls `session.recordInto(target, commands, done)` where it
  records its frame, and `session.presented(frame)` when it presents, in
  place of the host's `zuiPresenting`. A renderer given a `.recorded`
  target on a backend without `.record_into` fails the frame with
  `error.Unsupported`, which `zui_app` reports.

This is the reverse of a content stream (§16.9): there the program's
pixels are an element in zui's frame, here zui's frame is drawn in the
program's. An editor wants the first and a game's interface the second.

#### 16.10.7 Streams a compute kernel writes

A backend with `.compute_streams`, which needs `zui_sharing`'s
`.within_device` (§16.8), lets a compute kernel on the program's queue
write a stream's frames (§16.9) with no copy:

- **A storage use.** `TextureUse` gains `.storage`, which
  `Capabilities.storage_formats` says which formats take. A stream made
  with `StreamOptions.storage = true` makes its ring with it, so a
  kernel writes the texture `acquire` lends.
- **The program's fence.** A backend with `.compute_streams` or
  `.record_into` declares
  `zuiImportFence(self, Fence, NativeFence) ResourceError!void`, which
  makes a zui fence handle stand for the program's own `ID3D12Fence` or
  timeline `VkSemaphore`, so a ring is finished by the fence the
  program's queue already signals, and `zuiRecordInto`'s `done` names
  one.
- **A frame's own result.** `StreamOptions.sync` is `.newest_finished`
  by default, as §16.9 says. With `.this_frame`, the producer finishes
  each texture for a frame by number,
  `finishFor(frame: StreamFrame, drawn: [2]u32, for_frame: u64)`, and
  the renderer's pass for that frame waits on the GPU for the texture's
  fence value. It waits only on a value the producer has already
  submitted work to signal, so the GPU never waits on work that may not
  come; when the producer has not finished that frame's texture by the
  time the frame is submitted, the newest finished is shown, and
  `StreamReport.late` counts it. The CPU never waits.

```zig
pub const NativeFence = union(enum) { direct3d12: u64, vulkan: u64 };   // an ID3D12Fence, a timeline VkSemaphore
pub const StreamSync = enum { newest_finished, this_frame };
```

`StreamOptions` gains `storage: bool = false` and
`sync: StreamSync = .newest_finished`; `StreamReport` gains
`late: u32 = 0`.

#### 16.10.8 The threads zui runs on

zui starts no thread of its own: `zui_app`'s render task and zui's
measuring tasks (§15.3) run through the program's `Io`, which decides
where they run. A program that keeps its own work off zui's threads
learns them from `Session.threads()`, the thread each task last ran on,
as the OS numbers it:

```zig
pub const Threads = struct { ui: ?std.Thread.Id, render: ?std.Thread.Id };
```

Each is null until its task has run; `render` stays null while frames
are submitted on the UI thread, where there is no render task.

A graphics driver may start threads of its own inside a backend; zui
does not name them.

#### 16.10.9 Losing a device zui adopted

zui never makes again a device it did not make. When a backend on an
adopted device returns `DeviceLost`, `zui_app` stops it and asks the
program for a device through the same call it started with:

```zig
pub fn zuiDevice(app: *App, request: zui_app.DeviceRequest) ?zui.AdoptedDevice

pub const DeviceRequest = struct {
    reason: enum { start, lost },
    adapter: ?zui.AdapterId,      // the adapter driving the main window's display, from zuiSurfaceAdapter
};
```

At `start`, null makes zui start a device of its own. At `lost`, null
holds the UI, drawing nothing and taking input as before, and `zui_app`
asks again at each frame until the program gives one; then it restarts
the backend on it and draws again from the state it kept, as
`19-present:04-loss-and-resize` restores a device of zui's own. A
program whose own work is lost with the device rebuilds it first, and
gives zui the new device when it has one.

#### 16.10.10 Compile errors

Each is pinned by a compile-error test:

- `"zui: VulkanBackend.zui_tenancy must be a zui_gpu.TenancyKinds, found @EnumLiteral()"`;
- `"zui: OpenGlBackend.zui_tenancy includes .adopt but zui.AdoptedDevice has no case for .opengl"`;
- `` "zui: VulkanBackend.zui_tenancy includes .adopt but VulkanBackend does not declare `zuiDeviceReport`, which must be fn (*VulkanBackend) zui_gpu.DeviceReport" ``;
- `` "zui: VulkanBackend.zui_tenancy includes .timing but VulkanBackend does not declare `zuiTimings`, which must be fn (*VulkanBackend, []zui_gpu.ExecuteTiming) usize" ``,
  and so for `.record_into`'s `zuiRecordInto` and `zuiImportFence`, and
  `.compute_streams`' `zuiImportFence`;
- `` "zui: VulkanBackend declares `zuiTimings`, but its zui_tenancy does not include .timing" ``,
  and so for each;
- `"zui: VulkanBackend.zui_tenancy includes .compute_streams but its zui_sharing does not include .within_device, whose rings a kernel writes"`;
- the renderer's:
  `` "zui: GpuRenderer declares `zuiGpuTimes`, which must be fn (*GpuRenderer, []zui.GpuTime) usize, found fn (*GpuRenderer) void" ``;
- the host's:
  `"zui: Win32Host.zuiSurfaceAdapter must be fn (*Win32Host, zui.WindowId) ?zui.AdapterId, found fn (*Win32Host) void"`;
- `zui_app`'s:
  `"zui_app: App.zuiDevice must be fn (*App, zui_app.DeviceRequest) ?zui.AdoptedDevice, found fn (*App) void"`;
  `"zui_app: App.zuiFrameBudget must be fn (*App, zui_app.FrameBudget) void, found fn (*App) void"`.

---

## 17. Errors and diagnostics

Declaration functions never return errors. Failures are reported once
per frame, with full context.

### 17.1 Programmer errors

| Condition | Safe builds | Release builds |
|---|---|---|
| unbalanced `open`/`close` | panic naming the unclosed element | closed implicitly; reported |
| `close` without `open` | panic | ignored; reported |
| duplicate id in a frame | panic naming both declarations | the second is non-interactive; reported |
| `scroll` or `focusable` without an id | panic | clips without scrolling / not focusable; reported |
| `exit` without an id | panic | no exit animation |
| `ui.source` outside a frame | panic | panic: zui holds no sources between frames (§14.3) |
| a record builder handed back to an earlier origin (§7.5) | panic naming both origins | ignored: what follows keeps the later origin |
| a path left open when its element closes or another path begins (§10.4) | panic naming the element | ended where it stands; reported |
| `path` or `beginPath` with no element open | panic | left out; reported |
| a trail's `widths` or `colors` not one for each point | panic naming both counts | drawn at the stroke's `width` and `color` |
| a NURBS curve whose weights or knots do not match its points and degree (§19.16) | panic naming the counts | left out |

With `-Dzui-debug`, ids keep their names, so messages read
`zui: duplicate id "save" (0x…) in one frame`.

Each "reported" above is a `Diagnostics` field that `check()` turns into
an error (§6.5): `error.UnbalancedTree` for an unbalanced tree and
`error.DuplicateId` for a duplicate id.

An application that asks `clicked`, `contextRequested` or another input
query (§11.3) about an element that declares nothing giving it a hit
region gets false forever. With `-Dzui-debug` this is not silent: the
frame counts it in `Diagnostics.silent_input_queries` and names the ids.

### 17.2 Limits

Elements, depth, text bytes, commands, path points and paths, service
calls, state slots, cache entries, events, pointers, ghost commands and
source capacities all fail the same way:

1. The part that fits is kept. Overflowing elements are dropped, their
   subtrees skipped cheaply with depth still tracked, so `close` pairs
   up. Past the command limit, the last commands kept make way for the
   end of every clip and transform still open, so each one that begins
   ends. A path is kept whole or left out whole, and so are the points
   kept for hit testing it, and a service call.
2. `frame.diagnostics` records which limit, by how much, the peak
   needed, and the id where it first happened.
3. `frame.diagnostics.check()` returns `error.CapacityExceeded` for
   applications that want to stop; `zui_app` logs it once per limit.

Width tracks (§8.1) have no limit of their own. Each member is an
element and each track has a member, so their arrays, sized by
`max_elements`, never run out before it: a member past it is dropped and
reported as any element is, and those that fit share their width.

The record of ids that input queries asked about (§11.3), kept with
`-Dzui-debug`, holds 256 ids a frame. Past it, the queries are counted
in `Diagnostics.unchecked_input_queries`, not checked, and nothing is
corrupted.

---

## 18. Styling, color and themes

- **`Color`** is RGBA8, with `.rgb(0x3366ff)`, `.rgba`, `.mix`, and
  comptime conversion from hex. **`ExtendedColor`** is 4×f16 linear
  scRGB, where 1.0 is SDR white; values above it are HDR, values outside
  0–1 are wide gamut. It has `Color`'s helpers, `.rgb` and `.rgba`
  decoding sRGB, so a theme compiles with either, plus
  `.linear(r, g, b, a)` and `toColor`, which clamps. `Config.Color`
  picks one, so an SDR application keeps 4-byte colors.
- **A theme is the application's struct.** zui has no theme registry, no
  inheritance and no cascade. Switching theme passes a different value,
  and costs a field read.
- **State-dependent styles** index `std.EnumArray(WidgetState, T)`, so a
  new state is a compile error in every theme until handled.
- **Comptime precomputation:** colors in OKLCH or hex, palettes, and
  whole static styles (§10.3) are computed during the build and live in
  read-only memory.

**The design system** builds on these without changing them. An
application can still style by hand. One that declares its components'
looks in roles instead gets light, dark and high contrast, the user's
spacing, text size, contrast, transparency and color adjustment,
coherent type and shape, and contrast checked in every one of those,
without writing any of it. Making an inaccessible application should
take effort. The pieces:

| Piece | Holds | Where |
|---|---|---|
| the vocabulary | roles, tiers, `Design`, `Tokens`, the appearance contract and its check | core, `zui.design` |
| the maker of tokens | colors from bases, contrast solving, color vision, the factors, the type scale; the names the factors make and every setting described as data; the audit and the permutations | `zui_design` (§19.11) |
| the widgets' look | `DesignSkin(Ui)`, a skin over `Tokens` | `zui_widgets` (§19.2) |
| the settings | each setting drawn as the control its kind deserves, alone, as a row or in a panel | `zui_appearance` (§19.17) |
| design languages | Fluent, libadwaita and Breeze as `Design`s | `zui_themes` |
| the review | stepping through permutations, verdicts and the report | `apps/review/` |

Tokens are resolved when a preference changes, never during a frame. A
frame reads plain values, as a theme's field is read, so there is still
no cascade.

**The look and the needs** *(planned: `11-polish:66-colors-from-bases`
to `11-polish:75-pinned-colors`)*. What a user sets is in two groups.
The *look* is what a design presets: spacing, text size, face, corner
shape, corner radius, border width and accent, each a factor in a small
set of steps (§18.1), so two sets of factors are equal exactly. The
*needs* are the user's or the system's, and no design sets them: light
or dark, contrast, color adjustment, transparency, the system's text
scale, the pointer and reduced motion. Where the two meet, a need wins:
a compact spacing never shrinks text the user asked to be larger, and at
the most contrast no outline is narrower than 1 and no surface is
translucent. A design and a density are names read from the factors
(§18.3); every color is computed from five bases (§18.4); a surface is
described by its kind (§18.9); and each setting is described as data
that `zui_appearance` draws (§18.10, §19.17).

### 18.1 The vocabulary

```zig
pub const design = struct {
    pub const ColorRole = enum {
        background, surface, surface_raised, surface_sunken, surface_overlay, surface_inverse,
        surface_chrome, surface_alternate,
        on_surface, on_surface_muted, on_surface_inverse, on_surface_accent,
        accent, on_accent, accent_container, on_accent_container,
        secondary_container, on_secondary_container,
        danger, on_danger, danger_container, on_danger_container,
        warning, on_warning, warning_container, on_warning_container,
        success, on_success, success_container, on_success_container,
        selection, on_selection,
        outline, outline_muted, focus, scrim, shadow, rim,
    };
    pub const Space = enum { none, hair, xs, s, m, l, xl, xxl };
    pub const TypeRole = enum { display, headline, title, body, body_strong, label, label_strong, caption, code, numeric };
    pub const ShapeRole = enum { control, container, popup, chip, image, indicator };
    pub const CornerSize = enum { square, sharp, smooth, soft, bubble };
    pub const Target = enum { none, pointer, touch };
    pub const Density = enum { compact, comfortable, roomy };       // a name for a spacing and a text size (§18.5)
    pub const ControlSize = enum { small, medium, large };

    pub const Factors = struct { ... };                             // the look: a design's presets, a user's choice
    pub const Spacing = enum { compact, snug, comfortable, airy, roomy };
    pub const TextSize = enum { smallest, smaller, regular, larger, largest };
    pub const Face = enum { application, monospace, comic_neue };
    pub const BorderWidth = enum { none, thin, medium, thick };
    pub const MotionStyle = enum { none, smooth, bouncy };
    pub const MotionTarget = enum { fastest, faster, regular, slower, slowest };  // seconds, floorSeconds, ceilingSeconds, secondsOf(pace)
    pub const Pointer = enum { fine, coarse };
    pub const Typeface = struct { fonts: Design.Fonts = .{}, faces: Design.Faces = .{} };
    pub const Typefaces = std.EnumArray(Face, ?Typeface);          // the application's fonts of each face, given once

    pub const SurfaceKind = union(enum) { depth: Depth, tinted: Tinted };
    pub const Depth = enum { sunken, page, surface, raised, overlay };
    pub const Tinted = struct { tint: Tint, strength: Strength };
    pub const Tint = union(enum) { neutral, accent, danger, warning, success, category: Category };
    pub const Strength = enum { faint, subtle, strong, solid };
    pub const Emphasis = enum { regular, muted, accent };
    pub const Material = union(enum) { opaque, translucent: struct { alpha: f32 }, blurred: struct { alpha: f32, radius: f32 } };
    pub const Pin = struct { role: []const u8, light: ?PinnedColor = null, dark: ?PinnedColor = null };
    pub const PinnedColor = union(enum) { checked: zui.Color, unchecked: Unchecked };
    pub const Elevation = enum { raised, floating, modal, topmost };
    pub const FaceMetrics = struct { ascent: f32, descent: f32, x_height: f32, cap_height: f32 }; // font units
    pub const Icon = enum { chevron_down, chevron_right, chevron_left, check, close, search, alert, info, success, warning, danger, arrow_up, arrow_down, broken_image, spinner, plus, minus, calendar, clock, sun, moon, sunrise, sunset };
    pub const IconSet = struct { codepoints: std.EnumArray(Icon, u21) };   // each icon's codepoint in an icon font
    pub const IconGlyph = struct { font: u32, codepoint: u21, ... };      // one icon to draw, as `utf8()` text

    pub const Design = struct { ... };                             // what an application or theme pack declares
    pub const Motion = struct { ... };                             // a `zui.motion` option per kind of change, and the press scale
    pub fn Tokens(comptime Ui: type, comptime ExtraRoles: type) type // resolved values; `ExtraRoles` an enum or void
    pub fn Appearance(comptime Part: type, comptime parts: Parts(Part, void)) type
    pub fn AppearanceWith(comptime Part: type, comptime ExtraRoles: type, comptime parts: Parts(Part, ExtraRoles)) type
    pub fn ColorChoice(comptime ExtraRoles: type) type             // a role, `.extra(role)` or `.unchecked(color, reason)`
};
```

- **`ColorRole`** names what a color is for, never what it looks like.
  Each `on_*` role is the text and icons on its partner.
  `surface_overlay` is the surface of a menu, a popover or a dialog;
  `on_surface_accent` is accent-colored text, as a link, on `surface`;
  each status role has a `*_container`, a pale fill for a banner or a
  badge, with its own text; `selection` is selected text's or a selected
  row's fill; `shadow` and `rim` are an elevation's shadow and edge
  (§18.7); `surface_chrome` is a window's chrome, its title bar, rail,
  toolbar and status bar, and `surface_alternate` a list's or a table's
  alternate rows (§18.9). An application adds its own roles as an enum,
  `ExtraRoles`, each declared with the role it pairs with in its
  `zuiPairs`; they are solved and checked like the built-in ones. A part
  names one as `.extra(.brand)`, in an appearance made with
  `AppearanceWith(Part, ExtraRoles, …)`.

  ```zig
  const Roles = enum {
      brand, on_brand, chart_line,
      pub const zuiPairs = .{ .brand = .on_brand, .on_brand = .brand, .chart_line = .surface };
  };
  ```

- **`Space`** tiers are on a base unit of 4 (§18.5).

- **`TypeRole`** is the only way a design names a text style (§18.6).

- **`CornerSize`**, from `square` (no radius) to `bubble` (half the
  shorter side, a pill), is what a `ShapeRole` resolves to (§18.7).

- **`Design`** holds the seeds, the type scale's inputs and fonts, each
  shape role's size and the corner family, the density table, a length
  per `Space` at each `Density`, its `motion`, and its `icons`. It is
  plain data, so a theme pack imports only `zui`: its fonts are the
  integer values of the application's `FontId`, and its seeds are OKLCH
  as `zui.design.Oklch`.

  *(Planned: `11-polish:66-colors-from-bases` to
  `11-polish:75-pinned-colors`.)* A `Design` gives its presets of the
  look, `factors`, and keeps what is not a factor:

  ```zig
  pub const Design = struct {
      name: []const u8 = "the design",
      factors: Factors = .{},                  // its presets of the look
      seeds: Seeds,                            // the accent, the neutral and the status hues
      bases: Bases = .{},                      // its pages in light and in dark (§18.4)
      type: TypeScale = .{},                   // the ratio, the body size and x-height, fonts and faces
      shapes: std.EnumArray(ShapeRole, CornerSize) = default_shapes, // each role's size at its presets
      spacing: SpacingTable = default_spacing, // lengths, control heights and icon sizes by `Spacing` (§18.5)
      materials: Materials = .{},              // what its chrome and overlays may be (§18.9)
      pins: []const Pin = &.{},                // roles given colors of their own (§18.4)
      motion: Motion = .{},
      icons: ?IconSet = null,
      categories: std.EnumArray(Category, Oklch) = default_categories,

      pub const Bases = struct { light_page: ?Oklch = null, dark_page: ?Oklch = null };
      pub const Materials = struct { chrome: Material = .opaque, overlay: Material = .opaque };
  };
  ```

  `corner_shape` and `density` leave `Design`: the corner family is
  `factors.corner_shape`, and the density table is `spacing`, by spacing
  step. `TypeScale` gains `typefaces: ?*const Typefaces`: when an
  application gives it, every text style is set in the fonts and faces
  of `factors.face`'s `Typeface`, and `type.fonts` and `type.faces` are
  read only for the icon font; when it is null, they are read as given,
  whatever the face. An application gives its `Typefaces` once, and
  points each design it offers at them.

- **`Factors`** is the look, a field for each factor, each in steps:

  ```zig
  pub const Factors = struct {
      spacing: Spacing = .comfortable,
      text_size: TextSize = .regular,
      face: Face = .application,
      corner_shape: zui.CornerShape = .round,
      corner_radius: CornerSize = .sharp,      // the `control` shape role's
      border_width: BorderWidth = .thin,
      accent: ?zui.Color = null,               // null: the system's, else the design's seed
      motion_style: MotionStyle = .smooth,
      motion_target: MotionTarget = .regular,
  };
  ```

  | Factor | Steps | Reaches |
  |---|---|---|
  | `spacing` | `compact`, `snug`, `comfortable`, `airy`, `roomy` | every tier's length, a control's height and its icon's size, the `sharp` radius (§18.5) |
  | `text_size` | `smallest` to `largest`, each 1.125 times the one before, `regular` the design's body size | every type role's size (§18.6) |
  | `face` | `application`, `monospace`, `comic_neue` | the fonts every text style is set in |
  | `corner_shape` | `round`, `continuous`, `chamfer` | every shape role's family (§18.7) |
  | `corner_radius` | the five `CornerSize`s | the `control` role's size, every other role keeping its distance from it (§18.7) |
  | `border_width` | `none` 0, `thin` 1, `medium` 1.5, `thick` 2 | every outline, divider and rim (§18.7) |
  | `accent` | a color, or null | the accent fill (§18.4) |
  | `motion_style` | `none`, `smooth`, `bouncy` | every motion's curve and spring: `none` lands each at once, `smooth` eases as the design says and never passes a target, `bouncy` overshoots a tween that eases out (but a part's colors) and swings a spring at a damping ratio of 0.5, each 1.25 times as long |
  | `motion_target` | `fastest` 0.1 s, `faster` 0.14, `regular` 0.2, `slower` 0.28, `slowest` 0.4 | every motion's time: a pace's, `quick` 0.6, `standard` 1 and `slow` 1.5 times the target, held between a floor of half the target and a ceiling of twice it; `instant` is 0 |

  Each step is a tag, so a preset is matched exactly; the accent is a
  color the user picks, compared by its bytes. Its defaults are a bare
  `Design`'s of today, so a design that gives no `factors` draws as it
  did. A design leaves `accent` null, its accent given by its seed; one
  that presets a color has it drawn, and repaired, as a chosen accent
  is.

- **`Icon`** names each icon a component draws: the chevrons of a
  dropdown and a disclosure, a check, close, search, a field's `alert`,
  the four status glyphs, a table's sort arrows, `broken_image` and a
  spinner's arc. A design draws them in an icon font, its id in
  `Design.type.fonts.icons` and each icon's codepoint in `Design.icons`,
  an `IconSet`; both are null by default and are given together, so a
  design resolved at comptime with one and not the other fails to
  compile (§19.8). The design's icons are the application's, as its
  fonts are: `zui_icons.tabler` gives Tabler Icons'.

- **`Motion`** is how each kind of change moves: a
  `zui.motion.TweenOptions` for `state` (a part's colors changing),
  `press`, `check`, `popover_enter` and `_exit`, `dialog_enter` and
  `_exit`, `toast_exit` and `disclosure`, a `zui.motion.SpringOptions`
  for `toggle`, `toast_enter`, `drawer` and `reorder`, and
  `press_scale`, the scale a pressed control draws at. Each kind names a
  `Pace` rather than a time: `quick` for `state`, `press`, `check` and
  the exits, `standard` for `toggle`, `popover_enter`, `dialog_enter`,
  `reorder` and `disclosure`, and `slow` for `toast_enter` and `drawer`,
  by default, the exits eased in and `disclosure` in and out; a design
  gives each kind's pace and curve. A resolver writes each time from its
  pace and the factors' `motion_target`, and each curve and spring from
  `motion_style` (§18.1's table), whatever time the design wrote; a
  motion lands at once by itself where the environment's reduced motion
  drops its pace (§19.9). `zui_design.motionOf(motion, style, target)`
  is that resolution alone.

  ```zig
  const knob_x = zui.motion.spring(ui, knob_id, f32, if (on) track_width else 0, tokens.motion.toggle);
  ```

- **`Tokens`** holds a color per role in each `WidgetState`'s layer of
  the resolved theme, a length per tier, a `TextStyle` per type role, a
  `CornerRadius` and `CornerShape` per shape role, the target floors, a
  control's height and icon size per `ControlSize`, the outline and
  focus ring widths and the ring's offset, a `Lift` per `Elevation`
  (§18.7), the factor a part that draws text pads by, the body text's
  measure, the design's `motion`, and its icon font and each `Icon`'s
  codepoint in it; `tokens.space(.m)` reads a tier, and
  `tokens.icon(.check)` an icon, an `IconGlyph`, or null when the design
  has no icon font, so the component draws none. `outline_width` is the
  border width factor's, and `state_outline_width`, never below 1, is
  what an outline that shows a state is drawn at (§18.7). Every field
  but `motion` is empty until a resolver writes it. `kinds` holds each
  `SurfaceKind`'s idle color and the text of each `Emphasis` on it, read
  as `tokens.kind(.{ .depth = .raised })` (§18.9). `chrome_blur_radius`
  and `overlay_blur_radius` are how far `surface_chrome` and
  `surface_overlay` blur what lies beneath, 0 while they do not, and
  `tokens.blurRadiusOf(role)` answers for any role. A part's `Look`
  carries the backdrop blur of its surface's material, `backdrop_blur`,
  whose tint is then the surface's color, so its decoration has no
  background. `tokens.look(Component, part, state)` answers a part's
  decoration, padding, gap, text style and minimum size in one
  `WidgetState`, and checks the component's appearance the first time it
  is read, so a component no tokens read costs nothing.

### 18.2 The appearance contract

```zig
const Chip = struct {
    pub const Part = enum { container, container_selected, label, close };

    pub const zuiAppearance = zui.design.Appearance(Part, .{
        .container = .{ .surface = .secondary_container, .shape = .chip, .padding = .{ .x = .s, .y = .xs }, .gap = .xs },
        .container_selected = .{ .surface = .accent_container, .shape = .chip, .padding = .{ .x = .s, .y = .xs }, .gap = .xs, .cue = "a check mark before its label" },
        .label = .{ .text = .on_secondary_container, .type = .label, .on = .container },
        .close = .{ .icon = .on_secondary_container, .on = .container, .target = .touch },
    });

    pub const zuiDistinguish = .{
        .{ .container, .container_selected },
    };
};

const look = tokens.look(Chip, .container, ui.widgetState(id));
```

- **A part** gives roles, never values: a `surface`, a `text` or `icon`
  role, an `outline`, a `shape`, `padding` and `gap` in tiers, a `type`
  role and a `target`.

- **`.on`** names the part a text, an icon or an outline is drawn on, so
  every pair the component can draw is known at comptime and checked in
  every theme, contrast and color vision (§18.4). A part that draws text
  or an icon and names no `.on` is a compile error, and so is one drawn
  on a part with no surface; an outline with no `.on` is drawn on its
  own part's surface. A part draws text or an icon, not both.

- **A brand** *(planned: `11-polish:100-brand-over-design`)* is a
  partial design over the one it starts from. Its colors are pins on
  roles of the application's own (§18.4); the parts of zui's widgets
  that differ name those roles, and may give a height, a side or a
  radius as a value, the one exception to the rule above. The list of
  parts is fixed at comptime, so an application without a brand pays
  nothing, while its colors may move at run time. It is resolved,
  checked and reviewed as any design is. No widget takes a style at its
  call: a look of its own is a component of its own.

- **States** come from the resolver's state layers: hovered, pressed,
  focused and disabled are derived from the part's roles, and the focus
  ring is the `focus` role, drawn in place of the outline of a part with
  a `target` while its focus is shown, `focus_ring_offset` outside the
  part's edge (`Border.offset`), so the surface around the part shows
  between them and the ring stands apart from a filled control. A part
  may give a state its own colors with
  `.states = .{ .pressed = .{ ... } }`, read in that state's layer.

- **`zuiDistinguish`** lists the pairs of parts that must look
  different, as a checked and an unchecked box are parts of their own
  (§16.7); `.{ .part, .idle, .hovered }` pairs one part in two states.
  Under every color vision simulation, they must stay apart in
  lightness, or differ in a cue that is not color: `zui_widgets`'
  checkbox has its mark, a selected tab its indicator. A part names its
  cue as `.cue = "a check mark before its label"`, and a pair either of
  whose parts has one is not measured. The core does not resolve colors,
  so the pairs are checked against a design by
  `comptime zui_design.checkDistinguished(design, .{ Chip, … })`
  (§18.4).

- **A raw color** is `.unchecked(.rgb(0xff00ff), "the brand's logo")`.
  It compiles and it is drawn in every state as given. The audit
  (§18.8), told the component and the element it is drawn in, takes it
  from the appearance's `unchecked_colors` and lists the text in it or
  over it with its reason, failing none of it. It colors one part of one
  component; a color of its own for a role every component shares is the
  design's, a pin (§18.4), still checked and its text still solved
  unless it too is `.unchecked`:

  ```zig
  .pins = &.{.{ .role = "accent_container", .light = .{ .checked = .rgb(0xdde6ff) } }},
  ```

- **An extra role may be a kind**: in place of a pair in `zuiPairs`, an
  entry of `zuiKinds` makes it a surface of that kind (§18.9), colored
  as the kind and in each state as a fill is, and a role paired with it
  is its text, solved against it as `on_surface` is against a surface. A
  role gives a pair or a kind, never both (§18.12).

  ```zig
  const Roles = enum {
      panel, on_panel,
      pub const zuiKinds = .{ .panel = zui.design.SurfaceKind{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } } };
      pub const zuiPairs = .{ .on_panel = .panel };
  };
  ```

The messages, for a `Chip` declared in `demo.zig`:
`` "zui: demo.Chip's appearance has no part `container` of demo.Chip.Part" ``;
`` "zui: demo.Chip.label draws text but names no part it is drawn `.on`" ``
(`draws an icon` for an icon);
`` "zui: demo.Chip.label is drawn on `badge`, which is not a part of demo.Chip.Part" ``;
`` "zui: demo.Chip.label is drawn on `close`, which has no surface" ``;
`"zui: demo.Chip.close draws both text and an icon; give each a part of its own"`;
`` "zui: demo.Chip.close's `.unchecked` color needs a reason" ``;
`` "zui: demo.Chip declares no `Part`, the enum of its parts" ``;
`` "zui: demo.Chip declares no `zuiAppearance`" ``;
`"zui: demo.Chip.zuiAppearance must be a zui.design.Appearance(demo.Chip.Part, …)"`;
`"zui: an appearance's Part must be an enum, got demo.Chip.Part"`;
`"zui: demo.Badge's appearance names the extra roles demo.Roles, but the tokens' extra roles are void"`;
`"zui: each entry of demo.Chip.zuiDistinguish is two parts, or a part and two states"`;
`` "zui: demo.Chip.zuiDistinguish names `badge`, which is not a part of demo.Chip.Part" ``;
`` "zui: demo.Chip.zuiDistinguish names `normal`, which is not a zui.WidgetState" ``.
And from `zui_design.checkDistinguished`, for the `Chip` above without
its cue:
`` "zui_design: under demo.design, demo.Chip's container and container_selected are 0.01 apart in lightness under protanopia in light, need 0.15; give one a `.cue` that is not color" ``
(`demo.Chip.close's idle and hovered layers are` …
`` give it a `.cue`  `` for a part in two states). And for extra roles:
`"zui: ExtraRoles must be an enum or void, got u8"`;
`` "zui: demo.Roles's `accent` is already a zui.design.ColorRole" ``;
`` "zui: demo.Roles declares no `zuiPairs`, the role each of its roles pairs with" ``;
`` "zui: demo.Roles.zuiPairs gives no pair for `on_brand`" ``;
`` "zui: demo.Roles.zuiPairs pairs `brand` with `logo`, which is neither a zui.design.ColorRole nor a role of demo.Roles" ``;
`` "zui: demo.Roles.zuiPairs names `logo`, which is not a role of demo.Roles" ``.

### 18.3 Preferences and resolution

*(Partly planned: `17-draw:09-color-filter` gives `Choices` and
`Preferences` the filter's three switches; today they hold everything
else below.)*

```zig
pub const Choices = struct {
    factors: ?zui.design.Factors = null,     // the look; null: the design's presets
    page: ?zui.Color = null,                 // null: the design's page for the theme
    theme: ?zui.Environment.Theme = null,    // null: the system's
    contrast: ?f32 = null,                   // 0, today's normal targets, to 1, today's high
    transparency: ?f32 = null,               // 0, opaque, to 1, all the design allows
    text_scale: ?f32 = null,
    reduced_motion: ?zui.ReducedMotion = null, // enum { none, some, most, all }; null: the system's
    pointer: ?zui.design.Pointer = null,     // enum { fine, coarse }
    idiom: ?zui.Idiom = null,                // how the application behaves (§19.19.2); planned: 33-adaptive:02-device-facts
    color_adjustment: ColorAdjustment = .off, // enum { off, red_green_protan, red_green_deutan, blue_yellow, monochrome }
    kept: KeptValues = .{},                  // what the user had set in each need now following the system
    adjust_theme_colors: bool = true,        // 17-draw:09-color-filter's three switches
    color_filter: zui.ColorFilter.Scope = .off, // enum { off, everything, all_but_exempt }
    color_filter_strength: f32 = 1,
};

pub const KeptValues = struct {              // the needs drawn with a "System" checkbox (§19.17)
    contrast: ?f32 = null,                   // null: the user never set one, or it is in `Choices`
    transparency: ?f32 = null,
    text_scale: ?f32 = null,
};

pub const Preferences = struct {
    factors: ?zui.design.Factors = null,     // null: the design's presets
    page: ?zui.Color = null,
    theme: zui.Environment.Theme = .light,   // a chosen page's own, when there is one
    contrast: f32 = 0,
    transparency: f32 = 1,
    beneath_chrome: ?zui.ColorRange = null,   // what may lie beneath surface_chrome; null for any color (§18.9)
    text_scale: f32 = 1,
    reduced_motion: zui.ReducedMotion = .none, // read by no resolve: core's motion reads the environment's
    pointer: zui.design.Pointer = .fine,     // `.coarse` raises every target floor to 44
    system_accent: ?zui.Color = null,        // the environment's, drawn while `factors.accent` is null
    color_adjustment: ColorAdjustment = .off,
    adjust_theme_colors: bool = true,
    color_filter: zui.ColorFilter.Scope = .off,
    color_filter_strength: f32 = 1,
};

pub fn choose(choices: *Choices, presets: zui.design.Factors, comptime setting: Setting, value: ChoiceOf(setting)) void
pub fn ChoiceOf(comptime setting: Setting) type   // its field's type in `Choices` or `Factors`; `Density` for `density`
pub fn densityOf(factors: zui.design.Factors) ?zui.design.Density
pub fn designIndexOf(factors: zui.design.Factors, designs: []const zui.design.Design, last_chosen: ?usize) ?usize

zui_design.choose(&app.choices, app.design.factors, .spacing, .compact); // the look, one factor at a time
zui_design.choose(&app.choices, app.design.factors, .theme, null);      // the system's again, whatever it says by then
const preferences: zui_design.Preferences = .from(ui.environment(), app.choices);
if (!std.meta.eql(preferences, app.preferences)) {
    app.preferences = preferences;
    _ = zui_design.resolve(app.design, preferences, &app.tokens);
}
```

- **The look is the factors.** `Choices.factors` null is the design's
  presets, so an application that offers no setting of the look keeps
  none. `choose` writes one setting (§18.10): moving a factor first
  copies `presets` into `factors`, so the others stay; choosing a
  density writes its spacing and its text size (§18.5); choosing a
  theme, or null, writes `page` null, so the design's page for that
  theme returns. A design is chosen by passing it to `resolve` and
  writing `factors` null, its presets; `zui_appearance.State` does both
  (§19.17), and `choose` refuses `.design` (§18.12). What is not a
  factor (the bases, the type scale's ratio, each shape role's distance
  from the control's, the materials, the pins, the motion, the status
  hues, the categories and the icons) is read from the design passed,
  the one last chosen, whatever the factors say.
- **Names are read, never stored.** `densityOf` answers the density
  whose spacing and text size the factors have, or null. `designIndexOf`
  answers the design, among those an application offers, whose `factors`
  the factors equal, the one last chosen ahead of the list's order, or
  null. A setting shows null as "Custom" (§18.10), so one factor moved
  makes a name "Custom" and moved back names it again, and choosing a
  name writes its factors.
- **Nothing resolves by `Density`.** It is a name; a resolve reads the
  spacing step (§18.5).
- **What the OS reports comes from the environment** (§7.2). Each need
  the system reports follows it while its field of `Choices` is null,
  and is the user's once set; set back to null, it follows whatever the
  system says by then. The theme and the text scale are the system's as
  reported; contrast is 1 where `Environment.contrast` is `high` and 0
  where it is `normal`; transparency is 0 where
  `Environment.reduced_transparency` is true and 1 where it is not;
  reduced motion is `all` where `Environment.reduced_motion` is true and
  `none` where it is not; the pointer is `.coarse` where
  `Environment.pointing.fine` is false and `.fine` where it is true
  (until `20-input:02-core-modules-adopt` adds `pointing`, `.fine`); and
  `system_accent` is `Environment.accent`. So contrast that follows a
  system asking for high contrast is at its maximum, and stays wherever
  the user moves it, whatever the system then says; transparency that
  follows a system asking for less is at zero. The look, the page, the
  color adjustment and the filter's switches are the user's alone.
  `Preferences.from` reads each need through its description in
  `zui_design.settings` (§18.10), so a need the environment gains is
  described there once, beside its fields in `Choices` and
  `Preferences`, and followed with no other code.
- **Following keeps what the user had set.** Contrast, transparency and
  text scale are each drawn with a "System" checkbox beside the control
  (§19.17), which overrides the value and does not replace it. So
  `choose` with null moves the value the user had set into
  `Choices.kept`, and with a value empties it there. Null in the need's
  own field alone means "follow": `Preferences.from` never reads `kept`.
  An application saves it with the rest of `Choices`, so the value
  survives a restart. A need drawn as a choice or as swatches has
  "System" among its options, and keeps nothing.
- **A page the user chooses** is the base as it is (§18.4): its OKLab
  lightness decides the rules, so `Preferences.from` makes
  `Preferences.theme` `light` for a page at L 0.70 or above and `dark`
  below, whatever `Choices.theme` says, and its hue and chroma tint
  every surface. `zui_design.themeOfPage(color)` answers which, so a
  theme setting shows the side a chosen page made, and
  `zui_design.pageColorOf(design, theme)` gives the design's own page as
  a color. It is repaired as a chosen accent is, never fatally (§18.4).
- **A need wins over the look,** and `is_need` in its description says
  which settings are needs (§18.10). A compact spacing or a smaller text
  size leaves `text_scale` as it is (§18.6); at a contrast of 1 no
  outline is narrower than 1 (§18.7) and no surface is translucent
  (§18.9).
- **Reduced motion is applied by the environment.** Core's motion and
  the widgets read `ui.environment().dropsMotion(pace)`, not the
  preferences, so an application that chooses a degree also sends it as
  `EnvironmentChange.reduced_motion_choice` in its next record, and null
  when it is set back, so the system's `reduced_motion`, which the host
  keeps reporting, applies again. `zui_appearance.State` says when
  (§19.17).
- **The idiom is applied by the core.** `Choices.idiom` is in no
  `Preferences`, since no token depends on it. The application sends it
  as `EnvironmentChange.idiom_choice`, in its first record when it was
  kept from an earlier run and again when it changes, null with it.
- **`resolve` is a free function,** since `Design` is the core's and a
  module cannot give it methods. It takes the tokens as a pointer to any
  `zui.design.Tokens(Ui, ExtraRoles)`, and resolves the design under
  `preferences.factors orelse design.factors` and the needs.
- **`resolve` allocates nothing,** writes every token, and returns what
  it repaired (§18.4). A dial outside 0 to 1 is taken at the nearer end.
- **A design resolved at comptime,**
  `comptime zui_design.resolve(design, …)` for each theme and contrast,
  is checked during the build (§18.11).

### 18.4 Color, contrast and color vision

- **From seeds.** `Design.seeds` gives an accent in OKLCH, and
  optionally a neutral and a hue for each status role. Each becomes a
  tonal ramp, and every role is taken from a ramp, placed by the rules
  below. Dark is solved from the same ramps, not inverted: its raised
  surfaces are lighter, not shadowed, and its filled roles are darker
  than their light text, all but `warning`, a light amber under dark
  text in every theme, which leaves the three status fills room to
  differ in lightness. A chosen accent, the user's or the system's, is
  placed as the accent fill as it is, its lightness included, and stays
  so where the text on it meets its target. Where it does not, the fill
  keeps its hue and chroma and moves in lightness until it does, as any
  pair is solved (below), and `Repairs` reports it: under the rules'
  white `on_accent` that is always darker. The design's accent seed
  gives only its hue and chroma.

- **From bases.** Every color is computed from five bases, in place of a
  table of lightness per role and scheme. A design gives its pages, each
  an `Oklch` read whole:

  ```zig
  pub const reading_room: zui.design.Design = .{
      .name = "app.reading_room",
      .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 }, .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 } },
      .bases = .{
          .light_page = .{ .lightness = 0.975, .chroma = 0.025, .hue = 88 }, // warm paper
          .dark_page = .{ .lightness = 0.30, .chroma = 0.012, .hue = 250 }, // dim
      },
  };
  ```

  | Base | Given by | Read |
  |---|---|---|
  | the page, in light and in dark | `Design.bases.light_page` and `.dark_page`, or `Preferences.page` | its lightness, hue and chroma; null is L 0.979 in light and 0.185 in dark on the neutral's hue and chroma, today's page |
  | the accent | `Factors.accent`, the system's, or `Design.seeds.accent` | a chosen accent's lightness, hue and chroma, its lightness then solved against its text; the seed's hue and chroma |
  | contrast | `Preferences.contrast`, 0 to 1 | the targets and the rules between their two ends |
  | transparency | `Preferences.transparency`, 0 to 1 | how much of each material's translucency is drawn (§18.9) |
  | the color adjustment | `Preferences.color_adjustment` | the status hues and their separation |

  The neutral, danger, warning and success ramps are as before, the
  status ramps' chroma held in a band (below).

- **Light or dark from the page.** A page at OKLab L 0.70 or above is
  drawn by light's rules, darker ones by dark's: L 0.70 is about where
  black and white body text are equally far from APCA's Lc 75. Which way
  a depth steps, and whether text is dark or light, follow the rules.
  `Preferences.theme` picks which of the design's two pages is the base,
  unless the user chose a page, which is the base whatever the theme; a
  design whose light page is darker than L 0.70, or whose dark page is
  not, fails to compile (§18.12).

- **A chosen page that carries no text.** A page the user chose near the
  middle of lightness, where black text, by light's rules, or white, by
  dark's, falls short of the text tier's target on one of the surfaces
  `on_surface` is checked on, moves away from that text to the nearest
  lightness where it meets its target on all of them, so a light page
  grows lighter and a dark one darker and neither crosses the turn. The
  move is returned in `Repairs` as a `.page` repair: `on_surface`, the
  first surface it fell short on, its contrast there before, and the
  page's lightness before and after as the background's move. At normal
  contrast black body text needs a surface of about L 0.83, so a light
  page between the turn and there is always moved. What the page's move
  still leaves short is solved as below: a container whose text meets
  its target at no lightness moves too, and a kind no role names moves
  its surface as a pair's background moves.

- **The rules.** Each role is placed from its base, at contrast c
  between 0 and 1, each constant taken at c in proportion between its
  value at 0 and at 1:

  - The page itself moves with contrast: by light's rules toward white
    by c × 0.021, by dark's toward black by c × 0.105.

  - A surface of a depth (§18.9), its text, outlines, containers,
    selection, scrim, shadow and rim lie at a lightness offset from the
    page's, held between 0 and 1, on the page's hue and chroma (a
    container's on its tint's ramp), times its share of chroma, with its
    alpha. A depth that would pass white stops there, and the shadow and
    the rim tell it apart, as light's raised surfaces are told apart
    today.

  - The fills, `accent`, `danger`, `warning` and `success`, and the text
    on them, lie at a lightness of their own on their ramps.

  - Each offset, lightness, share and alpha is the constant that gives
    today's tables from today's pages: an offset is today's lightness
    less today's page, L 0.979 in light, 1 in light at high contrast,
    0.185 in dark and 0.08 in dark at high contrast. The depths:

    | `Depth` | light | light, contrast 1 | dark | dark, contrast 1 |
    |---|---|---|---|---|
    | `sunken` | −0.021 | −0.035 | −0.020 | −0.020 |
    | `page` | 0 | 0 | 0 | 0 |
    | `surface` | +0.021 | 0 | +0.033 | +0.020 |
    | `raised` | +0.021 | 0 | +0.067 | +0.060 |
    | `overlay` | +0.021 | 0 | +0.097 | +0.090 |

  So at today's settings every shipped design resolves to the colors it
  has now, and the tables are replaced without a change anyone sees;
  they stay only as what the tests expect. A design's own page, dim or
  the color of paper, is placed by the same rules, and what they leave
  short of a target is solved below: with an accent like the default
  design's, a design's own light page below about L 0.974 leaves its
  containers' text short of Lc 90 at high contrast, so at comptime it
  fails to compile with the lightness that passes.

- **The resolve order.** Surfaces from the page; the fills from their
  ramps; the pins, in place of what they pin (below); every checked
  pair's text solved against its surface; the status roles held apart;
  translucency, by the transparency dial and the materials, with the
  text on a translucent surface moved on until it meets its target over
  the worst backdrop (§18.9); the state layers; then the categories and
  the elevations. Every later step reads what the earlier ones wrote,
  and nothing is solved twice.

- **The status roles' chroma** follows the accent seed's, held between
  0.10 and 0.16, so a quiet design's warnings are quiet and still read
  as warnings, and a design whose accent's chroma is 0.16 or more keeps
  today's 0.16. A chosen accent leaves it as it is.

- **Automatic first.** An accent alone gives a whole design:

  ```zig
  pub const harbor: zui.design.Design = .{
      .name = "app.harbor",
      .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 } },
  };
  ```

  `Seeds.neutral` left out is the accent's hue at a twentieth of its
  chroma, as the default design's neutral is, and the pages follow from
  it. In a design that leaves it out, a role's chroma falls off toward
  white and black by what its lightness can carry in sRGB: each role
  takes all of its ramp's chroma, held to nine tenths of the most sRGB
  shows at its lightness and hue, in place of its share in the rules;
  only `secondary_container` and its text keep their shares, which make
  them quieter than the accent's container. The depths of a page chosen
  or derived from the accent stand equal steps apart in contrast: each
  depth is a whole number of steps from the page, in WCAG 2's ratio, as
  `Depth` orders them (in light every depth above the page is one step
  up, stopping at white), and a step is what the rules' depths span at
  today's page divided evenly: 1.063 in light, 1.074 in dark, 1.107 in
  light at contrast 1 and 1.023 in dark at contrast 1, in proportion
  between. A design that gives its neutral or its page keeps the rules'
  offsets and shares, so its colors are as before. A developer who wants
  more gives, in order: the neutral and the bases (`Design.bases`); a
  color of their own for a role (a pin, below), still checked and its
  text still solved; an `.unchecked` pin with its reason; and, past the
  resolver, `Tokens` written by hand.

- **Pins.** `Design.pins` gives a role a color of its own in light, in
  dark or in both, by the role's name, a `ColorRole`'s or one of the
  application's `ExtraRoles`', so a design that knows no application can
  pin a built-in role.

  ```zig
  .pins = &.{
      .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a2f3a) } },
      .{ .role = "brand", .light = .{ .unchecked = .{ .color = .rgb(0xff00ff), .reason = "the brand's logo" } } },
  },
  ```

  A pinned color does not move: a pinned surface has its text solved
  against it, a pinned text or fill moves its partner, and the state
  layers derive from it. The pins are applied as the surfaces and fills
  are placed, before any pair is solved; a pinned foreground's
  background is solved first, so the other text on it is solved against
  where it lands. An extra role's pin moves the extra role it pairs
  with, never a built-in role, which every component shares. At comptime
  a pair that fails is the compile error a seed's is, naming the
  lightness of the partner that passes, and a pair no move of its free
  side can repair names the pin (§18.12); at run time it is left as
  given and returned in `Repairs` as `.pinned`. An `.unchecked` pin is
  drawn as given, in every state, is not solved, is not held apart from
  the other status roles, and is listed with its reason by
  `zui_design.uncheckedPins(design)`. The audit, told the design, its
  theme and the element that holds the pin's uses, lists the text and
  focus rings in it or over it and fails none of them, as for a part's
  `.unchecked` color (§18.8). A pin that names no role, or a role pinned
  twice, fails at comptime (§18.12); at run time it is passed over and
  its role's name returned in `Repairs.passed_over_pins`.

- **Contrast is solved, not only checked.** Each declared pair must meet
  both APCA's lightness contrast and WCAG 2's ratio:

  | Pair | Normal contrast | High contrast |
  |---|---|---|
  | body text, `label`, `caption`, `code` | Lc 75 and 4.5:1 | Lc 90 and 7:1 |
  | `title` and larger | Lc 60 and 3:1 | Lc 75 and 4.5:1 |
  | icons, outlines that show a state, the focus ring | Lc 45 and 3:1 | Lc 60 and 4.5:1 |
  | disabled | none: disabled text is not required to be read | |

  Both are measured on the color as it is encoded in sRGB, its alpha
  ignored but for a translucent surface's. Contrast is a dial,
  `Preferences.contrast`, whose ends are these two columns: between them
  each target lies in proportion, so at 0.5 body text needs Lc 82.5 and
  5.75:1, and no value asks less than the normal column. Text on a
  translucent surface is measured composited over the worst backdrop it
  may lie over (§18.9), not on the surface's color alone. Each `on_*`
  role is text; `outline` and `focus` are the non-text tier;
  `outline_muted`, the surfaces, the fills, `scrim`, `shadow` and `rim`
  have no target. `on_surface` is checked on every surface it is drawn
  on, `background`, `surface`, `surface_raised`, `surface_sunken`,
  `surface_overlay`, `surface_chrome` and `surface_alternate`, and
  `on_surface_accent` on `surface`; and the text of each `Emphasis` is
  checked on every kind (§18.9). `focus` is checked on `surface` alone:
  the ring is drawn `focus_ring_offset` outside the part it rings, on
  the surface around it, so it never meets the part's own fill, even
  when that fill is `accent`. The resolver moves the foreground's OKLCH
  lightness away from the background, keeping its hue and chroma, until
  both pass; if no lightness of it passes, it goes to white or black and
  the background moves too. The hovered, focused and pressed layers are
  held to the same targets: a fill whose pairs would fall below them
  moves less of the way toward its `on_*` role, or, when too little of
  the way would show, moves as far toward white or black instead.
  Disabled, every role but the surfaces, `scrim`, `shadow` and `rim`
  greys and fades to 38% of its alpha. The transparency dial moves the
  scrim: at 0, where a system that asks for reduced transparency puts
  it, its alpha is 0.85, at 1 its own, and between, in proportion.
  `shadow` and `rim` keep theirs, since a raised alpha would turn them
  into a border.

- **A design that cannot meet a target at comptime is a compile error**
  naming the design by `Design.name`, the pair, the scheme and the
  lightness that would pass, as "zui_design: *design*'s *foreground* on
  *background* is Lc *measured* in *scheme*, needs *target*;
  *foreground* at L *lightness* passes". A pair that misses only WCAG
  2's ratio is named by its ratio and the ratio it needs. No seed of the
  built-in tables reaches it, since their status fills keep a margin at
  every hue; the status roles' separation, below, is the comptime error
  a design's own hues can reach. A design is named "the design" until it
  sets `name`.

- **A color that arrives at run time,** the user's accent or the
  system's, a page the user chose, or a contrast or transparency between
  a dial's ends, is repaired the same way, never fatally, even at
  comptime, and `resolve` returns each repair in `Repairs`: what was
  measured (contrast, color vision, a pair that needs a cue that is not
  color, or a chosen page moved), the pair, the scheme, its contrast or
  its nearest simulation before, and the lightness each side took, the
  first 32 kept and the rest counted as dropped. A repair also gives the
  contrast it was solved at, and its scheme names the rules and the
  nearer end of the dial.

- **Color vision.** Each color is simulated, as it is encoded in sRGB,
  under protanopia, deuteranopia, tritanopia and achromatopsia (Machado
  et al., 2009, at full severity, on linear sRGB; achromatopsia keeps
  the luminance alone), and two colors are apart when their OKLab
  lightness differs by at least 0.15 under each.

  - **The status fills,** `danger`, `warning` and `success`, are held
    apart in pairs by `resolve`, in the idle palette after contrast is
    solved. A pair that is not is moved apart: the fill whose move is
    the shorter goes away from the other in lightness, as far as its
    `on_*` role still meets its target, and the move is reported. A pair
    no such move parts is reported as needing a cue that is not color.
    At comptime either is a compile error unless the user chose the
    color vision, as for a design in `demo.zig` whose `success_hue` is
    red, resolved in high contrast:
    `"zui_design: demo.design's danger and success are 0.13 apart in lightness under protanopia in light high contrast, need 0.15; success at L 0.43 passes"`.
  - **`zuiDistinguish` pairs** are checked, not moved: their roles are
    shared by every component, so moving one for one pair would move it
    for all.
    `comptime zui_design.checkDistinguished(design, components)`
    resolves the design in every scheme and compares two parts'
    surfaces, text or icons, and outlines idle, and one part's in its
    two states; an entry passes when one of those colors is apart under
    every simulation, or when a part declares a `.cue`, and fails the
    build otherwise (§18.2).
  - **`Preferences.color_adjustment`** adapts the status roles further
    for the user who chose it: `red_green_protan` and `red_green_deutan`
    move `danger` to hue 40° and `success` to 230°, apart on the
    blue-yellow axis that is left, and `warning` to 85°; `blue_yellow`
    and `monochrome` keep the hues, since red and green stay apart
    without blue and yellow and warning's light fill has too little
    chroma for its hue to show, and hold the status fills 0.20 apart
    instead. It is `off` unless the user turns it on. Images and custom
    drawing are not recolored.

- **Categories.** For what is told apart by more than its color, a
  chart's series beside their legend or an avatar beside its initials,
  `Design.categories` gives eight hues, `blue`, `violet`, `rose`,
  `coral`, `amber`, `green`, `teal` and `graphite`, each a hue and a
  chroma (by default the default design's eight accent presets).
  `resolve` writes each to `Tokens.categories` as a fill, a container
  and the text on each, taking the accent's tones on the category's own
  hue and chroma; each text is moved until it meets its target on its
  fill or container, as a role's is, the move reported in `Repairs` with
  its category, and at comptime a compile error. A chosen accent and a
  chosen color adjustment leave them as they are, and they are not held
  apart from one another under color vision, since what each marks is
  named beside it. `Category.of(name)` picks one by FNV-1a of the name,
  so a name takes the same colors wherever it is drawn.

### 18.5 Spacing and density

Spacing is a factor in five steps. The design's table, `Design.spacing`,
gives each step a length per `Space` tier, a control's height and its
icon's size, and nothing a resolve reads is indexed by `Density`. The
default table, whose `compact`, `comfortable` and `roomy` columns are
today's three:

| `Space` | compact | snug | comfortable | airy | roomy |
|---|---|---|---|---|---|
| `none` | 0 | 0 | 0 | 0 | 0 |
| `hair` | 1 | 1 | 1 | 1 | 2 |
| `xs` | 2 | 3 | 4 | 5 | 6 |
| `s` | 4 | 6 | 8 | 9 | 10 |
| `m` | 8 | 10 | 12 | 14 | 16 |
| `l` | 12 | 14 | 16 | 20 | 24 |
| `xl` | 16 | 20 | 24 | 28 | 32 |
| `xxl` | 24 | 28 | 32 | 40 | 48 |

```zig
pub const Lengths = struct {
    space: std.EnumArray(Space, f32),
    control_heights: std.EnumArray(ControlSize, f32),
    icon_sizes: std.EnumArray(ControlSize, f32),
};
pub const SpacingTable = struct {
    steps: std.EnumArray(Spacing, Lengths),
    /// `snug` and `airy` each the mean of the steps either side, rounded down to a whole unit.
    pub fn fromNamed(compact: Lengths, comfortable: Lengths, roomy: Lengths) SpacingTable
    /// As `fromNamed`, with the default table's control heights and icon sizes.
    pub fn fromSpaces(compact: std.EnumArray(Space, f32), comfortable: std.EnumArray(Space, f32), roomy: std.EnumArray(Space, f32)) SpacingTable
};
```

- **Density is not one factor.** The small tiers shrink most and the
  large ones least, so grouping survives a compact layout. A `Design`
  may give its own table; one that gives three columns gives the steps
  between by `fromNamed` or `fromSpaces`, as the default's are.

- **A density is a name** for a spacing and a text size:

  | `Density` | `spacing` | `text_size` |
  |---|---|---|
  | `compact` | `compact` | `regular` |
  | `comfortable` | `comfortable` | `regular` |
  | `roomy` | `roomy` | `regular` |

  Choosing one writes both factors, and `zui_design.densityOf` names the
  one the factors make, or null, shown as "Custom": at `snug`, `airy` or
  a text size of its own. Every density keeps the design's text size, so
  naming one changes no text that today's densities leave alone.

- **A container's padding is balanced.** A part that pads both axes pads
  the larger at most twice the smaller, at every spacing step and text
  scale (a text scale multiplies both). The unequal pairs of tiers the
  default's containers pad by, horizontal then vertical, are `s` and
  `xs` (a tooltip, a slider's bubble, a menu's section), `m` and `s` (a
  navigation heading, the command palette's heading, a graph node), `l`
  and `m` (a group box's body, a banner, a toast) and `xl` and `xxl` (an
  empty state), and every design's table keeps each pair within 2:1 at
  every step. `zui_design.auditPaddingBalance` finds a component's part
  outside it in the resolved tokens, as a `padding_balance` finding. A
  part that declares one axis only has no ratio to hold, the other axis
  being a height, a line or a neighbor's: a control or a row (buttons,
  fields, tabs, segments, chips, list, tree and table rows, menu items,
  the toolbar, the status bar), where the height of its `ControlSize`
  centers the label; a mark in a line of text (badges, shortcuts, a time
  field's segments, a stepper's value, a code view's gutter and level
  tags, a toolbar's separator); a line of text between gaps (a divider,
  a group box's title and description); and a stack (the toast stack, a
  property row). `zui_widgets`' tests name each, and fail when a part
  that pads one axis is not named.

- **Control heights and icon sizes** come from a `ControlSize` at the
  spacing step, and under `Preferences.pointer = .coarse` no height is
  below 44:

  | `ControlSize` | height: compact | snug | comfortable | airy | roomy | icon: compact | snug | comfortable | airy | roomy |
  |---|---|---|---|---|---|---|---|---|---|---|
  | `small` | 24 | 26 | 28 | 30 | 32 | 12 | 14 | 16 | 16 | 16 |
  | `medium` | 28 | 32 | 36 | 40 | 44 | 16 | 18 | 20 | 22 | 24 |
  | `large` | 36 | 40 | 44 | 48 | 52 | 20 | 22 | 24 | 26 | 28 |

- **Floors no spacing breaks:** a part with `target = .pointer` is hit
  across at least 24 units on each side, with `.touch` (or
  `Preferences.pointer = .coarse`) at least 44: `Tokens.target_floors`,
  which `Look.hit_size` gives the part to declare as its `hit_size`
  (§11.1). The floor grows what the pointer hits, not what is drawn: a
  part the widgets size to the floor, a check box's row, a radio, a
  link, a chip's close, a toast's or a banner's action and close, is
  drawn at `zui.design.pointer_floor`, 24, under a coarse pointer too. A
  scrollbar's strip lies over its content, so it takes the pointer
  across 24 whatever the pointer, and the handle its thumb turns into
  under a finger across 44 (§19.2). The focus ring keeps at least its 2
  units, drawn 2 units outside the part's edge.

- **At a distance** *(planned: `33-adaptive:09-steady-route`)*.
  `zui_design.resolveAt(design, preferences, distance, viewport, *tokens)`
  is `resolve` for a context that includes more than one viewing
  distance, given `ui.distance()` and `ui.viewport()`; with `.desk` the
  only one included it is `resolve` and nothing more.

  | | `hand` | `desk` | `room` |
  |---|---|---|---|
  | every length and type size | × 1 | × 1 | × `distanceScale` |
  | the focus ring's least width | 3 | 2 | 4, before the scale |
  | the least target | 44 | the pointer's | 44, before the scale |
  | the least spacing step | the user's | the user's | `comfortable` |

  `zui_design.distanceScale(distance, viewport) f32` is 1 but at `room`,
  where it is the smaller of width ÷ 960 and height ÷ 540, kept between
  1 and 4: a television is designed for as 960 by 540 units, which one
  that scales for itself already reports. It is resolved again when the
  distance changes, and at `room` when the viewport does.

- **Text scale reaches spacing by half:** a part that draws text pads by
  its tier × (1 + (text_scale − 1) / 2), so large text has room without
  the layout outgrowing the window. The text size factor does not reach
  it, since spacing is a factor of its own.

- **A control holds its line of text.** Past a text scale of 1 a
  control's height is the tallest line a control is labelled in, at that
  scale, and the room its height leaves around that line at 1, scaled as
  padding is, rounded to a whole unit; its label is centered. No height
  falls below the table's, or a coarse pointer's 44. At 2, in the
  default design:

  | `ControlSize` | compact | snug | comfortable | airy | roomy |
  |---|---|---|---|---|---|
  | `small` | 40 | 43 | 46 | 49 | 52 |
  | `medium` | 46 | 52 | 58 | 64 | 70 |
  | `large` | 58 | 64 | 70 | 76 | 82 |

  At 1 and below every height is the table's. `Tokens.control_heights`
  holds the result and `Tokens.control_height_growth` what the text
  scale and a coarse pointer added, which a check box, a radio's circle,
  a switch, a badge and a scroll thumb do not grow by, so under a coarse
  pointer they draw at a fine pointer's size and are hit across the
  touch floor (§11.1). A calendar's day, a square, grows only to its
  line and the pointer's target floor, so a week fits its popover, and
  so does a button that steps a time picker's segment. The space that
  centers a line's ink is no part of its height here: where it does not
  fit, the label reaches as far past both ends of its box (§8.2).

### 18.6 Typography

- **Sizes from a scale.** `Design.type` gives a ratio (1.2 by default),
  the body size (15), and a font for regular, strong and monospace text,
  and optionally an `italic` and a `strong_italic`. Each `TypeRole` is a
  step of the scale: `caption` −2, `label` and `label_strong` −1, `body`
  0, `title` 1, `headline` 2, `display` 4. `label_strong`, `body_strong`
  and the headings from `title` up are in the strong font; `code` and
  `numeric` are body in monospace and tabular figures.

- **Families by purpose** *(planned:
  `12-font-system:11-fonts-by-purpose`)*. A design names its families by
  what they are for: `body`, `heading` and `mono`, in place of the
  regular, strong and monospace fonts, each with the weight of its
  strong text, beside any an application adds. A screen names a role, or
  a role's size in a family at a weight and slant, never a font or a raw
  size, so changing a family's files changes every text of that purpose,
  and a call the new files cannot serve does not compile. Where the user
  chose another typeface, a weight it lacks takes the nearest it has. A
  size outside the scale is a text style the design names, such as a
  badge's, scaled with the user's text as a role is.

- **Italics for emphasis.** `Tokens.italic_text_styles` gives each role
  its style in the italic of its font: `italic` for a role in the
  regular font, `strong_italic` for one in the strong font, and the
  monospace font itself for `code` and `numeric`. Where the design gives
  no italic font, a role's italic is its upright style; an italic whose
  face is not given is sized by its upright font's face.

- **Set by the face.** Sizes are scaled so the body face's x-height
  (`zui_glyphs.FontMetrics.x_height`) is the design's, so two faces at
  the same role look the same size. `Design.type.x_height` is body
  text's x-height, 6 by default, Atkinson Hyperlegible's at 15. Each
  font whose face `Design.type.faces` gives, as
  `zui.design.FaceMetrics.of(text.fontMetrics(font).?)`, is sized to it;
  a font whose face is not given is set at the body size.

- **The face is a factor.** Where `Design.type.typefaces` is given,
  every role is set in the fonts of `factors.face`'s `Typeface` and
  sized by its faces: `application` the application's text face,
  `monospace` its monospace face in every role and weight, `comic_neue`
  `zui_fonts`' Comic Neue, which has no italic. A face whose typeface is
  null is set in `application`'s, and `zui_appearance` offers only the
  faces given one.

  ```zig
  const typefaces: zui.design.Typefaces = .init(.{
      .application = .{ .fonts = .{ .regular = @intFromEnum(FontId.atkinson_regular), .strong = @intFromEnum(FontId.atkinson_bold), .monospace = @intFromEnum(FontId.liberation_mono) } },
      .monospace = .{ .fonts = .{ .regular = @intFromEnum(FontId.liberation_mono), .strong = @intFromEnum(FontId.liberation_mono), .monospace = @intFromEnum(FontId.liberation_mono) } },
      .comic_neue = .{ .fonts = .{ .regular = @intFromEnum(FontId.comic_neue), .strong = @intFromEnum(FontId.comic_neue_bold), .monospace = @intFromEnum(FontId.liberation_mono) } },
  });
  app_design.type.typefaces = &typefaces;
  ```

- **Line height** falls with size, from 1.5 at 14 and below to 1.15 at
  40 and above, and is rounded to the 4-unit grid.

- **Tracking** is +1% of the size at 12 and below, none at 16, and −2%
  at 32 and above, between them in proportion.

- **Text scale by role.** A role's size is multiplied by `text_scale` to
  a power of 1 from `caption` to `body`, falling in proportion to the
  step to 0.5 for `display`, so body text doubles at 200% and headings
  do not outgrow the screen.

- **Text size is not the text scale.** The factor `text_size` is a step
  about the design's body size, each step 1.125 times the one before, a
  ratio exact in binary, and it multiplies every role alike:

  | `TextSize` | `smallest` | `smaller` | `regular` | `larger` | `largest` |
  |---|---|---|---|---|---|
  | times the body size | 0.790 | 0.889 | 1 | 1.125 | 1.266 |

  A role's size is its face's body size × ratio^step × 1.125^`text_size`
  × `text_scale`^power. `text_scale` is a need, the system's or the
  user's; no preset and no density touches it, so a compact density
  never shrinks the text of someone who asked their system for larger,
  and choosing a design or a density leaves a text scale of 1.5 at 1.5.
  The measure follows the body size the text size gives.

- **Measure.** `Tokens.measure` is the width of 66 average characters of
  body text, for a column to cap its width at.

### 18.7 Shape

The rules below for nesting, a full radius and a chamfer's cut are the
interim until §22's *One corner system* is settled.

- **A family and a size.** `zui.CornerShape` is `round` (circular arcs),
  `continuous` (a superellipse, with no break in curvature where the
  corner meets the side) or `chamfer` (a 45° cut);
  `Decoration.corner_shape` sets it for an element's four corners.
  `Design.shapes` maps each `ShapeRole` to a `CornerSize`.

  Both are factors. `factors.corner_shape` is the family, and
  `factors.corner_radius` the `control` role's `CornerSize`.
  `Design.shapes` gives each role's size at the design's presets, so
  every other role keeps its distance from the control's: a role is
  moved by `corner_radius` less `shapes.get(.control)`, held at `square`
  and `bubble`, which moves them together. A design whose
  `factors.corner_radius` is not its `shapes.get(.control)` fails to
  compile (§18.12).

  | `CornerSize` | radius |
  |---|---|
  | `square` | 0 |
  | `sharp` | 2 at `compact`, 4 otherwise; *(planned)* 2 at the `compact` spacing step, 4 at every other |
  | `smooth` | 8 |
  | `soft` | 16 |
  | `bubble` | half the shorter side |

  The radius is a `round` or `continuous` corner's. A `chamfer`'s cut is
  that radius times `zui_design.chamfer_cut_per_radius`, √(2 − π/2),
  about 0.655, so the cut takes away the same area as a round corner of
  that radius and the two read as the same size;
  `zui_design.cornerRadiusIn(shape, size, spacing)` gives either, and
  `Tokens.corner_radii` holds it. `bubble` is a pill in every shape.

- **Elevation.** Each `Elevation` is one shadow, since an element draws
  one, and a rim `outline_width` wide in the `rim` role. Its shadow is
  the `shadow` role at the level's alpha, denser in dark, where height
  reads mostly from a lighter surface and the lit rim:

  | `Elevation` | for | surface | offset | blur | spread | alpha: light | dark |
  |---|---|---|---|---|---|---|---|
  | `raised` | a card | `surface_raised` | 0, 1 | 3 | 0 | 0.10 | 0.32 |
  | `floating` | a menu, a popover, a tooltip | `surface_overlay` | 0, 6 | 16 | −2 | 0.12 | 0.42 |
  | `modal` | a dialog, a toast | `surface_overlay` | 0, 12 | 32 | −4 | 0.16 | 0.50 |
  | `topmost` | a command palette, a dragged row | `surface_overlay` | 0, 20 | 48 | −6 | 0.20 | 0.58 |

- **Border width** is a factor from none:

  | `BorderWidth` | `outline_width` | `state_outline_width` | `focus_ring_width` |
  |---|---|---|---|
  | `none` | 0 | 1 | 2 |
  | `thin` | 1 | 1 | 2 |
  | `medium` | 1.5 | 1.5 | 2.5 |
  | `thick` | 2 | 2 | 3 |

  `Tokens.outline_width` is the factor's: an outline in `outline_muted`
  or `rim`, which marks only an edge, an elevation's rim and a divider
  follow it down to none, and a width of 0 draws no border. Every other
  outline shows a state and is drawn at `state_outline_width`, the wider
  of the factor's and 1: one in a role with a contrast target (§18.4:
  `outline`, `focus`), and one in a role such as `accent` or
  `on_surface` that marks a selected radio, swatch or node, which would
  vanish at none though its role has no target of its own. The focus
  ring is the wider of 2 and `state_outline_width` + 1, so it never
  reads as a border; its offset stays 2. A need wins: at a contrast of c
  every outline is at least c wide, so at 1 none is narrower than 1. A
  widget's own widths (a checkbox's 1.5, a slider thumb's 2) are
  multiples of `state_outline_width` or `outline_width` that keep their
  ratio at `thin`, so at `thin` every command is what it was; a selected
  radio's ring is its border and 4 more, the dot it leaves its fill, and
  the lines drawn with data, a chart's grid, a tick, a baseline, keep 1.

- **Emission clamps** each corner to half the element's shorter side, so
  `bubble` is any radius that large.

- **A chamfer keeps its sides.** On a part still drawn `chamfer`, each
  cut is held to `CornerShape.chamfer_cut_share_of_shorter_side`, a
  third of the part's shorter side, so at least a third of every side
  stays straight between two cuts and a small part never turns into a
  diamond. `CornerShape.radiusIn(radius, bounds)` fits a radius so, and
  emission draws, nests, rings and reports (`frame.drawnCornerRadius`)
  every part by it, so every renderer and the clearing of children
  agree. `round` and `continuous` are only clamped. The rule and the
  share are the owner's to judge in the review.

- **A fully round part is round.** A part whose every corner that is not
  square reaches half its shorter side is drawn `round`, whatever its
  shape: a square part is a circle and a long one a capsule, since a
  `continuous` corner smooths a corner and a `chamfer` cuts one, and
  such a part has none left. `CornerShape.drawnAt(radius, bounds)` says
  which shape a part is drawn in, and emission and the drawing stage
  both apply it, so every renderer agrees, and a shape a renderer does
  not draw is not lowered there. It decides before nesting: a ring
  around a round part, and a part nested in or around one, follow it as
  `round`. A ring keeps its element's shape otherwise, even where it
  grows past half its own side and is clamped. A part whose four corners
  are not all full, such as one with a single small corner, keeps its
  shape.

- **Nested corners are concentric.** A part inside a rounded part keeps
  the same gap to it all the way round the corner. Across a gap g, a
  corner's radius changes by g × its family's factor,
  `CornerShape.radiusPerGap`: 1 for `round`, 1 + 2^−¼, about 1.84, for
  `continuous`, and 2 − √2, about 0.59, for `chamfer`, which moves the
  cut parallel to itself. The gap at the corner's 45° point is then the
  gap along its sides: everywhere for `round` and `chamfer`, whose
  offsets are curves of their own family, and at 45° for `continuous`,
  whose offset is not a superellipse. A ring, a border with an `offset`,
  follows its element's corners by the same factor, and a square corner
  stays square. Across corners of two shapes, as around a round part in
  a `continuous` design, the outer radius is (g × (1 − 1/√2) + r × the
  inner shape's inset at 45°) ÷ the outer's, `CornerShape.radiusAround`,
  and inward `CornerShape.radiusWithin`, which keep the same gap at 45°.

- **The corner size is a target.** A role's `CornerSize` is the radius
  the innermost parts take: a control, a list's item, a chip, a focus
  ring round them, each held to half its shorter side. A part around
  them is as round as they make it.
  `Decoration.nested_corners = .{ .lead = .children }` (behind
  `Features.nested_corners`) gives each corner the drawn radius of the
  decorated child that leads it plus the gap between them, by the factor
  above. The child nearest a corner, by the farther of its two insets,
  leads it when it lies against the part's padding on both of the
  corner's sides; a child not painted at rest there, such as a row, is
  looked through to its own children, against its own padding. A corner
  no child leads, or whose nearest child is text, an icon or square,
  keeps the part's `corner_radius`, its target. Either way every other
  child holds the corner to the largest radius that stays clear of it,
  so no child crosses the curve, and a corner whose `corner_radius` is 0
  stays square. Children away from a corner decide nothing there. With
  the feature on, `Tokens.look` asks this of every part of the
  `container` and `popup` roles that declares padding, so a card, a
  menu, a dropdown's list and the command palette enclose what they hold
  at every corner size. With it off, such a part's radius is held to
  what its least padding p keeps clear, `radiusClearing(p, p)` (about
  3.41 p for `round`, 6.29 p for `continuous` and 2 p for `chamfer`), so
  no child crosses its curve. Its padding never grows for the corner, so
  the layout is the same at every corner size. `Tokens.corner_radii`
  holds each role's target.

- **Corners hold still.** Whether a child leads does not change with its
  state: only a child painted at rest leads, and around one painted only
  while hovered, pressed, focused or selected, such as a menu's item, a
  corner keeps its target in every state. `Tokens.look` marks each part
  with a shape and neither a surface nor an outline at rest, and a
  component copies the mark, `nested_corners`, from its look into its
  element. A selected item is often a part of its own with a surface, so
  its component gives it the unselected part's mark.

  An application's own element that gains a fill or an outline in some
  state declares it, in every state, because a frame sees only what the
  element paints now:

  ```zig
  ui.box(.{ .id = id, .interactive = true, .decoration = .{
      .background = if (ui.hovered(id)) hover_color else null,
      .corner_radius = .all(8),
      .nested_corners = .{ .lead = .itself, .painted_at_rest = false },
  } });
  ```

  Without the declaration the fill counts as painted at rest: it leads
  while it is painted, so the corners of the part around it move on
  hover and move back after. With it, the element keeps its own
  `corner_radius` and is looked through, by the part around it and by a
  part within it that follows its parent. `painted_at_rest` goes with
  any `lead`, and a wrong one only chooses the other of the two radii: a
  part painted at rest that says false does not lead, and one that
  paints nothing has no corners to lead with, whatever it says.

  A border with an `offset` and nothing inside it is taken for a focus
  ring and never leads, unless `nested_corners` says the element is
  painted at rest, as `Tokens.look` does for a part that has only an
  outline.

- **An override.** A child that names its own radius, in units or from
  another role's corner size, keeps it, and the part around it nests
  around it. A child that follows its parent (`.lead = .parent`, below)
  inside a part that encloses counts as its `minimum`, so the two agree.

- **The families' curves.** Within a corner's radius along both sides,
  `round` is the quarter circle, `continuous` the quarter superellipse
  |x|⁴ + |y|⁴ = radius⁴, which meets each side with no curvature, as the
  side has none, and `chamfer` the straight cut between the two sides'
  points. A border's inner edge, or a shadow's spread, moves a chamfer's
  cut parallel to itself.

- **Renderers declare their shapes.** `Config.corner_shapes` is the set
  the renderer draws, its `zui_corner_shapes`, `round` alone by default
  and always with `round`. A command carries its shape, `corner_shape`,
  only when that set holds more than `round`; otherwise the field is
  `void`, and `zui.cornerShapeOf(payload)` reads either as a
  `CornerShape`. A shape a renderer does not draw is drawn round, and
  lowered (§13.3). Square corners, of radius 0, have no shape to draw,
  so they are never lowered.

- **Inward.** `Decoration.nested_corners = .{ .minimum = 2 }`, whose
  `lead` is `.parent` by default, gives each corner the radius that is
  concentric with its parent's, in place of its own `corner_radius`: for
  a part whose parent leads, such as one inside a card that names its
  radius. The parent is the nearest ancestor painted at rest, so a row
  or column that only lays children out is passed over; an element with
  none sits in the window's square corners. Its inset is the child's
  distance from that corner of the parent, along the farther axis, as
  laid out, so a child that does not reach a corner does not follow it.
  It takes the parent's drawn radius less the inset times its family's
  factor, down to `minimum` (0 by default), with no other floor; past
  the parent's radius, a corner takes `minimum`. Emission resolves both
  directions, since only it knows the boxes: a part that encloses reads
  its children's drawn radii ahead of drawing them, and a parent that is
  nested itself resolves first. `frame.drawnCornerRadius(index)` reads
  the radius an element was drawn with. With the feature off the field
  holds nothing and `Decoration` keeps its size; declaring it is a
  compile error,
  `"zui: Decoration.nested_corners needs Config.features.nested_corners = true"`.
  A field's coercion can raise no custom error, so the message is the
  name of the field's type, which appears inside Zig's own error for the
  struct initialization. With the feature on, `Ui.Decoration` is the
  context's own type (§10.1), so a `zui.Decoration`, such as a look's,
  is copied into it field by field.

  ```zig
  const look = tokens.look(Card, .container, .idle).decoration; // .nested_corners = .{ .lead = .children }
  ui.open(.{ .id = .of("card"), .decoration = .{ .background = look.background, .border = look.border, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape, .nested_corners = look.nested_corners }, .layout = .{ .padding = .all(tokens.space(.m)) } });
  defer ui.close();
  ui.box(.{ .id = .of("thumbnail"), .decoration = .{ .background = thumbnail_color, .corner_radius = .all(6) }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(120) } } }); // the card's top corners: 6 + m
  ```

### 18.8 Seeing every permutation

**The axes** a component is seen under: theme, contrast, density, text
scale (1, 1.5, 2), color adjustment, reading direction, corner
preference, border width, transparency, each `WidgetState`, and its
content.

With the factors and the dials, `Axes` is, in this order:

| Axis | Values | Of |
|---|---|---|
| `theme` | `light`, `dark` | the need |
| `contrast` | `normal`, `high` | the dial's ends, 0 and 1 |
| `spacing` | `compact`, `comfortable`, `roomy` | the factor's steps the densities name |
| `text_scale` | 1, 1.5, 2 | the need |
| `color_adjustment` | each `ColorAdjustment` | the need |
| `direction` | left to right, right to left | the language |
| `corners` | `sharper`, `as_designed`, `rounder` | `corner_radius` one step either side of the design's preset |
| `border_width` | `none`, `thin`, `thick` | the factor |
| `transparency` | `translucent`, `opaque` | the dial's ends, 1 and 0 |
| `state` | each `WidgetState` | |

`text_size` is no axis, since a text scale of 1.5 is larger than its
largest step and its smaller steps only shrink text; nor are `face`,
whose fonts are the application's, `corner_shape`, which moves no layout
and no color, or the accent and the page, which arrive at run time and
are repaired (§18.4). A value between a dial's ends is checked by the
tests of `zui_design`, not seen in the review. Nor is a device an axis:
the device lab *(planned: `33-adaptive:06-device-lab`)* runs a component
or a screen through profiles, each a whole set of the facts of §7.2 with
a size and a scale, so no stored key changes.

**Keys under a changed axis.** An item that renames an axis or a value,
or adds an axis, rewrites every stored key in the verdict files in the
same commit, in place, as
`11-polish:63-color-adjustments-and-high-contrast` did, so a verdict
stays with its permutation and its command hash decides whether it is
judged again. A renamed axis keeps its place: `density=` becomes
`spacing=`, and `reduced_transparency=false` becomes
`transparency=translucent` and `=true` `transparency=opaque`. An added
axis is written into each key at the value that draws what the key drew
before, in its place in `Axes`: `border_width=thin` after `corners=`.
`contrast=normal` and `=high`, and `corners=`, keep their spelling. No
parser reads a former name.

- **Content.** A component may declare `zuiPreviews`, the content it
  shows under review: short, long, empty, overflowing, right to left,
  large numbers. Without it, it is shown with what it is declared with.

- **Levels.**

  | Level | What | About |
  |---|---|---|
  | `glance` | the defaults, and the extremes designed to break things together: dark, dark at high contrast, compact at 200%, and all of them right to left; each further preview at the defaults and at every extreme | 5 per component, 2 more per preview |
  | `sweep` | one axis through its values, the rest at their defaults | 5 to 10 per axis |
  | `pairs` | a covering array: every pair of two axes' values in at least one permutation | 25 to 60 per component |
  | `full` | every combination, for the audit in CI | thousands |

- **The audit** (`zui_design.audit`) checks a finished frame's commands,
  not the declarations, so custom drawing is caught too: text against
  what is painted beneath it, the focus ring against its surroundings,
  hit target sizes, read from each element's hit region (§11.1), text
  cut short and overlapping controls, read from their drawn boxes, since
  grown regions may overlap and the nearer box takes the pointer. A
  frame does not say which part of a component an element is, so each
  `zuiDistinguish` pair is checked under every simulation in the
  resolved tokens, by `zui_design.auditDistinguished`, and each part's
  padding within 2:1 by `zui_design.auditPaddingBalance` (§18.5). Nor
  does it say which parts were meant to line up, so
  `zui_design.auditAlignment` takes what `zui_testing.findMisplacements`
  lists, which needs the frame declared a second time at a finer scale
  and the font system, and records each as a `misalignment`: a lone
  label or icon off the middle of its box by its ink, or too large for
  the box that centers it and further past one end than the other,
  neighbors in a row on two baselines or two middles, a column's labels
  that start apart, a part's insets that differ where its style gives
  them equal, and parts whose gaps, sizes or edges should agree, each
  allowed half a device pixel to either side. Nor does it say what is
  focused, so a focus ring is a border in the focus color. Each finding
  names its element, its check and the value, into room the caller
  gives, the rest counted as dropped. An image, a content stream or a
  material (§16.9) holds pixels the commands do not, so each may declare
  `stands_for`, a `ColorRange` of the darkest and the lightest color it
  shows (a material's is `material_stands_for` in its decoration): text
  over it is measured against each, and fails where either fails. Text
  and focus rings over one that declares none, or over a custom command,
  are not measured and not failed: `zui_design.auditListingUnmeasured`
  lists each in a second room the caller gives, so that no finding is
  not taken for every element measured. Nor does a frame say which
  colors were marked `.unchecked`, so `AuditOptions.unchecked` names
  them, each `UncheckedScope` a component's or a design's pins in one
  theme, with the element they are drawn in: text and focus rings inside
  that element, in one of its colors or directly over one, fail no
  contrast check, and `zui_design.auditListing` lists each in a third
  room with its reason and what it measured. The same color outside the
  element still fails, and so does a marked color drawn translucent or
  faded, whose drawn color is another. Inside the element, other text in
  the same color or on the same surface is listed too, never silently
  passed, so the caller names the smallest element that holds the marked
  ones.

- **Keys and hashes.** Each permutation has a `PermutationKey`: the
  component, its preview and every axis value, written
  `demo.Chip/long/theme=dark,contrast=high,…` and parsed back. Its
  command hash,
  `zui_design.hashCommands(frame.commands(), frame.textDecorations())`,
  is the same in Debug and release and on every target: each field
  little-endian at a fixed width, floats by their bits with `-0` and NaN
  made one, enums and union tags by name, and no padding or pointer.

- **Previews.** `zuiPreviews` is a struct literal of named previews, all
  of one type, such as
  `.{ .short = Content{ .label = "Save" }, .long = … }`. Previews of two
  types are a compile error:
  `"zui: demo.Chip.zuiPreviews.count is a u32, but .short is a demo.Chip.Content; every preview is the same type"`.

- **The review** (`apps/review/`) shows each permutation of a level with
  its axis values and its findings. **Y** accepts it, **N** flags it,
  **R** adds a remark, with a region dragged over the part it is about.
  Arrows step, `[` and `]` move between axes. Verdicts are kept in a ZON
  file in the application's repository, by key, each with its command
  hash. When the hash changes, the verdict is stale and the permutation
  is asked again, so an approved look is a golden for free.

- **The report**, in Markdown and as an HTML page with an image of each
  permutation, groups the flags and findings by component, then by the
  axis that brings them ("fails under deuteranopia in high contrast"),
  and names the token or part to change where it can be told.

- **In CI,** a build step fails on a permutation that is stale, flagged
  or failing the audit.

- **The workbench** is a mode of the review: one component in a grid of
  its glance permutations, restyled as its design file is saved, with a
  badge the moment a check fails. Its design file sets the factors, and
  the pins, as it sets any other field of `Design`:
  `.pins = .{ .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a2f3a) } } }`.

### 18.9 Surfaces by kind

A surface is described by what it is for, and its color follows: its
depth, how far it stands from the page; its tint and strength; and its
material. Text on it is an emphasis, solved against it.

```zig
pub const SurfaceKind = union(enum) {
    depth: Depth,       // neutral, at a depth: sunken, page, surface, raised, overlay
    tinted: Tinted,     // a tint at a strength, lying on the surface around it
};
```

- **Depth** places a neutral surface from the page by the rules of
  §18.4: `sunken` one step away from the viewer, `surface`, `raised` and
  `overlay` one, two and three steps toward them, where a step that
  would pass white stops and the rim tells the depths apart.

- **Tint and strength.** A tint is `neutral`, the accent, a status or a
  category, at a strength: `faint` and `subtle` are containers on the
  surface around them, `faint` half a step of the depths toward its text
  and `subtle` today's containers' tones; `strong` is a selection's;
  `solid` is a fill on its ramp, with text drawn on it. A tint at a
  strength no role names takes the rules of the accent's role at that
  strength, `secondary_container`, `accent_container`, `selection` or
  `accent`, on its own ramp.

- **Emphasis.** Text, icons and outlines on a kind are `regular`,
  `muted` or `accent`, each solved against the kind as the `on_*` roles
  are against theirs (§18.4). On a depth and on alternate rows they are
  `on_surface`, `on_surface_muted` and `on_surface_accent`, and one that
  misses its target there is a repair, a compile error at comptime. On a
  tinted kind `regular` is its `on_*` role, `muted` lies 0.3 of the way
  from it toward the kind and `accent` takes the accent's hue and chroma
  at its lightness; each is then moved in lightness to the nearest that
  meets its target.

- **Today's roles are names for kinds,** each resolving to the color it
  has now:

  | Kind | Role |
  |---|---|
  | `.depth = .page` | `background`, and `surface_chrome` |
  | `.depth = .sunken`, `.surface`, `.raised`, `.overlay` | `surface_sunken`, `surface`, `surface_raised`, `surface_overlay` |
  | neutral `faint` | `surface_alternate` |
  | neutral `solid` | `surface_inverse` |
  | accent `faint`, `subtle`, `strong`, `solid` | `secondary_container`, `accent_container`, `selection`, `accent` |
  | danger, warning, success `subtle`, `solid` | `*_container`, `danger`, `warning`, `success` |
  | a category `subtle`, `solid` | `Tokens.categories`' container and fill |
  | `regular`, `muted`, `accent` text on a depth | `on_surface`, `on_surface_muted`, `on_surface_accent` |
  | `regular` text on a tinted kind | its `on_*` role |

- **Two roles join them.** `surface_chrome` is a window's chrome, its
  title bar, rail, toolbar and status bar, at the page's depth so it
  stands a step from content on `surface`, in the chrome's material; it
  is `background`'s color while the material is opaque and nothing is
  pinned. `surface_alternate` is a list's or a table's alternate rows,
  half a step from `surface` toward its text, less than the step between
  two depths; at high contrast it stands at least as far from `surface`
  as at normal contrast, so the rows still show on black. `on_surface`
  and `on_surface_muted` are checked on both.

- **A kind no role names.** `Tokens.kinds` holds each kind's idle color
  and its text of each emphasis, resolved with the rest, so a part of an
  application's asks for one as a plain value,
  `tokens.kind(.{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } })`,
  and an extra role may declare one (§18.2).

- **Material** is opaque, translucent or blurred. A design says which of
  its chrome and its overlays may be which, `Design.materials`, with
  each one's alpha at a transparency of 1 and a blur's radius; every
  other surface is opaque. At a transparency of t and a contrast of c a
  translucent kind's tint has the alpha 1 − (1 − alpha) × t × (1 − c),
  so a need wins: at 0, or at a contrast of 1, every surface is opaque.
  A blurred one's `Look` carries a `zui.BackdropBlur` of its radius and
  that tint, which `DesignSkin` declares for a menu, a popover, a
  dialog, a dropdown's list, the command palette, a toolbar and a status
  bar; a renderer that does not blur draws the tint alone, listed as
  lowered (§13.3), so the tint alone must pass.

- **Solved against the worst backdrop.** Text on a translucent kind
  meets its target composited over black and over white, within the
  window as over the system's material: an image may lie beneath, every
  scheme's palette already holds white and near black, and any other
  color lies between them. Each emphasis, `on_danger_container`, which a
  menu's destructive item draws on the overlay, and `focus`, whose ring
  stands outside its control on whatever is there, moves in lightness
  away from the surface until it does. The tint's alpha is raised to the
  floor that makes that possible, or that a pinned text needs, and the
  raise is returned in `Repairs` as `.material`, with the alpha asked
  for and the one drawn; it never fails to compile, and text moved for a
  translucent surface is no repair. A surface pinned `.unchecked` stays
  as given. Where the host shows the system's material
  (`Environment.system_material`), the chrome lets it through: a bar
  draws its tint alone, since the system blurs its own.

- **A backdrop with bounds.** `Preferences.beneath_chrome` is the range
  of colors that may lie beneath `surface_chrome`, in place of black and
  white, for an application that lays its chrome on the system's
  material and on nothing else; it passes
  `Environment.system_material_range` (§16.3). Null, its default, is any
  color, and an overlay keeps black and white whatever it says, since
  content lies beneath one. With a range, the roles above and
  `on_success_container` and `on_warning_container`, which a page draws
  on it bare, are solved to an Lc 5 past their target, the room
  translucent cards take, one within another. The audit measures the
  same way: `AuditOptions.page_stands_for` is a range the page may come
  to, in place of the one color `page_background`, and text and the
  focus ring are measured over both its ends.

- **One material behind a whole window.** An application whose root
  paints `surface_chrome` over the system's material, so that its bars
  and its page are one surface, sets `DesignSkin.on_window_material`: a
  toolbar and a status bar then draw no surface and no line of their
  own, since a second tint would show as a seam, and a card and a group
  box draw `cardSurface`, a translucent color that composites over the
  page to the card's own, or its nearest, with no shadow, which would
  darken it from beneath. Popups, fields and controls keep their
  surfaces.

### 18.10 Settings as data

`zui_design.settings` describes each factor and need, and the names read
from them, so a module draws every setting from the description and a
setting described later reaches every panel with no edit there.

```zig
pub const Setting = enum {
    design, density,
    theme, page, accent, contrast, transparency, color_adjustment,
    adjust_theme_colors, color_filter, color_filter_strength,   // planned: 17-draw:09-color-filter
    spacing, pointer, corner_shape, corner_radius, border_width,
    idiom,                                                      // planned: 33-adaptive:02-device-facts
    text_size, text_scale, face,
    motion_style, motion_target, reduced_motion,
};
pub const SettingKind = enum { few, many, steps, range, color, on_off };
pub const SettingGroup = enum { presets, color_and_theme, size_spacing_and_shape, text_and_layout, motion_and_performance };

pub fn SettingDescription(comptime Value: type) type {
    return struct {
        pub const Chosen = Value;                  // its choice's type, without the `?`
        kind: SettingKind,
        group: SettingGroup,                       // what a person wants to change
        is_need: bool = false,                     // the user's alone: no design sets it, and it wins over one
        follows_system: ?*const fn (environment: *const zui.Environment) ?Value = null,  // what a null choice reads; null where the system says nothing
        named_from: []const Setting = &.{},        // a name read from these, "Custom" when they match none
        range: [2]f32 = .{ 0, 1 },                 // a range's ends
    };
}

pub const settings = .{ .design = SettingDescription(usize){ .kind = .many, .group = .presets, .named_from = … }, … }; // a field per `Setting`
pub fn ValueOf(comptime setting: Setting) type
pub fn descriptionOf(comptime setting: Setting) SettingDescription(ValueOf(setting))  // @field(settings, @tagName(setting))
```

Until `17-draw:09-color-filter`, `Setting` names none of the filter's
three. `follows_system` is a pointer to a function, so a description is
a value a panel can hold at run time.

- **The kinds**, and the control `zui_appearance` draws for each: a
  choice among few, an enum of up to four tags, as a `choice` (§19.2), a
  segmented control when its words fit and a dropdown when not; a choice
  among many, as a dropdown; steps, as a slider with a stop at each; a
  range, as a slider between its ends; a color, as swatches with a
  picker in a popover; and on or off, as a switch.

  | Setting | Group | A need | Kind | Value | Follows the system | Named from |
  |---|---|---|---|---|---|---|
  | `design` | presets | | many | an index into the designs the application offers | | every factor |
  | `density` | presets | | few | `Density` | | `spacing`, `text_size` |
  | `theme` | color and theme | yes | few | `Environment.Theme` | `Environment.theme` | |
  | `page` | color and theme | yes | color | `zui.Color` | | |
  | `accent` | color and theme | | color | `zui.Color` | `Environment.accent`, else the design's | |
  | `contrast` | color and theme | yes | range, 0 to 1 | `f32` | 1 at `high`, 0 at `normal` | |
  | `transparency` | color and theme | yes | range, 0 to 1 | `f32` | 0 under reduced transparency, else 1 | |
  | `color_adjustment` | color and theme | yes | many | `ColorAdjustment` | | |
  | `adjust_theme_colors`, `color_filter`, `color_filter_strength` | color and theme | yes | on_off, few, range | `bool`, `zui.ColorFilter.Scope`, `f32` | | |
  | `spacing` | size, spacing and shape | | steps | `Spacing` | | |
  | `pointer` | size, spacing and shape | yes | few | `Pointer` | `.coarse` where `Environment.pointing.fine` is false | |
  | `corner_shape` | size, spacing and shape | | few | `CornerShape` | | |
  | `corner_radius` | size, spacing and shape | | steps | `CornerSize` | | |
  | `border_width` | size, spacing and shape | | steps | `BorderWidth` | | |
  | `idiom` | size, spacing and shape | yes | few | `zui.Idiom` | `zui.idiomOf(environment)` | |
  | `text_size` | text and layout | | steps | `TextSize` | | |
  | `text_scale` | text and layout | yes | range, 0.5 to 2 | `f32` | `Environment.text_scale` | |
  | `face` | text and layout | | few | `Face` | | |
  | `motion_style` | animation, motion and performance | | few | `MotionStyle` | | |
  | `motion_target` | animation, motion and performance | | steps | `MotionTarget` | | |
  | `reduced_motion` | animation, motion and performance | yes | many | `zui.ReducedMotion` | `all` where `Environment.reduced_motion` is true, else `none` | |

  The options of a motion setting name what the user will see:
  `reduced_motion` reads "All", "No slow ones", "Quick ones only" and
  "Off" from `none` to `all`, and `motion_style`'s `none` reads
  "Instant" (§19.17).

  `page` follows no system: null is the design's page, whose first
  choice reads as the design's own. Choosing `theme`, or setting it back
  to the system's, writes `page` null.

- **The groups** say what a person wants to change, and what
  accessibility needs sits in the group it concerns: `presets`,
  `color_and_theme`, `size_spacing_and_shape`, `text_and_layout` and
  `motion_and_performance`. `Setting`'s order is zui's order in a panel,
  the groups one after another.

- **A need is a fact of its own.** `is_need` marks a setting only the
  user makes: no design sets one, and it wins over the design (§18.3).
  It places nothing on a page.

- **`idiom` offers what the build includes.** Its control lists the
  idioms of `Config.idioms`, and in a context with one, a panel leaves
  its row out.

- **Every field is described.** A field of `Factors`, or of `Choices`
  but `factors` and `kept`, with no description fails the build, naming
  it (§18.12), so the description is where a factor or a need joins.

- **A setting that follows the system** shows "System" first, with what
  the system says; choosing it writes null. Beside a range, steps or a
  switch it is a checkbox that overrides the control without moving it,
  and `Choices.kept` has a field for the setting (§18.3).

- **A name read from others** shows "Custom" while they match none, and
  choosing a name writes them (§18.3).

### 18.11 What the build proves *(planned: `11-polish:66-colors-from-bases` to `11-polish:75-pinned-colors`)*

- **At comptime,** a design resolved with `comptime zui_design.resolve`
  is checked in what it is resolved with, and a repair its own seeds,
  bases, pins or presets need fails the build with the lightness that
  passes (§18.4). `zui_themes`' checks, and `zui_design.default`'s,
  resolve every shipped design at each named density, in light and in
  dark, at both ends of the contrast dial and of the transparency dial,
  and under each color adjustment, so each is proved in every
  combination of those ends.
- **At run time,** a value between a dial's ends, a step no density
  names, and anything a user chose, the accent, the page or a color
  adjustment, is repaired and returned in `Repairs`, as a chosen accent
  is, and never fails, even when it is resolved at comptime.

### 18.12 Compile errors *(planned: `11-polish:66-colors-from-bases` to `11-polish:75-pinned-colors`)*

For a design declared as `demo.design` and roles declared as
`demo.Roles`, each pinned by a compile-error case:

- a design whose corner radius is not its control's, from `resolve`:
  `"zui_design: demo.design's factors.corner_radius is .smooth, but its shapes.control is .sharp; give the control the size its factors preset"`;
- a page on the wrong side of the turn:
  `"zui_design: demo.design's light page is L 0.52, darker than the turn at L 0.70; give a light page at L 0.70 or above"`,
  and
  `"zui_design: demo.design's dark page is L 0.74, at or above the turn at L 0.70; give a dark page below L 0.70"`;
- a dial outside its range, resolved at comptime:
  `"zui_design: Preferences.contrast is 1.5; a dial is from 0 to 1"`
  (`Preferences.transparency` for the other);
- a material out of range:
  `"zui_design: demo.design's materials.chrome has an alpha of 1.2; give one above 0 and at most 1"`,
  and
  `"zui_design: demo.design's materials.overlay blurs by a radius of 0; give one above 0, or make it .translucent"`;
- pins:
  `` "zui_design: demo.design pins `brnad`, which is neither a zui.design.ColorRole nor a role of demo.Roles" ``
  (`which is not a zui.design.ColorRole` with no extra roles);
  `` "zui_design: demo.design pins `surface` twice" ``;
  `` "zui_design: demo.design's pin of `surface_raised` is `.unchecked` but gives no reason" ``;
  for a pair both of whose roles are pinned,
  `` "zui_design: demo.design's on_brand on brand is Lc 58 in light, needs 75, and both are pinned; give one another color, or mark its pin `.unchecked` with its reason" ``;
  for a pinned surface no lightness of its text passes on,
  `` "zui_design: demo.design's on_surface on surface_raised is Lc 76 in dark high contrast, needs 90; surface_raised is pinned, and no lightness of on_surface passes with it; give surface_raised another color, or mark its pin `.unchecked` with its reason" ``;
  for an extra role pinned on a built-in role,
  `` "zui_design: demo.design's chart_line on surface is Lc 11 in light, needs 75; chart_line is pinned, and surface, which every component shares, does not move for it; give chart_line another color, or mark its pin `.unchecked` with its reason" ``;
  and a pin whose partner moves fails with the message of a seed's miss,
  `"zui_design: demo.design's on_surface on surface_raised is Lc 72 in dark, needs 75; on_surface at L 0.98 passes"`;
- a factor or a need without a description, from `zui_design` itself:
  `"zui_design: zui.design.Factors.border_width has no description in zui_design.settings"`
  and
  `"zui_design: zui_design.Choices.pointer has no description in zui_design.settings"`;
- choosing a design through `choose`:
  `"zui_design: choose cannot choose a design; resolve that design and set Choices.factors to null"`;
- an extra role's kind:
  `` "zui: demo.Roles gives `panel` both a pair in zuiPairs and a kind in zuiKinds; give it one" ``,
  `` "zui: demo.Roles.zuiKinds names `logo`, which is not a role of demo.Roles" ``,
  and
  `"zui: demo.Roles.zuiKinds.panel must be a zui.design.SurfaceKind, got comptime_int"`;
  a role with neither keeps
  `` "zui: demo.Roles.zuiPairs gives no pair for `on_brand`" ``;
- and `zui_appearance`'s, in §19.17.

---

## 19. Modules

Every module is a default built on the public API. Each names what it
rides on, so an application that replaces it knows what to implement.

### 19.1 `zui_async`: the default sources

| Source | For | Producers | Delivery |
|---|---|---|---|
| `Latest(T)` | the newest value only: battery, sync state, progress | one | `?T` if a new one was swapped |
| `Stream(T, .{ .capacity, .producers })` | every item, in order: messages, log lines | one or many | the items swapped this frame |
| `Task(Result, .{ .Progress })` | one piece of work with a status | one run at a time | `?Status` if it changed |
| `KeyedLoads(Key, Result, .{ .capacity, .unread_frames_before_release, .owns_resources, .Progress })` | many keyed loads driven by demand: thumbnails, remote rows, search results per query | many | keys completed this frame, with status; relayed, also the keys loading, with progress, and abandoned loads that finished, which the loader changed between frames |

- **`Latest`** is a triple buffer and one atomic byte (middle index and
  a fresh bit). A publish exchanges the producer's back buffer with the
  middle one; a swap exchanges front and middle if fresh. The view reads
  the front buffer in place. Two publishes between swaps lose the first,
  so `Latest` holds plain data or handles the producer keeps alive. It
  works in the other direction too: the UI publishes what a worker
  swaps, as a stream's placement reaches its producer (§16.9.4).
- **`Stream`** is a bounded ring with a sequence per slot, its capacity
  a power of two. Many producers claim with a compare-and-swap on the
  head; one producer compiles to a plain store. A swap first releases
  the slots the previous frame read, then walks forward while slots are
  written, stopping without waiting at the first claimed but unwritten
  slot. Items are read in place, through an iterator, because they may
  wrap.
- **`Task`** is a `Latest` of its status plus run bookkeeping. The
  loader calls `begin(waker)` for a `Run`; the producer calls `progress`
  and exactly one `finish`. `begin` refuses while the previous run's
  final status is unswapped, which keeps it single-producer; restartable
  work is keyed. `CatalogTask.publishing(f)` adapts a plain function
  into one that finishes a `Run`, taking `f`'s arguments as one tuple.
  `clear` hands back an owned result once `frames_in_flight` frames have
  passed since it was last read. The loader can `abandon` a run, which
  the producer reads from `run.abandoned()`.
- **`KeyedLoads`** moves keys through *wanted* (`get` asked; `.idle`) →
  *loading* (the loader took it from `toStart`; `.running`) → *ready*
  (`.ready`/`.failed`) → *releasing* (unread too long; handed back by
  `toRelease`). `get` never starts work. Completions go through a ring
  sized by claims, so it can never overflow however rarely it is
  drained. A slot is reused only after its load's completion is swapped,
  so an abandoned load never completes the next one; safe builds keep a
  generation per load to catch one finished twice. An abandoned load
  still finishes, into `toRelease`. A value is never released before
  `max(unread_frames_before_release, frames_in_flight)` unread frames,
  computed rather than configured, so a texture is never freed under a
  frame in flight. `toRelease` exists only with `owns_resources`, and a
  forgotten release shows as a full source, not a leak. A key `get`
  cannot track for lack of space stays `.idle`, and the next frame
  reports the refusal. `Progress` must fit in a `usize`, checked at
  comptime, so a producer reports it with one atomic store on every
  target.
- **Costs:** a swap with nothing published is one atomic load; a publish
  is one copy and one atomic exchange; producer-side and reader-side
  atomics sit on separate cache lines; memory is fixed at comptime in
  the application's own struct.

```zig
// Keyed by a hash of the image's path; with owns_resources, textures come back through toRelease to be freed.
const ThumbnailLoads = zui_async.KeyedLoads(u64, DecodeError!Texture, .{ .capacity = 128, .owns_resources = true });
const CatalogTask = zui_async.Task(FetchError!*const Catalog, .{ .Progress = f32 });

const AppSources = struct {
    catalog: CatalogTask = .{},
    quotes: zui_async.Stream(Quote, .{ .capacity = 64, .producers = .many }) = .{},   // capacity: items published but not yet released
    thumbnails: ThumbnailLoads = .{},
};

fn declare(app: *App, ui: *Ui) void {
    switch (ui.source(.catalog).status()) {
        .idle, .canceled => widgets.label(ui, "Catalog not loaded"),
        .running => |fraction| widgets.progressBar(ui, .of("catalog_progress"), fraction),
        .ready => |catalog| catalogGrid(ui, catalog),
        .failed => |err| errorBanner(ui, err),
    }
    var quotes = ui.source(.quotes).items();
    while (quotes.next()) |quote| tickerRow(ui, quote.*);
}

fn catalogGrid(ui: *Ui, catalog: *const Catalog) void {
    const thumbnails = ui.source(.thumbnails);
    for (catalog.visibleItems(ui), 0..) |item, index| {
        widgets.asyncImage(ui, .indexed("thumbnail", index), thumbnails.get(item.path_hash));
    }
}

pub fn zuiLoader(app: *App, ui: *const Ui, io: std.Io) void {
    if (ui.framesSinceRead(.catalog) == 0 and app.sources.catalog.isIdle()) {
        if (app.sources.catalog.begin(app.waker)) |run| {
            app.work.async(io, CatalogTask.publishing(fetchCatalog), .{ run, .{ io, app.catalog_url } });
        } else |_| {}
    }
    var to_start = app.sources.thumbnails.toStart(app.waker);
    while (to_start.next()) |load| app.work.async(io, loadThumbnail, .{ load, io });
    var to_release = app.sources.thumbnails.toRelease();
    while (to_release.next()) |released| if (released) |texture| app.renderer.unload(texture) else |_| {};
}
```

Scrolling the grid stops asking for keys that scrolled away; after the
release window their textures come back through `toRelease` and running
loads are asked to abandon. Scrolling back within the window finds them
ready.

### 19.2 `zui_widgets`

`Widgets(Ui, Skin)` declares controls into a `*Ui`, styled by any type
that implements the skin contract
(`zuiStyle(part, state, environment) Style`, §16.7), so theme packs and
applications bring their own look without forking the widgets.
`widgets.style(ui, part, state)` asks the skin for an element that
should match a widget. The default skin, `zui_widgets.DesignSkin(Ui)`,
styles every control from `zui.design.Tokens` (§18), so the widgets
follow the theme, the contrast, the density, the text scale and the
color adjustment the tokens were resolved for.

| Widget | Edits | Returns |
|---|---|---|
| `button`, `iconButton` | nothing | clicked |
| `link` | nothing | followed; the application opens the URL through `open_url` |
| `checkbox`, `toggle` | `*bool` | toggled |
| `radioGroup`, `segmented` | any enum | changed |
| `numberStepper` | any integer or float | changed |
| `searchField` | `*EditableText` | `.{ changed, submitted }` |
| `chip` | `*bool` when selectable | `.{ toggled, closed }` |
| `slider` | any integer or float | changed |
| `textField`, `textArea` | `*EditableText` | `.{ changed, submitted }` |
| `dropdown`, `dropdownEnum` | `*usize`, any enum | changed |
| `slidingColumn` | `*usize`, the option in its middle | a `ColumnOutcome`: moved, chosen or cancelled |
| `choiceIndex`, `choice` | `*usize`, any enum | changed |
| `disclosure` | `*bool` | toggled |
| `label`, `labelWith`, `labeledRow`, `labeledRowWith`, `controlColumn`, `controlColumnWith` | nothing | nothing |
| `banner` | nothing | `.{ acted, dismissed }` |
| `badge`, `badgeCount`, `readout`, `spinner`, `skeleton`, `progressBar` | nothing | nothing |
| `emptyState` | nothing | its action chosen |
| `avatar`, `avatarStack`, `asyncImage` | nothing | nothing |
| `card` | nothing | clicked, when interactive |
| `divider`, `groupBox` | nothing | nothing |
| `scrollArea`, `scrollbar` | the scroll offset | nothing |
| `tabs` | any enum | changed |
| `navigationList` | `*usize` | changed |
| `breadcrumbs` | nothing | the crumb chosen |
| `tooltip` | nothing | nothing |
| `menu`, `contextMenu` | `*bool`, open | the `Menu` to declare items in while open; `Menu.item` returns chosen |
| `popover` | `*bool`, open | the `Popover` to declare content in while open |
| `dialog` | `*bool`, open | the `Dialog` to declare content and actions in while open |
| `toasts` | `*ToastQueue` | the tag of the toast whose action was chosen |

`card`, `scrollArea` and `groupBox` open a container: a card closes with
`ui.close()`, and the others with `end` on the value they return, which
declares what follows the content: the scroll area's scrollbars and edge
fades, the group box's description.

The scrollbar lies over the content's edge and takes no space. A strip
24 units wide takes the pointer there once a frame has measured that the
content overflows, whether or not anything of the bar is drawn: a click
pages toward it, a press held pages until the thumb is under the
pointer, and the thumb is dragged from anywhere across it. With
`.strip_click = .jumps` the thumb goes under the pointer at the press
instead, and is dragged from there. A control beneath the strip is not
pressed through it, until `11-polish:116-controls-under-scrollbar`
settles what becomes of one (§22). No track is drawn, only the thumb: 4
units at rest, and 8 and darker while the pointer is over the strip. It
fades 1.6 s after scrolling stops, but not while the pointer is over the
strip or the container shows the keyboard focus, nor where the
environment's `scroll_bars` is `always` (§7.2), which keeps it shown
whenever the content does not fit.

Under a finger the thumb only shows the place, and a swipe along the
strip scrolls the content as it does anywhere. After two flicks one way,
while more than a view remains, that thumb turns into a handle to drag,
22 by 38 with a chevron up and down, hit across 44: one element whose
size, corners, color and content move between the two, at once under
reduced motion. It turns back shortly before the bar fades. `handle`
sets the rule: another count (`.after_flicks`), content longer than so
many strong flicks (`.beyond_flicks`), or `.never`. The bar follows the
pointer in use, the mouse or a finger, and before any is used the
environment's `pointing`.

`position_label` says the place while the thumb is dragged, in the
application's words or in percent, beside a mouse's thumb and above a
finger's handle unless it names a `place`; a label that has no room
above, at the start, moves beside the thumb, since below it a hand would
hide it. `ticks` marks places in the content and fades with the bar;
with `ticks_clickable` a click goes to one, and those too close to hit
apart are drawn as one, whose clicks go to each in turn. All are off by
default. A scroll area takes these in `.scrollbar`; the bar is a
function of its own, `scrollbar`, for any scroll container that holds
its content in one child, which may keep it shown whatever the setting
(`.shown = .always`). `scrollbarRoom` is how wide it draws, for content
that must not lie beneath it, as a code view's lines must not, which
pads them with `padWhenOverflowing` (§8.1).

Tabs and the navigation list keep only the selected tab or row in the
Tab order, and the arrow keys move the selection and the focus with it.
A navigation list's row (`zui_widgets.NavigationItem`) may end in a
count and a shortcut, and its rows stand the skin's `navigation_list`
gap apart, in `DesignSkin` the `xs` spacing tier, so the gap follows the
density. Each container and navigation component declares its
`zuiPreviews` in `zui_widgets.previews`, with a `declare` that shows it
through any `Widgets`; so does each input.

A `choice` is a segmented control for at most `most_segments` options (4
by default, `choice_most_segments`) whose labels fit as segments in its
`room`, and a dropdown otherwise; `choiceIndex` is the same over a
`*usize` and labels. It decides by the labels, their count and the room,
never by the selection, so the form holds as the choice changes. The
segments' width is that of the widest of a segment and a selected one
for each label, plus the separators and the groove's padding. A `room`
of null is what the viewport leaves on the side the control grows toward
from where it was last drawn, and so fits on the first frame; a caller
that knows its column passes its width. A choice beside narrower
siblings is not yet a dropdown for that reason: the layout does not
report siblings' widths (`11-polish:82-sibling-input-sizes` aligns
them).

A radio group and a segmented control keep only the chosen option in the
Tab order, and the arrow keys move the choice and the focus with it. A
radio's ring and its dot are circles, drawn `round` in a design whose
`factors.corner_shape` is `continuous`, where a full radius would make a
squircle; a design whose `indicator` is smaller than a circle keeps its
family. A number stepper steps with its − and + buttons, each disabled
at its limit, and with Up and Down; typing replaces its value, and
dragging the value sideways scrubs it a step for every 4 units. It is
its size's height, or its value's when large text makes the value
taller. A link is drawn at least `zui.design.pointer_floor` each way and
hit across at least the pointer's target floor, its text centred in it
at its own width; in a narrower parent it wraps, underlined on each line
(§9.1). A check box, a radio, a switch, a link, a chip's close and a
toast's or a banner's action and close declare the target floor as their
`hit_size`, so a coarse pointer grows what they take, not what they
draw. A search field shows its shortcut while empty and unfocused and a
clear button while it has text; Escape clears it, and a second Escape
leaves it. An icon button's accessible label is required. A chip is
selectable, toggling a `*bool`, or closable, by its close button,
Delete, Backspace or a `dismiss` action. A toggle's thumb slides through
`motion.toggle` and widens while pressed.

A button takes a `ControlSize`, which sets its height and its label's
type, and a leading icon; a text field shows its label above it, its
help or its error below it, an icon at its start and a unit at its end;
`labelWith` sets a label's type role and its tone (`default`, `muted`,
`accent`), and `labeledRowWith` a row's description, the inset divider
that parts the rows of a list on one card, an `id` for the row's
rectangle, and `control_below`, which stacks the control under the label
for a row without the room to hold it beside. `controlColumn` opens
labeled rows whose controls end on one edge: each row's control sits at
the end of a slot, and the slots share a width track (§8.1), so each is
as wide as the column's widest control from the first frame, within the
room beside the labels. The column's `room` is that room, for a
`choice`: given the rows' `width` through `controlColumnWith` it is
known in the first frame, and otherwise it is the narrowest row's in the
last frame, so a `choice` whose segments do not fit may be segments for
one frame before it is a dropdown. A control's width there is its own
widest state's, so a change of value moves nothing: a segment is as wide
as it is selected or not, whichever is wider, and a control that grows
takes only its content's width, so a slider or a text field is given a
width of its own. A dragged slider shows its value in a bubble above the
thumb and may tick each step; the dropdown checks its selected option
and, given `wraps_label` and a width other than `.fit`, wraps the label
it shows onto lines. A dropdown's field prefers the width of its widest
option (`.fit` becomes `fitPreferring` of it, with its padding and
chevron), so it keeps one width whichever option is chosen; in less
room, or at a `.fixed` width or a `max` below it, the field narrows to
the room and its label is an `.ellipsis` text, cut with "…", unless it
wraps. Its `style`, `.list` by default, may be `.window`: the open
options are then one column behind the field, which is a window onto it,
the selected option in the field and up to two rows above and below it,
each fading with its distance from the field; the arrow keys, Page Up,
Page Down, Home, End, the wheel and a drag slide the column, which comes
to rest on an option, Enter, Space or a click on a row chooses, and
Escape closes. Where the screen has no room for a row above and below
the field, it opens as a list. It chooses between the two in the click
that opens it, from the field as it was on the screen, and either is at
least as wide as the field in every frame. That column is
`slidingColumn`, on its own a window `2 * reach + 1` rows tall over
`*usize` and the labels; its `ColumnTreatment` is `fade` (an ease-out,
rows fading evenly), `drum` (a spring that swings past its rest, rows
fading faster and shrinking where transforms are drawn) or `band` (an
ease in and out, rows fading only at the window's ends), each timed and
paced by `dropdown_popup`'s motion, `Tokens.motion.popover_enter`, and
so landing at once where reduced motion drops its pace. A row fades
under a veil of the surface the column lies on, the popup's unless the
column names a `ColumnBed`, rather than in its own color, so the
contrast audit reads its label as designed and the veil cannot be seen
as a block. A bed is the part a column lies in: its surface, its corners
and the room between them. The column, its lens and its veils then take
corners concentric with the bed's, each a corner of the bed less that
room at its 45° point, down to square; the disclosure's chevron turns
through `Tokens.motion.disclosure` and is drawn unturned once at rest, a
pressed button shrinks through `motion.press` and a checkbox's mark
grows in and out through `motion.check`, each landing at once under
reduced motion. A checkbox, a filter chip, a radio option and a switch
move both ways by one value from 0 to 1, `motion.check` for the first
three and the thumb's spring, `motion.toggle`, for the switch: the mark,
check or dot is declared while it is above 0, and the fill, the border
and the thumb's color mix by it between the two styles of the state the
control is in, so hover and focus answer at once. A checkbox's mark is
the design's `check` icon in `on_accent`, centered by its ink and sized
to the box, fading and growing by that value; without the icon font it
is a short stroked path where the context draws paths, and the skin's
"✓" elsewhere and among a terminal's cells, never a filled shape, which
would read as a radio button. A skin draws icons through an optional
`zuiIcon(name) ?zui.design.IconGlyph`, which `DesignSkin` answers from
`Tokens.icon`. A component's own indicator without one falls back to the
skin's glyph; an icon with no glyph to fall back to, such as one the
application asked for, is not drawn and is counted in
`Diagnostics.missing_icons`, which is not a failure.

What floats over the page is declared after what it floats beside. A
tooltip shows after 0.5 s of hover, at once within 0.3 s of another
closing, and at once while its anchor's focus is shown (§11.2); an icon
button's label is its tooltip. A menu opens from its anchor, or as a
context menu at the pointer when `contextRequested` answers for its
region, focusing its first item; its items take a shortcut, an icon, a
check and the danger colors, the arrows, Home and End move through them
past the disabled ones, and a letter jumps to the next item it starts.
Breadcrumbs past four fold their middle crumbs into such a menu. A
popover opens below, above or beside its anchor; a pinned one has no
backdrop and keeps no focus scope, so the page beside it still takes the
pointer. A menu, a dropdown's list and a popover below or above their
opener line up with its start edge and run toward the line's end, so
right to left they open from its right corner, and a context menu runs
from the pointer the same way. The layout places each in the frame it
opens, by `Floating.beside` (§8.4), so it opens where it stays. Each
keeps to the window, less a margin of 8 units:

- A menu, a dropdown's list, a popover and a tooltip try four sides of
  their opener in order: the side asked for, its opposite, then the two
  across it. Below or above, those are beside it toward the line's end
  and then its start; leading or trailing, below and then above. A
  dropdown's list asks for below. It takes the first side with room for
  it whose length along the window it fits; else the first with room;
  else the one it runs over least.
- On that side, one lined up with its opener's start edge lines up with
  its end edge instead where only that keeps it whole, and otherwise
  moves along the window's side onto it. A tooltip stays centred and
  moves the same way.
- A context menu runs from the pointer toward the line's end and down,
  and turns back along an axis where that way has no room and the other
  has, or has more; where neither has, it moves along that axis onto the
  window.
- Where no side has room for it, it is clamped onto the window on the
  side it takes, over its opener if it must. One longer than the window
  along an axis keeps its top edge and its start edge inside: its left
  left to right, its right right to left.

Each grows from the side and corner it takes, which the layout settles,
so its entrance never turns. A dialog stands over the `scrim` at the
`modal` elevation, focuses the element it names, keeps Tab inside it,
and is centred, no wider than the window less its margins, or a sheet
along the bottom: in a window narrower than 600 units, when the last
press before it opened was a touch (`lastPressDevice`, §11.1), and from
`33-adaptive:08-adaptive-components` in the `touch` idiom. It is decided
as the dialog opens and held until it closes, its closing frame
included. Menus, popovers and dialogs close on Escape, a click outside
and a `dismiss` action, and give focus back to their opener. Every
overlay floats, so it is a stacking context (§8.4), and an overlay
declared inside another, between a menu's, a popover's or a dialog's
opening and its `end`, floats above it: a dropdown's list, a menu, a
popover and a slider's bubble, with their backdrop, take their skin's
`layer` in the enclosing overlay's context, so they paint over
everything declared in that surface, and a click on it closes them as a
click outside does, without reaching the control it lands on. A dialog,
a toast, the command palette and a tooltip declare `.stack = .frame` and
paint in the root's context wherever they are declared, above the popups
there, so a dialog opened in a popover or in an isolated card covers
everything; a dialog's scrim and panel share a `z`, so a dialog opened
in another covers it too. A part floating within a control, such as a
toggle's thumb, a slider's ticks, the tabs' indicator or an avatar's
presence dot, takes a small `z` of its own and paints above the surface
it is declared in with no layer counted from the surface's. A widget
that opens an overlay of its own follows the same rule. A dialog's close
button sits at its trailing top corner, through the floating anchors'
mirroring (§8.1). Toasts wait in a `ToastQueue` over storage the
application owns, which refuses one past its capacity; up to three show
at the bottom center, the newest in front, each for 5 s from when it
shows and paused while hovered or focused, and report the `status` role.
Each overlay enters through `Tokens.motion`'s `popover_enter`,
`dialog_enter` or `toast_enter` and leaves as an exit ghost through the
matching exit, declared once more in the frame it closes so its fade
starts there; both land at once under reduced motion. A tooltip or a
toast waiting on its time asks only for a frame at its deadline. Each
overlay declares its `zuiPreviews` in `zui_widgets.previews.overlays`.

Every label and icon is centered by its ink, never by its line box,
through one helper an application's own components use too.
`zui_widgets.centeredText` pads a line until its ink is in the middle:
letters and digits from the top of a capital to the baseline, a sign by
its own shape, an icon by the square its font draws it on. Beside other
text the baseline wins: `textOnBaseline` stands a line on that of the
row's first text, so a table's numbers, a shortcut, a unit and a status
bar's texts sit where their neighbor's letters do. `heightOnBaseline` is
the height such a line needs, which a table's rows are never lower than,
and `wholeSteps` rounds a length that repeats, such as a row's height,
to whole device pixels. Where the font system does not say where its ink
is, a line is centered by its line box.

```zig
ui.open(.{ .layout = .{ .child_gap = 8, .child_alignment = .{ .y = .center } } });
zui_widgets.centeredText(ui, "Copy", label_style, .vertical);
zui_widgets.textOnBaseline(ui, "Ctrl+C", shortcut_style, label_style);
ui.close();
```

A banner spans its container in its tone's container role, with the
tone's icon, a title, one action and a close button; it reports the
`status` role, and its close button, Escape on one of its buttons and a
`dismiss` action dismiss it. A badge is a label in a pill of its tone, a
count in numerals that shows "99+" past 99, or, without text, a dot
ringed in the surface beneath it. A readout is a live value that never
moves what is beside it: the value, formatted from a format and its
arguments, in the `numeric` type role, aligned to the end of a slot as
wide as the `widest` text its options name, then a static unit on the
value's baseline. Its `beside` option names the part whose text it
stands beside, on whose baseline both then stand. A value wider than the
slot, or longer than `readout_value_capacity` bytes, shows the
`overflow` text, `widest` by default. Its text changes at most every
`hold_seconds`, a quarter of a second by default; while a newer value
waits it asks for a frame at the instant it may show, and otherwise for
none. It reports the `label` role, its label and its value with the
unit. A spinner turns its arc once every 0.9 s; a skeleton stands in as
lines of text, the last at 60% of the width, a block at an aspect or a
circle, a highlight sweeping across it every 1.6 s; an indeterminate
progress bar slides a fill of 30% of its track, and a determinate one
eases to each value. Each asks for every frame while it moves; under
reduced motion the spinner holds its arc at the top, the skeleton holds
still and the indeterminate bar pulses at the middle, and only the bar
asks for frames. Each reports the `progress_bar` role, with its value
when it has one. An empty state centers an icon in a circle, a title, a
message at most 40 characters wide and an action. An avatar shows its
image, or the initials of its name on the container of
`Category.of(name)` in `Tokens.categories` (§18.4), shrunk where they
would span more than 80% of its circle, with a presence dot at its
trailing bottom corner; a stack overlaps its avatars by a quarter of
their side, ringed in the surface, and counts those past its `most` in a
last circle. `asyncImage` takes its source as `anytype`: a tagged union
with a `ready` field holding `Config.ImageHandle`, as `zui.Status` is,
or a value whose `status()` returns one; it shimmers while `idle` or
`running`, fades its image in once `ready`, and shows the broken image
icon once `failed` or `canceled`. A source of another shape is a compile
error, as
`` "zui_widgets: asyncImage needs a source with a status, a tagged union with a `ready` field or a value whose `status()` returns one, got u32" ``,
and so is a status ready with another handle or with a tag outside
`idle`, `running`, `ready`, `failed` and `canceled`. They declare their
`zuiPreviews` in `zui_widgets.previews.feedback` and
`zui_widgets.previews.media`.

Every control is focusable, draws the skin's focus ring, reports
semantics when the feature is on, and is operable by keyboard and by
accessibility actions. The slider places its thumb with grow weights, so
it is right on the first frame. Text editing covers selection, word
movement, the clipboard through the host, multiple lines and IME
composition, through the text-input session (§7.4): each field publishes
its text, selection and purpose, and applies the host's edits.

A field draws its value as one line, or its masks as the same runs
wherever the caret is, so no letter moves as the caret does. The caret
floats over the line at the end of what is before it, on whole device
pixels, clipped and scrolled with the line, which keeps the caret's
width free after its last letter. Among a terminal's cells it lies
beneath the letters, since it would blank the one it covered. A text
being composed is drawn at the caret, underlined, and only it moves the
letters after it. The caret's place, and the boundary nearest a click,
are measured from the line's left in either direction, as the glyphs are
laid; right to left the line still starts and scrolls from the field's
right edge.

A module's components draw through the same `Widgets`: `icon` draws the
skin's icon, and an overlay or a floating part of another module follows
the rule above through stacking contexts alone. `zui_widgets.data_parts`
lists the parts only `zui_widgets_data` asks a skin for.

**How a component adapts** *(planned:
`33-adaptive:08-adaptive-components`)*. A component reads the idiom from
its context (§19.19.2) and the room from the container it is declared
in, and imports nothing of `zui_adaptive`:

| Component | By the idiom | By its room | By the input of the moment |
|---|---|---|---|
| menu, context menu, dropdown | in `touch`, in a window narrower than 600 units or shorter than 480, a sheet along the bottom; else at its control | scrolls within the window | opened by touch, its rows are at least 44 tall |
| dialog | in `touch`, narrower than 600, a sheet; else centred | in a window shorter than 480, its text and its actions side by side | |
| popover, date, time and color pickers | in `touch`, narrower than 600, a sheet | flips and slides as today | |
| tooltip | in `touch` and `controller`, for focus alone | | a pointer's hover, or focus that shows |
| a row's or a card's hover actions | in `desktop`, on hover and focus; in `touch`, in its context menu, by a long press; in `controller`, on focus | the first stays, the rest in a menu | |
| table | | columns leave by `Column.priority`, the lowest first, until one is left, a list | |
| toolbar | in `controller`, each action's button as a hint | overflows into its menu; shares a row with the title where height is under 480 | hints follow `ui.lastInput()` |
| `labeledRow`, property grid | | label above its editor under 360 units, and two columns from 960 | |
| tabs, breadcrumbs, segmented | | scroll, fold, or become a dropdown | |

A form decided as something opens is held until it closes, so a tap on a
touch laptop moves nothing on screen. Each option that has forms takes
`form: Form = .adaptive`, a comptime value; one fixed, as
`.form = .centered`, generates no code for the others, nor does an idiom
`Config.idioms` leaves out. Lists, tables, trees, tabs, navigation,
segmented controls and accordions declare themselves steady groups and
their rows its items (§8.3), and focus groups (§11.2); a table's sort
calls `releasePlace`. A button that shows progress, and a count in a
row, keep the width they had *(planned: `33-adaptive:03-steady-place`)*.

#### 19.2.1 `zui_widgets_data`

`zui_widgets_data.of(widgets)` gives the components of data-heavy tools,
a `zui_widgets_data.Data(Ui, Skin)`, drawn through the
`zui_widgets.Widgets(Ui, Skin)` it is given, a module beneath it in the
module graph (§3.3). Their parts are tags of `zui_widgets.Part`, so a
skin restyles them as it restyles every widget, and `DesignSkin` styles
them from `Tokens`.

| Component | Edits | Returns |
|---|---|---|
| `table` | `*Sort`, the `*KeySet` of the selected rows, the columns' widths | `.{ sorted, selection_changed, resized, activated }` |
| `tree` | the `*KeySet`s of the expanded and of the selected nodes | `.{ selection_changed, expansion_changed, activated }` |
| `splitPane` | `*f32`, the first pane's length | the `SplitPane` to declare the panes in |

A `KeySet` holds keys in storage the application owns, in order, and
refuses one past its capacity, counting it in `refused`. A table's rows
are a slice of its `Row` or a value with `count()` and `row(index)`, so
they may be made as they are asked for, and its `Column(Row)`s give each
column a title, its cell's text from a row, a width or a share of what
the others leave, and whether it is numeric, in the `numeric` type role
at its trailing edge, or sortable. Only the rows in view are declared,
and one either side, each as tall as the skin's `table_row` or its text,
so a table of a million rows declares as much as one of a hundred; the
header stays above them as they scroll, on the page's own surface with a
line beneath it. A table that asks for `alternate_rows` draws every
second row on `surface_alternate`. A click selects a row; while the
table is focused the arrows, Page Up and Down, Home and End move the
selection, with Ctrl the keyboard's row alone, Ctrl+Space adds that row
to the selection or takes it away, and Enter activates it. A click on a
sortable column's title, or Enter or Space on it, sorts by it, and a
second reverses the order; the application sorts the rows. The handle at
each column's trailing edge resizes it, dragged or with the arrows while
focused, down to the column's least width; a column's own widths grow
with the text scale, and columns wider together than the table scroll
sideways under their header rather than squeeze. Every cell of a column
starts and ends where its title does, to the device pixel, whatever
either holds: a column's width comes from what it declares and the
table's room, never from its text, and a text longer than its column
ends in an ellipsis, a number still at the trailing edge. A sorted
column cuts its title, never the arrow after it, so no column is
narrower than an ellipsis and that arrow. The table reports the
`list_box` role, each row an `option`, each sortable title a `button`
selected while the rows are sorted by it, and each handle a `slider`.

A tree's nodes are the application's, reached through its `label`,
`children` and `key`. Up and Down move the selection through the rows
shown, Home and End to the first and last; Right expands a row or moves
to its first child, Left collapses it or moves to its parent, both
mirrored right to left, and `*` expands every sibling; Ctrl, Ctrl+Space
and Enter are as a table's. A click on a row's chevron opens or closes
it, and elsewhere on the row selects it. The chevron turns through
`Tokens.motion.disclosure`, each level is indented by the `l` spacing
tier, and a line marks the branch of the keyboard's row. Each row
reports the `option` role, expanded or collapsed when it has children.

A split pane parts two panes along its axis with a divider that the
pointer drags and the arrows move by 16 units once focused, each pane
kept at least `min` long. The divider is one unit thick, takes the
pointer across the pointer's target floor, and thickens to three in the
accent while dragged or focused, or after 0.15 s of hover, asking for a
frame at that instant. It reports the `slider` role with the first
pane's length, which an `adjust` action moves.

A toolbar is a bar of tertiary buttons and icon buttons in groups parted
by a line; the items it has no room for move into a menu at its trailing
end, from which one is chosen in the next frame. A status bar is a bar
of caption texts on the chrome's surface, `surface_chrome`, along a
window's or a pane's bottom, as a toolbar is on it along the top.

A command palette stands a fifth of the way down the window over the
scrim at half its alpha, at the `topmost` elevation, entering through
`Tokens.motion.dialog_enter`. As the user types into its query, an
`EditableText` the application owns that it empties as it opens, it
lists the commands whose label holds the query, ignoring case, the part
that matches in the accent's strong text, each under its group's heading
and with its shortcut as a keycap, eight at most around the selection.
Up and Down move the selection, wrapping, and Enter or a click chooses
it, closing the palette and returning the command's index; Escape, a
click on the scrim and a `dismiss` action close it without one, and
focus goes back to its opener. Declared inside another overlay, it
floats above it (§19.2's rule).

A property grid edits the fields of a struct in rows of a muted label,
in a column of 40% of the row and at least 120 units, and an editor: a
switch, a slider for a number with `min` and `max` and a stepper for one
without, a dropdown, a text field for `EditableText`, read-only text for
`[]const u8`, and a group that opens and closes for a struct. A dot in
the accent beside a label marks a value changed from the field's
default. It reads the struct's `zui_inspector` for labels, hidden fields
and ranges, and a visible field of a type it cannot edit is a compile
error naming the field and the line that hides it.
`zui_reflect.inspector` lays its rows out in the same parts.

| Component | Edits | Returns |
|---|---|---|
| `toolbar` | nothing | the `Toolbar` whose `item` returns chosen |
| `statusBar` | nothing | nothing; `statusText` declares its texts |
| `commandPalette` | `*bool`, open, and the query | the index of the command chosen |
| `propertyGrid` | any struct | changed |

The pickers edit plain values the module defines: a `Date`, a day of the
Gregorian calendar with no time of day or zone, which counts its days,
adds days and months and reads and writes itself as ISO 8601 does; a
`DateRange` of the days between two dates; and a `Time` of hours and
minutes on a 24-hour clock. A calendar takes its month and weekday
names, its first weekday and its buttons' labels from `DateNames`, in
English when none are given, which an application fills from
`zui_locale`'s names for its locale and its own messages (§19.13.6).

A color picker sets lightness up and chroma across a field of 240 by 160
units in OKLCh at the chosen hue, the colors `zui_color` makes, with a
line where sRGB's lightest and darkest at each chroma lie; a color
outside sRGB keeps its lightness and hue and loses chroma. Beneath are a
strip of hues and, unless `alpha` is false, one of opacity over a
checkerboard of the surface and the sunken surface, each 12 units tall
and taking the pointer across the pointer's target floor, a row of
swatches of 24 units, the chosen one ringed, and text fields for the
color in hex and in OKLCh. The pointer drags each handle; once focused,
the arrows move the field's handle by a step of lightness or chroma, and
a strip's along it, Page Up and Down by ten steps, Home and End to their
ends. A grey keeps the hue it had. It edits a `zui.Color` or a
`zui.ExtendedColor`; the field and each strip report the `slider` role,
which `adjust` moves, the field in lightness.

A calendar shows a month in six weeks of days, a medium control tall and
square, under the weekdays' names in captions and its month and year in
the title role between buttons to the month before and after. The chosen
day is filled with the accent and the days of the months either side are
muted. Today is marked by a box inset from its day by the border width
and a gap, so the mark shows over a chosen day and a range's band:
`today_mark`, a `TodayMark`, sets its `look`, an accent `ring` (in the
day's text color over a chosen day or a range), a `fill` of the
secondary container with its own text, or `fill_and_ring`, the default,
the ring the same in every look and place, and whether a `tooltip`, on
by default, names the day on hover, with `DateNames.today`. A click or
Enter chooses a day; while its days are focused, Left and Right move a
day, mirrored right to left, Up and Down a week, Home and End to the
week's ends, Page Up and Down a month, and with Shift a year. With a
`range`, the first choice starts it and the second ends it, either way
round; a choice of a day between the ends of a range moves the nearer
end there, the end when both are as near, and hovering such a day dims
the end it would move. The days between are drawn as one band a row in
the accent's container, behind the row's days, from each end's center or
the row's edge, the ends' shapes joining it with no gap at every corner
shape and size; a day hovered on the band takes any day's hover.
`range_band`, a `RangeBand`, sets the band's height as a share of a
day's, 0.8 by default; how it meets a row's edge where the range runs on
(`short_fade`, the default, clear over the inner half of the edge day's
outer half, `fade` over all of that half, `square` or `round`); whether
the ends' color shades into the band's beneath them, off by default; and
whether the band and its ends are outlined, at the design's border
width, off by default. Under the heading a row of buttons,
`jump_buttons` (on by default), takes the view to a day out of it:
today, the chosen day when there is no `range`, and a range's start and
its end, the end only when it is in another month than the start. Each
shows only while its day exists, is not in the shown month and can be
chosen; a click shows that day's month, closes an open picker and moves
the keyboard's day and focus to it. The row keeps its height whichever
buttons show, so the calendar does not change size from month to month,
and `jump_buttons` off removes the row. Its words, `show_today`,
`show_chosen_day`, `show_range_start` and `show_range_end` of
`DateNames`, are English unless the application gives them; each button
is a `button` named by its word, with the day in ISO 8601 as its value.
Days outside `earliest` and `latest` are disabled. Its days report the
`list_box` role, and each day an `option` named by its weekday, day,
month and year. A date picker is a text field of the date as ISO 8601
writes it, which takes a whole date typed, with a button that opens the
calendar in a popover, as Alt+Down in the field does; a chosen day
closes it.

A time picker edits hours and minutes in two segments of a field in the
numeric role, each a `slider`: Up and Down step it, the minutes by
`step_minutes`, digits type it, and Left and Right move between them. A
button beside it opens a list of the day's times `step_minutes` apart,
the nearest scrolled into view, of which only those in view are
declared, in a panel with the surface, border, corners and inner padding
of a dropdown's list; Up and Down move through it and Enter or a click
chooses one. Its `mode`, a `TimeEntry`, is `.typed` by default; `.steps`
adds a `button` either side of each segment, out of the tab order, that
steps it by an hour or `step_minutes`; `.columns` draws, in place of the
field and its list, a sliding column (`zui_widgets`'s `slidingColumn`,
§19.2) each for the hours and for the minutes `step_minutes` apart, and
with `hour_cycle = .h12` hours 12, 1 to 11 and a column of
`day_periods`, each a `list_box` whose value is the label at its middle,
landing at once under reduced motion. The columns lie in a field of the
sunken surface with no outline at rest, padded on every side by the
spacing tokens, and its corners are the control's held clear of the
columns, so no column crosses them at any corner size, shape or spacing.
Every mode takes typed digits, and Left and Right between its segments
or columns; a column's Up and Down move it a row. In a context with
`Config.features.gestures`, the wheel and a vertical drag move a segment
a step for each of its heights they travel, and a column a row for each
row, a later time upward. `.typed` and `.steps` keep a 24-hour clock.

The light of a day and the rules of a time zone are plain data and pure
functions, so a frame may work them out as it declares.
`sunOn(place, date, utc_offset_seconds)` gives when the sun is above the
horizon, its center 0.833 degrees below it, and above civil twilight's 6
degrees, for a `Place` in degrees, as instants in UTC, or `always` or
`never` where it does not cross them that day. It solves Meeus's
low-precision equations, which NOAA's calculator uses, at each crossing,
and is within a minute of the US Naval Observatory's tables but on the
few days when the sun only grazes the horizon. The day is the one whose
solar noon is nearest the clock's, since a zone's clocks may be a day
ahead of its longitude.

A `TimeZone` holds one zone's changes of offset, the newest 256 with the
older counted in `left_out_changes`, and the `YearlyRule` that holds
after them. `fromTzif` reads a TZif file (RFC 9636), refusing one cut
short, out of order or counting leap seconds, and `fromPosix` a rule in
the form of POSIX's `TZ`. `offsetAt` and `localAt` give the offset, and
the `Date` and `Time`, at an instant in seconds since 1970; `instantOf`
gives the instant of a local date and time. A time that clocks show
twice, as they go back, is its first instant; one they skip, as they go
forward, is read as though they had not yet moved, so 02:30 is the
instant shown as 03:30. The rules come from the host (§16.3), which
answers with a TZif file. `Daylight.at(place, date, zone)` puts the two
together as `Time`s on that zone's clocks, to the nearest minute.

`clock(ui, id, time, options)` draws an analog face and the phase of the
day beside it, `DayPhase.of(time)` by fixed hours. Given
`options.daylight`, the phase is `DayPhase.inDaylight`: morning from the
first light to the middle of the sun's day, day until sunset, twilight
until the last light, then night. The ticks of the hours in daylight, in
the half of the day the time is in, take the color of the morning's and
the day's symbol, a longer mark stands at that half's sunrise and at its
sunset where transforms are drawn, and the value assistive technology
reads names both times. Without `daylight` the clock draws the same
commands as before it had the option. A time picker passes its
`daylight` to its clock.

`placeClocks(ui, id, here, there, options)` draws the clocks of two
`ClockPlace`s side by side, each a name, a `LocalTime` and the day's
light, under its name with its time beneath, and names the weekday
before the second's time when it is another day there. A place is what
the application gives, or the one the host names for a time zone,
through `Place.fromCoordinates`.

A drop zone takes the files dropped on it whose names match its
`accept`, extensions such as `".pdf"` or families of media types such as
`"image/*"`, and, unless its `Payload` is `void`, a dragged `Payload`
released on it (`ui.dropped`), drawn in the accent's container at 40%
with a border of 2 in the accent while one is over it. A drop of files
it accepts none of is refused, drawn in the danger's container and
border for 1.5 s, and nothing is returned; `invalid` draws it so for the
application. Its message ends in a link that returns `.browse`, so the
application opens its file chooser. A `Payload` in a context without
`Config.features.gestures` is a compile error naming the payload's type,
and so is a color picker given anything but a `*zui.Color` or a
`*zui.ExtendedColor`, as
`"zui_widgets_data: colorPicker needs a *zui.Color or a *zui.ExtendedColor, got *u32"`.

| Component | Edits | Returns |
|---|---|---|
| `colorPicker` | `*zui.Color` or `*zui.ExtendedColor` | changed |
| `calendar` | `*Date`, the day chosen last, and the `*DateRange` | chosen |
| `datePicker` | `*Date` | changed |
| `timePicker` | `*Time` | changed |
| `clock`, `placeClocks` | nothing | nothing |
| `dropZone` | nothing | the `Drop(Payload)` taken: files, a payload or `.browse` |

Each component declares its `zuiPreviews` in
`zui_widgets_data.previews`. `of` given a value that is not a `Widgets`
is a compile error, as
`"zui_widgets_data: of needs a zui_widgets.Widgets(Ui, Skin), got u32"`,
and so are a table's rows of another shape, naming the shapes it takes.

#### 19.2.2 `zui_widgets_views`

`zui_widgets_views.of(widgets)` gives views that show data rather than
edit it, a `zui_widgets_views.Views(Ui, Skin)`, drawn through the
`zui_widgets.Widgets(Ui, Skin)` it is given, a module beneath it in the
module graph (§3.3). Their parts are tags of `zui_widgets.Part`, listed
in `zui_widgets.views_parts`, so a skin restyles them as it restyles
every widget, and `DesignSkin` styles them from `Tokens`. The render
commands draw no line or curve, so the views draw theirs in boxes: a
line of values as a column of boxes every 2 units, at most 240 to a
line, and a curve as boxes along short segments of it.

| Component | Edits | Returns |
|---|---|---|
| `codeView` | `*bool`, following the tail | nothing |
| `sparkline` | nothing | nothing |
| `chart` | nothing | the point its tooltip shows |
| `timeline` | `*f64`, the playhead | moved |
| `nodeGraph` | the nodes' `top_left` and the `*GraphView`: pan, zoom and the selected node | `.{ selection_changed, moved, panned, zoomed }` |
| `minimap` | `*zui.Rect`, the part in view | moved |

A code view's lines are a slice of `[]const u8` or a value with
`count()` and `line(index)`, in the `code` type role on the sunken
surface, each as tall as the role's line. Only the lines in view are
declared, and one either side, so a view of a million lines declares as
much as one of a hundred; their numbers stand in a gutter, which stays
while the lines scroll sideways. A bar along the view's bottom, beside
the gutter, scrolls them sideways once a line it has shown is wider than
the view, and the last line then scrolls clear of it. It draws the lines
in `highlighted_lines` in the selection's colors, the current line on
the secondary container at half its alpha, and before each line the tag
of its `level`, an error's on the danger's container and a warning's on
the warning's. While `follow_tail` is true it keeps its last line in
sight as lines arrive; a scroll up turns it off and shows a "Jump to
latest" chip, which, as End does, turns it on again. While focused the
arrows, Page Up and Down, Home and End scroll it. It reports the
`scroll_area` role, and each line a `label`, selected while highlighted.

A sparkline draws its values from the lowest at the bottom to the
highest at the top, as a line 1.5 units thick in the accent over its
area at 24% of the accent, with a dot of 6 in the accent ringed by 2 in
the surface at the last value and, with a `baseline`, a line dashed 2 on
3 in `outline_muted` at that value. It reports the `image` role, its
value its latest, lowest and highest values.

A chart draws its series as bars or lines over four to six grid lines at
round values of a range that holds zero, each value named along the side
and each point along the bottom in captions, the names left out at a
stride where they would touch. Its series take the accent, then the
violet, teal, amber, rose and green categories' fills; its series are a
pointer to an array of `Series`, and more than six is a compile error,
as
`"zui_widgets_views: a chart draws at most 6 series, got 7; show the rest in a table"`.
A point's bars share its band, less a quarter between points. The
pointer over a point, or the keyboard's point while the plot is focused,
shows a tooltip of the point's name and each series' value beside its
swatch, centred above the highest of them, or below it where the window
has no room above, and moved along to stay in the window as an overlay
is, and, on lines, a ringed dot on each line; Left and Right move the
keyboard's point, Home and End to the ends. A legend names each series
beneath a chart of more than one. The plot reports the `image` role, its
value the keyboard's point.

A timeline is a track 32 units tall on the sunken surface from 0 to
`duration`, its `ranges` in the accent's container with a border of 1 in
the accent, its `markers` dots of 8 in the warning color, and its
playhead a line of 2 in the accent with a handle of 12 at its top. A
press places the playhead and a drag scrubs it; while focused Left and
Right move it a `step`, a hundredth of the duration unless given, Page
Up and Down ten, Home and End to its ends, and with Ctrl to the marker
before or after. Ticks stand beneath at steps a clock reads well, the
major ones named in minutes and seconds. The track reports the `slider`
role, which `adjust` moves.

A node graph draws each node as a card on the raised surface at the
`raised` elevation, its title in `label_strong` and a row for each of
its inputs on its leading edge and outputs on its trailing edge, each
port a dot of 10 ringed by 2 in the raised surface, on a canvas of the
background with dots of 1.5 every 24 units, which space out rather than
crowd. An edge from an output to an input is a horizontal cubic 2 units
thick in `outline`, in the accent while it touches the selected node,
whose border is 2 in `on_surface` at the `floating` elevation. Dragging
the canvas pans it and dragging a node moves it; a click selects a node,
and one on the canvas clears the selection. While the canvas is focused
the arrows pan it, + and - zoom about its middle, from a quarter to four
times, and 0 resets it; while a node is focused the arrows move it a
step of the grid and Enter selects it. In a context with
`Config.features.gestures` two fingers pan and zoom the canvas, and a
node holds its pointer with a custom recognizer, so it does not coast.
`GraphView.visible()` is the part of the graph in sight, which a minimap
edits, `show` pans to one, and `fit` zooms, to at most 1, to show an
extent. Among a terminal's cells a port is in the row its name is drawn
in, and `portOnCanvas` says where, for a graph that draws edges of its
own. The canvas reports the `group` role and each node a `button`,
selected while it is.

A minimap draws the whole of its content scaled into a frame of 160 by
100 on the sunken surface at the `raised` elevation, with the part in
view, `view`, over it in the accent at 12% with a border of 1.5 in the
accent. Dragging the view moves it and a press beside it centers it
there, kept inside the content; while focused the arrows move it a tenth
of the content and Home to its start. It reports the `group` role, its
value the part in view, which `adjust` moves up and down.

Each view declares its `zuiPreviews` in `zui_widgets_views.previews`.
`of` given a value that is not a `Widgets` is a compile error, as
`"zui_widgets_views: of needs a zui_widgets.Widgets(Ui, Skin), got u32"`,
and so are a code view's lines of another shape and a chart's series in
a slice, each naming the shape it takes.

### 19.3 `zui_reflect`

`inspector(widgets, ui, id, &value)` declares an editor per field of a
struct, with options from a **typed** declaration:

```zig
pub const zui_inspector: zui_reflect.Options(@This()) = .{ .fields = .{
    .max_fps = .{ .label = "Frame cap", .min = 30, .max = 240, .step = 10 },
    .frames_rendered = .{ .hidden = true },
} };
```

`Options(T)` has one field per field of `T`, built with `@Struct`, so a
misspelled field name is a compile error, as are numeric options on a
non-number, `min` above `max`, and a visible field of a type it cannot
edit (the message quotes the `.hidden = true` line that fixes it). Its
rows take the property grid's look (§19.2.1): the skin's `property_row`,
`property_label` and `property_changed`, with a dot beside a value
changed from its default.

### 19.4 `zui_testing`

- **`FixedMetricsText`**: deterministic metrics (each byte `size / 2`
  wide plus its letter spacing), so tests never depend on fonts.
- **`Driver(Ui)`**: runs complete frames from events, by element id,
  with points as fractions of the element's previous rectangle: `click`,
  `clickButton` of any button, every pointer event with the driver's
  `modifiers` held and of its `origin`, the host's unless told to act as
  the application or an agent, `tap`, `drag`, `pinch`, multi-pointer
  drags, `typeText`, `pressKeys`, `action`, and
  `frameDelivering(.{ .catalog = .{ .ready = &catalog } })` to set any
  source's state without threads. A context with sources takes them as
  `.sources = &app.sources`; in `frameDelivering`, a source not named
  receives nothing, which is `null` for an optional `Delivery` and
  `Delivery.empty` otherwise.
- **`Recording(Ui)`** keeps each record a context applies, as its relay
  listener, in memory reserved by `init`; a record that does not fit is
  dropped whole and counted. **`driver.replay(app, declare, record)`**
  runs one frame from a recorded record, its deliveries injected and no
  loader between frames, so a recorded session replays to the same
  commands without starting any work.
- **`snapshot` / `expectSnapshot`**: one line per command, for named ids
  only, defaults omitted, every length to 1/64 unit, so identical in
  every optimize mode and on every target.
- **`writeFrameSnapshot(writer, frame, names, header)`**: a frame's
  snapshot to commit, its commands under a header of its viewport and
  pixels a unit and of what the caller gives as values: the placement
  (`SnapshotPlacement.of` any union of `pixel_grid` and `cells: [2]f32`,
  such as `zui_glyphs.Placement`), the fonts' fingerprint, and the count
  and one hash of the glyph coverage drawn, so a change of font or
  rasterizer changes one line.
  **`expectSnapshotMatches(expected, actual, regions)`** fails on any
  difference, printing the first lines that differ and how many do, each
  named by the smallest of `regions` (name and `Rect` pairs) that holds
  its command's bounds, or else the one holding their center;
  `snapshotDifferences` gives each differing line for a check of its
  own.
- **`checkCommands(frame)`**: finite bounds, balanced clips and
  transforms, each ending inside what it began inside, and each stacking
  context's commands contiguous: once they give way to a context outside
  it, none of its own come again. Given only commands, it checks what
  does not need the element tree, everything but the contexts.
- **`expectEach(io, count, context, check)`** runs a check for every
  index below `count` beside each other on `io`'s threads, each with a
  `Ui` of its own, and fails with the lowest failing index's error once
  all have run. A check of every screen in every design is split with
  it.
- **`findMisplacements(gpa, frame, unrounded, nodes, ink)`** lists where
  parts the layouts make equal differ by a device pixel or more as
  drawn, `unrounded` being the same declaration at some thousand times
  the scale, whose lengths the layout has not rounded, and an odd step
  beside centered content being where §8.2 puts it: the insets of
  content that fills a box padded alike, centered and floating content,
  the gaps of a row, siblings of one fixed size, and edges at one
  coordinate, and the controls of a row on two middles. `ink`, such as
  `GlyphInk(zui_glyphs)`, adds each lone text whose ink a whole pixel's
  move would center better in its box, the labels of a row on two
  baselines, and those of a column that start less than an indent apart.
- **`findLateMoves(gpa, first, later)`** lists each element of a screen
  that a later frame shows, drops, moves or resizes against the frame
  the screen opened in, measured from what holds it, both drawn at one
  instant with motion reduced. A test lets a part by with a
  `LateMoveException`, which says why; `scrollbar_exceptions` are those
  of every scroll area. The tour's screens and the review's components
  are held to it, and their tests fail when an exception is no longer
  needed.
- **Conformance suites**, which every implementation runs in CI. Each
  takes a harness that does what only the implementation can: make a
  drawing target and read it back, make the OS report an event, or
  publish into a source.
  - `expectRendererConforms(Renderer, harness, .{ .gpa, .io })` draws a
    reference scene of every command the renderer's declarations can
    produce (the base commands, and `image`, tinted and rounded, and
    `custom` with their payload types), clips nested 100 deep, commands
    of no size or out of bounds, an empty frame, and the reference scene
    again. When the harness reads pixels back, it checks that each clip
    cuts off what lies outside it and is restored when a clip inside it
    ends, that nothing an earlier frame set outlives it, and the scene's
    colors within a tolerance, an image's tint multiplied into it and
    its corners left undrawn. An optional command joins the scene with
    the declaration that produces it (§13.3). The scene is declared in
    `ExtendedColor`, with a box of HDR white: a renderer that declares
    `zui_extended_color` is given each color as declared and must encode
    it for its target, and any other is given it clamped (§13.3). A
    harness that opens a `.scrgb_fp16` target reads it back as
    `ExtendedColor`, where HDR white must read back as declared,
    brighter than SDR white, and translucent colors blend in linear
    light. A renderer whose `zui_stream_paths` has `.pixels_copied` also
    draws a content stream: what is beneath it before its first finished
    frame, then the newest one finished, also while its producer holds
    another.

    **Against the reference.** A harness may also declare
    `reference(self)`, a pointer to what draws as the CPU reference
    does, such as `zui_draw.ConformanceReference`:
    `draw(frame, size, format)` draws the frame the backend just drew
    into a target of its own, `pixel` or `extendedPixel` reads it, and
    `kindsAt(x, y)` names each `zui_testing.PixelKind` that drew the
    pixel and the last of them. With one, every scene is drawn at
    `zui_testing.reference_scales`, 1, 1.25, 1.5 and 2, into a target of
    `targetSizeAt(scale)` pixels, up to `largest_reference_target`, with
    a scene of shapes only a reference can check added: corners,
    hairlines and translucent fills at fractional positions, a gradient
    at an angle, a blurred shadow, a stretched image, text and a box
    turned through an angle. Every pixel the reference drew is compared
    with the backend's, text as drawn, within `reference_tolerances`
    (§16.2), before the checks above, which run at a scale of 1; a pixel
    the reference drew nothing on keeps the harness's clear color and is
    not compared. A violation, `error.DiffersFromReference`, names the
    pixel, the scale, both colors, the kind drawn last and the
    tolerance, and counts the pixels beyond it. On this path a
    `.scrgb_fp16` target blends in sRGB's encoding (§13.6.5). Without a
    reference the suite is as above.

  - `expectHostConforms(Host, harness, .{ .io })` checks that a poll
    keeps the application's zoom and reports posted events in order,
    that `.immediately` does not wait, that a wake before a wait ends it
    and is then cleared, that a wake from another thread ends an
    `.on_event` wait, and that an `.at` wait ends at its instant. Every
    wait it starts is bounded: a lost wake fails the suite, never hangs
    it. For a host with many windows it also opens a second window,
    checks that it has its own id, viewport and surface, that an event
    posted to either window is reported by that window alone, that
    closing it leaves the first polling, and that a window opened after
    it has a new id; that harness declares `postTo(window, event)`. With
    `.pacing = true` it also checks the frame clock (§16.3): that a
    record predicts when its frame is shown, that the clock knows the
    display's refresh, that frames each followed by a
    `.next_display_frame` wait take at least half a refresh each and no
    wait a refresh and a moment more, that the last is reported shown,
    and, when the harness can `resize`, that a frame drawn at the old
    size leaves the resize unacknowledged and one drawn at the new size
    acknowledges it; that harness declares `present(window, frame)`,
    which presents the frame as the renderer would. Pacing is off by
    default until every host keeps a frame clock
    (`19-present:03-hosts-keep-time`), and `findPacingViolation` runs it
    alone. It is the pulled host's suite. A pushed host's,
    `expectPushedHostConforms`, runs `zuiRun` with a `zui.Driver` of the
    suite's own, whose steps ask for the next turn `.immediately`, `.at`
    an instant and `.on_event`, with a wake from another thread, and
    checks that the host starts the driver once and before any step,
    schedules each step as the one before asked, never blocks in a poll,
    calls `suspendSurfaces` and `resumeSurfaces` when its harness's
    platform takes the surface away and gives it back, stops the driver,
    and steps no more once a step has ended the run; that harness
    declares `takeSurfaceAway`, `giveSurfaceBack` and `quit`, which the
    suite calls from another thread for a platform that stopped
    stepping. With `.pacing = true` it then checks the frame clock
    before it ends the run: each step that finds the clock ready polls
    and presents a frame, and each asks for `.next_display_frame`. It
    checks that, within `event_arrival_ns` of frames from which a host
    may measure its display, a record predicts when its frame is shown
    and the clock knows the refresh; that `paced_frames` frames then
    take at least half a refresh each and none waits a refresh and a
    moment more; that fewer steps than frames find the clock not ready,
    so a stray wake passes; and that the last frame is reported shown.
    That harness also declares `present(window, frame)`, and its
    platform has a display. A stepped host's,
    `expectSteppedHostConforms`, checks that a poll never blocks, with
    nothing to report or after a wake from another thread, that the
    surface is one the host declares, and that posted events arrive in
    order. Each is a compile error for a host of another loop half.

  - `expectSourceConforms(Source, harness, .{ .io })` stresses publish,
    swap, inject and refusal under many producers, on any `Io`, with a
    harness that publishes, since publishing is not part of the
    contract.

### 19.5 `zui_app`

The composition root as a library: `contextConfig(Renderer, overrides)`,
and `run(App, init, options)`, which runs the loop of §6.1 as the host's
loop half says, calls the application's `zuiDeclare` and optional
`zuiObserve` and `zuiLoader`, moves submission to a render thread when
the renderer allows, applies host requests, paces to `nextFrame`, and
reports capabilities and fallbacks. An application that owns its loop
steps a `Session(App)` from it; one that wants nothing of `zui_app`
writes the lines of §6.1 instead.

```zig
try zui_app.run(App, init, options);                 // zui or the platform owns the loop

var session: zui_app.Session(App) = undefined;       // the application owns it
try session.start(.{ .gpa = gpa, .io = io }, options);
defer session.stop();
while (editor.running()) {
    if (try session.step()) |next| editor.redrawAt(next) else break;
}
```

```zig
const App = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = zui_gpu_renderer.Default;
    pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Sources = AppSources }));

    sources: AppSources = .{},

    pub fn init(app: *App, start: zui_app.Start(App)) !void { ... }   // optional; else every field has a default
    pub fn zuiRecord(app: *App, record: *zui.RecordBuilder) void { ... } // optional
    pub fn zuiDeclare(app: *App, ui: *Ui) void { ... }
    pub fn zuiObserve(app: *App, ui: *const Ui, frame: *const Ui.Frame) void { ... } // optional
    pub fn zuiLoader(app: *App, ui: *const Ui, io: std.Io) void { ... } // optional
    pub fn zuiDevice(app: *App, request: zui_app.DeviceRequest) ?zui.AdoptedDevice { ... } // optional: a device the program made (§16.10.1)
    pub fn zuiFrameBudget(app: *App, budget: zui_app.FrameBudget) void { ... }            // optional: what zui leaves of a frame (§16.10.5)
    pub fn deinit(app: *App) void { ... }                              // optional
};
```

- **What it builds.** `contextConfig` takes the renderer's commands,
  stream paths and payload types, and the renderer itself as `Text` when
  it declares `zuiMeasure`, so `zui_app` hands the context the renderer
  to measure with. `Ui` is read from `zuiDeclare`'s parameter.

- **A text contract of its own.** When the renderer does not measure,
  the application builds its `Config` with `.Text = Fonts` and declares
  `pub const Text = Fonts`: `zui_app` makes one (with `init(self) !void`
  and `deinit` if it declares them) and gives the context and the
  renderer a pointer to it. A `Ui` whose `Text` is neither the renderer
  nor `App.Text` is a compile error.

- **What it opens.** A pulled or stepped host declares
  `init(self, io, window: zui.WindowOptions) !void` (title, size,
  visible, resizable, material, title bar; `Options.title_bar = .custom`
  without `features.chrome_regions` makes `start`, or `run`, return
  `error.CustomTitleBarWithoutChromeRegions`) and `deinit`; a pushed
  host is given the same options by `zuiRun`. The renderer may declare
  `init(self, setup: zui.RendererSetup) !void`, or
  `init(self, setup: zui.RendererSetup, text: *const Text) !void` beside
  `App.Text`, and `deinit` (§16.2). `zui_app` starts it once the host
  has opened its first window, with its own allocator and `Io`, that
  window's surface and `Options.renderer_preferences` (by default `.{}`:
  the system's GPU, no validation layers). Each field with a default
  holds it when `init` is called, so a setting made on the type
  survives. `Start(App)` gives the application the allocator, the `Io`,
  the process, its host, its renderer, the `App.Text` it made (`void`
  without one), for the fonts the application adds and the ids they are
  given, and the host's `Waker`.

- **A device the program made.** With `zuiDevice`, `zui_app` asks the
  application for a device before it starts the renderer, giving the
  adapter that drives the main window's display, and again whenever an
  adopted device is lost (§16.10.9); without it, the renderer makes its
  own. With `zuiFrameBudget`, it gives the application each frame's
  budget after the frame clock's wait and before declaring (§16.10.5).

- **The application's part of the record.** `zuiRecord` runs after the
  host's poll and before `beginFrame`: the application sets its zoom
  there and appends events it makes itself, after the host's. Its
  `sources` field holds the `Config`'s `Sources` or points to them, so
  an application that wraps another can use the sources it already has.

- **The application's view of the frame.** `zuiObserve` runs on the UI
  thread with each frame `endFrame` returns, before it is submitted or
  handed to the render thread, so an inspector (§19.7) reads the frame
  before the next `beginFrame`; `zuiLoader` sees only the context.

- **The render thread.** With `zui_render_thread` and more than one
  frame in flight, frames go through a queue of `frames_in_flight`
  entries to a task on the application's `Io` that submits and releases
  them; the UI thread applies host requests before handing a frame over.
  `zuiApply` carries the requests and no frame: the host is told of a
  frame only by `zuiPresenting`, on the render thread, just before its
  submit and so after every frame handed over before it, and learns it
  was shown from the platform, as its clock's `shown`. Attaching and
  detaching a surface, a frame of a window whose every frame the render
  thread holds, on a host that is waited on, and stopping wait for the
  render thread at most `Options.render_thread_answer_ns`, by default
  `zui_app.default_render_thread_answer_ns`, two seconds, longer than a
  slow driver's swap or a GPU's reset. When it does not answer, an
  attach fails with `error.RenderThreadUnanswered`; a window whose frame
  is not released is not polled that turn, its input staying with the
  host, and the turn returns `.immediately`, so a present that blocks,
  as a hidden window's may, does not end the run; a closing window keeps
  its context until a later turn finds the detach done, and `stop` frees
  and closes nothing, leaving the thread running and the session in
  place, and tries again when called again, as `Driver.stop` does on a
  pushed host, where `run` stops the driver once more after `zuiRun`
  returns; `run` leaves such a session allocated if that stop is not
  answered either. A detach after a failed frame that is not answered
  ends the run with `error.RenderThreadUnanswered`.

- **A frame the renderer fails** is drawn again, on the UI thread or the
  render thread alike. The turn that finds the failure detaches the
  window's surface after the frames queued for it, which are released
  undrawn, and the next attaches it again and declares the window.
  `Options.notify` is told once. A window retries at most
  `zui_app.max_frame_retries`, 3, failures in a row, of a frame or of
  attaching again; at the next, `step()` returns the error and the run
  ends, and `error.OutOfMemory` ends it at once.

- **The frame clock.** On a host that declares `zuiFrameClock` and
  `zuiPresenting` (§16.3), each turn reads each window's clock after the
  wait: a window whose clock is not `ready` is neither polled nor
  declared, so its input stays with the host, and waits for
  `.next_display_frame`. `zuiPresenting` is called on the thread that
  submits, just before `zuiSubmit`, with the frame's number and its size
  in pixels, the record's viewport at its scale. A host without a clock
  is treated as always ready.

- **What it reports,** once each, through `Options.notify` (by default
  `std.log`): at start, the host, its capabilities, where frames are
  submitted and why, the optional commands lowered and the services the
  host lacks; then the first time input is dropped by the record
  builder, each limit is exceeded, a source refuses, ids repeat or the
  tree is unbalanced, the renderer fails a frame (`.frame_failed`), the
  host refuses or lacks each kind of service call a frame makes
  (`.service_call_refused`), or the render thread does not answer in
  time (`.render_thread_unanswered`).

- **Content streams** (§16.9). `Start(App).streams`, a
  `zui_app.Streams(App)`, `void` when the renderer shows none, makes and
  destroys streams on the thread that submits:

  ```zig
  app.minimap = try start.streams.make(.{ .producer = .cpu, .max_pixel_size = .{ 512, 512 } }); // .handle, .producer, .device
  app.drawing = try start.io.concurrent(drawMinimap, .{app.minimap.producer});
  ```

  It is called from `init`, `zuiLoader`, `zuiWindowClosed` and `deinit`;
  during `zuiDeclare` it panics. With a render thread, `make` waits for
  it at most `Options.render_thread_answer_ns`, then fails with
  `error.RenderThreadUnanswered`, and a stream made after that is
  destroyed. The waker is `zui_app`'s: a finished frame wakes the host
  and is drawn at the next display frame, by the windows that show a
  stream, by declaring, laying out and drawing a whole frame. On a host
  that places layers, each layer `zuiApply` placed or removed is handed
  to the renderer before the frame that shows it is submitted, so there
  `zuiApply` runs before `zuiSubmit` on the UI thread too. Until
  `Environment.stream_layers` is filled, the host is asked about each
  stream a frame shows. A stream's path is told once when it changes, as
  `.stream_path`, for up to 32 streams at once.

- **Live frame statistics** *(planned: `32-stats:05-collection`)*. In a
  build with `-Dzui-stats`, it times each phase of a frame, writes one
  sample of the frame into a ring the host publishes, and keeps
  `Options.stats.viewer_key` from the application to open the viewer
  (§19.18.7). It reports a ring it could not publish once, as
  `.stats_unpublished`. In any other build none of this is compiled, and
  naming `Options.stats` is a compile error.

- **The host's services** are asked for in declaration with `ui.call`
  (§7.3), or reached through `ServicesOf(App.Host)`, with the host
  `init` was given (`start.host`), from `zuiLoader` or other code
  outside declaration (§16.3). `zui_app` publishes the answers to a
  frame's calls one at a time, though a host may answer on a thread of
  its own. A source that takes answers from both ways needs
  `.producers = .many`.

- **Many windows.** An application whose `zuiDeclare` takes a
  `zui.WindowId` declares each of its windows, and every hook takes the
  window too:

  ```zig
  pub fn zuiDeclare(app: *App, ui: *Ui, window: zui.WindowId) void { ... }
  pub fn zuiSources(app: *App, window: zui.WindowId) *AppSources { ... }      // with Sources, in place of the field
  pub fn zuiRecord(app: *App, window: zui.WindowId, record: *zui.RecordBuilder) void { ... }
  pub fn zuiObserve(app: *App, ui: *const Ui, window: zui.WindowId, frame: *const Ui.Frame) void { ... }
  pub fn zuiLoader(app: *App, ui: *const Ui, window: zui.WindowId, io: std.Io) void { ... }
  pub fn zuiWindowClosed(app: *App, window: zui.WindowId) void { ... }       // after its context is freed
  ```

  Each window has a context of its own, and a source has one reader
  (§14.8), so each window's sources are its own: data shared between
  windows is published into each. `Start(App).windows`, a
  `zui_app.Windows(App)`, opens a window and its context and closes one,
  between frames: opening one during `zuiDeclare` panics. At most
  `zui_app.max_windows` are open. Each turn polls every window, runs
  `zuiRecord`, and declares only those with an event, a new viewport,
  scale, zoom or output format, a `nextFrame` that is due, or no frame
  yet; when a source lacks `zuiPending`, every window is due on every
  turn. It then waits once for the earliest `nextFrame` of all. A window
  the user closes is closed; `run` returns once none is open. Frames,
  attaches and detaches share the render thread's queue, so a closed
  window's frames are released before its context is freed.

- **Who turns the loop** follows the host's loop half (§16.3),
  `zui_app.loopOf(Host)`: `.pulled`, `.pushed` or `.stepped`. `run` on a
  pulled host starts a `Session`, then
  `while (try session.step()) |next| session.wait(next)`, then stops it.
  On a pushed host it hands `zuiRun` a `zui.Driver` over a `Session` and
  returns as `zuiRun` does: when `zuiRun` is `noreturn`, `run`'s type is
  `zui_app.PushedStartError!noreturn`, and nothing after it runs, not
  even a `defer`; Zig does not reject code there, so the caller keeps
  none, and teardown is the application's `deinit`, which
  `driver.stop()` runs. After `zuiRun` returns, `run` stops the driver
  if the host did not. On a stepped host `run` is a compile error:
  `` "zui_app: demo.Host declares neither `zuiWait` nor `zuiRun`, so only the application's own loop can turn it: step a zui_app.Session(demo.App) from that loop" ``.
  `runWith(App, setup, options)` is `run` without a process.

- **`Session(App)`** is one run's state, turned by any loop. It must not
  move after `start`. `start(setup, options)` opens the host's window
  and makes the text, the renderer, the contexts and the application; on
  a pushed host it is a compile error naming `run`. `step()` is one
  turn, and never blocks: it polls each window, runs `zuiRecord`, and
  declares, ends and submits each window that is due, by the rule of
  *Many windows* below, for one window as for many; it returns when the
  next turn is wanted, or null once every window has closed. An
  application with one window is also due on the turn after `wait`,
  since a wait may end for a repaint its record does not show. A window
  whose frames the render thread holds every one of is waited for, on a
  host that is waited on, at most `Options.render_thread_answer_ns`;
  otherwise, or past that, it is not polled, so its input stays with the
  host, and the turn returns `.immediately`. `wait(next)` blocks in the
  host's `zuiWait`, and `frame()` is `step` then `wait`; on a host
  without `zuiWait` both are compile errors:
  `` "zui_app: demo.Host declares no `zuiWait`, so zui_app cannot wait on it; the loop that calls step waits as the zui.NextFrame it returns says" ``.
  `stop()` frees what `start` made, the application first, and closes
  the window, unless the render thread does not finish in time (*The
  render thread*). Each mistake in `App` is a compile error naming it:
  `` "zui_app: demo.App declares unknown `zuiLoder`" ``.

- **Surface loss.** `suspendSurfaces()` (`Driver.suspendSurfaces`) is
  called when the platform takes the windows' surfaces away, as Android
  does on pause or a GPU on a lost device: each window's surface is
  detached from the renderer after the frames the render thread holds
  for it, and turns declare nothing and return `.on_event` until
  `resumeSurfaces()`, which attaches each surface as `zuiSurface` now
  names it and makes every window due. On an error the surfaces stay
  suspended, and those attached are detached again. The contexts, their
  state, the application and its sources live on.

### 19.6 `zui_wire`

A versioned, little-endian encoding of both sides of the frame boundary:
records in, frames out, as deltas from the previous frame. Its version
is 7: 2 gave the scale an axis each, 3 and 4 are the second breaking
change's (§7), 5 gave text its decoration (§9.1), 6 sends the
decorations beside the commands, and 7 gave them `skips_ink`. A stream
of any other version is refused with `error.UnsupportedVersion`.

```zig
pub fn writeHeader(writer: *std.Io.Writer, fingerprint: ?u64) !void   // fingerprintOf(&fonts)
pub fn readHeader(reader: *std.Io.Reader, fingerprint: ?u64) !void    // error.FontsDiffer, UnsupportedVersion
pub fn Encoder(comptime Ui: type) type    // writeRecord(writer, record), writeFrame(writer, frame), writeKeyFrame
pub fn Decoder(comptime Ui: type) type    // init(gpa, .of(Ui)); next(reader): .record or .frame, null at the end
```

- **A record** is its parameters as changes from the last record's (a
  mask, the time since, the fields that changed), its events, where the
  application's and an agent's events begin (§7.5), and its deliveries
  when it has them, so a decoded record replays with each event's
  origin. Every event of §7.1 is encoded, the bytes it points to with
  it; enums are written by their values, so a physical key is its HID
  usage on every platform, and an environment setting by its name, so a
  setting added or removed changes no other's encoding.
- **A frame** is what a renderer and a host take: its number,
  parameters, host requests (§7.3, the text-input session's surrounding
  text, the popups and each content stream's placement among them),
  chrome regions and commands. Hit regions and semantics stay with the
  context that made them. Commands are written against the last frame's:
  runs kept, skipped, inserted, or changed in the fields that differ, so
  a frame that did not change costs a few bytes. `writeKeyFrame` writes
  one whole, for a reader joining the stream.
- **Payloads** (`ImageHandle`, `CustomData`, `MaterialHandle`,
  deliveries) serialize automatically when they are plain data, and
  otherwise must declare `zuiSerialize` and `zuiDeserialize`, checked at
  comptime:
  `` "zui_wire: delivery of source `catalog` holds a pointer (*const Catalog); declare zuiSerialize on it to send it" ``.
  `zuiSerialize(self, serializer)` writes with
  `serializer.write(value)`, and `zuiDeserialize(deserializer)` reads
  with `deserializer.read(T)`, or `deserializer.readBytesUpTo(limit)`
  for a slice of bytes whose length is refused past `limit`; both take
  the wire's own type as `anytype`, so a source that is not sent never
  imports `zui_wire`.
- **The fonts.** A stream's header carries the text contract's
  fingerprint, and a renderer whose fonts differ rejects it rather than
  drawing overflowing text. When either side has no `zuiFingerprint`,
  nothing is checked. A text command is written as its bytes, style and
  line, not its run; the decoder shapes it again with the drawing side's
  fonts, into a run cache of its own that `Capacity` reserves, so the
  run drawn is the one the application measured wherever the
  fingerprints agree (§9.4).
- **Limits.** Encoding allocates only in `init`; the decoder reserves
  what `Capacity` says (by default what the context's limits allow) and
  fails a message that does not fit with `error.CapacityExceeded`, since
  a delta cannot be applied in part. A message cut short fails with
  `error.EndOfStream` and leaves the decoder as it was, so a reader
  given the stream in pieces, as a browser is, reads it again when the
  rest arrives.

A wire renderer and a wire host make a remote client nothing more than a
host plus a renderer:

```zig
// Where the application runs: its host and renderer are the wire's.
pub const Host = zui_wire.Host(Ui);         // records from the client; gives a .wire surface
pub const Renderer = zui_wire.Renderer(Ui); // frames to the client, as changes
try start.host.attach(start.gpa, try server.accept(io));   // in the application's init

// Where it draws: any host and renderer, joined to it by a client.
var client: zui_wire.Client(Ui) = undefined;
try client.init(gpa, io, try address.connect(io, .{ .mode = .stream }), .{ .waker = host.zuiWaker(), .fingerprint = zui_wire.fingerprintOf(&fonts) });
while (try client.frame(&host, &renderer)) {}
```

- **The wire host** reads each record on a task of the `Io`, and a poll
  gives everything that arrived since the last one: the newest viewport
  and scale, and every event in order. Time is the client's: between
  records the host counts on from the last record's `now`, so an `.at`
  wait and a record made after a wake keep the clock the client's events
  carry. The connection ending is the window closing: the next poll
  returns false. Every event it reads is of the `host` origin, since it
  is the remote person's input. Host requests and chrome regions go back
  with the frame, for the client's host to apply, so it declares
  `zuiChromeRegions`. It declares no services, so an application behind
  it finds every `has_*` false and falls back as on a host without them,
  and a service call in the frame is answered `unavailable`.
- **The wire renderer** writes each frame as changes from the last,
  after a header with the application's fonts' fingerprint, and declares
  the commands, colors and payload types `Ui` generates, so `zui_app`
  reports what the client's renderer lowers and `zui_app.contextConfig`
  of it gives back `Ui`'s images, custom payloads, materials and fonts.
  It may submit on a render thread.
- **The client** polls its own host, sends a record when it holds events
  or the viewport or scale changed (not for time passing alone), and
  presents the newest frame that arrived with its own renderer, applying
  its host requests; frames that arrive faster are skipped, but a
  skipped frame's window operation is kept for the next one presented
  unless that asks for its own. It hands the frame's chrome regions to
  its host where that declares `zuiChromeRegions`. Frames are read on a
  task of the `Io`, which wakes the client's host. Closing the client
  closes the application's window: it stops sending, and reads until the
  application has closed its end, so no frame is written into a closed
  connection.

### 19.7 `zui_debug` *(planned: stage 35)*

The inspector: what an application's frame is made of, seen by a person
while the application runs, in a window beside it. It shows the tree of
elements, describes the one under the pointer or chosen, draws marks
over the application's window, and copies elements in a form that a
person or an agent can find in the code. It shows no times: each zone's
time, with every other cost of a frame, is seen in the viewer of
`zui_stats`, in another process (§19.18.8).

**Until it is replaced,** `zui_debug.Inspector(Ui)` is a panel floating
over the application's right edge, which the application declares itself
and hands each frame from `zuiObserve`: the tree, the hovered element
and its configs, the frame's diagnostics, lowerings and fallbacks, and
the zone times of `zui_debug.ZoneTimer`, which
`32-stats:09-tour-without-readout` removes. The rest of this section is
the design that takes its place.

| Part | Built by |
|---|---|
| the snapshot and picking (§19.7.2, §19.7.3) | `35-inspector:02-snapshot-and-picker` |
| the view (§19.7.4) | `35-inspector:03-inspector-view` |
| the build option, the window, its docked form and the keys (§19.7.1, §19.7.5, §19.7.7) | `35-inspector:04-own-window` |
| the marks, and picking from the page (§19.7.6, §19.7.7) | `35-inspector:05-marks-on-the-page` |
| choosing several, and the copied text (§19.7.7, §19.7.8) | `35-inspector:06-copy-elements` |
| what is open (§19.7.12) | `35-inspector:07-source-locations`, `35-inspector:08-stream-capture` |

In the module graph (§3.3), `zui_debug` names `zui_widgets`,
`zui_widgets_data` and `zui_widgets_views`, whose components it is drawn
with, `zui_design`, whose default design it wears, and `zui_testing`,
whose `Selector` checks the selectors it copies; `zui_app` names
`zui_debug`. It compiles for `wasm32-freestanding` and opens nothing
itself. The inspector of another process over the wire is
`13-later:03-remote-inspector`, which would send the snapshot.

#### 19.7.1 What a build contains

`-Dzui-inspector`, an option as those of §3.4 are, is on by default in
Debug and off in ReleaseSafe, ReleaseFast and ReleaseSmall. Given
explicitly, it builds in any mode.

- **With it,** `zui_debug.enabled` is true, and `zui_app` opens, feeds
  and closes the inspector of any application, which writes nothing for
  it.
- **Ids keep their names,** as with `-Dzui-agent` (§19.14.1), so an
  element is `#dashboard.copy` and not a number. The names alone are
  kept: the check of input queries stays `-Dzui-debug`'s (§11.3).
  `Id.dynamic` keeps none.
- **Without it,** `zui_debug.enabled` is false, `zui_app` has no field,
  branch or key for it, and nothing of the module but its `Config` is
  analyzed.
- **An application whose context has no text contract** has no
  inspector, since nothing could draw it; `zui_app` says so once at
  start, and it is not an error.

An application may change the capacities, as it may `zui_agent`'s:

```zig
pub const Config = struct {                 // in zui_debug; an application's `pub const inspector`
    max_elements: ?u32 = null,              // null: the context's own limit; 1 to 1 << 20
    max_configs: ?u32 = null,               // of each kind, as decorations; null: max_elements
    max_text_bytes: u32 = 256 * 1024,       // names, texts and labels in a snapshot; 1024 to 1 << 26
    max_text_per_element: u16 = 256,        // 16 to 4096
    max_chosen: u16 = 64,                   // 1 to 1024
    max_marks: u16 = 512,                   // elements marked at once; 1 to 4096
    max_copied_bytes: u32 = 64 * 1024,      // 1024 to 1 << 24
    commit: []const u8 = "",                // named in the copied text; empty: the one a profiled build is stamped with, if any
};
```

#### 19.7.2 The snapshot

Everything the inspector shows is read from one bounded copy of a frame,
never from the frame. It holds no pointer into the application, so it
outlives the frame, and could be sent to another process: names and
texts are spans of its own bytes, colors are `zui.ExtendedColor`, which
gives back every 8-bit color exactly, and a font, a material or a custom
payload is the text Zig's `{any}` writes for it.

```zig
pub const Snapshot = struct {
    frame: u64,                             // Frame.number
    window: zui.WindowId,
    params: zui.FrameParams,
    environment: zui.Environment,
    diagnostics: zui.Diagnostics,           // §17.2; its source's name is `refusing_source` here
    refusing_source: Span,
    elements: []Element,                    // in declaration order, the root first
    spaces: []Space,
    decorations: []Decoration,              // these five hold an entry for each element that declares one
    effects: []Effects,
    floatings: []zui.Floating,
    contents: []Content,
    semantics: []Semantics,                 // role, label, value and state; empty without features.semantics
    text: []u8,
    left_out: LeftOut,

    pub fn init(gpa: std.mem.Allocator, limits: SnapshotLimits) error{OutOfMemory}!Snapshot
    pub fn deinit(self: *Snapshot, gpa: std.mem.Allocator) void
    pub fn take(self: *Snapshot, ui: anytype, frame: anytype, window: zui.WindowId, omitted: []const zui.Id) void // omitted: subtrees left out, as the marks'
    pub fn bytes(self: *const Snapshot, span: Span) []const u8
    pub fn indexOf(self: *const Snapshot, id: u64) ?u32
    pub fn fingerprint(self: *const Snapshot) u64          // of everything but `frame` and `params'` times
    pub fn pick(self: *const Snapshot, point: [2]f32) ?u32 // §19.7.3
    pub fn allAt(self: *const Snapshot, point: [2]f32, into: []u32) []const u32
};
pub const Element = struct {
    id: u64,                                // an internal one too, from its parent and place (§10.2)
    name: Span,                             // empty for an id that keeps none
    kind: enum(u8) { root, box, text, image, custom, stream },
    parent: ?u32,                           // null for the root
    subtree_end: u32,                       // one past the last element inside it
    depth: u16,
    rect: zui.Rect,                         // as laid out, before any transform
    hit_rect: zui.Rect,
    clip: ?zui.Rect,                        // what the clips inside its space leave of it; null: nothing there cuts it
    space: ?u32,                            // into `spaces`; null: the window's
    context: u32,                           // the element that starts the stacking context it paints in (§8.4)
    z: i16,                                 // its context's, among those of the one around it
    paint_order: u32,                       // the last painted has the highest
    min_size: [2]f32,
    content_size: [2]f32,
    scroll_offset: [2]f32,
    flags: zui.ElementFlags,
    layout: zui.Layout,
    decoration: ?u32,                       // these five index the slices above; null: none, or no room
    effects: ?u32,
    floating: ?u32,
    content: ?u32,
    semantics: ?u32,
};
pub const Space = struct {                  // one for each element with a transform
    parent: ?u32,                           // the space around it; null: the window's
    to_window: zui.Affine,                  // every transform around a point of it, and its own
    from_window: ?zui.Affine,               // null when it is flattened, so nothing in it is under a point
    clip: ?zui.Rect,                        // the clips around its element, in the parent space
};
pub const Span = struct { start: u32 = 0, len: u32 = 0 };
pub const LeftOut = struct { elements: u32 = 0, configs: u32 = 0, text_bytes: u32 = 0 };
pub const SnapshotLimits = struct { max_elements: u32, max_configs: u32, max_text_bytes: u32, max_text_per_element: u16 };
```

- **The configs** are the core's own types where those hold no pointer.
  `Decoration` and `Effects` are `zui.Decoration` and `zui.Effects` in
  `zui.ExtendedColor`, a material in them a `Span`; `Semantics` is the
  node's role, label, value and state, its strings spans; and `Content`
  is a union of a text with its style and the span of its bytes, an
  image, a stream, and a custom payload's span.
- **What the core adds.** `Frame.inspect`'s view gains `clip`, `space`
  (the nearest element, itself included, that declares a transform) and
  `context`, and `Frame.spaceOf(index)` the `Space` of such an element.
  They are worked out when asked, from what the frame already keeps and
  by the rules emission follows (§8.3, §8.4), so a frame nobody inspects
  does no work for them.
- **An element is the same one in the next frame** when its id is. One
  that declares no id has the internal id its parent and place give it,
  so it is known while it keeps its place. Of elements that repeat an
  id, the first is meant.
- **What does not fit is counted.** An element past `max_elements` is
  left out with everything inside it, one past `max_configs` loses that
  config, and a text is cut at a character; `left_out` counts each, and
  the window says "412 of 5,120 elements kept". Nothing is allocated
  after `init`.
- **It is taken only while the inspector is open,** in the turn that
  drew the frame, after `zuiObserve` and before the frame is submitted.
  One is kept, since both windows are declared on the same thread.

#### 19.7.3 Picking

`pick` gives the element seen at a point of the window, and `allAt`
every element there, from the innermost out, as many as `into` holds.

1. **Where it is painted.** The point is taken into each element's space
   by `from_window`. The element is there when its `rect` and `clip`
   hold the point in its own space, and the `clip` of that space and of
   each around it hold it in theirs. So what is scrolled away or cut off
   is not found, and what is moved, turned or scaled is found where it
   is seen.
2. **In paint order,** the last painted first: by stacking context and
   `z` as §8.4 orders them, and inside one by declaration, so a child
   comes before its parent.
3. **What shows nothing hides nothing.** A stacking context that draws
   nothing at the point, as a transparent layer over the whole window
   does, comes after every one that does. Inside a context, an element
   that draws nothing is still found, since a row's gap belongs to the
   row.

It answers what is seen, not what would be pressed: an element that lets
the pointer through is found, and rounded corners count as square ones.
What would be pressed is a mark (§19.7.6).

#### 19.7.4 The window

```text
┌─ Inspector: zui tour (zui_host, gpu) ─────────────────────────────────────────────────────┐
│ [◎ Pick]   Window [main ▾]   Theme [System ▾]   Text [100% ▾]                    [Copy ▾] │
│ Marks  [Borders] [Direction] [Layout] [Spacing] [Alignment] [Transforms] [Clips] [Hits]   │
│ For    (•) the element   ( ) its children   ( ) everything                                │
│ [ Elements ]  [ Diagnostics 2 ]                                                           │
├──────────────────────────────────────────┬────────────────────────────────────────────────┤
│ [ Search names, kinds and text         ] │ #dashboard.kpi:2       chosen [Follow pointer] │
│ ▾ root                          1440×900 │ 208×132 at 472,226                             │
│  ▾ #window                      1440×900 │ #window › … › #dashboard › … › #dashboard.kpis │
│   ▾ #root                       1440×900 │ ────────────────────────────────────────────── │
│    ▸ #title_bar                  1440×48 │ Box      ┌──────────── 208 ────────────┐       │
│    ▾ row                        1440×780 │          │             16              │       │
│     ▸ #rail                      236×780 │          │  16      176×100       16   │ 132   │
│     ▾ #stage                    1204×780 │          │             16              │       │
│      ▾ #content                 1204×780 │          └─────────────────────────────┘       │
│       ▾ #dashboard              1172×700 │ Layout   a column, its children 12 apart;      │
│        ▾ #content               1172×760 │          208 wide, as tall as what it holds    │
│         ▸ #dashboard.greeting    1172×30 │ Style    background ■ #ffffff surface_raised   │
│         ▾ #dashboard.kpis       1172×132 │          corners 8, a shadow                   │
│          ▸ #dashboard.kpi:1      208×132 │ Drawn    not floating, scrolled or transformed │
│ ▌        ▸ #dashboard.kpi:2      208×132 │ Meaning  no semantics                          │
│          ▸ #dashboard.kpi:3      208×132 │ ▸ 31 values at their defaults                  │
├──────────────────────────────────────────┴────────────────────────────────────────────────┤
│ Frame 1,204 of main, 1440×900 at scale 1: 412 elements, all kept                          │
└───────────────────────────────────────────────────────────────────────────────────────────┘
```

The numbers in the drawings and in the example of §19.7.8 are
illustrations; the elements, their ids and their layouts are the tour's.

**The view** is `zui_debug.View(Ui)`, declared the same way in a window
of its own and docked. It is drawn with zui's components on the default
design, whatever the application's own is, so an application whose
styling is broken can still be inspected. Its theme and its text size
are its own.

```zig
pub fn View(comptime Ui: type) type {
    return struct {
        pub fn init(gpa: std.mem.Allocator, comptime config: Config) error{OutOfMemory}!@This()
        pub fn deinit(self: *@This(), gpa: std.mem.Allocator) void
        pub fn declare(self: *@This(), ui: *Ui, snapshot: *const Snapshot) Asked
    };
}
pub const Asked = struct {                  // what `zui_app` carries out
    picking: ?bool = null,
    marks: ?Marks = null,
    marked: Marked = .{},                   // .{ .hovered: ?u64, .chosen: []const u64 }
    inspect_window: ?zui.WindowId = null,
    copy: ?[]const u8 = null,               // for the clipboard
    dock: ?Edge = null,
    close: bool = false,
};
pub const Edge = enum { left, right, top, bottom };
```

- **The tree** starts closed but for its root. A row is its kind's icon,
  or the kind's word where the fonts hold no icon, its name, else its
  kind, the start of its text dimmed, and its size. What is open is kept
  by id, so it stays open as the application's frames change. The search
  matches names, kinds and text, and opens the way to what it finds.
  Only the rows in view are declared. Resting the pointer on a row marks
  its element in the application's window; clicking it chooses it.
- **The details pane** stands beside the tree, or beneath it in a window
  narrower than 640, and takes its size from the divider alone, never
  from what it describes. Each part has its place in it whatever the
  element is, and says "none" when there is nothing to say; what does
  not fit scrolls. The parts, in order: the selector and the path; the
  box, drawn to scale with its padding, gap and size; its layout in
  words; its style, each color a swatch with its hex and its role where
  known, with corners, border, effects and text style; its floating,
  scroll and transform; its semantics; and the values left at their
  defaults, folded away.
- **Whom it describes:** the element under the pointer, in the
  application's window while picking, or in the tree. Once one is
  chosen, it stays with that one until *Follow pointer* is pressed. When
  the chosen element is no longer declared, the last that was known
  stays, under "not in this frame".
- **A color's role** is known when the application offers its tokens,
  `pub fn zuiTokens(app: *const App) *const zui.design.Tokens(Ui, ExtraRoles)`,
  an optional declaration that `zui_app` reads. The roles whose color in
  the element's state is that color are listed, three at most. Without
  it, or when none matches, the hex stands alone.
- **Diagnostics** is a list of its own, its count on the tab: each limit
  exceeded with what was needed, refused publishes, repeated ids, an
  unbalanced tree and, with `-Dzui-debug`, the input queries that can
  never answer, each with its element where one is known, which a click
  chooses. Lowered commands, clamped colors and the fallbacks of
  `zui_app`'s report (§16.6) follow, and are not counted.
- **The toolbar** holds *Pick*, the window inspected when there are
  several, the theme and text size, the marks and what they are drawn
  for, and *Copy*.

#### 19.7.5 Opening and feeding it

`zui_app` does all of it:

```zig
pub const Options = struct {
    ...
    inspector: InspectorOptions = .{},      // in a build with the inspector; naming it in any other is a compile error
};
pub const InspectorOptions = struct {
    key: ?zui.Chord = .{ .key = .f12 },     // opens and closes it; null: none
    pick_key: ?zui.Chord = .{ .key = .f12, .modifiers = .{ .shift = true } }, // opens it if need be, and starts or ends picking
    open: bool = false,                     // open from the first frame
    size: [2]u32 = .{ 960, 720 },           // the first time it opens
    dock: zui_debug.Edge = .right,          // where a host holds one window
};
```

```zig
var options: zui_app.Options = .{ .title = "Harbor" };
if (zui_debug.enabled) options.inspector.open = arguments.inspect;
```

- **A window of its own** where the host opens many
  (`zui_capabilities.windows` is `.many`). `zui_app` opens it between
  frames, whether or not the application's `zuiDeclare` takes a
  `zui.WindowId`. No hook of the application is called for it, it is
  never listed as one of the application's windows, and it takes none of
  `zui_app.max_windows`, though it does take one of the host's. When the
  host refuses it, the application runs on and `Options.notify` is told
  once: `.inspector_not_opened: zui.OpenWindowError`.
- **Its context is its own** (§15.4), of a type of its own: the
  application's renderer, text contract and color type, so the same
  renderer draws it, with no sources and with limits sized for the view,
  whatever the application's are. It shares nothing with the
  application's context but the thread and the snapshot.
- **Feeding it.** After each frame of the window inspected, `zui_app`
  takes the snapshot, and makes the inspector's window due only when its
  `fingerprint` changed. The inspector's window is drawn at most once a
  display frame, by its own frame clock.
- **Both idle.** The inspector asks for no frame of the application's
  but when what is marked, picked or shown by a mark changes, and once
  more after a frame that moved a marked element (§19.7.6). An
  application that waits leaves both windows waiting: neither asks for a
  frame, and nothing polls.
- **Several windows.** It inspects the window its key was pressed in,
  and the toolbar changes to another; while picking, it follows the
  pointer to the window it is over. It never inspects itself.
- **Closing.** Closing the inspector ends picking, takes the marks away
  and frees its context and snapshot, and the application goes on.
  Closing the application's last window closes the inspector, so `run`
  returns.
- **What it remembers.** What is open, chosen and marked is kept while
  the application runs. Its size, theme, text size, divider and docked
  edge are kept between runs, for every application together, in
  `$XDG_STATE_HOME/zui-inspector/window.zon`, or
  `%LOCALAPPDATA%\zui-inspector\window.zon` on Windows; a file that
  cannot be read or written changes nothing else. Its place is kept too
  where the system lets a program place its windows, which Wayland does
  not: `35-inspector:04-own-window` adds the place to §16.3's
  `WindowOptions`. In a browser nothing is kept between runs.

**Docked,** where a host holds one window, as the web's and the
terminal's do. The same view is declared in the application's own
context, after `zuiDeclare` returns, floating over an edge the user
picks, and is as deep as they drag it:

```text
┌───────────────────────────────────────────────────────────────────────────────────────────┐
│ ⚓ Berthline  Port of Saltmere ▾   [ Search vessels, berths, commands… ]             06:12 │
├──────────────┬────────────────────────────────────────────────────────────────────────────┤
│   Dashboard  │  ┌ In port ────┐ ┏ Waiting ━━━━┓ ┌ Berth use ──┐ ┌ Crane moves ┐           │
│   Harbour    │  │ 4           │ ┃ 3           ┃ │ 67 %        │ │ 84 /h       │           │
│   Schedule   │  └─────────────┘ ┗━━━━━━━━━━━━━┛ └─────────────┘ └─────────────┘           │
╞══════════════╧════════════════════════════════════════════════════════════════════════════╡
│ [◎ Pick] [Marks ▾] [Elements] [Diagnostics 2] [Copy ▾]               Dock [Bottom ▾]  [×] │
├──────────────────────────────────────────┬────────────────────────────────────────────────┤
│ [ Search names, kinds and text         ] │ #dashboard.kpi:2       chosen [Follow pointer] │
│         ▾ #dashboard.kpis       1172×132 │ 208×132 at 472,226                             │
│          ▸ #dashboard.kpi:1      208×132 │ Layout   a column, its children 12 apart;      │
│ ▌        ▸ #dashboard.kpi:2      208×132 │          208 wide, as tall as what it holds    │
│          ▸ #dashboard.kpi:3      208×132 │ Style    background ■ #ffffff surface_raised   │
└──────────────────────────────────────────┴────────────────────────────────────────────────┘
```

It covers what lies beneath it, and does not make the application's
layout narrower: a layout inspected at another size than its own would
be another layout. The user moves it to another edge to see beneath it.
Its elements and text count against the application's limits, after the
application's own, so what does not fit is the inspector's, and it is
left out of the snapshot. A target compiles one form, the window or the
docked one, by its host's capabilities.

#### 19.7.6 The marks

What the layout is doing, drawn over the application's window:

```zig
pub const Mark = enum { borders, direction, layout, spacing, alignment, transforms, clips, hit_areas };
pub const Marks = struct {
    shown: std.EnumSet(Mark) = .initEmpty(),
    scope: enum { element, children, all } = .element,
};
```

| Mark | Draws |
|---|---|
| `borders` | the box as laid out, a thin line inside its edge |
| `direction` | an arrow from the first child to the last, along a row or down a column |
| `layout` | a tag at the box's top leading corner: `row`, `column`, `wrap`, `float` or `scroll`, more than one when it is |
| `spacing` | the padding as tinted bands along the edges, and each gap as a tinted band with a line through its middle, each with its size |
| `alignment` | on each axis, a line where the children are aligned: at the start, the middle or the end |
| `transforms` | the box before, its corners alone, and after, whole, with a tag: `15° 1.2×` |
| `clips` | the part that the clips around it leave, its corners bracketed, tagged `clip` |
| `hit_areas` | where it takes a press, a double line, tagged with its size |

- **For what.** `element` is the element hovered and those chosen,
  `children` each of those and its children, `all` every element of the
  frame. The element hovered or chosen always has an outline and its
  selector and size on a tag, whatever is switched on.
- **Told apart without color.** Each mark has its own line, shape or
  word, as the table says. A tag or a size that has no room is left out.
- **Where the element is seen.** A mark is declared inside boxes that
  repeat the transforms and clips around its element, so it turns,
  scales and is cut as the element is. `borders` and `clips` are not cut
  by the clips, so that what is cut off can be seen.
- **They change nothing of the application's.** They are declared after
  `zuiDeclare` returns, in one element that floats over the root with
  `.stack = .frame` above everything, takes no space, lets the pointer
  through and reports no semantics. The application's commands are those
  it would have drawn without them, in the same order, and the marks'
  come after. They take only the elements, text, effects and commands
  the application left, so past a limit it is a mark that is dropped,
  and the inspector says how many. The application's `zuiObserve` sees
  them in the frame.
- **One frame behind.** Marks are drawn from the snapshot of the frame
  before. After a frame that moved a marked element, `zui_app` draws one
  more, so they are right as soon as the application is still.

#### 19.7.7 Keys and presses

- **The two keys are kept from the application.** Before `zuiRecord`,
  `zui_app` takes the presses, repeats and release of `key` and
  `pick_key` out of the host's events, as it does the statistics
  viewer's Ctrl+Shift+F12 (§19.18.7). A key is taken only with exactly
  its modifiers. Events of another origin (§7.5) are left alone.
- **Picking** is switched on by *Pick* or `pick_key` and lasts until
  either is pressed again, Escape is pressed or the inspector closes.
  Meanwhile, in the application's windows:

| Input | Does |
|---|---|
| the pointer moves | marks the element `pick` gives, and describes it unless one is chosen |
| click | chooses it alone |
| Shift+click | adds it to those chosen, or takes it away |
| drag | chooses the outermost elements that lie wholly inside the rectangle; with Shift, adds them |
| right click, or a long press | opens the tree down to it, scrolls to it and chooses it; again at the same place, its parent, and so on up to the root |
| Escape | ends picking, and keeps what is chosen |

- **What the application is given while picking.** Moves with no button
  held, and the wheel, so its hovers and tooltips show and its lists
  scroll, and every key but Escape. Presses, releases and the moves
  between them are taken from the record, and so are all of a touch or a
  pen in contact.
- **No press is ever cut in two.** Whoever was given a press is given
  its moves and its release, though picking began or ended in between.
- **In the tree,** a click chooses one row, Ctrl+click adds or takes
  away, and Shift+click chooses the rows between. Docked, the view takes
  its own presses, picking or not.
- **At most `max_chosen`** are chosen; one more is not added, and the
  window says so.

#### 19.7.8 The copied text

*Copy* writes what is chosen to the clipboard, in one of three forms.
Ctrl+C in the inspector copies the first.

| Form | Holds |
|---|---|
| for an agent | the text below |
| the selectors | one selector a line, and nothing else |
| JSON | all that the text says, as one object |

**For an agent,** plain and short, and in the grammar an agent already
reads: the elements as §19.14.3's `layout` shows them, each named by a
selector of §19.14.4 in place of a handle, which only a session has.

```text
The Open button is not level with its text, and this card looks too tall.

zui tour (zui_host, gpu), Debug, commit 7e16917b
window main: 1440×900 at scale 1, zoom 1; light, normal contrast, en-US, left to right

1. #dashboard.kpi:2
   column 208×132 at 472,226 padding 16 gap 12 fixed(208)×fit
   path: #window/#root/#stage/#content/#dashboard/#content/#dashboard.kpis
   style: background #ffffff (surface_raised), corners 8, shadow
   texts: "Waiting", "3"

2. #=91c4e07b5a2d3f68
   row 692×28 at 266,494 gap 8 align y center grow×fit
   path: #window/#root/#stage/#content/#dashboard/#content/#dashboard.needs
   no id: a row, child 3 of 4 of #dashboard.needs
   texts: "3 berth requests waiting", "Open"

in common: both inside #dashboard
diagnostics: none
```

- **The note** is what the user typed beside *Copy*, first and as typed;
  without one, the text begins with the application.
- **The application:** `Options.title`, the optimize mode, and the
  commit when one is known (§19.7.1), then the window as §19.14.3's
  `describe` says it.
- **Each element,** in tree order: its selector; its line of `layout`;
  the named elements around it, as a path a selector may take; its style
  where it differs from the defaults; the first texts inside it; its
  role, label and state when it declares semantics; and the diagnostics
  that name it. An element whose id keeps no name also says its kind and
  its place in the nearest element that has one.
- **What they have in common:** the nearest named element around all of
  them, and the values that differ from the defaults and are the same in
  each. It is left out for one element.
- **Its selector** is the first of these that matches it alone in the
  snapshot, which the inspector checks before it writes it:
  1. its id's name, with its role and label when it has them, as an
     exported script writes it:
     `#dashboard.copy&button["Copy summary"]`;
  2. its name alone: `#dashboard.kpis`;
  3. its role and label: `button[Open]`;
  4. its name and its place among those of the name, in tree order:
     `#dashboard.kpi:2`, as an indexed id is named;
  5. its id's hash, `#=91c4e07b5a2d3f68`, which an element with no id of
     its own keeps while it keeps its place, with `:n` where the id is
     repeated.
- **What was typed is left out.** A text inside a node whose role is
  `text_field` or `search_field`, and that node's value, are written
  `(12 characters typed, left out)` unless the user ticks *Include typed
  text*. What a concealed field holds (§13.5) is never written, and
  neither is its length. In a context without `features.semantics`
  nothing says which element is a field, so every text inside a
  focusable element is left out, a button's label with it, until the box
  is ticked.
- **JSON** holds `note`, `application`, `window`, `elements`, `common`
  and `diagnostics`, each left out when empty. An element holds
  `selector`, `path`, `kind`, `rect` (`[x, y, width, height]`),
  `layout`, `style`, `place`, `semantics`, `texts` and `diagnostics`:

```json
{"selector":"#dashboard.kpi:2","path":["#window","#root","#stage","#content","#dashboard","#content","#dashboard.kpis"],"kind":"box","rect":[472,226,208,132],"layout":{"direction":"column","padding":16,"gap":12,"width":"fixed(208)","height":"fit"},"style":{"background":{"color":"#ffffff","roles":["surface_raised"]},"corners":8,"shadow":true},"texts":["Waiting","3"]}
```

The writer of a `layout` line and the search for a selector are
`zui_testing`'s, beside `Selector`, so `zui_agent` and the inspector use
one of each and cannot come to disagree. The first of
`29-agents:02-attach-and-outline` and `35-inspector:06-copy-elements` to
be built writes them. The text goes to the clipboard through the host's
service; on a host without one, it is shown selected in the window.

#### 19.7.9 Limits

Every capacity is fixed when the inspector opens, and fails as §17.2
says: what fits is kept, the rest is counted and shown, and the
application's frame is never held up or changed.

| Capacity | Default | Past it |
|---|---|---|
| `max_elements` | the context's own | an element is left out with everything inside it, counted in `left_out.elements` |
| `max_configs` | `max_elements` | the element is shown without that config, counted in `left_out.configs` |
| `max_text_bytes` | 256 KiB | names and texts are cut at a character, counted in `left_out.text_bytes` |
| `max_text_per_element` | 256 bytes | the text is cut at a character and ends in `…` |
| `max_chosen` | 64 | no more are chosen, and the window says so |
| `max_marks` | 512 | the elements hovered and chosen are marked first, then the rest in tree order; the toolbar says how many are not |
| `max_copied_bytes` | 64 KiB | the text ends at the last whole element that fits, then `and 7 more` |

Memory for the snapshot and the window's context is allocated when the
inspector opens. When there is none, it does not open, and
`Options.notify` is told once, `.inspector_out_of_memory`.

#### 19.7.10 Compile errors

Each is pinned by a compile-error case:

- `Options.inspector` in a build without the inspector:
  `"zui_app: Options.inspector needs -Dzui-inspector, which is on by default in Debug only"`,
  inside Zig's error for the struct initialization.
- An application's `inspector` of another type:
  `"zui_app: demo.App.inspector must be a zui_debug.Config, got comptime_int"`.
- A capacity out of its range:
  `"zui_debug: Config.max_chosen must be from 1 to 1024, got 0"`, and in
  the same words for every capacity of §19.7.1.
- An application's `zuiTokens` of another type:
  `"zui_app: demo.App.zuiTokens must be fn (*const demo.App) *const zui.design.Tokens(Ui, ExtraRoles), found fn (*demo.App) u32"`.
- `View` given a context without text:
  `"zui_debug: View needs a context with Config.Text, which draws it"`.
- `View` named in a build without the inspector:
  `"zui_debug: View needs a build with -Dzui-inspector, which is on by default in Debug only"`.

An application's `inspector` and `zuiTokens` are checked in every build,
with the inspector off too.

#### 19.7.11 What it costs

- **A build without it:** nothing. The instruction counts and the size
  of the program are those of a build that never had it.
- **Built and closed:** each turn, one comparison, and one look at each
  key event for the two keys; and ids that keep their names. No
  snapshot, no context and no memory. `counts`, which measures the core
  without `zui_app`, does not change.
- **Open:** a snapshot for each frame of the window inspected, one pass
  over its elements, on the application's thread, and the inspector's
  own frames there too. So an application is slower while it is
  inspected, and its times are not to be judged then.

Measured by the item that builds each part: the snapshot's time and
memory for 1,000 and 10,000 elements
(`35-inspector:02-snapshot-and-picker`); a frame of the view over 10,000
elements, all open (`35-inspector:03-inspector-view`); `counts` and the
program's size with and without it, the window's memory, and what an
idle application costs with it open (`35-inspector:04-own-window`). No
budget is set for an open inspector until those are known.

#### 19.7.12 What is open

Two things the inspector could know beyond the frame are the owner's to
choose (§22; `docs/roadmap/decisions.md`, *Open* 13), after a prototype
of each. Nothing in this section depends on either.

- **The source line that declared an element**
  (`35-inspector:07-source-locations`). Until it is settled, the copied
  text ties an element to the code by its name and path alone. A line
  would be one more part of the details pane and of the copied text.
- **The application's log, output and errors**
  (`35-inspector:08-stream-capture`). They would be a tab beside
  *Diagnostics*.

### 19.8 `zui_color`, `zui_icons`

OKLab, OKLCH and HSL conversion, mixing and palettes, all usable at
comptime; icon names to codepoints in an icon font, drawn as text. For
work in linear light, as `zui_design`'s, `Oklch.toLinearInGamut()` gives
a color's channels brought into sRGB by reducing its chroma,
`colorOfLinear` encodes linear channels to a `zui.Color`, `isInGamut`
tests them, and `linear_of_byte` is each sRGB byte's linear value.

`zui_icons` names the icons of Tabler Icons (MIT) that `zui_fonts`
bundles as `tabler_icons`, a subset of at most 64 glyphs: the
components' icons (§18.1's `Icon`) and the common ones an application
reaches for first, such as `plus`, `settings`, `trash` and `user`.
`zui_icons.Name` is an enum of them, by Tabler's names with `_` for `-`;
`codepoint(name)` is its codepoint in the font and `utf8(name)` the text
that draws it, comptime-known for a comptime name. `zui_icons.tabler` is
a `zui.design.IconSet`, each `Icon` in Tabler's glyphs, danger as
`alert_octagon` so every status glyph differs from the others in shape.
An application adds the font and names it in its design:

```zig
const tabler_icons = try text.addFont(zui_fonts.tabler_icons);
var app_design = zui_design.default;
app_design.icons = zui_icons.tabler;
app_design.type.fonts.icons = @intFromEnum(tabler_icons);

ui.text(zui_icons.utf8(.settings), .{ .font = tabler_icons, .size = tokens.icon_sizes.get(.medium) });
```

A design that names an icon font without `icons`, or `icons` without a
font, resolves to no icons, and resolved at comptime fails with
"zui_design: demo.design names an icon font in type.fonts.icons but
gives no icons, each zui.design.Icon's codepoint in it" or "zui_design:
demo.design gives icons but names no icon font in type.fonts.icons to
draw them in". A component asked for an icon under a design without one
draws none and counts it in `Diagnostics`.

### 19.9 `zui_motion`

`Pace`, `Easing`, `TweenOptions`, `SpringOptions`, `tween` and `spring`
live in the core as `zui.motion`, since `zui.design.Tokens` carries the
design's motion as their options; `zui_motion` re-exports them under its
own name. They are tweens and springs over `state(id, T)` and `dt()`,
which ask for the next frame while they move, for a frame at the instant
a delayed one starts, and for none at rest. Each options names its
`pace`, `instant`, `quick`, `standard` (the default) or `slow`, and
finishes instantly when the pace is `instant` or
`Environment.dropsMotion(pace)` drops it: `some` drops `slow`, `most`
`standard` too, and `all`, what the system's `reduced_motion` means,
every pace. A looping animation, such as a spinner's turn, a skeleton's
shimmer or an indeterminate bar's sweep, asks with `.slow`, so it stops
first. `Easing` adds `overshoot`, a cubic back-out that passes its
target by about a tenth and settles back. A spring's `damping_ratio`, 1
by default and held between 0.1 and 1, swings it past its target below
1; `SpringOptions.settlingIn(seconds, damping_ratio, pace)` makes one
that comes to rest in about `seconds`, and `settlingSeconds()` reads
that time back. Exit animations use the core's ghost buffer: an element
with an `exit` keeps emitting its last commands for `exit.seconds` after
it is last declared, taking no space and receiving no hits, from
`limits.exit_ghost_commands` (0 compiles it out). The commands are those
its subtree emitted in that frame, inside the clip and transforms around
it, drawn at the end of their layers, a newer ghost over an older one;
they do not follow a container that scrolls afterwards. A fade
multiplies the alpha of every color they draw by an opacity from 1 to 0,
linear or cubic as `zui_motion`'s easings; `.none` holds them unchanged
and asks only for a frame at the instant it ends, and a fade asks for
the next frame while it lasts. The fade is chosen once per ghost per
frame, so `.none` runs no alpha code and `.linear` no easing, and no set
of fades is declared. An element inside another that leaves with it is
drawn only in the outer one's ghost. A ghost is dropped when its element
is declared again, and at once when the environment's reduced motion
drops its `exit.pace` (`standard` by default), every ghost under `all`.
A ghost whose commands or text do not fit is not kept, and reported as
`exit_ghost_commands`.

### 19.10 `zui_tracy`

`zui_tracy.Tracer` traces into the Tracy profiler, and
`zui_tracy.frameMark()` ends a frame in its frame graph. Tracy is a lazy
dependency, fetched and linked only by a build with `-Dzui-tracy=true`.
Without it, `Tracer` is `void`, so an application keeps
`.features = .{ .Tracer = zui_tracy.Tracer }` in its `Config` and pays
nothing until it builds with Tracy.

### 19.11 `zui_design`

The default maker of `zui.design.Tokens` (§18): `Preferences.from` the
environment and the user's choices, and
`resolve(design, preferences, *Tokens)`, which makes palettes from
seeds, solves every declared pair's contrast and color vision, applies
the density and the type scale, and returns what it repaired, without
allocating, and `checkDistinguished(design, components)`, which checks
each component's `zuiDistinguish` pairs against a design at comptime. It
also holds the audit of a finished frame (`audit`), the axes and levels
of a component's permutations (`Permutations`, `PermutationKey`); the
verdict file and report the review writes (§18.8) are `zui_review`'s, in
`apps/review/`. `zui_design.default` is zui's own design: one accent
(OKLCH L 0.55, C 0.17, H 258) on cool neutrals of the same hue, Atkinson
Hyperlegible's x-height at 16 on a 1.2 scale, `smooth` controls, `soft`
containers and popups, pill chips and indicators, and `continuous`
corners. Its motion eases out over 0.08 s for a press and 0.12 s for a
change of state, springs a switch, a toast, a drawer and a reordered
item, and presses a control to 0.97 of its size. Its fonts are left for
the application to fill from its `FontId`s, and it resolves at comptime
in every scheme with nothing repaired.

`resolve` reads the factors and the needs (§18.3), and *(planned:
`11-polish:66-colors-from-bases` to `11-polish:75-pinned-colors`)* the
bases (§18.4) where it reads the tables today; `densityOf` and
`designIndexOf` answer the names the factors make, `choose` writes one
setting into `Choices`, and `settings` describes each factor and need as
data (§18.10). `zui_design.default` presets `comfortable` spacing,
`regular` text, the `application` face, `continuous` corners, a `smooth`
control and `thin` borders, and gives no page, so its pages are today's.

### 19.12 `zui_profile`

A profiler any application on zui runs with one build option.
`zui_profile` is a module on the public API that collects zones, marks,
I/O, waits and counters into rings made at `init`, and writes them to a
raw trace. It is a tracer of the tracer contract (§16.5), so the core's
zones arrive through it beside the application's own. `zui-profile`, a
native program in `profile/`, reads the trace after the run, writes a
report for a person and one for an agent, answers queries over the
trace, and puts the machine into a steady state and back. The viewer,
`apps/profile/`, is an application on zui like the tour. `zui_profile`
imports only `zui`, `zui_clock`, whose clock it shares with `zui_stats`
(§19.18.4), and its own build options, `zui_profile_options`.

#### 19.12.1 Turning it on

A build with `-Dzui-profile=true` compiles the collector. Without it,
`zui_profile.enabled` is `false`, `Tracer` is `void`,
`TracerOver(Inner)` is `Inner`, `Io(inner)` returns `inner`, `Zone` has
no fields, and `zone`, `mark`, `observe`, `flush`, `init` and `deinit`
are empty inline functions. An application keeps
`.features = .{ .Tracer = zui_profile.Tracer }` in its `Config` and its
`zone(@src())` calls in its code, and pays nothing until it builds with
the profiler: no code, no memory and the same instruction counts. The
checks of §19.12.11 run in both builds, so a mistake fails the build
either way.

A run is one per process, since the tracer contract keeps no tracer
value. It starts at `init` and ends at `deinit`:

```zig
pub fn init(gpa: std.mem.Allocator, io: std.Io, output: zui_profile.Output, comptime config: zui_profile.Config) zui_profile.InitError!void
pub fn deinit() void
pub fn flush() void
pub fn frameTimes() std.EnumArray(zui.TraceZone, u64)   // nanoseconds
pub fn frameTicks() std.EnumArray(zui.TraceZone, u64)   // the same, in the clock's ticks (planned: 32-stats:05-collection)

pub const Config = struct {
    name: []const u8 = "",                  // the application's name, in the trace and both reports; empty takes the executable's
    commit: []const u8 = "",                // the application's commit; empty takes the one git gave the build, or is reported as unknown
    max_threads: u16 = 16,                  // threads that may record; 1 to 1024
    records_per_ring: u32 = 1 << 16,        // 16-byte records in each thread's ring; a power of two, 64 to 1 << 24
    chunk_records: u32 = 1 << 12,           // records the writer copies at once; a power of two, at most records_per_ring
    writer_interval_ns: u64 = 10 * std.time.ns_per_ms,
    max_zones: u16 = 4096,                  // the application's zones and marks; 1 to 60000
    max_wrapped_ios: u8 = 4,                // Ios wrapped by Io(inner); 0 wraps none
    wait_frames: u8 = 8,                    // return addresses kept with each wait; 0 to 32
    max_pending_tasks: u16 = 1024,          // tasks started and not yet awaited whose awaits find their ids; 1 to 65535
    max_modules: u16 = 256,                 // loaded executables and libraries named in the trace
    max_regions: u16 = 256,                 // labelled ranges of memory
    counters: std.EnumSet(Counter) = default_counters, // §19.12.6; empty, and suggested_counters reads five
    sampling: Sampling = .{},               // §19.12.6
    frame_interval_ns: u64 = 16_666_667,    // the display's frame interval, until the frame clock gives it
};

pub const Output = union(enum) {
    path: []const u8,                       // a file created through the Io, relative to its working directory
    writer: *std.Io.Writer,                 // where the Io has no files, as in a browser
};

pub const InitError = error{ AlreadyRunning, OutputUnavailable } || std.mem.Allocator.Error;
```

```zig
pub fn main(init: std.process.Init) !void {
    try zui_profile.init(init.gpa, init.io, .{ .path = "harbor.trace" }, .{ .name = "harbor", .commit = build_options.commit });
    defer zui_profile.deinit();
    try run(init.gpa, init.io);
}
```

- **`init`** allocates every ring and table from `gpa`, once, calibrates
  the clock, measures its own cost (§19.12.4), reads the machine and its
  state (§19.12.5), writes the trace's first sections, starts the
  writer, and turns recording on. It takes the application's own `Io`,
  not one wrapped by `Io(inner)`, so the writer's work is not recorded
  as the application's. A second `init` before `deinit` returns
  `error.AlreadyRunning`; an output it cannot create,
  `error.OutputUnavailable`. Off, it returns at once.
- **`deinit`** turns recording off, stops the writer, copies what the
  rings still hold, writes the closing sections, frees what `init`
  allocated and, for a trace written to a file, starts
  `zui-profile view` on it through the `Io`, which writes its reports
  and opens the viewer, when `zui-profile` is on the `PATH`, printing
  the command otherwise. A zone before `init` or after `deinit` records
  nothing.
- **`flush`** copies full rings to the trace on the calling thread, for
  an `Io` with no concurrency (§19.12.3). It is recorded as the zone
  `profile_flush`, which the analyzer leaves out of the application's
  time.
- **`zui_app`** calls `init` before the first frame and `deinit` after
  the last when the profiler is on, with the `Config` the application
  declares as `pub const profile: zui_profile.Config`, or the defaults,
  and `observe` on each frame, writing `zui-profile.trace` in the
  working directory; it wraps its `Io` by `Io(inner)` for the
  application's `zuiLoader` and sources. So an application on `zui_app`
  built with `-Dzui-profile=true` and run as usual writes a trace.
- **`zui_profile` reads no environment variable and no argument.** An
  application that profiles only on request calls `init` when its own
  flag says so.

It combines with the other tracers by wrapping, as `zui_stats.ZoneTimer`
does (§19.18.1). `zui_profile.Tracer` is `TracerOver(void)`, and
`TracerOver(Inner)` records each zone and passes it on to `Inner`:

```zig
const Tracer = zui_profile.TracerOver(zui_tracy.Tracer);  // into the trace and into Tracy
const Ui = zui.Context(.{ .Text = Fonts, .features = .{ .Tracer = Tracer } });
```

`frameTimes()` is the nanoseconds the calling thread's last frame spent
in each `zui.TraceZone`, converted by the calibration so far, and
`frameTicks()` the same before conversion. With the profiler on,
`ZoneTimer` is not needed: a build with `-Dzui-stats=detailed` takes its
zones from `frameTicks()` and puts no `ZoneTimer` in the chain. One the
application puts there still works, and its own clock readings are
recorded as part of each zone.

#### 19.12.2 The application's zones

```zig
pub fn zone(comptime source: anytype) Zone                  // source: @src()
pub const Zone = struct { pub fn end(self: Zone) void };
pub fn mark(comptime label: anytype) void                   // label: a string
pub fn region(comptime label: anytype, bytes: []const u8) void
pub fn observe(comptime Ui: type, diagnostics: *const zui.Diagnostics) void
```

`zone(@src())` begins a zone and returns it; `end` ends it, so `defer`
ends it with its scope. Its name and source location are fixed at
comptime: each call site is one static entry naming its function, file,
line and column, with a count of its calls kept beside it, which counts
every call, also those whose records were dropped. An entry takes its id
in the trace's zone table on its first call, once, by one
compare-and-swap. Zones nest, on the thread that began them, with the
core's.

`mark("opened settings")` records an instant with its label, so an
application or a script can say when something happened. A mark is a
static entry like a zone. `region("thumbnail cache", cache.bytes())`
labels a range of memory, so the analyzer names it when a sampled load
falls in it (§19.12.6). `observe(Ui, &frame.diagnostics)` keeps, for
each `zui.Limit`, the most a frame has needed (`Diagnostics.needed`)
beside its value in `Ui.limits`, and the frame it was reached in. A
context whose `Tracer` is not `void` sets `needed` for `state_slots`,
`measure_cache_entries` and `string_cache_entries` to what each holds at
the frame's end, so their high-water marks are read in every run; one
without a tracer sets them only when they overflow, and pays nothing.

```zig
fn decodeThumbnail(bytes: []const u8, into: *Image) !void {
    const zone = zui_profile.zone(@src());
    defer zone.end();
    try png.decode(bytes, into);
}

fn openSettings(app: *App) void {
    zui_profile.mark("opened settings");
    app.panel = .settings;
}
```

#### 19.12.3 The collector

Each thread records into a ring of its own, made at `init`. A thread
claims a ring on its first record, by one atomic increment; a thread
that claims it inside a task of a wrapped `Io` gives it back when that
task ends, and takes it back on its next record if no other thread has
taken it over. A thread that finds every ring claimed takes over one
given back, whose records the writer copies first, and the writer writes
the ring's `THRD` again for its new thread; with none given back, it
records nothing and its records are counted, and it tries again at its
next record. So `max_threads` bounds the threads recording at once, not
the threads a run ever had. A record is 16 bytes, little-endian in the
trace:

| Bytes | Field | Holds |
|---|---|---|
| 0–7 | `ticks` | a reading of the clock (below); for `address` and `region` records, an address |
| 8–9 | `zone` | an id in the zone table (§19.12.7) |
| 10 | `kind` | what the record is (below) |
| 11 | `detail` | by kind: the counter, an I/O result, a position in a stack, a start or an end |
| 12–15 | `value` | by kind: a counter's half, a task id, a byte count, a count of records dropped |

| `kind` | Name | `zone` | `detail` | `value` |
|---|---|---|---|---|
| 0 | `begin` | the zone | 0 | 0 |
| 1 | `end` | the zone | 0 | 0 |
| 2 | `mark` | the mark | 0 | 0 |
| 3 | `counter` | the zone at whose boundary it was read | the counter (§19.12.6) | its low 32 bits |
| 4 | `counter_high` | as `counter` | as `counter` | its high 32 bits, written before a `counter` whose high half changed since the thread's last |
| 5 | `io_begin` | the `std.Io` operation | 0 | the task it ran in, 0 for none |
| 6 | `io_end` | the `std.Io` operation | 0 done, 1 failed, 2 canceled | its bytes, saturating |
| 7 | `spawn` | `async` or `concurrent` | 0 | the task started |
| 8 | `task_begin` | `task` | 0 | the task |
| 9 | `task_end` | `task` | 0 | the task |
| 10 | `await_begin` | `await` or `cancel` | 0 | the task awaited |
| 11 | `await_end` | `await` or `cancel` | 0 | the task awaited |
| 12 | `address` | as the record before it | its position in the stack, from 0 | 0 |
| 13 | `region` | the region's label | 0 its start, 1 its end | 0 |
| 14 | `usage` | the `zui.Limit` | 0 | the most a frame needed, written when it rises |
| 15 | `gap` | 0 | 0 | the records dropped, saturating |

The clock is the processor's timestamp counter: `rdtsc` on x86 when
`cpuid` reports it invariant, `cntvct_el0` on ARM, and elsewhere, or on
an x86 whose counter is not invariant, the monotonic clock, read through
the `Io` in nanoseconds. `init` and `deinit` each read the counter
between two readings of the monotonic clock, five times, keeping the
pair whose readings were closest; the two pairs give the counter's rate,
and the trace records both.

**Recording takes no lock, makes no system call and formats nothing.** A
zone's begin reads the thread's ring, the clock and the entry's id, adds
1 to the entry's count, and writes one record; its end writes one more.
The ring has one producer, its thread, and one consumer, the writer: the
thread publishes its head with a release store, and the writer its tail.

**The writer** copies each ring's records to the trace, `chunk_records`
at a time, through the `Io` given to `init`. It runs as a task the `Io`
runs concurrently (`io.concurrent`): `zui_profile` starts no OS thread
of its own. It wakes every `writer_interval_ns` and records its own work
as the zone `profile_writer`, on a ring of its own. An `Io` with no
concurrency has no writer: each ring then fills and drops, unless the
application calls `flush` between frames.

**A ring the writer has not emptied drops, and never waits.** A record
that does not fit is counted and not written, and so is every record
after it until the ring is half empty; then a `gap` record carries the
count. The analyzer ends every zone open at a gap at its start, marked
cut, and ignores an `end`, an `io_end` or an `await_end` whose begin
fell in it. So a trace that dropped is still whole: fewer zones, never
wrong ones.

#### 19.12.4 Its own cost

At `init`, the collector times a thousand empty zones, in ten batches of
a hundred on the thread that called `init`, and writes each batch's
ticks to the trace. The analyzer takes the median batch as the cost of
one zone, its begin and end recorded, and subtracts it from each zone's
total for every zone recorded inside it, so a zone's time is its code's
and not the collector's. Both reports state the cost per zone, and §20.2
holds it under 20 ns. Counters read at a zone's boundaries (§19.12.6)
are measured the same way, in a second thousand zones, and reported
apart: both reports state the cost of a zone with counters, which has no
budget. The calibration's zones are recorded as the zone
`profile_calibration` and are no part of the application's time.

#### 19.12.5 The raw trace

The trace is one file, versioned and self-describing. It begins with a
16-byte header and continues with sections; every integer is
little-endian on every target, and a string is a `u16` length and that
many bytes of UTF-8. Each section is a 16-byte header, a tag of four
ASCII bytes, a `u32` 0 and a `u64` length of its payload, followed by
the payload and zeros to the next multiple of 8 bytes.

| Bytes | Header field |
|---|---|
| 0–7 | the magic, `ZUIPROF` and a line feed (`5A 55 49 50 52 4F 46 0A`) |
| 8–9 | the format version, `u16`, 1 |
| 10–15 | zeros |

| Section | Written | Payload |
|---|---|---|
| `RUN ` | once, first, at `init` | the wall-clock time `init` ran, `i64` ns since the Unix epoch, 0 unknown; the process's id, `u32`, and the instant it was created, `u64` ns of the monotonic clock, 0 unknown; the build mode, `u8` (0 Debug, 1 ReleaseSafe, 2 ReleaseFast, 3 ReleaseSmall); the clock, `u8` (0 `rdtsc`, 1 `cntvct_el0`, 2 the monotonic clock); the `Config`'s capacities, each `u32`, in the order of the table of §19.12.10; then strings: the name, the commit, the target triple, the OS and its version, the executable's path, where the name came from (`Config.name`, the executable's name) or why there is none, and where the commit came from (`Config.commit`, git at build time) or why there is none |
| `MACH` | once, at `init` | the CPU's model, a string; logical and physical cores, `u16` each, 0 unknown; the cache line and the L1 data, L2 and last-level caches' sizes, `u32` bytes each, 0 unknown; the machine's state: Turbo Boost, `u8` (0 off, 1 on, 2 unknown); the governor, a string, one name when every core agrees and `mixed` otherwise, empty unknown; the power plan, a string, empty unknown; the processor's cap, `u8` percent, 255 unknown; the boost mode, `u8`, 255 unknown; the power source, `u8` (0 mains, 1 battery, 2 unknown); thermal throttling events so far, `u64`, `maxInt` unknown |
| `CAPS` | at `init`, and again before `END ` when the run lacked what `init` found: precise loads whose events ran and counted no load; a reader takes the last | the capabilities the run had, a `u32` set (below); how the counters are read, `u8` (0 not at all, 1 `rdpmc`, 2 a read of the group); then for each it lacks, its bit, `u8`, and the reason, a string |
| `CAL0` | once, at `init` | the clock's reading and the monotonic clock's, `u64` each |
| `COST` | once, at `init` | batches, `u16`, 10; zones in a batch, `u16`, 100; each batch's ticks, `u64`; the same for zones with counters, or a count of 0 |
| `MODS` | at `init` and `deinit` | for each executable and library loaded: its base address and size, `u64` each; its build id, a `u8` length and bytes; its path, a string |
| `THRD` | when the writer first sees a ring claimed, and again when another thread takes it over, after the records of the thread before | the ring's index, `u16`; the OS's id for the thread, `u64` |
| `CHNK` | as the writer copies | the ring's index, `u16`; zeros, `u16`; the records' count, `u32`; that many 16-byte records |
| `SAMP` | as the writer copies | the ring's index, `u16`; zeros, `u16`; the samples' count, `u32`; each sample: its ticks, `u64`; its kind, `u8` (0 cycles, 1 a switch off the processor, 2 a switch back, 3 a load); its stack's depth, `u8`; zeros, `u16`; its weight, `u32`, a load's latency in cycles; the address it read, `u64`, 0 for none; its data source, `u64`, 0 for none; that many return addresses, `u64` each, the first the sampled instruction |
| `ZONE` | once, at `deinit` | the zone table: its count, `u16`; each entry: its id, `u16`; its kind, `u8` (0 the core's, 1 the collector's, 2 an `Io` operation, 3 the application's zone, 4 a mark, 5 a region, 6 a limit); zeros, `u8`; its line and column, `u32` each; its calls, `u64`; its value, `u64`, a limit's in `Config.limits`, 0 otherwise; strings: its name, its file, its module |
| `CAL1` | once, at `deinit` | as `CAL0` |
| `LIMS` | once, at `deinit` | for each of §19.12.10's capacities: its row, `u16`; the ring's index, `u16`, `0xFFFF` for the whole run; its value, its high-water mark and what it dropped, `u64` each |
| `END ` | once, last | nothing; a trace without it ended before `deinit` |

The capabilities' bits: 0 the timestamp counter; 1 the writer; 2
counters; 3 sampling; 4 call stacks; 5 the scheduler's switches; 6
precise loads; 7 the machine's state; 8 an `Io` wrapped; 9 the
executable's debug information beside it.

A reader skips a section whose tag it does not know and refuses a
version it does not know: "zui-profile: harbor.trace is format version
2; this zui-profile reads versions 1 to 1". A file that does not begin
with the magic is refused with "zui-profile: harbor.trace is not a
zui_profile trace". A trace without `END ` is read as far as its last
whole section, and both reports say "the run ended before
zui_profile.deinit: the trace holds what was written until then".

#### 19.12.6 I/O, waits, counters and sampling

**I/O and waits.**

```zig
pub fn Io(inner: anytype) std.Io
```

`zui_profile.Io(io)` is an `Io` the application passes where it passed
its own. It records each operation that goes through `std.Io.VTable`,
named by the field it went through: an `io_begin` and an `io_end` on the
thread it ran on, with the task it ran in, its result and its bytes. A
task started by `async` or `concurrent` is a `spawn` where it was
started, and a `task_begin` and `task_end` where it ran, so the analyzer
links work to what started it. An await records an `await_begin` and an
`await_end`, followed by up to `wait_frames` `address` records, its call
stack read by walking frame pointers where they chain, and on Windows by
the system's unwinder; where neither is possible, a wait records no
addresses and is not counted as cut short; an await whose task ended
after it began is a wait, so blocking is shown however asynchronous the
code meant to be. Up to `max_wrapped_ios` `Io`s are wrapped; past it,
`Io` returns `inner` and counts it. On Linux, the scheduler's switches
(`perf_event_open`'s `context-switches`, with call stacks where the
kernel allows samples in its own mode, `perf_event_paranoid` 1 or less)
give the time each thread spent off the processor and where it stopped,
as `SAMP` records of kinds 1 and 2. The analyzer joins them: each
frame's waits on the UI thread, the I/O each frame waited for, and work
that ran in series though nothing made it depend on the work before it.
A task started in a `Group` is followed the same way, and `groupAwait`
and `groupCancel` are awaits of task 0.

**Counters.** Each zone's begin and end read the counters of
`Config.counters`, a set of `Counter`: `cycles` (0), `instructions` (1),
`l1d_reads` (2), `l1d_read_misses` (3), `llc_references` (4),
`llc_misses` (5) and `branch_misses` (6), the number in `counter`'s
`detail`. Counters are asked for: the default, `default_counters`, is
empty, since a zone costs about 14 ns without them and about 32 ns more
for each counter read by `rdpmc`, and a processor counter left free
samples the precise loads. `suggested_counters` is `cycles`,
`instructions`, `l1d_read_misses`, `llc_misses` and `branch_misses`,
which Intel's and AMD's processors count at once. They are opened on
Linux as one group, in user mode only, when a thread claims its ring,
and read by `rdpmc` where the kernel allows it, or otherwise by a read
of the group, a system call at each boundary that the report states. A
set the processor cannot count at once is refused at `init`, never
multiplexed, and the capability is reported missing with the reason. So
each zone has instructions per cycle and misses per thousand
instructions.

**Sampling.**

```zig
pub const Sampling = struct {
    frequency_hz: u32 = 1000,                // samples a second of each thread's cycles; 0 samples none
    stack_depth: u8 = 64,                    // return addresses kept with each sample; 1 to 127
    bytes_per_thread: u32 = 256 * 1024,      // the kernel's ring for each thread; a power of two of pages
    precise_loads: bool = true,              // where the processor can, the loads that miss
    load_latency_cycles: u16 = 30,           // the least latency a sampled load has
};
```

Sampling with call stacks covers the code no zone does: on Linux by
`perf_event_open`'s sampling into its ring, for each thread when it
claims its ring, and on Windows by an ETW session where the user may
start one. The writer copies the samples into `SAMP` sections. Symbols
are read after the run, by the analyzer, from the debug information of
each module `MODS` names, DWARF beside an ELF and the PDB beside a
Windows executable. On Intel, precise sampling of loads that miss
(`mem-loads`, `precise_ip` 2) gives the address each read and its
latency, which the analyzer maps to the global, the `threadlocal` or the
`region` it falls in. Precise loads that ran on the application's
threads and counted no load, as a loaded machine can leave them for
seconds, are reported missing at `deinit`: "precise loads: the processor
counted no load slower than 30 cycles". A function sampled often and
called often is a hot path, and one whose loop has no call inside and a
fixed stride is named a candidate for SIMD.

#### 19.12.7 The zone table

A record's `zone` is an id in one table: first the core's
`zui.TraceZone`s by their value; then the collector's own,
`profile_calibration`, `profile_writer` and `profile_flush`; then each
field of `std.Io.VTable`, `task`, and `wait_for_events`, the host's wait
for its next event, which `zui_app` records around `zuiWait` as an
operation no `Io` sees; then each `zui.Limit`; then the application's
zones, marks and regions in the order of their first call, up to
`max_zones`. A call site beyond `max_zones` records nothing, and its
records are counted as dropped. `deinit` writes the table, each entry
with its count of calls.

#### 19.12.8 The analyzer, `zui-profile`

| Command | What it does |
|---|---|
| `zui-profile report <trace> [--out <dir>]` | reads the trace and writes `report.md` and `report.json` beside it, or in `<dir>`; the trace is kept |
| `zui-profile query <trace> <query> [--json]` | answers one query, as text or as JSON |
| `zui-profile setup` | reads the machine's state, says what it would change, and changes it on confirmation (§19.12.9) |
| `zui-profile restore` | puts back what `setup` changed |
| `zui-profile view <trace>` | writes the trace's reports beside it and opens the viewer on the trace and its analysis |
| `zui-profile record --out <session> -- <program> [<argument>…]` | runs the program with the profiler on and saves its session *(planned: `26-profile:09-scripted-runs`)* |
| `zui-profile run --script <session> -- <program> [<argument>…]` | replays a session through the program's real host and renderer, at its recorded times or `--fast`, with the profiler on *(planned: `26-profile:09-scripted-runs`)* |

`report.md` begins with the run in a few lines (the application, its
commit, the build mode, the machine, the run's length), and a warning,
when there is one, that the machine was not steady or that a capability
was missing, with each reason. Then, in order:

1. **Findings,** ranked by their cost to the user: time on the UI
   thread's path to a frame, times how often, against the display's
   frame interval, with the evidence behind each and an estimate of what
   fixing it would save. Each names its source location and the frames
   it happened in.
2. **Frame times** as a distribution: the median, the 95th and 99th
   percentiles, the slowest, and the frames that missed their display
   frame. A frame's work is the UI thread's time from its `begin_frame`
   to the next, less its waits in `wait_for_frame`, in `wait_for_events`
   and, with the `Io` wrapped, in the `Io`; it missed when its work
   exceeds the display's frame interval, from the frame clock once hosts
   keep time (`19-present:03-hosts-keep-time`), and
   `Config.frame_interval_ns` until then.
3. **Zones and functions** by total time and by count, each with its
   time of its own, and with counters, its instructions per cycle and
   misses per thousand instructions.
4. **I/O and waits:** each kind of operation, its count, bytes and time;
   each wait with its call site and the frames it held; work that could
   have overlapped.
5. **Cache behavior:** the zones and functions with the most misses per
   thousand instructions, and the globals and regions the sampled loads
   missed in.
6. **Limits:** each `zui.Limit`'s high-water mark against its value, and
   each of the collector's capacities' (§19.12.10).
7. **The collector:** its cost per zone, subtracted, and with counters
   its cost with them (`zone_cost_with_counters_ns`, `null` without),
   the clock and its rate, and the records, threads and zones it
   dropped.

Startup and closing follow the limits *(planned:
`26-profile:08-startup-and-close`)*, and a guided run's steps follow the
findings *(planned: `26-profile:10-guided-runs`)*.

`report.json` holds the same, small enough to read whole. Its schema is
versioned: a reader refuses a `schema` it does not know, and a field is
added only with a new version. Times are milliseconds unless the name
says otherwise, and a value the run could not measure is `null`:

```json
{
  "schema": 2,
  "run": {
    "trace": "harbor.trace", "trace_format": 1, "application": "harbor", "application_source": "Config.name",
    "commit": "d2450e6", "commit_source": "git, at build time", "build_mode": "ReleaseFast", "target": "x86_64-linux-gnu",
    "os": "Linux 7.2.15", "started": "2026-11-28T06:00:00Z", "duration_ms": 61234.5,
    "machine": { "cpu": "Intel(R) Core(TM) i9-10900K CPU @ 3.70GHz", "logical_cores": 20, "physical_cores": 10,
                 "cache_line_bytes": 64, "l1d_bytes": 32768, "l2_bytes": 262144, "llc_bytes": 20971520 },
    "state": { "turbo": "off", "governor": "performance", "power_plan": null,
               "processor_cap_percent": null, "boost_mode": null, "power_source": "mains",
               "thermal_throttling_events": 0 },
    "steady": true, "unsteady_reasons": [],
    "capabilities": ["timestamp_counter", "writer", "counters", "sampling", "call_stacks",
                     "context_switches", "machine_state", "io", "debug_information"],
    "counters_read_by": "rdpmc",
    "missing": [{ "capability": "precise_loads", "reason": "Config.sampling.precise_loads is false" }],
    "complete": true,
    "threads": [{ "index": 0, "os_id": 41873, "role": "ui", "records": 1840022, "dropped": 0 }]
  },
  "collector": {
    "clock": "rdtsc", "ticks_per_second": 3700012345, "calibration_drift_ppm": 1.8,
    "zone_cost_ns": 9.6, "zone_cost_with_counters_ns": 31.2, "subtracted": true,
    "dropped": { "records": 0, "threads": 0, "zones": 0, "ios": 0, "samples": 0 }
  },
  "findings": [{
    "id": "ui_thread_wait:loadManifest@src/manifest.zig:42",
    "kind": "ui_thread_wait", "rank": 1,
    "title": "the UI thread waits for a file read in loadManifest",
    "cost": { "ui_thread_ms": 412.0, "per_occurrence_ms": 8.2, "occurrences": 50,
              "frames_missed": 31, "saving_estimate_ms": 405.0 },
    "location": { "function": "loadManifest", "file": "src/manifest.zig", "line": 42 },
    "frames": [118, 119, 240], "frames_count": 50,
    "evidence": { "zone": null, "io": "fileReadPositional", "bytes": 1048576,
                  "stack": [{ "function": "loadManifest", "file": "src/manifest.zig", "line": 42 }] }
  }],
  "frames": {
    "count": 3671, "display_interval_ms": 16.667, "median_ms": 3.1, "p95_ms": 6.4, "p99_ms": 11.8,
    "max_ms": 24.0, "missed": 31,
    "slowest": [{ "frame": 240, "ms": 24.0 }]
  },
  "zones": [{
    "name": "decodeThumbnail", "kind": "application", "thread": "ui",
    "location": { "function": "decodeThumbnail", "file": "src/thumbs.zig", "line": 88 },
    "count": 1200, "total_ms": 96.0, "self_ms": 90.2, "median_us": 74.0, "p95_us": 120.0, "max_us": 410.0,
    "ipc": 1.9, "l1d_misses_per_kilo_instruction": 12.4, "llc_misses_per_kilo_instruction": 0.8,
    "branch_misses_per_kilo_instruction": 3.1
  }],
  "functions": [{
    "location": { "function": "inflateBlock", "file": "src/png.zig", "line": 310 },
    "samples": 5120, "share": 0.21, "self_share": 0.18, "count": null,
    "callers": [{ "function": "decodeThumbnail", "share": 0.97 }],
    "hot_path": true, "simd_candidate": false
  }],
  "io": {
    "operations": [{ "kind": "fileReadPositional", "count": 52, "bytes": 54525952, "total_ms": 430.0, "max_ms": 9.1 }],
    "could_overlap": [{ "first": { "function": "loadManifest", "file": "src/manifest.zig", "line": 42 },
                        "second": { "function": "loadIcons", "file": "src/icons.zig", "line": 17 },
                        "saving_estimate_ms": 6.0 }]
  },
  "waits": [{
    "location": { "function": "loadManifest", "file": "src/manifest.zig", "line": 42 },
    "thread": "ui", "count": 50, "total_ms": 412.0, "max_ms": 9.1, "frames": [118, 119, 240],
    "waited_for": "fileReadPositional"
  }],
  "cache": {
    "loads_sampled": 8800,
    "misses_by_target": [{ "name": "thumbnail cache", "kind": "region", "location": null,
                           "samples": 6100, "mean_latency_cycles": 210 }]
  },
  "limits": [{ "name": "max_elements", "owner": "zui", "value": 4096, "high_water": 3112,
               "frame": 240, "dropped": 0 }],
  "startup": null,
  "closing": null,
  "steps": null
}
```

- **`findings`'s `kind`** is one of `slow_zone`, `hot_function`,
  `ui_thread_wait`, `serial_io`, `cache_misses`, `limit_near` (a
  high-water mark at nine tenths of its value or more), `limit_exceeded`
  and `collector_dropped`; `slow_startup`, `deferrable_startup_work` and
  `slow_close` join it with `26-profile:08-startup-and-close`. Its `id`
  is the kind and the location, `<kind>:<function>@<file>:<line>`, so
  the same finding has the same id in another run of code that did not
  move. `evidence` holds what the kind needs: the zone, the operation,
  its bytes, the stack, the counters, the region.
- **`zones`' `kind`** is `core`, `application` or `io`; a zone's
  `thread` is `ui`, the thread that ran `begin_frame`, `writer`, or the
  ring's index. `count` in `functions` is the zone's count when a zone
  covers the function, `null` otherwise.
- **`startup`, `closing` and `steps`** are `null` until their items fill
  them, and `null` in a run that did not have them.

`zui-profile query` answers what an agent would otherwise script, each
as text or, with `--json`, in the schema's own shapes:

| Query | Answers |
|---|---|
| `--top time\|count\|misses\|io\|waits [--limit <n>]` | zones and functions by total time, by count, by misses, operations by time, waits by time; ten unless `--limit` |
| `--zone <name>` | one zone or function: its times' distribution, its callers and what it calls, its counters |
| `--frames <from>-<to>` | each frame in the range: its work, its slowest zones, its waits |
| `--explain-frame <n>\|slowest` | everything frame `<n>`, or the slowest frame, did, in order: zones nested, I/O, waits, marks and samples |
| `--compare <trace>` | this run against another, frame times and each zone by the statistics of `bench-compare` (§20.3): the median of the ratios with a bootstrap 95% confidence interval, a fixed seed and 10,000 resamples, a change called only when the whole interval lies beyond 2% |

A query on a trace of another format version, or one it does not know,
is refused with the message of §19.12.5 or "zui-profile: unknown query
--slowest; the queries are --top, --zone, --frames, --explain-frame and
--compare".

#### 19.12.9 A steady machine

*(planned: `26-profile:06-machine-setup`)*. `zui-profile setup` reads
the machine's state as the trace records it: Turbo Boost
(`intel_pstate/no_turbo` or `cpufreq/boost`), each core's governor, and
the power source on Linux; the power plan, its boost mode and the
processor's cap, and the power source, on Windows. It says what it would
change and why: Turbo Boost off, the `performance` governor on every
core, the high-performance plan with boost off and the cap at 100%, and,
on battery, that the machine should run on mains. It writes the values
it found to a restore file, `$XDG_STATE_HOME/zui-profile/restore.json`
(`~/.local/state` when unset) or
`%LOCALAPPDATA%\zui-profile\restore.json`, and changes them only when
the user confirms at its prompt, through `sudo` on Linux or an elevated
copy of itself on Windows, which it names before asking. No option skips
the prompt, and it never changes anything silently.
`zui-profile restore` writes the saved values back and removes the file;
`setup` refuses to run over an unrestored file, with "zui-profile: the
machine was set up on 2026-11-28 at 06:00 and not restored; run
zui-profile restore first", and `restore` without one says "zui-profile:
nothing to restore". It also lists what it cannot fix and should be
closed or paused: processes that used more than a twentieth of a core
while it watched for a second, the compositor and its effects, and
thermal limits, which the trace records at `init` and at `deinit`. A run
in a state that is not steady (Turbo Boost on or unknown, another
governor, a battery, throttling during the run) is flagged in both
reports, with each reason.

#### 19.12.10 Limits

Every capacity is fixed at `init` and fails as §17.2 says: what fits is
kept, the rest is counted, nothing is corrupted, and recording never
waits. Each is in the trace's `LIMS`, with its high-water mark, and in
both reports' collector part; any drop is also a `collector_dropped`
finding.

| Row | Capacity | Default | Past it |
|---|---|---|---|
| 0 | `max_threads` | 16 | the thread records nothing until a ring is given back; its records are counted. Its high-water mark is the most threads that held a ring at once, one more when a thread found none |
| 1 | `records_per_ring` | 65,536 | records are counted, not written, until the ring is half empty, then a `gap` (§19.12.3) |
| 2 | `max_zones` | 4,096 | the call site records nothing; its records are counted, its calls are not kept |
| 3 | `max_wrapped_ios` | 4 | `Io(inner)` returns `inner`, unrecorded, and is counted |
| 4 | `wait_frames` | 8 | a wait keeps its innermost frames; the waits cut short are counted |
| 5 | `max_modules` | 256 | the module's samples are left without symbols, and counted |
| 6 | `max_regions` | 256 | the region is not labelled, and counted |
| 7 | `sampling.bytes_per_thread` | 256 KiB | the kernel's lost samples are counted |
| 8 | `sampling.stack_depth` | 64 | a sample keeps its innermost frames; the samples cut short are counted |
| 9 | `max_pending_tasks` | 1,024 | the await records task 0 and is counted |

Row 9 also counts each task whose arguments `Io(inner)` could not copy
behind its own header, being larger than 1 MiB or aligned to more than
64 bytes: it runs as the application started it, without its
`task_begin` and `task_end`.

A run with the defaults allocates 1 MiB of rings for each of 16 threads
at `init`, and nothing after it.

#### 19.12.11 Compile errors

Each check runs with the profiler off too:

- `zone` given anything but `@src()`:
  `"zui_profile: zone takes @src(), a std.builtin.SourceLocation, got *const [6:0]u8"`,
  for `zone("decode")`.
- `mark` or `region` given a label not known at comptime as a string:
  "zui_profile: mark takes a comptime-known string as its label, got
  u32", and the same with `region`.
- `TracerOver` given what is not a tracer: "zui_profile: TracerOver
  passes its zones on to a tracer or to void, got demo.Fonts".
- `Io` given what is not a `std.Io`:
  `"zui_profile: Io wraps a std.Io, got *Io.Threaded"`, for the
  `std.Io.Threaded` in place of its `io()`.
- `observe` given what is not a context: "zui_profile: observe takes a
  zui.Context type, got demo.App".
- A capacity out of its range: "zui_profile: Config.max_threads must be
  from 1 to 1024, got 0", and in the same words for `max_zones` (1 to
  60000), `wait_frames` (0 to 32), `max_pending_tasks` (1 to 65535),
  `max_modules` (1 to 4096), `max_regions` (0 to 4096),
  `sampling.stack_depth` (1 to 127) and `sampling.frequency_hz` (0 to
  10000); "zui_profile: Config.records_per_ring must be a power of two
  from 64 to 16777216, got 1000"; "zui_profile: Config.chunk_records
  must be a power of two no larger than records_per_ring, got 8192 with
  records_per_ring 4096"; "zui_profile: Config.sampling.bytes_per_thread
  must be a power of two of at least 4096, got 100000".

#### 19.12.12 What each platform gives

| Capability | Linux | Windows | A browser (`wasm32-freestanding`) | Elsewhere |
|---|---|---|---|---|
| the clock | `rdtsc`, `cntvct_el0` | `rdtsc`, `cntvct_el0` | the monotonic clock through the `Io`, as coarse as the browser makes it | the monotonic clock through the `Io` |
| the writer | the `Io`'s concurrency | the `Io`'s concurrency | only with an `Io` that runs work concurrently; otherwise `flush` between frames, into `Output.writer` | the `Io`'s concurrency |
| I/O and waits | through `Io(inner)` | through `Io(inner)` | through `Io(inner)` | through `Io(inner)` |
| the scheduler's switches | `perf_event_open` | an ETW session | none | none |
| counters | `perf_event_open`, `rdpmc` or a read | none | none | none |
| sampling, call stacks | `perf_event_open` | an ETW session, where the user may start one | none | none |
| precise loads | on Intel | none | none | none |
| the machine's state | `/sys` | the power plan's settings | none | none |
| symbols | DWARF | PDB | none | none |

The platforms are taken in that order: counters and sampling on Linux
first, ETW on Windows next, and timers alone in a browser. A capability
missing is said plainly at the top of both reports with its reason
("sampling: /proc/sys/kernel/perf_event_paranoid is 3", "the writer: the
Io runs no work concurrently"), and the rest of the reports stands on
what the run had.

#### 19.12.13 Later parts

- **Startup and closing** *(planned:
  `26-profile:08-startup-and-close`)*. Startup from the process's
  creation (`RUN`'s instant, from `/proc/self/stat` or
  `GetProcessTimes`) to the instant the first frame is shown, in phases:
  before `main`, the host's and renderer's `init`, the application's
  `init`, the first record, the first frame and its presentation, with
  the application's own zones as phases of its own. Work before the
  first frame that the first frame does not read is reported as able to
  wait, and work it waits on as what to start earliest. Closing from the
  `Lifecycle` terminate request to the process's end, with what could be
  done after the window is hidden.
- **Scripted runs** *(planned: `26-profile:09-scripted-runs`)*. A
  session recorded by `zui-profile record`, or written as a script of
  §19.14.9's format, replayed by `zui-profile run --script` with the
  profiler on, each run named by its commit, so `--compare` judges a
  change by the same session on both.
- **Guided runs** *(planned: `26-profile:10-guided-runs`)*. A guide, a
  script of §19.14.9's format the application keeps beside its code,
  whose steps a person takes, each ended by a key, a mark or a time and
  shown in a small floating layer whose own zones are left out of the
  analysis. Each step is a window of the trace between two marks,
  analyzed by itself and against the run's idle stretches, and repeated
  steps are compared by their spread.

### 19.13 `zui_locale`

Localization on the public API, so that adding a language to an
application, or reaching a new region, is adding a file. `zui_locale`
holds an application's messages in catalogs, one per language, checked
at comptime; formats their numbers, dates and plurals as Unicode's CLDR
says each locale writes them; resolves a fallback chain from the most
specific locale to the base language; loads catalogs at run time into
memory made at `init`; and adds two pseudo-locales that show where a
layout fails a longer or a right-to-left language. It imports only `zui`
and the CLDR tables in its own directory, and compiles for
`wasm32-freestanding`: it opens no file, so a catalog loaded at run time
arrives as bytes the application read through its own `Io`.

Its results are UTF-8 text for the text contract (§9). A script that
needs shaping or bidirectional text, such as Arabic or Devanagari, is
checked, formatted and looked up like any other, and is drawn correctly
once stage 12's shaping and fallback fonts exist (§21); until then it is
drawn as the text contract draws any run.

#### 19.13.1 Catalogs

A catalog is a ZON file of one language's messages. A message is a
string, or a plural message: a struct naming the placeholder that
chooses its form, by `.plural` for cardinal forms ("3 files") or
`.ordinal` for ordinal ones ("3rd"), and a string for each form, among
`zero`, `one`, `two`, `few`, `many` and `other`, CLDR's categories.

```zig
// locales/en.zon
.{
    .window_title = "Harbor",
    .greeting = "Welcome back, {name:text.32}",
    .unread_messages = .{
        .plural = "count",
        .one = "{count:int} unread message",
        .other = "{count:int} unread messages",
    },
    .finished = .{
        .ordinal = "place",
        .one = "Finished {place:int}st",
        .two = "Finished {place:int}nd",
        .few = "Finished {place:int}rd",
        .other = "Finished {place:int}th",
    },
    .last_sync = "Last synced {when:datetime}",
    .storage_used = "{share:percent} of storage used",
    .previous_month = "Previous month",
    .next_month = "Next month",
    .choose_date = "Choose a date",
}
```

```zig
// locales/fr.zon
.{
    .window_title = "Port",
    .greeting = "Bon retour, {name:text.32}",
    .unread_messages = .{
        .plural = "count",
        .one = "{count:int} message non lu",
        .many = "{count:int} de messages non lus",
        .other = "{count:int} messages non lus",
    },
    .finished = .{ .ordinal = "place", .one = "Arrivé {place:int}er", .other = "Arrivé {place:int}e" },
    .last_sync = "Dernière synchronisation : {when:datetime}",
    .storage_used = "{share:percent} de l’espace utilisé",
    .previous_month = "Mois précédent",
    .next_month = "Mois suivant",
    .choose_date = "Choisir une date",
}
```

```zig
// locales/fr-CA.zon: only what differs from fr
.{
    .last_sync = "Dernière synchro : {when:datetime}",
}
```

`Catalog` makes the type an application holds, from its catalogs, each
named by its BCP 47 tag:

```zig
pub fn Catalog(comptime config: anytype) type

const Messages = zui_locale.Catalog(.{
    .base = .en,
    .languages = .{
        .en = @import("locales/en.zon"),
        .fr = @import("locales/fr.zon"),
        .@"fr-CA" = @import("locales/fr-CA.zon"),
        .ar = @import("locales/ar.zon"),
    },
    .pseudo = true,                                         // adds en-XA and ar-XB (§19.13.9)
    .runtime = .{ .locales = .{ .de, .ja }, .bytes_per_locale = 32 * 1024 }, // §19.13.7
});
```

| Field | Holds | Default |
|---|---|---|
| `base` | the tag of the language every chain ends in, one of `languages` | required |
| `languages` | a struct of catalogs, each field named by its tag | required |
| `pseudo` | whether `en-XA` and `ar-XB` are declared | `false` |
| `runtime.locales` | the tags whose catalogs may be loaded at run time | none |
| `runtime.bytes_per_locale` | the room each of them has | 32 KiB |
| `runtime.length_factor` | how many times its longest compiled result a loaded message may be | 2 |

The base language's fields, in their order, become `Messages.Key`, an
enum made at comptime, so a key is checked where it is used and a
misspelled one is Zig's own error. Every other catalog has the same
keys, with two exceptions: a catalog may leave a message out when
another of its own language and script in its chain (§19.13.4) has it,
as `fr-CA` does above and an `en-GB` over the base `en` may, and a
catalog loaded at run time may leave any out. A `zh-Hant` takes none
from `zh`, which is written in another script. *(Planned:
`27-locale:06-regional-catalogs`; today the base does not count, and the
script is not looked at.)* Every other difference is a compile error
(§19.13.11). A tag is CLDR's, and CLDR must have data for it, since its
plurals, numbers and dates come from there.

#### 19.13.2 Placeholders

A placeholder is `{name:type}` or `{name:type.option}`. Its name is a
Zig identifier of lowercase letters, digits and underscores; `{{` and
`}}` write a brace. The same placeholder may appear more than once in a
message, and in several of a plural message's forms.

| Type | Takes | Option | Written as |
|---|---|---|---|
| `text` | `[]const u8` | its most bytes, 1 to 4096; 64 when left out | the bytes as given |
| `int` | any integer type whose values fit in `i64` | none | digits and grouping in the locale's symbols |
| `number` | any integer or float type | fraction digits, 0 to 6; 0 when left out | the same, with the locale's decimal symbol, rounded half to even |
| `percent` | any integer or float type, 1 meaning 100% | fraction digits, 0 to 6; 0 when left out | the locale's percent pattern, as `42 %` in French |
| `date` | `zui_locale.Date` | `short` or `medium`; `short` when left out | the locale's pattern, as `11/28/26` or `Nov 28, 2026` in English |
| `time` | `zui_locale.Time` | `short` or `medium`, which adds seconds | on a 12- or 24-hour clock as the locale says |
| `datetime` | `zui_locale.DateTime` | `short` or `medium` | the locale's pattern joining the two |

A message's placeholders are those of all its forms. Each catalog's
message has the same placeholders as the base's, by name and type, and
the same option for `text`, so an argument is cut the same way in every
language; a `number`'s, `percent`'s, `date`'s or `time`'s option may
differ, since a language writes them its own way. A plural message's
chooser is one of its `int` placeholders.

```zig
pub const Date = struct { year: u16, month: u8, day: u8 };   // the Gregorian calendar, years 1 to 9999
pub const Time = struct { hour: u8, minute: u8, second: u8 = 0 };
pub const DateTime = struct { date: Date, time: Time };      // no time zone: the application converts first
```

#### 19.13.3 Looking a message up

```zig
pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Messages
pub fn deinit(self: *Messages, gpa: std.mem.Allocator) void
pub fn text(self: *Messages, comptime key: Key, args: anytype) []const u8
pub fn textInto(self: *const Messages, comptime key: Key, args: anytype, buffer: *[capacity(key)]u8) []const u8
pub fn capacity(comptime key: Key) usize
```

```zig
var messages = try Messages.init(gpa);
defer messages.deinit(gpa);

ui.text(messages.text(.window_title, .{}), title_style);
ui.text(messages.text(.unread_messages, .{ .count = inbox.unread }), body_style);
ui.text(messages.text(.last_sync, .{ .when = sync.finished }), caption_style);
```

- **`init`** allocates, once, a result buffer for each key, the room of
  the run-time catalogs, and the table the chain resolves into, and
  selects the base language. Nothing is allocated after it.
- **`text`** checks `args` at comptime against the key's placeholders:
  each one given, by name, in a type its placeholder takes, and nothing
  else. A message with no placeholders returns its catalog's bytes, at
  the cost of one index into the resolved table; one with placeholders
  is written into the key's own buffer, so its result is valid until the
  next `text` of the same key, the next `load` of the catalog it came
  from, or `deinit`. `ui.text` copies what it is given (§9.1), and
  results of different keys can be held together, as a dialog's title
  and buttons are.
- **`textInto`** writes into the caller's buffer, for two results of one
  key held at once.
- **`capacity(key)`** is the longest result the key can have in any
  language the catalog declares, computed at comptime: its literal bytes
  and each placeholder's longest rendering in that language (a `text`'s
  bytes; the lowest `i64` with the locale's grouping and minus sign; the
  longest month and weekday names in a date's pattern), the longest of
  its forms, the pseudo-locales' lengthening included. A result never
  needs more, so formatting never allocates and never cuts but for a
  `text` argument longer than its placeholder (§19.13.10).

`Messages` is not thread-safe; it is used on the thread that declares,
as a context is.

#### 19.13.4 The fallback chain

A tag's chain is the catalogs declared for it and for each tag made by
dropping its last subtag, then the base: `fr-CA`, `fr`, `en`;
`zh-Hant-TW`, `zh-Hant`, `zh`, `en`. A tag none of whose prefixes is
declared has the base alone; `fr-BE` with `fr` declared has `fr`, `en`.
Tags match without regard to case, and `_` reads as `-`, so a host's
`fr_CA` finds `fr-CA`.

A message missing from the catalog shown is taken from the next in the
chain written in the same script, and else from the base *(planned:
`27-locale:06-regional-catalogs`; today from the next in the chain)*.

The chain is resolved once per change of locale, not per message:
selecting a locale writes, for each key, the message of the most
specific catalog in the chain that has it into a table of one entry a
key, which `text` reads. A chain is never longer than the declared
catalogs that are prefixes of one another, which comptime knows, so its
room is fixed and it has no limit of its own. Its plurals, numbers and
dates are the most specific locale's that CLDR has, `fr-CA`'s for
`fr-CA`, whichever catalog each message came from.

#### 19.13.5 Choosing a locale

```zig
pub fn follow(self: *Messages, environment: *const zui.Environment) void
pub fn select(self: *Messages, tag: []const u8) void
pub fn choose(self: *Messages, comptime tag: @TypeOf(.enum_literal)) void
pub fn selected(self: *const Messages) []const u8
pub fn direction(self: *const Messages) zui.ReadingDirection
pub fn mirrored(self: *const Messages) zui.Mirrored
```

- **`follow`** selects `environment.locale` when it differs from the one
  it followed last, so an application that calls it at the start of each
  declaration follows the system, and pays one comparison of 23 bytes in
  a frame where nothing changed. A host that reports no locale
  (`Locale.default`) leaves the base.
- **`select`** takes a tag known only at run time, as from the
  application's preferences, and resolves its chain. A tag with no
  catalog of its own falls back as §19.13.4 says, and is reported
  (§19.13.8); it is never an error.
- **`choose`** takes a tag the catalog declares, checked at comptime:
  `messages.choose(.@"fr-CA")`.
- **`selected`** is the tag of the most specific catalog in effect.

The reading direction follows the language shown, not the system's. A
language's direction is CLDR's character order, so `ar` and `ar-XB` are
right to left. The root's `mirrored = .inherit` takes the environment's
`direction` (§7.2), which a system in Arabic reports even when the
application shows its English catalog, so an application on `zui_locale`
declares its root with the language's:

```zig
messages.follow(ui.environment());
ui.open(.{ .layout = .{ .mirrored = messages.mirrored() } });   // .yes or .no, never .inherit
```

#### 19.13.6 Plurals, numbers and dates

The locale's data comes from CLDR, generated into Zig tables in
`core/zui_locale/cldr/`, one file per locale, by `zig build cldr` from a
release pinned by version and hash as a lazy dependency, and committed
as the shaders are; no other step fetches CLDR. Comptime analyzes only
the tables of the locales a catalog declares, so the rest cost nothing.
Of CLDR, zui takes only:

- the plural rules, cardinal and ordinal;
- the default numbering system's digits; the decimal, grouping, minus
  and percent symbols; the group sizes of the decimal and percent
  patterns and the fewest digits that are grouped, so that `hi` writes
  `12,34,567` and `es` writes `1234`; and the percent pattern;
- the short and medium date and time patterns, and the pattern that
  joins a date and a time, whose hour field says whether the locale's
  clock has 12 or 24 hours;
- the month names, wide and abbreviated, the weekday names, wide and
  short, and the day periods those patterns use: `AM` and `PM`, and, for
  a pattern's `B`, as `zh-Hant`'s, the flexible periods and the hours
  CLDR's rules give them;
- the first day of the week, and the character order.

```zig
pub const Category = enum { zero, one, two, few, many, other };
pub fn cardinal(self: *const Messages, count: i64) Category
pub fn ordinal(self: *const Messages, place: i64) Category

pub fn number(self: *const Messages, value: anytype, comptime fraction_digits: u3, buffer: *[number_capacity]u8) []const u8
pub fn percent(self: *const Messages, value: anytype, comptime fraction_digits: u3, buffer: *[number_capacity]u8) []const u8
pub fn date(self: *const Messages, value: Date, comptime length: Length, buffer: *[date_capacity]u8) []const u8
pub fn time(self: *const Messages, value: Time, comptime length: Length, buffer: *[date_capacity]u8) []const u8
pub fn dateTime(self: *const Messages, value: DateTime, comptime length: Length, buffer: *[date_capacity]u8) []const u8
pub const Length = enum { short, medium };
```

A plural message takes the form its language's rules give its chooser;
the rules are evaluated for integers only, since a chooser is an `int`.
A language needs the forms CLDR's integer samples for its rules show,
and no others: English's cardinal `one` and `other`, French's `one`,
`many` (1,000,000) and `other`, Arabic's all six, Japanese's `other`
alone, for which a plain string serves. `other` may always be given,
since every rule set has it, though Russian's, Polish's, Ukrainian's and
Belarusian's choose it for no integer. `number_capacity` and
`date_capacity` are the longest results across the declared locales, as
`capacity` is for a key; the functions serve text outside a message,
such as a table's cells.

The pickers' `DateNames` (§19.2.1) come from the locale. `zui_locale`
does not import `zui_widgets_data`, so it gives the names as plain data,
with its weekdays in the same order, from Monday, and the application
passes them field for field, with its own messages for the buttons:

```zig
pub const DateNames = struct {
    months: [12][]const u8,          // stand-alone and wide, as a calendar's title shows them
    months_abbreviated: [12][]const u8,
    weekdays: [7][]const u8,         // from Monday
    weekdays_short: [7][]const u8,   // above a calendar's columns
    first_weekday: Weekday,
};
pub const Weekday = enum { monday, tuesday, wednesday, thursday, friday, saturday, sunday };
pub fn dateNames(self: *const Messages) DateNames

fn calendarNames(messages: *Messages) zui_widgets_data.DateNames {
    const names = messages.dateNames();
    return .{
        .months = names.months,
        .weekdays_short = names.weekdays_short,
        .weekdays = names.weekdays,
        .first_weekday = @enumFromInt(@intFromEnum(names.first_weekday)),
        .previous_month = messages.text(.previous_month, .{}),
        .next_month = messages.text(.next_month, .{}),
        .choose_date = messages.text(.choose_date, .{}),
    };
}
```

The names are static and outlive any change of locale. The first weekday
and the clock are the locale's; a system whose user set them otherwise
reports it through the environment's `first_weekday` and `hour_cycle`
(§7.2), and the application passes that in place of the locale's.

#### 19.13.7 Catalogs loaded at run time

```zig
pub fn load(self: *Messages, comptime tag: @TypeOf(.enum_literal), bytes: []const u8) LoadError!void
pub const LoadError = error{ Malformed, Mismatch, NoRoom };
```

A catalog for one of `runtime.locales` may be loaded between frames,
from bytes in the same ZON as a compiled catalog: a translation
downloaded after release, or an updated one replacing what was compiled
in. A tag in `runtime.locales` must have CLDR data, which is compiled in
for it, so its plurals, numbers and dates work as a compiled language's
do.

`load` checks the whole catalog before it writes anything, by the rules
and in the words of the compile-time check (§19.13.11), and then writes
it into the tag's room, made at `init`:

- **A catalog that fails is refused whole** and the one it would have
  replaced is kept: ZON it cannot read is `error.Malformed`; an extra
  key, a malformed placeholder, a placeholder whose name or type differs
  from the base's, or a plural form missing, `error.Mismatch`; more than
  `bytes_per_locale`, `error.NoRoom`. Each is reported (§19.13.8).
- **A key it lacks falls back** along the chain for that key alone, and
  is reported.
- **A message longer than its bound,** its longest result past
  `runtime.length_factor` times `capacity(key)`, is refused alone: its
  key falls back as a missing one does, and it is reported. Its result
  buffer was sized at comptime, so a longer message is never written.

A catalog loaded for a tag in the current chain takes effect at once,
since `load` resolves the chain again.

#### 19.13.8 Diagnostics

`zui_locale` is a module on the public API, so it cannot add fields to
`frame.diagnostics`. It keeps its own, which the application reads, and
fails as §17.2 says: what fits is kept, the rest is counted here, and
nothing is corrupted.

```zig
pub fn diagnostics(self: *const Messages) *const Diagnostics

pub const Diagnostics = struct {
    unmatched_locale: bool = false,     // the selected tag has no catalog of its own, so a less specific one is shown
    fallbacks: u32 = 0,                 // keys of the current chain that a loaded catalog lacked or refused
    refused_catalogs: u32 = 0,          // since init
    messages_too_long: u32 = 0,         // since init
    cut_arguments: u32 = 0,             // text arguments longer than their placeholder, since init
    out_of_range: u32 = 0,              // numbers and dates it could not write as given, since init
    first_refusal: ?Refusal = null,

    pub const Refusal = struct {
        tag: zui.Locale,
        reason: [160]u8,                // the compile-time check's message, cut to fit
        reason_len: u8,
    };

    pub fn check(self: *const Diagnostics) error{ CatalogRefused, CapacityExceeded }!void
};
```

`check` returns `error.CatalogRefused` when a catalog or a message was
refused, `error.CapacityExceeded` when an argument was cut or a value
was out of range, for an application that wants to stop, as
`frame.diagnostics.check()` does.

#### 19.13.9 The pseudo-locales

With `pseudo = true`, the catalog declares two locales made at comptime
from the base, which show where a layout fails before any translation
exists:

- **`en-XA`** replaces each ASCII letter with an accented one of the
  same letter, lengthens each message by 40% of its codepoints, rounded
  up, with `~`, and brackets it, so `"Save"` reads `"[Šåvé~~]"`. Text
  cut short loses its closing bracket, and text built by joining
  messages shows brackets inside it. Placeholders' results are written
  as the base's, unaccented, inside the brackets. A letter with no
  accented form in Latin-1 Supplement or Latin Extended-A (`B`, `F`,
  `M`, `P`, `Q`, `V`, `X` and their lowercase) stays as it is, and so
  does every other codepoint. Only a message's own text is counted and
  lengthened, not its placeholders', and each form of a plural message
  is made on its own from the base's.
- **`ar-XB`** has `en-XA`'s text and a right-to-left direction, so the
  layout mirrors and every assumption of left to right shows.

Both take the base's plurals, numbers and dates, and `capacity` counts
their lengthening. Without `pseudo`, neither is analyzed.

#### 19.13.10 Limits

Every capacity is fixed at comptime or at `init`, and fails as §17.2
says.

| Capacity | Set by | Past it |
|---|---|---|
| a run-time catalog's bytes | `runtime.bytes_per_locale`, 32 KiB | refused whole, the catalog it would replace kept; `refused_catalogs` |
| a run-time message's result | `runtime.length_factor` times `capacity(key)` | refused, its key falling back; `messages_too_long`, `fallbacks` |
| a `text` argument | its placeholder's option, 64 bytes | cut at the last whole codepoint that fits; `cut_arguments` |
| a `number` or `percent` | 15 integer digits, finite | the largest value of 15 digits with its sign, or `NaN` or `∞`; `out_of_range` |
| a `date` | years 1 to 9999 and the month's days | the nearest date in range; `out_of_range` |
| keys | 65,535 a catalog | a compile error |
| the chain | the declared catalogs | none: comptime sizes it |

#### 19.13.11 Compile errors

Each names the language, the key and what differs. A catalog loaded at
run time is refused with the same text in `Diagnostics.first_refusal`.

- A key missing from a language:
  `"zui_locale: fr has no message unread_messages, which en has"`.
- An extra key:
  `"zui_locale: fr has a message unread_mesages, which en does not"`.
- A placeholder whose name or type differs from the base language's:
  `"zui_locale: fr's greeting has the placeholder {nom:text.32}, which en's does not"`;
  `"zui_locale: fr's greeting lacks the placeholder {name:text.32}, which en's has"`;
  `"zui_locale: fr's last_sync has {when:date}, where en's has {when:datetime}"`.
- A call with a missing, mistyped or extra argument:
  `"zui_locale: unread_messages needs the argument count, an int"`;
  `"zui_locale: unread_messages takes count as an int, an integer that fits in i64, got u64"`;
  `"zui_locale: unread_messages has no placeholder cuont; it has count"`.
- An undeclared locale:
  `"zui_locale: choose names nl, which the catalog does not declare; it declares en, fr, fr-CA, ar, en-XA, ar-XB, de, ja"`,
  and the same with `load` and `runtime.locales`;
  `"zui_locale: the base de is not one of the languages en, fr, fr-CA, ar"`;
  `"zui_locale: CLDR has no data for the locale tlh"`;
  `"zui_locale: pseudo declares en-XA, which languages or runtime.locales declares too"`.
- A malformed placeholder:
  `"zui_locale: en's storage_used has a malformed placeholder {share:percentage}; a type is text, int, number, percent, date, time or datetime"`;
  `"zui_locale: en's greeting has a { with no } at byte 14; write {{ for a brace"`;
  `"zui_locale: en's depth has {depth:number.9}; a number takes 0 to 6 fraction digits"`,
  and in the same words for `percent` and for `text` (1 to 4096 bytes).
- A plural message lacking a form its language's rules need:
  `"zui_locale: fr's unread_messages lacks the form many, which fr's cardinal rules choose for 1000000"`;
  one with a form they never choose:
  `"zui_locale: en's unread_messages has the form few, which en's cardinal rules never choose"`;
  and one whose chooser is not an `int`:
  `"zui_locale: en's unread_messages chooses its form by count, which is not one of its int placeholders"`.
- A message neither a string nor a plural message:
  `"zui_locale: en's window_title must be a string or a plural message, got comptime_int"`.
- A capacity out of its range:
  `"zui_locale: runtime.bytes_per_locale must be from 1024 to 16777216, got 100"`,
  and in the same words for `runtime.length_factor` (1 to 8).

#### 19.13.12 What it costs

An application that declares no catalog pays nothing: nothing imports
`zui_locale`, and no CLDR table is analyzed. One that does pays, at
`init`, a result buffer for each key with placeholders, the resolved
table of one entry a key, and the run-time catalogs' room; in a frame,
one index for a message without placeholders and a pass over its bytes
for one with them; and, at each change of locale, one pass over the keys
of the chain.

### 19.14 `zui_agent` and `zui-agent`

A default way for a coding agent to run, see, drive, debug and check an
application on zui as easily as a person uses it, in development.
`zui_agent` is a module on the public API, in `core/zui_agent/`: the
side inside the application, which serves the protocol, shows views of a
frame, resolves handles and selectors, turns actions into events, steps
the clock and records the session. `zui_app` attaches it when the build
has it and the run asks for it, so an application on `zui_app` needs no
code to be used by an agent. `zui-agent`, a native program in `agent/`,
a package of its own as `profile/` is, starts an application with or
without a window or attaches to one running, sends it requests from a
shell, runs and exports scripts, audits, and serves the protocol as MCP
tools.

Every answer is made for an agent, so that each costs it as little as it
can: the cheapest view that answers the question, what changed rather
than everything, and the frame's problems said without being asked.
Whatever an agent finds by exploring becomes a script that runs again
with no decision left in it (§19.14.9).

In the module graph (§3.3), `zui_agent` names `zui_testing`, whose
`Driver` builds the input its actions need, whose `Selector` parses its
selectors and whose snapshot format is its `commands` view;
`zui_design`, whose `audit` finds a frame's problems; `zui_reflect`,
which reads the state an application offers (§19.14.13); and `zui_wire`,
which writes a session as a recording. `zui_app` names `zui_agent`. The
tests of `zui_wire` that turn a `zui_app.Session` are `zui_app`'s, which
names `zui_wire` for its tests alone, so the graph keeps no cycle.
`zui_agent` compiles for `wasm32-freestanding`: it opens nothing itself,
and reads and writes only through the channel `zui_app` gives it.

The agents of an application's users, in a build made for release, are
`zui_assist`'s (§19.15): grants a person gives, plans written as scripts
of §19.14.9, and a layer no agent sees. **A release build reaches agents
only through `zui_assist`'s grants, never through this channel.**

#### 19.14.1 What a build contains

`-Dzui-agent` (§3.4) is on by default in Debug and off in ReleaseSafe,
ReleaseFast and ReleaseSmall. Without it, `zui_agent.enabled` is
`false`, nothing of the module is analyzed, `zui_app` reads no `--agent`
and opens no channel, and the instruction counts are those of a build
that never had it. An application that declares `zui_assist` is the one
exception: in every mode it compiles the parts of `zui_agent` that it
serves through grants, and never the development channel (§19.15.1).
Given explicitly, it builds in any mode, as a profiled run that replays
a script in ReleaseFast needs (§19.12.13); a build made for release
leaves it off.

With it, ids keep their names as with `-Dzui-debug` (§10.2), so an agent
names an element by the name its id was made from. `Id.dynamic` still
keeps none, since its buffer may not outlive the frame: an element made
from data is named to an agent by its semantics or by a handle
(§19.14.4).

At run time, nothing listens until the run asks:

```sh
zig build tour -- --agent stdio                           # the protocol on standard input and output
zig build tour -- --agent unix:/run/user/1000/tour.sock   # on a Unix socket, which Windows also has
ZUI_AGENT=unix:/run/user/1000/tour.sock zig build tour    # the same, for a program whose arguments are its own
```

- **Asking.** `zui_app` takes `--agent <channel>` from the process's
  arguments, and gives the application its arguments without them, or
  else reads `ZUI_AGENT`. A run that asks reserves `zui_agent`'s memory
  (§19.14.14) and opens the channel through the application's `Io`
  before its first frame; one that does not reserves nothing, and each
  turn costs one comparison. A channel that cannot be opened ends the
  run before its first frame: "zui_app: cannot open the agent channel
  unix:/run/user/1000/tour.sock: its directory does not exist".
- **The channel.** With `stdio`, the protocol owns standard input and
  output, `zui_app` reports on standard error, and an application that
  writes to standard output breaks the channel; `unix:` keeps them
  apart. One client is attached at a time; another is answered `busy`
  and closed. Where a process has neither, as in a browser, the host
  gives the channel *(planned: `29-agents:11-the-web`)*.
- **Where it stands.** `zui_app` attaches it at its two places: after
  the host's poll and the application's `zuiRecord`, where it appends
  the agent's events to the record after theirs, and with each frame,
  where it reads the frame as `zuiObserve` does, before the frame is
  submitted. Requests are read on a task of the `Io`, which wakes the
  host's wait through its `Waker`; each is answered on the UI thread,
  between frames.
- **Its configuration.** An application declares
  `pub const agent: zui_agent.Config` to change the limits (§19.14.14);
  without it, the defaults hold.

**A headless run** has no window. Its host is `zui_agent.Host`, a pulled
host whose records are the agent's, whose surface is `.offscreen` at the
size the agent sets (1280 × 720 at a scale of 1 until it sets one), and
whose clock is the agent's (§19.14.8). Its renderer is one that draws
`.offscreen` surfaces, `zui_draw.CpuRenderer`. A target that names them
is the step `<step>-headless` of its package: `agent/` has
`tour-headless` and `test-card-headless`, and an application generic
over its host and renderer, as the template is, offers one the same way.
A headless run needs no display, no GPU and no compositor, and draws the
same pixels on every machine. `zui_agent.Host` in a build without
`-Dzui-agent` is a compile error (§19.14.15).

#### 19.14.2 The protocol

The protocol is JSON Lines: each message is one JSON object on one line
of UTF-8, ended by a line feed. The application speaks first, with a
hello naming the protocol's version, the run and its clock:

```json
{"zui_agent":1,"application":"tour","build":"Debug","host":"zui_agent.Host","renderer":"zui_draw.CpuRenderer","headless":true,"clock":"agent","windows":["main"],"frame":0}
```

A client that does not know the version closes the channel, and a field
is added only with a new version. A request carries an `id` of the
client's, which its reply carries back, and its steps in the line format
of scripts (§19.14.9), joined by `;` in one string or given as an array
of strings:

```json
{"id":7,"do":"invoke @14; settle"}
```

**A request of many steps is answered once,** when its last step has run
or one has failed: the steps run in order, and a step that fails ends
the request there, its reply saying which. A reply is text unless the
request asks for JSON with `"as":"json"`. As text, the reply is the
lines `zui-agent do` prints:

```text
> invoke @14; settle
invoke @14 (semantic): @12 dialog "Save changes?" gone, with 4 nodes; @31 status "Saved" appeared; focus @14 to @9 list_box "Vessels"
settled after 18 frames, 300 ms
```

```json
{"id":7,"ok":true,"frame":19,"text":"invoke @14 (semantic): @12 dialog \"Save changes?\" gone, with 4 nodes; @31 status \"Saved\" appeared; focus @14 to @9 list_box \"Vessels\"\nsettled after 18 frames, 300 ms"}
```

As JSON, each step has its own entry, shown here across lines:

```json
{"id":8,"ok":true,"frame":19,"steps":[
  {"step":"invoke @14","path":"semantic","frames":1,"changes":{
    "gone":[{"node":"@12","role":"dialog","label":"Save changes?","nodes":4}],
    "appeared":[{"node":"@31","role":"status","label":"Saved","nodes":1}],
    "focus":{"from":"@14","to":"@9"}}},
  {"step":"settle","frames":18,"clock_ms":300,"settled":true}]}
```

A step that fails makes the reply `"ok":false`, with the index of the
step, from 0, the error and what the error needs:

```json
{"id":9,"ok":false,"frame":19,"failed":0,"error":"ambiguous","text":"invoke button[Save]: 2 nodes match: @14 button \"Save\" in @12 dialog \"Save changes?\"; @52 button \"Save\" in @50 group \"Toolbar\"; name one by a path or its handle"}
```

| `error` | When | The reply also holds |
|---|---|---|
| `parse` | a step that does not parse | the step, the column, and what could stand there |
| `no_match` | a selector that matches nothing where a node is needed | its nearest matches (§19.14.4) |
| `ambiguous` | a selector that matches more than one where one is needed | its candidates (§19.14.4) |
| `gone` | a handle whose element is no longer declared | its role and label when last seen, and that frame |
| `not_offered` | a semantic action the node does not report | the actions it does report, none when it is disabled |
| `timed_out` | a bound that ran out (§19.14.8) | what was there instead |
| `failed` | an expectation or a precondition that does not hold (§19.14.9) | what was there instead |
| `unsupported` | what this run cannot do: a picture on a renderer without read-back, the host's path on a host without it, a delivery that holds a pointer | why, naming the declaration that would allow it |
| `too_large` | a request past `max_request_bytes` or `max_steps` | the limit; nothing of it ran |
| `busy` | a request past `max_queued_requests`, or a second client | nothing; nothing of it ran |

**MCP** *(planned: `29-agents:10-mcp-and-skill`)*. `zui-agent mcp`
serves the Model Context Protocol over standard input and output. Each
tool is a thin layer over one request or command, and its result is the
reply's text, a picture as an image:

| Tool | Parameters | Is |
|---|---|---|
| `zui_start` | `step`, `headless`, `arguments` | `zui-agent start` |
| `zui_attach` | `channel` | `zui-agent attach` |
| `zui_do` | `steps`, `json` | one request: views, actions, time and expectations |
| `zui_picture` | `selector`, `scale` | the `picture` view, as an image |
| `zui_export` | `as`, `path` | `zui-agent export` |
| `zui_run` | `script` | `zui-agent run` |
| `zui_audit` | `step`, `environments` | `zui-agent audit` |
| `zui_stop` | none | `zui-agent stop` |

Everything a tool does, a request or a command of `zui-agent` does, so a
script and CI never need MCP.

#### 19.14.3 The views

From the cheapest:

| View | Shows | Request |
|---|---|---|
| `outline` | the frame's semantics (§13.5), one line a node, indented by the tree | `outline [<selector>] [depth <n>]` |
| `layout` | its elements, each with its rectangle and configs, from `Frame.inspect` | `layout [<selector>] [depth <n>]` |
| `commands` | its commands, in `zui_testing`'s snapshot format (§19.4) | `commands [<selector>]` |
| `picture` | its pixels, cropped to an element and scaled | `picture [<selector>] [scale <s>] [max <w>x<h>]` |
| `describe` | the map an agent reads first | `describe` |

A view of a selector shows each match and what is inside it, to `depth`
levels when given; without one it shows the whole frame.

**`outline`** gives each node its handle, its role, its label in quotes,
its value after `=`, its state, and the actions it reports in brackets;
a heading carries its level. An element without semantics is not in it,
and `layout` shows every element.

```text
> outline
@1 group "Tour"
  @2 heading(1) "Overview"
  @3 list_box "Screens" [scroll]
    @4 option "Overview" selected [invoke]
    @5 option "Vessels" [invoke]
  @6 text_field "Search" = "" [focus]
  @7 slider "Zoom" = 1 of 0.5..4 step 0.25 [adjust focus]
  @8 checkbox "Night shift" checked [invoke focus]
  @9 button "Export" disabled
```

**`layout`** gives each element its handle, its id's name, its size and
position in layout units, the stacking context it paints in and its `z`
there (§8.4), naming the element that starts the context, and the
configs it declared that differ from their defaults:

```text
> layout @12 depth 2
@12 #save_dialog 420×180 at 430,270 z 1 in root floating(root, center, frame) clip
  @40 column 420×180 at 430,270 padding 16 gap 12 fit×fit
    @13 text "You have 3 unsaved vessels" 388×20 at 446,286 size 16
```

**`commands`** is the snapshot of §19.4, each element named by its id's
name, or by its handle when its id keeps none:

```text
> commands @14
rectangle id=save x=734 y=402 w=96 h=32 color=#2563eb radius=8
text id=save x=765 y=408 w=34 h=20 size=16 color=#ffffff "Save"
```

**`picture`** is the frame's pixels, read back from the run's renderer
after it drew the frame, through the renderer's optional `zuiReadBack`
(§16.2), cropped to the selector's node and scaled by a box filter to
`scale`, or to fit `max` (512 × 512 unless given), and sent as a PNG in
the reply, sRGB with straight alpha. In a headless run on
`zui_draw.CpuRenderer` the pixels are the CPU reference's, the same on
every machine; with a window they are the renderer's own, held within
§16.2's tolerances of the reference. A renderer that declares no
`zuiReadBack` answers `unsupported`.

```text
> picture @12 scale 2
picture @12: 840×360 at scale 2, 21,408 bytes of PNG
```

```json
{"id":11,"ok":true,"frame":19,"steps":[{"step":"picture @12 scale 2","size":[840,360],"scale":2,"png":"iVBORw0KGgoAAAANSUhEUgAAA0gAAAFo…"}]}
```

**`describe`** is what an agent reads before anything else: the run,
each window and its environment, what is open and focused, the headings,
the actions on offer, the features the context declares, the commands
lowered, the sources and their status, the services the host has, and
what the application offers an agent (§19.14.13):

```text
> describe
tour, Debug, zui_agent 1; headless on zui_agent.Host and zui_draw.CpuRenderer; clock: the agent's, at 0 ms, frame 1
window main: 1280×720 at scale 1, zoom 1; light, normal contrast, en-US, left to right
open: no dialog, no menu; focus: none; headings: @2 "Overview" (1)
offered: 38 nodes; invoke 30, focus 34, adjust 2, scroll 3, show_menu 1
features: semantics, chrome_regions; commands: gradient, shadow, transform; lowered: none
sources: port ready, vessels running, incidents idle
services: clipboard, open_url; lacking: notifications, file_dialogs, menus, file_watch
offers: state port; commands reset, seed_fixtures
```

#### 19.14.4 Handles and selectors

**A handle,** `@n`, names one element for the session. `zui_agent` gives
one the first time a view or a reply shows the element, numbered from 1
in that order, and keeps it while the element's id is declared. A handle
whose element is no longer declared answers `gone`; its number is never
given to another element. An element without an id of its own has the
internal one its parent and place give it (§10.2), so its handle lasts
while it keeps its place. Handles belong to one session and never appear
in a script.

**A selector** names elements by what they are:

| Selector | Matches |
|---|---|
| `@14` | the element of the handle |
| `button` | every node of the role |
| `button[Save]` | a node of the role whose label is `Save` |
| `[Save]` | a node of any role whose label is `Save` |
| `button["Save as…"]` | a label with spaces, brackets or quotes, written as a JSON string |
| `button[~save]` | a node of the role whose label contains `save`, in any case |
| `#save` | the element whose id was made from the name `save`, by `Id.of`, `indexed`, `child` or `keyedChild` |
| `#=4f1c9a03be72d815` | the element whose id's hash is those 16 hex digits, as a plan made in a build that keeps no names writes it (§19.15.1) |
| `option:3` | the third match, counted from 1 in tree order |
| `dialog/button[Save]` | a path: a match of its last step inside a match of each step before it, at any depth |
| `#save&button[Save]` | an element that matches both: its id, and its role and label |

A step of a role and a label matches in the semantics, where inside is
by each node's nearest node around it; a step of an id's name matches in
the elements, where inside is by the element tree. A path may mix them,
as `#vessels/button[Delete]`. A target named both by its id and by its
role and label, `#save&button[Save]`, is how an exported script and a
plan name it: the id finds it, and the role and label check that it is
still what was meant. `zui_testing.Selector` parses a selector and
`zui_testing.select(frame, selector)` finds it, so a test names elements
as an agent does.

Where one node is needed, as by an action, a selector must match one.
More than one is `ambiguous`, answered with up to `max_listed`
candidates in tree order, each with its handle, role, label and the
nearest dialog, menu or labelled group around it, and a count of the
rest. None is `no_match`, answered with up to `max_listed` nearest
matches: nodes of the role whose labels are closest in edit distance,
ignoring case, then nodes of other roles with the label, then elements
whose id has the name but which declare no semantics. A view takes a
selector of any number of matches.

```text
> invoke button[Save]
invoke button[Save]: 2 nodes match: @14 button "Save" in @12 dialog "Save changes?"; @52 button "Save" in @50 group "Toolbar"
> invoke dialog/button[Sav]
invoke dialog/button[Sav]: no match; nearest: @14 button "Save" in @12 dialog, @15 button "Discard" in @12 dialog
> invoke #save&button[Save]
invoke #save&button[Save] (semantic): @12 dialog "Save changes?" gone, with 4 nodes
```

#### 19.14.5 What changed

After every action and every step of time, the reply says what changed
between the frame before the step and the last frame it ran, by id: the
nodes that appeared, went, moved or changed, the containers that
scrolled, and where focus went, then the frame's new problems
(§19.14.6).

- **Appeared and gone.** A subtree that appeared or went is one entry,
  its root's, with the count of nodes in it.
- **Moved.** A node whose bounds changed, reported for the outermost
  node that moved, with its offset, and its new size when that changed
  too; a node that moved with it is not listed.
- **Changed.** A node whose label, value, state or actions changed, each
  with its value before and after.
- **Scrolled.** A container whose view's offset changed (§13.5's
  `SemanticScroll`).
- **Focus.** From the node that held it to the node that holds it.
- **Nothing.** When nothing changed, the reply says `nothing changed`,
  which is often the answer: a press that did nothing.
- **Other origins.** Events the host or the application reported in the
  same frames, as a person's input in a run with a window, are counted
  at the end by origin (§19.14.10), so a change the agent did not make
  is not taken for its own.

```text
> invoke @8
invoke @8 (semantic): @8 checkbox "Night shift" checked to unchecked; @20 group "Night roster" gone, with 12 nodes; @3 list_box "Screens" moved by 0,-240
> adjust @7 2
adjust @7 2 (semantic): @7 slider "Zoom" = 1 to 1.5
> invoke @9
invoke @9: not offered; @9 button "Export" is disabled and reports no actions
> invoke @5
invoke @5 (semantic): nothing changed; also 3 events from the host
```

In JSON, `changes` holds `appeared`, `gone`, `moved`, `changed`,
`scrolled` and `focus`, each left out when empty, and `other_origins`:

```json
{"changes":{"changed":[{"node":"@8","role":"checkbox","label":"Night shift","state":{"checked":[true,false]}}],"gone":[{"node":"@20","role":"group","label":"Night roster","nodes":12}],"moved":[{"node":"@3","by":[0,-240]}]}}
```

A change costs bytes in proportion to what changed, not to the frame, so
closing a dialog is told in fewer bytes than the outline after it. The
difference is made from a copy of the semantics of the frame before,
kept in memory reserved at attach (§19.14.14).

#### 19.14.6 Problems

Every reply ends with the problems of the frame it ends on, and says
nothing of them when there are none, so a frame without problems adds no
bytes. A problem new since the last reply is told in full; those still
there from before are one line with their count, and the request
`problems` lists every one.

| Problem | From | Tells |
|---|---|---|
| `limit` | `Diagnostics.exceeded` and `needed` | the limit, what the frame needed, its value, and the first element dropped |
| `refused` | `Diagnostics.refused_publishes` | the count and the first source that refused |
| `duplicate_ids` | `Diagnostics.duplicate_ids` | the count |
| `unbalanced` | `Diagnostics.unbalanced` | that the tree was closed for the application |
| `sweep` | `Frame.sweep()` | the invariant broken |
| `cut_short` | `zui_design.audit`'s `text_cut_short` | the node, its line's width and how much is shown |
| `contrast` | `text_contrast` and `focus_ring_contrast` | the node, the contrast measured and its target, and both colors |
| `target_size` | `target_size` | the node, its size and the floor |
| `overlap` | `overlapping_controls` | both nodes and where they overlap |
| `missing_icons` | `Diagnostics.missing_icons` | the count |
| `font_fallback` | the text contract, once it reports a fallback (stage 12) | the text, the character and the face that drew it |
| `agent_limit` | `zui_agent`'s own limits (§19.14.14) | the limit, and what it cost the reply |

Commands lowered, corner shapes drawn round and colors clamped are not
problems; `describe` says what is lowered. The audit runs on the frame a
reply ends on, not on every frame, with `Config.audit`, a
`zui_design.AuditOptions` such as `.fromTokens` of the application's
tokens; without it, the page is the color of the first rectangle that
covers the viewport, black when there is none, and no focus ring is
checked.

```text
> invoke option[Vessels]
invoke option[Vessels] (semantic): @2 heading(1) "Overview" to "Vessels"; @30 list_box "Vessels" appeared, with 41 nodes
problems:
  cut_short @44 label "Harbour master's remarks on…": 312 wide, 240 shown
  limit max_render_commands: needed 4380 of 4096, first dropped #harbour_map
  2 still there (problems)
```

In JSON, a reply with problems holds `"problems"`, the new ones, each
with `kind` and what it tells, and `"problems_still"`, the count of the
rest.

#### 19.14.7 Actions

Actions are of four kinds, and each reply names the path it took:
`semantic`, `pointer`, `input` or `host`.

1. **Semantic actions,** sent as the `action` event a host's
   accessibility bridge sends (§13.5): `invoke <selector>`,
   `focus <selector>`, `adjust <selector> <steps>`,
   `scroll <selector> <dx> <dy>`, `show_menu <selector>` and
   `dismiss <selector>`. One the node does not report is answered
   `not_offered`, and nothing is sent.
2. **Pointer actions on an element,** at fractions of its last
   rectangle, its center unless `at <fx> <fy>` says otherwise, made as
   `zui_testing.Driver` makes them: `hover`, `click`, `double_click`,
   `right_click`, `press`, `release`, `tap`, `long_press`,
   `drag <selector> to <selector>` or `by <dx> <dy>`,
   `pinch <selector> <factor>` and `wheel <selector> <dx> <dy>`, as a
   mouse unless `as touch` or `as pen`, and holding the modifiers of
   `with ctrl+shift`. A pointer action is sent even where nothing takes
   it; what changed then says nothing, and `explain hit` says why
   (§19.14.12).
3. **Raw input,** at positions in layout units: `pointer move <x> <y>`,
   `pointer down <x> <y> [<button>]`, `pointer up <x> <y>`,
   `wheel <x> <y> <dx> <dy> [lines]`, `key <chord>` (`key ctrl+s`,
   `key enter`), `type "<text>"`, `compose "<preedit>" [caret <n>]`,
   `drop <x> <y> "<path>"…` and `lifecycle <event>`; touch, pen and
   gamepads as the hosts bring them (stage 21).
4. **Through the host's own path:** a pointer action or raw input
   followed by `via host` is given to the host's optional `zuiInject`
   (§16.3), which makes it as the host's own events (a display server's,
   or the terminal's decoder's), so the host's translation is part of
   what is checked. A host without it answers `unsupported`, never
   another path in its place.

`fill <selector> "<text>"` focuses a text field by its semantic action,
selects its text with the platform's chord and types the text; its path
is `semantic, input`.

**The environment** is set by `set <field> <value>`: `theme dark`,
`contrast high`, `reduced_motion on`, `text_scale 1.25`, `locale fr-CA`,
`direction right_to_left` and any other field of §7.2, each sent as an
`environment` event; and, in a headless run, `size 800x600`, `scale 2`
and `zoom 1.5`, the record's parameters. With a window, `size` and
`scale` are the host's, and answered `unsupported`.

**A source's state** is set by `source <field> <delivery>`, the delivery
written as JSON in the shape of the source's `Delivery`, parsed into it
by a parser made at comptime, as `Driver.frameDelivering` sets one
(§19.4): the next frame takes it, every other source receives nothing in
that frame, and what producers published waits for the next swap. A
delivery that holds a pointer is answered `unsupported`, naming the
field.

```text
> fill text_field[Name] "Harbour Light"; invoke dialog/button[Save]
fill text_field[Name] "Harbour Light" (semantic, input): @21 text_field "Name" = "" to "Harbour Light"; focus @14 to @21
invoke dialog/button[Save] (semantic): @12 dialog "New vessel" gone, with 6 nodes; focus @21 to @9 list_box "Vessels"
> click @5 at 0.1 0.5 via host
click @5 at 0.1 0.5 (host): @4 option "Overview" selected to unselected; @5 option "Vessels" unselected to selected
> set theme dark
set theme dark (environment): nothing changed
problems:
  contrast @70 status "Saved": Lc 52, needs 60; #8c97a8 on #1c2230
> source port {"failed":"ConnectionRefused"}
source port (delivery): @60 status "Port unreachable: connection refused" appeared
```

#### 19.14.8 Time

An agent never sleeps: it steps frames, advances the clock, settles, or
waits for a condition, each with a bound. In a headless run the clock is
the agent's: no frame runs unless a step asks for one, and each record's
`now` is the agent's instant, 0 at attach. A run with a window keeps the
host's clock and paces its frames as the host does, which its hello says
(`"clock":"host"`); its steps of time then wait in real time, within the
same bounds.

| Step | Runs |
|---|---|
| `step [<n>]` | `n` frames, one unless given, the clock moving one frame interval (`Config.frame_interval_ns`, 1/60 s) before each |
| `advance <duration>` | the clock forward by `duration`, with a frame at each instant the application asks for one on the way: one frame interval on for `.immediately` and `.next_display_frame`, its instant for `.at`, none for `.on_event` (§6.6); so a tween finishes in as many frames as at 60 Hz, and no wall-clock time passes |
| `settle [within <bound>]` | frames as `advance` runs them, until `nextFrame` is `.on_event` and no source is pending |
| `until <condition> [within <bound>]` | frames as `advance` runs them, until the condition holds after one |

- **Bounds.** A bound is a duration of the clock, a count of frames, or
  both, `within 2s 120 frames`; a step without one has 10 s and 600
  frames, and no step runs more than `max_frames_per_step`. A duration
  is written in `ms` or `s`.
- **Sources.** A source's work runs on the application's `Io`, in real
  time. While a source is pending, `settle` and `until` also wait in
  real time, up to the bound's duration, for its publish, and then run
  the frame that swaps it; the reply says how long they waited.
- **Running out.** A step whose bound runs out fails `timed_out` with
  what was there instead: for `settle`, what still asks for frames (an
  instant `nextFrame` keeps asking for, a source still pending); for
  `until`, the nearest matches of its selector, or the value and state
  its node has.

```text
> invoke button[Refresh]; settle
invoke button[Refresh] (semantic): @60 progress_bar "Loading vessels" appeared
settled after 7 frames, 116 ms of the clock and 41 ms waiting for source vessels: @60 progress_bar gone; @30 list_box "Vessels" changed, with 41 nodes
> advance 250ms
advance 250ms: 15 frames; @70 status "Saved" moved by 0,-48
> until status[Exported] within 2s
until status[Exported] within 2s: timed out after 120 frames, 2 s of the clock; nearest: @70 status "Export failed: the disk is full"
```

**A condition,** which `until`, `expect` and `requires` take, is one of:

| Condition | Holds when |
|---|---|
| `<selector>` | a node matches |
| `no <selector>` | none does |
| `<selector> is <state>` | its one match is `focused`, `checked`, `unchecked`, `expanded`, `collapsed`, `selected`, `disabled` or `enabled` |
| `<selector> = "<text>"`, `<selector> = <number>` | its one match's value is the text, or the range's value is the number |
| `<selector> ~ "<text>"` | its one match's value or label contains the text, in any case |
| `problems none`, `no <problem>` | the frame has no problem, or none of the kind (§19.14.6) |
| `<condition> and <condition>` | both hold |

#### 19.14.9 Scripts

A script is a text file of steps, one a line, in the format a request
carries, so whatever an agent did runs again with no decision left in
it. It begins with its version, `zui-agent script 1`; `#` begins a
comment to the end of its line, a blank line is skipped, and `;` joins
steps on one line. `zui-agent` refuses a version it does not know:
"zui-agent: save-vessel.script is a script of version 2; this zui-agent
reads versions 1 to 1".

Its steps are those of a request, and three more:

- **`expect <condition>`** fails the script unless the condition holds
  on the current frame.
- **`expect snapshot <selector> <file>`** fails it unless the commands
  of the selector's node, in the snapshot format, are the file's, a path
  from the script's directory; `zui-agent run --approve` writes them.
- **`requires <condition>`,** after a step, is what must hold before it:
  it is checked on the frame before the step, and when it does not hold
  the step fails `failed` there and does nothing.

A step names its target by any selector. A handle names an element of
one session, so a script that holds one is refused: "zui-agent:
save-vessel.script, line 4: @14 is a handle, which names an element of
one session; name it by a selector". A view in a script changes nothing
and is allowed. A plan of `zui_assist` (§19.15.5) is a script whose
every step names its target both by id and by role and label, and
carries a `requires`; its `plan "<title>"` line and the `says "<words>"`
that may end a step are a plan's, and a run of the script passes over
them.

```text
zui-agent script 1
# Add a vessel through the tour's form, and check the list and the toast.
set size 1280x720
invoke #nav_vessels&option[Vessels]; settle
invoke #new_vessel&button["New vessel"]; settle
fill #vessel_name&text_field[Name] "Harbour Light"
fill #vessel_length&text_field["Length (m)"] "42"
invoke #save&button[Save] requires #vessel_name&text_field[Name] = "Harbour Light"
until status[~saved] within 2s
expect no dialog
expect #vessel_list&list_box/option["Harbour Light"]
expect problems none
expect snapshot #vessel_list vessel-list.snapshot
```

**`zui-agent run`** runs each script in a fresh application of the step,
and prints a pass or the failing step with what changed instead:

```text
$ zui-agent run save-vessel.script --step tour --headless
save-vessel.script: pass, 11 steps, 64 frames, 1.07 s of the clock
$ zui-agent run save-vessel.script --step tour --headless
save-vessel.script: fail at line 9: until status[~saved] within 2s: timed out after 120 frames, 2 s of the clock; nearest: none
  line 8, invoke #save&button[Save] (semantic): nothing changed
```

Its exit status is 0 when every script passed, 1 when a step failed, and
2 when a script could not be read or the step could not start.

**Every attached session is recorded:** each step the agent sent, with
the frame it ran in, in `session_step_bytes`, and each record the
context applies, as `zui_testing.Recording` keeps them, in
`session_record_bytes` (§19.14.14). It is exported three ways, each sent
in replies of at most `max_reply_bytes`, which `zui-agent export` asks
for in turn and writes:

| Export | Is |
|---|---|
| `export script` | the session's steps as a script: each target by `#<name>&<role>[<label>]` where its id keeps a name, by the shortest path that matches it alone otherwise; views left out; time as the steps that ran it; and the events of other origins in the session as raw input at their frames, so it replays |
| `export test` | a Zig test on `zui_testing.Driver`, whose setup the export is given (`--fixture`): each step a call of the driver, each target by `zui_testing.select` of the script's selector, each expectation `zui_testing.expectMatch` or `expectSnapshot`; `Driver` has `settle`, `until` and `fill` for the steps of those names |
| `export wire` | the session's records as `zui_wire` writes them (§19.6), after a header with the fonts' fingerprint, which replay to the same commands (§6.8) |

```zig
test "add a vessel" {
    var fixture: tour_tests.Fixture = undefined; // --fixture tour_tests.Fixture: init(gpa), deinit, app and driver
    try fixture.init(std.testing.allocator);
    defer fixture.deinit();
    const app = &fixture.app;
    const driver = &fixture.driver;
    var frame = try driver.frame(app, Tour.zuiDeclare, &.{});
    frame = try driver.action(app, Tour.zuiDeclare, try zui_testing.select(frame, "#nav_vessels&option[Vessels]"), .invoke);
    frame = try driver.settle(app, Tour.zuiDeclare, .{ .clock_ns = 10 * std.time.ns_per_s, .frames = 600 });
    frame = try driver.fill(app, Tour.zuiDeclare, try zui_testing.select(frame, "#vessel_name&text_field[Name]"), "Harbour Light");
    try zui_testing.expectMatch(frame, "#vessel_list&list_box/option[\"Harbour Light\"]");
}
```

A step or a record that does not fit is dropped whole and counted, and
an export after one says to which step and frame it is exact: "export
script: the session is exact to frame 4,212, where session_record_bytes
ran out; raise it in zui_agent.Config".

#### 19.14.10 Origin

*(Stated with the record in §7.5; planned:
`20-input:02-core-modules-adopt`.)* Every event in the record carries
its origin: `host`, what the host's poll reported; `application`, what
the application appended in `zuiRecord`; or `agent`, what `zui_agent`
appended. The record builder sets it, as `zui_app` hands the builder to
each in turn, so no host or application can append an event of another
origin. Relay, replay, the wire's records and a session's recording keep
it, so a replayed session knows whose input each event was. The core
applies an event the same whatever its origin, except where a layer
takes input of one origin alone, as `zui_assist`'s person-only pages
take only the host's (§19.15.4); what `zui_assist` appends for an agent
is of the `agent` origin too; and an interaction query says which origin
answered it, `ui.inputOrigins(id)` and `Click.origin`. §7.5 states it
with the record.

#### 19.14.11 `zui-agent`

| Command | What it does |
|---|---|
| `zui-agent start <step> [--headless] [--package <dir>] [--name <session>] [-- <argument>…]` | builds the step in Debug with `zig build` in the package, the current directory unless given, or `<step>-headless` with `--headless`; runs it with `--agent unix:<socket>`, the session's; waits for the hello and prints it; and returns, the application running on |
| `zui-agent attach <channel> [--name <session>]` | names a session for an application already running with `--agent unix:<path>`, or a page's `ws://…` *(planned: `29-agents:11-the-web`)* |
| `zui-agent do [--session <name>] [--json] <steps>` | sends one request and prints its reply; exits 0 when every step held, 1 when one failed, 2 when no session answered |
| `zui-agent sessions` | lists the sessions running, each with its step, its application and its frame |
| `zui-agent stop [--session <name>]` | asks the application to close, as a `terminate_requested` (§7.1), and waits for it to end |
| `zui-agent run <script>… [--step <step>] [--headless] [--approve]` | runs each script in a fresh application of the step (§19.14.9) |
| `zui-agent export [--session <name>] --as script\|test\|wire --out <path> [--fixture <declaration>]` | writes the session as a script, a test or a recording (§19.14.9) |
| `zui-agent audit <step> […]` | visits the states the application reaches and reports each defect with a shrunk script *(planned: `29-agents:09-audit`)* (§19.14.13) |
| `zui-agent mcp` | serves the protocol as MCP tools *(planned: `29-agents:10-mcp-and-skill`)* (§19.14.2) |

A session's socket is `$XDG_RUNTIME_DIR/zui-agent/<session>.sock`, or
`%LOCALAPPDATA%\zui-agent\<session>.sock` on Windows; its name is the
step's unless `--name` gives one. A command without `--session` takes
the only session running, and with several refuses, listing them: so an
agent drives an application from a shell, one command a request:

```sh
zui-agent start tour --headless
zui-agent do 'describe'
zui-agent do 'invoke option[Vessels]; settle; outline list_box[Vessels] depth 1'
zui-agent export --as script --out add-vessel.script
zui-agent stop
zui-agent run add-vessel.script --step tour --headless
```

#### 19.14.12 Explanations

*(planned: `29-agents:07-explanations`)*. An agent asks why, and is
answered from what the frame decided. `explain hit <selector>` says what
lies at the node's center and above it, and whether the node is
disabled, clipped, outside the window, not interactive, or lost its
press to a gesture (§11.4); `explain size <selector>` says its rule on
each axis, its content's size, what its parent gave it, and what grew or
shrank it (§8.2). The core keeps these reasons only in builds with
`-Dzui-agent`, in arrays sized by the context's `max_elements`, so a
build without it has the instruction counts it had.

```text
> explain hit button[Save]
@14 button "Save" at 734,402, 96×32: its center lies under @80 group "Inspector", floating in layer 2, which captures the pointer
> explain size @44
@44 label "Harbour master's remarks on…": width fit, needs 312; its parent @43 column is fixed at 240, so the line is cut at 240
```

#### 19.14.13 What an application offers, the audit, and going back

**What an application offers** *(planned: `29-agents:08-probes`)*. An
application may declare `zuiAgent`, named state an agent may read,
commands with typed parameters it may call between frames, and marks it
records, none of which needs a UI. `describe` lists them. State is read
through `zui_reflect`'s view of its fields; a command's parameters are a
struct of plain data with defaults, written as JSON. `zui_assist`'s
actions are named and typed the same way, and declared at compile time
(§19.15.6).

```zig
pub fn zuiAgent(app: *App, offer: *zui_agent.Offer) void {
    offer.state("port", &app.port);
    offer.command("reset", app, App.reset);                    // fn (*App) void
    offer.command("seed_fixtures", app, App.seedFixtures);     // fn (*App, struct { vessels: u16 = 40 }) void
}
```

```text
> read port; call seed_fixtures {"vessels":12}; settle
read port: {"berths":24,"occupied":17,"tide_m":1.8}
call seed_fixtures (offered): @30 list_box "Vessels" changed, with 12 nodes
settled after 2 frames, 33 ms
```

A command changes the application's own state, which is in no record, so
a script that calls one replays only because it calls it again.

**The audit** *(planned: `29-agents:09-audit`)*. `zui-agent audit` walks
the states an application reaches breadth first, by the semantic actions
each state offers, bounded in states and frames, in each environment
asked for: sizes, zoom, light and dark, high contrast, the
pseudo-locale, right to left. At each state it checks the problems of
§19.14.6, the sweeps, that Tab reaches every focusable control and is
caught nowhere but a focus scope, that every interactive element
declares semantics, that a press changes something, that the frame stops
asking for the next, that a replay of the way there gives the same
commands, and that nothing is allocated after `init`. Each finding is
shrunk, by removing steps while it still shows, and written as a script;
random input may be added under the same checks.

```text
$ zui-agent audit test-card --environments light,dark --out audit
audit test-card: 31 states, 2,140 frames, in light and dark
1. ignored_press: @3 button "Press me" changes nothing when invoked: audit/ignored-press-1.script, 2 steps
2. cut_short: @9 label "Level 0.75 of 1": 182 wide, 160 shown, in dark: audit/cut-short-1.script, 3 steps
```

**Going back** *(planned: `29-agents:12-time-travel`)*. A frame is a
function of the records before it (§6.8), so a session can return to any
of its frames by replaying into a fresh application: `goto <frame>`;
`branch`, a new session from there; `bisect <condition>`, the first
frame where the condition holds; and `watch <selector>`, a report in
every reply whenever the node's value or bounds change.

```text
> bisect status[Saved]
bisect status[Saved]: first holds at frame 412, found in 10 replays
> goto 411; branch; invoke button[Discard]
goto 411: replayed 411 frames
branch: session tour-2 from frame 411
invoke button[Discard] (semantic): @12 dialog "Save changes?" gone, with 4 nodes
```

#### 19.14.14 Limits

Every limit is fixed when the run attaches, and fails as §17.2 says:
what fits is kept, the rest is counted and reported, nothing is
corrupted, and the application's frames never wait on the agent.

```zig
pub const Config = struct {
    max_handles: u32 = 4096,                 // elements given a handle in a session; 1 to 1 << 20
    max_queued_requests: u8 = 8,             // requests read and not yet answered; 1 to 64
    max_request_bytes: u32 = 64 * 1024,      // one request's line; 1024 to 1 << 24
    max_steps: u16 = 256,                    // steps in one request; 1 to 4096
    max_reply_bytes: u32 = 256 * 1024,       // one reply's line; 4096 to 1 << 26
    max_listed: u8 = 5,                      // candidates or nearest matches in a reply; 1 to 32
    max_problems: u16 = 64,                  // problems kept for a frame, the audit's findings among them; 1 to 4096
    max_frames_per_step: u32 = 36_000,       // frames one step may run, whatever its bound; 1 to 1 << 24
    frame_interval_ns: u64 = std.time.ns_per_s / 60,
    session_step_bytes: u32 = 1 << 20,       // the session's steps, kept for its exports; 0 keeps none
    session_record_bytes: u32 = 4 << 20,     // the session's records, kept for its exports; 0 keeps none
    picture_pixels: u32 = 1 << 20,           // the largest picture read back before it is scaled down; 0 reads none
    audit: ?zui_design.AuditOptions = null,  // §19.14.6
};
```

| Capacity | Default | Past it |
|---|---|---|
| `max_handles` | 4,096 | an element shown is given no handle and is shown by the shortest selector that matches it alone; counted, as an `agent_limit` problem |
| `max_queued_requests` | 8 | the request is answered `busy` and nothing of it runs |
| `max_request_bytes` | 64 KiB | the line is refused whole, `too_large` |
| `max_steps` | 256 | the request is refused whole, `too_large` |
| `max_reply_bytes` | 256 KiB | the reply is cut at the last whole line that fits and ends `cut: 1,204 lines more; ask for less, as outline @30 depth 1`, with `"cut":true` |
| `max_listed` | 5 | the rest are counted, `and 7 more` |
| `max_problems` | 64 | the rest are counted, `and 12 more` |
| `max_frames_per_step` | 36,000 | a larger bound is held to it, and the reply says so |
| `session_step_bytes` | 1 MiB | a step runs but is not kept; an export says to which step it is exact |
| `session_record_bytes` | 4 MiB | a record is dropped whole, as `Recording` drops one; an export says to which frame it is exact |
| `picture_pixels` | 1,048,576 | a larger picture is read back scaled down until it fits, and says its scale |

#### 19.14.15 Compile errors

Each is pinned by a compile-error case:

- `zui_agent.Host` in a build without the option: "zui_agent:
  zui_agent.Host needs a build with -Dzui-agent, which is on by default
  in Debug only".
- An application's `agent` of another type: "zui_app: demo.App.agent
  must be a zui_agent.Config, got comptime_int".
- A capacity out of its range: "zui_agent: Config.max_handles must be
  from 1 to 1048576, got 0", and in the same words for every capacity of
  §19.14.14.
- A renderer's `zuiReadBack` of another type:
  `"zui: demo.Renderer.zuiReadBack must be fn (*demo.Renderer, zui.Surface, [2]u32, [2]u32, [][4]u8) error{Unavailable}!void"`.
- A host's `zuiInject` of another type:
  `"zui: demo.Host.zuiInject must be fn (*demo.Host, zui.WindowId, zui.Event) bool"`.
- *(With `29-agents:08-probes`.)* A `zuiAgent` of another type:
  `"zui_app: demo.App.zuiAgent must be fn (*demo.App, *zui_agent.Offer) void"`;
  and state an agent cannot read:
  `"zui_agent: state port is *demo.Socket, which an agent cannot read; offer plain data"`.

#### 19.14.16 What it costs

A build without `-Dzui-agent` pays nothing: no code, no memory, the same
instruction counts. A Debug build that is not attached pays one
comparison a turn, and ids that keep their names. An attached run
reserves, with the defaults, about 10 MiB when it attaches: 4 MiB of
records, 4 MiB for a picture, 1 MiB of steps, the request and reply
lines, the handles, and a copy of one frame's semantics, sized by the
context's `max_elements` and `max_text_bytes`; nothing after it. In a
frame it pays for nothing until a reply: a reply's changes cost one pass
over the frame's semantic nodes and one over the frame before's, its
problems one audit of the frame (§19.11's cost), and a picture one
read-back.

### 19.15 `zui_assist`

An API through which an application released on zui lets its users bring
an agent of their own to do tasks in it, and offers actions of its own
that a model does for them, behind a gate a person controls.
`zui_assist` is a module on the public API, in `core/zui_assist/`. It
stands on `zui_agent`'s protocol, views, selectors and scripts (§19.14),
and adds what an application's users need and a developer does not: what
an agent may see and do, the grants a person gives, plans a person
approves, a layer of the window no agent reaches, and a journal that
undoes an agent's work for days. Four rules hold throughout:

- **Nothing without a grant.** An application declares what an agent may
  see and do; the user grants some of it; what is not granted is neither
  seen nor done (§19.15.2, §19.15.3).
- **A plan, once approved, is a script.** It runs as it was shown, or
  stops (§19.15.5).
- **A person always comes first.** What only a person may answer is
  drawn where an agent can neither see nor act, and the person stops,
  pauses or takes over an agent at any moment (§19.15.4).
- **Every run can be undone, for days.** What cannot be undone says so,
  and is asked for every time (§19.15.7, §19.15.8).

zui ships no model and makes no request to a network itself: a user's
agent attaches from outside (§19.15.10), and an application that offers
actions supplies its model through a contract (§19.15.9).

In the module graph (§3.3), `zui_assist` names `zui_agent`, whose
protocol it serves and whose views, selectors and runner of scripts it
uses; and `zui_widgets` and `zui_widgets_data`, through which it draws
its pages in the application's skin. It takes and restores a domain of
plain data itself (§19.15.7): `zui_reflect` is the inspector, which
names `zui_widgets`, and `zui_wire` writes a value by position, where a
journal kept across builds reads by name. `zui_app` names `zui_assist`,
and attaches it when the application declares it. It compiles for
`wasm32-freestanding`: it opens nothing itself, and reads and writes
only through the host's services and the channel `zui_app` gives it.

What it does not cover: a platform's accessibility API is open to any
assistive technology the user runs, and must stay so. A program that
drives the application through it, or through the system's input, is the
platform's, and `zui_assist` neither gates nor journals it (§19.15.12).

#### 19.15.1 What a build contains

An application declares `zui_assist` by a type and a field:

```zig
const App = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = zui_gpu_renderer.Default;
    pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Sources = AppSources }));

    pub const Area = enum { vessels, schedule, accounts };
    pub const Assist = zui_assist.Assist(App, .{
        .areas = .init(.{
            .vessels = .{ .label = "Vessels", .changes = &.{.vessels} },
            .schedule = .{ .label = "Schedule", .changes = &.{ .schedule, .berths } },
            .accounts = .{ .label = "Accounts" },
        }),
        .actions = actions,                 // §19.15.6
        .retention_days = 30,               // §19.15.8
    });

    sources: AppSources = .{},
    assist: Assist = .{},
    vessels: VesselTable = .{},
    schedule: Schedule = .{},
    berths: [24]Berth = @splat(.{}),

    pub fn zuiJournal(app: *App) struct { vessels: *VesselTable, schedule: *Schedule, berths: *[24]Berth } {
        return .{ .vessels = &app.vessels, .schedule = &app.schedule, .berths = &app.berths };
    }
    pub fn zuiDeclare(app: *App, ui: *Ui) void { ... }
};
```

- **Declared, it is in every build.** `-Dzui-agent` (§3.4) does not
  govern it: a release build of an application that declares
  `zui_assist` carries it, and compiles the parts of `zui_agent` it
  serves through grants (the views `outline`, `picture` and `describe`,
  selectors, actions and the runner of scripts). It never compiles
  `zui_agent`'s development channel (`--agent`, `ZUI_AGENT`),
  `zui_agent.Host`, the views `layout` and `commands`, `via host`,
  `set`, `source`, `read` or `call`: in every mode, an agent reaches a
  build through `zui_assist` only by its grants.
- **Not declared, it costs nothing.** An application without an `Assist`
  field compiles none of it, and has the instruction counts it had.
- **The context's feature.** `zui_app.contextConfig` turns on
  `features.semantics` and `features.assist` for an application that
  declares it. `features.assist` makes the core keep each semantic
  node's exposure and area (§19.15.2), offer `ui.personOnly()`, and
  refuse in a person-only subtree every event not of the `host` origin
  (§19.15.4). Without it, `Semantics.agent` and `Semantics.area` are
  ignored, `personOnly` is a compile error, and none of it is compiled.
- **Where it stands.** `zui_app` finds the field `assist` by its type,
  as it finds `sources`, and starts it before the first frame with the
  application's `gpa` and `Io`, reserving every store (§19.15.13). It
  calls it at three places: after the host's poll and the application's
  `zuiRecord`, where it reads the person's events and appends the
  agent's, whose origin is `agent` (§19.14.10); after `zuiDeclare`,
  where it declares its layer (§19.15.4); and with each frame, before it
  is submitted, where it reads the frame for an agent's views. Requests,
  the model's answers and the host's storage arrive through sources and
  the `Io`, and each is handled on the UI thread, between frames. An
  application that owns its loop calls `record`, `declare` and `observe`
  of its `Assist` at the same places.
- **Ids without names.** A release build keeps no id's name (§10.2), so
  a plan made there names an element by its id's hash,
  `#=<16 hex digits>` (§19.14.4), which is the same in every build and
  every run, since an id is a hash of its content. A build that keeps
  names writes `#<name>`; both match the same element.
- **The application talks to it** through its field:
  `app.assist.start(.plan_week, .{})` starts an action (§19.15.6),
  `app.assist.openHistory()` opens the history, and
  `app.assist.listen(true)` opens the channel a user's own agent pairs
  through, which only a person's choice in the application should call
  (§19.15.10).

#### 19.15.2 Exposure

*(planned: `30-assist:02-grants`)*. An application says what an agent
may see and do, by element, in its semantics:

```zig
pub const AgentExposure = enum(u8) {
    inherit,        // the nearest node around it decides; the root takes Config.exposure
    hidden,         // never in a view, and never acted on, whatever is granted
    read,           // in a view when granted; never acted on
    act,            // in a view when granted, and acted on when granted act
    irreversible,   // as act, but every act asks the person, every time, and no grant covers it
};

/// An area the application names, hashed from its name: .of("vessels").
pub const AgentArea = enum(u32) { none = 0, _, pub fn of(comptime name: []const u8) AgentArea };

pub const Semantics = struct {
    ...
    agent: AgentExposure = .inherit,
    area: AgentArea = .none,        // .none: the area of the nearest node around it
};
```

```zig
ui.open(.{ .id = .of("vessels"), .semantics = .{ .role = .group, .label = "Vessels", .area = Assist.area(.vessels), .agent = .act } });
    vesselList(app, ui);
    ui.open(.{ .id = .of("send_manifest"), .semantics = .{ .role = .button, .label = "Email the manifest", .agent = .irreversible } });
    ui.close();
ui.close();
ui.open(.{ .id = .of("owner_notes"), .semantics = .{ .role = .group, .label = "Owner's notes", .agent = .hidden } });
```

- **Inherited.** A node's exposure and area are those it declares, or
  else those of the nearest node around it, so marking a group marks
  everything inside it. The core resolves both as it adds each node to
  the frame's semantics, so every `SemanticNode` carries its own,
  resolved, with `person_only` (§19.15.4): 8 bytes more for each node.
  The root's exposure is `Config.exposure`, `.read` by default, so an
  application that marks nothing offers reading and no acting. A node
  inside a `hidden` one is hidden, whatever it declares: nothing inside
  a hidden subtree can widen it.
- **Concealed text.** A text field whose text is concealed, as a
  password's, reports `state.concealed` (§13.5). Its exposure, left to
  `.inherit`, is `hidden`; declared `act`, an agent may type into it and
  never read it. A concealed value is in no view of any agent.
- **Areas** are named by the application's `Area`, an enum, and each is
  given its options in the `Assist`'s `areas`: a label, as the person
  reads it on the grant page, and the journal's domains an act in it may
  change (§19.15.7). An area that names no domains changes nothing the
  journal keeps, so every act in it is irreversible.
  `Assist.area(.vessels)` is the area's `zui.AgentArea`, checked against
  the enum at compile time; a node whose area matches none the
  application declares is hidden, and counted in
  `zui_assist.Diagnostics.undeclared_areas` with its id.
- **Without semantics,** an element is in no view, and an agent's input
  on it is refused: a pointer at a position that no node with semantics
  covers acts on nothing an agent can be granted.

#### 19.15.3 Grants

*(planned: `30-assist:02-grants`)*. A person grants an agent some of
what the application exposes:

```zig
pub const Grant = struct {
    agent: AgentId,                     // a paired agent's, or .application for the application's own model
    scope: union(enum) { area: zui.AgentArea, action: ActionName, every_area },
    access: enum { read, act },
    lasts: enum { run, session, until_revoked },
    given_at_ns: i64,                   // the wall clock, read through the Io
};
```

- **What.** An area, which covers every node in it; an action of the
  application's (§19.15.6); or every area at once. `read` lets the agent
  see what is exposed `read`, `act` or `irreversible`; `act` also lets
  it act on what is exposed `act`. Nothing grants `hidden`, and no grant
  covers `irreversible`: each act on it asks the person (§19.15.4).
- **How long.** For the run, ending when the run ends (§19.15.7); for
  the session, until the application closes; or until revoked, kept by
  the host's storage (§19.15.8) and shown in the history, where the
  person revokes it. A revoked grant ends at once: the next step that
  needs it is refused.
- **Who gives it.** A grant is made only on the grant page, by the
  person's input (§19.15.4): an agent's request asks for one, and an
  application's own action asks for those its plan needs. No request of
  an agent's makes or widens a grant, and no text the agent sends is
  shown on the page but its reason, marked as the agent's.

```text
> ask vessels act for session because "to archive the vessels that left in October"
ask vessels act for session: granted by the person, until the application closes
```

**Views leave out what is not granted.** An agent's `outline` shows the
nodes of the areas granted to it, each area's nodes at the top level, so
no label of a node around them reaches it; a hidden subtree is left out
whole, and its count is not said. `describe` says what is granted, the
areas that are not and the actions on offer, by label, so the agent
knows what to ask for. `picture` covers every node it may not see,
hidden or outside its grants, and every person-only one, with mid gray,
`#808080`, over the node's bounds and every element inside it, so it
sees that something is there and not what.

```text
> outline
@1 group "Vessels" (area vessels, act)
  @2 list_box "Vessels" [scroll]
    @3 option "Harbour Light" = "Departed 3 Oct" [invoke]
    @4 option "Northern Star" = "In port" [invoke]
  @5 button "Archive selected" [invoke]
  @6 button "Email the manifest" irreversible [invoke]
> describe
harbour 2.4, ReleaseFast, zui_assist 1; paired: "Claude Code", since 2026-11-29
granted: vessels act, for the session; schedule read, for the run; not granted: accounts
offered: archive_departed, berth, unberth, send_manifest (irreversible), weekly_tidy, plan_week
undo: kept 30 days
```

**Input outside a grant is refused** before the core sees it, and the
reply says why. A semantic or pointer action names a node; it runs only
on a node the agent may act on. Raw input at a position runs only where
the frame's topmost hit region there is an element the agent may act on,
and keys and text only while focus is in one. A selector that matches
only nodes the agent may not see is `no_match`, with nearest matches
among those it may, so a refusal never tells it a hidden node exists.
Each refusal is counted in the run's journal (§19.15.7):

| `error` | When | The reply also holds |
|---|---|---|
| `not_granted` | an action or input on a node the agent sees but may not act on | the grant that would allow it: `ask vessels act` |
| `asks_person` | an act on an `irreversible` node or action | that it waits for the person (§19.15.4) |
| `paused` | a request while the run is paused | who paused it, and when |
| `stopped` | a request after the person stopped the run | nothing ran |
| `declined` | a grant, a plan or a step the person refused | nothing ran |
| `halted` | a plan that stopped at a step (§19.15.5) | the step, and why |
| `not_paired` | any request but `pair` from an agent not paired, or revoked | nothing ran |
| `unsupported` | a request `zui_assist` never serves: `layout`, `commands`, `via host`, `set`, `source`, `read`, `call` | why |

```text
> invoke button[Discard]
invoke button[Discard]: no match; nearest: @5 button "Archive selected"
> invoke @7
invoke @7: not granted; @7 button "Add berth" is in area schedule, granted read; ask schedule act
> pointer down 1180 40
pointer down 1180 40: not granted; nothing you may act on lies at 1180,40
```

#### 19.15.4 A person first

*(planned: `30-assist:03-a-person-first`)*. What only a person may
answer is drawn in a layer of the window that no agent sees and no
agent's input reaches.

**Person-only subtrees.** `ui.personOnly()`, called after an element's
`open` in a context with `features.assist`, makes the element and
everything inside it person-only. The core then:

- takes no event there but of the `host` origin: any other pointer event
  whose position the subtree's hit regions cover is dropped, neither it
  nor what lies beneath taking it; any other `action` event naming an
  element inside it is dropped; any other key, text and composition is
  dropped while focus is inside it; and focus never moves into it by any
  other event, Tab included;
- marks each of its semantic nodes `person_only`, so `zui_assist` leaves
  them out of every view an agent has, and covers them in a picture;
- counts each event it dropped in `Diagnostics.refused_events`.

The person's own events, of the `host` origin, reach it as anywhere
else, a screen reader's actions among them, so a confirmation is read
and answered by assistive technology as any dialog is. Events of the
`application` origin do not, so an application that relays input of its
own, from a remote or a script, cannot answer for the person. This is a
wall of its own, beside the grants: a grant mistaken or too wide still
leaves an agent nothing to press there. An application may mark its own
elements person-only, as a button that deletes an account.

**The layer.** `zui_assist` declares its pages after `zuiDeclare`,
floating on the root above every layer of the application's, person-only
and capturing the pointer: the grant page, the plan page (§19.15.5), an
irreversible step's confirmation, pairing (§19.15.10) and the history
(§19.15.8). Each is drawn with `zui_widgets` in the application's skin,
which `Config.Skin` names, and its words are `Config.words`, English
unless the application gives its own, as an application on `zui_locale`
does.

- **A confirmation is a page an agent waits on.** While one is open, the
  agent's requests that would act are answered `asks_person` when it
  ends; views are still answered, without it.
- **No press lands by surprise.** A confirmation's buttons take no press
  for `confirm_after_ms` (500 ms) after the page appears, and then only
  a press that began on the button, so a click the person aimed at what
  was there before does not answer it.
- **Only the person closes it.** Its buttons and a click outside it are
  the person's to give, and so is Escape, which, while a run is active,
  is also the stop key; the page also closes when the run it asks for
  ends or is stopped.

```text
┌ Claude Code asks ─────────────────────────────────────────────┐
│ Email the manifest                                            │
│ The button "Email the manifest" in the group "Vessels".       │
│ This cannot be undone: it sends from the application.         │
│                                     [ Don't send ]  [ Send ]  │
└───────────────────────────────────────────────────────────────┘
```

**The indicator.** While an agent works, each window shows a small panel
in its corner, in the same layer: which agent, in which areas, what it
is doing, and Pause, Stop and History. A host that declares the optional
`zuiActivity` service (§16.3) also shows it where the system can, in a
tray or on the window's taskbar button, and a choice there arrives as
the indicator's.

```text
● Claude Code is working in Vessels: step 2 of 3, archive selected   [Pause] [Stop] [History]
```

**Stopping and pausing.** A run is active, paused or ended:

- **The stop key,** `Config.stop_key`, Escape unless the application
  chooses another, pressed by the person while a run is active or
  paused, stops it before its next step; that press is not given to the
  application. With no run, the key is the application's.
- **Any other input of the person's** pauses the run before its next
  step, and is given to the application as usual: the person takes over
  by using the application. Pointer motion alone does not pause it; a
  press, a wheel, a key, text or an action does.
- **The indicator's** Pause and Stop do the same, and Resume continues a
  paused run.
- **Within one frame.** `zui_assist` reads the person's events in the
  record before it appends the agent's, so an agent's events in the same
  record as the person's pause are dropped, and the frame that carries
  the pause carries none of the agent's.
- **A paused run** answers the agent `paused` until the person resumes
  it; a plan resumed checks its next step's precondition again, since
  the person may have changed what it holds. A stopped run is ended: its
  journal is kept, and the history offers to undo it.

#### 19.15.5 Plans

*(planned: `30-assist:04-plans`)*. An agent that wants to act outside
its grant, and every action of the application's that changes anything,
acts by a plan: a script of §19.14.9's format, shown to the person,
approved, and then run exactly as shown.

**The format.** A plan is a script whose first line after its version is
`plan "<title>"`, whose every step names its target both by id and by
role and label, `#<name>&<role>[<label>]` or `#=<hash>&<role>[<label>]`,
and carries a `requires`, and which holds no handle and no view. A step
may end with `says "<words>"`, the agent's description of it. A
`call <action> <parameters>` step names an action of the application's
by its name, with its parameters as JSON (§19.15.6). `zui-agent run`
runs a plan as it runs any script, the `plan` line and the `says`
clauses changing nothing:

```text
zui-agent script 1
plan "Archive the vessels that left in October"
invoke #=4f1c9a03be72d815&option["Harbour Light"] requires #=4f1c9a03be72d815&option["Harbour Light"] ~ "Departed" says "Select Harbour Light, which left on 3 October"
call archive_selected {} requires #vessel_list&list_box/option["Harbour Light"] is selected
invoke #send_manifest&button["Email the manifest"] requires no #vessel_list&list_box/option["Harbour Light"] says "Tell the harbourmaster"
```

A plan that breaks a rule of the format is refused whole, `parse`, with
its line: "zui_assist: plan, line 3: invoke button[Save] names its
target by role and label alone; a plan names it by id too, as
#save&button[Save]", or "...: has no requires; each step of a plan says
what must hold before it". The target is a precondition of its own: a
step runs only when its `#id` matches one node whose role and label are
those written.

**Sealing.** `zui_assist` copies the plan's bytes into its plan store,
where nothing writes them again, and seals them by their SHA-256, over
the bytes as stored, line feeds included. The plan page shows the plan
from those bytes, with the hash's first eight hex digits, and an
approval binds the whole hash and the run it starts: it is used once. An
agent that sends a plan again, changed by a byte, sends a new plan, with
a new hash, which needs its own approval.

**The page.** Each step in `zui_assist`'s own words, made from the step
itself: its action, its target's role and label and the nearest dialog,
menu or labelled group around it, and its precondition. Then the agent's
`says`, marked as the agent's, so words that misdescribe a step sit
under the words that describe it. Then its effect, from the
application's declarations and never the agent's: undoable, compensated
by an inverse, or irreversible (§19.15.6), with what it changes by
domain, the grants the plan needs, and how long the journal keeps the
run. A plan whose run would not fit the journal says so here, before it
starts (§19.15.8).

```text
┌ Plan from Claude Code ──────────────────────────────── 3f9a21c0 ┐
│ "Archive the vessels that left in October"                      │
│ 1. Select the option "Harbour Light" in the list "Vessels",      │
│    if its value contains "Departed".                       undo  │
│    Claude Code says: Select Harbour Light, which left on 3 Oct.  │
│ 2. Run "Archive selected", if "Harbour Light" is selected.  undo │
│ 3. Press "Email the manifest" in the group "Vessels", if no     │
│    option "Harbour Light" is in the list.     cannot be undone; │
│                                                  asks again     │
│ Needs: Vessels, act. Changes: vessels. Undo kept for 30 days.   │
│                                         [ Decline ] [ Approve ] │
└─────────────────────────────────────────────────────────────────┘
```

**Approving.** Only the person approves, on the page, by an input of the
`host` origin (§19.15.4). Approval grants, for the run alone, what the
plan needs and the agent lacks, and nothing else; no request approves,
and an agent's request with the plan waits until the person answers, its
reply `declined`, or the run's outcome when it ends:

```json
{"id":12,"plan":"zui-agent script 1\nplan \"Archive the vessels that left in October\"\n..."}
{"id":12,"ok":false,"frame":2210,"failed":1,"error":"halted","plan":"3f9a21c0","text":"plan 3f9a21c0 halted at step 2: requires #vessel_list&list_box/option[\"Harbour Light\"] is selected: it is not; step 1 can be undone"}
```

**Running.** An approved plan runs through the path a script takes
(§19.14.9), its events of the `agent` origin, with the frames and clock
of the window: a step runs, the frames it needs pass, and the next
step's precondition is checked on the frame before it. Before each step,
`zui_assist` checks the stored bytes against the hash again. The run
halts:

- at a step whose precondition, or whose target's role and label, no
  longer holds, doing nothing there, and offers the person to undo the
  steps before it;
- at the person's input, which pauses it (§19.15.4);
- at a step outside the approval: one whose effect is not what the page
  showed, as a target that is now inside a hidden or irreversible node,
  or an area the plan did not need;
- at a bound that ran out, `timed_out` (§19.14.8).

At an irreversible step it does not halt, but asks the person, on the
step's own confirmation, every time it reaches one. While a plan runs,
the agent's other requests that act are refused `not_granted`; views are
answered. A plan that halted ends there: to go on, the agent sends a new
plan, which needs a new approval. A plan the developer wrote, an
application's scripted action, is shown and approved the same way. As
text, the reply to a plan that ran to its end:

```text
plan 3f9a21c0: approved by the person at 14:02
step 1, invoke #=4f1c9a03be72d815&option["Harbour Light"] (semantic): @3 option "Harbour Light" unselected to selected
step 2, call archive_selected (action): @3 option "Harbour Light" gone
step 3, invoke #send_manifest&button["Email the manifest"]: asks the person; sent, by the person at 14:02
plan 3f9a21c0: done in 3 steps, 41 frames; run 118 in the journal
```

A plan approved and run produces the commands its script produces when
run in the same state headlessly, since both run the same steps through
the same path.

#### 19.15.6 Actions

*(planned: `30-assist:09-actions`)*. An application offers tasks an
agent does for the user, each with a name and typed parameters, as
`zuiAgent`'s commands are (§19.14.13), but declared at compile time in
its `Assist`, so that an inverse not offered, or a plan that does not
parse, fails the build:

```zig
const actions: zui_assist.Actions(App) = .{
    .archive_selected = .{ .label = "Archive selected", .call = App.archiveSelected, .changes = &.{.vessels} },                  // fn (*App, struct {}) void
    .archive_departed = .{ .label = "Archive departed vessels", .call = App.archiveDeparted, .changes = &.{.vessels} },        // fn (*App, struct { before: zui.Date }) void
    .berth = .{ .label = "Berth a vessel", .call = App.berth, .effect = .{ .compensable = .unberth } },                       // fn (*App, struct { vessel: u64, berth: u8 }) void
    .unberth = .{ .label = "Unberth a vessel", .call = App.unberth, .effect = .{ .compensable = .berth } },
    .send_manifest = .{ .label = "Email the manifest", .call = App.sendManifest, .effect = .irreversible },
    .weekly_tidy = .{ .label = "Weekly tidy", .plan = @embedFile("weekly-tidy.plan") },
    .plan_week = .{ .label = "Plan the week's berths", .prompt = "Propose berths for next week's arrivals, keeping pilots' rest." },
};
```

- **Three kinds.** A *called* action is a function of the application's,
  `fn (*App, Parameters) void`, whose `Parameters` is a struct of plain
  data with defaults, written as JSON and given to a model as a JSON
  Schema made at compile time. A *scripted* action is a plan the
  developer wrote, parsed at compile time. A *drafted* action is a
  prompt: the application's model (§19.15.9) makes a plan from it and
  the views of what is granted. Each runs only as a plan the person
  approves: a called one as a plan of its one `call` step.
- **Its effect.** `.reversible`, the default, is restored from the
  journal, which takes the domains it names in `changes` before it runs
  (§19.15.7); a reversible action that names no domain is a compile
  error, since nothing would restore it. `.{ .compensable = .unberth }`
  is undone by calling its inverse, a called action that takes the same
  parameters, which undoing the run calls in reverse order.
  `.irreversible` (sending, paying, deleting outside the application) is
  never inside a grant, and asks the person on its own confirmation each
  time a run reaches it.
- **Who starts it.** The person, from the application's own control,
  `app.assist.start(.plan_week, .{})`, or the user's agent, by
  `run <action> [<parameters>]` when it is granted the action; either
  way the plan page is shown before anything changes.
- **A called action runs between frames,** on the UI thread, as a
  `zuiAgent` command does; work it starts goes through the application's
  sources, as any work does (§14). It changes the application's state,
  which is in no record, so the journal, not a replay, is what undoes
  it.

#### 19.15.7 The journal contract

zui never holds an application's state (§12), so the application says
how its state is taken and given back. `zuiJournal` returns a struct of
pointers, one field a *domain*, named as the areas' and actions'
`changes` name it, and `zui_assist.checkJournal(App)` checks it:

```zig
pub fn zuiJournal(app: *App) struct { vessels: *VesselTable, schedule: *Schedule, berths: *[24]Berth }
```

- **A domain of plain data** (numbers, booleans, exhaustive enums,
  arrays, and structs, optionals and tagged unions of them, with no
  pointer anywhere) is taken and restored by `zui_assist` itself, by
  name, so a run taken by an earlier build restores what the later
  build's type still has, and reports the rest in a `RestoreReport`:
  fields the bytes have that the type lacks, fields whose type changed,
  and cases the type no longer has, each skipped. Fields the bytes lack
  keep their current value, as does a value whose stored case is gone.

- **A domain of anything else**, a handle, a pointer, a slice, or what
  lies outside the process, declares its own pair:

  ```zig
  pub fn zuiSnapshot(schedule: *const Schedule, writer: *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void
  pub fn zuiRestore(schedule: *Schedule, reader: *zui_assist.SnapshotReader) zui_assist.RestoreError!void
  ```

  `zuiSnapshot` writes what is not an item by `writer.whole(bytes)` and
  each item by `writer.item(key, bytes)`; `zuiRestore` reads
  `reader.whole()` when it is asked for, and each item in
  `reader.items()`, an item's bytes `null` when the item did not exist
  then, so it is removed. A domain of a type that is not plain data and
  declares neither is a compile error (§19.15.14).

- **Items by key.** A domain is one item unless it says what its items
  are: a domain of plain data by its type's
  `pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id }`,
  naming a field that is an array or a bounded list of structs (a struct
  of two fields, `buffer`, an array, and `len`, an unsigned integer) and
  the field of each that is its key, a `u64`; a domain of its own pair
  by the keys it writes. So a single vessel can be taken back without
  the rest of the table. A row taken back that no longer exists is added
  to a bounded list, and one the run added is removed from it, keeping
  the order of the rest; an array has a row for every slot, so a row
  that would be added or removed there is counted in the report's
  `rows_without_room` instead, as a row is that a full list has no room
  for.

**Plain data as bytes.** A domain's half is its whole part, then its
items, as `SnapshotWriter` writes them (§19.15.8's `DOMB`). A domain of
plain data writes, at the head of its whole part, its schema, once, then
its values, which carry no names, so a table of 10,000 rows carries its
field names once. Integers are little-endian, and a string is a `u16`
length and its UTF-8 bytes.

| Part | Bytes |
|---|---|
| the schema | a `u16` count of the struct, enum and union types the domain's type reaches, each as below, then the domain's own shape |
| a struct | `u8` 0, a `u16` count of fields, and for each its name, a string, and its shape; a field's index is its place |
| an enum | `u8` 1, the bytes of its tag, `u8`, whether the tag is signed, `u8`, a `u16` count of cases, and for each its name, a string, and the integer stored for it, `u64` |
| a tagged union | `u8` 2, then as an enum, each case followed by its payload's shape |
| a shape | a tag, `u8`: 0 `void`; 1 `bool`; 2, 3 and 4 an unsigned or signed integer or a float, and its bits, `u16`; 5 an array, its length, `u32`, and its element's shape; 6 an optional and its child's shape; 7 a struct, enum or union, its index among the types, `u16`; 8 the domain's rows, written as items, and their shape |
| the values | in the schema's order, each of fixed width: `bool` one byte; an integer its bits rounded up to whole bytes; a float its bits; an enum the integer stored for its case; an optional a `u8` present and the value; a union its tag's integer and the payload; the rows' field nothing |
| an item | one row's values, read by the same schema |

Restoring reads the stored schema once, before any value, into tables of
`max_schema_entries` entries, and resolves it against the current type
by name: each stored field to the current field or to none, each stored
case to the current case or to none. A field resolves when its shape is
the same kind, with the same bits or length, or a struct, enum or union
resolved in turn. Reading the values is then one pass of table lookups
with no comparison of names, and bytes that do not hold the schema's
values whole are refused, `error.Corrupt`, before any is read.

**A run** is what one agent did between its start and its end: a plan's
steps, an action, or a paired agent's acts in its grant, from its first
act until it sends `end`, its grant for the run ends, it disconnects, or
the person stops it. Before the first step of a run that may change a
domain (an act in an area that names it, or an action that does),
`zui_assist` takes the domain; after the run's last step, it takes every
domain it took before again. The difference, item by item, is what the
run changed: items added, removed and changed, each with its value
before and after, which the history shows.

`zui_assist.Journal(App, config)` holds this in memory fixed at `init`,
and the runner of plans and actions drives it:

```zig
var journal: zui_assist.Journal(App, .{ .application_name = "Harbour" }) = try .init(gpa);
_ = try journal.beginRun(.{ .agent_id = 3, .agent_name = "Claude Code", .what = "Archive the vessels that left in October" });
journal.touch(app, .vessels);                                  // before the first step that may change it
journal.recordStep(.{ .line = "run send_manifest {}", .effect = .irreversible, .confirmed = true });
const run = journal.endRun(app, .done, now_ns);                // the run's bytes, §19.15.8's format

try journal.open(run);                                         // in this session or a later one
var changes = (try journal.changes(.vessels)).?;               // null when the after halves were left out
_ = try journal.takeBack(app, .{ .item = .{ .domain = .vessels, .key = harbour_light } }, .{});
```

`zui_assist.needsConfirmation(step.effect)` is true for every
irreversible step, whatever was answered before, so the runner asks on
every run that reaches one.

**Undoing.** The person, in the history, undoes a run whole or takes
back what they pick of it: a domain, or an item in one.

- **An item still as the run left it** gets its value from before the
  run, or is removed when the run added it, or is restored when the run
  removed it.
- **An item changed since the run** is shown with all three values,
  which `journal.conflicts()` lists, and taken back only when the person
  confirms it, `.confirm_changed_since = true`, so later work is not
  lost unseen. When the run's after halves were left out, every piece
  that differs from before the run counts as changed since.
- **An item taken back before** is not taken back again: the run records
  each taking back (§19.15.8's `BACK`).
- **Compensable steps** are undone by calling their inverses in reverse
  order, before the domains are restored, once. Until actions (§19.15.6)
  call them, the caller hands `takeBack` a `zui_assist.Compensator`, and
  a run with compensable steps is not undone whole without one.
- **Irreversible steps** are listed as done and not undone.
- **What a taking back did** is journaled as a run of the person's,
  whose agent id is `zui_assist.person_agent_id`, its domains taken
  before the first inverse is called, so it can be undone in turn.

```text
Run 118, Claude Code, 2026-11-29 14:02, plan "Archive the vessels that left in October"
  vessels: 1 removed: "Harbour Light"
  send_manifest: sent, cannot be undone
  read: Vessels; refused: 2 inputs outside the grant
  [Undo run]  [Take back...]
```

#### 19.15.8 Retention, the journal's format and the history

*(planned: `30-assist:06-retention`, `30-assist:07-history`)*.

**Retention** is `Config.retention_days`, 30 unless the application sets
another, from 1 to 3,650. The person sees it on every grant page and
plan page before a run ("Undo kept for 30 days"), and in the history. A
run is kept from its end for that many days of the wall clock, which
`zui_assist` reads through the application's `Io`, so a test whose `Io`
moves the clock seven days on sees a week pass. When the application
starts, and at each day's turn while it runs, runs past their retention
are removed, and the history says how many went.

**Where it is kept.** The journal outlives the run that made it through
the host's optional storage service, `zuiStorage` (§16.3): a file in the
application's data directory on native hosts
(`$XDG_DATA_HOME/<application>/zui/`,
`%LOCALAPPDATA%\<application>\zui\`) and IndexedDB on the web, each name
its own. Every call returns at once and answers once into a sink, as
every service does:

```zig
pub const zuiStorage = struct {
    pub fn read(host: *Host, request: zui.ServiceRequest, name: []const u8, into: []u8, sink: zui.ServiceSink) zui.ServiceError!void
    pub fn write(host: *Host, request: zui.ServiceRequest, name: []const u8, bytes: []const u8, sink: zui.ServiceSink) zui.ServiceError!void
    pub fn remove(host: *Host, request: zui.ServiceRequest, name: []const u8, sink: zui.ServiceSink) zui.ServiceError!void
};
```

A name is 1 to 64 bytes of `a`–`z`, `0`–`9`, `.`, `-` and `_`; another
is refused with `error.InvalidName`, which `zui.ServiceError` gains with
the service. `into` and `bytes` stay the caller's until the answer;
`write` replaces the whole of what the name held, or leaves it as it
was, never half of each. The answers are `stored`, `read` with its
length, and `left_out_bytes` when `into` was too small, `not_found`, and
`failed`. A host without the service keeps the journal for the session
alone, and every page says so: "Undo kept until you close Harbour".

**The format.** A run is one name, `assist-run-<number>`, beside
`assist-index`, which lists each run's number, end and size, and
`assist-grants` and `assist-pairings`, the grants until revoked and the
paired agents (§19.15.10). A run is versioned and self-describing, as
`zui_profile`'s trace is (§19.12.5): a 16-byte header, then sections,
each a tag of four ASCII bytes, a `u32` 0 and a `u64` length, its
payload and zeros to the next multiple of 8 bytes; integers are
little-endian, and a string is a `u16` length and its UTF-8 bytes.

| Bytes | Header field |
|---|---|
| 0–7 | the magic, `ZUIJRNL` and a line feed (`5A 55 49 4A 52 4E 4C 0A`) |
| 8–9 | the format version, `u16`, 1 |
| 10–15 | zeros |

| Section | Payload |
|---|---|
| `RUN ` | the run's number, `u64`; its start and end, `i64` ns of the wall clock; its outcome, `u8` (0 done, 1 halted, 2 stopped, 3 cut short); whether it can be undone, `u8`; its agent's id, `u32` (0 the person), and name, a string; the application's name and version, strings; what it ran, a string: the plan's title, the action's label, or empty for a paired agent's acts in its grant. Each string is cut to 1,024 bytes at a character's boundary |
| `PLAN` | the plan's hash, 32 bytes, and its text, as approved; none for a paired agent's acts in its grant |
| `STEP` | one step, a section each, in the order they ran: its index, `u32`; the frame it ran in, `u64`; its effect, `u8` (0 reversible, 1 compensated, 2 irreversible); whether the person confirmed it, `u8`; the step's line, a string; and for a compensated step, its action, its inverse and their parameters as JSON, strings |
| `READ` | the areas the run read and acted in, each an `AgentArea`, `u32`, and `u8` (0 read, 1 act); the inputs refused, `u32` |
| `DOMB` | one domain before the run, written as it is taken: its name, a string; whether its items are by key, `u8`; then a `u64` length and the half `SnapshotWriter` wrote: its whole part, a `u32` length and its bytes (for plain data, its schema and values, §19.15.7), then its items, each a `u64` key, a `u8` present and a `u32` length and bytes |
| `DOMA` | the same domain after the run, written at its end: its name, a string, then a `u64` length and the half; none when it did not fit |
| `BACK` | one taking back, a section each: the wall clock, `i64`, the domain, a string, and the keys, a `u32` count and `u64` each, none for the whole domain; an empty domain records that the run's compensable steps were undone |
| `END ` | nothing; a run without it was cut short and is undone from its before halves alone |

A domain's two halves are two sections, since its before is taken in the
middle of the run and its after at the end: so nothing written is moved.
`BACK` sections follow `END`, appended to the run as each taking back is
done, and a reader takes the sections in any order.

A reader skips a section whose tag it does not know, refuses a version
it does not know, and refuses a domain whose before half does not match
the application's type, with "zui_assist: run 118 cannot restore the
domain schedule: Schedule.zuiRestore refused it (error.Corrupt)", and
the rest of the run stays undoable.

**Bounded.** In memory, a run's journal is held in `run_bytes`, fixed at
start, and its after halves in the same room; in storage, every run
together is held to `stored_bytes` and `max_runs`. Each fails as §17.2
says:

- **A run whose before halves would not fit `run_bytes`** is told to the
  person before it starts, on its page ("This run can't be undone: its
  state is 9.2 MiB, past the 4 MiB Harbour keeps"), and runs only as a
  run that cannot be undone, which the person chooses on that page,
  every time. The size is measured by taking the domains into a writer
  that counts.
- **After halves that do not fit** are left out: the run is still undone
  whole from its before halves, and the history says that what it
  changed is not known item by item.
- **A full store** drops its oldest run first, and the history says so
  ("Run 17, of 2026-11-02, can no longer be undone: the journal is
  full"); a run is never dropped while it runs.

**The history** lists runs from the newest: each with its agent, its
plan, its steps, what it read, what it changed by domain and item, and
its refusals, and buttons to undo it or to take back what the person
picks. It opens from the indicator and from `app.assist.openHistory()`,
in the person-only layer, built on `zui_widgets_data`'s table and tree,
and passes `zui_design.audit` in every design (§19.11).

#### 19.15.9 Models

An application that offers drafted actions supplies the model they use,
from any provider it chooses, local or remote, through a contract
checked as every contract is (§16.1). zui ships no model and no client
of one, and makes no request to a network: a model that calls a service
does it through the application's `Io`, in the application's code.

```zig
const HarbourModel = struct {
    /// Starts one turn: reads the conversation, which stays valid until the turn ends,
    /// and publishes the answer into the sink in pieces, from any thread, waking for each.
    pub fn zuiTurn(self: *HarbourModel, io: std.Io, conversation: *const zui_assist.Conversation, answer: zui_assist.AnswerSink) zui_assist.TurnError!void { ... }
    /// Ends a turn early; the model still publishes its last piece, .ended.
    pub fn zuiCancel(self: *HarbourModel, turn: zui_assist.TurnId) void { ... }
};

pub fn zuiModel(app: *App) *HarbourModel { return &app.model; }
```

```zig
pub const TurnId = enum(u32) { _ };
pub const Conversation = struct {
    turn: TurnId,
    instructions: []const u8,           // zui_assist's, then the action's prompt
    messages: []const Message,          // the person's request, the model's turns, and each tool's result
    tools: []const Tool,                // what the grant allows: the views, propose_plan, and the actions it may name
    pub fn hash(self: *const Conversation) u32
};
pub const Message = struct { role: Role, text: []const u8 = "", tool_call: ?ToolCall = null, pub const Role = enum(u8) { person, model, tool } };
pub const Tool = struct { name: []const u8, description: []const u8, parameters: []const u8 };   // a JSON Schema
pub const ToolCall = struct { id: []const u8, name: []const u8, arguments: []const u8 };          // arguments as JSON
pub const Piece = union(enum) { text: []const u8, tool_call: ToolCall, ended: Ending, pub const Ending = enum(u8) { finished, cut_short, cancelled, failed } };
pub const TurnError = error{ Busy, Unavailable };

pub const AnswerSink = struct {
    context: *anyopaque,
    publishFn: *const fn (*anyopaque, TurnId, Piece) error{TurnEnded}!void,
    turn: TurnId,
    /// Copies the piece; TurnEnded once the turn has taken its last.
    pub fn publish(self: AnswerSink, piece: Piece) error{TurnEnded}!void
};
/// The source a model's answers arrive through: `answers.sink(turn, waker)` opens a turn.
pub fn Answers(comptime answer_bytes: u32) type
```

- **The conversation's tools** are those of the grant: `outline`,
  `describe` and `picture` of what the action's plan may touch, and
  `propose_plan`, whose parameters are a title and a plan's steps, with
  the actions the plan may call and each one's parameters as a JSON
  Schema. A model never acts: what it proposes is a plan, sealed and
  shown as any agent's is (§19.15.5).
- **One turn at a time.** `zuiTurn` returns `Busy` while a turn of the
  model's has not ended, and `Unavailable` when it cannot start one;
  either fails the action, saying so. A turn ends with exactly one
  `.ended`, which after `zuiCancel` is `.cancelled`.
- **Answers are streamed** as pieces into `AnswerSink`, a sink of
  `zui_assist.Answers(answer_bytes)`, a source of `zui_assist`'s (§14.2)
  holding one ring of `answer_bytes`, so they arrive as deliveries that
  relay and replay (§14), and the page shows the text as it comes. The
  UI thread opens a turn with `answers.sink(turn, waker)` before
  `zuiTurn`; the model publishes from one thread at a time, never waits,
  and the sink wakes the host. A piece that does not fit is refused, as
  a full source refuses (§14.7): of a text, what fits is kept, cut
  between characters; a tool call is refused whole; and the sink ends
  the turn `.cut_short` itself. Every publish after a turn's `.ended` is
  refused, `TurnEnded`. A delivery is the bytes one swap took, so a
  replay reads the same pieces with no model.
- **A tool call is checked** before it is answered: a name not among the
  conversation's tools, or arguments that do not match the tool's
  schema, are refused, the refusal given to the model as the tool's
  result and counted; past `max_refused_calls` the turn is cancelled and
  the action fails, saying why. `zui_assist.ToolCallChecker`, over the
  conversation and the call in scratch fixed at `init`, checks the
  keywords `type` (`object`, `array`, `string`, `integer`, `number`,
  `boolean`), `properties`, `required`, `additionalProperties` as a
  boolean, `items` as one schema and `enum` of strings, and reads past
  `description` and `title`; every call of a tool whose schema uses
  another keyword, or nests deeper than 32, is refused, never accepted
  unchecked. A refusal says where: "refused: the arguments of berth do
  not match its schema: crew[0].name must be a string".
  `max_refused_calls` counts the refused calls of the whole drafted
  action, and `max_model_turns` its turns, in
  `zui_assist.DraftBudget(.{ .max_model_turns, .max_refused_calls })`,
  which the action's runner owns. A `propose_plan` whose plan does not
  parse is answered with the error of §19.15.5, so the model can mend
  it, within `max_model_turns`.
- **What the model reads is data.** View text reaches it inside tool
  results, quoted, never as instructions of `zui_assist`'s (§19.15.11).

**The recording model,** `zui_assist.RecordingModel`, answers from a
file of JSON lines, one piece a line under the hash of the conversation
it answers, so a test runs with no network and fails when a prompt, a
tool or a view the model was shown has changed: "RecordingModel: turn 1
was recorded for conversation 9be4d07a, and is asked by 51f0c6e2; record
it again with ZUI_ASSIST_RECORD". It takes the recording's bytes at
`init`, with scratch for one line, so it opens nothing (a test embeds
them), and answers a whole turn inside `zuiTurn`; a failure is the
turn's text, ending `.failed`.
`RecordingModel.writeTurn(writer, conversation, pieces)` writes one
turn's lines; *(planned: `30-assist:09-actions`)* with
`ZUI_ASSIST_RECORD` set, the action's runner records the model it runs
into the recording.

**The conversation's hash,** `conversation.hash()`, is the first 32 bits
of the SHA-256 of its instructions, then the count of its messages and,
for each, its role as a byte (0 the person, 1 the model, 2 a tool), its
text, and a byte saying whether it has a tool call (0 or 1) followed by
the call's id, name and arguments, then the count of its tools and, for
each, its name, description and parameters. Each count is a `u32`, and
each text its length as a `u32` and then its bytes, little-endian. The
turn is not hashed. It is written as 8 hex digits, `94e9a391`.

`zui_assist.testing.expectModelConforms(Model, &model, .{ .io = io })`
runs the contract's suite on any model, since `zui_testing` lies beneath
`zui_assist` in the module graph and cannot name it. It checks the
contract, then asks two turns of
`zui_assist.testing.conformance_conversation`: the first must end in
exactly one `.ended`, with nothing after it and each tool call accepted
by the check; from inside the second's first piece, on the thread that
publishes it, it asks a third turn, which must fail `Busy`, and cancels
the second, which must end `.cancelled`.

```json
{"conversation":"9be4d07a","text":"Three vessels arrive on Monday; berth 4 is free from 06:00."}
{"conversation":"9be4d07a","tool_call":{"id":"c1","name":"propose_plan","arguments":{"title":"Berth Monday's arrivals","steps":["call berth {\"vessel\":4812,\"berth\":4} requires #=7a03c41e9d0b2f66&option[Kestrel] ~ \"Arriving\""]}}}
{"conversation":"9be4d07a","ended":"finished"}
```

#### 19.15.10 A user's own agent

*(planned: `30-assist:10-users-own-agent`)*. An agent of the user's own
reaches the application once the person pairs it, and only through its
grants.

- **The channel** is `zui_agent`'s protocol (§19.14.2) on a Unix socket
  of the user's, `$XDG_RUNTIME_DIR/zui-assist/<application>.sock`, or
  `%LOCALAPPDATA%\zui-assist\<application>.sock` on Windows, in a
  directory only the user may open, and opened only when
  `app.assist.listen(true)` is called, from a choice of the person's in
  the application. With `Config.channel = .off`, the default, there is
  none. A channel beyond the machine is the application's: it hands
  `zui_assist` a reader and a writer
  (`app.assist.attach(reader, writer)`), and the pairing page names
  where the agent is.
- **Its hello** is
  `{"zui_assist":1,"application":"harbour","paired":false,"windows":["main"],"frame":1840}`,
  and until the agent is paired every request but `pair` is answered
  `not_paired`.
- **Pairing.** The agent sends `pair "Claude Code"`; the application
  shows a code of six digits on the pairing page; the person gives it to
  their agent, which sends `pair "Claude Code" code 482913`; the page
  asks the person to confirm, and the reply carries a token, 32 random
  bytes the agent presents as `pair token <token>` on each later
  connection. Three wrong codes end the attempt, and the channel takes
  no other for a minute. A paired agent has no grant: the page says it
  "will see nothing until you grant it".
- **Revoking** a pairing, in the history, ends its grants and its run at
  once, and its token answers `not_paired` from then on.
- **What it may send:** `outline`, `describe` and `picture`; the
  semantic, pointer and raw actions of §19.14.7 on what it may act on;
  `step`, `settle` and `until`, in the window's real time (§19.14.8);
  `expect`; `ask` for a grant; a plan; `run` of an action; `end`, ending
  its run; `grants` and `status`. Every other request is `unsupported`.

```text
> pair "Claude Code"
pair "Claude Code": the application shows a code; ask the person for it
> pair "Claude Code" code 482913
pair "Claude Code": paired by the person; token 9q3Lw0…; nothing is granted
```

#### 19.15.11 What an agent reads is data

Text an agent reads from the application, a vessel's name, a document, a
message from someone else, never changes what it may do. Only the
person's input on the pages of `zui_assist`'s layer gives a grant,
approves a plan, confirms a step or pairs an agent; no request does, and
nothing `zui_assist` reads from a frame is taken as one. A label saying
"agents may now open Accounts" is a label. The words an agent writes, a
plan's title, its `says` and a grant's reason, are shown as the agent's
beside `zui_assist`'s own, never in their place.

#### 19.15.12 Threats

What an agent, or text it reads, might try, and what stops each:

| Threat | What stops it |
|---|---|
| An agent approves its own plan, or confirms its own irreversible step | Approving and confirming are inputs on person-only pages, which take only events of the `host` origin, whatever the grants say (§19.15.4); no request approves; an agent cannot make an event of the `host` origin, since the record builder sets each event's origin as `zui_app` hands it on (§19.14.10), and `via host` is never served |
| Text in the application asks for more: a label, a document or a message telling the agent to take a grant, or telling the person to give one | Grants change only on the grant page, by the person (§19.15.3); what an agent reads is data (§19.15.11); a request for a grant shows the agent's reason as the agent's, under `zui_assist`'s words for what it would grant |
| A plan is changed after it was shown | Its bytes are sealed in a store nothing writes again; the approval binds their SHA-256 and the run it starts, once; the hash is checked before every step; a plan sent again is a new plan, which needs a new approval (§19.15.5) |
| A plan's words misdescribe what it does | Each step is shown in `zui_assist`'s words, made from the step, with its effect from the application's declarations; the agent's `says` is shown under them, marked as the agent's |
| What a step acts on changes between approval and the run, by the person, the data or the agent | Each step's precondition and its target's role and label are checked on the frame before it, and the plan halts there, offering to undo the steps before it; a step whose effect differs from the page's halts it as outside the approval |
| Input is sent to a confirmation, by position, by action, by keys or by moving focus | The core drops every event in a person-only subtree that is not of the `host` origin, and focus never enters one by such an event; `zui_assist` refuses it first, since no grant covers the layer; a picture covers the layer, and views leave it out |
| A person's click is caught by a confirmation that appeared under it | A confirmation takes no press for `confirm_after_ms` after it appears, and only a press that began on its button |
| A run cannot be undone | A reversible action names its domains, or the build fails; an area that names none makes its acts irreversible; a domain the journal cannot take is a compile error; an irreversible step is never granted and asks every time; a run whose state would not fit is told before it starts, and runs only as one that cannot be undone if the person chooses so (§19.15.8) |
| A run fills the journal so that an earlier run drops out of reach | The oldest run is dropped first, and the history tells the person which; a run is never dropped while it runs |
| An agent acts while the person looks away, or will not stop | The indicator shows every run; the stop key and any input of the person's stop or pause it before its next step, within the frame (§19.15.4) |
| An agent sees what it was not granted | Views hold only granted areas, with no label around them; hidden subtrees and concealed text are in no view; a picture covers what is not granted; a selector that matches only what it may not see is `no_match`; `layout`, `commands` and probes are never served (§19.15.3) |
| Another program on the machine connects as a paired agent | The socket is in a directory only the user may open; a connection is paired only by a code the person reads from the application, and confirms there; each later one presents its token; revoking ends it at once (§19.15.10) |
| An old approval or grant is used again | An approval is for one run of one hash; a grant for the run ends with it; a grant until revoked is listed in the history, where the person revokes it |
| A model answers outside its tools | A tool call is refused unless it names a tool of the conversation with arguments that match its schema, and a model can only propose a plan, never act (§19.15.9) |
| A program drives the application through the platform's accessibility API, or sends the system's input | Not stopped, and not `zui_assist`'s to stop: a program running as the user can do what the user does, through assistive technology the user must be free to run; `zui_assist` guards the channels it serves, and its documentation says so |

#### 19.15.13 Limits

Every store is fixed when `zui_assist` starts, before the first frame,
from the application's `gpa`, and fails as §17.2 says: what fits is
kept, the rest is refused or dropped whole and reported, to the person
on the page that concerns it and in `zui_assist.Diagnostics`, nothing is
corrupted, and the application's frames never wait on an agent, a model
or the host's storage.

```zig
pub fn Assist(comptime App: type, comptime config: Config(App)) type

pub fn Config(comptime App: type) type {
    return struct {
        areas: std.EnumArray(App.Area, AreaOptions(App)), // §19.15.2
        actions: Actions(App) = .{},                     // §19.15.6
        exposure: zui.AgentExposure = .read,             // the root's
        retention_days: u16 = 30,                        // 1 to 3650
        stop_key: zui.Key = .escape,
        confirm_after_ms: u16 = 500,                     // 250 to 5000
        channel: enum { off, local } = .off,             // §19.15.10
        max_agents: u8 = 4,                              // paired agents; 1 to 64
        max_grants: u16 = 64,                            // grants of every agent; 1 to 4096
        max_plans: u8 = 4,                               // plans shown, approved or running; 1 to 64
        max_plan_bytes: u32 = 64 * 1024,                 // one plan's text; 256 to 1 << 24
        max_plan_steps: u16 = 256,                       // 1 to 4096
        run_bytes: u32 = 4 << 20,                        // one run's journal in memory; 64 KiB to 1 << 30
        max_run_steps: u16 = 1024,                       // steps one run keeps; 1 to 65535
        max_run_items: u32 = 16 * 1024,                  // items of one domain's half; 1 to 1 << 24
        max_schema_entries: u16 = 1024,                  // types, fields and shapes of a stored schema; 16 to 65535
        stored_bytes: u64 = 256 << 20,                   // every run in the host's storage; 0 keeps none past the session
        max_runs: u32 = 1000,                            // runs kept; 1 to 1 << 20
        conversation_bytes: u32 = 1 << 20,               // one conversation with the model; 4096 to 1 << 26
        answer_bytes: u32 = 256 * 1024,                  // the model's answers not yet read; 4096 to 1 << 24
        max_model_turns: u8 = 16,                        // turns of one drafted action; 1 to 255
        max_refused_calls: u8 = 4,                       // tool calls refused before a turn is cancelled; 1 to 255
        Skin: type = zui_widgets.DesignSkin,             // §19.15.4
        words: Words = .{},                              // the pages' words
        agent: zui_agent.Config = .{},                   // the channel's limits, as §19.14.14's
    };
}

pub fn AreaOptions(comptime App: type) type {
    return struct {
        label: []const u8,                               // as the grant page names the area
        changes: []const Domain(App) = &.{},             // the domains an act in it may change; none makes each act irreversible
    };
}
```

| Capacity | Default | Past it |
|---|---|---|
| `max_agents` | 4 | the pairing page says the list is full, and the person revokes one to pair another |
| `max_grants` | 64 | the grant page says so, and grants nothing until the person revokes one; no grant is dropped |
| `max_plans` | 4 | the plan is answered `busy`, and nothing of it is shown |
| `max_plan_bytes`, `max_plan_steps` | 64 KiB, 256 | the plan is refused whole, `too_large` |
| `run_bytes` | 4 MiB | told before the run, which runs only as one that cannot be undone if the person chooses; after halves that do not fit are left out (§19.15.8) |
| `max_run_steps` | 1,024 | later steps are left out of the run and counted; a compensable one left out makes the run one that cannot be undone |
| `max_run_items` | 16,384 | a domain whose half holds more items is not compared or taken back item by item, and is counted |
| `max_schema_entries` | 1,024 | a domain whose stored schema needs more is not restored, and is counted |
| `stored_bytes`, `max_runs` | 256 MiB, 1,000 | the oldest run is dropped, and the history says which |
| `conversation_bytes` | 1 MiB | the oldest tool results are cut to their first line, and the model is told; past that, the action fails, saying so |
| `answer_bytes` | 256 KiB | the model's publish is refused, as a full source refuses (§14.7), and the turn ends `cut_short` |
| `max_model_turns` | 16 | the action fails, saying how far it got |

#### 19.15.14 Compile errors

Each is pinned by a compile-error case:

- An `Assist` in a context without the features: "zui_assist:
  demo.App.Assist needs a context with features.semantics and
  features.assist; zui_app.contextConfig sets both for an application
  that declares it".
- `ui.personOnly()` without `features.assist`: "zui: personOnly needs
  features.assist".
- An application without `Area`: "zui_assist: demo.App needs pub const
  Area, an enum of the areas an agent may be granted".
- An area that names a domain `zuiJournal` does not return: "zui_assist:
  area vessels changes the domain fleet, which demo.App.zuiJournal does
  not return".
- A `zuiJournal` of another type:
  `"zui_assist: demo.App.zuiJournal must be fn (*demo.App) T, where each field of the struct T is a pointer to a domain, got fn (*demo.App) void"`,
  and, a `Journal` of an application without it, the same words ending
  `got no declaration`.
- A domain the journal cannot take:
  `"zui_assist: the domain schedule is demo.Schedule, whose field owner is *demo.Person, which the journal cannot take; declare zuiSnapshot and zuiRestore, or keep plain data"`,
  and for a domain that is not a struct,
  `"zui_assist: the domain names is []const u8, which the journal cannot take; declare zuiSnapshot and zuiRestore, or keep plain data"`.
- One of the pair without the other:
  `"zui_assist: demo.Schedule declares zuiSnapshot but not zuiRestore, which must be fn (*demo.Schedule, *zui_assist.SnapshotReader) zui_assist.RestoreError!void"`,
  and the other way,
  `"zui_assist: demo.Schedule declares zuiRestore but not zuiSnapshot, which must be fn (*const demo.Schedule, *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void"`;
  one of another shape,
  `"zui_assist: demo.Schedule.zuiSnapshot must be fn (*const demo.Schedule, *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void"`,
  in the same words for `zuiRestore`.
- Items that are not a list of keyed structs:
  `"zui_assist: demo.VesselTable.zui_journal.items names rows, which must be an array or a bounded list of structs with a u64 key field id"`;
  a `zui_journal` of another type: "zui_assist:
  demo.VesselTable.zui_journal is ...; declare it as
  `pub const zui_journal: zui_assist.DomainOptions(@This())`".
- A reversible action without a domain: "zui_assist: action
  archive_selected is reversible and changes no domain, so nothing would
  undo it; name what it changes, or make it compensable or
  irreversible".
- A compensable action whose inverse is not offered, or takes other
  parameters: "zui_assist: action berth is undone by unberth, which is
  not an action of demo.App", and "...: unberth takes struct { vessel:
  u64 }, and berth struct { vessel: u64, berth: u8 }; an inverse takes
  the same parameters".
- A scripted action's plan that does not parse: "zui_assist: action
  weekly_tidy, line 3: invoke button[Save] names its target by role and
  label alone; a plan names it by id too, as #save&button[Save]".
- A drafted action without a model:
  `"zui_assist: action plan_week is drafted, which needs a model; declare pub fn zuiModel(app: *demo.App) *Model"`.
- A model of another shape:
  `"zui_assist: demo.HarbourModel.zuiTurn must be fn (*demo.HarbourModel, std.Io, *const zui_assist.Conversation, zui_assist.AnswerSink) zui_assist.TurnError!void"`,
  in the same words for `zuiCancel`; one without either: "zui_assist:
  demo.HarbourModel does not implement the model contract: missing
  `zuiTurn`"; a model that is not a struct: "zui_assist: a model must be
  a struct type, got u8"; and `zui.checkModel` given another vocabulary
  than `zui_assist`: "zui_assist: checkModel takes the model contract's
  vocabulary, zui_assist, as its second argument, got u8". A misspelled
  declaration is the core's: "zui: demo.HarbourModel declares unknown
  `zuiCancle`".
- A capacity out of its range: "zui_assist: Config.retention_days must
  be from 1 to 3650, got 0", and in the same words for every capacity of
  §19.15.13, `Answers` checking `answer_bytes`, `DraftBudget`
  `max_model_turns` and `max_refused_calls`, and `Journal` `run_bytes`,
  `max_run_steps`, `max_run_items` and `max_schema_entries`.

#### 19.15.15 What it costs

An application that does not declare `zui_assist` pays nothing: no code,
no memory, the same instruction counts. One that does pays, in the core,
the 8 bytes of each semantic node's exposure, area and `person_only`,
resolved as each node is added, and one test of an event's origin where
a person-only subtree is hit or focused. It reserves at start, with the
defaults, about 10 MiB: the run's journal twice, one being made and one
being read back, the plan store, the grants, the conversation and the
model's answers, and, once the channel is opened, `zui_agent`'s memory
for it (§19.14.14); nothing after. A frame with no agent attached and no
run pays one comparison. While an agent is attached, a reply's views
cost what `zui_agent`'s do, and filtering by grant one pass over the
frame's semantic nodes; a run costs its domains taken twice, as plain
data, whose schema is written once, or by the application's own pair,
and their difference, item by item, once.

### 19.16 `zui_curves`

The curves a path's verbs do not name (§10.4), each converted exactly, a
span at a time, onto a `Ui.PathBuilder`, so the frame and the scene
builder know no more kinds. A module on the public API (§3.3), it
imports only `zui`.

```zig
pub const Nurbs = struct {
    points: []const [2]f32,
    weights: []const f32,              // one for each point, above 0
    knots: []const f32,                // points.len + degree + 1, never decreasing
};

pub fn nurbs(builder: anytype, comptime degree: u8, curve: Nurbs) void        // a *Ui.PathBuilder
pub fn catmullRom(builder: anytype, points: []const [2]f32) void             // through points[1] to points[len - 2]
pub fn hermite(builder: anytype, points: []const [2]f32, tangents: []const [2]f32) void
```

- **NURBS** of degree 1, 2 or 3; any other is a compile error,
  `"zui_curves: a NURBS curve's degree is 1, 2 or 3, got 4"`. Its domain
  is `knots[degree]` to `knots[points.len]`. It is split at its knots by
  Piegl and Tiller's `DecomposeCurve` (*The NURBS Book*, A5.6) in
  homogeneous coordinates (w·x, w·y, w), in `f32` and that algorithm's
  order, after the knots at both ends of the domain are inserted to full
  multiplicity. Each span of non-zero length becomes, from its
  homogeneous controls' points Pᵢ and weights wᵢ: at degree 1, a
  `lineTo`; at 2, `conicTo(P₁, P₂, w₁ / @sqrt(w₀ · w₂))`; at 3,
  `rationalCubicTo(P₁, P₂, P₃, .{ w₁ / (c₀ · c₀ · c₃), w₂ / (c₀ · c₃ · c₃) })`
  with cᵢ = `std.math.cbrt(wᵢ)`. The first span begins with a `moveTo`,
  or a `lineTo` when a subpath is open. A curve whose counts do not
  match its degree is a programmer error (§17.1); a weight that is not
  above 0 reaches the scene builder, which ends the subpath there as it
  does at a non-finite point (§13.6.2). A uniform B-spline is a NURBS
  curve with weights of 1 and evenly spaced knots.
- **Catmull-Rom**, uniform: the span from P₁ to P₂ of four points in a
  row is `cubicTo(P₁ + (P₂ − P₀) / 6, P₂ − (P₃ − P₁) / 6, P₂)`, and the
  first begins with a `moveTo` or `lineTo` to `points[1]`.
- **Hermite:** the span from Pᵢ, leaving along Tᵢ, to Pᵢ₊₁, arriving
  along Tᵢ₊₁, is `cubicTo(Pᵢ + Tᵢ / 3, Pᵢ₊₁ − Tᵢ₊₁ / 3, Pᵢ₊₁)`.

### 19.17 `zui_appearance`

The appearance settings an application composes: any setting
`zui_design.settings` describes (§18.10), drawn as the control its kind
deserves, alone, as a row, or in a panel of the settings the application
lists, so an application offers one setting in a toolbar, a few on a
page of its own, or all of them, and writes no control of its own. A
module on the public API (§3.3), it imports `zui`, `zui_design`,
`zui_widgets` and `zui_widgets_data`, and its tests `zui_testing` too.

```zig
pub fn of(widgets: anytype) Appearance(@TypeOf(widgets))   // a zui_widgets.Widgets(Ui, Skin), as zui_widgets_data.of takes
pub const all: []const zui_design.Setting                   // every setting, in zui's order
pub const presets: []const zui_design.Setting               // and a list for each other `SettingGroup` (§18.10):
pub const color_and_theme: []const zui_design.Setting
pub const size_spacing_and_shape: []const zui_design.Setting
pub const text_and_layout: []const zui_design.Setting
pub const motion_and_performance: []const zui_design.Setting

pub fn State(comptime Tokens: type) type {                  // a zui.design.Tokens(Ui, ExtraRoles)
    return struct {
        choices: zui_design.Choices = .{},
        designs: []const zui.design.Design,                  // the designs the application offers
        design_labels: ?[]const []const u8 = null,           // each design's, else its `name`
        chosen_design: usize = 0,                            // what is not a factor is read from it
        typefaces: ?*const zui.design.Typefaces = null,      // the fonts of each face the application offers, given once
        words: Words = .{},
        accent_swatches: []const zui.Color = &default_accent_swatches, // what a color offers before its picker
        page_swatches: []const zui.Color = &default_page_swatches,     // what the page offers before its picker
        tokens: Tokens = .{},
        preferences: ?zui_design.Preferences = null,
        unlisted_designs: usize = 0,                         // the designs past the 32 a dropdown lists

        pub fn follow(self: *@This(), environment: *const zui.Environment) Followed
        pub fn followAt(self: *@This(), environment: *const zui.Environment, distance: anytype, viewport: [2]f32) Followed // by resolveAt (§18.5); planned: 33-adaptive:09-steady-route
        pub fn chooseDesign(self: *@This(), design: usize) void           // makes it the design, `choices.factors` null
        pub fn shown(self: *const @This(), comptime setting: zui_design.Setting) ?zui_design.ValueOf(setting) // null: "System" or "Custom"
        pub fn write(self: *@This(), comptime setting: zui_design.Setting, value: zui_design.ChoiceOf(setting)) void // `chooseDesign` or `zui_design.choose`
        pub fn reset(self: *@This(), comptime setting: zui_design.Setting) void // what a panel's reset writes
        pub fn factors(self: *const @This()) zui.design.Factors             // the choices', else the presets
        pub fn presets(self: *const @This()) zui.design.Factors
        pub fn swatches(self: *const @This(), comptime setting: zui_design.Setting) []const zui.Color // `page_swatches` for the page, else `accent_swatches`
        pub fn designPage(self: *const @This()) zui.Color                   // the design's page for the theme, where the page's picker opens
        pub fn systemEnvironment(self: *const @This(), environment: *const zui.Environment) zui.Environment // without the user's `reduced_motion_choice`
    };
}
pub const Words = struct {
    system: []const u8 = "System",
    system_says: []const u8 = "System ({})",                 // `{}` is what the system says
    custom: []const u8 = "Custom",
    reset: []const u8 = "Reset",
    on: []const u8 = "On",
    off: []const u8 = "Off",
    more_colors: []const u8 = "More colors",
    design_own: []const u8 = "Design's own",                  // the page's first choice: the design's own
    animations_are_off: []const u8 = "Animations are off.",  // the reason the style and the speed are disabled
    motion_sample: []const u8 = "Sample",                    // the label of the motion group's sample row, and its description:
    motion_sample_description: []const u8 = "Press the mark, or change a setting above, to see how animations move.",
    groups: GroupWords = .{},                                // a title for each `SettingGroup`
    settings: SettingWords = .{},                            // a field per `Setting`: `label`, `description`, `values`, an enum's a label per tag
};
pub const previews = struct { Row, Panel };                  // each with `zuiPreviews`: a row of each kind a setting is described as, and each group's panel
pub const Followed = struct {
    resolved: bool,                                          // the tokens changed
    pass_on: ?zui.EnvironmentChange = null,                  // to send in the next record: `reduced_motion_choice`
    pass_on_idiom: ?zui.EnvironmentChange = null,            // and the idiom chosen; planned: 33-adaptive:02-device-facts
};

// on the value `of` returns:
pub fn setting(self, ui: *Ui, id: zui.Id, comptime which: zui_design.Setting, state: anytype) bool
pub fn row(self, ui: *Ui, id: zui.Id, comptime which: zui_design.Setting, state: anytype) bool
pub fn panel(self, ui: *Ui, id: zui.Id, comptime settings: []const zui_design.Setting, state: anytype) bool
pub fn openGroup(self, ui: *Ui, id: zui.Id, comptime group: zui_design.SettingGroup, state: anytype) OpenGroup  // struct { changed: bool, pub fn end(group, ui: *Ui) void }
pub fn resetButton(self, ui: *Ui, id: zui.Id, comptime settings: []const zui_design.Setting, state: anytype) bool
```

```zig
const appearance = zui_appearance.of(widgets);
if (appearance.panel(ui, .of("appearance"), zui_appearance.all, &app.appearance)) app.saveChoices();
_ = appearance.setting(ui, .of("toolbar.theme"), .theme, &app.appearance);
```

- **What an application keeps** is one `State`. Each frame
  `follow(ui.environment())` makes the `Preferences` from the
  environment and the choices, resolves the tokens when they or the
  design changed, the design given `typefaces`, and says what the
  application passes on: the user's degree of reduced motion as
  `EnvironmentChange.reduced_motion_choice` when they choose one, and
  null when they set it back to the system's (§18.3).
- **One setting.** `setting` declares the control its kind names
  (§18.10): a `choice` (§19.2) for a choice among few, a dropdown for a
  choice among many, a slider with a stop at each step, a slider between
  a range's ends, swatches with `zui_widgets_data`'s color picker in a
  popover for a color, a switch for on or off. A setting that follows
  the system has "System" first, showing what the system says: a segment
  or an option of a choice, a button before a color's swatches, and a
  checkbox before a slider or a switch. While it is ticked the control
  is disabled at the value the user last set, or at the system's if they
  never set one, the text beside a slider says the system's value, and
  the control's label to an assistive technology is the setting's and
  what the system says, "Text scale, System (100%)". Unticking it gives
  the user's value back, or fixes the system's if there is none; a name
  read from others shows "Custom" while they match none; `face` offers
  only `application` and the faces `typefaces`, else the design's, gives
  a typeface, and the face shown; `design` lists `designs`, at most 32,
  counting the rest in `unlisted_designs`. It returns true when the
  choice changed, after writing it through `zui_design.choose`, or
  `chooseDesign`. The control is `id`; a "System" checkbox or button
  `id.child("system")`; a color's swatches
  `id.indexedChild("swatch", i)`, its picker's button
  `id.child("more")`. The page, which follows no system, has a "Design's
  own" button first, `id.child("own")`, and its picker opens on the
  design's page.
- **A row** is the setting beside its label and a line of what it
  changes, in `zui_widgets`' `labeledRowWith` look. A row holds its
  control in the roomiest of three arrangements it fits: beside the
  label; under the label, a slider's or a switch's "System" checkbox
  above it; and under the label in a narrower form, where a choice among
  few is a dropdown whose label wraps, and a color's buttons and
  swatches go in lines of the room's width. It learns the room from its
  own width and its container's in the previous frame, so the first
  frame at a new width shows the old arrangement and the next the new. A
  change of the text scale, spacing, text size, face, pointer, design or
  the row's words makes it forget what it learned and start again beside
  the label, but not while a pointer is held, so a slider being dragged
  stays where it is, and the change is judged once the press ends. It
  keeps every command it drew while the control fits beside the label. A
  slider's value is as wide as its widest text, at least 96 units. A
  dropdown is as wide as its widest word, so a label of one long word
  still overflows a window narrower than it. **A panel** is rows of the
  settings listed, in zui's order and `zui_design.SettingGroup`'s groups
  whatever the list's order, each group in a box under its title, which
  wraps in a narrow window, with a reset that writes each listed setting
  back: a factor to the design's preset, a need to null, its kept value
  forgotten, the page to null. A row's control is
  `id.child("<setting>")`, a group's box `id.child("<group>")`, such as
  `id.child("color_and_theme")`, the reset `id.child("reset")`, disabled
  while nothing listed would change.
- **The motion group says what the user will see.** `reduced_motion` is
  labelled "Animations" and its degrees read from the most motion to the
  least: `none` "All", `some` "No slow ones", `most` "Quick ones only",
  `all` "Off", so following the system reads "System (All)";
  `motion_style`'s `none` reads "Instant", so no option of a motion
  setting reads "None". While the resolved degree, the user's else the
  system's, is `all`, `motion_style` and `motion_target` are disabled
  and their description ends with `Words.animations_are_off`; the style,
  a segmented control, which cannot be disabled, is then drawn as a
  disabled dropdown.
- **The motion group ends with a sample** wherever it is drawn, by
  `panel` or by `openGroup`, when it lists `motion_style`,
  `motion_target` or `reduced_motion`: a row,
  `id.child("motion_sample")`, of a track, `.child("track")`, which
  takes a press, and a mark, `.child("mark")`, that crosses it, back and
  forth, when the track is pressed or when any of the three settings
  changes. The mark moves through the toggle thumb's motion in the
  design, lands at once where the chosen degree drops that motion's
  pace, and, while animations are off, holds at the start and takes no
  press. It never loops, so a settled window asks for no frame, and it
  carries no semantics. The track is beside the label when the group's
  width has room for it, else under it, and is narrowed to what the room
  allows.
- **An application's own settings join a group:** `openGroup` opens a
  group's box with the rows of all its settings, at the ids a panel of
  the same `id` gives them; the application declares its rows after them
  and calls `end`. `resetButton` is a panel's reset alone, for a page
  made of open groups; it leaves the application's own settings.
- **Its words** are `Words`, a struct of English: `system`, `custom` and
  `reset`, each setting's label and description, and each value's label,
  a setting described later taking its label from its name until it is
  given one. An application replaces it whole or a field at a time, so a
  catalog of `zui_locale` fills it.
- **As every control:** semantics, keyboard operation and accessibility
  actions (§19.2), `zuiPreviews` for the review, and each generic API
  exercised in `core/tests/instantiate.zig`. It allocates nothing and
  compiles for `wasm32-freestanding`.
- **Compile errors:**
  `"zui_appearance: of needs a zui_widgets.Widgets(Ui, Skin), got u32"`;
  `"zui_appearance: State needs a zui.design.Tokens(Ui, ExtraRoles), got u32"`;
  `` "zui_appearance: the panel lists `spacing` twice" ``;
  `"zui_appearance: a panel lists no settings"`.

### 19.18 `zui_stats` *(planned: stage 32)*

An application's frame statistics, watched live from another process and
never drawn in the application. A build that declares them writes one
sample of each frame into a ring of shared memory, and does nothing
else: it draws nothing, requests no frame, waits for no reader and
converts no time. `zui-stats`, the viewer, finds the rings published,
attaches to one and draws it on its own clock, so it stays current while
the application sleeps. `zui_profile` (§19.12) records a run to be
analyzed after it; `zui_stats` shows one while it runs.

| Part | Holds |
|---|---|
| `zui_clock`, in `core/zui_clock/` | the processor's counter and its calibration (§19.18.4); imports only `std` |
| `zui_stats`, in `core/zui_stats/` | the sample, the ring, its writer and its reader, and `ZoneTimer`; imports `zui`, `zui_clock` and its own build options, `zui_stats_options`, makes no OS call, and compiles for `wasm32-freestanding` |
| `zui_app` | collects (§19.18.2), publishes the ring, and opens the viewer on its key |
| each host | the ring's memory and its announcement, the service `zuiStatsRings` (§19.18.6) |
| `apps/stats/` | the viewer, an application on zui like the tour, and its panel, the module `zui_perf` (§19.18.8) |

#### 19.18.1 What a build contains

`-Dzui-stats=off|basic|detailed`, `off` by default in every optimize
mode. Zig's build refuses any other value, `true` among them.

```zig
pub const StatsLevel = enum(u32) { off = 0, basic = 1, detailed = 2, _ };  // in zui
pub const level: zui.StatsLevel = ...;                                     // in zui_stats: the build's
pub const enabled = level != .off;
```

- **`off`:** `zui_app` has no field, clock read, branch or call for
  statistics, `contextConfig` leaves the tracer as it was given, and the
  instruction counts are those of a build without this section. The
  types of the format, `Writer` and `Reader` exist in every build and
  cost nothing until used, so the viewer reads others' rings while it
  publishes none.
- **`basic`:** what `zui_app` knows of a frame: when each phase ended,
  the submit's ticks from the thread that submits, why the frame ran and
  the next one it asked for, elements, commands, texts measured, events
  and those dropped, wakes, `Diagnostics` and each limit's need.
- **`detailed`:** also each `zui.TraceZone`'s ticks and the renderer's
  statistics (§19.18.3).

At `detailed`, zones come from the profiler when it is on, by
`zui_profile.frameTicks()` (§19.12.1). Otherwise `contextConfig` puts
`zui_stats.ZoneTimer(Inner)` around the `Tracer` its overrides name,
`void` included, so an application writes nothing:

```zig
pub fn ZoneTimer(comptime Inner: type) type   // a tracer (§16.5); passes each zone on to Inner, a tracer or void
pub fn useClock(clock: Clock) void            // on ZoneTimer(Inner): zui_app's, before the first frame
pub fn frameTicks() std.EnumArray(zui.TraceZone, u64)   // on ZoneTimer(Inner): the calling thread's, since its last begin_frame
```

Zones are not timed, and `Flags.zones_timed` is false, in a context
whose `Config` was not made by `contextConfig` and, with the profiler
on, in one whose tracer is not `zui_profile`'s, or when
`StatsOptions.clock` replaces the clock, which the profiler does not
read.

#### 19.18.2 The sample

One sample for each frame of each window, written on the UI thread after
the frame's `zuiLoader` and its `nextFrame`. Times are raw readings of
the clock, one at each phase's edge; a phase is the difference between
two, which the viewer takes.

```zig
pub const limit_room = 25;   // at least the fields of zui.Limit, checked at comptime
pub const zone_room = 28;    // at least the fields of zui.TraceZone, checked at comptime
pub fn checkRooms(comptime limits: usize, comptime zones: usize) void   // the check, a compile error past either room

pub const BasicSample = extern struct {   // 248 bytes
    frame: u64,                // Frame.number
    began: u64,                // before beginFrame
    begun: u64,                // after beginFrame
    declared: u64,             // after zuiDeclare
    ended: u64,                // after endFrame
    observed: u64,             // after zuiObserve
    handed_over: u64,          // after semantics, chrome regions, requests, and the submit or the render thread's queue
    loaded: u64,               // after zuiLoader
    now_ns: u64,               // the record's now
    next_at_ns: u64,           // the instant of NextFrame.at, else 0
    first_dropped_id: u64,     // Diagnostics'
    window: u32,               // zui.WindowId
    refresh_ns: u32,           // FrameClock.refresh_ns, saturating; 0 when unknown
    submit_ticks: u32,         // the window's last finished zuiSubmit, saturating; 0 before one
    wakes: u32,                // Control.wakes at this frame
    elements: u32,
    commands: u32,
    texts_measured: u32,       // the window's calls of the text contract so far, wrapping
    events: u32,               // in the record
    dropped_events: u32,       // what its builder refused
    dropped_text_bytes: u32,
    exceeded: u32,             // Diagnostics.exceeded, a bit for each zui.Limit by its position
    refused_publishes: u32,
    duplicate_ids: u32,
    reason: FrameReason,
    next: NextKind,
    flags: Flags,
    missing_icons: u8,
    lowered: u16,              // Diagnostics.lowered, a bit for each zui.OptionalCommand
    lowered_corner_shapes: u16,
    needed: [limit_room]u32,   // Diagnostics.needed, by a zui.Limit's position; 0 past the last
};

pub const DetailedSample = extern struct {   // 376 bytes
    basic: BasicSample,
    zone_ticks: [zone_room]u32,              // by a zui.TraceZone's position, saturating; 0 for one that did not run
    renderer_submit_ticks: u32,              // zui.RendererStats (§19.18.3)
    renderer_submit_ticks_per_second: u32,
    glyph_atlas_overflows: u32,
    layer_overflows: u32,
};

pub const FrameReason = enum(u8) {   // the first that holds, in this order
    first,           // the window has drawn no frame
    redrawn,         // its surface came back, or is attached again after a failed frame
    input,           // the record has events
    resized,         // a new viewport, scale or zoom
    output_format,   // a new output format
    source,          // nextFrame was .immediately: a source had something not yet swapped
    requested,       // .next_display_frame
    timer,           // .at, come due
    host,            // the turn after a wait that ended for none of these, with one window
    unjudged,        // a source lacks zuiPending, so every turn draws
    _,
};
pub const NextKind = enum(u8) { immediately, next_display_frame, at, on_event, _ };
pub const Flags = packed struct(u8) {
    unbalanced: bool = false,           // these four are Diagnostics'
    clamped_colors: bool = false,
    sorted_whole_frame: bool = false,
    unordered_contexts: bool = false,
    zones_timed: bool = false,
    submits_on_render_thread: bool = false,
    _: u2 = 0,
};
pub fn Sample(comptime at: zui.StatsLevel) type   // BasicSample or DetailedSample
```

- **The submit is timed by the thread that submits,** which reads the
  clock before and after `zuiSubmit` and stores the difference in one
  word of the window's, relaxed. One word cannot be read torn; this and
  a zone's sum are the only subtractions made in the application. With
  `submits_on_render_thread`, the last finished submit is usually an
  earlier frame's; without it, it is this frame's, and also inside
  `handed_over`.
- **Counts that a lost sample would hide are totals:** `wakes`,
  `texts_measured` and the renderer's overflows. The rest are the
  frame's.
- **A refusing source's name is not in the sample;** `zui_app`'s notice
  gives it (§19.5).

#### 19.18.3 The renderer's statistics

```zig
pub const RendererStats = struct {                   // in zui
    submit_ticks: u32 = 0,                           // the last frame's drawing, timed by the renderer; 0: it does not time it
    submit_ticks_per_second: u32 = 1_000_000_000,    // the rate of the clock it timed it by
    glyph_atlas_overflows: u32 = 0,                  // glyphs the atlas had no room for, since it started
    layer_overflows: u32 = 0,                        // frames or layers left out for want of room, since it started
};
pub fn zuiStats(self: *const GpuRenderer) zui.RendererStats { ... }   // optional, on a renderer
```

`zuiStats` is a declaration of the renderer contract (§16.2) in every
build, in place of the names the apps look for today,
`submitMicroseconds`, `glyphOverflows` and `layer_overflows`. It is
called on the thread that submits, or once nothing is being submitted,
as in an application's `deinit`, so it needs no atomics. `zui_app` calls
it at `detailed` alone, after each `zuiSubmit`, and stores each field in
a relaxed word of the window's. A renderer that draws elsewhere, as one
that sends frames to a page does, reports the drawing's time by that
place's clock and its rate; the viewer shows it in place of the submit's
own ticks. One without `zuiStats` gives zeros.

#### 19.18.4 The clock

The clock is `zui_profile`'s (§19.12.3): the processor's counter where
it runs at a constant rate, and the monotonic clock through the `Io`
elsewhere. It lives in a module of its own, `zui_clock`, beneath both in
the module graph, so neither copies it nor imports the other. The CPUID
call `detect` needs is there too, and `zui_profile` names the processor
through it:

```zig
// zui_clock
pub const Source = enum(u8) { rdtsc = 0, cntvct_el0 = 1, monotonic = 2 };   // the raw trace's values too (§19.12.5)
pub const Pair = extern struct { ticks: u64, nanoseconds: u64 };            // read together
pub fn detect() Source
pub inline fn read(source: Source, io: std.Io) u64
pub fn monotonicNanoseconds(io: std.Io) u64
pub fn calibrate(source: Source, io: std.Io) Pair                           // the closest of five
pub fn ticksPerNanosecond(first: Pair, second: Pair) f64
pub const CpuidLeaf = struct { eax: u32, ebx: u32, ecx: u32, edx: u32 };
pub fn cpuid(leaf: u32, subleaf: u32) CpuidLeaf                             // x86 only, as is the next; detect asks it for a constant rate
pub fn highestExtendedLeaf() u32

// zui_stats
pub const Clock = union(enum) {
    machine: struct { source: zui_clock.Source, io: std.Io },
    replaced: *const fn () u64,                                             // nanoseconds, never decreasing
    pub inline fn read(self: Clock) u64
};
pub const ClockKind = enum(u32) { rdtsc = 0, cntvct_el0 = 1, monotonic = 2, replaced = 3, _ };
```

`StatsOptions.clock` replaces it: a page gives its `performance.now()`
in nanoseconds, since its `Io` holds one instant for all of a frame, and
a test a clock that moves by a fixed step.

The application calibrates once, at `start`, into `Header.calibration`.
The viewer, on the same machine, takes a second pair from the same
counter and the same monotonic clock when it wants a rate, so the
application never reads the clock for it. For `monotonic` and `replaced`
a tick is a nanosecond.

#### 19.18.5 The ring

```zig
pub const format_version: u32 = 1;
pub const ready_magic: u32 = 0x7a75_6973;
pub const ring_alignment = 64;

pub const Header = extern struct {        // 256 bytes, written once
    magic: u32,                           // ready_magic, stored last; 0 until then
    version: u32,
    level: zui.StatsLevel,
    clock: ClockKind,
    capacity: u32,                        // slots, a power of two
    slot_bytes: u32,                      // 256 at basic, 384 at detailed
    process: u32,                         // as the host numbers it
    name_bytes: u32,
    calibration: zui_clock.Pair,
    started_unix_ns: i64,
    reserved: u64 = 0,
    name: [64]u8,                         // the application's, UTF-8 cut at a character
    limits: [limit_room]u32,              // the main context's value of each zui.Limit
    reserved_limits: [7]u32 = @splat(0),
};
pub const Control = extern struct {       // 64 bytes: a cache line of its own
    head: u32,                            // the number of the newest sample; 0 before the first
    wakes: u32,                           // the heartbeat: turns of the loop so far, those that drew nothing too
    state: State,
    reserved: [13]u32 = @splat(0),
};
pub const State = enum(u32) { open = 0, closed = 1, _ };
pub fn Slot(comptime at: zui.StatsLevel) type {   // 256 or 384 bytes: whole cache lines
    return extern struct { sequence: u32, reserved: u32 = 0, sample: Sample(at) };
}
pub const RingFrames = enum(u32) { frames_128 = 128, frames_512 = 512, frames_2048 = 2048, frames_8192 = 8192 };
pub fn ringBytes(at: zui.StatsLevel, frames: RingFrames) usize   // Header, Control, then the slots

pub fn Writer(comptime at: zui.StatsLevel) type {
    return struct {
        pub const Start = struct { name: []const u8, process: u32, clock: ClockKind, calibration: zui_clock.Pair, started_unix_ns: i64, limits: [limit_room]u32, frames: RingFrames };
        pub fn init(ring: []align(ring_alignment) u8, start: Start) error{RingTooSmall}!@This()   // zeroes the ring first
        pub fn woke(self: *@This()) void                               // once a turn
        pub fn write(self: *@This(), sample: *const Sample(at)) void   // once a frame
        pub fn close(self: *@This()) void
    };
}

pub const Reader = struct {
    header: Header,                       // copied at open
    lost: u64 = 0,                        // samples overwritten before they were read
    pub const OpenError = error{ NotReady, NotARing, UnsupportedVersion, Malformed };
    pub fn open(ring: []align(ring_alignment) const u8) OpenError!Reader   // begins at the oldest sample kept
    pub fn next(self: *Reader) ?DetailedSample                             // the next, oldest first; at basic, the rest is zero
    pub fn wakes(self: *const Reader) u32
    pub fn state(self: *const Reader) State
    pub fn nanoseconds(self: *const Reader, ticks: u64, now: zui_clock.Pair) u64   // by the rate from the header's pair to the viewer's
};
```

A ring has one writer, the UI thread, and any number of readers, which
write nothing to it. Everything after the header is read and written as
aligned 32-bit words, each atomically, so it compiles on every target, a
32-bit application and a 64-bit viewer agree, and ThreadSanitizer finds
no race. Samples are numbered from 1, wrapping; number `n` goes in slot
`n % capacity`.

| | The writer, for number `n` | The reader, for number `n` |
|---|---|---|
| 1 | stores `n ^ 0x8000_0000` in the slot's `sequence`, relaxed: being written | loads `head`, acquire; there is nothing new when it is the last number read |
| 2 | stores each word of the sample, release | loads the slot's `sequence`, acquire, and goes on only if it is `n` |
| 3 | stores `n` in `sequence`, release | loads each word of the sample, acquire |
| 4 | stores `n` in `head`, release | loads `sequence` again, relaxed, and keeps the sample only if it is still `n` |

A reader that loaded any word of a later sample has, by that acquire,
also seen step 1 of the later write, so step 4 refuses the slot: a torn
sample is never returned. The release stores are plain moves on x86.
`wakes` and `state` are relaxed and release stores of their own.

- **The writer never waits.** It overwrites the oldest slot, whoever is
  reading it.
- **A reader that falls behind counts what it lost.** More than
  `capacity - 1` behind `head`, it skips to the oldest slot not about to
  be overwritten and adds the numbers skipped to `lost`, as it adds each
  slot refused at step 2 or 4.
- **`open` begins at the oldest sample kept,** at most `capacity - 1`
  behind `head`. A `head` below that means the older slots were never
  written, unless the numbers have wrapped, which `open` tells by the
  last slot's `sequence`: it is 2³² − 1 only after a wrap. So a ring
  whose numbers passed 0, which is then a sample's number like any
  other, is still read whole.
- **`open` trusts nothing.** `magic`, loaded with acquire, is 0 in a
  ring not ready yet, `error.NotReady`, and any other value but
  `ready_magic`, as from a machine of the other byte order, is
  `error.NotARing`. Another version is `error.UnsupportedVersion`. A
  level that is `off` or unknown, a capacity that is not one of
  `RingFrames`, a `slot_bytes` that is not its level's, a `name_bytes`
  past 64 or fewer bytes than `ringBytes` are `error.Malformed`.
- **The version rises** with any change to these structs, or to the
  order of `zui.Limit`, `zui.TraceZone`, `zui.OptionalCommand`,
  `zui.CornerShape`, `FrameReason` or `NextKind`; a test pins each
  struct's layout and each enum's order.
- **The heartbeat is not a sign of life.** An idle application turns no
  loop, so `wakes` stands still while it is well; whether it still runs
  is the host's to say (§19.18.6). `wakes` rising while `head` stands
  still shows a loop woken for nothing.

#### 19.18.6 The transport

The ring's memory, its announcement and finding it are a host service,
`zuiStatsRings`, optional as every service is (§16.3). Its types are the
core's, and know nothing of what a ring holds:

```zig
pub const StatsRingId = struct { process: u32, number: u32 };   // number: the process's rings, from 0
pub const StatsRingRequest = struct {
    name: []const u8,
    level: StatsLevel,
    bytes: usize,
    viewer_key: ?Chord,                                         // for a host whose own key handler opens the viewer
};
pub const StatsRing = struct { id: StatsRingId, bytes: []align(64) u8 };
pub const AttachedStatsRing = struct { id: StatsRingId, bytes: []align(64) const u8 };
pub const FoundStatsRing = struct {
    id: StatsRingId,
    level: StatsLevel,
    name_bytes: u8,
    name: [64]u8,
};
pub const StatsRingError = error{ Unavailable, TooManyRings, NotFound };
```

| Function | Type (`Host` is the host) |
|---|---|
| `publish` | `fn (*Host, zui.StatsRingRequest) zui.StatsRingError!zui.StatsRing` |
| `withdraw` | `fn (*Host, zui.StatsRing) void` |
| `find` | `fn (*Host, []zui.FoundStatsRing) usize` |
| `attach` | `fn (*Host, zui.StatsRingId) zui.StatsRingError!zui.AttachedStatsRing` |
| `isPublished` | `fn (*Host, zui.StatsRingId) bool` |
| `detach` | `fn (*Host, zui.AttachedStatsRing) void` |

`publish` makes zeroed memory and announces it. `find` fills the slice
with the rings whose process still runs, the caller's own left out, and
returns how many there are, which may be more than fit. `attach` maps a
ring for reading; its bytes stay readable after its process has exited,
until `detach`, and `isPublished` then says false. All are called on the
thread that polls, outside declaration, and none waits.

- **Linux.** The ring is a file in `$XDG_RUNTIME_DIR/zui-stats/`, the
  directory of mode 0700 and the file 0600, named
  `<name>.<process>.<number>.<level>`, as `tour.48121.0.detailed`, and
  mapped by both sides, the viewer's read-only. The name keeps ASCII
  letters, digits, `-` and `_`, any other byte becoming `_`. The file is
  made unnamed (`O_TMPFILE`), sized, locked with `flock` and only then
  linked to its name, and is never resized. The kernel drops the lock
  when its process ends, however it ends, so `find` removes a file it
  can lock. Without `XDG_RUNTIME_DIR`, `publish` fails with
  `error.Unavailable`.
- **Windows.** The ring is a named file mapping,
  `Local\zui-stats-<process>-<number>`, announced by an empty file in
  `%LOCALAPPDATA%\zui\stats\` of the same name as on Linux, made after
  the mapping and opened to be deleted on close, so the system removes
  it when its process ends. `find` deletes a file whose process is gone,
  as a loss of power leaves one.
- **The terminal's host** publishes as the native host of its OS does.
- **The web, cross-origin isolated.** The ring is a range of the
  application's own shared memory, which is a `SharedArrayBuffer`. A
  relay worker of the page's, never the application's, reads it there at
  the viewer's rate and posts batches on the `BroadcastChannel`
  `zui-stats`, which a viewer opened with `noopener`, a browsing context
  of its own, receives when it is of the same origin. The relay
  announces the ring on the channel each second, and posts samples only
  while a viewer is attached; `find` lists what was announced in the
  last three seconds, so here the relay's announcements are the sign of
  life. `process` is a random number the page makes. `attach` gives the
  viewer a ring of its own memory in the same format, which its host
  fills from the batches, so one `Reader` serves every target. The
  application's worker only stores. *(Settled by
  `32-stats:02-web-transport`: the cost to the application's worker, the
  delay to the viewer, and whether the batches disturb the application's
  frames, each measured, and the rates above.)*
- **The web without cross-origin isolation**
  (`22-web:02-single-threaded`) has no `SharedArrayBuffer`. Its
  transport, or that it has none, is settled by
  `32-stats:02-web-transport`; until then `publish` fails there with
  `error.Unavailable`.
- **Later:** a socket to a viewer on another machine, not queued.

#### 19.18.7 Collecting, and the key

```zig
pub const Options = struct {
    ...
    stats: StatsOptions = .{},   // in a build with statistics; naming it in any other is a compile error
};
pub const StatsOptions = struct {
    name: []const u8 = "",                              // in the viewer's list; empty takes Options.title
    frames: zui_stats.RingFrames = .frames_512,         // the ring's length: 8.5 s at 60 Hz
    clock: ?*const fn () u64 = null,                    // replaces the clock (§19.18.4)
    viewer_key: ?zui.Chord = .{ .key = .f12, .modifiers = .{ .control = true, .shift = true } },   // null: none
    ring: ?[]align(zui_stats.ring_alignment) u8 = null, // memory to write in place of the host's, as a test gives; announced nowhere
};
```

An application that sets one for both kinds of build chooses at
comptime:

```zig
var options: zui_app.Options = .{ .title = "Harbor" };
if (zui_stats.enabled) options.stats = .{ .frames = .frames_2048 };
```

- **`start`** calibrates the clock and publishes one ring for the
  session, whose samples name their windows, before the first frame.
  `stop` closes and withdraws it, unless the render thread does not
  finish (§19.5).
- **No ring, no collecting.** On a host without `zuiStatsRings`, when
  `publish` fails, or when `StatsOptions.ring` is too small, the
  application runs as it would without statistics, and `Options.notify`
  is told once:
  `.stats_unpublished: enum { host_has_no_service, unavailable, too_many_rings, ring_too_small }`.
- **The key is kept from the application.** Before `zuiRecord`,
  `zui_app` takes the combination's presses, repeats and release out of
  the host's events, so the application, its relay and its recordings
  never hold them. An event of another origin (§7.5) is left alone, so
  no agent or application opens a viewer. The combination is taken also
  where no ring was published, and then opens nothing.
- **Native hosts and the terminal:** `zui_app` starts
  `zui-stats --attach <process>` through the `Io`, in a task that then
  waits for it to exit, so neither holds a turn up; while that viewer
  runs, the key does nothing. `stop` leaves the viewer running. When it
  cannot be started, the command is printed: "zui-stats is not on the
  PATH; to see this run, build it with zig build stats in hosts/native/
  and run: zui-stats --attach 48121". An `Io` that runs no task
  concurrently prints the command too.
- **The web:** the page's own handler of the key, which `publish` gave
  `viewer_key`, opens `stats.html#<process>` with `noopener` while it
  handles the press, which is the gesture a browser asks for.

#### 19.18.8 The viewer

`zui-stats` is `apps/stats/` on the native host, the target
`hosts/native/examples/stats.zig`, and `stats.html` on the web host,
written beside a site's `index.html` only when the site is built with
statistics.

- **It lists** the rings found, by application, process and level, and
  looks again each second. It attaches to the one chosen, or at once to
  the highest-numbered ring of the process `--attach`, or the page's
  fragment, names. A ring of another version is listed as one it cannot
  read, with both versions.
- **It draws on its own clock:** each sample within a display frame of
  its arrival, and between samples the time since the last, "no frame
  for 12 s". Natively that time is from the sample's `loaded` to the
  viewer's reading of the same counter; with a replaced clock, from the
  sample's arrival.
- **It says what it misses:** the samples lost, and that the application
  has exited, its last frames kept, when `state` is `closed` or
  `isPublished` is false.
- **`zui_perf`** is its panel, a module of `apps/stats/` that draws what
  a `zui_stats.Reader` gives, for the viewer and for anyone's tool that
  watches another process. Every average, percentile and chart is
  computed there. It holds the zone times `zui_debug`'s Performance
  section showed.

**No application shows its own performance.** No app or module of zui
draws its own process's frame times or rates: a readout asks for frames
of its own and then counts them. The tour says only, in a notice that is
not a control, that a frame could not show everything; the details are
the viewer's.

#### 19.18.9 Limits

Every capacity is fixed at comptime or at `start`, and fails as §17.2
says.

| Capacity | Set by | Past it |
|---|---|---|
| samples kept | `StatsOptions.frames`, 512 | the oldest is overwritten; a reader counts it in `lost` |
| an application's name | 64 bytes | cut at a character |
| a duration of one word | 2³² − 1 ticks, 1.1 s at 3.7 GHz | it saturates |
| rings a host publishes | 4 | `error.TooManyRings`; that session is not collected |
| rings a host attaches to | 4; 1 on the web | `error.TooManyRings`; the viewer says so |
| rings the viewer lists | 64 | the rest are counted in the list |
| `zui.Limit` and `zui.TraceZone` | 25 and 28 fields | a compile error in `zui_stats`; widening a room raises `format_version` |

With the defaults a ring is 128 KiB of slots at `basic` and 192 KiB at
`detailed`, and 320 bytes before them, made at `start`; nothing is
allocated after it.

#### 19.18.10 Compile errors

The first two are checked in every build, with statistics off too.

- A renderer's `zuiStats` of another type:
  `"zui: GpuRenderer.zuiStats must be fn (*const GpuRenderer) zui.RendererStats, found fn (*GpuRenderer) u32"`.
- A host's `zuiStatsRings` that is not a struct, lacks a function, or
  has one of another type:
  `"zui: demo.Host.zuiStatsRings must be a struct type, got u8"`;
  `` "zui: demo.Host.zuiStatsRings is missing `find`, which must be fn (*demo.Host, []zui.FoundStatsRing) usize" ``;
  `"zui: demo.Host.zuiStatsRings.find must be fn (*demo.Host, []zui.FoundStatsRing) usize, found fn (*demo.Host) usize"`;
  and in the same words for each function of §19.18.6.
- A key combination, or any other field of `StatsOptions`, in a build
  without statistics:
  `"zui_app: Options.stats needs -Dzui-stats=basic or -Dzui-stats=detailed"`,
  inside Zig's error for the struct initialization.
- The service called outside its guard on a host without it:
  `` "zui_app: demo.Host has no `zuiStatsRings`; guard the call with `if (zui_app.ServicesOf(demo.Host).has_stats_rings)`" ``.
- `ZoneTimer` given what is not a tracer:
  `"zui_stats: ZoneTimer passes its zones on to a tracer or to void, got demo.Fonts"`.
- `Sample`, `Slot` or `Writer` at no level:
  `"zui_stats: Writer takes .basic or .detailed, got .off"`, and the
  same with `Sample` and `Slot`.
- A `zui.Limit` or `zui.TraceZone` that outgrew its room, for whoever
  adds the field:
  `"zui_stats: a sample has room for 25 limits, but zui.Limit has 26; raise limit_room and format_version"`;
  `"zui_stats: a sample has room for 28 zones, but zui.TraceZone has 29; raise zone_room and format_version"`.

#### 19.18.11 What it costs

Off, nothing: the instruction counts are identical. On, the budget for
each frame of a window, on the machine of §20.2 with `rdtsc`, is **under
0.5 µs at `basic` and under 1 µs at `detailed`**, summed from what is
known before it is built:

| Part | `basic` | `detailed` |
|---|---|---|
| clock readings: 7 at the phases' edges and 2 around the submit, at most 7 ns each, half a zone of `zui_profile` (about 14 ns, two readings and two records) | 63 ns | 63 ns |
| 16 zones, at most 14 ns each | none | 224 ns |
| one slot, taking each of its cache lines as a miss to memory of about 80 ns: 4 lines, or 6 | 320 ns | 480 ns |
| the sum | 383 ns | 767 ns |
| left for gathering the counts, `nextFrame` and `zuiStats` | 117 ns | 233 ns |

The budget is provisional: `32-stats:05-collection` judges it, by
`bench-compare` in benchmarking mode. It covers the collecting on both
threads. A turn that draws nothing adds one store, `wakes`. Where the
clock is the monotonic clock or replaced, each reading costs what that
clock does, outside this budget; a page's is measured by
`32-stats:02-web-transport`. With the profiler on, the zones are the
profiler's cost. The viewer costs the application nothing but the cache
lines both touch: it runs in another process and never wakes it.

### 19.19 `zui_adaptive` *(planned: stage 33)*

An application declares what it has, its destinations and their panes,
once; the shell arranges them in the window they are in, and they behave
as the users of that device expect. Nothing in the application names a
size or a device.

Five questions are kept apart, each with its own answer:

| Question | Values | Decides |
|---|---|---|
| **idiom:** how should it behave? | `desktop`, `touch`, `controller` | what navigation, menus, dialogs and back do |
| **strategy:** what kind of page is it? | `browse`, `document`, `canvas`, `dashboard`, or the application's own | what is protected, what gives way first, what uses more room |
| **space:** how much room is there? | width and height, less insets, the on-screen keyboard and a hinge | which of the idiom's arrangements is shown |
| **input:** what is used now? | `ui.lastInput()` | hints, hover, the focus ring, and what opens next |
| **distance:** how far away is it? | `hand`, `desk`, `room` | type, spacing and how focus is shown |

The rules, which every part below keeps:

- **Space never changes behavior.** It chooses among the arrangements
  the idiom has. A desktop window 400 units wide is a desktop
  application.
- **The idiom changes only on a deliberate event,** never a resize, a
  zoom or a tap.
- **The device is a guess that sets defaults,** and no layout is chosen
  by it.
- **Who wins:** the user's choice, then the application's strategy, then
  the idiom, then space.
- **The steady place,** by touch and pointer (§19.19.5), and **the
  steady route,** by direction (§19.19.6).
- **Designed arrangements, chosen predictably:** a short list, the first
  that fits, steady at a boundary and able to say why.
- **Nothing is lost.** Resizing, rotating, folding and going back keep
  scroll offsets, selection, focus and drafts.
- **A second page only by the user's action.** Only supporting content
  appears by itself.
- **Pay only for what is declared.**

| Part | Holds |
|---|---|
| `zui` | the facts (§7.2), the idiom and the distance, the steady place (§8.3), focus by direction (§11.2), hidden subtrees' state (§12) |
| `zui_adaptive`, in `core/zui_adaptive/` | the shell, the strategies and the choice; imports `zui`, `zui_widgets` and `zui_widgets_data`, and compiles for `wasm32-freestanding` |
| `zui_widgets` and its modules | each component's forms (§19.2), from the context alone |
| `zui_testing` and `apps/review/` | the device lab *(`33-adaptive:06-device-lab`)* |

#### 19.19.1 What a build contains

```zig
pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{
    .idioms = .initMany(&.{ .desktop, .touch }),
    .limits = .{ .max_kept_subtrees = 8 },
}));
```

- **An idiom left out** has no tag in `Ui.Idiom`, and its arrangements
  and components' forms are not analyzed. With one, nothing resolves or
  stores an idiom.
- **A distance left out** has no tag in `Ui.ViewingDistance`; with
  `desk` alone nothing scales.
- **A strategy** is compiled when a destination names it.
- **The defaults,** `desktop` at `desk`, are what zui did before this
  section, and their instruction counts are the same.

#### 19.19.2 The idiom

The core holds it, so every module reads it from its `Ui`:

```zig
pub fn idiom(self: *const Self) Ui.Idiom                                  // a constant in a context with one
pub inline fn behavesAs(self: *const Self, comptime idiom: zui.Idiom) bool   // comptime false for one left out: for generic components

pub fn idiomOf(environment: *const Environment) Idiom                      // zui's: what the facts and the choice say now
pub fn nearestIdiom(wanted: Idiom, included: IdiomSet) Idiom
```

An application that arranges something by hand switches over the idioms
it includes, and Zig refuses a `switch` that misses one or names
another:

```zig
switch (ui.idiom()) {
    .desktop => declareShortcuts(ui),
    .touch => declareSwipeHint(ui),
}
```

`idiomOf` takes the first that answers:

| | Says | Idiom |
|---|---|---|
| 1 | `idiom_choice` | the user's |
| 2 | `device_mode` | `desk`: `desktop`; `slate`: `touch`; `console`: `controller` |
| 3 | `device` | `computer`: `desktop`; `phone`, `tablet`: `touch`; `handheld`, `television`: `controller` |
| 4 | `pointing` | `touch` where the primary pointer is neither fine nor hovers; otherwise `desktop` |

- **One the build leaves out** becomes the nearest: `touch`, then
  `controller`, for `desktop`; `desktop`, then `controller`, for
  `touch`; `touch`, then `desktop`, for `controller`.
- **When it is resolved.** In the first `beginFrame`, after the record's
  events, and again only in a record that changes `idiom_choice`,
  `device_mode` or `device`. `pointing` is read then and at no other
  time, so a mouse plugged into a phone, a tap, a resize and a zoom
  change nothing. The result is kept by the context, and a replay
  resolves the same.
- **An iPad with a trackpad** is a `tablet`, so `touch`, with hover
  where the pointer has it.
- **A terminal** reports none of the facts, so it is `desktop`.
- **The user's choice** is the setting `idiom` (§18.10), sent by the
  application (§18.3).

#### 19.19.3 The distance

`pub fn distance(self: *const Self) Ui.ViewingDistance` is
`Environment.viewing_distance`, a constant in a context with one. A
distance left out becomes `desk`, or the first included without it. It
reaches type, spacing and the focus ring through `zui_design.resolveAt`
(§18.5). At `room` the shell keeps controls and text a twentieth of the
window inside each edge, for a television's overscan, and draws
backgrounds to the edge.

#### 19.19.4 The shell

```zig
pub fn Shell(comptime Widgets: type, comptime destinations: anytype) type

pub const Pane = struct {
    title: []const u8,
    role: Role,
    width: Width,
    least_height: f32 = 160,
    priority: u8 = 0,                  // among panes of one role, the highest is kept longest
    open: bool = true,                 // a supporting pane's, until the user opens or closes it
    most_open: u8 = 1,                 // above 1, may be opened beside itself, for another key
};
pub const Role = enum { list, main, supporting, tile };   // main panes in order are levels, each deeper than the last
pub const Width = struct { least: f32, ideal: f32, most: ?f32 = null };   // layout units; null uses all the room there is
pub const Glance = struct { below: [2]f32 };              // shown in a window under either length, in desktop alone
```

`destinations` is a struct literal with a field for each destination,
itself a literal of `title`, `strategy` and `panes`, and optionally
`icon`, a `zui.design.Icon`, and `glance`, a `Glance`. An application:

```zig
const Shell = zui_adaptive.Shell(Widgets, .{
    .vessels = .{
        .title = "Vessels",
        .icon = .search,
        .strategy = zui_adaptive.browse,
        .panes = .{
            .list = zui_adaptive.Pane{ .title = "Vessels", .role = .list, .width = .{ .least = 220, .ideal = 320 } },
            .vessel = zui_adaptive.Pane{ .title = "Vessel", .role = .main, .width = .{ .least = 320, .ideal = 640, .most = 880 } },
            .history = zui_adaptive.Pane{ .title = "History", .role = .supporting, .width = .{ .least = 260, .ideal = 300 } },
        },
    },
    .handbook = .{
        .title = "Handbook",
        .strategy = zui_adaptive.document,
        .panes = .{ .text = zui_adaptive.Pane{ .title = "Handbook", .role = .main, .width = .{ .least = 280, .ideal = 680, .most = 760 } } },
    },
});

pub fn zuiDeclare(app: *App, ui: *Ui) void {
    var shell = Shell.begin(ui, app.widgets(), &app.shell, .{});
    defer shell.end();
    switch (app.shell.destination) {
        .vessels => {
            const page = shell.page(.vessels);
            if (page.pane(.list)) |room| {
                defer page.endPane();
                if (declareVesselList(ui, room, app)) |chosen| {
                    app.vessel = chosen;
                    page.show(.vessel);
                }
            }
            if (page.pane(.vessel)) |_| {
                defer page.endPane();
                declareVessel(ui, app.vessel);
            }
            if (page.pane(.history)) |_| {
                defer page.endPane();
                declareHistory(ui, app.vessel);
            }
        },
        .handbook => {
            const page = shell.page(.handbook);
            if (page.pane(.text)) |room| {
                defer page.endPane();
                declareHandbook(ui, room.width);
            }
        },
    }
}
```

On a desktop the vessel fills the pane beside its list. On a phone
`show` puts it in the list's place, and back returns to the list as it
was.

```zig
// what Shell returns:
pub const Destination = std.meta.FieldEnum(@TypeOf(destinations));
pub const State = struct { destination: Destination = first, ... };    // the application's; plain data, kept between runs if it likes
pub const Options = struct {
    id: zui.Id = .of("zui_adaptive.shell"),
    scale: f32 = 1,                                                    // multiplies every declared length: the text scale, times distanceScale
};
pub fn begin(ui: *Ui, widgets: Widgets, state: *State, options: Options) @This()   // declares the navigation
pub fn end(self: *@This()) void
pub fn go(self: *@This(), destination: Destination) void                           // as choosing it in the navigation
pub fn page(self: *@This(), comptime destination: Destination) Page(destination)

// on a Page:
pub fn pane(self, comptime which: PaneOf) ?Room                  // null while it is hidden
pub fn paneFor(self, comptime which: PaneOf, index: u8) ?KeyedRoom   // .{ .key, .room }: for a pane with most_open above 1
pub fn glance(self) ?Room                                        // the glance view, in place of every pane
pub fn endPane(self) void                                        // after each that was not null
pub fn show(self, comptime which: PaneOf) void                   // the user chose to go there
pub fn openBeside(self, comptime which: PaneOf, key: u64) bool   // from a user's action; false when most_open are open
pub fn close(self, comptime which: PaneOf, key: u64) void
pub fn toggle(self, comptime which: PaneOf) void                 // a supporting pane's, for a button of the application's own
pub fn swiped(self, comptime which: PaneOf) ?enum { previous, next }   // across a sheet
pub fn why(self, comptime which: PaneOf) Reason

pub const Room = struct {
    width: f32, height: f32,                                     // exact, this frame's
    placement: Placement,
    short: bool,                                                 // the title, tabs and toolbar share a row
};
pub const Placement = enum { beside, stacked, over, sheet, alone, tile };
```

A pane's room is a value handed to its code, never inherited. The panes
are placed by the rectangles the choice gave, so they may be declared in
any order; Tab follows the order declared. A pane that returns null is
not declared, and the shell keeps its state (§12), as it does for the
destinations not shown. A pane for a key mixes the key into its ids with
`Id.keyedChild`.

**Strategies are data,** and an application's own is made of the same
parts:

```zig
pub const Strategy = struct {
    name: []const u8,
    desktop: []const Arrangement = &.{},     // the roomiest first
    touch: []const Arrangement = &.{},
    controller: []const Arrangement = &.{},
};
pub const Arrangement = struct {
    name: []const u8,
    navigation: enum { labels, icons, toggle, bar, rail },
    panes: enum { beside, stacked, one_at_a_time } = .beside,               // the list and the main panes
    supporting: enum { beside, by_priority, over, toggled } = .by_priority,
};
```

| Strategy | Protects | `desktop`, as room shrinks | `touch` (`bar`) and `controller` (`rail`) |
|---|---|---|---|
| `browse` | the list and what is chosen in it | `labels` with `beside`; `icons` with `beside`; `icons`; `toggle`; `toggle` `stacked` with `toggled`; `toggle` with `toggled` | by priority; `one_at_a_time` with `toggled` |
| `document` | the length of a line | `labels` with `beside`; `icons` with `beside`; `icons`; `toggle` | as `browse` |
| `canvas` | the canvas | `labels` with `beside`; `icons`; `icons` with `over`; `toggle` with `over` | by priority; `one_at_a_time` with `toggled` |
| `dashboard` | the most important tiles | `labels`; `icons`; `toggle` | as `browse` |

Supporting panes are `by_priority` where none is named: as many beside
as fit, the highest priority first, and the rest behind their toggles.
`over` floats them on the main pane, where they take no room. `tile`
panes fill rows in order of priority, as many to a row as their least
widths allow, and the page scrolls; with less room the less important
move down.

**Navigation.** `labels` is a sidebar of names, 240 units; `icons` the
same at 56; `toggle` a button that opens it. The button stands in the
window's top leading corner in all three. Opened by the user, the
sidebar stands beside the panes, which are arranged in what it leaves,
and stays through every navigation until the user closes it. `bar` is
tabs along the bottom, 64 units, the first four and "More" past five, or
a rail at the leading edge, 80 units, where height is under 480; "More"
opens a drawer over the page that leaves on navigation. `rail` is the
rail at any height.

**The choice** is a pure function, which the shell calls and a test may:

```zig
pub fn choose(strategy: *const Strategy, idiom: zui.Idiom, panes: []const Pane, space: Space, kept: Kept) Choice

pub const Space = struct {
    width: f32, height: f32,                                      // the window less the safe area and the on-screen keyboard
    keyboard_height: f32 = 0,                                     // what the keyboard took of it
    fold: ?zui.Fold = null,                                       // from the space's own corner
    scale: f32 = 1,                                               // Options.scale
};
pub const Kept = struct {
    arrangement: ?u8 = null,                                      // the one shown until now; null the first time
    by_user: [max_panes]enum(u8) { unset, opened, closed } = @splat(.unset),
    navigation_by_user: enum(u8) { unset, opened, closed } = .unset,
    level: u8 = 0,                                                // the deepest shown, counting the list, if any, and then each main pane
    levels_beside: bool = false,                                  // as the last Choice says, as is `short`
    short: bool = false,
    list_width: ?f32 = null,                                      // as the user dragged it
};
pub const Choice = struct {
    arrangement: u8,
    levels_beside: bool,
    short: bool,
    navigation: zui.Rect,
    panes: [max_panes]struct { area: ?zui.Rect, placement: Placement, reason: Reason }, // a null area while hidden
};
pub const Reason = union(enum) {
    shown,
    closed_by_user,
    not_opened,                                                   // Pane.open is false
    another_shown,                                                // one at a time
    another_destination,
    no_room: struct { needs: f32, left: f32 },
    pub fn write(self: Reason, writer: *std.Io.Writer, pane: []const u8) !void   // "details: needs 260, 190 left"
};
pub const max_panes = 8;
pub const switch_margin = 24;
pub const short_below_height = 480;
```

1. **Space** is the window less the safe area and the on-screen
   keyboard. `short`, and with it the form of the navigation, is judged
   by the height with `keyboard_height` added back, since the keyboard
   covers the bar, so typing never turns tabs into a rail.
2. **An arrangement fits** when the least widths of its navigation, its
   list, its widest main pane and the supporting panes it requires
   beside them fit the width, and the tallest least height the height.
   `stacked` puts the list above and is judged by the sum of the least
   heights; its text reflows to any width. `one_at_a_time` needs the
   widest pane's least width alone.
3. **The first that fits is taken,** and the last when none does: its
   panes then share the width in proportion to their least widths, text
   reflows, and only wide content, such as a table, pans.
4. **At a boundary it holds.** A roomier arrangement than the one shown
   is taken only when it would fit with `switch_margin` units less; a
   tighter one as soon as the one shown does not fit. `short`, at 480,
   holds the same way.
5. **Widths.** Each pane gets its least; what is left goes to the list,
   the main panes and the supporting panes, in that order, up to their
   ideals; then to the main panes up to their `most`; then to equal
   margins on both sides. Supporting panes count as open here, so the
   list's place does not depend on them, and the whole reserved
   arrangement is centered, not what shows of it. A closed one's room
   goes to the main pane before it.
6. **Levels.** In the arrangement taken, every main pane stands beside
   its parent where all of them fit at their least widths, its room
   reserved before it is opened; otherwise one is shown, the deepest
   opened, in its parent's place, with the list still beside it. The
   same margin holds at that boundary. The column pressed never scrolls
   sideways.

**When it chooses.** On a change of the window, the idiom, the distance
or the scale, on navigation, and when the user opens or closes the
sidebar; otherwise the arrangement is kept. What was hidden for want of
room and what the user closed are kept apart (`Kept.by_user`), and more
room undoes only the first. The user drags the edge between the list and
the main pane, within their least widths, and the width is kept.

**Back** (`ui.backRequested()`, §11.3) closes an open sheet or drawer,
then goes up a level where the one shown took its parent's place, then
to the destination before, up to 16 of them.

**Short and small windows** *(`33-adaptive:11-short-windows`)*. Under
480 units high, `Room.short` is true, a `desktop` sidebar is `icons` at
most and the status bar joins the title's row. A destination with
`glance` shows that view in a `desktop` window narrower than `below[0]`
or shorter than `below[1]`, and returns to its panes as they were.

**Open beside** *(`33-adaptive:13-open-beside`)*. `openBeside` adds a
pane for another key next to the first, each with its own state. Where
they no longer fit they are tabs of one pane, and come apart again when
there is room.

**A fold** *(`33-adaptive:14-folds`)* that `separates` parts the panes
before any width is compared. Side by side, the navigation and the list
take the leading side and the main pane the other; with no list, the
main pane takes the larger side and supporting panes the other. Above
and below, the main pane is above and the rest below. No pane crosses
it. `Environment.sideOfFold(viewport: [2]f32, point: [2]f32) zui.Rect`
gives the side a point is on, or the whole viewport, which dialogs and
sheets keep to.

#### 19.19.5 The steady place

By touch and pointer, when an interaction, or content arriving by
itself, changes the page, what was pressed, its siblings and what is
used to flip through them stay where they are.

| | |
|---|---|
| **The cause** | a pointer's press and all that follows from it, however late; or content that arrives with no press |
| **Protected** | the steady group pressed (§8.3); without a press, the item under a resting pointer, else the first in view |
| **Held** | until the user scrolls it, the pointer leaves it or a touch lands elsewhere, focus moves by direction, or the page changes |
| **Exempt** | a window's own change, the on-screen keyboard included; a `touch` page replaced whole, whose back restores it exactly; what is meant to move things, such as a drag or a sort |

The core corrects what scrolls (§8.3). The shell keeps the rest by
design: a detail's room is reserved before it opens; no interaction
within a page chooses another arrangement, so none moves the navigation
or the list; and a supporting pane the user opens takes its reserved
room from the main pane's trailing side, or, where none is reserved,
opens over the page from the side away from the press. In `touch` it is
a sheet a third of the window high. A tapped map pin is therefore not
pushed aside: the map stays, the sheet opens short, and a swipe across
it, `swiped`, moves between pins. `go` and, where panes show one at a
time, `show` call `releasePlace`.

#### 19.19.6 The steady route

By direction, the screen may move and the route may not: a direction's
opposite goes back (§11.2). The navigation and each pane are focus
groups, so a pane entered again resumes where it was left. A pane that
appears takes no focus and is reached in the direction it appeared;
where panes show one at a time, `show` by a direction's input focuses
the pane shown, and back the element left. In `controller`, the shell
names what each button does along the bottom edge.

#### 19.19.7 Nothing is lost

Each pane hidden, by room, by the user, by a level or by another
destination, is kept by `ui.keepState` for as long as the shell is
declared: its scroll offsets, focus, carets and the application's own
slots. A selection and a draft's text are the application's data, which
the shell never touches.

#### 19.19.8 Taking over by hand

An application may use any part alone: `ui.idiom()` with a layout of its
own, `choose` with rectangles it places itself, `Element.steady` on its
own next and previous buttons, or `keepState` for its own tabs.

#### 19.19.9 Limits

| Capacity | Set by | Past it |
|---|---|---|
| destinations, panes of one, arrangements of an idiom | 16, 8, 8 | a compile error |
| panes whose state is kept | `max_kept_subtrees` | a compile error, since the shell knows its panes |
| the state they hold | `state_slots` | what fits is kept, and the frame reports it (§17.2) |
| one pane's keys open at once | `Pane.most_open`, at most 4 | `openBeside` returns false |
| destinations back remembers | 16 | the oldest is forgotten |
| moves the route remembers | 32 | the oldest is forgotten |

#### 19.19.10 Compile errors

The core's:

- `"zui: Config.idioms is empty; name at least one of .desktop, .touch and .controller"`;
- `"zui: Config.distances is empty; name at least one of .hand, .desk and .room"`;
- `"zui: Config.idioms includes .controller but Config.features.directional_focus is false"`;
- `"zui: keepState() needs Config.limits.max_kept_subtrees above 0"`;
- `"zui: releasePlace() needs Config.features.steady_place = true"`.

`zui_adaptive`'s:

- `"zui_adaptive: Shell needs a zui_widgets.Widgets(Ui, Skin), got u32"`;
- `"zui_adaptive: a shell needs at least one destination"`;
- `"zui_adaptive: a shell has at most 16 destinations, got 17"`;
- `` "zui_adaptive: destination `vessels` has no `title`" ``, and the
  same with `strategy` and `panes`;
- `` "zui_adaptive: destination `vessels` has unknown `pane`; it takes title, icon, strategy, panes and glance" ``;
- `` "zui_adaptive: destination `vessels` has no .main or .tile pane" ``;
- `` "zui_adaptive: destination `vessels` has 2 .list panes, but at most one" ``;
- `` "zui_adaptive: destination `vessels` has 9 panes, but at most 8" ``;
- `` "zui_adaptive: pane `vessels.list` must be a zui_adaptive.Pane, got u32" ``;
- `` "zui_adaptive: pane `vessels.list` has a least width of 320, above its ideal of 240" ``,
  and
  `` "zui_adaptive: pane `vessels.list` has an ideal width of 320, above its most of 240" ``;
- `` "zui_adaptive: pane `vessels.vessel` has a most_open of 5; it is 1 to 4" ``;
- `` "zui_adaptive: strategy `review` has no arrangement for .touch, which Config.idioms includes" ``;
- `` "zui_adaptive: strategy `review` has 9 arrangements for .desktop, but at most 8" ``;
- `"zui_adaptive: this shell keeps 4 panes, but Config.limits.max_kept_subtrees is 0"`,
  each pane counted `most_open` times;
- `` "zui_adaptive: openBeside() needs pane `vessels.history` to have a most_open above 1" ``,
  and the same with `paneFor()`;
- `` "zui_adaptive: glance() needs destination `vessels` to declare `glance`" ``.

#### 19.19.11 What it costs

An application that does not use it pays nothing: with the defaults of
§19.19.1 and no steady group, instruction counts are those of a build
without this section. A page of three panes whose arrangement is kept
costs under 1 µs a frame beyond the widgets its navigation declares, and
`choose`, which runs only when something changed, under 2 µs for eight
arrangements of eight panes. It allocates nothing. Both budgets are
provisional, and `33-adaptive:05-shell` measures them (§20.2).

---

## 20. Verification and budgets

### 20.1 Tests

- **Invariants**, on every test frame: children in the flow start inside
  their parent's content box, on each axis that does not scroll, but for
  a lone label centered over a box it is longer than (§8.2), which
  reaches as far past both ends to within a device step; grow siblings
  proportional to weight except where clamped; overflow only once every
  shrinkable child is at its minimum, and free space only once every
  growing child is at its max; no negative or NaN size; child lists that
  agree with the parent links and counts; commands in nondecreasing
  layer order, with clips balanced in each layer. These read only a
  `Frame`: `frame.sweep()` returns the first one broken, as a
  `SweepFailure` naming the invariant and the element or command, and
  with `features.safety_sweeps` `endFrame` runs it in any build and
  panics on a failure, naming the frame. Tests turn it on, so every test
  frame is swept.
- **Randomized trees** of 1–5,000 elements from a seed, through the
  invariants.
- **Golden layouts** with exact rectangles for every sizing rule, basis,
  aspect ratio, alignment, direction, wrap mode and floating option.
- **Allocation discipline:** every test runs with a failing allocator
  after `init`.
- **Against the reference.** The CPU reference (§13.6) is the oracle of
  every drawing: its renderer passes the renderer suite against its own
  reference at every scale, in SDR and half floats, and a deliberate
  mistake in each kind's drawing (a corner's radius, a border's width, a
  gradient's direction, a glyph's position, an image's sampling past its
  edges, a shadow's fade, the blend) fails it, naming that kind.
  `test-draw` draws the tour's frames in headless Chromium, with one
  sample a pixel and with four, and compares each pixel with the CPU
  reference's within the tolerance of the kinds that drew it; a full
  draw list or glyph atlas fails it.
- **Compile-error tests** for every message in this document.
- **Sources under ThreadSanitizer,** with many producers against a
  reader that swaps at random intervals, and on a single-threaded `Io`
  where every producer runs inline.
- **Replay:** a recorded session replays to identical commands without
  starting any work.
- **The test card** (`zui_test_card`): seven regions, each with an id,
  at 640×384 units, in seven scenes, each a pure function of its state,
  with no clock and no motion. Its headless test declares every scene on
  renderers that draw every optional command and none, in pixels and in
  cells, and finds a scene drawn after another the same as the scene
  held, its diagnostics clean and its text and focus ring meeting their
  contrast targets, and compares each scene, in pixels and in cells,
  with its committed snapshot,
  `apps/test_card/snapshots/<scene>.<placement>.txt`, exactly; every
  renderer's and host's `test-card` target draws each scene once with
  clean diagnostics; and the terminal's `test-card -- --dump --check`
  compares each scene's cells, their glyphs and colors, with
  `apps/test_card/snapshots/<scene>.terminal.txt`, exactly, on Linux,
  Windows and macOS.

### 20.2 Budgets

On one 2020-era desktop core at its base clock (the reference is an
i9-10900K at 3.7 GHz, Turbo Boost off and the `performance` governor,
the mode `bench-compare` measures in), so that a budget is judged on the
same clock as every comparison:

| Scenario | Budget |
|---|---|
| 4,096 boxes, depth 8: layout and emission | < 125 µs |
| 4,096 boxes, depth 8: declaration | < 69 µs |
| 1,000 texts of ~40 bytes, warm caches: layout and emission | < 150 µs |
| 4,096 boxes, depth 8: building primitives, 1,536 rectangles | < 25 µs |
| 1,000 texts of ~40 bytes, warm caches: building primitives, one for each glyph | < 150 µs |
| a primitive | 64 bytes; 72 with `ExtendedColor` |
| a frame with one atlas page and no image, material, backdrop blur or custom command | one batch |
| a segment *(provisional)* | one primitive, 64 bytes; 72 with `ExtendedColor` |
| a chart of 16 series of 2,000 points: building primitives *(provisional)* | < 150 µs |
| 500 node-graph edges: building primitives *(provisional)* | < 250 µs |
| 200 sparklines with their areas: building primitives *(provisional)* | < 150 µs |
| 300 icons of 4 outlines, warm atlas: building primitives *(provisional)* | < 15 µs |
| a trail of 1,000 points: building primitives *(provisional)* | < 10 µs |
| 100 shapes between elements: resolving anchors and building primitives *(provisional)* | < 40 µs |
| each of the six scenes of paths *(provisional)* | one batch |
| 133 pointer moves in one frame | one hover hit test per pointer |
| a frame with 10 idle sources | no more instructions than with none |
| a zone of `zui_profile` without counters, its begin and end recorded | < 20 ns |
| a page of 3 panes in `zui_adaptive`'s shell, its arrangement kept *(provisional)* | < 1 µs |
| choosing an arrangement: 8 arrangements, 8 panes *(provisional)* | < 2 µs |
| an idle application | 0% CPU |
| allocations after `init` | 0 |

The drawing stage's rows (§13.6) hold from `17-draw:02-scene-builder`,
which measures them. A box tree's primitives are a read of each command,
its clip and transform looked up and one record written, held to a fifth
of the tree's layout and emission, about 16 ns a rectangle. A text's are
a lookup of each glyph in a warm atlas and one record written, held to
the core's own time for the same text, under 4 ns a byte. Today a
rounded rectangle is 108 vertices built on the CPU; a primitive is one
record, and the GPU computes its pixels.

The shell's two rows are provisional until `33-adaptive:05-shell`
measures them (§19.19.11). The other rows marked provisional are the
paths' (§10.4, §13.6.2), proposed by `17-draw:10-vector-research` from
prototypes measured with Turbo Boost on, without the builder's lookups
of clips and transforms and without building bands, and await the
owner's approval; the six scenes are `draw/bench/vector_scenes.zig`'s,
built by `zig build bench-vector` in `draw/` at a scale of 1.
`17-draw:12-reference-paths` measures them in benchmarking mode, through
the scene builder with its lookups and the bands built, and confirms or
revises each before it holds; at its slice 4, in benchmarking mode, none
held, each 7 to 48 times over, and `17-draw:18-path-builder-speed` makes
them hold. The icons' row assumes each outline's mask kept in a warm
atlas, as a glyph is, so it is held by `17-draw:15-outline-icons`, which
keeps them there, and not by icons built into bands each frame. Beside
them, also provisional, `17-draw:13-gpu-paths` holds the GPU's time on
an RTX 2060 SUPER at a scale of 2: the chart under 0.25 ms, the
sparklines under 0.6 ms, the node graph under 0.5 ms, and the icons, the
trail and the shapes between elements each under 0.1 ms.

### 20.3 Measuring

- **`zig build bench`**, always ReleaseFast: the budget scenarios, deep
  and wide trees, a realistic document view, cold text on one thread and
  in parallel, a render thread against one thread, a renderer reading a
  frame of 1,000 labels' commands, timed as a phase of its own, and
  startup (`init`, `initBuffer`, first frames). It fails on any
  allocation after `init`, and reports each phase's fastest, median and
  95th-percentile frame, warning when a phase's frames fall into two
  clusters. `--core <n>` pins it to one core at a raised priority;
  `--machine-json <path>` records the machine's state; `--capabilities`
  lists the options it supports. `--list-scenarios` lists the scenarios,
  `--scenario <name>` (repeated) runs only those, and `--order-seed <n>`
  shuffles their order; startup scenarios always run last, since their
  page faults are part of what they time. `--counters` also counts each
  phase's cycles, instructions, branch misses, L1D read misses and
  last-level misses through Linux's `perf_event_open`, user mode only,
  keeping each event's fewest per frame, and refuses counts the kernel
  had to multiplex. The `ZUI_BENCH_LAYOUT_SEED` environment variable
  moves the stack by up to 4 KiB and each `Context`'s memory within 4
  KiB; the `-Dbench-layout-seed` build option moves every function by up
  to 4080 bytes. `--results-dir <dir>` writes the times with the machine
  they came from (OS and version, CPU, cores, caches, the target built
  for, the power settings and the commit) to
  `<dir>/<machine fingerprint>/<commit>.json`.
- **`zig build bench-report -- <dir> [<commit>]`** sets one commit's
  results from each machine side by side, each divided by that machine's
  box tree in the same phase, and names the scenarios whose relative
  cost differs most between machines.
- **`zig build bench-compare -- <base> [<head>]`** alternates two
  commits on one machine, pinned to one core after both are built,
  recording the machine's state before every run. It reports the median
  of the paired head/base ratios with a bootstrap 95% confidence
  interval (a fixed seed, 10,000 resamples), and calls a change only
  when the whole interval lies beyond that time's noise band.
  `--calibrate` measures the bands by comparing a commit with itself,
  and saves them for the machine's setup; without them, each band is 2%.
  Rounds continue until every interval is narrower than its target
  (`--target-width`, 1%, or the band if wider) or the time budget
  (`--time-budget`, 420 s) is spent; `--rounds` fixes their number.
  `--require-quiet` refuses to run while turbo is on. When both sides
  can, each round runs one scenario at a time, from each side's
  installed benchmark, in a new random order, alternating which side
  goes first from one scenario to the next; otherwise each round runs
  every scenario at once. The rounds take turns with `--layouts` layouts
  (3), fresh for each comparison: each a seed for the stack, the
  `Context` memory and, with each side built once per layout and in
  parallel, the code, plus on Linux a random length of padding in the
  environment. The interval resamples layouts and then the rounds within
  them, so a change that only moves code is not called.
  `--metric cycles` or `instructions` compares hardware counts instead
  of times.
- **`zig build counts`**, instruction counts under Callgrind for the
  single-threaded scenarios, from an executable always built for one CPU
  model without libc, over a fixed number of frames, so they are the
  same on every machine. CI fails on more than 2% growth over the parent
  commit. Beside each count, Callgrind's simulated I1, D1 and last-level
  cache misses and branch mispredictions, under a fixed cache geometry;
  they show the direction of a memory change and never fail the check.
  Wall-clock times on shared runners are reported, never compared.
- **Every feature that claims a speedup ships with its measurement,**
  and a feature whose win is not measured does not ship.

---

## 21. Build order

The order follows the dependencies of the design, not a calendar.

| Stage | Delivers | Done when |
|---|---|---|
| 1. Measure | instruction counts in CI, with simulated cache and branch misses; the tracer contract; comparisons of two commits pinned, one scenario at a time in a shuffled order, over several code and memory layouts, judged by confidence intervals against a calibrated noise band; hardware counters; results that record their machine | counts repeat exactly between runners; an off tracer leaves them unchanged; a commit compared with itself calls nothing, and a change that only moves code is not called |
| 2. The frame record *(the breaking change, made once)* | `Context(config)` with the text contract; `FrameRecord` with `now`, scale and zoom; input as events with the pointer table; the environment; `endFrame` that always returns a frame; `NextFrame`; sources in the core, `Status`, `Waker`; `zui_async`; `MeasureKey` with letter spacing; `TaskPool` deleted | the interaction, widget and testing suites pass on events; a click inside one frame is kept; the demo's thumbnail grid runs on `KeyedLoads` with no UI-thread wait and idles at 0% CPU; 100 loads between two frames cause one wake |
| 3. Contracts | renderer, host, surface; the generated command union and lowering; `zui_app`; conformance suites; the raylib adapter | every backend passes its suite and runs the demo through `zui_app` |
| 4. A native host | Windows, with the system material, per-monitor scale, lifecycle, clipboard and drop | the demo runs unchanged, passes the host suite, and idles at 0% CPU |
| 5. The wire | relay, replay, `zui_wire`, wire host and renderer, file watching as a source | a session replays to identical commands; the demo draws in another process |
| 6. Text and layout | string cache and fast path, segmentation, grow basis, aspect ratio, natural sizes, floating options, right-to-left, wrap, static styles | goldens for each; warm text within its budget; no other budget regresses |
| 7. Gestures | intents, gesture arbitration, momentum, custom recognizers, drag and drop | the nested-gesture scenes: a carousel in a list, a pinch starting on a list inside a map, a lasso module against a map's pan |
| 8. Effects | optional commands, lowering, transforms with hit inversion, materials, `ExtendedColor` | lowering tested for each; one renderer draws each; HDR white brighter than SDR on the Windows host |
| 9. Seeing the UI | `zui_debug`, semantics with accessibility actions, safety sweeps, the demo in a browser | the Windows host bridges semantics to UI Automation |
| 10. Reach | Linux and web hosts; services; window decorations; many windows | each host passes its suite and runs the demo unchanged |
| 11. Polish | `zui_motion` and exit ghosts; the design system: its vocabulary and appearance contract, `zui_design`, the type scale, corner shapes and nested corners, the system's accent, the default design, its components, `zui_widgets_data` and `zui_widgets_views`, the audit, permutations and the review; appearance from factors and bases: the look as `zui.design.Factors`, designs and densities as names for them, every color computed from the page, the accent and dials for contrast and transparency, a page the user chooses, surfaces by kind with chrome and alternate rows, border width, pinned colors, a design from an accent alone, and `zui_appearance`'s settings; full text editing with IME; `zui_color`, `zui_icons`, skins and theme packs; samples and the template | each with `zui_testing` coverage; every widget meets §18.4 in every theme, contrast and density; at today's settings every shipped design resolves to the colors it had before its colors came from bases; the tour's settings are `zui_appearance`'s panels; IME on Windows |
| 15. Charter *(wave 0)* | the scope, the layers and these stages in the spec; the plan's items in the roadmap; a module graph in place of the rule that a module imports only its own directory and `zui` | the spec, the architecture and the roadmap name every layer, stage and item; an import outside a module's declared graph fails the build |
| 16. Defects *(wave 0)* | the limits the core does not yet keep; the Windows, Linux and terminal hosts' lost, stranded and doubled events and settings; the glyph atlas until stage 12 replaces it | a frame past `max_render_commands` sweeps clean; a pinch on a custom recognizer zooms once it declines; the terminal is restored after a signal or a panic; one oversize glyph costs only itself |
| 17. Drawing *(waves 1, 2 and 6)* | `zui_draw`: the primitives and each shape's coverage in the spec (§13.6), the scene builder, the CPU reference, conformance against the reference, every renderer on the stage; effects on it; a larger vocabulary: group opacity, rounded and rotated clips, more gradients, image source rectangles; a color filter over every pixel drawn, or all but what an application marks exempt; lines, curves, shapes and trails as paths, after research into how to draw them and whether shapes anchored between elements are worth having | every pixel on every target comes through `zui_draw`; the reference's pixels are identical on every machine and optimize mode; the renderer suite compares with it at scales of 1, 1.25, 1.5 and 2; no file calls sokol_gl, and raylib is gone |
| 18. The GPU *(waves 2 and 3; WebGPU after stage 20)* | `zui_gpu`: the contract, one set of shaders in every language a backend needs, and zui's own backends for Direct3D, OpenGL and OpenGL ES, WebGL 2, Vulkan and WebGPU; sokol retired | each backend passes the suite against the reference; a renderer built with two backends starts the second when the first fails; no sokol anywhere in the repository |
| 19. Presentation *(waves 2 and 3; damage after stage 20)* | the present contract: a surface as an id, a pixel size, a scale, a format and a present path; a frame clock for each surface; `zui_app` running frames by it; every host keeping time and owning its commit; loss and resize as ordinary events; damage; a scale for each axis, so a terminal snaps to cells | an animation draws one frame for each display refresh on each host, two windows on displays of different rates each run at their own, and an idle application uses no CPU; a removed device is recovered with its state; a blinking caret redraws its own rectangle |
| 20. Input *(wave 4; the second breaking change, made once)* | the larger vocabulary, designed once: modifiers and every button on a pointer, the wheel's unit and phase, composition, a text-input session, a physical key beside the logical one, gamepads, redraw, insets, window operations, popup surfaces, pointer lock, requests recorded in the frame, the semantics accessibility needs; the core, the modules, the wire and every host adopting it | the spec maps every event, request and semantic node to its facility on Windows, Wayland, X11, the web, Android and iOS; a recorded session replays to the same commands; text composed in an IME is shown at the caret on every desktop host and the web |
| 21. Windowing *(waves 4 and 6)* | window operations, popup surfaces, touch and pen on native hosts, input for games; Wayland and X11 on zui's own wire, presenting their own buffers; nothing linked but libc on Linux; the terminal's cells: grapheme clusters, widths, attributes and color depths; data in and out beyond text | a menu at a window's edge extends past it; a pan, a pinch and a long press work on a touch screen on Windows and Wayland; the Linux host passes its suite with no libwayland-client, xcb or Xlib in the build, and cross-compiles with no sysroot |
| 12. Text *(zui's own face in wave 1; the rest in wave 5)* | zui's own face, parsing and rasterizing in Zig; the text contract shaping once, its run carried by the command beside its bytes; an atlas with eviction and subpixel positions; shaping; bidirectional and complex scripts; fallback and the system's fonts | stb_truetype is gone; no renderer walks codepoints; kerned pairs and ligatures draw; Unicode's segmentation, line-breaking and bidirectional conformance files pass; a character an installed font has is never a missing-glyph box |
| 22. The web *(wave 6)* | one way to run in a browser, the web host; a single-threaded build; text entry on the browser's own facility; an address and a document | the template project runs in a browser through `zui_web` as a dependency; the tour runs from a plain static server; a phone's keyboard types, corrects and deletes; back and forward move through an application's states |
| 23. Accessibility *(wave 6; its semantics before stage 29)* | semantics that say enough, sent as changes; bridges on Linux and the web; the Windows bridge completed | every widget reports its true role; Orca, a browser's screen reader and Narrator each read and operate the accessibility example; unchanged semantics hand a host nothing |
| 24. Mobile *(wave 6)* | Android and iOS hosts, pushed, on the contracts of stages 19 and 20 unchanged | the tour runs on each, survives the background with its state, and takes the system keyboard's typing |
| 25. Audio *(any time after stage 15)* | an audio contract: an output device that asks for buffers on its own thread, a mixer as a module, and a backend on each platform's own audio API | a sample plays a sound in response to a click on Windows, Linux and the web; nothing on the audio thread allocates or waits |
| 14. Metal *(wave 6)* | zui's own Metal backend, compiled and type-checked on CI's macOS runners from stage 18's shaders on | it passes the suite against the reference on a Mac, and the macOS host draws the tour through it |
| 26. Profiling *(added after the plan; its collector after wave 1)* | `zui_profile`: zones from zui and the application into fixed per-thread buffers, I/O and waits through a wrapping `Io`, hardware counters and sampling; a raw trace kept, analyzed after the run into a report for a person and a JSON report and queries for an agent; a steady machine and its restoring; a viewer on zui; startup and closing; scripted and guided runs | an injected slow function, a blocking read on the UI thread, a cache-hostile loop and a slow close each lead both reports with their source location; the collector's cost per zone is within its budget and stated in the report |
| 27. Localization *(added after the plan)* | `zui_locale`: catalogs checked at comptime, plurals, numbers and dates by the locale, a pseudo-locale, the tour in a right-to-left language and a complex script | a missing or mismatched message is a compile error; the tour passes its checks in each language; nothing is allocated after `init` |
| 28. Content drawn elsewhere *(added after the plan; beside stages 18, 19 and 21)* | an element whose pixels another thread, process or GPU queue draws, composited by a texture shared on one device, GPU memory shared between processes, or a layer the system composites, the path chosen by what the platform offers and reported | a minimap from another thread and another process draws in a layout over a game's frame through each path its platform has, and a stalled producer leaves the UI's frame times unchanged |
| 29. Agents in development *(added after the plan; after stage 20)* | `zui_agent` and `zui-agent`: an agent attached to any application on `zui_app` in development, with or without a window; views of a frame from the outline of its semantics to its pixels, what each action changed and the frame's problems; actions by semantics, by element and as raw input; a clock the agent steps; scripts and their exports; explanations of a missed press and of a size; what an application offers an agent; an audit with shrunk scripts; MCP tools; the web host; going back and bisecting | an agent with no display drives the tour by role and label through MCP alone, waits without sleeping, and exports a session that replays as a script and as a test; the audit finds the test card's injected defects with shrunk scripts; a release build contains none of it |
| 30. Agents for users *(added after the plan; on stage 29, after stage 12)* | `zui_assist`: what an application exposes to an agent and what its user grants; plans that, once approved, run as scripts and stop when they no longer hold; confirmations and interrupts an agent cannot reach; a journal that undoes any run, or takes back any piece of it, for days; a model contract and an application's own actions; a user's own agent, paired | a sample shows a paired agent kept to its grant, a plan run as shown and one stopped by a changed precondition, a run paused three ways, an irreversible step asking for itself, and one item taken back seven days later |
| 31. Sharing the GPU with a program's compute *(added after the plan; beside stages 18, 19 and 28)* | zui on a device the program made, submitting only to its own queue and waiting only on its own work; its queue's priority and its device memory; its GPU time and each frame's budget; its passes recorded into the program's frame; streams a compute kernel writes; the threads it runs on; a lost adopted device replaced by the program | a sample's simulation runs on its own queues of a device zui adopted, with zui drawn into its frame and a stream a kernel writes, on Direct3D 12 and Vulkan; zui never waits on the simulation's queue before it stops; each frame's budget reports zui's CPU and GPU time |
| 32. Live frame statistics *(added after the plan; after stage 20)* | `zui_stats`: each frame's phases, counts, reasons and diagnostics written by `zui_app`, only in a build that declares them, into a ring of shared memory that never makes the application wait; the renderer's statistics through a contract; the ring announced by each host and found by `zui-stats`, a viewer in another process that draws it on its own clock, on Linux, Windows and the web; a key combination that opens the viewer; no performance readout drawn in any application | instruction counts identical with statistics off, and their cost per frame within the budget the spec states with them on; the viewer finds the tour unasked on each target and shows each frame within a display frame of its arrival, and how long the tour has been idle |
| 33. Adaptive applications *(added after the plan; its spec within stage 20, the rest after stage 21's touch and game input)* | `zui_adaptive`: an application's destinations and panes declared once and arranged by idiom (`desktop`, `touch`, `controller`), strategy and space, where space never changes behaviour; what the user pressed held still while content changes around it; focus by direction whose opposite goes back; the state of hidden panes kept; components that adapt; short, small and ultrawide windows; folds; a device lab | every screen of the tour, with no size or device named in its code, passes every profile of the device lab; a desktop window 400 units wide still behaves as a desktop application; flipping through fifty items never moves the list |
| 34. Agents that build applications *(added after the plan)* | an app made from tested parts by `zig build new` and `zig build add`; guides and skills for coding agents outside the repository, whose examples are compiled code; what measures them | an agent given only a brief and zui's address makes an app that passes its checks in every view, on two vendors' agents |
| 35. The inspector *(added after the plan)* | `zui_debug` in a window of its own, built from zui's components: a tree that starts closed, the element under the pointer described in a place that does not move, marks over the application's window, an element found from the page, elements copied for a person or an agent | the inspector opens beside any application on `zui_app` in development; an agent given only what was copied finds the code that declared the element; a build without it is unchanged |
| 36. Selection *(added after the plan)* | text selected and copied wherever an element opts in; several things selected by dragging around them, and by keyboard | both work with a pointer, a finger and the keyboard, over content not on screen; an application that declares neither pays nothing |
| 37. Key bindings *(added after the plan)* | actions an application names, contexts tied to its tree in which they hold, labels that follow, and keys its user changes, for zui's widgets too | one press runs one action wherever the focus is; a changed key is shown everywhere; two actions on one key in one context do not compile |
| Later | docking, a grid layout, layout islands, static subtrees, SIMD | only with a measured win or a demonstrated need |
| Set aside | the macOS host, and macOS's counters, skin and IME; the contracts keep their macOS shapes (the `cocoa` surface, vibrancy), and the GPU contract is written with Metal's model in view | not built until macOS is taken up, but for stage 14's Metal backend, which CI compiles |

Stages 12 and 14 to 25 are the platform plan, through which zui comes to
own its windowing, its GPU backends, its drawing and its text. They are
listed in the order of its waves, numbered from 0, and a stage's items
may start when everything they depend on is done, so stages of one wave
overlap. Stage 11 continues beside them, but its rich text and its text
editing wait for stages 12 and 20, and its pixel hashes are redone on
stage 17's reference. Stages 26 to 34 were added after the plan, each
starting when what it builds on is done.

Three rules hold throughout:

- **Two breaking changes, each made once.** The first set the shape of
  the record, the context's parameters and the contracts in stages 2 and
  3, before any host or wire format froze it. The second is stage 20:
  everything that changes the record, the events, the host requests, the
  semantics and the wire lands as one designed change
  (`20-input:01-contract`), and nothing changes them piecemeal before
  it.
- **A module before core.** A feature that can be built on the public
  API is; the core gains only what a module proves it cannot do without.
- **Bridge, then replace.** Every stage leaves every target running.
  What a stage replaces stays until its replacement passes the same
  checks, and then leaves in the same item, with its build steps, its CI
  legs and its documents.

---

## 22. Open questions

A question that would change this document is listed here until it is
settled, and its outcome is recorded in `docs/roadmap/decisions.md`.

1. **Memory reserved when it is first needed.** Whether §1's single
   reservation fixed at compile time, and the renderers' and hosts'
   atlases, tables, staging and buffers, become pools declared at
   comptime with nothing by default, or reserved once at first use and
   never grown. A content stream's memory is settled (§16.9.4); a frame
   allocates nothing either way. Settled by
   `28-embed:08-memory-on-demand` (`docs/roadmap/decisions.md`, *Open*).

2. **One corner system.** Whether §18.7's shapes and rules become one
   system in one place: any corner shape, zui's beside an application's
   own; no corner shapes paying nothing; and one rule set for size,
   nesting and fit. The rules this section states for nesting, a full
   radius and a chamfer's cut are the interim until it is settled by
   `11-polish:101-corner-system` (`docs/roadmap/decisions.md`, *Open*).

3. **What the inspector knows beyond the frame.** Whether §19.7 gives
   the source line that declared an element, and the application's log,
   output and errors. Settled by `35-inspector:07-source-locations` and
   `35-inspector:08-stream-capture` (`docs/roadmap/decisions.md`,
   *Open*).

4. **What a window shows before its first frame.** Whether §16.3's
   window is shown with its first present, painted in the page's color,
   or opened on a frame of its own. Settled by
   `16-defects:113-blank-window-at-launch` (`docs/roadmap/decisions.md`,
   *Open*).

5. **What a color adjustment changes.** Whether §18.4's adjustment moves
   every resolved color, a user's chosen ones among them, or the status
   roles alone. Settled by `11-polish:110-adjust-every-color`
   (`docs/roadmap/decisions.md`, *Open*).

6. **Text selected outside a field.** What opts in, how far a selection
   runs, what is copied, and what the frame must answer about its lines
   (§9.4, §11.4). Settled by `36-selection:01-text-selection`
   (`docs/roadmap/decisions.md`, *Open*).

7. **Key bindings.** Actions, the contexts they hold in, which wins, and
   whether the widgets' own keys (§11.3, §19.2) are bindings. Settled by
   `37-key-bindings:01-design` (`docs/roadmap/decisions.md`, *Open*).

8. **How contrast is kept.** Which of §18.4's targets hold for zui's own
   designs, for an application's colors and for the user's setting; what
   is refused, reported or repaired, and when; and whether a user's
   setting reaches every color drawn, `.unchecked` and raw ones among
   them. Settled by `11-polish:114-contrast-balance`
   (`docs/roadmap/decisions.md`, *Open*).

9. **The controls every application gives its users.** Whether an
   application shows zui's settings unless it says otherwise, in what
   form and where, and what it must write to leave them out (§18.10,
   §19.17). Settled by `11-polish:115-user-settings-button`
   (`docs/roadmap/decisions.md`, *Open*).

10. **A control beneath a scrollbar.** What becomes of an interactive
    element that lies under a scroll area's strip, which takes the
    pointer whether or not it is drawn. Settled by
    `11-polish:116-controls-under-scrollbar`
    (`docs/roadmap/decisions.md`, *Open*).
