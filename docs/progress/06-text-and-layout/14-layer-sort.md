## 06-text-and-layout:14-layer-sort — The layer sort

**Grounding.** Any frame with a floating element ran `std.sort.block`
over all its 80-byte commands. With a tooltip declared before a
3,000-cell grid, `endFrame` took 670.9 µs, against 81.3 µs declared
after it.

**Plan.** Sort only what is out of place. **Done when:** both tooltip
scenes are faster by `bench-compare`, and no scenario is slower.

A frame's commands change layer only where emission enters a floating
element or leaves one, so the emitter records each run of commands
outside layer 0 there, and `push` is unchanged. After emission, the runs
are gathered into the unused end of the commands; layer 0's commands
close up behind them, each moving at most once and not at all when no
run comes before them; the gathered runs are sorted only if their layers
were emitted out of order, and copied back in place, the layers below 0
rotated in front. Past 64 runs, or without room at the end, the whole
frame is sorted as before. The `sort_layers` zone now runs when a frame
draws outside layer 0, not when it merely declares a floating element.

`zig build bench-compare -- fb3c7bd` (100 rounds over 3 layouts, turbo
off, pinned): tooltip first −88.2% (671.0 to 79.4 µs), tooltip last
−9.8% (81.3 to 73.4 µs); nothing slower. `zig build counts`: tooltip
first's `endFrame` −86.4% (5,853,440 to 798,765 instructions), tooltip
last's −7.6%; the other scenes' `endFrame` +0.1% to +1.0%, from the
layer check when a level ends.

Tried and dropped, each measured by `counts`:

- **layered commands written backwards from the end in `push`,** as the
  audit sketched: up to +2.9% instructions in scenes with no floating
  element, as `push` choosing between two destinations kept LLVM from
  building each command in place;
- **one cursor and step in `push`, switched out of line:** up to +5.5%,
  from the call on its path;
- **the level's clip and layer endings in one packed byte:** up to
  +3.7%.

**Spec.** §16 (the tracer's zones), §17.2.
