## 11-polish:22-appearance-review — The appearance review

A person steps through the permutations, answers yes or no with an
optional remark, and gets a report of what needs work.

**Grounding** (at `3f4ff58`). The tour is one app over any host,
renderer and font system (`apps/tour/src/tour.zig`), run natively and in
a browser; the raylib renderer takes screenshots
(`renderers/raylib/examples/tour.zig`).

**Plan.**

1. `apps/review/`, the module `zui_review`: an app over the
   application's components that shows each permutation of a level with
   its axis values and the audit's findings; **Y**, **N** and **R** (a
   remark, with a region dragged over the part it is about); arrows
   step, `[` and `]` move between axes.
2. Verdicts in a ZON file in the application's repository, keyed by
   `PermutationKey` and holding the command hash; a verdict whose hash
   no longer matches is stale and asked again.
3. The report, in Markdown and as an HTML page with an image of each
   permutation, grouped by component, then by the axis that brings the
   trouble, with the token or part to change where it can be told.
4. A build step that fails on a permutation that is stale, flagged, or
   failing the audit, for CI.

**Done when.** The review app's headless test steps a scripted session
of verdicts, writes them, changes one token, and finds exactly the
permutations it touched stale; the report of that session is pinned as a
golden; the raylib and web builds open it.

**Waits for** `11-polish:20-appearance-audit`,
`11-polish:21-permutations`.

**Spec.** §18.8.

**Status.** Done. `apps/review/`, the module `zui_review`:
`App(.{ .Host, .Renderer, .Text, .renderer_name })` over
`Config.components`, by default every `zui_widgets` and
`zui_widgets_data` preview (44 components, 378 permutations at
`glance`), at `Config.level`. `Catalog` lays the components'
permutations end to end. `Examination` declares each alone on a 560×400
stage, in a context of its own for `ExaminedRenderer`, which draws every
optional command on the pixel grid, so a hash does not depend on the
renderer that shows it: styled by the design resolved for its axes, in
their environment with reduced motion, for three frames after three
empty ones that clear what the permutation before left; it hashes the
last with `hashCommands` and audits it with `audit`, keeping each
finding with the color roles its two colors are drawn in.
`PermutationSkin` styles every part in the permutation's `WidgetState`.
The window shows the permutation under the cursor on its own stage, in
its environment, with its axes, verdict and findings, the review's own
text in the default look and left to right. `Session` holds the keys:
**Y**, **N**, **R** with a region dragged over the stage, Left and
Right, `[` and `]` choosing the component or an axis, Up and Down to the
nearest permutation with that axis's next value; Y and N move on to the
next permutation stale or unanswered. `Verdicts` keeps them sorted by
key in room given at `init`, reads the ZON file through
`std.zig.Tokenizer` without allocating, keeping the verdicts before a
problem and naming its line and column, and counts verdicts past the
room, keys too long and remarks cut. The report, `writeMarkdown` and
`writeHtml`, groups by component and then by the axes away from the
defaults, lists a permutation unless it is accepted and its defaults
find the same, each with its image, `images/<key hash>.png`, and names
the roles to change; `writeCheck` lists each permutation stale,
unanswered, flagged or failing the audit. The module reads and writes no
file: `renderers/raylib/`'s `review` target reads and writes
`--verdicts`, writes `--report` and saves `--images` by screenshot (378
in about a minute), and `hosts/web/`'s `review` writes the review's
page, `web/review.html`, whose verdicts last while it is open.
`zig build check-verdicts -- <file>`, from `apps/review/`, examines
zui's widgets against a verdict file and fails on any that needs work;
`tools/check_verdicts.zig` is the step an application copies. CI tests
`apps/review/` as a pure package, its snapshots on Windows and macOS,
and opens the review in the raylib display job; `test-host` opens it in
headless Chromium.

Eight tests in `apps/review/src/tests.zig`. The scripted session runs
through the review's own `zuiRecord`, `zuiDeclare` and `zuiObserve` on a
renderer that draws nothing, over Button, Chip, Divider and a fine print
in a fixed gray: it accepts 44 permutations, flags one and remarks on
another over a region dragged on the stage, writes the verdict file and
reads it back to the same bytes, then changes `shapes.chip` to `smooth`
and finds stale exactly the Chip's 9 permutations, each one whose hash
moved; the verdict file and the report in Markdown and HTML equal
`snapshots/` in Debug, ReleaseSafe and ReleaseFast, and `writeCheck`
fails it. Others: a stale permutation asked and accepted; the brackets
and arrows; a remark typed and dropped; every permutation hashing the
same when examined twice; verdicts past the room and a long remark cut
at a character; a malformed file's verdicts kept and its problem placed;
the flags. The `test` step also runs `check-verdicts` on an empty
verdict file, which must fail, and three compile errors. Examining all
378 permutations, 2,268 frames, took 24 ms in ReleaseFast and 164 ms in
Debug (`check-verdicts`' run, while other builds shared the machine). Of
zui's widgets only the table fails the audit, its text cut short at
compact and 200% in 4 permutations. Images come from raylib by
screenshot until `17-draw:03-cpu-reference`; a permutation's state does
not draw what a widget draws only while focused or hovered; and SPEC.md
§19.11 still gives the verdict file and report to `zui_design`;
ARCHITECTURE.md §7 records each.
