## 06-text-and-layout:15-id-rect-table — A narrow id → rect table

**Grounding.** `Results.entries` was `nextPowerOfTwo(2 × max_elements)`
slots of 32 bytes, 256 KiB at the default limits, written at random once
per element with an id and read by `widgetState`, `rectOf`, coasting and
zoom; `regionFlags` then read the region as well.

**Plan.** Slots that index dense entries. **Done when:** the interactive
scenes are faster by `bench-compare`, and no scenario slower.

Each slot now holds the smallest index type into `entries`, which are
dense in emission order: 16 KiB of slots at the default limits, 2 bytes
each. `slot_of_entry` keeps the slot each entry took, so `clear` empties
only those, and each entry carries its region's flags in what was its
padding, so `widgetState` reads no region. `Results` is 96 KiB smaller.

`zig build bench-compare -- d0809fd` (100 rounds over 3 layouts, turbo
off, pinned): `4096 interactive boxes` −5.9% (191.5 to 179.0 µs) and its
declaration −7.2% (124.8 to 115.2 µs); pressed −5.7% and −8.5%; `init`
−26.9% (138.3 to 101.0 µs) and `initBuffer` −50.5% (17.0 to 8.4 µs),
which empty the smaller table; nothing slower. `zig build counts`: the
interactive scenes' `endFrame` +1.3% instructions, with 3.1% fewer
simulated D1 misses, and their declaration −0.3%, with 3.2% to 4.1%
fewer.

**Spec.** §5, §11.
