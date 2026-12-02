//! zui's own profiler: zones from zui and from the application, recorded
//! into rings made at `init` and written to a raw trace that `zui-profile`
//! reads after the run.
//!
//! ```zig
//! const Ui = zui.Context(.{ .Text = Fonts, .features = .{ .Tracer = zui_profile.Tracer } });
//!
//! pub fn main(init: std.process.Init) !void {
//!     try zui_profile.init(init.gpa, init.io, .{ .path = "harbor.trace" }, .{ .name = "harbor" });
//!     defer zui_profile.deinit();
//!     try run(init.gpa, init.io);
//! }
//!
//! fn decodeThumbnail(bytes: []const u8, into: *Image) !void {
//!     const zone = zui_profile.zone(@src());
//!     defer zone.end();
//!     try png.decode(bytes, into);
//! }
//! ```
//!
//! Build with `-Dzui-profile=true` (or `.@"zui-profile" = true` on the zui
//! dependency) to collect. Without it, `Tracer` is `void` and every call
//! compiles to nothing, while every check still runs.

const std = @import("std");
const build_options = @import("zui_profile_options");
const collector = @import("collector.zig");
const configuration = @import("config.zig");
const perf_events = @import("perf_events.zig");

/// The trace's format, which `zui-profile` reads with the same definitions.
pub const format = @import("trace_format.zig");

pub const enabled = build_options.enabled;

/// The collector whether or not `-Dzui-profile` is given; the rest of this
/// module is `Collector(enabled)`.
pub const Collector = collector.Collector;
/// The ids of the zone table's parts.
pub const zone_ids = collector.zone_ids;
pub const CollectorZone = collector.CollectorZone;

pub const Config = configuration.Config;
pub const Sampling = configuration.Sampling;
pub const Output = configuration.Output;
pub const InitError = configuration.InitError;
pub const Counter = configuration.Counter;
pub const default_counters = configuration.default_counters;
pub const suggested_counters = configuration.suggested_counters;

const active = Collector(enabled);

/// For `Config.features.Tracer`: records the core's zones when enabled;
/// `void` when not.
pub const Tracer = active.Tracer;
/// A tracer that records the core's zones and passes them on to `Inner`,
/// such as `zui_tracy.Tracer`; `Inner` itself when not enabled.
///
/// ```zig
/// const Tracer = zui_profile.TracerOver(zui_tracy.Tracer);
/// ```
pub const TracerOver = active.TracerOver;
/// A zone `zone` began; `end` ends it. Zero-sized when not enabled.
pub const Zone = active.Zone;
/// Begins a zone named by its call site: `zone(@src())`.
pub const zone = active.zone;
/// Records an instant: `mark("opened settings")`.
pub const mark = active.mark;
/// Labels a range of memory: `region("thumbnail cache", cache.bytes())`.
pub const region = active.region;
/// The host's wait begun by `waitForEvents`. Zero-sized when not enabled.
pub const EventWait = active.EventWait;
/// Records the host's wait for events, which no `Io` sees, so the
/// analyzer leaves it out of the frame's work; `zui_app` calls it around
/// `zuiWait`.
pub const waitForEvents = active.waitForEvents;
/// Keeps each limit's high-water mark: `observe(Ui, &frame.diagnostics)`.
pub const observe = active.observe;
/// Starts the run, one per process.
pub const init = active.init;
/// Ends the run and writes the trace's closing sections.
pub const deinit = active.deinit;
/// Copies the rings to the trace on the calling thread, between frames,
/// for an `Io` that runs no work concurrently.
pub const flush = active.flush;
/// What the calling thread's frame spent in each of the core's zones, in
/// nanoseconds.
pub const frameTimes = active.frameTimes;
/// An `Io` that records `inner`'s operations, tasks and waits, to pass
/// where the application passed `inner`; `inner` itself when not enabled.
///
/// ```zig
/// const io = zui_profile.Io(init.io);
/// var manifest = try io.concurrent(loadManifest, .{ io, dir });
/// const bytes = try manifest.await(io); // a wait, with its call stack
/// ```
pub const Io = active.Io;
/// What one of this run's zones costs, as `init` measured it, without
/// counters and with them.
pub const ownCost = active.ownCost;
/// Makes every event `perf_event_open` would open fail, or the counters
/// be read by a system call in place of `rdpmc`, from the next `init`:
/// for the collector's tests and the measure of its cost.
pub const testing_hooks: *perf_events.Hooks = &perf_events.hooks;

test {
    _ = @import("tests.zig");
    _ = @import("io_tests.zig");
    _ = @import("counters_tests.zig");
}
