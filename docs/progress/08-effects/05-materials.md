## 08-effects:05-materials — Materials

**Plan.** The decoration's `material`, typed by the renderer's
`MaterialHandle`, emitted in place of the background and lowered to it.
**Done when:** snapshot and lowering tests; the renderer suite's
reference scene declares it, and one renderer that declares the command
passes the suite; `counts` moves no scene beyond the noise.

`style.DecorationWith(MaterialHandle)`, `StyleWith` and `ElementWith`
make a context's types, `Ui.Decoration`, `Ui.Style` and `Ui.Element`,
identical to `zui.Decoration`, `zui.Style` and `zui.Element` when the
handle is `void` (`7af04c6`). A decoration with a material is kept even
without a background, and emission draws the `material` command over the
shadow and backdrop blur and under the gradient, its fallback the
background or transparent; for a renderer without `.material` it draws
the background and lists `.material` in `Diagnostics.lowered`.
`core/src/tests/materials.zig` tests both ways, a static style's
material and the order; snapshots write a material. The renderer suite's
reference scene declares a material when the harness gives one
(`harness.material(color)`), and its pixel renderer passes drawing it
and with it lowered, and fails drawing the fallback in its place.

The sokol renderer (`5903f48`) declares it with `zui_sokol.Material`, a
pattern between two colors (`solid`, `sheen`, `aurora`) moved by a phase
the application turns, and passes the suite on Linux with
`Material.solid` drawn through its shader, in a frame that also blurs a
backdrop. sokol_gl takes no shader of its own, so a material is a
triangle fan drawn with sokol_gfx at the start of its own layer, before
that layer's sokol_gl shapes; the shader is written in GLSL and checked
in as sokol-shdc's translation to GLSL 410, HLSL 5 and Metal. Its tour
gains a Materials screen: a card drawn by the shader with every field on
a slider, each pattern, a material beside its fallback, and a shadow
beneath one with a border and button over it. The tour's helpers that
build elements now name `Ui.Element`.

Measured: `counts` against `613760e` moved one scene, the documents
view's declaration, by 40 instructions (30,527 to 30,567, +0.13%), every
other scene and phase unchanged; `materialOf` is `inline`, since out of
line its `null` for a `void` handle was not folded and declaration grew
up to 6.3%. The sokol renderer's Materials screen held 144 fps at 144 Hz
on Linux, its "sokol submit" reading 2.3 ms in one sample; the GPU's
cost is not timed.

Not done: the sokol renderer's material has been drawn only with OpenGL;
its HLSL and Metal are sokol-shdc's and compile only when the tour runs
on Windows or macOS. The raylib and terminal renderers draw the
fallback.

**Spec.** §10.1, §13.1, §13.3.
