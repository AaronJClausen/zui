## 06-text-and-layout:18-string-cache-keys-apart — The string cache's keys apart from its values

**Grounding.** Under Callgrind's cache simulation, 39% of cold text's
simulated D1 read misses in `endFrame` (67,646 of 174,532 over 10
frames), and 34% of new strings', fell on one line: the string cache's
probe in `lookupOrClaim`. A text it has not seen walks the whole probe
window for the least recently used entry, and every step lands on a
different 112-byte entry, about 7 misses a text.

**Plan.** Keys and ages in arrays of their own. **Done when:** the cold
scenes are faster by `bench-compare`, warm text no slower.

`LruTable` takes a `KeyLayout`: the string cache keeps its keys and ages
apart from its values, so a window's 8 keys share one or two lines; the
segment cache, probed once a word and hit on its first step, keeps each
key with its 8-byte value, which a hit reads in one line.

`zig build bench-compare -- 5d2eb30` (100 rounds over 3 layouts, turbo
off, pinned): cold text −2.0% (265.2 to 260.0 µs), warm text −1.2% (69.7
to 68.9 µs), single-line texts −1.1%, `init` −11.9% (104.9 to 91.8 µs),
whose reset now walks 8 KiB of keys rather than every entry,
`initBuffer` −1.3%; nothing slower. This wins back what
`06-text-and-layout:17-wrapped-lines-cached` cost cold text and `init`.
`zig build counts`: the cold scenes' `endFrame` −0.7% instructions with
17.4% fewer simulated D1 misses; warm text's has 5.4% more, from its key
and its value now on two lines.

Tried and dropped: **both tables split:** +6% to +7% instructions in the
cold scenes, from three addresses to work out at each of the segment
cache's probes, once a word. Not tried: prefetching the next texts'
keys, which the audit also proposed.

**Spec.** §9.3.
