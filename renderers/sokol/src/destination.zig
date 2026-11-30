const std = @import("std");
const zui = @import("zui");
const sokol = @import("sokol");
const sg = sokol.gfx;

/// Where a frame is drawn: the pixels of the pass it ends in, which every
/// pipeline drawing there must be made for, and what they hold.
pub const Destination = struct {
    pixels: Pixels,
    format: zui.OutputFormat,
    framebuffer: Framebuffer,

    /// A window's framebuffer, presented, or an image sokol_gfx made.
    pub const Framebuffer = enum { window, image };

    pub const Pixels = struct {
        color_format: sg.PixelFormat,
        depth_format: sg.PixelFormat,
        sample_count: i32,
    };

    /// The window's: sokol_app's swapchain, or a native host's, which
    /// sokol_gfx was set up with.
    pub fn swapchain() Destination {
        const defaults = sg.queryDesc().environment.defaults;
        return .{
            .pixels = .{ .color_format = defaults.color_format, .depth_format = defaults.depth_format, .sample_count = defaults.sample_count },
            .format = .sdr,
            .framebuffer = .window,
        };
    }

    /// The same pixels in an image of their own, which a frame is drawn
    /// into before it is copied here.
    pub fn imageLike(self: Destination) Destination {
        var image = self;
        image.framebuffer = .image;
        return image;
    }
};

/// What an `.offscreen` surface is drawn into: an image of its size and
/// output format. In `.scrgb_fp16` it holds linear light. With more than
/// one sample per pixel it is drawn multisampled and resolved into `image`
/// at the end of each pass.
pub const OffscreenTarget = struct {
    format: zui.OutputFormat = .sdr,
    size: [2]i32 = .{ 0, 0 },
    sample_count: i32 = 1,
    image: sg.Image = .{},
    multisampled_image: sg.Image = .{},
    attachment: sg.View = .{},
    resolve_attachment: sg.View = .{},

    pub fn deinit(self: *OffscreenTarget) void {
        self.destroy();
        self.* = .{};
    }

    /// Before a frame is drawn. False when the GPU cannot render and blend
    /// `format`, or, for a `sample_count` above 1, multisample it.
    pub fn prepare(self: *OffscreenTarget, size: [2]u32, format: zui.OutputFormat, sample_count: i32) bool {
        const pixel_format = colorFormat(format);
        const capabilities = sg.queryPixelformat(pixel_format);
        if (!capabilities.render or !capabilities.blend) return false;
        if (sample_count > 1 and !capabilities.msaa) return false;
        const signed_size: [2]i32 = .{ @intCast(@max(size[0], 1)), @intCast(@max(size[1], 1)) };
        if (self.image.id != 0 and self.format == format and self.sample_count == sample_count and std.meta.eql(self.size, signed_size)) return true;
        self.destroy();
        self.format = format;
        self.size = signed_size;
        self.sample_count = sample_count;
        if (sample_count > 1) {
            self.multisampled_image = sg.makeImage(.{ .usage = .{ .color_attachment = true }, .width = signed_size[0], .height = signed_size[1], .pixel_format = pixel_format, .sample_count = sample_count });
            self.attachment = sg.makeView(.{ .color_attachment = .{ .image = self.multisampled_image } });
            self.image = sg.makeImage(.{ .usage = .{ .resolve_attachment = true }, .width = signed_size[0], .height = signed_size[1], .pixel_format = pixel_format, .sample_count = 1 });
            self.resolve_attachment = sg.makeView(.{ .resolve_attachment = .{ .image = self.image } });
        } else {
            self.image = sg.makeImage(.{ .usage = .{ .color_attachment = true }, .width = signed_size[0], .height = signed_size[1], .pixel_format = pixel_format, .sample_count = 1 });
            self.attachment = sg.makeView(.{ .color_attachment = .{ .image = self.image } });
        }
        return true;
    }

    pub fn destination(self: *const OffscreenTarget) Destination {
        return .{
            .pixels = .{ .color_format = colorFormat(self.format), .depth_format = .NONE, .sample_count = self.sample_count },
            .format = self.format,
            .framebuffer = .image,
        };
    }

    pub fn pass(self: *const OffscreenTarget, action: sg.PassAction) sg.Pass {
        var attachments: sg.Attachments = .{};
        attachments.colors[0] = self.attachment;
        attachments.resolves[0] = self.resolve_attachment;
        return .{ .action = action, .attachments = attachments };
    }

    fn colorFormat(format: zui.OutputFormat) sg.PixelFormat {
        return switch (format) {
            .sdr => .RGBA8,
            .scrgb_fp16 => .RGBA16F,
        };
    }

    fn destroy(self: *OffscreenTarget) void {
        for ([_]sg.View{ self.attachment, self.resolve_attachment }) |view| if (view.id != 0) sg.destroyView(view);
        for ([_]sg.Image{ self.image, self.multisampled_image }) |image| if (image.id != 0) sg.destroyImage(image);
        self.attachment = .{};
        self.resolve_attachment = .{};
        self.image = .{};
        self.multisampled_image = .{};
    }
};

/// Premultiplied colors over what is drawn, alpha written too, so a window
/// composed with its alpha (a native host's, over a system backdrop) shows
/// the backdrop only where nothing opaque was drawn.
pub fn blendPremultiplied(desc: *sg.PipelineDesc) void {
    desc.colors[0].write_mask = .RGBA;
    desc.colors[0].blend = .{
        .enabled = true,
        .src_factor_rgb = .ONE,
        .dst_factor_rgb = .ONE_MINUS_SRC_ALPHA,
        .src_factor_alpha = .ONE,
        .dst_factor_alpha = .ONE_MINUS_SRC_ALPHA,
    };
}
