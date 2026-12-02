## 06-text-and-layout:06-line-break-segmentation — Line-break segmentation

**Plan.** The optional `zuiSegment` on the text contract, writing break
opportunities into a `BreakSink`; ASCII spaces and newlines without it.
**Done when:** a golden test wraps CJK text with a segmenting test
contract, and texts without it are no slower. **Spec.** §9.2, §9.4.

`zuiSegment(self, paragraph, breaks: *zui.BreakSink)`, checked by
`checkText`, with a compile-error test for a wrong signature. zui splits
a text at newlines itself and asks the contract for one paragraph at a
time; the segments between its breaks are measured and wrapped as words
are, each without the spaces that end it, which hang past the end of a
line that breaks after it. The breaks go into a scratch buffer of
`limits.max_text_bytes` offsets, in `Context` memory only when the
contract declares `zuiSegment`. Without it, nothing changes: the
segmenting path is chosen at compile time, its own functions
(`measureSegments`, `wrapSegmentedLines`), so the default path's code is
the code it was.

Tests: CJK text wraps between characters at the width of whole
characters; Latin words stay whole beside CJK, and the space before a
break hangs; each paragraph is segmented on its own and the contract
never sees a newline; a cached string past the 16 widths a cache entry
keeps wraps as a fresh one, with no new measurements; a contract that
breaks after every space reproduces the default's metrics and lines over
2,000 random texts. `zig build check` declares a thread-safe segmenting
contract, so the parallel path's run iterator is type-checked on every
target.

Fixed on the way: the first word of a paragraph after the first was
given the width of a space before it, so the first line of every later
paragraph came out a space wide too, and sooner wrapped.

`zig build counts` against `c5b0401`, in a local Docker container: warm
text's `endFrame` −2.6% (1,060,636 to 1,033,320), from the fix, and the
other text scenarios −0.2% to −1.2%; every other scenario unchanged.
`zig build bench-compare -- c5b0401` called no scenario slower over 10
rounds, but put warm text's `endFrame` at +4.0% (+0.4% to +5.4%), and an
earlier run of the same code at +6.8%. With the fix taken out, warm text
ran the very same instructions as at `c5b0401`, with the same simulated
cache misses and branch mispredictions, and still measured +7.8%; and
`c5b0401` with only `wrapLines` aligned to 64 bytes measured the
new-strings scenario +2.8% slower. So on this machine where the code
lands moves the text scenarios by several percent, and wall-clock
comparisons of them below that are not meaningful; instruction counts
are. Aligning `wrapLines` did not pin it down and was dropped.
