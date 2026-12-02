## 06-text-and-layout:02-whole-string-cache — The whole-string cache

`Limits.string_cache_entries` (1,024 by default, a power of two, with
its compile-error test), and a second table in the measurement cache
keyed by the whole string, its `MeasureKey`, the zoom and the wrap mode.
An entry holds the text's metrics and the widths of up to 16 runs; a hit
copies them into the frame and walks no words, so with
`06-text-and-layout:01-single-line-fast-path`'s fast path a warm label
does no per-word work, and a warm text that wraps reads its word widths
without probing. A text of more than 16 runs is cached by its metrics
alone, and `wrapTexts` measures its runs only when it does not fit on
one line. A golden test lays out wrapping, single-line, long,
newline-separated and zoomed texts in one context over five frames at
two widths and two zooms, against a fresh context each frame, with the
run widths moving between frames; it fails if pending runs are not
measured or if the zoom is left out of the key.

A Callgrind profile first confirmed the cost: at `b99fa79`, 60% of the
warm text wall's `endFrame` was measuring through per-word probes
(`measureMetrics` 27.0%, `Measurer.measure` 21.4%, wyhash 12.1%), and
20% `wrapLines`. Most of the wall's texts wrap, which is why an entry
holds word widths, not only the metrics SPEC.md §9.3 first listed; the
spec now says so. `1000 new strings, warm words` (its own commit,
`77027e8`) is the frame that changes every string. Against `77027e8`:

- `zig build counts`, in a local Docker container: warm text wall
  `endFrame` −53.8% (2,361,336 to 1,090,886), single-line texts −67.6%,
  documents view −25.9%; new strings +0.3% and the cold wall +1.2%, the
  string hash and probe of a miss; nothing else moved by more than one
  instruction;
- `zig build bench-compare -- 77027e8` (10 rounds): warm text wall
  −56.4% (225.3 to 98.5 µs), single-line texts −71.2%, documents view
  −27.8%; new strings −3.9% and the cold wall −5.0%, faster, not slower;
  first frame of 1,000 texts −6.4%; `init` +19.1% (110.7 to 134.8 µs)
  and `initBuffer` +13.2% (9.5 to 10.8 µs), clearing the new table's 104
  KB (`init` allocates 4.75 MiB, from 4.61);
- `zig build bench -- --check-targets`: warm text's fastest frame 98.9
  µs against the 120 µs budget (see *Where we are* in `ROADMAP.md`).

Laying the tables out as structure-of-arrays moved those page faults
from `init` into the first frame (+76% for the documents view's) and
grew the miss paths by 7% in counts, so the entries stay whole.
