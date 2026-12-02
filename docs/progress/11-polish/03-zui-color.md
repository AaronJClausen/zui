## 11-polish:03-zui-color — `zui_color`

OKLab, OKLCH and HSL, mixing and palettes, at comptime.

**Grounding.** `zui.Color` (`core/src/style.zig:30`) is four
sRGB-encoded bytes with straight alpha, written `.rgb(0x3366ff)`
(`:41`); `Color.mix` (`:51`) interpolates the encoded channels, and
`Color.mixOklab` (`:74`) goes through an OKLab of the core's own, which
is private (`:178`) with its transfer functions (`:218`, `:223`), so a
gradient's `colorAt` can mix in it without a module. `zui.ExtendedColor`
(`:105`) is linear scRGB in `f16`, with `fromColor` and `toColor`
(`:129`, `:135`), so OKLab reaches it without a transfer function and
without clamping. Nothing public converts to OKLCH or HSL, makes a
palette, or maps a color outside sRGB back into it except by clamping
each channel (`:223`), which shifts its hue. `std.math.cbrt`,
`std.math.pow` and `std.math.atan2` all run at comptime, but every call
there counts against the branch quota, and `pow` makes hundreds, so a
handful of conversions would end a comptime block at the default quota
of 1000. A module is registered as `zui_motion` was: its `b.addModule`
(`core/build.zig:214`), `tested_modules` (`:227`), the compile-error and
`check` imports, `formatted_paths` (`:393`), `.paths` in
`core/build.zig.zon`, `core_modules` in the root `build.zig:35`, and the
README's import snippet and *Packages* table.

**Plan.** One slice, a module `zui_color` on the public API alone,
adding nothing to the core:

- `Oklab`, `Oklch` and `Hsl`, with `f32` fields named in full and a
  straight `alpha`, each converting to and from `zui.Color`; `Oklab` and
  `Oklch` also to and from `zui.ExtendedColor`, unclamped, and to and
  from each other; `Oklab` from and to linear sRGB with Björn Ottosson's
  matrices; `Hsl` as CSS Color 4 defines it, over encoded channels.
- `toColor` brings a color outside sRGB in by reducing its OKLCH chroma,
  by bisection, keeping its lightness and hue, rather than clipping.
- `mix` in OKLab and `mixOklch`, whose hue takes the shorter arc and
  whose grey end takes the other end's hue; alpha mixes linearly.
- Palettes: `ramp(steps, from, to)`, both ends included; `withLightness`
  and `shiftLightness` for a skin's hovered and pressed shades;
  `lightnessScale(steps, color, darkest, lightest)`, a tonal scale.
  Fewer than two steps is a compile error, pinned by
  `core/tests/compile_errors/color_ramp_too_few_steps.zig` and
  `color_lightness_scale_too_few_steps.zig`.
- At comptime, the sRGB transfer function is two tables of 256 built
  once, and a conversion raises the branch quota itself, so a block of
  hundreds of conversions needs no `@setEvalBranchQuota` of its own.
- Registered at every point a module is, and documented in the README
  and the feature tour; ARCHITECTURE.md's module list and §6 row follow.

**Done when.** Core's tests in Debug, ReleaseFast, ReleaseSafe and on
`x86-linux` pass, with `zui_color`'s own: sRGB's white, black, mid grey
and primaries land within 0.0005 of their published OKLab values, and
the primaries on their OKLCH chroma and hue; a grid of sRGB colors comes
back from OKLab, OKLCH and HSL within one 8-bit step; HSL matches CSS's
examples and wraps any hue; an `ExtendedColor` brighter than white goes
through OKLab unclamped; a mix's ends are its colors exactly and black
to white is `#636363`, as `Color.mixOklab`; OKLCH's hue takes the
shorter arc; a color outside sRGB keeps its lightness and hue and lands
on the gamut's edge; a ramp and a lightness scale are evenly spaced,
keep their ends and hue, and are the same at comptime as at run time; a
comptime block converts a hundred colors at the default quota; and both
compile-error cases. `check` passes natively, for `wasm32-freestanding`
and `powerpc-linux`, and `check-all` passes, so the root re-exports
`zui_color`. No allocation and no change under `core/src/`.

**Spec.** §19.8.

**Status.** Done: `core/zui_color/` with `Oklab`, `Oklch`, `Hsl`, `mix`,
`mixOklch`, `ramp`, `withLightness`, `shiftLightness` and
`lightnessScale`, 11 tests and two compile-error cases, in Debug,
ReleaseFast, ReleaseSafe and `x86-linux`; `check` natively, for
`wasm32-freestanding` and `powerpc-linux`, and `check-all`, pass. A
conversion costs a few hundred comptime branches; each raises the quota
to 200,000, so a hundred shades in one comptime block need nothing more.
Nothing under `core/src/` changed, so no hot path moved and instruction
counts were not taken. `core/tests/instantiate.zig` does not yet name
`zui_color`, so `check` type-checks it only through its tests, on the
host.
