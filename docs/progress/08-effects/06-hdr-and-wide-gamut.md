## 08-effects:06-hdr-and-wide-gamut — HDR and wide gamut

**Plan.** `Config.Color = zui.ExtendedColor`, clamped for renderers
without `zui_extended_color`; headroom from the environment; the output
format negotiated through `Surface`.

**Done when:** snapshot and lowering tests; the renderer suite's
reference scene declares it, and one renderer that declares it passes
the suite; the Windows host shows HDR white brighter than SDR white.

The first slice landed the core: `zui.ExtendedColor` (4×f16 linear
scRGB, with `Color`'s helpers), `Config.Color` and its compile error,
and `Config.extended_color`, which `zui_app.contextConfig` takes from
the renderer. Every type that holds a color is generic over it
(`zui.BorderWith`, `EffectsWith`, `GradientWith`, `ShadowWith`,
`BackdropBlurWith`, `DecorationWith(Color, MaterialHandle)`,
`TextStyleWith`), named by the context as `Ui.Border` and the rest, and
`zui`'s own unless `Color` is `ExtendedColor`. The commands carry
`Ui.CommandColor`: emission clamps each color for a renderer that draws
only `Color` and sets `Diagnostics.clamped_colors` when that changed
one. A context in `Color` runs the same instructions as before in every
`counts` scenario, and `bench-compare` against `2ac7223` calls no
scenario slower. The flag first made `Diagnostics` 104 bytes, which
moved every array of the frame after it by 8 and made the box tree's
declaration 3.4% slower (2.8% for the documents view); `duplicate_ids`
became a saturating `u16`, so it stays 96. The second slice declares the
renderer suite's reference scene in `ExtendedColor`, with a box of HDR
white, and takes the suite's `extended_color` from the renderer, so one
that declares `zui_extended_color` is given every color as declared and
must encode it as `toColor` does (a test renderer that skips the
encoding fails); `zui_wire.Renderer(Ui)` declares `zui_extended_color`
when `Ui`'s commands carry `ExtendedColor`, and its commands round-trip
in either color. `toColor(fromColor(c))` is `c` for every 8-bit channel,
so the terminal renderer still passes at a tolerance of 0, and the
raylib and sokol renderers pass unchanged. The third slice, in the sokol
renderer (`06a28fa`): its renderer declares `zui_extended_color`, so
`zui_sokol.config` sets `extended_color`, and it encodes each command's
color at the point it is drawn, as `toColor` does, from either color the
application declares; it passes the suite in its sokol_app window, and
fails it when the channels are encoded linearly instead. The fourth
slice negotiates the output format: `zui.OutputFormat` (`.sdr`,
`.scrgb_fp16`) and a host's and a renderer's optional
`zui_output_formats`, which must include `.sdr`, and in a renderer names
`.scrgb_fp16` only beside `zui_extended_color`, each a compile error.
`zui_app` opens the window with the formats both declare,
`zui.sharedOutputFormats`, in `WindowOptions.output_formats`, and
reports them; each native `Surface` carries the format the host chose,
`.sdr` by default, so the backends compile unchanged, and
`surface.outputFormat()` reads it. The host suite fails a surface in a
format the host does not declare. The core's hot paths are untouched;
the raylib, sokol and terminal renderers pass unchanged. The fifth slice
reads an `.scrgb_fp16` target back: a harness whose `beginDraw` returns
a surface in that format is read through its optional `extendedPixel`,
HDR white must read back as `hdr_white` (four times SDR white, within
the tolerance's share of it), and a translucent color is expected to
blend, and a blur to average, in linear light there. The suite's own
test renderer draws into either target and passes in both; one that
clamps HDR into its FP16 target fails, reading back SDR white. Nothing
outside `zui_testing` changed. The sixth slice, in the sokol renderer
(`e06389e`): its renderer takes an `.offscreen` surface and draws into
an image of its own in the surface's format, RGBA16F for `.scrgb_fp16`,
in linear light, through a shader with sokol_gl's layout that decodes
each 8-bit sRGB vertex color and texel; a color brighter than SDR white
is carried divided by its brightest channel, which rides in sokol_gl's
per-vertex point size and is multiplied back. Its conformance run passes
the suite into the swapchain and into `.sdr` and `.scrgb_fp16` offscreen
images, and fails the FP16 run when HDR is clamped. It does not declare
`zui_output_formats` yet, since its `.win32` swapchain is still 8-bit.

The seventh slice, in `hosts/native/` (`da286d5`): the Windows host
declares `zui_output_formats` with `.scrgb_fp16`. It reads the monitor
the window is on through DXGI (whether Windows runs it in HDR, and its
peak) and the display configuration (the SDR white level the SDR content
brightness slider sets), opens the surface in `.scrgb_fp16` there when
the window was opened with it and in `.sdr` otherwise, and reports
`Environment.hdr_headroom`, the peak over SDR white, or 1 in `.sdr`. It
reads them again when the window moves to another monitor, the displays
change, or a setting does. `forced_display_color` keeps its tests off
the monitor. The eighth slice, in the sokol renderer (`f81fd03`): the
renderer declares `zui_output_formats` with `.scrgb_fp16` when it draws
through DirectComposition (not with `-Dgl=true`). A `.win32` surface in
`.scrgb_fp16` resizes the composition swapchain to RGBA16F in linear
scRGB, draws the frame as into an `.scrgb_fp16` offscreen image, which
the suite checks, and copies it into the swapchain through a shader that
multiplies each color by the monitor's SDR white over 80 nits, since
zui's scRGB puts SDR white at 1.0 and the swapchain's puts 80 nits
there. The level is read at most twice a second, since the slider tells
no window when it moves. The ninth, in `hosts/native/` (`cc3033b`):
`zig build hdr` shows boxes of SDR white and two and four times it, and
`-- --measure` reads them back off the desktop in scRGB through DXGI's
desktop duplication, which sees past SDR white where GDI clips at it. On
the reference machine's monitor in HDR (a 1,068-nit peak, SDR white at
280 nits): `scrgb_fp16`, headroom 3.81; SDR white 3.500 in scRGB, twice
it 7.000, four times it 14.000, 2.00× and 4.00× SDR white. The native
hosts' tour, the sokol renderer's demo, its conformance run and every
test pass in `.sdr` as before.

Left for later: the SDR content brightness slider is read again only
when the window moves, the displays change or a setting does, and by the
sokol renderer twice a second, so a headroom reported after the slider
moves waits for one of those; the Linux host (`10-reach:01-linux-host`)
and macOS (`14-macos:01-macos-host`) report no headroom.

**Spec.** §13.1, §13.3, §16.4, §18.
