## 06-text-and-layout:17-wrapped-lines-cached — Wrapped lines kept with the string cache

**Grounding.** `wrapTexts` wrapped every text wider than its box from
its bytes every frame, though a warm hit in the string cache already
proved the text unchanged. Under Callgrind, `wrapTexts` was 47% of warm
text's `endFrame`.

**Plan.** Keep the lines of a text's last wrap beside its cache entry.
**Done when:** warm text is faster by `bench-compare`, cold text no
slower, and the string cache's growth is recorded.

`measureText` now writes the metrics into the text's record and returns
the index of its string's entry, or `new_string` for a string it had to
measure; the record keeps the index in what was padding, so it stays 64
bytes. `wrapTexts` writes a text that fits on one line itself, without
calling into the wrap. A text that wraps first looks at its entry: if
the entry was last wrapped at exactly this width, its lines are copied
and nothing is measured or walked. Otherwise the text is wrapped and,
for a string found rather than measured, its lines kept when there are
at most 4 of a text under 64 KiB. Lines are kept in an array beside the
entries, so a frame that only measures never touches them. An entry
records the generation it was measured in, so a text whose entry another
string takes later in the same frame neither reuses nor keeps lines
there.

The string cache grows by 8 bytes an entry and 36 bytes of lines an
entry, 44 KiB at the default 1,024 entries; SPEC.md §20.2 has no memory
budget.

`zig build bench-compare -- adc5677` (100 rounds over 3 layouts, turbo
off, pinned): warm text −43.4% (123.0 to 69.6 µs), the documents view
−12.5%, single-line texts −9.7% (60.8 to 54.9 µs), depth 64 −1.7%.
Slower: `init` +3.4% (101.6 to 105.2 µs) and `initBuffer` +1.5% (8.4 to
8.5 µs), from the larger cache; cold text +0.7% (263.2 to 265.3 µs); new
strings +0.3%, within noise. `zig build counts`: warm text's `endFrame`
−36.8%, single-line −7.1%, documents view −11.9%; cold text +1.4% and
new strings +1.3%, for the index and the two fields of every string they
measure.

Tried and dropped:

- **looking the string up again by its key in `wrapTexts`,** with an
  8-byte key in the record: cold text +7.6% instructions;
- **one flag for a frame in which any entry in use was given up:** the
  warm text wall fills 98% of the cache, so the flag was set every frame
  and nothing was reused;
- **a 4-byte index in the record,** which made it 68 bytes: +2
  instructions a text in declaration.

**Spec.** §9.3.
