const port = @import("port.zig");

var spring_tides: port.Port(.{}) = undefined;

/// Exported so `zig build check` compiles the model for wasm32-freestanding.
export fn portChecksumAfter(ticks: u32) u64 {
    spring_tides.init(&port.scenarios.spring_tides);
    for (0..ticks) |_| spring_tides.step();
    return spring_tides.checksum();
}
