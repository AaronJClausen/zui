## 28-embed:07-cpu-producers — Pictures a program computes itself

A program hands zui a picture it computed with its own threads, in the
layout it has it in, at its own pace. Neither side waits, every byte has
one owner at every moment, and a program that shows no such picture pays
nothing for it.

**How to take it.** The owner chose on 2026-12-25, closing open decision
8, and open decision 11 as far as streams go; the choice is under *Made*
in `docs/roadmap/decisions.md` and marked planned in SPEC.md. Build it
by the plan below, a slice at a time.

**The question.** This item first asked which parts of a kit a `.cpu`
producer should be given: the UI's state, a clock, a pool of threads,
half-float pixels. Those have little to do with each other, and the list
left out memory, which was filed apart as decision 11. The question
under both is: when two loops run at different rates and one hands the
other a block of memory, who owns it, from when until when? Every answer
is three facts: where the block is, when it may be read, and when it may
be written again.

**Grounding** (at `97af8985`).

- **The only way in is zui's memory.** A producer paints into the frame
  `acquire` lends (`core/src/streams.zig:128`). A program that already
  has its pixels, from a decoder, an emulator or a simulation, copies
  them there first.
- **zui then copies them again, on the thread that submits:**
  `copyNewestPixels` into staging memory
  (`renderers/gpu/src/streams.zig:318`,
  `gpu/vulkan/src/vulkan.zig:1264`), and the GPU copies them into a
  texture. That thread is the UI's own on every graphics API today: of
  the backends only the recording one declares `zui_render_thread`
  (`gpu/src/recording.zig:68`).
- **One pool, made with the renderer,** holds every stream's pixels
  (`streams.zig:22`, `:134`). Its default is exactly one 1920×1080
  stream with its ring of 4. A second is refused, and so is a 3840×2160
  one, by the pool and again by `staging_bytes` (`:177`). A program that
  shows one raises both for its whole life: 133 MB of pixels and about
  110 MB of staging and read-back memory.
- **Making a stream already takes memory on the GPU:** its texture
  (`:184`), or its ring's for a `.gpu` producer (`:199`).
- **The end of a stream is the program's to get right.** `destroy` may
  be called only after the producer's last call
  (`draw/src/pixel_streams.zig:90`), and a producer's handle points at
  its slot (`:98`), so one kept too long reaches the next stream made
  there.
- **Nothing wakes a producer.** `acquire` and `placement` return null
  and the producer "waits on its own side" (SPEC.md §16.9.4); the
  example at `core/src/streams.zig:131` spins while its stream is
  hidden.
- **zui writes into the producer's frame** to repeat its last column and
  row (`pixel_streams.zig:151`).
- **One layout,** 8-bit red, green, blue and alpha
  (`pixel_streams.zig:68`), and no time in `StreamPlacement`
  (`core/src/streams.zig:71`).

**The options there were.**

1. **Whose memory a picture is computed in:** zui's, copied when it is
   drawn (today); zui's, which the GPU reads itself; the program's,
   copied during a call; the program's, borrowed until a signal.
2. **How long a stream's memory lives:** as long as the renderer
   (today); or as long as the stream.
3. **What else a producer gets:** the kit (planned before); or the
   frame's time and a waker, and the rest left to the program.
4. **Which layouts:** 8-bit RGBA (today); also planes and the video
   layouts; also half floats.

**The options, measured.** Taken on 2026-12-24: Omarchy Linux, i9-10900K
in benchmarking mode, RTX 2060 SUPER (driver 620.73.04), UHD 630 (Mesa
26.3.1), Zig 0.16.0, `-OReleaseFast`, two unrelated processes holding a
core each. The first table is a throwaway patch of `gpu/vulkan`, `draw`
and `renderers/gpu`, about 150 lines, offscreen, a producer thread at 60
Hz, 300 frames, run twice. The rest is from throwaway C programs. None
is committed.

**1. Whose memory.** Median ms a frame on the thread that submits:

| | RTX, 1920×1080 | RTX, 3840×2160 | UHD, 1920×1080 | UHD, 3840×2160 |
|---|---|---|---|---|
| `copyNewestPixels` today | 0.75 | 3.7 | 1.17 | 5.2 |
| the same, the frame painted in upload memory | 0.011 | 0.012 | 0.031 | 0.05 |
| all of `zuiSubmit` today | 0.8 | 3.75 | 1.29 | 5.3 |
| all of `zuiSubmit`, painted in upload memory | 0.04 | 0.04 | 0.15 | 0.2 |

- *A, zui's memory, copied when drawn (today).* Right on every backend.
  Costs what the first row says, on the thread that can least spare it.
- *B, zui's memory, which the GPU reads itself.* A slot is host-visible,
  coherent and **cached** memory. It must be cached: a painter that
  blends reads its own pixels, and took 26.6 ms a 1920×1080 frame in
  write-combined memory against 0.66. The painter was no slower than in
  ordinary memory, except on the UHD at 3840×2160, by 11%. A slot is
  free when the GPU's fence has passed its frame: released once the copy
  was only recorded, up to 147 of 300 frames tore; by the fence, none of
  1,800. OpenGL 3.3 and WebGL 2 have no such memory, so there zui goes
  on copying.
- *C, the program's memory, copied during a call.* The program's array
  is its own again when the call returns, so nothing can be freed too
  early. The copy runs on the program's thread. It takes the program's
  strides, and only the rectangles it says changed.
- *D, the program's memory, borrowed until a signal.* Through
  `VK_EXT_external_memory_host` it costs the submitting thread the same
  0.014 ms as B. Importing 8 MiB costs 0.47 ms on NVIDIA, wants whole
  pages, and refuses read-only memory there. Direct3D 12's equal makes
  "a special-purpose diagnostic heap". A program that frees its array
  early makes the GPU read freed memory.

Rules out (B): a producer that expects its frame's old contents where a
backend copies, unless a frame says how old it is. Rules out (C):
nothing. Rules out (D): safety.

**2. How long it lives.** Making a ring of 4 in one piece, ms:

| | RTX, 1920×1080 | RTX, 3840×2160 | UHD, 1920×1080 | UHD, 3840×2160 |
|---|---|---|---|---|
| reserving and mapping it, and 4 textures | 2.7 | 9.6 | 2.8 | 11 |
| the first write to every page | 1.7 | 7.4 | 6.7 | 28 |

Another thread's `vkQueueSubmit` is held up meanwhile: its slowest 1%
took 13 ms while 133 MB were reserved at once, and 0.3 to 0.6 ms with
pieces of 8 MB. So a ring is reserved a slot at a time, before its
picture is needed.

At rest, the pool of 32 MiB is untouched pages in release builds and
resident in safe ones (69 MB against 36). What every program pays for is
staging: three times `staging_bytes`, resident on NVIDIA. Halving the 16
MiB default freed 24 MiB; the largest frame of a default scene needs 6.8
MB of it.

*The rule.* A stream's memory is taken when it is made, all of it, or
the call fails. It is freed by the submitting thread at the start of a
frame, once the stream has ended, no slot is lent, and the GPU has
passed the last frame that read it. One word for each ring holds how
many slots are lent and whether it has ended, so `acquire` and the end
cannot miss each other. Ending a stream, and returning the last slot of
one that has ended, ask for frames until its memory is gone, so an idle
UI frees it too. A handle carries its stream's id and gets null once
that has ended. Modelled on `zui.StreamRing` and stressed: 60,000
frames, 2,791 streams made and ended at random and 1,778 lost devices,
the memory unmapped each time: no tear, no leak, no use after free, and
nothing from ThreadSanitizer. Four wrong versions of it were caught. The
model's UI never idles, so that part is untried.

**3. What else a producer gets.** From the measurements of 2026-12-23,
which this file held:

- *The UI's state* goes through `zui_async.Latest` in the other
  direction, which works today: a placement reaches its producer through
  one (`draw/src/producer_link.zig:23`).
- *Threads* are the program's. A fan-out of 20 tasks on `Io.Group` costs
  25 to 41 µs, a parked pool 13 to 18, spawning 20 threads 2.3 ms.
  Claiming bands of rows matters more than either: it brought the
  slowest 5% of 10 ms of work from 1.1 to 6.5 ms down to 0.8. A pool of
  zui's would run the application's code on zui's threads, which §14.1
  and §15.1 forbid, and helpers borrowed from the program's `Io` count
  against its limit, so the program's own tasks run in line.
- *Time* is one field, the instant the frame is expected on screen.
- *A waker,* the one thing missing from the list: called when a hidden
  stream is shown, its size changes, or a refused `acquire` would
  succeed.

**4. Layouts.** The shader converts planes to color at the price of a
texture: 3840×2160 in 4:2:0 took 0.17 ms on the RTX either way, and is
12.4 MB a frame against 33. Half floats double the memory and move 5 ms
of encoding a frame to zui, and no producer needs them yet.

**What was chosen.**

1. C and B together, over one ring: `write` for a program that has its
   pixels, `acquire` and `finish` for one that paints. Not D. B ships
   only if `bench-compare` confirms its gain.
2. The stream's memory lives as long as the stream, by the rule above.
   `copied_texels`, and the CPU renderer's `texels`, go, and
   `staging_bytes` falls to 8 MiB for the scene's uploads alone: where
   zui copies a stream's pixels, the staging that takes is the stream's
   too.
3. The frame's time and a waker. No kit, and no threads.
4. Planes and the common video layouts, 8 bits a channel. No half
   floats.
5. Only the newest picture is shown, as today. A producer that needs
   every picture shown in order is no picture stream.
6. No public type for "a block of memory handed over" yet. A material
   that reads an application's data would be its second reader, and can
   share the ring and its rule then.

```zig
// StreamOptions
pixels: PixelLayout = .rgba8, // or .bgra8, .planar_rgb8, .nv12, .i420
producer_waker: ?sources.Waker = null,

// StreamPlacement
shown_at: Instant,

// StreamFrame.pixels
/// How many pictures ago the slot was painted, 0 for unknown contents.
age: u8,

// StreamProducer
/// False when every slot is held; nothing was taken.
pub fn write(self: StreamProducer, picture: Picture) bool
pub fn ended(self: StreamProducer) bool

pub const Picture = struct {
    size: [2]u32,
    planes: []const Plane,
    /// None named: all of it.
    changed: []const PixelRect = &.{},
};
pub const Plane = struct { bytes: []const u8, stride: u32 };
```

```zig
fn simulate(field: *Field, io: std.Io, picture: zui.StreamProducer) void {
    defer picture.close();
    while (!picture.ended()) {
        field.step(io);
        _ = picture.write(.{ .size = field.size, .planes = &.{
            .{ .bytes = field.red, .stride = field.size[0] },
            .{ .bytes = field.green, .stride = field.size[0] },
            .{ .bytes = field.blue, .stride = field.size[0] },
        } });
    }
}
```

**The case against it.** Few programs show pictures from the processor,
and few of those at 3840×2160. Lending upload memory gives each backend
a new call and a rule for lost devices, and makes backends differ in
speed. So the memory's lifetime and `write` stand alone as the first
slices, with no new demand on a backend, and lending ships only if
`bench-compare` shows its gain on Vulkan and on Direct3D 12.

**What it changes elsewhere,** each with the slice that builds it: the
planned marks in SPEC.md §1, §16.8 and §16.9; the example in
`core/src/streams.zig`; `renderers/gpu/README.md` and the live-data
guide in `plugins/zui/guides/`, which name `copied_texels`.
`19-present:05-damage` takes `changed` as it is here,
`19-present:04-loss-and-resize` ends a ring and makes it again under its
id by the rule above, and `28-embed:03-across-processes` keeps the rule.

**Plan.** A slice each:

1. `shown_at`, `producer_waker` and `ended`; the example no longer
   spins.
2. A stream's memory lives as long as the stream, its staging with it;
   `copied_texels` goes and `staging_bytes` is lowered. An idle UI frees
   an ended stream's memory too, which the model left untried.
3. `write`, with strides, `changed` and `age`.
4. Lent upload memory on Vulkan and Direct3D 12, the edges clamped in
   the shader; dropped if `bench-compare` does not show the gain.
5. `.planar_rgb8`, `.nv12` and `.i420`, in every renderer.
6. Uploads on a queue for copies, where a device has one: a 3840×2160
   upload beside a frame then costs it 0.2 ms on the RTX instead of 2.7.
   It needs two textures a stream.

**Done when.**

- [x] open decision 8 is settled by the owner and recorded under *Made*
- [ ] SPEC.md says what was built, with no mark of planned left
- [ ] a program that makes no stream reserves nothing for one, pinned by
  a test
- [ ] two 1920×1080 streams and one 3840×2160 stream are shown at once
  with no option raised
- [ ] a stream ended while its producer paints, a handle kept past its
  stream and a device lost with a slot lent each pass a test under
  ThreadSanitizer, and memory is back to where it began
- [ ] `write` draws the same pixels as `acquire` and `finish` in every
  renderer's conformance suite, whole and by changed rectangles
- [ ] `bench-compare` shows the submitting thread's gain on Vulkan and
  on Direct3D 12, or slice 4 is not shipped
- [ ] a hidden stream's producer uses no processor time

**Waits for** nothing. Slice 4 on Direct3D 12 needs a Windows machine.

**Spec.** §1, §16.8, §16.9, §19.1.

**Status.** Not started; the choice is made. Next is slice 1.
