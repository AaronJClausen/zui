const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const scenes = @import("zui_bench_scenes");

pub const Scenarios = .{ BoxTree, TextWall };

pub const BoxTree = struct {
    pub const Scene = scenes.BoxTree;
    pub const name = "4096 boxes, depth 8";
    pub const target_ns: u64 = 25 * std.time.ns_per_us;
    /// Tall enough to hold the whole tree.
    pub const viewport: [2]f32 = .{ 1600, 16384 };
    pub const scale: f32 = 1;
};

pub const TextWall = struct {
    pub const Scene = scenes.TextWall;
    pub const name = "1000 texts, warm caches";
    pub const target_ns: u64 = 150 * std.time.ns_per_us;
    pub const viewport: [2]f32 = .{ 1600, @as(f32, zui_draw.target_side_limit) / scale };
    pub const scale: f32 = 0.25;
};

/// The glyphs every scenario's text is drawn in: one box per glyph, as a
/// warm atlas finds them.
pub const fonts: zui_glyphs.testing.BoxFonts = .{};

/// It keeps a pointer into itself: initialize it in place.
pub fn Frames(comptime Scenario: type) type {
    return struct {
        const Self = @This();
        pub const Ui = zui.Context(.{ .limits = Scenario.Scene.limits, .Text = scenes.GlyphTableText });
        pub const Builder = zui_draw.SceneBuilder(Ui.RenderCommand);

        text: scenes.GlyphTableText = .{},
        ui: Ui = undefined,
        builder: Builder = undefined,
        scene: Scenario.Scene = .{},
        frame_index: usize = 0,

        pub fn init(self: *Self, gpa: std.mem.Allocator, io: std.Io) !void {
            self.* = .{};
            self.ui = try .init(gpa, io, &self.text);
            errdefer self.ui.deinit(gpa);
            self.builder = try .init(gpa, .{});
            if (@hasField(Scenario.Scene, "sentences")) _ = self.scene.sentences.get();
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.builder.deinit(gpa);
            self.ui.deinit(gpa);
        }

        /// The caller releases it.
        pub fn nextFrame(self: *Self) *const Ui.Frame {
            const index = self.frame_index;
            self.frame_index += 1;
            self.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = Scenario.viewport, .scale = @splat(Scenario.scale) }, .events = scenes.eventsOf(&self.scene, index) });
            self.scene.declare(&self.ui, index);
            return self.ui.endFrame();
        }

        pub fn build(self: *Self, frame: *const Ui.Frame) void {
            self.builder.build(frame.commands(), frame.textDecorations(), frame.params, &fonts, .{});
        }

        pub fn release(self: *Self, frame: *const Ui.Frame) void {
            self.ui.release(frame);
        }
    };
}

pub fn countKinds(scene: anytype) std.EnumArray(zui_draw.Kind, u32) {
    var counts: std.EnumArray(zui_draw.Kind, u32) = .initFill(0);
    for (scene.primitives) |*primitive| counts.getPtr(primitive.header.kind).* += 1;
    return counts;
}
