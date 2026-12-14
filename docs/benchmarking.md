# Benchmarking and profiling

How to profile an application, and how to get numbers worth trusting out
of `bench`, `counts` and `bench-compare`, whose flags
[development.md](development.md#the-roots-steps) lists.

## Profiling

How to see where an application's frames go, and why it wakes when it
should sleep. Every frame passes through one tracer,
`Config.features.Tracer`, which zui calls at the start and end of each
step of `beginFrame` and `endFrame`. Tracy is one tracer, `zui_debug`'s
inspector times zones with another, and an application can write its
own.

### Tracing into Tracy

Take the option from your own build and pass it to the zui dependency,
leaving it `null` when it was not given, and give the same option to
every other zui package you depend on, such as a renderer or a host, so
that they all build one `zui` module:

```zig
// build.zig
const tracy = b.option(bool, "zui-tracy", "Trace zui's zones into Tracy");
const zui = b.dependency("zui", .{ .target = target, .optimize = optimize, .@"zui-tracy" = tracy });
exe.root_module.addImport("zui", zui.module("zui"));
exe.root_module.addImport("zui_tracy", zui.module("zui_tracy"));
const zui_gpu_renderer = zui.builder.dependency("zui_gpu_renderer", .{ .target = target, .optimize = optimize, .@"zui-tracy" = tracy });
```

Name `zui_tracy.Tracer` in the `Config`, and mark each frame once it is
presented:

```zig
const zui_tracy = @import("zui_tracy");

const Ui = zui.Context(.{ .Text = Fonts, .features = .{ .Tracer = zui_tracy.Tracer } });

while (host.zuiPoll(.main, &builder)) {
    ui.beginFrame(&builder.record());
    declare(&ui);
    const frame = ui.endFrame();
    try renderer.zuiSubmit(host.zuiSurface(.main), frame);
    ui.release(frame);
    zui_tracy.frameMark();
    host.zuiWait(ui.nextFrame());
}
```

An application run by `zui_app` calls `zui_tracy.frameMark()` from its
`zuiLoader`, which runs after each frame. Built without
`-Dzui-tracy=true`, `zui_tracy.Tracer` is `void` and `frameMark` does
nothing, so the same code traces nothing and Tracy is never fetched.

Build with `zig build -Dzui-tracy=true`. On a Linux whose own C runtime
Zig's linker cannot read
(`fatal linker error: unhandled relocation type R_X86_64_PC64`), add
`-Dtarget=x86_64-linux-gnu`, which links against the glibc Zig ships.
Then run the application and connect Tracy's profiler. Its version must
match the client zui links, which is Tracy 0.14.1.

Without the profiler's window, Tracy's command-line tools record and
read a trace. Run the application with `TRACY_NO_EXIT=1`, so that it
waits at exit until the capture has everything, and in another shell:

```sh
TRACY_NO_EXIT=1 ./zig-out/bin/app &
tracy-capture -o app.tracy        # -s 10 stops after 10 seconds
tracy-csvexport app.tracy         # each zone's count, total, mean, minimum and maximum
```

`zig build tour -Dzui-tracy=true`, run from `hosts/native/`, is the tour
traced this way.

`zui.TraceZone` lists the zones, and `begin_frame` and `end_frame`
enclose the rest. `wait_for_frame` is long when the renderer still holds
every frame in flight, and `sort_layers` appears only when a frame needs
sorting.

The application's own declaration is no zone: in Tracy it is the gap
between `begin_frame` and `end_frame`. A frame that is slow in
`measure_text` is measuring new text, one slow in `wait_for_frame` is
waiting on the renderer, and one whose gap is wide is slow in the
application.

### The application's own zones

The tracer contract carries only `zui.TraceZone`, and `zui_tracy` has no
zone of the application's. With `-Dzui-tracy=true`, though, Tracy's
client is linked into the program, so the application can call Tracy's C
API itself. Gate it on `zui_tracy.enabled`, and a build without Tracy
neither references nor links it:

```zig
const AppZone = struct {
    const SourceLocation = extern struct { name: ?[*:0]const u8, function: [*:0]const u8, file: [*:0]const u8, line: u32, color: u32 };
    const Context = extern struct { id: u32, active: i32 };
    extern fn ___tracy_emit_zone_begin(location: *const SourceLocation, active: i32) Context;
    extern fn ___tracy_emit_zone_end(context: Context) void;

    context: if (zui_tracy.enabled) Context else void,

    /// Tracy identifies a zone by the address of its location, so each
    /// call site keeps one static location.
    fn begin(comptime name: [:0]const u8, comptime site: std.builtin.SourceLocation) AppZone {
        if (!zui_tracy.enabled) return .{ .context = {} };
        const Static = struct {
            const location: SourceLocation = .{ .name = name, .function = site.fn_name, .file = site.file, .line = site.line, .color = 0 };
        };
        return .{ .context = ___tracy_emit_zone_begin(&Static.location, 1) };
    }

    fn end(zone: AppZone) void {
        if (zui_tracy.enabled) ___tracy_emit_zone_end(zone.context);
    }
};

fn declareInbox(ui: *Ui, inbox: *const Inbox) void {
    const zone = AppZone.begin("declare inbox", @src());
    defer zone.end();
    // ...
}
```

The two structs are Tracy's `___tracy_source_location_data` and
`TracyCZoneCtx` as zui builds Tracy, without `TRACY_ON_DEMAND`.

### A tracer of your own

A tracer is a struct with two plain functions. `zuiBegin` takes the zone
at comptime and returns a span of any type; `zuiEnd` takes exactly that
span. There is no tracer value: both are called on the thread running
the frame, zones nest, and whatever the tracer keeps lives in its
container's variables. With `Tracer = void`, the default, no tracing
code is analyzed at all.

This one logs each frame that takes longer than its budget, from the
start of `beginFrame` to the end of `endFrame`, declaration included:

```zig
const SlowFrameLog = struct {
    /// Set before the first frame; until then nothing is timed.
    pub var clock: ?std.Io = null;
    pub var budget_nanoseconds: u64 = 4 * std.time.ns_per_ms;
    threadlocal var frame_started_at: ?std.Io.Timestamp = null;

    pub fn zuiBegin(comptime zone: zui.TraceZone) zui.TraceZone {
        if (zone == .begin_frame) {
            if (clock) |io| frame_started_at = std.Io.Timestamp.now(io, .awake);
        }
        return zone;
    }

    pub fn zuiEnd(zone: zui.TraceZone) void {
        if (zone != .end_frame) return;
        const io = clock orelse return;
        const started_at = frame_started_at orelse return;
        const elapsed: u64 = @intCast(started_at.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
        if (elapsed > budget_nanoseconds) {
            std.log.warn("slow frame: {d:.2} ms", .{@as(f64, @floatFromInt(elapsed)) / std.time.ns_per_ms});
        }
    }
};

const Ui = zui.Context(.{ .Text = Fonts, .features = .{ .Tracer = SlowFrameLog } });

// before the first frame:
SlowFrameLog.clock = io;
```

### The inspector and its zone timer

`zui_debug.Inspector(Ui)` is a panel the application declares over its
own UI. Its context needs a `Config.Text`, which draws the panel.

Zone times come from `zui_debug.ZoneTimer(Inner)`, a tracer that times
each zone and passes it on to `Inner`: `zui_tracy.Tracer` to trace into
Tracy as well, a tracer of your own, or `void`. Without it, the panel
says the frame is untimed.

```zig
const zui_debug = @import("zui_debug");

const Timer = zui_debug.ZoneTimer(zui_tracy.Tracer);
const Ui = zui.Context(.{ .Text = Fonts, .features = .{ .Tracer = Timer } });
const Inspector = zui_debug.Inspector(Ui);

Timer.useClock(io); // before the first frame; nothing is timed without it

// The inspector holds a row per element the context can hold, so it
// lives with the application's state, not on the stack.
const inspector = try gpa.create(Inspector);
inspector.* = .{};

ui.beginFrame(&builder.record());
declare(&ui);
if (ui.chordPressed(.{ .key = .f12 })) {
    inspector_open = !inspector_open;
    ui.requestFrame(); // the panel shows a frame it observed in the frame after
}
if (inspector_open) inspector.declare(&ui); // last, so it floats over the rest
const frame = ui.endFrame();
if (inspector_open) inspector.observe(frame, if (ui.primaryPointer()) |pointer| pointer.position else null);
```

Under `zui_app`, `observe` goes in the application's `zuiObserve` hook,
and `Timer.frameTimes()` gives the same times to code of your own after
each `endFrame`. The panel shows each zone's time in the last frame, and
its mean and peak over the last 60 frames.

The tour does this: `zig build tour -- --zui-debug`, from
`hosts/native/`, opens the panel at the start, and F12 toggles it. Build
it with `-Dzui-tracy=true` and its zone timer passes every zone on to
Tracy too.

### Why an application does not idle, or a frame is slow

Each frame returns `Diagnostics` and leaves a `NextFrame`. A frame past
a limit keeps what fit and says so in `frame.diagnostics`, and
`ui.nextFrame()` (`ui.nextFrame(&sources)` with sources) says when the
next frame is due: `.immediately`, `.at` an instant, or `.on_event`,
when the loop sleeps until input. An application that never reaches
`.on_event` while nothing changes never idles.

```zig
fn reportFrame(ui: *const Ui, frame: *const Ui.Frame) void {
    const diagnostics = frame.diagnostics;
    if (!diagnostics.ok()) {
        var exceeded = diagnostics.exceeded.iterator();
        while (exceeded.next()) |limit| {
            std.log.warn("limits.{t}: the frame needed {d}", .{ limit, diagnostics.needed.get(limit) });
        }
        if (diagnostics.duplicate_ids != 0) std.log.warn("{d} duplicate ids", .{diagnostics.duplicate_ids});
    }
    switch (ui.nextFrame()) {
        .next_display_frame => std.log.info("a frame was requested, so the loop waits only for the display", .{}),
        .immediately => std.log.info("a source holds something not yet taken, so the loop does not sleep", .{}),
        .at => |deadline| std.log.info("next frame in {d:.3} s", .{deadline.secondsSince(ui.now())}),
        .on_event => {},
    }
}
```

`.next_display_frame` comes from a `ui.requestFrame()` in the frame just
declared, such as an animation that asks for every frame; a host without
a frame clock treats it as `.immediately`. `.immediately` comes from a
source holding something not yet taken, such as a producer that
publishes faster than it needs to. `.at` comes from the earliest
`ui.requestFrameAt`, such as a caret's blink. `zui_app` logs each limit
exceeded, the first time it happens in a run, through `Options.notify`.

To measure the tour's idle CPU time, run
`zig build tour -- --measure-idle` in `hosts/native/`.

## What a zone of `zui_profile` costs

`zig build profile-zone-cost` prints what one zone costs, its begin and
end recorded, with and without counters. Put the machine in benchmarking
mode first ([Quieting the machine](#quieting-the-machine)): SPEC.md
§20.2 holds a zone without counters under 20 ns, and a zone with
counters has no budget.

```sh
cat /sys/devices/system/cpu/intel_pstate/no_turbo            # 1: Turbo Boost is off
cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor | sort -u   # performance
zig build profile-zone-cost
```

## Measuring a change

A profile shows where time goes; whether a change made a frame faster
needs a measurement that the machine's noise cannot fake:

- pin the process to one core (`taskset -c 2` on Linux,
  `start /affinity 4` on Windows) and keep other work off it;
- fix the CPU frequency, as
  [Quieting the machine](#quieting-the-machine) describes;
- run the two builds alternately, A, B, A, B, many times, never all of
  one and then all of the other, and compare the medians of the same
  measure, such as `ZoneTimer`'s frame times over the same input;
- compare the zones, not only the whole frame, to see where a change
  lands.

For zui itself, `zig build bench-compare -- <base>` and
`zig build counts` do this; their flags are in
[development.md](development.md#the-roots-steps). One policy,
`core/bench/callgrind_counts.zig`, counts for core and draw alike: four
warm-up frames, ten counted, a fixed cache geometry, and a `--compare`
that fails when instructions grow more than 2%. The simulated misses are
printed but never fail it. Each package gives only its scenarios, their
phases and how one is run.

The drawing stage is measured from its own package, since the core never
names it: from `draw/`, `zig build bench` times only the scene builder's
phase of the core's box tree and warm text wall, each frame declared and
laid out first and untimed, and prints each one's primitives, batches,
fastest, median and 95th-percentile build, taken from the same
statistics as the core's, and the SPEC.md §20.2 budget it is held to
(`-- --check-targets` fails on a miss, `-- --core <n>` pins it,
`-- --json <path>` saves the fastest times); `zig build counts` counts
the same phase's instructions per frame under Callgrind, with
`-- --json` and `-- --compare` as core's. The box tree is drawn in a
viewport tall enough to hold it, and the text wall at a scale of 0.25 in
one 65,536 units tall, so every text is on the target.

`zig build bench-reference`, from `draw/`, times the CPU reference
drawing every screen of the tour it is offered at the tour's window of
1440 × 900 and a scale of 1: `CpuRenderer.zuiSubmit`, which builds the
frame's scene, clears the target and executes every primitive, each
screen declared and laid out first and untimed. It prints each screen's
primitives and its fastest and median of five frames (`-- --frames <n>`
sets how many), and fails on any allocation after `init`. The reference
is written for exactness, not speed, and has no budget.

`zig build bench-vector`, from `draw/`, builds the six scenes of lines,
curves, shapes and trails the vector research measured
(`VECTOR-RESEARCH-2026-12-02-ed96987.md`): a chart of 16 series of 2,000
points, 200 sparklines, 500 node-graph edges, 300 icons, a trail of
1,000 points and 100 shapes between elements, declared as the views draw
lines today, in boxes. At scales of 1, 1.25, 1.5 and 2 it prints each
scene's points, commands, primitives and their bytes, its fastest and
median build of 50 (`-- --frames <n>` sets how many), the CPU reference
drawing it, and the builder's memory fixed at `init`. Then it declares
each scene as paths, built by `buildWithPaths` with its clip and
transform lookups and its bands, and prints its commands, primitives,
segments, bands, edges and batches, its build, the reference drawing it
and the builder's memory, and at a scale of 1 whether its median build
and one batch meet SPEC.md §20.2's budget, which the summary counts.
`-- --scene <kind>` (`chart`, `sparklines`, `node_graph`, `icons`,
`trail` or `connectors`) builds that scene alone. `-- --builds-only`
builds the paths alone at a scale of 1, without the boxes or the
reference, for a profiler: under Callgrind, each scene's path builds are
the inclusive count of `buildWithPaths` over 3 + `--frames` builds,

```sh
valgrind --tool=callgrind <zui-draw-vector-bench> --builds-only --scene chart --frames 5
```

It fails on any allocation after `init` and on anything a frame or a
scene leaves out; a budget missed is printed, not failed, until the
budgets hold.

## What a build spends its time on

`tools/time_report.py` prints where one compilation spends its time, by
declaration and file; `python3 tools/time_report.py --help` shows how to
run it.

## Quieting the machine

A CPU that boosts its clock with its temperature times the same code
differently from one minute to the next. `bench-compare` records the
machine's state before every run, shows it in its report, warns when it
changed during the comparison, and with `--require-quiet` refuses to run
while turbo is on or the Linux governor is not `performance`.

On Windows, from an administrator prompt:

```bat
powercfg /setactive SCHEME_MIN
powercfg /setacvalueindex scheme_current sub_processor PERFBOOSTMODE 0
powercfg /setacvalueindex scheme_current sub_processor PROCTHROTTLEMAX 100
powercfg /setactive scheme_current
```

`SCHEME_MIN` is the High Performance plan, boost mode 0 turns Turbo
Boost off, and a maximum processor state of 100% lets the clock reach
its base frequency. `zui-profile setup` makes this change.

On Linux:

```sh
sudo cpupower frequency-set -g performance
echo 1 | sudo tee /sys/devices/system/cpu/intel_pstate/no_turbo   # AMD: echo 0 > .../cpufreq/boost
# keep other work off the measuring core: isolcpus=3 on the kernel command line, or
sudo cset shield --cpu 3 --kthread on
# take its hyperthread sibling offline (thread_siblings_list names it)
cat /sys/devices/system/cpu/cpu3/topology/thread_siblings_list
echo 0 | sudo tee /sys/devices/system/cpu/cpu13/online
# run without address randomization
setarch -R zig build bench-compare -- main --core 3 --require-quiet
```

Then run `zig build bench-compare -- --calibrate` once, so comparisons
on this setup are judged against its own noise.

### With `zui-profile setup`

`zui-profile setup`, built from
[`profile/`](../profile/README.md#setup), makes the first changes above
for you; `zui-profile restore` puts every value back:

```sh
cd profile && zig build
./zig-out/bin/zui-profile setup     # Turbo Boost off, performance on every core
setarch -R zig build bench-compare -- main --core 3 --require-quiet
./zig-out/bin/zui-profile restore   # as it was
```

It does not shield a core, take a sibling offline or turn address
randomization off; those stay the commands above.

## Comparing machines

Times from two machines are never compared directly, but what each
scenario costs relative to the others can be. On each machine, keep a
run in one shared directory:

```sh
zig build bench -- --core 3 --results-dir ~/zui-results            # also --counters on Linux
zig build bench-install -Dtarget=aarch64-linux                      # or build for another machine,
./zui-bench --core 3 --results-dir results --commit 45f48f4         # copy zig-out/bin/zui-bench there, run it, copy results/ back
zig build bench-report -- ~/zui-results
```

Hardware counters need Linux on bare metal; where they cannot be read,
`bench` records the time and the clock speed alone.
