## 06-text-and-layout:20-text-commands-point-at-style — Text commands that point at their style

**Grounding.** `RenderCommand.Text` (`core/src/commands.zig:85`) holds a
copy of its `TextStyle`, 20 bytes of its 40, and `emitText`
(`core/src/emission.zig:330`) copies the record's style into every line.
A command is 80 bytes.

**Plan.** `style: *const TextStyle`, pointing at the text record's
style, which the frame holds until it is released as it holds `content`.
Renderers read `text.style.size` unchanged. `zui_wire` sends a single
pointer as what it points at, and keeps a copy beside the command's text
in its histories and the remote's slots.

**Done when:** a renderer reading a text-heavy frame's commands is
faster by `bench-compare`, and no scene is slower.

**Status.** Measured at `9154f3f` in the core alone, then set aside on
the branch `p12-text-style-pointer` (`7e9d2fb`, off `fb3c7bd`), whose
commit message lists what is left. A command becomes 72 bytes, not
fewer, since a border's 36-byte payload then sets the union's size, and
a text payload 32. By `counts`, the text scenes run 0.06% to 0.24% fewer
instructions and their simulated D1 misses change by under 0.1%, while
`4096 interactive boxes`, which draws no text, runs 1.17% more. No scene
reads the commands as a renderer does, which is where the audit put the
saving. `1000 labels, rendered` (`core/bench/scenes.zig`) now does:
1,000 single-line labels in 8 bordered columns, all inside the viewport,
whose commands are read after each frame as the sokol and raylib
renderers read them, each command's bounds and payload and, for a text,
its style and every byte of its content, a pen advanced glyph by glyph.
`bench` times the read as a phase of its own (`, read`), and `counts`
counts it: 35.5 µs and 244,757 instructions a frame at its commit, from
about 1,000 text commands and 16 for the columns.

Carried onto `main` after `a021c1d` and finished, then judged and not
shipped: parked on `p12-text-style-pointer-on-main` (`7e27942`), which
supersedes `p12-text-style-pointer`, with the terminal renderer's two
tests changed beside it. A context that clamps `ExtendedColor` points
its commands at a clamped copy per text record,
`Frame.clamped_text_styles`, which exists only there; `zui_wire` copies
the style beside the text in its histories and the remote's slots. The
raylib and sokol renderers pass against it unchanged; the web host's
tests, which build three text commands by value, were not updated. Every
check passes. `bench-compare -- a021c1d --require-quiet` (100 rounds
over 3 layouts, turbo off, pinned): the read +0.4% (+0.1% to +0.9%),
within its band, so not faster; called slower, beyond their bands, are
`4096 interactive boxes`' declaration +2.3%, the documents view's +2.4%,
both cells scenes' +0.8% and +1.3%, warm, single-line and cold text's
+1.1% to +1.2%, and `depth 64`'s `endFrame` +1.3%. By `counts`, the read
runs 0.76% more instructions with 45.6% more simulated D1 misses (1,917
to 2,791 a frame): the style becomes a load from the frame's text
records, away from the command the renderer is already reading, while
every `endFrame` runs 0.05% to 1.09% fewer instructions. The saving the
audit predicted is not there for a renderer that reads the commands in
order.

**Retired by the owner** on those measurements. The scene stays on
`main`.
