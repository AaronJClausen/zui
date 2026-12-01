const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const zon = @import("zon.zig");
const catalog_file = @import("catalog.zig");

const stage_size = catalog_file.stage_size;

/// The space between the workbench's tiles, in layout units.
pub const tile_gap: f32 = 12;

/// A tile's line of axes above its image, with its gap.
pub const tile_caption_height: f32 = 22;

/// The outline around each tile's image, on each side.
pub const tile_outline: f32 = 1;

/// How the workbench lays its tiles out: in `columns`, each image
/// `image_size` pixels, its stage drawn at `scale` pixels a unit.
pub const Grid = struct {
    columns: usize,
    scale: f32,
    image_size: [2]u32,

    /// The columns that show `count` stages largest in `area`, in layout
    /// units, and the scale they are drawn at, at most 1.
    pub fn fitting(count: usize, area: [2]f32) Grid {
        var columns_best: usize = 1;
        var scale_best: f32 = 0;
        for (1..count + 1) |columns| {
            const rows = (count + columns - 1) / columns;
            const columns_float: f32 = @floatFromInt(columns);
            const rows_float: f32 = @floatFromInt(rows);
            const across = (area[0] - (columns_float - 1) * tile_gap - columns_float * 2 * tile_outline) / (columns_float * stage_size[0]);
            const down = (area[1] - (rows_float - 1) * tile_gap - rows_float * (tile_caption_height + 2 * tile_outline)) / (rows_float * stage_size[1]);
            const scale = @min(1, @min(across, down));
            if (scale > scale_best) {
                scale_best = scale;
                columns_best = columns;
            }
        }
        const scale = @max(0.1, @floor(scale_best * 100) / 100);
        return .{
            .columns = columns_best,
            .scale = scale,
            .image_size = .{ @intFromFloat(@ceil(stage_size[0] * scale)), @intFromFloat(@ceil(stage_size[1] * scale)) },
        };
    }

    /// The texels of one image.
    pub fn texelsPerImage(grid: Grid) usize {
        return @as(usize, grid.image_size[0]) * grid.image_size[1];
    }
};

/// One component of `Reviewed`, a `Catalog`, under work: each of its
/// permutations examined by `Examined`, an `Examination`, and drawn by
/// zui's CPU reference into an image of its own, at the scale its grid
/// shows it, each time the design changes. Its memory is reserved at
/// `init`.
///
/// ```zig
/// var bench: Bench = try .init(gpa, io, Reviewed.componentNamed("Button").?, &examination.text, .{ 1152, 592 });
/// bench.restyle(&examination, design);
/// const first_image = bench.imageTexels(0);
/// ```
pub fn Workbench(comptime Reviewed: type, comptime Examined: type) type {
    return struct {
        const Self = @This();

        /// The most images a workbench of any of `Reviewed`'s components holds.
        pub const most_images = Reviewed.most_permutations_of_a_component;

        const Builder = zui_draw.SceneBuilder(Examined.Ui.RenderCommand);
        const Scene = @typeInfo(@TypeOf(Builder.scene)).@"fn".return_type.?;

        /// The images drawn at once, each from a scene builder of its own,
        /// while the examination goes on to the next permutation.
        const drawing_lanes = 8;

        component: usize,
        grid: Grid,
        io: std.Io,
        builders: [drawing_lanes]Builder,
        drawing: [drawing_lanes]?std.Io.Future(void) = @splat(null),
        text: *Examined.Text,
        /// Each image's texels, 8 bits a channel in RGBA, premultiplied by
        /// alpha, the top row first.
        texels: [][4]u8,
        /// The design the images show, before the review's fonts are set.
        design: zui.design.Design = undefined,
        /// What kept the last design file read from being a design; the
        /// images show the design before it.
        problem: ?zon.Problem = null,
        /// Each restyle counted, the first at 1.
        generation: u64 = 0,
        /// Frames the scene builder left something out of.
        frames_drawn_incompletely: u32 = 0,

        /// Reserves an image for each permutation of `component`, at the
        /// scale that shows them all in `area`, drawn in `text`'s fonts,
        /// the examination's `Text`, as many at once as `io` runs.
        pub fn init(gpa: std.mem.Allocator, io: std.Io, component: usize, text: *Examined.Text, area: [2]f32) !Self {
            const image_count = Reviewed.starts[component + 1] - Reviewed.starts[component];
            const grid: Grid = .fitting(image_count, area);
            var builders: [drawing_lanes]Builder = undefined;
            var builders_made: usize = 0;
            errdefer for (builders[0..builders_made]) |*builder| builder.deinit(gpa);
            for (&builders) |*builder| {
                builder.* = try .init(gpa, .{ .primitives = 1 << 13 });
                builders_made += 1;
            }
            const texels = try gpa.alloc([4]u8, image_count * grid.texelsPerImage());
            @memset(texels, .{ 0, 0, 0, 0 });
            return .{ .component = component, .grid = grid, .io = io, .builders = builders, .text = text, .texels = texels };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.awaitDrawing();
            gpa.free(self.texels);
            for (&self.builders) |*builder| builder.deinit(gpa);
        }

        /// The permutation shown first, by its index in `Reviewed`.
        pub fn first(self: *const Self) usize {
            return Reviewed.starts[self.component];
        }

        pub fn imageCount(self: *const Self) usize {
            return Reviewed.starts[self.component + 1] - Reviewed.starts[self.component];
        }

        /// Examines and draws every permutation of the component under
        /// `design`, which the images show from now on.
        pub fn restyle(self: *Self, examination: *Examined, design: zui.design.Design) void {
            self.design = design;
            self.problem = null;
            examination.examineRange(design, self.first(), self.first() + self.imageCount(), self);
            self.awaitDrawing();
            self.generation += 1;
        }

        /// Builds permutation `index`'s examined frame into a scene, and
        /// draws it into its image beside what the examination does next.
        pub fn paint(self: *Self, index: usize, frame: anytype) void {
            const slot = index - self.first();
            const lane = slot % drawing_lanes;
            if (self.drawing[lane]) |*drawn| drawn.await(self.io);
            self.drawing[lane] = null;
            var params = frame.params;
            params.scale = @splat(self.grid.scale);
            params.zoom = 1;
            params.viewport = stage_size;
            const builder = &self.builders[lane];
            builder.build(frame.commands(), params, self.text, .{ .extended_range = false, .materials = false });
            const scene = builder.scene();
            if (!scene.diagnostics.ok()) self.frames_drawn_incompletely +|= 1;
            const target: zui_draw.reference.SdrTarget = .{
                .texels = self.imageTexelsMutable(slot),
                .width = self.grid.image_size[0],
                .height = self.grid.image_size[1],
            };
            self.drawing[lane] = self.io.async(drawImage, .{ scene, target });
        }

        fn drawImage(scene: Scene, target: zui_draw.reference.SdrTarget) void {
            zui_draw.reference.clear(target, zui.Color.black);
            zui_draw.reference.drawScene(scene, target, {});
        }

        fn awaitDrawing(self: *Self) void {
            for (&self.drawing) |*lane| if (lane.*) |*drawn| {
                drawn.await(self.io);
                lane.* = null;
            };
        }

        /// The image of the component's permutation `slot`, counted from
        /// its first.
        pub fn imageTexels(self: *const Self, slot: usize) []const [4]u8 {
            return self.texels[slot * self.grid.texelsPerImage() ..][0..self.grid.texelsPerImage()];
        }

        fn imageTexelsMutable(self: *Self, slot: usize) [][4]u8 {
            return self.texels[slot * self.grid.texelsPerImage() ..][0..self.grid.texelsPerImage()];
        }
    };
}
