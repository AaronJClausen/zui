/// A zone a tracer sees; `begin_frame` and `end_frame` enclose the steps of
/// their call.
pub const TraceZone = enum {
    begin_frame,
    wait_for_frame,
    evict_state,
    apply_events,
    /// Only for a `Context` whose `Sources` has a field.
    swap_sources,
    /// Only while a relay listener is attached.
    relay,

    end_frame,
    measure_text,
    fit_widths,
    distribute_widths,
    wrap_text,
    fit_heights,
    distribute_heights,
    position,
    emit,
    sort_layers,
};

/// Zones through `Tracer`; when it is `void`, a `Zone` is zero-sized and generates no code.
///
/// ```zig
/// const zone = Tracing(Tracer).begin(.fit_widths);
/// defer zone.end();
/// ```
pub fn Tracing(comptime Tracer: type) type {
    return struct {
        pub const enabled = Tracer != void;
        pub const Span = if (enabled) @TypeOf(Tracer.zuiBegin(TraceZone.begin_frame)) else void;

        pub const Zone = struct {
            span: Span,

            pub inline fn end(self: Zone) void {
                if (enabled) Tracer.zuiEnd(self.span);
            }
        };

        pub inline fn begin(comptime zone: TraceZone) Zone {
            return .{ .span = if (enabled) Tracer.zuiBegin(zone) else {} };
        }
    };
}
