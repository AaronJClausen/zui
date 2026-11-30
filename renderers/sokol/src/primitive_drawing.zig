const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const sokol = @import("sokol");
const sg = sokol.gfx;
const shader = @import("primitives.glsl.zig");
const material_glsl = @import("material.glsl.zig");
const backdrop_glsl = @import("backdrop.glsl.zig");
const destination = @import("destination.zig");
const Destination = destination.Destination;
const Material = @import("material.zig").Material;
const Image = @import("root.zig").Image;

/// What a frame drew and what it sent the GPU: its draw calls, and the
/// bytes of the buffers, images and uniforms it wrote.
pub const FrameCounts = struct {
    draws: u32 = 0,
    bytes_uploaded: u64 = 0,
};

/// Executes a `zui_draw` scene through sokol_gfx: one instanced quad for
/// each primitive, its pixels' coverage computed by the `primitive`
/// shader as the CPU reference computes it, one draw for each batch, and
/// a material's rectangle through the `material` shader. Its buffers and
/// tables are made at `init`, sized by the scene builder's capacities.
pub const PrimitiveDrawing = struct {
    const max_pipelines = 8;
    const extended_stride = @sizeOf(zui_draw.Primitives(zui.ExtendedColor).Primitive);

    /// Mesa's llvmpipe blends wrongly into an image with a program that
    /// drew into a window before, so each framebuffer has programs of its
    /// own; an image's are made the first time one is drawn into.
    programs: std.EnumArray(Destination.Framebuffer, ?Programs),
    pipelines: [max_pipelines]?CachedPipeline = @splat(null),
    next_evicted: usize = 0,
    instances: sg.Buffer,
    clips: Table,
    transforms: Table,
    table_sampler: sg.Sampler,
    texel_sampler: sg.Sampler,
    /// Bound to every slot a batch leaves empty.
    blank: sg.Image,
    blank_view: sg.View,
    glyph_atlas: sg.Image = .{},
    glyph_atlas_view: sg.View = .{},
    /// The tables' texels, written each frame from the scene's.
    table_texels: []align(16) [4]f32,
    /// The scene's primitives may hold either color, so its stride is
    /// known only once a frame is drawn.
    capacities: zui_draw.Capacities,

    const Table = struct {
        image: sg.Image,
        view: sg.View,
        texels_per_entry: u32,
    };

    const PipelineKey = struct {
        pixels: Destination.Pixels,
        framebuffer: Destination.Framebuffer,
        program: Program,
        extended_colors: bool,
    };

    const Program = enum { primitive, material, backdrop };

    const Programs = std.EnumArray(Program, sg.Shader);

    fn makePrograms() Programs {
        return .init(.{
            .primitive = sg.makeShader(shader.primitiveShaderDesc(sg.queryBackend())),
            .material = sg.makeShader(material_glsl.materialShaderDesc(sg.queryBackend())),
            .backdrop = sg.makeShader(backdrop_glsl.backdropShaderDesc(sg.queryBackend())),
        });
    }

    const CachedPipeline = struct {
        key: PipelineKey,
        pipeline: sg.Pipeline,
    };

    pub fn init(gpa: std.mem.Allocator, capacities: zui_draw.Capacities) error{OutOfMemory}!PrimitiveDrawing {
        const clip_count: u32 = @max(1, capacities.clips);
        const transform_count: u32 = @max(1, capacities.transforms);
        const table_texels = try gpa.alignedAlloc([4]f32, .@"16", @max(clip_count, 3 * transform_count));
        const blank = sg.makeImage(.{ .width = 1, .height = 1, .pixel_format = .RGBA8, .data = sg.asRange(&[4]u8{ 0, 0, 0, 0 }) });
        return .{
            .programs = .init(.{ .window = makePrograms(), .image = null }),
            .instances = sg.makeBuffer(.{
                .usage = .{ .vertex_buffer = true, .write_transient = true },
                .size = @as(usize, capacities.primitives) * extended_stride,
                .label = "zui-sokol primitives",
            }),
            .clips = makeTable(clip_count, 1),
            .transforms = makeTable(transform_count, 3),
            .table_sampler = sg.makeSampler(.{ .min_filter = .NEAREST, .mag_filter = .NEAREST, .wrap_u = .CLAMP_TO_EDGE, .wrap_v = .CLAMP_TO_EDGE }),
            .texel_sampler = sg.makeSampler(.{ .min_filter = .NEAREST, .mag_filter = .NEAREST, .wrap_u = .CLAMP_TO_EDGE, .wrap_v = .CLAMP_TO_EDGE }),
            .blank = blank,
            .blank_view = sg.makeView(.{ .texture = .{ .image = blank } }),
            .table_texels = table_texels,
            .capacities = capacities,
        };
    }

    fn makeTable(entries: u32, texels_per_entry: u32) Table {
        const image = sg.makeImage(.{
            .usage = .{ .write_transient = true },
            .width = @intCast(entries * texels_per_entry),
            .height = 1,
            .pixel_format = .RGBA32F,
        });
        return .{ .image = image, .view = sg.makeView(.{ .texture = .{ .image = image } }), .texels_per_entry = texels_per_entry };
    }

    pub fn deinit(self: *PrimitiveDrawing, gpa: std.mem.Allocator) void {
        for (self.pipelines) |cached| if (cached) |entry| sg.destroyPipeline(entry.pipeline);
        self.destroyGlyphAtlas();
        for ([_]sg.View{ self.blank_view, self.clips.view, self.transforms.view }) |view| sg.destroyView(view);
        for ([_]sg.Image{ self.blank, self.clips.image, self.transforms.image }) |image| sg.destroyImage(image);
        sg.destroySampler(self.table_sampler);
        sg.destroySampler(self.texel_sampler);
        sg.destroyBuffer(self.instances);
        for (self.programs.values) |programs| if (programs) |made| for (made.values) |program| sg.destroyShader(program);
        gpa.free(self.table_texels);
    }

    /// Whether this backend compiled the material shader, so a scene may
    /// give each material a batch of its own.
    pub fn drawsMaterials(self: *const PrimitiveDrawing) bool {
        return sg.queryShaderState(self.programs.get(.window).?.get(.material)) == .VALID;
    }

    /// Before the frame's first pass: writes its primitives, its clip and
    /// transform tables, and `atlas`, the scene's glyph atlas, when it
    /// changed.
    pub fn upload(self: *PrimitiveDrawing, scene: anytype, atlas: *zui_draw.GlyphAtlas, counts: *FrameCounts) void {
        if (atlas.changed or self.glyph_atlas.id == 0) self.uploadGlyphAtlas(atlas, counts);
        if (scene.primitives.len > 0) {
            const bytes = std.mem.sliceAsBytes(scene.primitives);
            sg.writeBufferTransient(.{ .src = .{ .data = sg.asRange(bytes) }, .dst = .{ .buffer = self.instances } });
            counts.bytes_uploaded += bytes.len;
        }
        self.writeTable(self.clips, std.mem.sliceAsBytes(scene.clips), counts);
        self.writeTable(self.transforms, std.mem.sliceAsBytes(scene.transforms), counts);
    }

    fn writeTable(self: *PrimitiveDrawing, table: Table, entries: []const u8, counts: *FrameCounts) void {
        const texel_count = @max(1, entries.len / @sizeOf([4]f32));
        const texels = std.mem.sliceAsBytes(self.table_texels[0..texel_count]);
        @memcpy(texels[0..entries.len], entries);
        sg.writeImageTransient(.{
            .src = .{ .data = sg.asRange(texels) },
            .dst = .{ .image = table.image },
            .size = .{ .width = @intCast(texel_count), .height = 1, .num_slices = 1 },
        });
        counts.bytes_uploaded += texels.len;
    }

    /// sokol_gfx images are immutable once made, so a changed atlas is a
    /// new image.
    fn uploadGlyphAtlas(self: *PrimitiveDrawing, atlas: *zui_draw.GlyphAtlas, counts: *FrameCounts) void {
        self.destroyGlyphAtlas();
        self.glyph_atlas = sg.makeImage(.{ .width = zui_draw.GlyphAtlas.side, .height = zui_draw.GlyphAtlas.side, .pixel_format = .RG8, .data = sg.asRange(&atlas.texels) });
        self.glyph_atlas_view = sg.makeView(.{ .texture = .{ .image = self.glyph_atlas } });
        atlas.changed = false;
        counts.bytes_uploaded += @sizeOf(@TypeOf(atlas.texels));
    }

    fn destroyGlyphAtlas(self: *PrimitiveDrawing) void {
        if (self.glyph_atlas_view.id != 0) sg.destroyView(self.glyph_atlas_view);
        if (self.glyph_atlas.id != 0) sg.destroyImage(self.glyph_atlas);
        self.glyph_atlas_view = .{};
        self.glyph_atlas = .{};
    }

    /// Draws `batch` of `scene`, built from `commands`, in the current
    /// pass, which draws into `into` of `target_size` pixels.
    pub fn drawBatch(self: *PrimitiveDrawing, scene: anytype, batch: zui_draw.Batch, commands: anytype, into: Destination, target_size: [2]f32) void {
        const fill: Fill = if (batch.material_command) |index| (if (materialOf(commands[index])) |material| .{ .material = material } else .primitive) else .primitive;
        self.drawBatchAs(scene, batch, into, target_size, fill);
    }

    /// Draws the pixels of `blurred`, a target of the pass's size, inside
    /// the shape of `batch`'s one rectangle, a backdrop blur's tint.
    pub fn drawBlurredBeneath(self: *PrimitiveDrawing, scene: anytype, batch: zui_draw.Batch, into: Destination, target_size: [2]f32, blurred: sg.View) void {
        self.drawBatchAs(scene, batch, into, target_size, .{ .backdrop = blurred });
    }

    /// What a batch's pixels are filled with.
    const Fill = union(Program) {
        primitive,
        material: Material,
        backdrop: sg.View,
    };

    fn drawBatchAs(self: *PrimitiveDrawing, scene: anytype, batch: zui_draw.Batch, into: Destination, target_size: [2]f32, fill: Fill) void {
        if (batch.primitive_count == 0) return;
        const Scene = @TypeOf(scene);
        const Primitive = @typeInfo(@FieldType(Scene, "primitives")).pointer.child;
        const Color = @FieldType(@FieldType(Primitive, "rectangle"), "first");
        const extended_colors = Color == zui.ExtendedColor;
        const program: Program = fill;
        const pipeline = self.pipelineFor(.{ .pixels = into.pixels, .framebuffer = into.framebuffer, .program = program, .extended_colors = extended_colors }, @sizeOf(Primitive)) orelse return;
        sg.applyPipeline(pipeline);

        var bindings: sg.Bindings = .{};
        bindings.vertex_buffers[0] = self.instances;
        bindings.vertex_buffer_offsets[0] = @intCast(batch.first_primitive * @sizeOf(Primitive));
        bindings.views[shader.VIEW_clips] = self.clips.view;
        bindings.views[shader.VIEW_transforms] = self.transforms.view;
        bindings.samplers[shader.SMP_table_sampler] = self.table_sampler;
        var slot_textures: [2][4]f32 = @splat(@splat(-1));
        if (program == .primitive) {
            const slot_views = [_]usize{ shader.VIEW_slot0, shader.VIEW_slot1, shader.VIEW_slot2, shader.VIEW_slot3, shader.VIEW_slot4, shader.VIEW_slot5, shader.VIEW_slot6, shader.VIEW_slot7 };
            for (slot_views) |view| bindings.views[view] = self.blank_view;
            for (batch.textures(), 0..) |texture, slot| {
                bindings.views[slot_views[slot]] = switch (scene.textures[texture]) {
                    .glyph_atlas_page => self.glyph_atlas_view,
                    .image => |image| .{ .id = image.view.id },
                };
                slot_textures[slot / 4][slot % 4] = @floatFromInt(texture);
            }
            bindings.samplers[shader.SMP_texel_sampler] = self.texel_sampler;
        }
        if (fill == .backdrop) {
            const view = fill.backdrop;
            bindings.views[backdrop_glsl.VIEW_blurred] = view;
            bindings.samplers[backdrop_glsl.SMP_blurred_sampler] = self.texel_sampler;
        }
        sg.applyBindings(bindings);

        const flips_rows: f32 = if (sg.queryFeatures().origin_top_left) 0 else 1;
        const width = target_size[0];
        const height = target_size[1];
        const vertex_uniforms: shader.VsParams = .{
            .target_and_colors = .{ width, height, if (extended_colors) 1 else 0, 0 },
            .slot_textures = slot_textures,
        };
        const fragment_uniforms: shader.FsParams = .{
            .target_and_output = .{ width, height, flips_rows, if (into.format == .scrgb_fp16) 1 else 0 },
            .colors_and_scale = .{ if (extended_colors) 0 else 1, scene.pixels_per_unit, 0, 0 },
        };
        sg.applyUniforms(shader.UB_vs_params, sg.asRange(&vertex_uniforms));
        sg.applyUniforms(shader.UB_fs_params, sg.asRange(&fragment_uniforms));
        if (fill == .material) {
            const drawn = fill.material;
            const rectangle = scene.primitives[batch.first_primitive].rectangle;
            const material_uniforms: material_glsl.MaterialParams = .{
                .material_first = colorComponents(drawn.first),
                .material_second = colorComponents(if (drawn.pattern == .solid) drawn.first else drawn.second),
                .size_and_scale = .{ (rectangle.bounds[2] - rectangle.bounds[0]) / scene.pixels_per_unit, (rectangle.bounds[3] - rectangle.bounds[1]) / scene.pixels_per_unit, drawn.scale, 0 },
                .pattern_and_phase = .{ @floatFromInt(@intFromEnum(drawn.pattern)), drawn.phase, 0, 0 },
            };
            sg.applyUniforms(material_glsl.UB_material_params, sg.asRange(&material_uniforms));
        }
        sg.draw(0, 4, batch.primitive_count);
    }

    fn materialOf(command: anytype) ?Material {
        if (!@hasField(@TypeOf(command.payload), "material")) return null;
        return switch (command.payload) {
            .material => |material| material.handle,
            else => null,
        };
    }

    fn colorComponents(color: zui.Color) [4]f32 {
        return .{
            @as(f32, @floatFromInt(color.r)) / 255,
            @as(f32, @floatFromInt(color.g)) / 255,
            @as(f32, @floatFromInt(color.b)) / 255,
            @as(f32, @floatFromInt(color.a)) / 255,
        };
    }

    /// The pipeline for `key`, made on first use; the least recently made
    /// is replaced once the cache is full. Null when this backend cannot
    /// draw it.
    fn pipelineFor(self: *PrimitiveDrawing, key: PipelineKey, stride: usize) ?sg.Pipeline {
        for (self.pipelines) |cached| if (cached) |entry| if (std.meta.eql(entry.key, key)) return entry.pipeline;
        const programs = self.programs.getPtr(key.framebuffer);
        if (programs.* == null) programs.* = makePrograms();
        const made = makePipeline(programs.*.?.get(key.program), key, stride);
        if (sg.queryPipelineState(made) != .VALID) {
            sg.destroyPipeline(made);
            return null;
        }
        const slot = &self.pipelines[self.next_evicted];
        if (slot.*) |evicted| sg.destroyPipeline(evicted.pipeline);
        slot.* = .{ .key = key, .pipeline = made };
        self.next_evicted = (self.next_evicted + 1) % max_pipelines;
        return made;
    }

    fn makePipeline(program_shader: sg.Shader, key: PipelineKey, stride: usize) sg.Pipeline {
        var desc: sg.PipelineDesc = .{
            .shader = program_shader,
            .primitive_type = .TRIANGLE_STRIP,
            .sample_count = key.pixels.sample_count,
            .depth = .{ .pixel_format = key.pixels.depth_format },
            .label = "zui-sokol primitives",
        };
        desc.colors[0].pixel_format = key.pixels.color_format;
        destination.blendPremultiplied(&desc);
        desc.layout.buffers[0] = .{ .stride = @intCast(stride), .step_func = .PER_INSTANCE };
        const color_size: i32 = if (key.extended_colors) 8 else 4;
        const color_format: sg.VertexFormat = if (key.extended_colors) .HALF4 else .UBYTE4N;
        const attributes = [_]struct { usize, i32, sg.VertexFormat }{
            .{ shader.ATTR_primitive_header, 0, .UBYTE4 },
            .{ shader.ATTR_primitive_tables, 4, .USHORT2 },
            .{ shader.ATTR_primitive_bounds, 8, .FLOAT4 },
            .{ shader.ATTR_primitive_radii, 24, .FLOAT4 },
            .{ shader.ATTR_primitive_atlas, 24, .USHORT4 },
            .{ shader.ATTR_primitive_edge, 40, .FLOAT4 },
            .{ shader.ATTR_primitive_first, 56, color_format },
            .{ shader.ATTR_primitive_second, 56 + color_size, color_format },
            .{ shader.ATTR_primitive_texture_index, 56 + color_size, .USHORT2 },
        };
        for (attributes) |attribute| {
            const index, const offset, const format = attribute;
            desc.layout.attrs[index] = .{ .buffer_index = 0, .offset = offset, .format = format };
        }
        return sg.makePipeline(desc);
    }
};

comptime {
    for (.{ material_glsl, backdrop_glsl }) |program| {
        std.debug.assert(@sizeOf(program.VsParams) == @sizeOf(shader.VsParams) and @sizeOf(program.FsParams) == @sizeOf(shader.FsParams));
        std.debug.assert(program.VIEW_clips == shader.VIEW_clips and program.VIEW_transforms == shader.VIEW_transforms and program.SMP_table_sampler == shader.SMP_table_sampler);
    }
    for (.{ "header", "tables", "bounds", "radii", "atlas", "edge", "first", "second", "texture_index" }) |name| {
        std.debug.assert(@field(shader, "ATTR_primitive_" ++ name) == @field(material_glsl, "ATTR_material_" ++ name));
        std.debug.assert(@field(shader, "ATTR_primitive_" ++ name) == @field(backdrop_glsl, "ATTR_backdrop_" ++ name));
    }
}
