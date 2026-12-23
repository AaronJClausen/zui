const std = @import("std");
const zui = @import("zui");
const callgrind = std.valgrind.callgrind;
const Io = std.Io;
const scenes = @import("scenes.zig");
const callgrind_counts = @import("zui_bench_callgrind_counts");

pub const Scenarios = .{ scenes.BoxTree, scenes.StaticBoxTree, scenes.TextWall, scenes.TextWallCold, scenes.SingleLineTexts, scenes.ChangingTexts, scenes.DeepTree, scenes.WideTree, scenes.DocumentsView, scenes.GridWithTooltip(.first), scenes.GridWithTooltip(.last), scenes.NestedOverlays, scenes.InteractiveBoxTree, scenes.PressedInteractiveBoxTree, scenes.ClickedInteractiveBoxTree, scenes.RenderedLabels, scenes.DeepTreeWithIdleSources, scenes.DeepTreeWithIdleAsyncSources, scenes.MessageLookups(false), scenes.MessageLookups(true), scenes.AtFractionalScale(scenes.BoxTree), scenes.AtFractionalScale(scenes.WideTree), scenes.AtFractionalScale(scenes.DocumentsView), scenes.AtFractionalScale(scenes.GridWithTooltip(.first)) };

pub const Phase = enum {
    /// `beginFrame` and the scene's declaration.
    declare,
    /// Layout and emission.
    endFrame,
    /// A renderer reading the commands.
    read,
};

pub fn hasPhase(comptime Scene: type, phase: Phase) bool {
    return phase != .read or @hasDecl(Scene, "readCommands");
}

/// Callgrind collects only while `phase` runs in the counted frames.
pub fn runCounted(comptime Scene: type, io: Io, gpa: std.mem.Allocator, phase: Phase) !void {
    const Ui = zui.Context(.{ .limits = Scene.limits, .Text = scenes.GlyphTableText, .Sources = if (@hasDecl(Scene, "Sources")) Scene.Sources else void });
    var text: scenes.GlyphTableText = .{};
    var ui = try Ui.init(gpa, io, &text);
    defer ui.deinit(gpa);

    var scene: Scene = .{};
    var sources: Ui.Sources = if (Ui.has_sources) .{} else {};
    if (@hasField(Scene, "sentences")) _ = scene.sentences.get();
    for (0..callgrind_counts.warmup_frames + callgrind_counts.counted_frames) |frame_index| {
        const counted = frame_index >= callgrind_counts.warmup_frames;
        const counting_declare = counted and phase == .declare;
        const counting_end_frame = counted and phase == .endFrame;
        const counting_read = counted and phase == .read;

        if (counting_declare) callgrind.toggleCollect();
        const record: Ui.FrameRecord = .{ .params = .{ .now = .zero, .viewport = .{ 1600, 1200 }, .scale = @splat(if (@hasDecl(Scene, "scale")) Scene.scale else 1) }, .events = scenes.eventsOf(&scene, frame_index) };
        if (Ui.has_sources) ui.beginFrame(&record, &sources) else ui.beginFrame(&record);
        scene.declare(&ui, frame_index);
        if (counting_declare) callgrind.toggleCollect();

        if (counting_end_frame) callgrind.toggleCollect();
        const frame = ui.endFrame();
        if (counting_end_frame) callgrind.toggleCollect();
        if (comptime @hasDecl(Scene, "readCommands")) {
            if (counting_read) callgrind.toggleCollect();
            scene.readCommands(frame.commands());
            if (counting_read) callgrind.toggleCollect();
        }
        ui.release(frame);
    }
}

pub fn main(init: std.process.Init) !void {
    return callgrind_counts.main(@This(), init);
}
