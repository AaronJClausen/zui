## 12-font-system:10-font-families — Families, checked by the compiler

An application declares each of its fonts once, as a family of files,
and asks for a weight and a slant. A face its files do not have is a
compile error that says what to do, so a wrong weight is never drawn
silently.

**The choice.** The owner settled open decision 9 on 2026-12-26
(`docs/roadmap/decisions.md`, *Made*). What it asks of this item:

- a face is looked up once and is the plain `FontId` a style already
  carries, so no command, key or atlas entry grows;
- a weight is a number and nothing else. There are no names such as
  `semibold`: most code is written by agents, and two ways to say one
  thing make a codebase drift;
- the fonts an application supplies are checked when it is compiled, or,
  for one that arrives at run time, against the weights it declares, as
  soon as it is loaded;
- a system's font, or a typeface the user chose, takes the nearest
  weight and reports it, since nobody can know what a machine has.

**Grounding** (at `17741f45`).

- **A font is one file.** `zui_truetype.Text.addFont` gives a `FontId`
  to one file, of at most `max_fonts = 8`
  (`text/truetype/src/root.zig:26`), and nothing says which files belong
  together. The capability test of 2026-12-16 had to draw Inter 500 and
  600 as Regular and Bold.
- **The files are known when an application is compiled.** `zui_fonts`
  gives each as the bytes of an `@embedFile`, and `zui_app.Text` already
  adds an enum of typefaces at comptime (`core/zui_app/zui_app.zig:60`).

*What each way of naming a family costs,* measured on 2026-12-23 at
`bccd9643` by an experiment that added `weight: u16 = 400` and
`italic: bool` to `TextStyle` and took `@sizeOf` in a Debug test build,
then reverted. `TextRecord` has since given up 4 bytes, by indexing its
lines in 16 bits, so its 64 is now 60 and its 68 would be 64:

| | Today | A family in the style | A face for each weight | A registry resolving to a face |
|---|---|---|---|---|
| `UndecoratedTextStyle` | 20 bytes, full | 24 | 20 | 20 |
| `RenderCommand`, `TextRecord` | 80, 64 | 88, 68 | 80, 64 | 80, 64 |
| `MeasureKey` | 12 | 16 | 12 | 12 |
| Atlas key | font u16, size u16, codepoint | the same, `font` a face | the same | the same |
| `ShapedGlyph.font` | the style's font or a fallback | a face type of its own | as today | as today |
| `zui_truetype.Text` | 9,872 bytes, 8 faces of 1,232 | a comptime count, +1,232 a face | the same | the same |

Any field added to the style costs 4 bytes in it and 8 in every command,
since its fields are 20 bytes of 4-byte alignment; packing `weight` into
4 bits does not avoid it. That is the 80 bytes
`12-font-system:03-runs-and-atlas` wants kept, and its run range would
add to them again. `03` already keys the atlas by face and its runs
carry the face a glyph is drawn from, so a family needs nothing there
beyond a type for that face. The last column is the choice. None of the
eight bundled faces is variable (no `fvar` or `gvar`); all but the icon
font carry `GSUB` and `GPOS`.

**Tried,** on 2026-12-26, outside the repository, on Zig 0.16.0: a
family that reads each file's weight and slant from its `OS/2` table at
comptime. It read all four faces of Atkinson Hyperlegible, and refused a
weight, a slant and a family that were not there, each error naming the
line that asked. Two thousand lookups added about 20 ms to a build of
0.26 s. Two traps:

- A lookup that is an `inline fn` spends its caller's branch quota, and
  a function with some hundreds of them stops compiling. An ordinary
  function with comptime parameters, its answer in a type made once for
  each weight and slant, does not.
- `@src()` is refused outside a function, so a message cannot give the
  declaration's line. `@typeName(@This())`, passed where the families
  are declared, gives its file, and still did when the file was moved. A
  path so made starts at the module's root, so `src/` is assumed.

**The declaration and the lookup.** The names are this item's to settle
with SPEC.md; the shape is the owner's choice.

```zig
pub const fonts = Families(@This(), .{
    .body = .{ .files = .{ inter_400, inter_600, inter_400_italic }, .strong = 600 },
    .heading = .{ .files = .{ fraunces_600 }, .strong = 600 },
    .mono = .{ .files = .{ jetbrains_400, jetbrains_500_italic }, .strong = 400 },
});

const amounts = fonts.face(.mono, 500, .italic);
```

**What each error says.** What went wrong, what can be used where the
error is, and the file to change otherwise. The remedy at the call comes
first: a new file must be found, licensed and shipped, which an agent
should not reach for by default. All but the variable font's were seen
in the trial, and the last without its place. No message offers the
nearest weight, which would only silence it, and an application has no
call for it.

| Mistake | The message, after `zui: ` |
|---|---|
| a weight the family lacks | `'body' has no normal 500. Use one it has here (400, 700), or add the normal 500 file to .body in src/design.zig` |
| a slant it lacks | `'body' has no italic files. Use .normal here, or add the italic 400 file to .body in src/design.zig` |
| a family not declared | `this app has no font family .serif. Use one of .body, .mono, or declare .serif in src/design.zig` |
| a number that is no weight | `60 is not a font weight, which runs from 100 to 900. 'body' has normal 400, 700` |
| `.strong` with no such file | `'body' has .strong = 600, but no file of that weight. In src/design.zig, set .strong to one of 400, 700, or add the 600 file` |
| two files of one weight and slant | `two files of 'body' are both normal 400. In src/design.zig, remove one, or if its file states the wrong weight, give it: .{ .file = ..., .weight = 600 }` |
| a web font | `file 2 of 'body' is a WOFF web font. In src/design.zig, embed the font's .ttf instead` |
| a variable font | `file 2 of 'body' is a variable font, which zui does not read yet. In src/design.zig, embed one .ttf for each weight` |
| a declared weight that no loaded file has, at run time | `'brand' declares weight 600, but no file loaded for it has that weight`, and where it was declared |

**Plan.**

1. SPEC.md's API for families, in the packages of `text/`: the core
   names no font. A family's files, the weight a file states wrongly
   given beside it, its strong weight, and its ordered fallbacks, which
   `12-font-system:06-system-font-fallback` follows. How the icon font,
   which has no weights, is declared.
2. The comptime reading and lookup, each message above a case in
   `core/tests/compile_errors/`, or in the package's own cases if the
   core cannot reach it. `max_fonts` becomes a count taken from the
   declaration.
3. Families loaded at run time: weights declared, call sites checked by
   the compiler, files checked as they load.
4. The nearest weight, by CSS Fonts 4 §5.2, inside zui alone, for the
   system's fonts and a typeface the user chose (`Factors.face`), each
   substitution in `Diagnostics`.

Variable fonts wait: none of the bundled faces is one, and they need
`fvar`, `avar`, `gvar` and `HVAR` and outlines that move.

**Done when.**

- [ ] an application declares a family of several files and draws each
  weight and slant by its number
- [ ] each message above is pinned by a test, and names the declaring
  file
- [ ] a font loaded at run time without a declared weight fails as it is
  loaded
- [ ] CSS's matching order passes a table test, and a substitution is
  reported
- [ ] a command, a `MeasureKey` and an atlas key are the size they were
- [ ] `zig build check` of the tour takes no measurably longer

**Waits for** `12-font-system:08-sizes-and-families`.

**Spec.** §9.4, §18.6.

**Status.** Not started: decision 9 made on 2026-12-26.
