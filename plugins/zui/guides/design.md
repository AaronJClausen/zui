# Decide the design before the code

## The brief

Write these down, a line each, and confirm what you had to guess when
someone is there to ask:

1. Who uses it, where, and how often.
2. The one task it must make quick, and the two after it.
3. Its screens, named with its users' own nouns, and for each the kind:
   browse, document, canvas, dashboard or form.
4. What every screen shows first, and what gives way when room is short.
5. Density: a tool used all day is compact; one used monthly is roomy.
6. Each screen when empty, loading, failed and overfull.
7. Its character in three words, and the accent, shapes and face they
   lead to.

Two apps with different briefs should not look alike. The template's
teal is a placeholder: change it.

## Seeds, not colors

```zig
const base: zui.design.Design = design: {
    var app_design = zui_design.default;
    app_design.name = "the app's design";
    app_design.seeds.accent = .{ .lightness = 0.55, .chroma = 0.12, .hue = 195 };
    app_design.icons = zui_icons.tabler;
    break :design app_design;
};
```

From these, zui resolves every color in light, dark and high contrast,
every text size and every space, and keeps text legible in each.

| Change | Field |
|---|---|
| accent, neutral | `seeds.accent`, `seeds.neutral`, in lightness, chroma and hue |
| how round corners are | `factors.corner_radius`: `.square`, `.sharp`, `.smooth`, `.soft`, `.bubble` |
| how close things are | `factors.spacing`: `.compact` to `.roomy` |
| type scale | `type.ratio`, `type.body_size` |
| fonts | `load`, from `zui_fonts` or your own file with its licence |

Your user can change the `factors` too, and choose needs no design sets,
such as theme, contrast, text scale and reduced motion, which win over
it: offer them with `zui_appearance`, whose groups say what each setting
changes ([widgets.md](widgets.md)).

`zui_themes` holds whole designs to start from (`professional`,
`tooling`, `nerdy`, `for_children` and more): in `build.zig`,
`zui.builder.dependency("zui_themes", zui_arguments).module("zui_themes")`,
then start `base` from one. Never copy a vendor's fonts, icons, images
or wording.

## The system's material behind the window

`WindowOptions.material = .window` puts Mica, or the desktop blurred,
behind the window where the system has it, which
`ui.environment().system_material` says. For one surface behind the
whole window, set `app_design.materials.chrome` to
`.{ .translucent = .{ .alpha = 0.9 } }`, paint the root in
`surface_chrome`, and while the material shows set
`.on_window_material = true` on the `DesignSkin`: bars then draw no
surface of their own and cards let the material through. Give a panel
you draw yourself `skin.cardSurface(.surface)`. Paint the root in
`background` where the material does not show.

Text must stay legible over any desktop, so the resolve raises an alpha
too clear for black and white. Mica comes near neither:
`ui.environment().system_material_range` is what it may come to, null
for any color. Set `Preferences.beneath_chrome` to it, or
`State.beneath_chrome` of `zui_appearance`, and an alpha of 0.05 is
enough. Do it only when nothing but the material lies beneath the
chrome, and keep the thicker alpha when the range is null or on the
other theme's side, since Mica follows the system's theme, not the one
your user chose. Audit with `.page_stands_for` set to the range, or to
black and white where it is null.

## A backdrop only a shader draws

A moving or procedural fill (an aurora, a sheen, a noise) is a
**material**: a GLSL function the GPU renderer draws over one element's
box, in its corners, in place of its `background`. The window's
renderer, `zui_gpu_renderer.Default`, has one already: a pattern between
two colors, `solid`, `sheen` or `aurora`, moved by a phase you turn each
frame. Make a `zui_gpu.Material.PatternMaterial` with its `.pattern`,
`.first` and `.second` colors and `.phase`, and give its `.material()`
to an element's `.decoration` as `.material`, beside a `.background`
close to its colors. The colors are `zui.Color`s, such as
`.rgb(0x10304a)`, and the phase is in turns, one whole cycle from 0 to
1: `ui.expectedOnScreen().secondsSince(.zero)` over the seconds a cycle
takes, less its whole part. Call `ui.requestFrame()` in each frame that
moves it, and hold it still while `ui.environment().dropsMotion(.slow)`.

For a shader of your own, give
`zui_gpu_renderer.Renderer(.{ .materials = … })` a
`zui_gpu.pipelines.material` and make it the template's `Renderer` in
`src/renderers/window.zig`, adding `zui_gpu` to the window renderer's
imports in `build.zig` as `zui_gpu_renderer` is. A material is named by
its place in that list, and a list of your own replaces the pattern
material, so keep `zui_gpu.pipelines.patternMaterial(.color)` first to
keep `PatternMaterial`'s index 0. Make yours with
`zui_gpu.pipelines.material(.{ .name = "aurora", .color_function = @embedFile("aurora.glsl") })`,
list it second in `.materials`, beside
`.backends = zui_gpu_renderer.default_backends`, and give an element
`.material = zui_gpu.Material{ .description = 1, .parameters = … }`, its
eight parameters.

`aurora.glsl` defines
`vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback)`: the
straight-alpha color at `point`, in pixels from the rectangle's top
left, its `size` in pixels, and the parameters as
`material_parameters[0]` and `[1]`. The limits:

- It computes a color only: one rectangle, with the element's corners,
  clip and blending. Eight `f32` parameters carry what changes.
- The `background` is its fallback, so give it a color close to the
  material's. Anything that cannot draw the material draws that instead:
  the offscreen renderer behind `zig build test` and `zig build look`,
  the terminal, and a backend whose language you left null. GLSL covers
  OpenGL and OpenGL ES; Vulkan wants `spirv_fragment`, Direct3D 12
  `hlsl_fragment`, WebGPU `wgsl_color_function`, Metal
  `msl_color_function`. The frame's `Diagnostics` count each fallback
  drawn.
- With no renderer that draws materials, `Ui.Decoration.material` is
  `void`, as in the template's tests and `look`, and assigning it does
  not compile. Set it only where
  `@FieldType(Ui.Decoration, "material") != void`. There it is an
  optional `zui_gpu.Material`.
- `zig build look` therefore shows only the fallback: open the window to
  see the material.
- The audit does not measure text over a material. Keep the fallback and
  the material both legible under its text.

The first example is `zui_gpu.Material.PatternMaterial`'s own doc
comment, and the second joins `zui_gpu.pipelines.material`'s; the
template has no material.

## In a screen

- One headline, one primary button. Other buttons are `.secondary`.
- Text by role: `.headline`, `.title`, `.body`, `.label`, `.caption`,
  `.numeric`. `.tone = .muted` for what is read second.
- Space by tier: `.s` within a group, `.m` or `.l` between, `.xl`
  around.
- Group with space before lines, and lines before boxes. Not everything
  is a card.
- Corners nest: with `.nested_corners = true` in `.features` (the
  template has it), cards, menus and lists take their corners from what
  they hold. A box of your own does the same with
  `.nested_corners = .{ .lead = .children }` in its `decoration`; give a
  child a `corner_radius` and its parent rounds around it.
- Color says something: accent for what acts or is chosen, danger,
  warning and success for state. Never color alone.
- Words: the verb on the button ("Export report"), the fix in the error.
