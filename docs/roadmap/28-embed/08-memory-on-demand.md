## 28-embed:08-memory-on-demand — Memory reserved when it is first needed

An application holds memory only for what it declares or uses, still
reserved once and never during a frame, so a framework that is safe by
default also lets an application slim itself down.

**How to take it.** This item settles open decision 11, *Memory reserved
when it is first needed* in `docs/roadmap/decisions.md` with the owner,
then builds what was chosen. It is late work: taken after the stages
before it, not ahead of the queue. Its first slice needs no decision:
read what is cited here, measure what the options below ask to be
measured, and write the options into this file, each with its cost, what
it replaces and what it rules out. Then stop and put them to the owner.
Nothing below the first slice starts until the owner chooses; the choice
is then recorded under *Made*, the open decision and its SPEC.md §22
entry removed, and the plan below rewritten to what was chosen.

**Grounding** (at `331aef04`).

- **The rule today.** SPEC.md §2's fourth principle: all of zui's memory
  is one reservation whose size is a comptime constant, and a frame
  allocates nothing. §4 has `init` make exactly one allocation, of
  `required_bytes`. §16.9 has the renderer reserve its streams' memory
  when it starts, so making a stream allocates nothing.
- **What prompted it.** `16-defects:97-window-sized-streams` raised the
  GPU renderer's `copied_texels` and the CPU renderer's `texels` to
  `1 << 23`: 32 MiB held from `init` by every application, whether or
  not it ever shows a stream, so one 1920×1080 stream with its ring of 4
  works without configuration. The owner kept that default on 2026-12-19
  until this item settles it.
- **What a stream the size of the screen costs,** 4 bytes a pixel and a
  ring of 4: 1920×1080, 8.3 MB a frame and 33 MB; 2560×1440, 14.7 MB and
  59 MB; 3840×2160, 33 MB and 133 MB; 5120×2880, 59 MB and 236 MB. A
  display is not fixed for an application's life: its window moves
  between monitors, a monitor is plugged in, the scale changes.
- **Not only streams.** The renderers' `staging_bytes` (16 MiB), their
  glyph atlases and image tables, and the hosts' and modules' buffers
  are each reserved at `init` by a default an application may never
  need. The first slice lists every one, with its default and who pays.

**The options to settle.**

1. **Fixed at `init`, by defaults** (today): safe and predictable, a
   failure only at startup, but every application pays for the largest
   case the defaults cover, and one past them is refused.
2. **Declared at comptime, nothing by default:** an application declares
   how many streams (or other pools) it may hold and their largest size;
   one that declares none holds nothing, and one that asks past its
   declaration is refused with the option to raise. The rule stays as it
   is; the defaults move to zero.
3. **Reserved once, at first use:** a pool is reserved when it is first
   needed (the first stream made), at the size declared or the display's
   then, and never grown, moved or freed until `deinit`; a frame still
   allocates nothing, and each pool is carved by the same comptime plan
   as `init`'s. The rule becomes one reservation per pool, at its first
   use, and the failure moves from startup to that use.
4. **Sized from the display:** the host reports the largest display at
   `init`, and the pools are reserved for it, and again, once, when a
   larger display appears.
5. **Memory the application hands over:** a pool reserves from a buffer
   or allocator the application owns, as `initBuffer` lets the core live
   in a static buffer.

To weigh in each: what a consumer can turn off and what it saves; where
a failure surfaces and whether the application can recover from it;
determinism and replay; WebAssembly's memory, which only grows; GPU
memory against host memory; many windows; and what a first-use
reservation costs the frame it lands in.

Measure: the memory, host and GPU, the template and the tour hold at
`init` with today's defaults, pool by pool; and the time of a 32 MiB and
a 133 MiB first-use reservation on the GPU renderer's backends and the
CPU renderer, against a frame's budget.

**Plan.** Slice 1, the options with the measurements in, then the
owner's choice; after it, the slices the chosen option needs, starting
with streams and moving pool by pool.

**Done when.**

- [ ] the options are written here with their measurements, and the
  owner has chosen
- [ ] the choice is recorded under *Made*, its SPEC.md §22 entry
  removed, and SPEC.md §2, §4 and §16.9 say the rule as chosen
- [ ] an application that declares or uses no stream holds no stream
  memory, if the chosen option says so, pinned by a test

**Waits for** nothing for slice 1; it is taken late, after the stages
ahead of it in the queue.

**Spec.** §2, §4, §16.9, §17.2, §22.

**Status.** Not started; next, slice 1.
