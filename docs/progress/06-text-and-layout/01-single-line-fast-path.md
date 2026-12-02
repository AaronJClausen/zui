## 06-text-and-layout:01-single-line-fast-path — The single-line fast path

`Metrics.has_paragraph_break`, and `wrapLines` emitting a text without
one whose unwrapped width fits as one line, with that width, without
walking its words; a text with `.newlines` and no newline, too.
`measureMetrics` learns of a break from a widest-ended-paragraph width
that starts negative, because a flag carried through its word loop cost
about 4 instructions a word. A randomized test checks that the fast path
emits exactly the line greedy wrapping does, over 2,000 texts of spaces,
newlines and letters at random widths; the golden and randomized layout
tests pass unchanged.

The warm text wall wraps nearly every text in its 160-unit panels, so a
new scenario, `1000 single-line texts, warm`, lays the same sentences in
panels 480 units wide (its own commit, `bf807b9`, so each side of a
comparison has it). Against `bf807b9`:

- `zig build counts`, in a local Docker container: the single-line
  scenario's `endFrame` −17.8% (2,287,233 to 1,879,297 instructions),
  the documents view's −7.8% (97,370 to 89,782); the text walls'
  `endFrame` +0.3%, and text declarations +0.8% (one instruction a text,
  from the larger record);
- `zig build bench-compare -- bf807b9` (10 rounds, i9-10900K): the
  single-line scenario −26.2% (216.0 to 159.9 µs, middle half −26.6% to
  −25.7%), the documents view −2.7%; nothing slower.
