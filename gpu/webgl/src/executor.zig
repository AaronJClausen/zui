const builtin = @import("builtin");
const records = @import("records.zig");

const Status = records.Status;
const ImageTable = records.ImageTable;

/// The executor is the page's, imported by WebAssembly alone.
pub const available = builtin.cpu.arch == .wasm32 and builtin.os.tag == .freestanding;

const page = struct {
    extern "zui_webgl2" fn zuiWebgl2Start(power: u32, frame_slots: u32, canvas: u32, report: *records.StartReport) Status;
    extern "zui_webgl2" fn zuiWebgl2CanvasRegistered(canvas: u32) bool;
    extern "zui_webgl2" fn zuiWebgl2Stop(context: u32) void;
    extern "zui_webgl2" fn zuiWebgl2RaisedError(context: u32) u32;
    extern "zui_webgl2" fn zuiWebgl2CreateProgram(context: u32, pipeline: u32, vertex: [*]const u8, vertex_length: usize, fragment: [*]const u8, fragment_length: usize, blend: u32, attributes: records.AttributeSet, stride: u32, failed_stage: *records.FailedStage) Status;
    extern "zui_webgl2" fn zuiWebgl2TakeLog(context: u32, into: [*]u8, capacity: usize) usize;
    extern "zui_webgl2" fn zuiWebgl2CreateImage(context: u32, table: ImageTable, index: u32, width: u32, height: u32, format: u32, framebuffer: bool, filtered: bool) Status;
    extern "zui_webgl2" fn zuiWebgl2WriteTexture(context: u32, index: u32, x: u32, y: u32, width: u32, height: u32, format: u32, texels: [*]const u8, length: usize) Status;
    extern "zui_webgl2" fn zuiWebgl2DestroyImage(context: u32, table: ImageTable, index: u32) void;
    extern "zui_webgl2" fn zuiWebgl2SizeCanvas(context: u32, swapchain: u32, width: u32, height: u32) Status;
    extern "zui_webgl2" fn zuiWebgl2Present(context: u32) Status;
    extern "zui_webgl2" fn zuiWebgl2CreateBuffer(context: u32, index: u32, size: u32, use: u32) Status;
    extern "zui_webgl2" fn zuiWebgl2WriteBuffer(context: u32, index: u32, use: u32, offset: u32, bytes: [*]const u8, length: usize) Status;
    extern "zui_webgl2" fn zuiWebgl2DestroyBuffer(context: u32, index: u32) void;
    extern "zui_webgl2" fn zuiWebgl2ReadPixels(context: u32, table: ImageTable, index: u32, x: u32, y: u32, width: u32, height: u32, read_type: records.ReadType, into: [*]u8, length: usize) Status;
    extern "zui_webgl2" fn zuiWebgl2WaitForFrame(context: u32, slot: u32) Status;
    extern "zui_webgl2" fn zuiWebgl2Execute(context: u32, passes: [*]const records.PassRecord, pass_count: usize, draws: [*]const records.DrawRecord, frame_slot: u32) Status;
};

/// Makes the context on the registered `canvas` when it is free, or else,
/// as for `records.none`, on an `OffscreenCanvas` of its own.
pub fn start(power: u32, frame_slots: u32, canvas: u32, report: *records.StartReport) Status {
    return if (available) page.zuiWebgl2Start(power, frame_slots, canvas, report) else unreachable;
}

/// Whether the host registered a canvas by this id.
pub fn canvasRegistered(canvas: u32) bool {
    return if (available) page.zuiWebgl2CanvasRegistered(canvas) else unreachable;
}

pub fn stop(context: u32) void {
    if (available) page.zuiWebgl2Stop(context) else unreachable;
}

/// The WebGL error behind the last `raised_error`.
pub fn raisedError(context: u32) u32 {
    return if (available) page.zuiWebgl2RaisedError(context) else unreachable;
}

pub fn createProgram(context: u32, pipeline: u32, vertex: []const u8, fragment: []const u8, blend: u32, attributes: records.AttributeSet, stride: u32, failed_stage: *records.FailedStage) Status {
    return if (available) page.zuiWebgl2CreateProgram(context, pipeline, vertex.ptr, vertex.len, fragment.ptr, fragment.len, blend, attributes, stride, failed_stage) else unreachable;
}

/// The compile or link log of the program last rejected, cut to `into`;
/// the bytes written.
pub fn takeLog(context: u32, into: []u8) usize {
    return if (available) page.zuiWebgl2TakeLog(context, into.ptr, into.len) else unreachable;
}

pub fn createImage(context: u32, table: ImageTable, index: u32, size: [2]u32, format: u32, framebuffer: bool, filtered: bool) Status {
    return if (available) page.zuiWebgl2CreateImage(context, table, index, size[0], size[1], format, framebuffer, filtered) else unreachable;
}

pub fn writeTexture(context: u32, index: u32, x: u32, y: u32, width: u32, height: u32, format: u32, texels: []const u8) Status {
    return if (available) page.zuiWebgl2WriteTexture(context, index, x, y, width, height, format, texels.ptr, texels.len) else unreachable;
}

pub fn destroyImage(context: u32, table: ImageTable, index: u32) void {
    if (available) page.zuiWebgl2DestroyImage(context, table, index) else unreachable;
}

/// Sizes the drawing buffer of the canvas the context was made on, and
/// makes it `swapchain`'s image.
pub fn sizeCanvas(context: u32, swapchain: u32, size: [2]u32) Status {
    return if (available) page.zuiWebgl2SizeCanvas(context, swapchain, size[0], size[1]) else unreachable;
}

/// Flushes what was drawn, which the browser shows once the task that
/// drew it returns.
pub fn present(context: u32) Status {
    return if (available) page.zuiWebgl2Present(context) else unreachable;
}

pub fn createBuffer(context: u32, index: u32, size: u32, use: u32) Status {
    return if (available) page.zuiWebgl2CreateBuffer(context, index, size, use) else unreachable;
}

pub fn writeBuffer(context: u32, index: u32, use: u32, offset: u32, bytes: []const u8) Status {
    return if (available) page.zuiWebgl2WriteBuffer(context, index, use, offset, bytes.ptr, bytes.len) else unreachable;
}

pub fn destroyBuffer(context: u32, index: u32) void {
    if (available) page.zuiWebgl2DestroyBuffer(context, index) else unreachable;
}

pub fn readPixels(context: u32, table: ImageTable, index: u32, x: u32, y: u32, width: u32, height: u32, read_type: records.ReadType, into: []u8) Status {
    return if (available) page.zuiWebgl2ReadPixels(context, table, index, x, y, width, height, read_type, into.ptr, into.len) else unreachable;
}

/// Waits until the execute that signalled `slot`'s fence has run.
pub fn waitForFrame(context: u32, slot: u32) Status {
    return if (available) page.zuiWebgl2WaitForFrame(context, slot) else unreachable;
}

/// Runs the passes, then signals `frame_slot`'s fence.
pub fn execute(context: u32, passes: []const records.PassRecord, draws: [*]const records.DrawRecord, frame_slot: u32) Status {
    return if (available) page.zuiWebgl2Execute(context, passes.ptr, passes.len, draws, frame_slot) else unreachable;
}
