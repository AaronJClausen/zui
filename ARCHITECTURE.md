# Architecture

SPEC.md is the contract. This document is the map: which layer holds
each part of an application built on zui, how the parts meet at the
frame boundary, and how today's code becomes what the spec describes.
ROADMAP.md says when each part is built.

## 1. The layers

| Layer | Holds | Rule that keeps it in bounds |
|---|---|---|
| **Core** (`zui`) | layout, interaction, state, the frame boundary, sources and demand, the vocabulary, tweens and springs, every contract and its checks | no OS calls, no drawing, no threads but the `Io` it is given; the same behavior on every target |
| **Modules** (`zui_*`, in `core/`) | default sources, widgets, reflection, testing, tracing, the app runner, wire, debug, motion, color, icons | the public API only, enforced by the module boundary (SPEC.md §3.3) |
| **Draw** (`zui_draw`, `draw/`) | a frame's commands turned into primitives and batches for every output that draws pixels, the CPU reference that executes them exactly, and its renderer for `offscreen` surfaces; today no window's renderer draws through it, and each does this by itself | pure Zig for every target the core builds for; memory fixed at `init`; the one consumer of commands for pixels |
| **GPU** (`zui_gpu`, `gpu/`) | the GPU contract: devices, swapchains, buffers, textures, a fixed list of pipelines, passes, read-back and the device's capabilities; a set of backends of which the first to start is kept; images and materials as zui's handles; a recording backend with no GPU; a backend for each API *(planned: `18-gpu:03-direct3d` to `18-gpu:07-webgpu`)*; today sokol_gfx also draws, under the sokol renderer | implement the GPU contract; only the backends a build names compile; drivers are loaded at run time |
| **Text** (`text/`) | what font systems and renderers share (`zui_glyphs`: the one layout of a run into positioned glyphs, the placement a renderer declares, the atlas), font systems (`zui_truetype`), typefaces (`zui_fonts`); zui's own face reads and rasterizes fonts in Zig; its shaper and atlas replace the pen in stage 12 | a font system implements the text contract and lays text out through `zui_glyphs`; it never imports a renderer, and core never imports it |
| **Renderers** | drawing, images, materials, and text where `zui_glyphs` lays it out; today the GPU and CPU renderers, the page's renderer on the GPU renderer, and one per library (sokol, the terminal), planned one per output family (GPU, CPU, cells, wire) on `zui_draw` | implement the renderer contract; never import a host or a font system |
| **Hosts** | windows and surfaces, the event loop, OS events and services, frame pacing, the accessibility bridge; planned: a frame clock for each surface (stage 19), the larger input vocabulary (stage 20), zui's own Wayland and X11 wire (stage 21), mobile (stage 24) | implement the host contract; never import a renderer; no adapter hosts |
| **Audio** *(planned: `25-audio:01-audio`)* | an output device that asks for buffers on its own thread, a mixer as a module, and a backend on each platform's own audio API | implement the audio contract; nothing on the audio thread allocates or waits |
| **Theme packs** | OS design languages | skins: data only |
| **Apps** (`apps/`) | the tour (`zui_tour`) and the test card (`zui_test_card`), which every renderer's and host's `tour` and `test-card` targets run, and the appearance review (`zui_review`), which the native host's and the web host's `review` targets run | zui, its modules, `zui_glyphs` and `zui_fonts` only, and the review `zui_draw`, whose CPU reference draws the workbench's images; never a renderer, host or font system, which a target names |

Today:

```
                          application
                               │
                    zui_app (optional runner)
              ┌────────────────┼─────────────────┐
            host               │              renderer
   (native, wire)              │      (sokol, web, wire)
              └───────┬────────┴────────┬────────┘
                      │                 │
        modules: async, widgets,     zui_wire
        motion, debug, color, ...       │
                      └────────┬────────┘
                               │
                           zui core
           (engine, vocabulary, contracts and their checks)
```

Planned, by SPEC.md §3.1 and stages 12 and 14 to 25 of §21:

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

- **Dependencies point one way.** The core depends on nothing. A
  renderer that imports `zui` only for its vocabulary pays nothing for
  the engine, because Zig analyzes only what is used, so there is no
  separate types package.
- **Hosts and renderers meet at one type,** `zui.Surface`.
- **The composition root** is the application or `zui_app`, the only
  place that names a concrete host and renderer.
- **Every default is replaceable.** Nothing in the core names a module,
  so an application can swap `zui_async` for its own sources,
  `zui_widgets` for its own controls, or `zui_app` for its own loop, and
  keep the rest.

## 2. The frame boundary

```
Frame = endFrame(declare(beginFrame(state, FrameRecord, Sources)))
```

| Inbound: the `FrameRecord`, applied at `beginFrame` | Outbound: the `Frame`, produced by `endFrame` |
|---|---|
| `params`: `now`, viewport, scale, zoom | render commands, generated for this renderer |
| `events`, in arrival order: pointers, wheel, keys, text, composition, OS gestures, accessibility actions, environment changes, dropped files, lifecycle | hit regions and chrome regions |
| source deliveries: each field of `Sources` swapped, or injected from a recorded record | semantics |
| | host requests: cursor, IME area |
| | diagnostics: limits, refusals, lowerings |
| | after the frame: demand (`framesSinceRead`, keys asked) and `nextFrame(sources)` |

Nothing crosses in between. That is what makes relay, replay, testing
and remote rendering the same mechanism: each is a producer or consumer
of one of those two values.

- **A recorder, a network link and a test driver** are all listeners on
  `relayTo` or producers of records.
- **Replay drives declaration only.** No loader runs, so replay does no
  real I/O.
- **The application keeps its side** by reading the outside world only
  through the record and its sources (SPEC.md §6.8).

## 3. One frame across the layers

```
host.zuiPoll ──► FrameRecord ──► ui.beginFrame(record, &sources)
                                    │  take an arena (the only wait)
                                    │  evict state, apply events
                                    │  swap or inject each source
                                    │  relay
                                    ▼
                          app declares (reads sources → demand)
                                    │
                                    ▼
                               ui.endFrame ──► *const Frame
                                    │              │
           ┌────────────────────────┤              ├──► renderer.zuiSubmit (any thread) ──► ui.release
           │                        │              └──► host.zuiApply(frame.requests())
           ▼                        ▼
   app loader: demand → work   ui.nextFrame() ──► host.zuiWait, or the
   (starts, abandons, releases      ▲              platform's next callback,
    on the app's own Io)            │              or the application's loop
           │                        │
           └── producers publish ───┴── Waker.wake (sticky)
```

The loader runs after `endFrame`, so it sees the demand of the frame
just declared, and before the wait, so work it starts can end that wait.
Everything above the wait is one turn, `zui_app.Session.step()`, which
never blocks. Who waits is the host's loop half: `run` waits in
`zuiWait`; a host that declares `zuiRun` schedules the next turn on the
platform's loop and calls it through a `zui.Driver`; on a host with
neither, the application's own loop steps the `Session`.

## 4. The contracts at a glance

Every contract is a set of `zui`-prefixed declarations, checked once at
comptime with exact messages. An unknown `zui`-prefixed declaration is a
compile error, so a misspelled optional member never goes unnoticed. The
only plain names are types the application uses directly: a source's
`Delivery` and `View`, and a renderer's payload types (SPEC.md §16.1).

| Contract | Implemented by | Required | Optional | SPEC.md |
|---|---|---|---|---|
| Text | a font system, such as `zui_truetype.Text` | `zuiMeasure` | `zuiSegment`, `zui_thread_safe`, `zuiFingerprint` | §9.4 |
| Source | `zui_async` or the application | `Delivery`, `View`, `zuiSwap`, `zuiView`, `zuiDelivery`, `zuiInject` | `zuiPending`, `zuiEndFrame`, `zuiRefusedCount` | §14.2 |
| Renderer | a renderer | `zuiSubmit`, `zui_surfaces` | `zui_commands`, `zui_extended_color`, `zui_render_thread`, payload types, `zuiAttachSurface` with `zuiDetachSurface`, `zui_present_paths` | §16.2 |
| Host | a host | the window half: `zuiPoll`, which never blocks or presents, `zuiWaker`, `zuiSurface`, `zuiApply`, `zui_surfaces` | at most one call of the loop half, `zuiWait` (pulled) or `zuiRun` (pushed, handed a `zui.Driver`), neither for a host the application steps; `zui_capabilities`, `zuiOpenWindow` and `zuiCloseWindow` (exactly when `.many`), `zuiSemantics`, `zuiChromeRegions`, `zui_present_paths`, the frame clock `zuiFrameClock` with `zuiPresenting`, services (`zuiClipboard`, `zuiNotifications`, `zuiFileDialogs`, `zuiOpenUrl`, `zuiMenus`, `zuiFileWatch`), each a struct of functions whose types are checked | §16.3 |
| Tracer | a profiler binding | `zuiBegin`, `zuiEnd` | | §16.5 |
| Application | the application, run by `zui_app.run` or stepped as a `zui_app.Session` | `Host`, `Renderer`, `zuiDeclare` | `Text`, `zuiRecord`, `zuiObserve`, `zuiLoader`, `init`, `deinit`; with many windows, `zuiDeclare` and each hook take the window, and `zuiSources`, `zuiWindowClosed` | §19.5 |
| Skin | a theme pack or the application | `zuiStyle` | | §16.7 |
| Wire payload | an application type with pointers | `zuiSerialize`, `zuiDeserialize` | | §19.6 |
| GPU | a backend of `zui_gpu`: today the recording backend, OpenGL 3.3 and OpenGL ES 3.0 offscreen and in Wayland and X11 windows, Direct3D 12 offscreen, WebGL 2 offscreen in a page, and Vulkan 1.3 offscreen and in Wayland and X11 windows; planned WebGPU, Metal | `zui_api`, `zui_surfaces`, `zuiStart`, `zuiStop`, `zuiCapabilities`, `zuiCreatePipeline`, the textures', buffers' and swapchains' calls, `zuiExecute`, `zuiPresent`, `zuiReadTexture`, each of exactly its type, checked by `zui.checkGpu(Backend, zui_gpu)` | `zui_render_thread`; `zui_sharing`, with `zuiCreateFence`, `zuiDestroyFence` and `zuiFenceCompleted` exactly when `.within_device`, `zuiExport` and `zuiImport` exactly when `.across_processes` | §16.8 |
| Audio *(planned)* | an output device on a platform's audio API | written by `25-audio:01-audio` | | |

The plan changes these contracts, each written into SPEC.md by the first
item of its group before any code builds on it:

| Contract | Today | Planned | Item |
|---|---|---|---|
| Text | `zuiMeasure`, additive; drawing fixed to a per-codepoint pen | measuring and shaping; a shaped run cached and carried by the command; caret queries; fallback | `12-font-system:03-runs-and-atlas`; fallback, `12-font-system:06-system-font-fallback` |
| Renderer | `zuiSubmit(surface, frame)`, one implementation per library | one per output family (GPU, CPU, cells, wire), each on `zui_draw` | `17-draw:02-scene-builder`, `18-gpu:01-contract` |
| GPU | written (§16.8), with a recording backend and no real one | device, swapchain, resources, a fixed pipeline list, read-back, capabilities reported at run time | `18-gpu:01-contract` |
| Surface | a window's id, pixel size, scale, format and present path; no host lends buffers or places a child surface | the same, with buffers a host lends and child surfaces placed in a window's | `19-present:01-contract`, `28-embed:01-embedding-in-spec` |
| Host | a window half and a loop half; cursor and caret requests | the same halves, with a frame clock, presentation feedback, window operations, popups and a text-input session | `19-present:01-contract`, `20-input:01-contract` |
| Record | pointers, wheel, keys, text, environment, lifecycle, actions | modifiers, units and phases, composition, physical keys, touch and pen on every host, gamepads, redraw, insets | `20-input:01-contract` |
| Semantics | the whole list every frame, on one host | more roles, text and live regions, sent as changes, on every host | `20-input:01-contract`, `23-accessibility:01-semantics` |

**Proving a contract takes two implementations.** Each has a conformance
suite in `zui_testing` that every implementation runs in its package's
CI job. The host and renderer contracts were proven by an adapter before
a native implementation (the raylib adapter, then the Windows host); the
adapter left with raylib (`17-draw:05-renderers-on-draw`). The GPU
contract is proven by the CPU reference's side and one real backend
before the others are written, and the present contract by two hosts. An
implementation's harness keeps only what is its own: its window, its
renderer or host, and how it reads a frame back or makes the OS report
an event. What harnesses share is `zui_testing`'s: `ReadBack`, a frame
read back in either row order, which answers the suite's `pixel` and
`extendedPixel`, and `PolledRecord`, the record a host's own tests poll
into. A host runs the suite of its loop half: `expectHostConforms` for
one zui waits on, `expectPushedHostConforms` for one whose platform runs
the loop, and `expectSteppedHostConforms` for one its application steps.

**What happens when something is missing** follows one table (SPEC.md
§16.6): what zui needs is a compile error; what zui uses quietly falls
back to a documented default; what the application asks for by name is a
compile error at the call unless guarded by `has_*`; what only this
machine lacks is a returned status. `zui_app` and the inspector list
every fallback in effect.

## 5. Threads

| Thread | Runs | Waits for |
|---|---|---|
| the host's main thread | the event loop, and declaration by default (macOS requires the loop there) | `zuiWait(nextFrame)` on a pulled host, the platform's loop on a pushed one; a free arena in `beginFrame`, which a step on a host that is not waited on never waits for |
| a render thread, optional | `zuiSubmit`, then `release` | nothing of zui's |
| producers, on the application's `Io` | the application's work; they publish into sources and wake | nothing of zui's; a full source refuses |
| zui's measuring tasks | cold text, with `zui_thread_safe` text | nothing |
| signal handlers | set an atomic flag and wake; the lifecycle event arrives in the next record | nothing |

zui runs no application code on another thread, and nothing on the UI
thread waits for application work.

## 6. Where each feature lives

The stage is the one in SPEC.md §21 that builds it.

| Feature | Lives in | Stage |
|---|---|---|
| instruction counts, trace zones | CI; the tracer contract in the core; the Tracy binding in `zui_tracy` | 1 |
| hardware counters | `core/bench/counters.zig`, through Linux's `perf_event_open`; read by `bench --counters` and `bench-compare --metric`, never by the core | 1 |
| trustworthy times: pinned runs, shuffled scenarios, random code and memory layouts, intervals against a noise band; simulated misses; machines side by side | `core/bench/` (`machine.zig`, `statistics.zig`, `compare.zig`, `counts.zig`, `report.zig`), never the core | 1, redone after 7 |
| frame record, time as an instant, scale and zoom | core | 2 |
| input as events, many pointers, environment | host reports; core applies | 2 |
| outside data, demand, `Status`, `Waker` | core contract; default sources in `zui_async` | 2 |
| letter spacing | core's `MeasureKey`; `zui_glyphs`' layout places it, for the font system's measuring and the renderers' drawing | 2 |
| renderer and host contracts, surfaces | core vocabulary and checks | 3 |
| optional commands and their lowering | core emits and lowers; renderers draw | 3, 8 |
| the standard loop, capabilities and fallbacks | `zui_app` | 3 |
| system materials (Mica, vibrancy) | host asks the OS; renderer clears to transparent | 4 |
| per-monitor scale, lifecycle, signals | host, as record parameters and events | 4 |
| relay, replay, remote rendering | core relay and the `wire` surface kind; `zui_wire`'s encoding, wire host, wire renderer and client; `zui_testing`'s `Recording` and `Driver.replay` | 5 |
| hot reload of themes and assets | a file-watching source from the host, plus `zui_debug` | 5 |
| whole-string text cache, line-break segmentation | core caches; segmentation through the text contract | 6 |
| grow basis, aspect ratio, right-to-left, wrap, floating options | core layout | 6 |
| dividers, images' tint and corner radius | core emission; renderers draw them | 6 |
| static styles | core | 6 |
| gestures, intents, momentum, drag and drop | core arbitration; custom recognizers in modules | 7 |
| gradients, shadows, blur, transforms, materials, HDR | core commands and lowering; renderers draw; host reports headroom | 8 |
| inspector | `zui_debug` over `Frame.inspect` | 9 |
| accessibility | core semantics and actions; `zui_widgets` declares each control's; host bridges to the platform API | 9 |
| safety sweeps | core, over a finished frame; `endFrame` runs them behind `features.safety_sweeps` | 9 |
| the demo in a browser | `zui_web` in `hosts/web/`: the application in a Web Worker, its frames drawn by a thin client over `zui_wire` through `zui_webgl` in `renderers/webgl/` | 9 |
| Linux and web hosts; many windows | `zui_host` in `hosts/native/`, and `zui_web` in `hosts/web/`; one `Context` per window, each made and declared through `zui_app`, and one renderer with a surface per window | 10 |
| the macOS host | `zui_host`, as the others; only its contract shapes exist (the `cocoa` surface, vibrancy as the system material), as stubs | set aside |
| who owns the loop: one turn that never blocks, pulled, pushed or stepped, and surfaces a platform takes away | `zui_app.Session.step`; the host contract's loop half, `zuiWait` or `zuiRun` and `zui.Driver`, in the core; `zui_testing`'s suite for each loop half | 10 |
| window decorations: a custom title bar the OS still moves, resizes and snaps | chrome regions in the core, beside the frame, behind `features.chrome_regions`; `zui_app` hands them to the host's `zuiChromeRegions`; each host answers its window manager | 10 |
| host services: the clipboard, notifications, file dialogs, opening URLs, menus | the core's vocabulary and checks (`core/src/services.zig`); `zui_app.ServicesOf`'s guards; each host implements them, answering into a source the application chooses | 10 |
| motion and exit animations | tweens and springs in the core (`zui.motion`: `Easing`, `TweenOptions`, `SpringOptions`, `tween`, `spring`), over `state` and `dt`, so the widgets reach them, and re-exported by `zui_motion`; the design's motion in `Design.motion` and `Tokens.motion`, copied by `zui_design.resolve`; ghost buffer in the core, for exit animations | 11 |
| text editing and IME | `zui_widgets`; composition events and the IME area from the core | 11 |
| color spaces, palettes, icons | `zui_color`'s OKLab, OKLCH and HSL, mixing, ramps and lightness scales, gamut-mapped by chroma and usable at comptime; `zui_icons`' `Name`s of the bundled Tabler Icons, each its codepoint, `utf8` to draw one as text, and `tabler`, the design's `IconSet`; the components' `Icon`s, `Design.icons` and `Design.type.fonts.icons`, and `Tokens.icon` in the core (`zui.design`), so the widgets reach an icon without importing `zui_icons` | 11 |
| the design vocabulary: roles, tiers, `Design`, `Tokens`, the appearance contract and its check | core (`zui.design`) | 11 |
| tokens from seeds and preferences: palettes, contrast solving, color adjustment, density, the type scale; the audit and the permutations | `zui_design`: `Preferences.from` the environment and the user's choices, and `resolve(design, preferences, *Tokens)`, which allocates nothing and runs at comptime: a tonal ramp from each seed in OKLCH, every role a lightness on one in light and dark at any position of the contrast dial, its rules and targets in proportion between normal and high contrast, state layers toward each fill's `on_*` role, extra roles colored as the built-in role their pairs name, the design's pins in place of the roles they pin, each pair's contrast solved with a pinned color left where it is, the status fills held apart under simulated protanopia, deuteranopia, tritanopia and achromatopsia, spacing from the density table with target floors of 24 and 44 and text parts padded by half of `text_scale` past 1, each type role a step of the modular scale sized by its face's x-height (`Design.type.faces`, from `zui_glyphs.FontMetrics`) with its line height on the 4-unit grid and its tracking by size, `checkDistinguished(design, components)` checking `zuiDistinguish` pairs at comptime, and `audit(frame, options, room)` checking a finished frame's text and focus ring contrast, target sizes, text cut short and overlapping controls, with `auditDistinguished` for the pairs in resolved tokens; `Axes`, `Permutations(Component, level)` at `glance`, `sweep`, `pairs` (a covering array made at comptime) and `full`, `PermutationKey`, and `hashCommands`, the same on every target; it takes its OKLab conversions from `zui_color`, beneath it in the module graph | 11 |
| corner shapes and nested corners | core decoration and emission, lowered to round; the sokol and WebGL renderers draw every shape | 11 |
| the system's accent | host reports it in the environment; `zui_design` takes it as the accent seed | 11 |
| the default design's components: inputs, containers, navigation, overlays, feedback, media, rich text, reordering; data components and pickers; views | `zui_widgets`, styled by `DesignSkin`; `zui_widgets_data` (table, tree, split pane, toolbar, status bar, command palette, property grid, pickers, drop zone) and `zui_widgets_views` (code view, sparkline, chart, timeline, node graph, minimap), modules on `zui_widgets` in the module graph, `zui_widgets_data.Data(Ui, Skin)` and `zui_widgets_views.Views(Ui, Skin)` each drawing through the `zui_widgets.Widgets(Ui, Skin)` it names | 11 |
| themes and skins | `zui_widgets.DesignSkin` over tokens; design languages as `Design`s in `zui_themes`, in `themes/` | 11 |
| the review of every permutation, its verdicts and report, and the workbench | `zui_review`, in `apps/review/` | 11 |
| the look as factors: spacing, text size, face, corner shape and radius, border width and accent in steps; densities and designs as names read from them; every factor and need described as data | `zui.design.Factors`, its steps and `Typefaces` in the core (`zui.design`), since `zui_themes` gives each design's presets and imports only `zui`; `choose`, `densityOf`, `designOf` and `settings` in `zui_design`, whose `resolve` reads the factors and the needs | 11 |
| colors from bases: each design's pages, the accent, contrast and transparency as dials, a page the user chooses, surfaces by kind with chrome and alternate rows, materials, pins, a whole design from an accent | `SurfaceKind`, `Material`, `Pin`, `Design.bases`, `.materials` and `.pins` and the two roles in the core; the rules that place each role, in place of the tables of lightness, in `zui_design`; a surface's backdrop blur declared by `zui_widgets.DesignSkin` (`11-polish:66-colors-from-bases` to `11-polish:75-pinned-colors`) | 11 |
| appearance settings an application composes, each drawn as the control its kind deserves | `zui_appearance` in `core/zui_appearance/`, a module naming `zui_design`, `zui_widgets` and `zui_widgets_data` in the module graph; the tour's Settings declares its panels | 11 |
| zui's own face: font files parsed and rasterized in Zig, refusing malformed input | `text/truetype/`'s face, replacing stb_truetype (`12-font-system:02-own-face`) | 12 |
| shaped runs carried by the command, an atlas with eviction and subpixel positions, shaping, bidirectional and complex scripts, fallback and the system's fonts | the text contract in the core; the face, the shaper and the atlas in `text/`; the system's fonts found by the host, as a service | 12 |
| the Metal backend | `gpu/metal/` in `zui_gpu`, compiled on CI's macOS runners | 14 |
| the scope, the layers and the plan's stages; a module graph the build checks | SPEC.md and these documents; the graph in `core/build.zig` (`15-charter:03-module-graph`) | 15 |
| the limits the core does not yet keep; the hosts' and the atlas's standing defects | core; `hosts/native/`, `renderers/terminal/`, `text/glyphs/` | 16 |
| the primitives and each shape's coverage; the scene builder; batches and layers; run-time lowering, reported | `zui_draw` in `draw/`, the one consumer of commands for pixels | 17 |
| the CPU reference renderer, the renderer for `offscreen` surfaces and the oracle the suites compare with | `zui_draw` in `draw/`; the comparison in `zui_testing`'s renderer suite | 17 |
| the CPU renderer: the CPU reference presenting into a native window with the platform's own 2D call, GDI on Windows, `wl_shm` on Wayland, XCB on X11, the GPU renderer's fallback | `zui_cpu_renderer` in `renderers/cpu/` | 17 |
| stacking contexts: each floating element's and `.isolate`'s, ordered by `z` within the one around it, `.stack = .frame` for the root's; paint and hit order agreeing | the core's emission and hit test; the overlays of `zui_widgets` and its modules declare them; `zui_testing.checkCommands` checks each context contiguous | 17 |
| effects in closed form: shadows, reduced backdrop blurs, per-pixel gradients, materials as shaders; group opacity, rounded and rotated clips | the commands and their lowering in the core; `zui_draw` turns them into primitives; backends execute them | 17 |
| paths: lines, curves, shapes and trails, as `17-draw:10-vector-research` recommends | the commands, their declaration, arcs, the flattening and the hit test along a stroke in the core; NURBS, Catmull-Rom and Hermite curves converted onto a path's verbs by `zui_curves`, a module on the public API; `zui_draw`'s segments, bands, edge table and the reference's coverage; each backend's shaders; `zui_widgets_views` draws its lines with them | 17 |
| a color filter over everything drawn, and the elements it leaves alone | the choice carried by the frame and the exempt regions emitted by the core; `zui_draw`'s last pass in the reference and each backend; the terminal's cells; the tour's settings | 17 |
| the GPU contract and its checks; one set of shaders in every language a backend needs | `zui_gpu` in `gpu/` | 18 |
| zui's own backends: Direct3D (with the composition swapchain), OpenGL and OpenGL ES, WebGL 2, Vulkan, WebGPU | `gpu/direct3d/`, `gpu/gl/`, `gpu/webgl/`, `gpu/vulkan/`, `gpu/webgpu/`, under the GPU renderer in `renderers/gpu/` (`zui_gpu_renderer`) | 18 |
| surfaces as ids, sizes, formats and present paths; a frame clock for each surface; resize, loss and damage | the present contract in the core; `zui_app`'s step; each host's clock and commit; damage found by `zui_draw` | 19 |
| a scale for each axis, so a terminal snaps to cells | core emission and the record; the terminal's surface declares its cell | 19 |
| the larger input vocabulary: modifiers, every button, the wheel's unit and phase, composition, the text-input session, physical keys, gamepads, redraw, insets | the record and events in the core, encoded by `zui_wire`, made by `zui_testing`'s driver, reported by every host | 20 |
| requests recorded in the frame, with ids made at run time | core, answered through sinks; carried out by the host after the frame | 20 |
| window operations, popup surfaces, touch and pen on native hosts, input for games, data transfer beyond text | the host contract's requests; each host in `hosts/native/` | 21 |
| Wayland and X11 on zui's own wire, presenting their own buffers; nothing linked but libc | `hosts/native/linux/`, beside its D-Bus client | 21 |
| the terminal's cells: grapheme clusters, widths, attributes, links and color depths | `zui_terminal`, in `renderers/terminal/` | 21 |
| one way to run in a browser, single-threaded by default; text entry on the browser's own facility; an address and a document | `zui_web` in `hosts/web/` | 22 |
| semantics sent as changes, with the roles, text and live regions controls need; bridges on Linux, the web and Windows | core semantics; each host's bridge | 23 |
| Android and iOS hosts | `hosts/`, pushed hosts on the existing contracts | 24 |
| audio: an output device, a mixer, a backend per platform | an audio contract in the core; the mixer a module; backends beside the hosts | 25 |
| profiling: zones from zui and the application, I/O and waits, counters and sampling, startup and closing, scripted and guided runs; the raw trace, its analysis and its viewer | `zui_profile` in `core/zui_profile/`, a module and a tracer of the tracer contract, collecting into fixed per-thread buffers and wrapping the application's `Io`; the analyzer `zui-profile` in `profile/`; the viewer `apps/profile/`, an app on zui | 26 |
| content drawn elsewhere: a texture shared on one device, GPU memory shared between processes, pixels copied from a CPU producer, a layer the system composites | the element, its command, its input and the placement report, with whether each stream is a layer, in the core; a stream made, published to its producer and drawn by the renderer, its texture or its hole made by `zui_draw`; the ring, its fences and the API's device for a producer in `zui_gpu` and its backends; a library a producer in another process links; layers as child surfaces in the present contract and each host | 28 |
| agents in development: attaching, views of a frame, changes and problems, actions, the agent's clock, scripts, explanations, probes, the audit, MCP | `zui_agent` in `core/zui_agent/`, a module on the public API that `zui_app` attaches in builds with `-Dzui-agent` when the run asks, naming `zui_testing`, `zui_design`, `zui_reflect` and `zui_wire` in the module graph; headless runs on its `zui_agent.Host` and `zui_draw.CpuRenderer`; a picture read back through the renderer's optional `zuiReadBack`, and input through the host's own path by its optional `zuiInject`; the explanations' reasons kept by the core only in builds with the agent; `zui-agent` in `agent/`, a native program; one script format, which `zui-profile` replays and `zui_assist`'s plans are written in; the origin of an event in the record | 29 |
| agents for users: exposure and grants, plans, confirmations and interrupts, the journal and its retention, the history, models, an application's actions, pairing | `zui_assist` in `core/zui_assist/`, a module on the public API in every build that declares it, naming `zui_agent`, whose protocol, views, selectors and runner of scripts it serves through grants, and `zui_widgets` and `zui_widgets_data`, which draw its pages; plain domains taken and restored by name in `zui_assist` itself; each node's exposure and area, `ui.personOnly()` and the refusal there of every event not of the host's origin in the core, behind `features.assist`; the storage service, `zuiStorage`, and the optional `zuiActivity` in each host; the model is the application's, through `zui_assist`'s contract, and zui makes no network request | 30 |
| sharing the GPU with a program's compute: a device the program made, zui's queue, priority and memory, its GPU time, each frame's budget, passes recorded into the program's frame, streams a compute kernel writes, the threads zui runs on, a lost adopted device | `zui.AdoptedDevice` and `RendererSetup` in the core; adoption, timing, recording into the program's frame and storage textures in `zui_gpu` and the Direct3D 12 and Vulkan backends; the display's adapter in each host; the frame's budget, the threads and the device's replacement in `zui_app` | 31 |
| live frame statistics: each frame's phases, counts, reasons and diagnostics, the ring they are written into, the viewer that finds and draws it, the key that opens it | `zui_stats` in `core/zui_stats/`, a module on the public API holding the sample's layout, the ring's header, its writer and reader, and the `ZoneTimer` tracer, on the clock in `core/zui_clock/` that `zui_profile` shares; collection in `zui_app`, generated only with `-Dzui-stats`; the renderer's statistics through its optional `zuiStats`; the ring's memory and its announcement as a service of each host; the viewer `apps/stats/`, an app like the tour, its panel `zui_perf`, its native target `zui-stats` and its page `stats.html` | 32 |
| adaptive applications: device facts and the idiom, the shell, its strategies and arrangements, the steady place and route, kept panes, the device lab | the facts in the record, the idiom and the distance resolved from them, the steady place's correction in layout, focus by direction and hidden panes' state in the core, the facts reported by each host; the shell and strategies in `zui_adaptive` in `core/zui_adaptive/`, a module on the public API; each component's forms in the `zui_widgets` modules, which never import the shell; the device lab's profiles and checks in `zui_testing`, shown by `apps/review/` | 33 |
| one layout for measuring and drawing, the placement a renderer declares, the glyph atlas | `zui_glyphs` in `text/glyphs/` | — |
| fonts, shaping, bidirectional text, today | behind the text contract: `zui_truetype` in `text/truetype/` on zui's own face, `zui_fonts`' typefaces in `text/fonts/`; zui's shaper replaces its pen in stage 12 | — |
| message catalogs; number, date and plural formatting; a pseudo-locale | `zui_locale` in `core/zui_locale/`, a module on the public API, from the locale the host reports or the application chooses, with CLDR's tables generated into `core/zui_locale/cldr/` | 27 |
| the tour, on any host, renderer and font system; the screens a renderer is offered by the commands it draws | `zui_tour` in `apps/tour/` | — |
| the test card, on any host, renderer and font system: seven regions in six scenes, each a pure function of its state | `zui_test_card` in `apps/test_card/` | — |

## 7. From today's code to the spec

What exists today, by stage:

- **Releases 0.1 to 0.5, and 0.6 in part:** layout, text, input, state,
  the modules `zui_widgets`, `zui_reflect` and `zui_testing`, the
  benchmarks and `bench-compare`.
- **Stage 1:** instruction counts in CI, the tracer contract and
  `zui_tracy`.
- **Stage 2:** `Context(config)` with `Config.limits` and the text
  contract; the frame record with `now`, scale and zoom; input as an
  ordered event log over a pointer table; `endFrame` that always returns
  a frame; `nextFrame()`; letter spacing through the measurement key;
  the environment and host requests; sources in the core (the contract
  and its checks, swap and injection, demand, `Status` and `Waker`); the
  default sources in `zui_async`, with `zui_testing`'s conformance suite
  for sources; and `Element` with `decoration` and `clip: Axes`.
  `TaskPool` is deleted, and the three backends and the demo are on this
  API.
- **Stage 3:** the renderer contract and the `RenderCommand` union
  generated from `Config.commands` and the payload types, with the three
  backends as renderers; the host contract, with `RecordBuilder` and the
  check that a host and a renderer share a surface kind, proven by the
  raylib renderer's adapter host (`03-contracts:06-raylib-adapter-host`,
  removed with raylib in `17-draw:05-renderers-on-draw`); the
  conformance suites for renderers and hosts in `zui_testing`, whose
  renderer suite the backends run in CI and whose host suite the native
  hosts run; `Features`, whose fields gate their APIs with compile
  errors naming them; and `zui_app`, the loop of SPEC.md §6.1 as a
  library, with a render thread, pacing and its reports, which first ran
  the demo on raylib's host.
- **Stage 4:** the Windows host in `hosts/native/`, with dropped files
  and lifecycle events in the record and the system material reported in
  the environment; the sokol renderer draws into its `win32` window,
  composed with alpha.
- **Stage 5:** relay, `relayTo` handing a listener each applied record
  with its deliveries; `zui_wire`, which writes records and frames, each
  frame as changes from the last, and its wire host, wire renderer and
  client, which run an application in one process and draw it in another
  over a `.wire` surface; `zui_testing`'s `Recording` and
  `Driver.replay`; and file watching, a host service that publishes
  `zui.FileChange`s into a source the application chooses, which
  `zui_host`'s Windows host implements.
- **Stage 6:** the single-line fast path, the whole-string cache and
  static styles: element storage holds config references, pointers into
  the frame arena or to a style made at comptime with `zui.static`;
  line-break segmentation through the text contract's `zuiSegment`; the
  grow basis, `grow` starting from the content and `grow_from_min` from
  `min`; the `aspect_ratio` rule and images' natural sizes; dividers,
  `Border.between_children`, and images' tint and corner radius in the
  `image` command, which `zui_sokol` draws and the renderer suite
  checks; the floating options, targets declared later,
  `Floating.capture` and `Floating.clip`; right-to-left layout,
  `Layout.mirrored` inherited from the environment's direction and
  `Direction.right_to_left`; and wrapping rows, `ui.wrapChildren()`
  behind `features.flex_wrap`.
- **Stage 7:** pans, by `Element.gestures`, a pointer past the touch
  slop going to the innermost element that pans on its axis with room to
  move; two-pointer zoom of the innermost element that accepts `zoom`,
  both reported by `manipulation`; long presses and double taps, timed
  against the record's `now`; momentum after a fling; custom recognizers
  over `pointerEvents`, `claim` and `decline`, such as `zui_widgets`'
  lasso; the intents `contextRequested`, `doubleTapped`, `dismissed`,
  `adjusted` and `navigated`; and drag and drop, a source that declares
  `drag` taking a pointer on the axes no region around it pans on,
  `startDrag` keeping its typed payload in the state table, and a target
  reading it with `dropped` or `draggedOver`.
- **The foundation, after stage 7:** `bench` and `bench-compare` pin to
  one core, record the machine, run each scenario alone in a shuffled
  order over several code and memory layouts, and judge a change by a
  bootstrap interval against a calibrated noise band; `bench --counters`
  reads hardware counters; `counts` simulates cache and branch misses;
  `bench-report` sets machines side by side. In the core, the layer sort
  moves only the commands outside layer 0; the id-to-rect results are
  narrow slots indexing dense entries that carry their region's flags; a
  press hit-tests once; and the string cache keeps a text's wrapped
  lines beside its entries, and its keys and ages apart from its values.
- **Stage 9:** `Frame.inspect`, and `zui_debug`'s inspector of the
  frame's diagnostics and fallbacks, the zone times its `ZoneTimer`
  tracer takes, the element tree and the hovered element's configs, in a
  theme reloaded from its file through the host's file watch; `zui_app`
  hands it each frame through `zuiObserve`, and the tour opens it with
  F12. Behind `features.semantics`, `Element.semantics` and
  `Frame.semantics()`, each node's role, label, value, bounds, state and
  actions in tree order, kept beside its frame; `action` events answered
  by `clicked`, `focused`, `adjusted`, `manipulation`,
  `contextRequested` and `dismissed`; and every `zui_widgets` control
  declaring its own, each scroll container's view and each heading's
  level; `zui_host`'s Windows host bridges the list to UI Automation
  through `zuiSemantics`, with every control's pattern, state, changes
  and actions. `Frame.sweep()` checks the layout and command invariants
  a frame must keep, and with `features.safety_sweeps` `endFrame` panics
  on the first one broken. The web host runs the tour in a browser: the
  tour in a Web Worker on an `Io` stepped to the page's clock, its
  frames built into `zui_draw` scenes over `zui_wire` and their
  primitives drawn through WebGL 2, and the canvas's input sent back as
  records, published to GitHub Pages.

The code and the spec still differ in these places, each closed by the
roadmap item named:

| Today | The spec | Where today | Item |
|---|---|---|---|
| a component asked for an icon under a design without an icon font draws none, as `Tokens.icon` gives null, but counts nothing: no widget draws an icon yet | it also counts it in `Diagnostics` (SPEC.md §19.8) | `core/src/context.zig`, `core/zui_widgets/` | `11-polish:27-essential-inputs` |
| the review's report shows an image of each permutation only when the native host's target saves them, drawn by the CPU reference; the web host's and the check's reports name the images without saving them | each permutation's image saved by every target, drawn the same on every machine (SPEC.md §3.1, §18.8) | `hosts/native/examples/review.zig`, `apps/review/src/report.zig` | not queued: a page keeps no file |
| `Choices` and `Preferences` have no color filter's switches | `adjust_theme_colors`, `color_filter` and `color_filter_strength`, described in `zui_design.settings` (SPEC.md §18.3, §18.10) | `core/zui_design/` | `17-draw:09-color-filter` |
| the GPU renderer falls back to the CPU renderer, `zui_cpu_renderer`, where no backend starts, and the tour and the test card have run through it on Windows, Wayland and X11; a Win32 window that shows the system's material, a transparent Wayland window and a 32-bit X11 window are drawn with their alpha but never checked on screen | a CPU renderer that writes every native window's pixels with the platform's own 2D call, the GPU renderer's fallback where no backend starts, run on every host (SPEC.md §16.4, §16.8) | `renderers/cpu/`, `renderers/gpu/` | `17-draw:17-cpu-renderer`, `18-gpu:09-gpu-renderer` |
| the native host's tour and review save a screenshot of their window on Windows alone, and its test card none; on Linux they say the host cannot capture its window, and the CPU reference cannot draw a frame whose images are a GPU renderer's handles | a screenshot of any target's window, drawn the same on every machine (SPEC.md §3.1, §18.8) | `hosts/native/examples/` | not queued |
| the review shows a permutation's `WidgetState` by styling every part of the component in it, so what a widget draws only while it is focused or hovered, such as a focus ring, is not drawn | each `WidgetState` as the component draws it (SPEC.md §18.8) | `apps/review/src/catalog.zig` | not queued: the core has no way to show a state without the input that makes it |
| the review in a browser keeps its verdicts only while its page is open | the verdicts kept in the application's repository (SPEC.md §18.8) | `hosts/web/examples/review.zig` | not queued |
| the tour's watch is a `popover` pinned above the status bar on every host, the native host that opens many windows among them | the watch in a window of its own where the host opens one, and the pinned popover elsewhere (`apps/tour/STORYBOARD.md` §5.14) | `apps/tour/src/tour.zig`, `apps/tour/src/root.zig` | not queued: the tour declares one window, and a second needs `zui_tour.App`'s `zuiDeclare` and `zuiLoader` to take a `zui.WindowId` |
| `zui_debug`'s inspector runs in the application's process; a frame on the wire carries no elements for it | over the wire, the inspector runs in another process (SPEC.md §19.7) | `core/zui_debug/`, `core/zui_wire/` | `13-later:03-remote-inspector`, only with a demonstrated need: the inspector opens in-process on every target |
| a frame on the wire carries no chrome regions, and the wire host declares no `zuiChromeRegions`, so a remote window keeps the system's title bar | chrome over the wire | `core/zui_wire/` | `20-input:02-core-modules-adopt`, with the wire's one change of version |
| the sokol renderer attaches and detaches only native windows, `.win32` with Direct3D 11 and `.wayland`, so a lost `.embedded` surface cannot be given back: `zuiAttachSurface` returns `UnsupportedSurface`, and `resumeSurfaces` with it | a renderer that a platform may take surfaces from keeps each surface's resources in `zuiAttachSurface` and `zuiDetachSurface` | `renderers/sokol/` | `18-gpu:08-retire-sokol`, which removes sokol_app's `embedded` surface; a native surface the platform takes away, `24-mobile:01-android` |
| `zui_host`'s Linux host reports no low memory, IME composition or semantics, nor reduced transparency, which no portal setting carries, and leaves the title bar to the application only where the compositor leaves decorations to the client (Hyprland does not), or on X11 where the window manager moves windows through `_NET_WM_MOVERESIZE` and frames none itself; its environment comes from the desktop portal and UPower over D-Bus, and stays at the defaults without them; its services have no menus, which Wayland lacks; the title bar it draws itself where the compositor decorates nothing shows no title, since the host draws no text | a Linux host on Wayland and X11 with every report the Windows host makes | `hosts/native/` | `10-reach:01-linux-host`'s remainder: IME composition in `20-input:04-hosts-adopt`, semantics in `23-accessibility:02-linux`; low memory and reduced transparency have no unprivileged source to read, so no item; the host's title bar's title is not queued |
| `zui_widgets`' tabs report each tab as a `radio`, and the navigation list its rows as the `option`s of a `list_box`, since `zui.SemanticRole` has no tab, tab list or navigation role; without an icon font, which no target of the tour loads, the breadcrumbs' separator and the dropdown's and disclosure's chevrons fall back to the text "›", "v" and ">", and a check, an alert or an icon the application asked for is not drawn (counted in `Diagnostics.missing_icons`); the dropdown's chevron is muted only at rest, since muted text on the focused or pressed button's layer falls short of the text contrast target; the slider's focus ring is drawn round the whole slider, not its thumb, whose ring crosses the accent track; cards have no media part; tabs draw no badge; `label` and `labeledRow` keep their shapes, and their spec's options are `labelWith` and `labeledRowWith`; a text field's visible label is `show_label` over its accessible `label`, its error `error_message`; the checkbox has no indeterminate state; the number stepper reports a `slider`, since `zui.SemanticRole` has no spin button, and shows the horizontal resize cursor while it scrubs, since `zui.Cursor` has none hidden; its buttons draw "-" and "+", since `zui.design.Icon` has no minus or plus; the search field's clear button and a chip's close fall back to "×"; the segmented thumb is `surface_raised` in both themes, not `surface_overlay` in dark; a selected chip widens as its check grows in through `motion.check`, not through `motion.toggle`; a link's underline sits under its text's box, not 2 units under the baseline | each component as its approved spec draws it, with a host mapping each to its platform's nearest control type (SPEC.md §19.2) | `core/zui_widgets/`, `core/src/semantics.zig` | the roles, `23-accessibility:01-semantics`; a hidden cursor, `21-windowing:09-games-input`; an icon font in the tour, which would change every target and the published page's licences; a card's media and a tab's badge and the indeterminate checkbox are not queued |
| `zui_widgets`' menus have no submenus, their indicator or the 0.2 s hover that opens one, and their items are a medium control tall at every density, not small at compact; a tooltip shows on any focus not given by a press, since the core does not say whether focus came from the keyboard, and its shortcut is drawn in `on_surface_inverse`, not at 70%, which falls short of the text contrast target in the light theme; a toast's action draws its focus ring in `on_surface_inverse`, since the `focus` ring falls short on the inverse surface; a dialog focuses the element the application names, not its first field by itself; a popover reports the `dialog` role; a menu's check falls back to "•" and a dialog's close button to "×" without an icon font, and a toast's tone icon is not drawn; an overlay enters by sliding and growing, not fading, since the core has no opacity effect, and older toasts tuck behind the newest without spreading out while hovered; the `status` role a toast reports maps to a text control in the Windows bridge, which raises no live-region event, so a screen reader reads it only when it reaches it; an overlay the application closes itself while the window idled leaves without its exit fade, since a ghost's fade runs from the frame its element was last declared | each overlay as its approved spec draws it, announced to assistive technology (SPEC.md §19.2) | `core/zui_widgets/`, `hosts/native/windows/accessibility.zig` | fading, `17-draw:07-vocabulary`; live regions, `23-accessibility:01-semantics` and, in the Windows bridge, `23-accessibility:04-windows`; submenus and keyboard-only focus are not queued; an icon font in the tour |
| `zui_widgets`' spinner holds its arc still under reduced motion, as the item's plan says, not three dots fading in turn as its spec does; `asyncImage` has no `fit`, its image filling a frame of its `aspect`, and an avatar takes a ready `ImageHandle`, not a source; without an icon font a banner's tone icon and an empty state's icon are not drawn, and an async image's broken image falls back to "!"; in an avatar stack each avatar covers the end of the initials of the one before at the small size | each feedback and media component as its approved spec draws it (SPEC.md §19.2) | `core/zui_widgets/` | an icon font in the tour; `fit` and a source for an avatar are not queued |
| a table reports the `list_box` role and its rows `option`s, and a tree its rows `option`s, since `zui.SemanticRole` has no grid, row, tree or tree item; a Shift-click's range is the rows from the last one clicked, and the keyboard selects no range; a column's handle and the divider take the pointer across the pointer's target floor, 24, not 8, so the audit's target size holds; a resized column keeps its width when the text scale changes; a table's rows sit at multiples of their height in `f32`, so past 2^24 units, some 400,000 rows of 40, their positions round to 2 units and more; a tree declares every row it shows; without an icon font the sort arrows fall back to "^" and "v" and the tree's chevrons to ">" and "v"; a toolbar scrolls sideways so it learns its room, an item chosen from its overflow menu answers a frame later, and its overflow button is a text button, "More"; the command palette's query is a text field in the text field's look, not a transparent row with a line beneath, it matches a substring rather than scattered letters, and shows eight results at most, without a scrollbar; a property grid's group is a disclosure in its body type, not `label_strong`, and it marks no changed text or struct; `zui.design.Icon` has no left chevron, calendar or clock, so a calendar's month buttons are "\<" and ">" glyphs, a date or time picker's button a down chevron or, without an icon font, the dropdown's "v", and a drop zone's icon the down arrow; a color picker's field is 12 columns by 4 rows of gradients, flat where a renderer draws none, with its sRGB edge stepped per column, its handle filled with the color, its adjust action moving only lightness, and its hex and OKLCh fields the medium text field in the body type; its swatches are spaced by `s`, not `xs`, and the chosen one is ringed in `on_surface`, not the focus color, so no ring is read as focus against a neighbouring swatch; a calendar's days of other months are muted at full alpha, not 50%, so their text keeps its contrast, and a range's band does not run behind its ends or follow the pointer before its end is chosen; a date picker shows and takes ISO 8601 alone and its popover keeps the popover's `l` padding, not `m`; a time picker has a 24-hour clock alone, and its list is a popover of the dropdown's options, not the dropdown's popup; a drop zone's border is solid, since zui draws no dashes, and it shows a drag only of a payload, since hosts report no files dragged over the surface | the data components as their approved specs draw them (SPEC.md §19.2.1) | `core/zui_widgets_data/` | the roles, `23-accessibility:01-semantics`; fuzzy matching and a range by the keyboard are not queued |
| `zui_widgets_views` draws its lines and curves in boxes, since the render commands have neither: a node graph's edges are boxes along short segments of their cubic, so their sides step, and a sparkline's or a line chart's line is a column of boxes every 2 units, at most 240; a sparkline's area is flat at 24% of the accent, not fading to clear downward, since a gradient per column spends a frame's effects; the views are drawn left to right in a right-to-left layout; a chart takes its series as a pointer to an array, so a seventh fails to compile, and its bars' corners are all square; a chart's plot and a sparkline report the `image` role, a code view the `scroll_area` role and each line a `label`, a node graph a `group` of `button` nodes, and a minimap a `group`, since `zui.SemanticRole` has no chart, document, graph or two-dimensional slider; a code view's lines scroll sideways without a scrollbar, by the wheel or Left and Right, and its level tags are text, "ERROR", "WARN", "INFO" and "DEBUG"; a selected node's border is `on_surface`, not the accent, so in high contrast the audit reads no ring of the focus color beside an edge in the accent; a port is always `outline`, since edges have no types; a node graph zooms by + and -, and by two fingers where the context has gestures, while the wheel pans it; a timeline's markers have no labels, and its times read minutes and seconds | the views as their approved specs draw them (SPEC.md §19.2.2) | `core/zui_widgets_views/` | paths, `17-draw:07-vocabulary`; the roles, `23-accessibility:01-semantics`; the rest are not queued |
| paths are declared, emitted, flattened, hit along their strokes, built into segments and bands and drawn by the CPU reference, but by no GPU backend: the core has the `path` command, `ui.path`, `ui.beginPath`, the frame's columns, `Frame.paths()`, and its flattening, `zui.paths`, and `zui_curves` converts NURBS, Catmull-Rom and Hermite curves onto its builder; the scene builder builds `bench-vector`'s six scenes as paths in 7 to 107 times their provisional §20.2 budgets, most of it in flattening, a fill flattened again for each band and a trail's colors mixed at every point; an exit animation's ghost leaves its paths out, since their columns are the frame's; `zui_wire` would send a `path` command without its columns, though no context on the wire declares paths; every GPU backend's `zui_draw.Device` leaves `paths` false, so the scene builder lowers each path to rectangles for it | paths declared, flattened, built into segments and bands, drawn by the reference and every backend, and hit along their strokes (SPEC.md §10.4, §13.1, §13.3, §13.6.2, §13.6.4, §19.16) | `core/src/`, `core/zui_curves/`, `core/zui_wire/`, `draw/`, `gpu/` | `17-draw:12-reference-paths`, `17-draw:18-path-builder-speed`, `17-draw:13-gpu-paths`, `17-draw:15-outline-icons`, `17-draw:16-anchored-shapes` |
| `zui_host`'s X11 host reads no `PRIMARY` selection, and does not see a compositing manager start or stop until the root window's blur announcement changes | the X11 host making the Wayland host's reports | `hosts/native/linux/` | `21-windowing:08-data-transfer` (`PRIMARY`), `21-windowing:05-x11-wire` (the compositing manager's selection) |
| an image is sampled by the application's sampler; the sokol renderer's `scrgb_fp16` target blends in linear light, where an SDR target blends in the sRGB encoding | a shadow's smoothstep fade and a gradient's OKLab color at each pixel, images sampled bilinearly, and every target blending in the sRGB encoding, so an HDR frame differs from SDR only above SDR white (SPEC.md §13.6.4, §13.6.5) | `renderers/sokol/src/include/primitive.glsl` | `17-draw:05-renderers-on-draw`, `17-draw:06-effects` |
| the renderer suite compares a backend with the CPU reference only when its harness supplies one, which draw's and the sokol renderer's do: the terminal and native hosts' harnesses still check colors within 32 in 255 at a scale of 1 and text by its presence. The sokol harness compares its `.sdr` images alone, in frames without a backdrop blur or a material, which the reference draws as their tint and fallback | every backend compared with the CPU reference's pixels at scales of 1 to 2 within `zui_testing.reference_tolerances` (SPEC.md §3.1, §19.4) | `renderers/*/src/conformance.zig`, `hosts/native/`, `draw/src/conformance_reference.zig` | `17-draw:05-renderers-on-draw`, `17-draw:06-effects` |
| on the reference path the suite's `.scrgb_fp16` checks blend in sRGB's encoding, as §13.6.5 says; without a reference they still expect linear light, as the sokol renderer blends today | one blending model for every target (SPEC.md §13.6.5) | `core/zui_testing/renderer_conformance.zig` | `17-draw:05-renderers-on-draw` |
| lowering is decided at comptime only for every renderer that draws today; `zui_draw` lowers at run time what its `Device` says this device cannot draw, corner shapes and extended colors, and lists each in its own `Diagnostics`, and a GPU backend reports what its device can do in `zui_gpu.Capabilities`, but no renderer makes one into the other: a material is a batch of its own on a device with `Device.materials`, which the sokol renderer draws with its material shader and the GPU renderer with the application's material pipelines, and the GPU renderer makes a backdrop blur a batch of its own when its device draws into `rgba16_float` | comptime for what a renderer can ever draw, run time for what this device cannot, both in `Diagnostics` (SPEC.md §1, principle 12) | `core/src/commands.zig`, `core/zui_app/`, `draw/` | `17-draw:05-renderers-on-draw` |
| the GPU contract has the recording backend and four real ones, OpenGL 3.3 and OpenGL ES 3.0 (`gpu/gl/`), which draws into textures of its own and presents to Wayland and X11 windows, Direct3D 12 (`gpu/direct3d/`), which draws into textures of its own and presents to Win32 windows through DirectComposition, WebGL 2 (`gpu/webgl/`), which draws into textures of its own in a page and presents to the `.web` canvas the page registers with its executor, and Vulkan 1.3 (`gpu/vulkan/`), which draws into textures of its own and presents copies of them to Wayland and X11 windows, though not yet to Win32 windows; the GPU renderer (`renderers/gpu/`) drives them into `offscreen` surfaces, Win32 windows on Direct3D 12, Wayland and X11 windows on Vulkan, then OpenGL and OpenGL ES, and the page's canvas on WebGL 2, and draws every target of the native host on Windows and on Linux and the page's window, as `zui_webgl.Renderer`; `renderers/sokol/` is drawn by nothing in `hosts/native/` | `zui_gpu`, a contract with a backend for each API, and images and materials as zui's handles (SPEC.md §3.1, §16.8) | `renderers/sokol/`, `gpu/gl/`, `gpu/direct3d/`, `gpu/webgl/`, `gpu/vulkan/` | `18-gpu:03-direct3d` to `18-gpu:07-webgpu`, `18-gpu:09-gpu-renderer` |
| Direct3D 12 and Metal draw every primitive with the one primitive program, whose HLSL and MSL have no narrow variants (HLSL compiles to DXBC only on Windows, MSL only on macOS); only a backend that `prefers_narrow_programs`, WebGL 2, draws batches in runs of the narrow programs, which GLSL, GLSL ES, SPIR-V and WGSL have | every backend able to draw through the narrow programs where its device prefers them (SPEC.md §13.6.4, §16.8) | `gpu/src/shaders/` | not queued |
| the test card is not drawn on the page; the page's pattern material is compared with nothing, since the CPU reference draws a material as its fallback | every command the page's renderer declares drawn on the page and compared with the CPU reference, the test card's scenes among them (SPEC.md §16.4, §20.1) | `renderers/webgl/`, `hosts/web/` | `18-gpu:05-webgl2` |
| the GPU renderer's `presentsAlpha` says whether a window's swapchain was made to keep its alpha, as its surface asked, not whether the display's EGL configuration has alpha, so the `material` target's Linux check cannot see a window that asked for alpha and was given none | the backend reporting what its swapchain holds (SPEC.md §16.4) | `renderers/gpu/`, `gpu/gl/`, `hosts/native/examples/material.zig` | not queued |
| the GPU is reached through sokol_gfx, the shaders through sokol-shdc, and the Direct3D composition swapchain through `composition.c` | zui's own backends for Direct3D, OpenGL and OpenGL ES, WebGL 2, Vulkan and WebGPU, with one set of shaders (SPEC.md §1, §21 stage 18) | `renderers/sokol/` | `18-gpu:02-shaders` to `18-gpu:08-retire-sokol` |
| every host keeps a frame clock: the Linux host on Wayland and, where the Present extension is offered, on X11, whose Xwayland count measures no refresh for a window drawn with core requests, the terminal host, at a fixed 60 Hz, since a terminal reports no vblank, the web host, from the animation frame's timestamp, whose `shown` is the next animation frame after a frame was presented, since a page cannot ask when its pixels reached the screen, and the Windows host, from the whole desktop's compositor refresh, whose `shown` is the refresh after a frame was presented, since the renderer owns the swapchain, and which reads no monitor's own rate; the pulled and pushed host suites' pacing checks are off by default | a frame clock for each surface, each host passing its loop half's suite, `expectHostConforms` or `expectPushedHostConforms`, with `.pacing = true` (SPEC.md §16.3) | `hosts/native/`, `hosts/web/`, `renderers/terminal/`, `core/zui_wire/` | `19-present:03-hosts-keep-time` |
| there are no content streams: no `Config.stream_paths` or `Limits.max_streams`, no `ui.stream`, `stream` command or `ui.streamInput`, no renderer declares `zui_stream_paths` or the stream calls `checkRenderer` would check, and `zui_draw` has no stream texture entry, hole or `Diagnostics.streams`; in `zui_gpu`, `TextureRing.acquire` always hands out the oldest texture, even one a frame in flight samples, and there is no `zuiNativeDevice`, `zuiNativeTexture` or `Capabilities.adapter` | a stream made with the renderer, shown by an element content of its own, placed each frame and fed by a producer that never waits (SPEC.md §16.8, §16.9) | `core/src/`, `draw/`, `gpu/src/embedding.zig`, `gpu/src/contract.zig`, `renderers/` | `28-embed:02-shared-textures`, `28-embed:03-across-processes` |
| nothing shares the GPU with a program: `zui_gpu.StartOptions` has no `adopt`, `queue_priority`, `memory_budget_bytes` or `timing`, and `RendererSetup` no `device`; there is no `zui.AdoptedDevice`, `AdapterId`, `GpuTime` or `zui_gpu.Tenancy`, no backend declares `zui_tenancy`, `zuiTimings`, `zuiRecordInto` or `zuiImportFence`, and no host `zuiSurfaceAdapter`; `TextureUse` has no `storage`, `StreamOptions` no `storage` or `sync`, `StreamReport` no `late`, `FrameClock` no `refresh_range_ns`, and the `target` path no `.recorded`; `zui_app` has no `zuiDevice`, `zuiFrameBudget` or `FrameBudget`; and no check runs a second queue beside a backend | zui as a tenant of a GPU it shares: a device the program made, waits only on its own work, its queue's priority and memory, its GPU time, each frame's budget, its passes recorded into the program's frame, streams a compute kernel writes, the threads it runs on, an adopted device replaced by the program (SPEC.md §16.10) | `core/src/surface.zig`, `core/src/record.zig`, `gpu/src/contract.zig`, `gpu/src/conformance.zig`, `core/zui_app/`, `hosts/native/` | `31-compute:02-adopt-a-device`, `31-compute:03-gpu-timing`, `31-compute:04-frame-budget`, `31-compute:05-record-into`, `31-compute:06-compute-streams`, `31-compute:08-adopted-loss` |
| no host makes a child surface: `zui.ChildPlacement` is declared, without the `clip` it is cropped to, and nothing places or commits one; no host declares `zui_capabilities.stream_layers` or `zuiStreamSurface`, and the environment has no `stream_layers` | a surface placed in a window's surface, cropped and committed with it, and a content stream's layer placed as one (SPEC.md §16.3, §16.4, §16.9.7) | `core/src/surface.zig`, `core/src/host.zig`, `hosts/native/` | `28-embed:04-compositor-layers` |
| nothing owns resize or loss: no host acknowledges a resize in the commit of the frame drawn at its size or reports `unacknowledged_size`; there is no damage | the host owns its commit, a resize is acknowledged by the frame drawn for it, a lost device is an ordinary event, and a frame that changes little draws little (SPEC.md §21 stage 19) | `core/zui_app/zui_app.zig`, `hosts/native/` | `19-present:04-loss-and-resize`, `19-present:05-damage` |
| no host reports text being composed or its own edits, or reads more of the session than its caret; `TextInputSession`'s fields but the caret have defaults, and `TextInputArea` names it still, so a host builds one from a caret alone until it moves | every host sending `composition` and `text_edit` and reading the session, with the field's text, selection, revision and purpose (SPEC.md §7.1, §7.4) | `core/src/record.zig`, `hosts/native/`, `hosts/web/` | `20-input:04-hosts-adopt` |
| `files_dropped`, `filesDropped()` and `Environment.window_maximized` remain beside `data_dropped`, `dataDropped()` and `window_state`, which the core keeps in step with it, until the hosts and apps move to them; Control and the wheel do not zoom, and the core applies no OS gesture; no host reports buttons, modifiers, relative motion, the wheel's unit or phase, the physical key, the keys and buttons past those it had, gamepads, OS gestures or data as items | the hosts on the new vocabulary, `files_dropped` and `window_maximized` gone, and the OS's zoom and gestures applied (SPEC.md §7.1, §7.6, §11.1) | `core/src/input.zig`, `core/src/context.zig`, `hosts/`, `apps/` | `20-input:02-core-modules-adopt`, slice 7; hosts reporting them, `20-input:04-hosts-adopt`, `21-windowing:03-touch-and-pen`, `21-windowing:09-games-input` |
| the wire writes no event's origin; `appendText` and `appendFilesDropped` remain beside `append`, which copies as they do, until the hosts move to it | each event's origin kept by the wire (SPEC.md §7.5, §19.6), and `append` alone (§7.6) | `core/zui_wire/`, `core/src/record.zig`, `hosts/` | `20-input:02-core-modules-adopt`, slice 6; `20-input:04-hosts-adopt` |
| the environment has no insets, on-screen keyboard area, pointing, assistive technology, popup surfaces, pointer lock, UI font, hour cycle, first weekday or interaction settings but the double click and the wheel's step; a wheel's line is 40/3 units, not the UI font's; gestures use constants (`Gestures.touch_slop`, `double_tap_seconds`, `long_press_seconds`) | every field of SPEC.md §7.2, the gestures reading the double click, drag threshold and long press from it, and each host reporting what its platform gives (SPEC.md §7.2, §11.4) | `core/src/input.zig`, `core/src/interaction.zig`, `hosts/` | `20-input:02-core-modules-adopt`, `20-input:05-system-settings`, `24-mobile:01-android` |
| a frame asks the host for a cursor and a caret and nothing else: no window operation, popup, pointer lock, drop answer, rumble, haptic, service call or content stream's placement; a window's title, size and state are fixed when it opens; a host holds four windows, every one top-level; `Floating` has no `popup` | every host request of SPEC.md §7.3, and a host's window count a comptime parameter (SPEC.md §7.3, §21 stage 21) | `core/src/record.zig`, `core/src/host.zig`, `core/src/style.zig`, `hosts/native/` | `20-input:02-core-modules-adopt`, `20-input:03-frame-requests`, `21-windowing:01-window-operations`, `21-windowing:02-popup-surfaces`, `21-windowing:08-data-transfer`, `21-windowing:09-games-input`, `28-embed:04-compositor-layers` |
| `zui.SemanticRole` lacks the roles of SPEC.md §13.5; a node has no description, selection, live setting, set, grid cell, relations, `concealed`, exposure, area or `person_only`, and no children's ids; there is no `ui.announce` or `Frame.semanticsUpdate()`, and `zuiSemantics` takes the whole list every frame | the semantics of SPEC.md §13.5, sent to a host as changes only while an assistive technology listens, with `zuiSemantics` taking a `*const zui.SemanticsUpdate` | `core/src/semantics.zig`, `core/src/contracts.zig`, `hosts/native/windows/accessibility.zig` | `20-input:02-core-modules-adopt`, `23-accessibility:01-semantics`, `30-assist:02-grants` |
| `zui_wire` is version 1: a record carries no origins or new events, and a frame no new requests | version 2, the second breaking change's, encoding every event, origin and host request (SPEC.md §19.6) | `core/zui_wire/` | `20-input:02-core-modules-adopt` |
| a service is called only between frames, by a name fixed at comptime, so a click sets a flag for `zuiLoader` | declaration may record a request in the frame, with an id made at run time (SPEC.md §21 stage 20) | `core/src/services.zig`, `core/zui_app/` | `20-input:03-frame-requests` |
| touch and pen reach zui only through the web host; the Windows host reports every pointer as a mouse, and the Wayland host binds only a seat's pointer and keyboard | touch and pen on every native host (SPEC.md §21 stage 21) | `hosts/native/` | `21-windowing:03-touch-and-pen` |
| the Linux host links libwayland-client, xkbcommon, X11, X11-xcb, xcb and its extensions, and the sokol renderer EGL and wayland-egl, so `Surface` carries libwayland's and Xlib's objects | Wayland and X11 on zui's own wire, nothing linked but libc, the rest loaded at run time (SPEC.md §1, §21 stage 21) | `hosts/native/build.zig`, `renderers/sokol/build.zig` | `21-windowing:04-wayland-wire`, `21-windowing:05-x11-wire`, `21-windowing:06-link-nothing` |
| a terminal cell is a codepoint and two colors, and every codepoint takes one cell | a cell holds a grapheme cluster, its width, its attributes and a link, in the colors the terminal has (SPEC.md §21 stage 21) | `renderers/terminal/src/cells.zig`, `text/glyphs/src/layout.zig` | `21-windowing:07-terminal-cells` |
| the text contract has no `zuiShape`, and the core no run cache, `ShapedGlyph`, `TextRun`, `ui.textRun`, `Frame.glyphs()`, `max_glyphs`, `run_cache_entries` or `run_cache_glyphs`; a `text` command carries bytes alone, which every renderer lays out again each frame with `zui_glyphs`' pen, and the widgets find a caret by measuring every prefix | the contract measures and shapes; the core shapes each line once, keeps its run beside the strings and copies it into the frame, the command carries it beside its bytes, and carets and hit tests are asked of a run (SPEC.md §9.4, §13.1) | `core/src/contracts.zig`, `core/src/text.zig`, `core/src/commands.zig`, `core/zui_widgets/`, `text/`, `renderers/`, `draw/` | `12-font-system:03-runs-and-atlas` |
| text is laid out by a pen that adds one advance per codepoint, with no kerning, ligatures or marks | a shaper that shapes freely between break opportunities and nowhere across them (SPEC.md §9.4) | `text/glyphs/src/layout.zig`, `text/truetype/` | `12-font-system:04-shaping` |
| the browser runs the tour two ways, a thin client over `zui_wire` and the host in a worker; the host needs cross-origin isolation; every `keydown` on the canvas is cancelled; there is no URL or history | one way to run, single-threaded by default, the browser's own text entry and keys, and an address (SPEC.md §21 stage 22) | `hosts/web/` | `22-web:01-one-run-path` to `22-web:04-location-and-documents` |
| only the Windows host bridges semantics, copying every node each frame whether a client listens or not; the web page is one canvas | semantics sent as changes, bridged on every host (SPEC.md §21 stage 23) | `hosts/native/windows/accessibility.zig`, `hosts/web/` | `23-accessibility:01-semantics` to `23-accessibility:04-windows` |
| the test card's `--script` does not run on the Windows host: its target says the host cannot deliver the script's input and quits without failing; on Linux the script reaches the host through its listeners' handlers, not through the compositor | the script through every host's own event path (`docs/roadmap/11-polish/README.md`, `11-polish:42-scripted-input`) | `hosts/native/examples/test_card.zig` | not queued: posting the window its messages, as `many-windows --check` does on Windows, would carry it |
| the sokol renderer draws one library's calls, not an output family's primitives | renderers by output family on `zui_draw` (SPEC.md §1, §3.2) | `renderers/sokol/` | `17-draw:05-renderers-on-draw`, `18-gpu:08-retire-sokol` |
| there are no mobile hosts | Android and iOS hosts on the contracts of stages 19 and 20 (SPEC.md §3.1, §21 stage 24) | `hosts/` | `24-mobile:01-android`, `24-mobile:02-ios` |
| there is no audio | an audio contract with a backend on each platform (SPEC.md §3.1, §21 stage 25) | — | `25-audio:01-audio` |
| `zui_profile` records zui's zones and the application's zones, marks, regions and limits, and the I/O, tasks and waits of the `Io` it wraps, into per-thread rings and a versioned raw trace, with each zone's hardware counters, sampled call stacks, precise loads and the modules loaded on Linux, but samples nothing on Windows, where an ETW session is not built yet, and `RUN` gives no instant the process was created; `zui-profile` analyzes a trace into `report.md` and `report.json` and answers queries over it, but names addresses only from DWARF, not from a PDB, takes the display's frame interval as its default, since the trace does not record `Config.frame_interval_ns`, and has no startup and closing, or scripted and guided runs | `zui_profile` with I/O, waits, counters and samples; `zui-profile`, which analyzes the trace into `report.md`, `report.json` and queries, and sets the machine steady and back (SPEC.md §19.12) | `core/zui_profile/`, `profile/` | `26-profile:08-startup-and-close`, `26-profile:09-scripted-runs`, `26-profile:10-guided-runs`; the ETW session and PDB symbols are not queued yet |
| no module holds frame statistics: the tour keeps its own in `Perf`, timed by its own `Stopwatch`, and the processor's counter and its calibration are private to `zui_profile` | `zui_stats`, the sample, the ring, its writer and its reader, and `zui_clock`, which `zui_profile` shares (SPEC.md §19.18.2, §19.18.4, §19.18.5) | `apps/tour/src/perf.zig`, `core/zui_profile/clock.zig` | `32-stats:03-ring-and-format` |
| no host makes memory another process maps, or announces or finds a ring of statistics | the service `zuiStatsRings` on the native, terminal and web hosts (SPEC.md §19.18.6); on the web, a relay worker and a `BroadcastChannel`, its measurements and the transport of a build without cross-origin isolation still to settle | `hosts/native/`, `hosts/web/`, `renderers/terminal/`, `core/src/contracts.zig` | `32-stats:02-web-transport`, `32-stats:04-shared-memory` |
| there is no `-Dzui-stats` and `zui_app` collects nothing; the tour, the test card and the review find a renderer's `submitMicroseconds`, `glyphOverflows` and `layer_overflows` by name; zones are timed in nanoseconds by `zui_debug.ZoneTimer`, and `zui_profile` has no `frameTicks` | one sample a frame at the level the build declares, the renderer's `zuiStats`, `zui_stats.ZoneTimer` and `zui_profile.frameTicks()`, within the cost SPEC.md §19.18.11 states (§16.2, §19.18.1 to §19.18.3, §19.18.7) | `core/zui_app/`, `core/zui_debug/`, `core/zui_profile/`, `apps/`, `renderers/`, `hosts/` | `32-stats:05-collection` |
| there is no viewer of live statistics, natively or on a page, and no key opens one | `zui-stats` and `stats.html`, drawn with `zui_perf`, opened by a key combination `zui_app` keeps from the application (SPEC.md §19.18.7, §19.18.8) | — | `32-stats:06-viewer`, `32-stats:07-launch-key`, `32-stats:08-web-viewer` |
| the tour draws a readout, a strip and a panel of its own frames, and `zui_debug`'s inspector a Performance section of zone times | no app or module draws its own process's performance (SPEC.md §19.7, §19.18.8) | `apps/tour/src/tour.zig`, `core/zui_debug/zui_debug.zig` | `32-stats:09-tour-without-readout` |
| the environment has no `device`, `device_mode`, `idiom_choice`, `viewing_distance`, `fold` or `monitors`, and the wire carries none | each in the record, its default changing nothing (SPEC.md §7.2) | `core/src/input.zig`, `core/zui_wire/` | `20-input:02-core-modules-adopt`, slices 6 and 7 |
| no host reports the device's facts; a context has no idiom, and `zui_design.settings` no setting for it | each host's reports, checked by its suite; `Config.idioms`, `ui.idiom()` and the setting `idiom` (SPEC.md §16.3, §18.3, §18.10, §19.19.2) | `core/src/`, `core/zui_design/`, `core/zui_appearance/`, `hosts/` | `33-adaptive:02-device-facts`; a fold on Android, `24-mobile:01-android` |
| no host enters fullscreen, and no window opens in it; a frame has no window operation | borderless fullscreen on a monitor chosen, and back as it was (SPEC.md §7.3, §16.3) | `core/src/record.zig`, `core/src/host.zig`, `hosts/` | the types, `20-input:02-core-modules-adopt`, slice 6; the rest, `21-windowing:10-fullscreen` |
| nothing holds an element in place: a row that opens or loads above the pointer moves every row below it | `Element.steady`, corrected in layout (SPEC.md §8.3, §19.19.5) | `core/src/layout.zig`, `core/zui_widgets/`, `core/zui_widgets_data/` | `33-adaptive:03-steady-place` |
| a hidden subtree loses its state after `state_frames_until_eviction` frames, and there is no `zui_adaptive` | `Element.keep_state` and `ui.keepState` (SPEC.md §12), and a pane's room known before it is declared (§19.19.4) | `core/src/state.zig`, `core/src/context.zig` | `33-adaptive:04-kept-panes` |
| each application arranges its own navigation and panes, the tour by breakpoints; there is no `ui.backRequested()` | `zui_adaptive.Shell` with its strategies (SPEC.md §11.3, §19.19.4) | `apps/tour/src/screens/` | `33-adaptive:05-shell`, `33-adaptive:10-page-strategies` to `33-adaptive:15-tour-everywhere` |
| the review and `zui_testing` have no device profiles | the device lab (SPEC.md §18.8, §19.19) | `core/zui_testing/`, `apps/review/` | `33-adaptive:06-device-lab` |
| a dialog is a sheet in any window narrower than 600 units, whatever opened it; no other component reads the idiom, and there is no `ui.lastInput()` | a sheet by touch alone, then each component's forms by the idiom, its room and the input (SPEC.md §11.2, §19.2) | `core/zui_widgets/`, `core/zui_widgets_data/` | `16-defects:42-dialog-sheet-by-width`, `33-adaptive:08-adaptive-components` |
| focus moves by Tab alone; `navigated` gives the focused widget every direction; no design resolves for a distance | focus by direction, whose opposite goes back, and `zui_design.resolveAt` (SPEC.md §11.2, §18.5, §19.19.3, §19.19.6) | `core/src/context.zig`, `core/zui_design/` | `33-adaptive:09-steady-route` |
| `zui_assist` holds the model contract and the journal in memory: the conversation and its hash, the pieces of an answer and `Answers`, the source they arrive through, the check of a tool call, `DraftBudget`, `RecordingModel` and `expectModelConforms`; `checkJournal`, `Journal`, plain data taken and restored by name and a domain's own `zuiSnapshot` and `zuiRestore`, runs, steps, undoing and taking back. It names only `zui` in the module graph; nothing runs a model, records one, or reads `ZUI_ASSIST_RECORD`; no runner calls `touch` or `recordStep`, inverses are called through a `Compensator` the caller hands `takeBack`, the journal's capacities are `JournalConfig`'s rather than `Config`'s, and no run outlives the session | `zui_assist` with exposure and grants, plans, a person-only layer, the journal, its retention, the history, actions and pairing, naming `zui_agent`, `zui_widgets` and `zui_widgets_data` (SPEC.md §3.3, §19.15) | `core/zui_assist/` | `30-assist:03-a-person-first` names the widgets, and the rest follows `29-agents:02-attach-and-outline`; recording a model, the runner and inverses as actions, `30-assist:09-actions`; storage, `30-assist:06-retention`; `Config`, `30-assist:02-grants`. SPEC.md §3.3 still lists `zui_reflect` among `zui_assist`'s modules, which §19.15 no longer does |

Unchanged in shape: element storage in pre-order structure-of-arrays,
the layout passes, the segment cache, ids, the state table, the frame
arenas and parallel measurement. The module boundary is now a graph
(SPEC.md §3.3): each module imports `zui` and the modules beneath it
that `ZuiModules` in `core/build.zig` names.

## 8. Packages

zui is one repository of packages, each with its own `build.zig` and
`build.zig.zon`, naming the others by `.path`.

| Directory | Package | Holds |
|---|---|---|
| the root | `zui` | the package users fetch, which re-exports core's modules, `zui_glyphs`, `zui_fonts`, `zui_tour`, `zui_test_card`, `zui_review` and `zui_profile_viewer`, forwards core's steps, and runs every package's steps in `test-all` and `check-all` |
| `core/` | `zui_core` | the core, the contracts, and the modules: `zui_app`, `zui_async`, `zui_color`, `zui_debug`, `zui_design`, `zui_motion`, `zui_reflect`, `zui_testing`, `zui_tracy`, `zui_widgets`, `zui_widgets_data`, `zui_widgets_views`, `zui_appearance`, `zui_wire` and `zui_icons`; Tracy, fetched lazily |
| `text/glyphs/` | `zui_glyphs` | what font systems and renderers share: the codepoints of a run, the type-erased `Fonts` a renderer draws through, the `Placement` a renderer declares, the one `layOut` that places a run's glyphs for measuring and for drawing, the pixel grid's glyph quads, the `Atlas` that rasterized glyphs are drawn from, the `RunStore` that keeps each text's placed glyphs from one frame to the next, and the font systems' conformance suite; no third-party library, so the root re-exports it |
| `text/truetype/` | `zui_truetype` | `Text`, the text contract on `Face`, zui's own TrueType reader (`sfnt.zig`), outlines (`outline.zig`) and rasterizer (`raster.zig`), every read checked against the font's bytes; its fonts added from embedded bytes or memory reserved for fonts that arrive at run time, any face of a collection among them, Atkinson Hyperlegible Regular as font 0 when none is added, and `zuiFingerprint` over its fonts and placement; the root re-exports it |
| `text/fonts/` | `zui_fonts` | Atkinson Hyperlegible Regular, Bold, Italic and Bold Italic, Liberation Mono, Comic Neue Regular and Bold, and a 51-glyph subset of Tabler Icons, each a `pub const` of its bytes, with their licences; no third-party library, so the root re-exports it |
| `apps/tour/` | `zui_tour` | the tour, Berthline, a harbour management platform on a simulated port that uses every zui feature, `App(.{ .Host, .Renderer, .Text, .renderer_name })` for `zui_app` to run, which gives the font system the three `zui_fonts` typefaces, lays text out for the placement the renderer declares, and offers a screen only when the renderer draws its commands, and acts on its flags, its idle measurement among them; `Kit` and `Tour`, for a driver that begins and ends the frames itself; its headless test on renderers that draw every optional command and none, in pixels and in cells; no third-party library in the module, so the root re-exports it |
| `apps/test_card/` | `zui_test_card` | the test card, a small, fixed application every backend draws for the checks that run it: seven regions at 640×384 units, each with an id, in six scenes, each a pure function of its state, whose input the card makes in place of the host's; its script, `script.steps`, which `--script` runs through the host's own input, each step checked against the values the card prints, its focus and a reference card's drawing of the step's scene, a target's `Config.ScriptDriver` handing each input to its host; `App(.{ .Host, .Renderer, .Text, .renderer_name })` for `zui_app` to run, in the three `zui_fonts` typefaces laid out for the placement the renderer declares; `Card`, for a driver that begins and ends the frames itself; its headless test on renderers that draw every optional command and none, in pixels and in cells; no third-party library in the module, so the root re-exports it |
| `apps/review/` | `zui_review` | the appearance review, `App(.{ .Host, .Renderer, .Text, .renderer_name })` for `zui_app` to run over `Config.components` at `Config.level`: every permutation examined at `init` in a context of its own, for a renderer that draws every optional command, hashed and audited; the permutation under the cursor shown on a stage in its environment; the verdicts, a ZON file by `PermutationKey` and command hash, in fixed room, read from and written to bytes the target gives and takes; the report in Markdown and HTML; `writeCheck`, and the `check-verdicts` tool that fails a review not done; the workbench, one component's permutations drawn by `zui_draw`'s CPU reference into images and restyled from a design file's bytes, each failing one badged; its headless test, a scripted session pinned as snapshots; no third-party library in the module, so the root re-exports it |
| `apps/profile/` | `zui_profile_viewer` | the profile viewer, `App(.{ .Host, .Renderer, .Text, .renderer_name })` for `zui_app` to run on a trace and its `report.json` of schema 2, handed as bytes to `initWith`, which builds its model there and allocates nothing after: the findings, a timeline of every thread with zones nested, I/O, waits and marks, a frame explained, the frame times against the display frame, the zones and functions, and the limits' high-water marks; its headless test on a checked-in trace of `profile/`'s injected fixture; no third-party library in the module, so the root re-exports it |
| `renderers/gpu/` | `zui_gpu_renderer` | the GPU renderer, `Renderer(.{ .backends })` on a `zui_gpu.Gpu` of the backends named, `Default` Direct3D 12 on Windows, Vulkan then OpenGL then OpenGL ES on Linux, and OpenGL then OpenGL ES elsewhere: each frame built by `zui_draw` and drawn by `zui_gpu.pipelines`, backdrop blurs and materials among them, into `offscreen` surfaces, Win32 windows, and Wayland and X11 windows, each window presented through its backend's swapchain, in `.sdr` and, on Direct3D 12 and on Vulkan where the window offers it, `.scrgb_fp16`, with images as `zui_gpu.Image`; `ZUI_GPU_BACKENDS` switches backends off by name, `none` every one; with no backend starting, every frame drawn through `zui_cpu_renderer` instead, saying why; its tests draw the test card's scenes and its `conformance` step the renderer suite against the CPU reference on each backend of the target, offscreen and in a window (`18-gpu:09-gpu-renderer`); the native host's tour and test card draw through it; no third-party library |
| `renderers/sokol/` | `zui_sokol` | the sokol renderer, on sokol_gfx through sokol-zig, its conformance harness and its shaders; sokol, fetched lazily. It draws the template project; it is the bridge under the drawing stage until zui's own backends pass, and leaves in `18-gpu:08-retire-sokol` |
| `renderers/cpu/` | `zui_cpu_renderer` | the CPU renderer, `Renderer`: `zui_draw.CpuRendererOf` drawing every frame into pixels reserved at `init` and writing them into a Win32 window with GDI's `SetDIBitsToDevice` (`gdi32.dll` and `user32.dll` loaded at run time, only kernel32 linked), a Wayland window through `wl_shm` buffers and an X11 window by MIT-SHM's `ShmPutImage` or `PutImage` through XCB (the client libraries opened at run time, libc alone linked); `offscreen` surfaces; `zui_gpu.Image`s kept in an image table reserved at `init`; its `conformance` step presents every scene of the test card into a window never shown, each identical to its approved image, and runs the renderer suite through it (`17-draw:17-cpu-renderer`) |
| `renderers/terminal/` | `zui_terminal` | the terminal renderer, the terminal host, its input decoder and raw-mode terminal, its conformance harness, and the `tour` and `test-card` targets on them, in `zui_truetype`'s text laid out in cells |
| `renderers/webgl/` | `zui_webgl` | the page's renderer: `Renderer`, `zui_gpu_renderer` on `zui_gpu_webgl.WebGl2`, drawing each frame through the drawing stage's GLSL ES pipelines into the `.web` canvas the page registers, and starting its backend again on the canvas given back after a lost WebGL context; no JavaScript of its own and no third-party library (`18-gpu:05-webgl2`, slice 3) |
| `hosts/native/` | `zui_host` | native hosts, one directory per OS, chosen by target: `windows/` (`04-native-host:01-windows-host`) and `linux/`, on Wayland or X11, chosen at run time (`10-reach:01-linux-host`), the rules they share in `shared/`, their conformance harnesses, and their examples, drawn by the GPU renderer (`renderers/gpu/`): the `tour`, `test-card`, `review` and `profile-viewer` targets among them; no sokol is fetched |
| `hosts/web/` | `zui_web` | the browser, as a thin client over `zui_wire` (`09-seeing-the-ui:04-demo-in-browser`), then a web host (`10-reach:02-web-host`); today the client's decoder, in WebAssembly, which draws through `renderers/webgl/` and is checked against the CPU reference drawing the tour's frames, and the page's input written back as records the tour takes, with the cursor its frames ask for shown on the canvas; and the tour in a Web Worker on an `Io` of its own, declared for `zui_webgl.Renderer`, whose tasks take turns on workers sharing its memory, drawing the frames it draws natively and timing them on the worker's clock; `Host`, the web host, which runs an application in a dedicated worker drawing on the canvas its page transferred, and the tour target on it, whose page is the one published to GitHub Pages from CI and made cross-origin isolated by a service worker of its own; `draw/`, by path, for `test-draw`'s reference; `gpu/webgl/`, by path, whose browser suite `test-gpu` runs |
| `themes/` | `zui_themes` | designs as `zui.design.Design`s, data in the core's vocabulary: the OS design languages Fluent, libadwaita and Breeze (`11-polish:08-zui-themes`), and fifteen for kinds of application, website and game: professional, tooling, colourful, for children, nerdy and social (`11-polish:48-designs-for-kinds-of-application`), and angular, boring, hobby, fun, maximalist, niche, futuristic, dystopian and alien (`11-polish:49-more-designs-from-tokens`), each with a `Profile` of the kind of software it is for and the face it sets its text in, and each checked with `zui_design` in its tests |
| `examples/` | `zui_examples` | samples (`11-polish:10-samples`); a skeleton today |
| `examples/template/` | `zui_template` | the template project (`11-polish:09-template-project`): a counter on `zui_app` over `zui_host` and the sokol renderer in `zui_truetype`'s text, styled by `zui_design.default`, with a headless test; it names the root by path, so it is built as a user's app is, and is copied out by fetching `zui` in that entry's place |
| `profile/` | `zui_profile_tool` | `zui-profile`, the profiler's native program: a command dispatcher with `setup` and `restore` (`26-profile:06-machine-setup`), which read and change Turbo Boost, the governors and the power plan through `sudo` or an elevated copy of itself, and `MachineState`, the state a trace records and its steadiness; `report` and `query` (`26-profile:05-analyzer`), which read a trace through `zui_profile.format`, name addresses from DWARF, and compare runs by `zui_bench_statistics`; `view` (`26-profile:07-viewer`), which writes the reports and starts `zui-profile-viewer` found beside it or on the `PATH`; it builds on core |
| `draw/` | `zui_draw` | the primitive format and the scene builder, which builds a frame's commands into primitives, batches and the clip, transform and texture tables within memory fixed at `init`, lowering at run time what a `Device` cannot draw, with its own `Diagnostics`; its tests build every scene of the test card and screen of the tour, measured with `zui_truetype`; its benchmark and instruction counts of the core's box tree and text wall; the CPU reference, `zui_draw.reference`, which executes a scene's primitives into an SDR or half-float target with the same pixels on every machine, and `CpuRenderer`, a renderer for `offscreen` surfaces on it that passes the renderer suite; the PNG its snapshots are written in; its tests hold its pixels to hashes and compare every scene of the test card with its approved image, `apps/test_card/snapshots/<scene>.reference.png`, which its `approve` step writes; a benchmark of it drawing the tour's screens; pure Zig, no third-party library, so the root re-exports it |
| `gpu/` | `zui_gpu` | the GPU contract's vocabulary, which `zui.checkGpu` checks a backend against; `Gpu`, a set of backends of which the first to start is kept, handing out handles from tables reserved at start; `Image` and `Material`; the embedding types; the conformance suite and the recording backend; pure Zig, no third-party library, so the root re-exports it. Its backends each sit in a directory of their own and load the system's driver at run time: `gl/`, `direct3d/` and `vulkan/` (below); planned, `webgpu/` and `metal/` |
| `gpu/gl/` | `zui_gpu_gl` | the OpenGL 3.3 and OpenGL ES 3.0 backends, `OpenGl` and `OpenGlEs`, loading EGL, GL and wayland-egl at run time and linking only libc; it draws into textures of its own and presents to the Wayland or X11 window it was started for, and passes the GPU contract's suite and the test card's scenes against the CPU reference, offscreen and, in its `conformance` step, in a window (`18-gpu:04-opengl`) |
| `gpu/direct3d/` | `zui_gpu_direct3d` | the Direct3D 12 backend, `Direct3D12`, loading `d3d12.dll` and `dxgi.dll` at run time and linking only kernel32, its COM interfaces written by hand, and `dcomp.dll` and `user32.dll` with a window's first swapchain; it starts on a hardware adapter or WARP, draws into textures of its own and presents to the Win32 window it is given through DirectComposition, with alpha and in scRGB, and passes the GPU contract's suite and the test card's scenes against the CPU reference, offscreen and, in its `conformance` step, in a window (`18-gpu:03-direct3d`) |
| `gpu/webgl/` | `zui_gpu_webgl` | the WebGL 2 backend, `WebGl2`, for WebAssembly in a page: the contract's tables, capacities and lost device in Zig, which packs each execute's passes and draws into records reserved at start, and a thin executor in JavaScript, `web/webgl2_backend.mjs`, whose one context is made on the canvas the page registers with it (`registerCanvas`), or else on an `OffscreenCanvas` of its own, reading every record's layout from `webgl2_layout.mjs`, which a tool writes from the Zig; it draws into textures of its own and into that canvas's swapchain, and passes the GPU contract's suite on both in headless Chromium, in `hosts/web/`'s `test-gpu`; the page's renderer draws through it (`18-gpu:05-webgl2`, slices 1 to 3) |
| `gpu/vulkan/` | `zui_gpu_vulkan` | the Vulkan 1.3 backend, `Vulkan`, opening `libvulkan.so.1` at run time and linking only libc, every other entry point through `vkGetInstanceProcAddr` and `vkGetDeviceProcAddr`, its types written by hand; it starts on the physical device `StartOptions.power` prefers, draws into textures of its own with dynamic rendering, presents copies of them to Wayland and X11 windows through `VK_KHR_wayland_surface` and `VK_KHR_xlib_surface`, and passes the GPU contract's suite and the test card's scenes against the CPU reference offscreen and in windows (`conformance`); the first of the GPU renderer's backends on Linux |

`hosts/web/`, `themes/` and `examples/` were created ahead of their
items. `draw/` and `gpu/` are working names, from the platform plan
(SPEC.md §3.2), and are made by the items that name them, `draw/` by
`17-draw:02-scene-builder` and `gpu/` by `18-gpu:01-contract`; the
renderers then become one package for each output family.

Text is laid out once, in `zui_glyphs`, and read twice: a font system's
`zuiMeasure` and every renderer's drawing take a run's glyph positions
from the same `layOut`, each glyph advancing the pen by its font's
advance and the letter spacing, without kerning, so measurement stays
additive. A renderer declares the placement it draws as
`glyph_placement` (the terminal's cells, every glyph one cell wide;
otherwise the pixel grid), and a font system lays text out for it. A
renderer is handed the text contract its frames were measured with as
`anytype`, erases it to `zui_glyphs.Fonts`, rasterizes the glyphs a
frame needs into a `zui_glyphs.Atlas` reserved at `init`, in the texels
its texture takes (sokol RGBA, the browser RG8), and places the quads
`zui_glyphs.glyphQuads` gives it, each half a texel wider than its
glyph's coverage, into the blank texels the atlas keeps between glyphs,
so a pixel on a turned glyph's edge looks the same whichever way a
rasterizer decides it; so no renderer names a font system's type, and no
renderer advances a pen of its own. `zui_draw`'s scene builder keeps
each text's quads' glyphs in a `zui_glyphs.RunStore` between frames, so
a text that has not changed is not laid out again. A renderer has no
fonts of its own: text in a font id the fonts do not have is not drawn.
`zui_truetype` reads fonts and rasterizes glyphs in Zig, checking every
read against the font's bytes and allocating only from the scratch the
atlas reserves. Every package has its build and a CI job of its own, and
names core by path, so a change to core is built and tested against each
of them in place; each runs its own steps from its own directory, and
the root's `test-all` and `check-all` run them all. CI runs every
package's job on every push, with a leg for each OS the package runs on,
and core's job from the root, which forwards core's steps, with a leg
for each optimize mode, Tracy, ThreadSanitizer, 32-bit x86 and each
cross-compiled target; its benchmarks and instruction counts run only
when a push changes something under `core/`.

A target is a `main` in a renderer's or host's package that names an
app, a host, a renderer and a font system at one place, as
`hosts/native/examples/tour.zig` names `zui_tour.App` on
`zui_host.Host`, the GPU renderer and `zui_truetype.Text`, adding only
what its host or its flags need (screenshots, the terminal's `--dump`).
Each host builds a `FrameRecord`, from events where its library reports
them and through `zui.InputSampler` where it reports state, then waits
as `nextFrame` says. Each is a renderer
(`03-contracts:01-renderer-contract`): a `Renderer` type implementing
the renderer contract, whose `config()` (`zui_sokol`'s through
`zui_app.contextConfig`) builds the `Config` from its declarations, so
its `switch` over the commands names exactly what it draws (the
terminal's names only the five base commands). `zui_terminal` is also a
host: `zui_terminal.Host` decodes the terminal's input and waits on it,
closes at `close`, and its targets run through `zui_app`. The sokol
renderer has no host of its own: it draws into a native host's `win32`
window without sokol_app, with D3D11 through a DirectComposition
swapchain that keeps alpha so a system material shows
(`04-native-host:02-system-material`), and on Linux into a native host's
`wayland` surface with OpenGL through EGL. `zui_host` runs the tour and
the test card on Windows (`04-native-host:01-windows-host`) and Linux
(`10-reach:01-linux-host`), drawn by the GPU renderer, through `zui_app`
in `zui_truetype`'s text (`04-native-host:03-app-text-contract`). Its
Windows host runs its message loop on a thread of its own. Its `remote`
example runs the tour on `zui_wire`'s host and renderer in one process,
and draws it in another, through a `zui_wire.Client` over the Windows
host and the GPU renderer (`05-wire:04-rendering-elsewhere`), and its
`theme` example restyles a window when its theme file changes, through
the host's file watch (`05-wire:05-watching-files`). The tour imports no
renderer, so it builds for `wasm32-freestanding`, for the web host to
run in a worker declared for `zui_webgl.Renderer`
(`09-seeing-the-ui:04-demo-in-browser`).

The terminal renderer, `zui_terminal`, keeps layout in pixel-like units,
`Text.cell_size` (8×16) to a cell, and paints a cell when its center
lies inside a command's bounds. It declares cell placement, and its
`Text` measures through `zui_glyphs`' cells, as its drawing places each
glyph. `src/cells.zig` paints a frame's commands into a `CellBuffer`;
`src/screen.zig` double-buffers it and writes only the cells that
changed; `src/input.zig`'s `InputDecoder` turns UTF-8, VT key sequences,
SGR mouse reports, focus reports and bracketed pastes into a frame
record's events, Ctrl+C as a key and a terminate request;
`src/terminal.zig` enters raw mode on the alternate screen, restores it
from a signal, a console event or `zui_terminal.panic`, waits as
`nextFrame` says, and wakes through a console input record on Windows
and a pipe elsewhere, which SIGWINCH also writes; `src/host.zig`'s
`Host` puts them together as zui's host contract, handing the `Renderer`
its stdout writer in each `.terminal` surface. Its conformance harness
reads each pixel back as the cell covering it, so it passes the renderer
suite at a tolerance of 0, and its `test` step runs the suite too. Its
targets are `examples/tour.zig`, the whole tour, less the screens whose
commands a terminal does not draw, and `examples/test_card.zig`, the
test card at 80×24 cells, both in `zui_truetype`'s text laid out in
cells; each takes `--dump`, which draws frames into cells without a
terminal and prints their glyphs (`examples/dump.zig`).
`src/snapshot.zig` writes cells as text, reads them back and names the
cells that differ, with which the test card's `--dump --check` compares
each scene with its committed snapshot, and `--dump --approve` writes
them.

The sokol renderer, `zui_sokol`, names sokol-zig as a lazy dependency,
`draw/` by path for `zui_draw`, and `text/truetype/` by path for its
conformance harness, so sokol-zig is fetched only when the package's own
`build()` runs, as the root's does not; given
`-Dtarget=wasm32-freestanding` it makes nothing. `src/renderer.zig`
builds each frame into a `zui_draw` scene, and
`src/primitive_drawing.zig` draws its batches through sokol_gfx alone,
one instanced draw each, on D3D11 (Windows), Metal (macOS) or OpenGL
(Linux, and with `-Dgl=true` anywhere), into sokol_app's swapchain
(`.embedded`), an offscreen image in `.sdr` or `.scrgb_fp16`
(`.offscreen`), a native host's `win32` window, or its `wayland` surface
through EGL (`src/egl.zig`). `src/backdrop_blur.zig` blurs beneath each
backdrop blur's batch. A context drawn by it is configured with
`zui_app.contextConfig(zui_sokol.Renderer, .{ .Text = … })`; its `Image`
and `Material` are `src/root.zig`'s and `src/material.zig`'s. The
shaders are written in `src/*.glsl` and checked in as the `.glsl.zig`
sokol-shdc makes of them for GLSL 410, HLSL 5 and Metal, so a build
never runs sokol-shdc; its `shaders` step regenerates them, and
formatting skips them. `src/conformance.zig` runs the renderer suite in
a sokol_app window's first frame, into the swapchain and into offscreen
images, always with OpenGL, since sokol_gfx cannot read a frame back and
the harness reads it with `glReadPixels` and `glGetTexImage`; its text
is `zui_truetype.Text`, in its default font. On Linux its build links
through LLVM and LLD, as the native host's does.

The native hosts, `zui_host`, choose their directory by the target's OS:
`zui_host.Host` is `windows.Host` or `linux.Host`, and any other OS is a
compile error naming it. On Windows the module links the Win32, DWM,
DXGI, COM and UI Automation libraries; on Linux it links libc,
libwayland-client and libxkbcommon, and speaks D-Bus through a client of
its own (`linux/dbus.zig`). Its `test` step runs the unit tests and
`windows/conformance.zig` or `linux/conformance.zig`, which run zui's
host suite and the host's own tests against windows the user never sees,
reading the Windows host's through a UI Automation client
(`windows/uia_client.zig`); `check` compiles them and every example. The
examples in `examples/`, the `tour` and `test-card` targets among them,
are drawn by the GPU renderer through `examples/window_renderer.zig`, so
no target of the package names `zui_sokol`, and the build fetches
nothing. On Linux its build links through LLVM and LLD, as the
renderers' do.

The page's renderer, `zui_webgl`, is the drawing half of the browser's
client and of the web host: `src/renderer.zig`'s `Renderer` is
`RendererWith(.{ .backends = &.{zui_gpu_webgl.WebGl2} })`, the GPU
renderer on the WebGL 2 backend, which builds each frame into a
`zui_draw` scene in the same WebAssembly instance and draws it through
the drawing stage's GLSL ES pipelines into the `.web` canvas the page
registers with the backend's executor. It declares the GPU renderer's
`zui_gpu.Image` and `zui_gpu.Material`, so an application configures its
context for it on any target, and `RendererWith(.{ .materials })` the
application's materials. A frame drawn on a lost device is dropped, and
the surface given back after the context returns starts the backend
again on its canvas, in the memory `init` reserved (`restartBackend`).
It names `renderers/gpu/`, `gpu/` and `gpu/webgl/` by path, no
third-party library, and never a host or a font system; its tests run on
a recording backend, and its `check` compiles them for
`wasm32-freestanding`.

The web host, `zui_web`, names `renderers/webgl/` by path for the
client's drawing, `gpu/webgl/` by path for its executor, `text/` by path
for the client's text, `apps/tour/` by path for the tour, and `draw/` by
path for `test-draw`'s reference. `src/text.zig` is the client's text:
the TrueType fonts the page hands over, in the order the tour added
them, into memory reserved at `init`, held by a `zui_truetype.Text` that
has no default font, so the client embeds none. Once the page hands
fonts over, the client's stream carries their fingerprint, and a stream
measured with other fonts is refused. `src/browser.zig` is the client's
WebAssembly exports, decoding a stream with `src/frame_stream.zig` and
writing input records with `src/record_stream.zig` and
`src/browser_input.zig`, for a context of the tour's shape
(`src/demo_ui.zig`); `src/tour_worker.zig` runs the tour in a Web Worker
through `src/tour_session.zig`, which steps a `zui_app.Session` of
`zui_tour.App` on `src/stepped_io.zig`'s `Io`, on a stepped host over
the page's records and a renderer that declares what
`zui_webgl.Renderer` declares and writes each frame as wire bytes for
the page, folding the `Io`'s next wake into the session's with
`NextFrame.sooner`. `src/host.zig` is the web host's logic,
`HostOn(Platform)`, a pushed host over a platform type that gives it the
page's clock, events and event loop, tested natively on a scripted one;
`src/browser_host.zig` is `Host`, `HostOn` the imports of the worker it
runs in, with the exports that worker calls, and `src/worker.zig` the
shared memory, task threads and `SteppedIo` an application's module runs
on there, which the tour target, `examples/tour.zig`, names. `web/`
holds the page, its service worker, the worker glue and the Node scripts
the checks run, and `tools/` the native programs they run: the tour's
stream (`demo_stream.zig`), its frames in a worker's ticks
(`tour_frames.zig`), the CPU reference's drawing of them and what drew
each pixel (`draw_reference.zig`), and its replay of the page's records
(`replay_input.zig`). `test-draw` lives here, since it draws through the
client and its page. On Linux the tools link through LLVM and LLD, as
the renderers' do.
