const port = @import("port.zig");

var spring_tides: port.Port(.{}) = undefined;

/// The checksum of *Spring tides* after `ticks` steps, so the browser's build
/// of the model can be compared with a native one.
export fn portChecksumAfter(ticks: u32) u64 {
    spring_tides.init(&port.scenarios.spring_tides);
    for (0..ticks) |_| spring_tides.step();
    return spring_tides.checksum();
}
