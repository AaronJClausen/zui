//! The drawing stage: a frame's commands built into primitives, in paint
//! order and cut into batches, with the clip, transform and texture tables
//! they index, for every output that draws pixels.
//!
//! ```zig
//! const zui_draw = @import("zui_draw");
//! var builder: zui_draw.SceneBuilder(Ui.RenderCommand) = try .init(gpa, .{});
//! builder.build(frame.commands(), frame.params, &text, .{});
//! const scene = builder.scene();
//! for (scene.batches) |batch| execute(scene, batch);
//! ```

const primitives = @import("primitives.zig");
const scene = @import("scene.zig");
const scene_builder = @import("scene_builder.zig");
const diagnostics = @import("diagnostics.zig");

pub const Kind = primitives.Kind;
pub const Fill = primitives.Fill;
pub const Header = primitives.Header;
pub const End = primitives.End;
pub const SegmentHeader = primitives.SegmentHeader;
pub const FillHeader = primitives.FillHeader;
pub const FillEdge = primitives.FillEdge;
pub const Clip = primitives.Clip;
pub const AffineMap = primitives.AffineMap;
pub const Transform = primitives.Transform;
pub const Primitives = primitives.Primitives;

pub const Scene = scene.Scene;
pub const Batch = scene.Batch;
pub const Boundary = scene.Boundary;
pub const CustomCommand = scene.CustomCommand;
pub const Texture = scene.Texture;
pub const GlyphAtlas = scene.GlyphAtlas;
pub const PixelBox = scene.PixelBox;
pub const max_texture_slots = scene.max_texture_slots;
pub const paintedArea = scene.paintedArea;
pub const touchedPixelsOf = scene.touchedPixelsOf;
pub const deviceBoundingBox = scene.deviceBoundingBox;

pub const SceneBuilder = scene_builder.SceneBuilder;
pub const SceneMemory = @import("scene_memory.zig").SceneMemory;
pub const SceneMemoryOf = @import("scene_memory.zig").SceneMemoryOf;
pub const BlurTaps = @import("blur_taps.zig").BlurTaps;
pub const Device = scene_builder.Device;
pub const Capacities = scene_builder.Capacities;
pub const coordinate_limit = scene_builder.coordinate_limit;
pub const radius_limit = scene_builder.radius_limit;
pub const target_side_limit = scene_builder.target_side_limit;
pub const chamfer_inset = scene_builder.chamfer_inset;

pub const Capacity = diagnostics.Capacity;
pub const Lowering = diagnostics.Lowering;
pub const Diagnostics = diagnostics.Diagnostics;
pub const DrawnStream = diagnostics.DrawnStream;
pub const DrawnStreams = diagnostics.DrawnStreams;

pub const PixelStreams = @import("pixel_streams.zig").PixelStreams;
pub const ProducerLink = @import("producer_link.zig").ProducerLink;
pub const StreamCapacities = @import("pixel_streams.zig").StreamCapacities;

/// The CPU reference: a scene's primitives executed into pixels that are
/// the same on every machine and in every optimize mode.
pub const reference = @import("reference.zig");
pub const CpuRenderer = @import("cpu_renderer.zig").CpuRenderer;
pub const CpuRendererOf = @import("cpu_renderer.zig").CpuRendererOf;
pub const ConformanceReference = @import("conformance_reference.zig").ConformanceReference;
pub const ConformanceReferenceOf = @import("conformance_reference.zig").ConformanceReferenceOf;
pub const png = @import("png.zig");

/// What a test of a scene, or of an executor of one, checks it with.
pub const testing = @import("testing.zig");

test {
    _ = primitives;
    _ = scene;
    _ = scene_builder;
    _ = diagnostics;
    _ = reference;
    _ = png;
    _ = @import("blur_taps.zig");
    _ = @import("tests.zig");
    _ = @import("reference_tests.zig");
    _ = @import("path_tests.zig");
    _ = @import("stream_tests.zig");
}
