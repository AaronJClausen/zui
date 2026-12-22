const direct3d12 = @import("direct3d12.zig");

pub const Direct3D12 = direct3d12.Direct3D12;
pub const PictureProducer = @import("picture_producer.zig").PictureProducer;
pub const ProgramDevice = @import("program_device.zig").ProgramDevice;
pub const forced_adapter_variable = direct3d12.forced_adapter_variable;

test {
    _ = @import("d3d12.zig");
    _ = @import("tests.zig");
}
