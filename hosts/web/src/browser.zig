const std = @import("std");
const zui = @import("zui");
const zui_wire = @import("zui_wire");
const DemoUi = @import("demo_ui.zig").DemoUi;
const Renderer = @import("zui_webgl").Renderer;
const Text = @import("text.zig").Text;
const browser_input = @import("browser_input.zig");
const PageTextInput = @import("page_text_input.zig").PageTextInput;

pub const std_options: std.Options = .{ .logFn = dropLog };

fn dropLog(comptime _: std.log.Level, comptime _: @EnumLiteral(), comptime _: []const u8, _: anytype) void {}

pub const DemoStream = @import("frame_stream.zig").FrameStream(DemoUi);
pub const DemoRecords = @import("record_stream.zig").RecordStream(DemoUi);

pub var stream: DemoStream = undefined;
pub var newest_frame: ?*const DemoStream.Frame = null;
pub var records: DemoRecords = undefined;
pub var renderer: ?Renderer = null;
pub var attached_canvas: u32 = 0;
var text: Text = undefined;
pub var last_error: ?anyerror = null;
const key_name_bytes_most = 64;
var key_names: [2 * key_name_bytes_most]u8 = undefined;
var typed_text: [DemoUi.limits.max_text_input_bytes]u8 = undefined;
/// Room is left for the kind and the 0 byte of a text's item.
var dropped_data: [browser_input.DroppedData.bytes_most - 2]u8 = undefined;
var dropped_items: [browser_input.DroppedData.bytes_most]u8 = undefined;
var taken_record: []const u8 = &.{};
var page_shown = true;
var text_input_json: [PageTextInput.json_bytes_most]u8 = undefined;

/// Hand over the stream's fonts before its first frame.
///
/// ```js
/// const { instance } = await WebAssembly.instantiate(bytes, webgl2Imports(() => instance.exports.memory));
/// const wasm = instance.exports;
/// wasm.zuiWebInit();
/// registerCanvas(0, canvas);
/// wasm.zuiWebAttachCanvas(0);
/// for (const font of [regularTtf, boldTtf, monoTtf]) {
///   new Uint8Array(wasm.memory.buffer, wasm.zuiWebRoomForFont(font.length), font.length).set(font);
///   wasm.zuiWebAddTrueTypeFont(font.length);
/// }
/// socket.onmessage = ({ data }) => {
///   const bytes = new Uint8Array(data);
///   const room = wasm.zuiWebRoomFor(bytes.length);
///   new Uint8Array(wasm.memory.buffer, room, bytes.length).set(bytes);
///   wasm.zuiWebReceived(bytes.length);
///   while (wasm.zuiWebNextFrame() > 0) {}
///   wasm.zuiWebDrawNewestFrame();
///   recorder.applyHostRequests(); // an `InputRecorder`
/// };
/// requestAnimationFrame(function send() {
///   const record = recorder.takeRecord();
///   if (record) socket.send(record);
///   requestAnimationFrame(send);
/// });
/// ```
export fn zuiWebInit() bool {
    stream = DemoStream.init(std.heap.wasm_allocator, .{}) catch |err| {
        last_error = err;
        return false;
    };
    text = Text.init(std.heap.wasm_allocator) catch |err| {
        last_error = err;
        return false;
    };
    records = DemoRecords.init(std.heap.wasm_allocator, .{}) catch |err| {
        last_error = err;
        return false;
    };
    return true;
}

export fn zuiWebAttachCanvas(canvas: u32) bool {
    return attachCanvas(canvas, &text);
}

/// Starts the renderer on `canvas`, drawing the fonts of `frames_text`, which
/// outlives it.
pub fn attachCanvas(canvas: u32, frames_text: anytype) bool {
    if (renderer != null) {
        last_error = error.CanvasAlreadyAttached;
        return false;
    }
    renderer = @as(Renderer, .{});
    renderer.?.init(.{ .gpa = std.heap.wasm_allocator, .io = .failing, .surface = canvasSurface(canvas, .{ 1, 1 }, 1) }, frames_text) catch |err| {
        renderer = null;
        last_error = err;
        return false;
    };
    attached_canvas = canvas;
    return true;
}

export fn zuiWebRoomForFont(count: usize) usize {
    const room = text.roomForFont(count) orelse return 0;
    return @intFromPtr(room.ptr);
}

export fn zuiWebAddTrueTypeFont(count: usize) i32 {
    const font = text.addTrueTypeFont(count) catch |err| {
        last_error = err;
        return -1;
    };
    stream.fingerprint = zui_wire.fingerprintOf(&text);
    return font;
}

export fn zuiWebGlyphOverflows() u32 {
    return if (renderer) |*drawing| drawing.glyphOverflows() else 0;
}

export fn zuiWebRoomFor(count: usize) usize {
    const room = stream.roomFor(count) catch |err| {
        last_error = err;
        return 0;
    };
    return @intFromPtr(room.ptr);
}

export fn zuiWebReceived(count: usize) void {
    stream.received(count);
}

export fn zuiWebNextFrame() i32 {
    newest_frame = (stream.nextFrame() catch |err| {
        last_error = err;
        return -1;
    }) orelse return 0;
    return 1;
}

export fn zuiWebFrameNumber() u64 {
    return if (newest_frame) |frame| frame.number else 0;
}

export fn zuiWebCommandCount() usize {
    return if (newest_frame) |frame| frame.commands().len else 0;
}

export fn zuiWebErrorName() [*:0]const u8 {
    return if (last_error) |err| @errorName(err) else "";
}

export fn zuiWebDrawNewestFrame() bool {
    const frame = newest_frame orelse return false;
    const drawing = &(renderer orelse return false);
    const params = frame.params;
    const pixel_size: [2]u32 = .{ pixelsOf(params.viewport[0] * params.scale[0] * params.zoom), pixelsOf(params.viewport[1] * params.scale[1] * params.zoom) };
    drawing.zuiSubmit(canvasSurface(attached_canvas, pixel_size, params.scale[0]), frame) catch |err| {
        last_error = err;
        return false;
    };
    return true;
}

export fn zuiWebLastFrameDraws() u32 {
    return if (renderer) |*drawing| drawing.lastFrame().draws else 0;
}

export fn zuiWebLastFrameUploadedBytes() usize {
    return if (renderer) |*drawing| drawing.lastFrame().bytes_uploaded else 0;
}

pub fn canvasSurface(canvas: u32, pixel_size: [2]u32, scale: f32) zui.Surface {
    return .{ .window = .main, .pixel_size = pixel_size, .scale = scale, .path = .{ .native_window = .{ .web = .{ .canvas = canvas } } } };
}

fn pixelsOf(physical: f32) u32 {
    return std.math.lossyCast(u32, @round(physical));
}

export fn zuiWebSceneOverflows() u32 {
    return if (renderer) |*drawing| drawing.sceneOverflows() else 0;
}

/// In CSS pixels, which are layout units at this client's zoom of 1.
export fn zuiWebMeasure(width: f32, height: f32, scale: f32) void {
    records.measure(.{ width, height }, scale);
}

export fn zuiWebPointerDown(browser_pointer_id: u32, browser_kind: u32, browser_button: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) void {
    const pressed = browser_input.button(browser_button) orelse return;
    records.builder.append(.{ .pointer_down = .{ .pointer = pointer(browser_pointer_id, browser_kind, x, y, browser_buttons, modifier_bits, pressure, tilt_x, tilt_y, twist, contact_width, contact_height, at_milliseconds), .button = pressed } });
}

export fn zuiWebPointerUp(browser_pointer_id: u32, browser_kind: u32, browser_button: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) void {
    const released = browser_input.button(browser_button) orelse return;
    records.builder.append(.{ .pointer_up = .{ .pointer = pointer(browser_pointer_id, browser_kind, x, y, browser_buttons, modifier_bits, pressure, tilt_x, tilt_y, twist, contact_width, contact_height, at_milliseconds), .button = released } });
}

export fn zuiWebPointerMove(browser_pointer_id: u32, browser_kind: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) void {
    records.builder.append(.{ .pointer_move = .{ .pointer = pointer(browser_pointer_id, browser_kind, x, y, browser_buttons, modifier_bits, pressure, tilt_x, tilt_y, twist, contact_width, contact_height, at_milliseconds) } });
}

export fn zuiWebPointerCancel(browser_pointer_id: u32, browser_kind: u32) void {
    records.builder.append(.{ .pointer_cancel = browser_input.pointerId(browser_input.pointerKind(browser_kind), browser_pointer_id) });
}

export fn zuiWebPointerLeave(browser_pointer_id: u32, browser_kind: u32) void {
    records.builder.append(.{ .pointer_leave = browser_input.pointerId(browser_input.pointerKind(browser_kind), browser_pointer_id) });
}

fn pointer(browser_pointer_id: u32, browser_kind: u32, x: f32, y: f32, browser_buttons: u32, modifier_bits: u32, pressure: f32, tilt_x: f32, tilt_y: f32, twist: f32, contact_width: f32, contact_height: f32, at_milliseconds: f64) zui.Pointer {
    return browser_input.pointer(.{ .id = browser_pointer_id, .kind = browser_kind, .position = .{ x, y }, .buttons = browser_buttons, .modifier_bits = modifier_bits, .pressure = pressure, .tilt_degrees = .{ tilt_x, tilt_y }, .twist_degrees = twist, .contact_css_pixels = .{ contact_width, contact_height }, .at_milliseconds = at_milliseconds });
}

export fn zuiWebWheel(x: f32, y: f32, delta_x: f32, delta_y: f32, browser_delta_mode: u32, modifier_bits: u32, at_milliseconds: f64) void {
    records.builder.append(.{ .wheel = browser_input.wheel(.{ x, y }, .{ delta_x, delta_y }, browser_delta_mode, modifier_bits, at_milliseconds) });
}

/// `key`, then `code` at `zuiWebKeyNameBytesMost`.
export fn zuiWebKeyNames() usize {
    return @intFromPtr(&key_names);
}

export fn zuiWebKeyNameBytesMost() usize {
    return key_name_bytes_most;
}

export fn zuiWebKey(down: bool, key_bytes: usize, code_bytes: usize, modifier_bits: u32, repeat: bool, at_milliseconds: f64) void {
    const key = key_names[0..@min(key_bytes, key_name_bytes_most)];
    const code = key_names[key_name_bytes_most..][0..@min(code_bytes, key_name_bytes_most)];
    const event = browser_input.keyEvent(key, code, modifier_bits, repeat, at_milliseconds);
    records.builder.append(if (down) .{ .key_down = event } else .{ .key_up = event });
}

export fn zuiWebTypedText() usize {
    return @intFromPtr(&typed_text);
}

export fn zuiWebTypedTextBytesMost() usize {
    return typed_text.len;
}

export fn zuiWebTyped(count: usize) void {
    records.builder.append(.{ .text = typed_text[0..@min(count, typed_text.len)] });
}

/// The text is the first `count` bytes at `zuiWebTypedText`.
export fn zuiWebCompose(field: u64, count: usize, caret: u32, replaces: bool, replace_start: u32, replace_end: u32, at_milliseconds: f64) void {
    const replace: ?[2]u32 = if (replaces) .{ replace_start, replace_end } else null;
    records.builder.append(.{ .composition = .{ .field = field, .text = typed_text[0..@min(count, typed_text.len)], .caret = caret, .replace = replace, .at = browser_input.instant(at_milliseconds) } });
}

/// The text is the first `count` bytes at `zuiWebTypedText`.
export fn zuiWebEditText(field: u64, revision: u32, count: usize, replace_start: u32, replace_end: u32, selection_anchor: u32, selection_active: u32, at_milliseconds: f64) void {
    records.builder.append(.{ .text_edit = .{ .field = field, .revision = revision, .replace = .{ replace_start, replace_end }, .text = typed_text[0..@min(count, typed_text.len)], .selection = .{ selection_anchor, selection_active }, .at = browser_input.instant(at_milliseconds) } });
}

export fn zuiWebDragOver(browser_phase: u32, kind_bits: u32, x: f32, y: f32, modifier_bits: u32, at_milliseconds: f64) void {
    const drag = browser_input.dragOver(browser_phase, kind_bits, .{ x, y }, modifier_bits, at_milliseconds) orelse return;
    records.builder.append(.{ .drag_over = drag });
}

export fn zuiWebDroppedData() usize {
    return @intFromPtr(&dropped_data);
}

export fn zuiWebDroppedDataBytesMost() usize {
    return dropped_data.len;
}

/// The first `count` of the drop's `whole_bytes` are at `zuiWebDroppedData`.
export fn zuiWebDropData(is_uri_list: bool, count: usize, whole_bytes: usize, x: f32, y: f32, at_milliseconds: f64) void {
    const data: browser_input.DroppedData = .{ .format = if (is_uri_list) .uri_list else .text, .utf8 = dropped_data[0..@min(count, dropped_data.len)], .whole_bytes = whole_bytes };
    const written = data.writeItems(&dropped_items);
    records.builder.dropped_text_bytes +|= std.math.lossyCast(u32, written.left_out_bytes);
    if (written.items.len != 0) records.builder.append(.{ .data_dropped = .{ .position = .{ x, y }, .items = written.items, .at = browser_input.instant(at_milliseconds) } });
}

export fn zuiWebPageShown(shown: bool) void {
    if (shown == page_shown) return;
    page_shown = shown;
    records.builder.append(.{ .lifecycle = if (shown) .foreground else .background });
}

export fn zuiWebTakeRecord(now_milliseconds: f64) i32 {
    const taken = records.take(browser_input.instant(now_milliseconds)) catch |err| {
        last_error = err;
        return -1;
    };
    const bytes = taken orelse return 0;
    taken_record = bytes;
    return @intCast(bytes.len);
}

export fn zuiWebRecordBytes() usize {
    return @intFromPtr(taken_record.ptr);
}

export fn zuiWebDroppedEvents() u32 {
    return records.dropped_events;
}

export fn zuiWebCursorName() [*:0]const u8 {
    const requests = if (newest_frame) |frame| frame.requests() else zui.HostRequests{};
    return browser_input.cursorName(requests.cursor);
}

/// Writes the newest frame's text-input session at `zuiWebTextInputJson`, and
/// returns its bytes, or 0 when the frame asks for no text input.
export fn zuiWebTextInput() usize {
    const frame = newest_frame orelse return 0;
    const session = frame.requests().text_input orelse return 0;
    return PageTextInput.writeJson(&text_input_json, session, 1).len;
}

export fn zuiWebTextInputJson() usize {
    return @intFromPtr(&text_input_json);
}
