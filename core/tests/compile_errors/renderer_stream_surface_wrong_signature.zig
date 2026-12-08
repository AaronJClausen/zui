const zui = @import("zui");

const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
    pub const zui_stream_paths: zui.StreamPaths = .initMany(&.{ .layer, .pixels_copied });

    pub fn zuiSubmit(_: *Renderer, _: zui.Surface, _: anytype) !void {}
    pub fn zuiMakeStream(_: *Renderer, _: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
        return error.Unsupported;
    }
    pub fn zuiDestroyStream(_: *Renderer, _: zui.StreamId) void {}
    pub fn zuiStreamProducer(_: *Renderer, _: zui.StreamId) zui.StreamProducer {
        return .none;
    }
    pub fn zuiExportStream(_: *Renderer, _: zui.StreamId) zui.StreamError!zui.StreamExport {
        return error.Unsupported;
    }
    pub fn zuiStreamReport(_: *const Renderer, _: zui.StreamId) zui.StreamReport {
        return .{ .path = .pixels_copied, .reason = .cpu_producer };
    }
    pub fn zuiStreamSurface(_: *Renderer) void {}
};

comptime {
    zui.checkRenderer(Renderer);
}
