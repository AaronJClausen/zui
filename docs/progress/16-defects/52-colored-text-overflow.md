## 16-defects:52-colored-text-overflow — Formatted text past its buffer keeps what fits

Formatted text longer than 512 bytes draws its raw format string
instead.

**Grounding** (at `75d75df0`, from the comment audit of `apps/`: read in
the code, not reproduced).

- `Shell.printColored` (`apps/tour/src/kit.zig:309`) formats into a
  512-byte stack buffer and, when `bufPrint` fails, draws `format`
  itself, placeholders and all, and reports nothing.
- SPEC.md §17.2: a limit keeps what fits and reports it.

**Plan.** First confirm it: find whether any caller can format past 512
bytes (a vessel name, a catalog message in a long locale); a test that
prints 600 bytes shows the raw format today. Then draw what fits, cut on
a UTF-8 boundary, and report the cut where the tour reports its other
limits.

**Done when.**

- [ ] the 600-byte test draws the first 512 bytes' whole characters
- [ ] the cut is reported

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done: `Shell.printColored` drew the raw format string past
512 bytes; it now draws the first 512 bytes cut on a UTF-8 boundary,
counts each cut in `Shell.printedTextCuts`, and the performance panel
shows the count as `performance_text_cuts`, under the layer and glyph
overflows. A test in `apps/tour/src/tests.zig` covers 600 bytes of
ASCII, a cut at exactly 512 bytes of two-byte characters and one falling
mid-character. The counter is the tour's own, not yet in `perf`.
