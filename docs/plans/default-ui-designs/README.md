# zui's default design

The approved default design, from the showcase at
<https://claude.ai/artifact/TR8QmQsFoHdqBdu58p7ryP>: its colors, type,
spacing, shape, elevation and motion, and the components it styles. The
work is tracked in `docs/progress/11-polish/` and
`docs/roadmap/11-polish/README.md`, and the owner's answers to its open
questions are in `docs/roadmap/decisions.md`.

## The files here

| File | Holds |
|---|---|
| `exports/zui-default-design.json` | everything: the `Design`, every role's tone in all four schemes, the layer shares, the resolved hex of every role in every state, the text styles at text scale 1 and 1.5, the metrics, elevation, motion, the accent presets, the personalities, each component's spec, the changes to zui, and every contrast check with its measured value |
| `exports/color-roles.zig.txt` | the `ColorRole` enum with the 12 new roles, and `partnerOf`, `kindOf` and `tierOf` |
| `exports/tones.zig.txt` | the four schemes' tone tables, in the shape of `tones` in `core/zui_design/palette.zig` |
| `exports/design.zig.txt` | `TypeRole` with `label_strong`, `zui_design.default`, each type role's scale step and font |
| `exports/tokens.zig.txt` | control heights and icon sizes per density, the focus ring, the target floors, the elevation levels per scheme and the motion tokens |
| `exports/resolved-colors.md` | each role's resolved color, idle, hovered and pressed in light and dark, idle in high contrast |
| `personalities/quiet-instrument.json`, `personalities/crisp-technical.json` | the two other personalities the showcase sketched: each one's `Design` fragment, preferences and skin choices, the CSS the page drew it with, and its colors as resolved from its seeds |

The files in `exports/` are the showcase's six Copy texts, byte for
byte, with no final newline. The Zig drafts are fragments that name
`std`, `Scheme` and other declarations of the files they go into, so
they are kept as `.zig.txt`; `zig fmt` and `zig ast-check` would refuse
them as `.zig`. `.mdformat.toml` excludes `exports/` so the formatter
leaves the Markdown table as it was copied.

`11-polish:06-text-editing` and `11-polish:31-rich-text-reordering`
still read `components` from the JSON.

## Where the resolver differs from the export

`resolved` in the JSON is out of date in three places, and the resolver
was kept in each:

- **`danger`.** It shared `success`'s lightness in every scheme, so the
  two collapsed under simulated tritanopia and achromatopsia, and the
  comptime resolve failed. By the owner's choice `danger` is darker: L
  0.355 in light and dark, 0.24 in high contrast.
- **The surfaces' layers.** The port searched each surface's layer share
  against the text role partnered with it alone, but `on_surface` sits
  on every surface. In light `surface_sunken` and in light high contrast
  `background`, `surface_raised`, `surface_sunken` and `surface_overlay`
  its full layers would take `on_surface` below its target, so the
  resolver gives them less.
- **`outline_muted` disabled.** The port left it as it was; the resolver
  greys and fades every foreground role.

`core/zui_design/default_tests.zig` compares every other value to
`core/zui_design/default_expected.zig` to the byte.
