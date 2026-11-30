const std = @import("std");
const zui_draw = @import("zui_draw");
const sokol = @import("sokol");
const sg = sokol.gfx;
const shader = @import("backdrop_blur.glsl.zig");
const Destination = @import("destination.zig").Destination;

/// A frame with a backdrop blur is drawn into `scene`, a target like the
/// frame's destination, which stops at each blur: two passes blur the
/// scene beneath it into float targets, along x then along y, the scene
/// resumes with the blurred pixels drawn inside the blur's shape, and the
/// finished scene is copied to the destination. Frames without one never
/// touch it.
pub const BackdropBlurs = struct {
    /// The first the GPU can render and filter, which the blurs are summed
    /// in.
    const accumulation_formats = [_]sg.PixelFormat{ .RGBA32F, .RGBA16F };

    /// False until a frame first has a blur, which then makes the shader,
    /// pipelines and targets.
    created: bool = false,
    /// The first of `accumulation_formats` the GPU can render and filter;
    /// `.NONE` until created, and after if it can do neither.
    accumulation_format: sg.PixelFormat = .NONE,
    /// Times a blur was drawn as its tint alone, because the GPU cannot
    /// blur.
    lowered: u32 = 0,

    shader: sg.Shader = .{},
    blur_pipeline: sg.Pipeline = .{},
    copy_pipeline: sg.Pipeline = .{},
    copy_pixels: ?Destination.Pixels = null,
    sampler: sg.Sampler = .{},

    pixels: ?Destination.Pixels = null,
    size: [2]i32 = .{ 0, 0 },
    scene: Scene = .{},
    blurred_along_x: FloatTarget = .{},
    blurred: FloatTarget = .{},

    const Scene = struct {
        color: sg.Image = .{},
        color_attachment: sg.View = .{},
        resolve: sg.Image = .{},
        resolve_attachment: sg.View = .{},
        depth: sg.Image = .{},
        depth_attachment: sg.View = .{},
        texture: sg.View = .{},
    };

    const FloatTarget = struct {
        image: sg.Image = .{},
        attachment: sg.View = .{},
        texture: sg.View = .{},
    };

    pub fn deinit(self: *BackdropBlurs) void {
        if (!self.created) return;
        self.destroyTargets();
        if (self.copy_pipeline.id != 0) sg.destroyPipeline(self.copy_pipeline);
        if (self.blur_pipeline.id != 0) sg.destroyPipeline(self.blur_pipeline);
        sg.destroySampler(self.sampler);
        sg.destroyShader(self.shader);
        self.* = .{};
    }

    /// Before a frame drawn into `into`, of `size` pixels, that has a
    /// backdrop blur: false when the GPU cannot blur.
    pub fn prepare(self: *BackdropBlurs, size: [2]i32, into: Destination) bool {
        if (size[0] <= 0 or size[1] <= 0) return false;
        if (!self.created) self.create();
        if (self.accumulation_format == .NONE) return false;
        if (!std.meta.eql(self.copy_pixels, into.pixels)) {
            if (self.copy_pipeline.id != 0) sg.destroyPipeline(self.copy_pipeline);
            self.copy_pipeline = self.makePipeline(into.pixels);
            self.copy_pixels = into.pixels;
        }
        if (!std.meta.eql(self.pixels, into.pixels) or !std.meta.eql(self.size, size)) {
            self.destroyTargets();
            self.createTargets(size, into.pixels);
        }
        return sg.queryPipelineState(self.blur_pipeline) == .VALID and sg.queryPipelineState(self.copy_pipeline) == .VALID;
    }

    /// The scene's pass: `.CLEAR` to start the frame, `.LOAD` to resume it
    /// after a blur.
    pub fn scenePass(self: *const BackdropBlurs, load_action: sg.LoadAction, clear_value: sg.Color) sg.Pass {
        var action: sg.PassAction = .{};
        action.colors[0] = .{ .load_action = load_action, .store_action = .STORE, .clear_value = clear_value };
        var attachments: sg.Attachments = .{};
        attachments.colors[0] = self.scene.color_attachment;
        attachments.resolves[0] = self.scene.resolve_attachment;
        attachments.depth_stencil = self.scene.depth_attachment;
        return .{ .action = action, .attachments = attachments };
    }

    /// What `blur` left: the scene beneath its region blurred, in a target
    /// of the scene's size.
    pub fn blurredView(self: *const BackdropBlurs) sg.View {
        return self.blurred.texture;
    }

    /// Between two of the scene's passes: blurs what the scene holds in
    /// `region` by a Gaussian of `sigma_pixels`, into `blurredView()`.
    pub fn blur(self: *const BackdropBlurs, region: zui_draw.PixelBox, sigma_pixels: f32) void {
        const taps: zui_draw.BlurTaps = .gaussian(sigma_pixels);
        const passes = [2]struct { source: sg.View, target: FloatTarget, axis: [2]f32 }{
            .{ .source = self.scene.texture, .target = self.blurred_along_x, .axis = .{ 1, 0 } },
            .{ .source = self.blurred_along_x.texture, .target = self.blurred, .axis = .{ 0, 1 } },
        };
        for (passes) |pass| {
            var action: sg.PassAction = .{};
            action.colors[0] = .{ .load_action = .CLEAR, .clear_value = .{} };
            var attachments: sg.Attachments = .{};
            attachments.colors[0] = pass.target.attachment;
            sg.beginPass(.{ .action = action, .attachments = attachments });
            self.draw(self.blur_pipeline, pass.source, region, pass.axis, taps);
            sg.endPass();
        }
    }

    /// In the destination's pass: the finished scene, over every pixel.
    pub fn present(self: *const BackdropBlurs) void {
        const whole: zui_draw.PixelBox = .{ .left = 0, .top = 0, .right = self.size[0], .bottom = self.size[1] };
        self.draw(self.copy_pipeline, self.scene.texture, whole, .{ 1, 0 }, .gaussian(0));
    }

    fn draw(self: *const BackdropBlurs, pipeline: sg.Pipeline, source: sg.View, region: zui_draw.PixelBox, axis: [2]f32, taps: zui_draw.BlurTaps) void {
        sg.applyPipeline(pipeline);
        var bindings: sg.Bindings = .{};
        bindings.views[shader.VIEW_source] = source;
        bindings.samplers[shader.SMP_source_sampler] = self.sampler;
        sg.applyBindings(bindings);
        const width: f32 = @floatFromInt(self.size[0]);
        const height: f32 = @floatFromInt(self.size[1]);
        const region_box: [4]f32 = .{ @floatFromInt(region.left), @floatFromInt(region.top), @floatFromInt(region.right), @floatFromInt(region.bottom) };
        const vertex_params: shader.VsParams = .{ .region = region_box, .target = .{ width, height, 0, 0 } };
        var fragment_params: shader.FsParams = .{
            .axis_and_count = .{ axis[0], axis[1], @floatFromInt(taps.count), 0 },
            .limits = self.sampledLimits(region_box, axis),
            .source_size = .{ width, height, 0, 0 },
            .taps = undefined,
        };
        for (fragment_params.taps[0..taps.count], taps.offsets[0..taps.count], taps.weights[0..taps.count]) |*tap, offset, weight| tap.* = .{ offset, weight, 0, 0 };
        sg.applyUniforms(shader.UB_vs_params, sg.asRange(&vertex_params));
        sg.applyUniforms(shader.UB_fs_params, sg.asRange(&fragment_params));
        sg.draw(0, 4, 1);
    }

    /// The first and last pixel centres of `region` along `axis`, as the
    /// fragment's coordinates count them: from the bottom on a backend
    /// whose rows count up.
    fn sampledLimits(self: *const BackdropBlurs, region: [4]f32, axis: [2]f32) [4]f32 {
        if (axis[0] > 0) return .{ region[0] + 0.5, region[2] - 0.5, 0, 0 };
        if (sg.queryFeatures().origin_top_left) return .{ region[1] + 0.5, region[3] - 0.5, 0, 0 };
        const height: f32 = @floatFromInt(self.size[1]);
        return .{ height - region[3] + 0.5, height - region[1] - 0.5, 0, 0 };
    }

    fn create(self: *BackdropBlurs) void {
        self.created = true;
        self.shader = sg.makeShader(shader.backdropBlurShaderDesc(sg.queryBackend()));
        self.sampler = sg.makeSampler(.{ .min_filter = .LINEAR, .mag_filter = .LINEAR, .wrap_u = .CLAMP_TO_EDGE, .wrap_v = .CLAMP_TO_EDGE });
        self.accumulation_format = for (accumulation_formats) |candidate| {
            const format = sg.queryPixelformat(candidate);
            if (format.render and format.filter) break candidate;
        } else return;
        self.blur_pipeline = self.makePipeline(.{ .color_format = self.accumulation_format, .depth_format = .NONE, .sample_count = 1 });
    }

    fn makePipeline(self: *const BackdropBlurs, pixels: Destination.Pixels) sg.Pipeline {
        var desc: sg.PipelineDesc = .{
            .shader = self.shader,
            .primitive_type = .TRIANGLE_STRIP,
            .sample_count = pixels.sample_count,
            .depth = .{ .pixel_format = pixels.depth_format },
            .label = "zui-sokol backdrop blur",
        };
        desc.colors[0].pixel_format = pixels.color_format;
        desc.colors[0].write_mask = .RGBA;
        return sg.makePipeline(desc);
    }

    fn createTargets(self: *BackdropBlurs, size: [2]i32, pixels: Destination.Pixels) void {
        self.size = size;
        self.pixels = pixels;
        const multisampled = pixels.sample_count > 1;
        self.scene.color = sg.makeImage(.{ .usage = .{ .color_attachment = true }, .width = size[0], .height = size[1], .pixel_format = pixels.color_format, .sample_count = pixels.sample_count });
        self.scene.color_attachment = sg.makeView(.{ .color_attachment = .{ .image = self.scene.color } });
        if (multisampled) {
            self.scene.resolve = sg.makeImage(.{ .usage = .{ .resolve_attachment = true }, .width = size[0], .height = size[1], .pixel_format = pixels.color_format, .sample_count = 1 });
            self.scene.resolve_attachment = sg.makeView(.{ .resolve_attachment = .{ .image = self.scene.resolve } });
        }
        if (pixels.depth_format != .NONE) {
            self.scene.depth = sg.makeImage(.{ .usage = .{ .depth_stencil_attachment = true }, .width = size[0], .height = size[1], .pixel_format = pixels.depth_format, .sample_count = pixels.sample_count });
            self.scene.depth_attachment = sg.makeView(.{ .depth_stencil_attachment = .{ .image = self.scene.depth } });
        }
        self.scene.texture = sg.makeView(.{ .texture = .{ .image = if (multisampled) self.scene.resolve else self.scene.color } });
        for ([2]*FloatTarget{ &self.blurred_along_x, &self.blurred }) |target| {
            target.image = sg.makeImage(.{ .usage = .{ .color_attachment = true }, .width = size[0], .height = size[1], .pixel_format = self.accumulation_format, .sample_count = 1 });
            target.attachment = sg.makeView(.{ .color_attachment = .{ .image = target.image } });
            target.texture = sg.makeView(.{ .texture = .{ .image = target.image } });
        }
    }

    fn destroyTargets(self: *BackdropBlurs) void {
        const views = [_]sg.View{
            self.scene.color_attachment, self.scene.resolve_attachment,   self.scene.depth_attachment,
            self.scene.texture,          self.blurred_along_x.attachment, self.blurred_along_x.texture,
            self.blurred.attachment,     self.blurred.texture,
        };
        for (views) |view| if (view.id != 0) sg.destroyView(view);
        for ([_]sg.Image{ self.scene.color, self.scene.resolve, self.scene.depth, self.blurred_along_x.image, self.blurred.image }) |image| {
            if (image.id != 0) sg.destroyImage(image);
        }
        self.scene = .{};
        self.blurred_along_x = .{};
        self.blurred = .{};
        self.size = .{ 0, 0 };
        self.pixels = null;
    }
};
