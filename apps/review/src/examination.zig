const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_design = @import("zui_design");
const zui_glyphs = @import("zui_glyphs");
const zui_icons = @import("zui_icons");
const text_file = @import("text.zig");
const catalog_file = @import("catalog.zig");

/// Draws every optional command and corner shape on the pixel grid, so a
/// permutation hashes the same on every renderer.
pub const ExaminedRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
    pub const zui_commands: zui.CommandSet = .initFull();
    pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
    pub const MaterialHandle = struct { color: zui.Color };
    pub const glyph_placement: zui_glyphs.Placement = .pixel_grid;

    pub fn zuiSubmit(_: *ExaminedRenderer, _: zui.Surface, _: anytype) !void {}
};

/// A finding of the audit, with the color roles of the two colors it
/// measured when the permutation's tokens hold them, which name the token
/// to change.
pub const StoredFinding = struct {
    finding: zui_design.Finding,
    foreground_role: ?zui.design.ColorRole = null,
    background_role: ?zui.design.ColorRole = null,
};

pub const Result = struct {
    hash: u64 = 0,
    first_finding: u32 = 0,
    finding_count: u16 = 0,
    /// Past the room of the permutation or of the examination.
    findings_dropped: u16 = 0,
    diagnostics_ok: bool = true,
    /// Icons the permutation's frame asked for and had no font to draw.
    missing_icons: u8 = 0,

    pub fn failsAudit(result: Result) bool {
        return result.finding_count != 0 or result.findings_dropped != 0;
    }
};

/// Empty frames before each permutation, so no state of the one before it
/// reaches it.
pub const clearing_frames = 3;

/// Frames declared before the examined one, so what a frame places is
/// where the next aims.
pub const settling_frames = 3;

pub const findings_per_permutation = 32;

/// No motion, so overlays land in the frame they open, and the design's
/// own accent.
pub const pinned_environment = [_]zui.EnvironmentChange{ .{ .reduced_motion = true }, .{ .accent = null } };

pub fn environmentOf(axes: zui_design.Axes) [zui_design.Axes.environment_change_count + pinned_environment.len]zui.EnvironmentChange {
    return axes.environmentChanges() ++ pinned_environment;
}

/// Whether the review sets this kind of environment change on every permutation.
pub fn setsEnvironmentTag(tag: std.meta.Tag(zui.EnvironmentChange)) bool {
    for (environmentOf(.{})) |change| {
        if (std.meta.activeTag(change) == tag) return true;
    }
    return false;
}

pub fn designInFonts(design: zui.design.Design, fonts: anytype) zui.design.Design {
    var result = design;
    result.type.fonts = .{
        .regular = fontIndex(fonts.regular),
        .strong = fontIndex(fonts.bold),
        .monospace = fontIndex(fonts.mono),
        .icons = fontIndex(fonts.tabler_icons),
    };
    result.icons = zui_icons.tabler;
    return result;
}

fn fontIndex(font: anytype) u32 {
    return switch (@typeInfo(@TypeOf(font))) {
        .@"enum" => @intFromEnum(font),
        else => font,
    };
}

/// Keeps pointers into itself, so `init` it in place.
///
/// ```zig
/// const Examined = zui_review.Examination(Reviewed, zui_truetype.Text);
/// const examination = try gpa.create(Examined);
/// try examination.init(gpa, io, finding_room);
/// examination.examineAll(zui_design.default);
/// const stale = verdict.hash != examination.results[index].hash;
/// ```
pub fn Examination(comptime Reviewed: type, comptime FontSystem: type) type {
    return struct {
        const Self = @This();

        pub const Text = text_file.Text(FontSystem, ExaminedRenderer);
        pub const Ui = zui.Context(zui_app.contextConfig(ExaminedRenderer, .{ .Text = Text, .features = .{ .nested_corners = true } }));
        pub const Tokens = zui.design.Tokens(Ui, void);

        text: Text,
        ui: Ui,
        tokens: Tokens,
        results: [Reviewed.count]Result,
        finding_room: []StoredFinding,
        findings_kept: u32,
        findings_dropped: u32,
        /// Device pixels per layout unit.
        scale: f32,

        /// `finding_room` outlives the examination.
        pub fn init(examination: *Self, gpa: std.mem.Allocator, io: std.Io, finding_room: []StoredFinding) !void {
            examination.* = .{ .text = .{}, .ui = undefined, .tokens = .{}, .results = @splat(.{}), .finding_room = finding_room, .findings_kept = 0, .findings_dropped = 0, .scale = 1 };
            try examination.text.init();
            errdefer examination.text.deinit();
            examination.ui = try .init(gpa, io, &examination.text);
        }

        pub fn deinit(examination: *Self, gpa: std.mem.Allocator) void {
            examination.ui.deinit(gpa);
            examination.text.deinit();
        }

        pub fn examineAll(examination: *Self, design: zui.design.Design) void {
            examination.examineRange(design, 0, Reviewed.count, {});
        }

        /// Hands each examined frame to `painter.paint(index, frame)` before it
        /// is released, unless `painter` is `{}`.
        pub fn examineRange(examination: *Self, design: zui.design.Design, first: usize, end: usize, painter: anytype) void {
            examination.findings_kept = 0;
            examination.findings_dropped = 0;
            for (examination.results[0..first]) |*result| result.* = .{};
            for (examination.results[end..]) |*result| result.* = .{};
            const fonted = designInFonts(design, examination.text.fonts);
            for (first..end) |index| examination.examine(fonted, index, painter);
        }

        pub fn findingsOf(examination: *const Self, index: usize) []const StoredFinding {
            const result = examination.results[index];
            return examination.finding_room[result.first_finding..][0..result.finding_count];
        }

        pub fn missingIcons(examination: *const Self) u32 {
            var missing: u32 = 0;
            for (examination.results) |result| missing += result.missing_icons;
            return missing;
        }

        pub fn diagnosticsOk(examination: *const Self) bool {
            for (examination.results) |result| if (!result.diagnostics_ok) return false;
            return true;
        }

        fn examine(examination: *Self, design: zui.design.Design, index: usize, painter: anytype) void {
            const axes = Reviewed.permutation(index).axes;
            _ = zui_design.resolve(design, axes.preferences(design.factors, .{}), &examination.tokens);
            const frame = examination.settledFrame(index);
            defer examination.ui.release(frame);

            var room: [findings_per_permutation]zui_design.Finding = undefined;
            const findings = zui_design.audit(frame, .fromTokens(&examination.tokens, axes.contrast), &room);
            const result = &examination.results[index];
            result.* = .{
                .hash = zui_design.hashCommands(frame.commands(), frame.textDecorations()),
                .first_finding = examination.findings_kept,
                .findings_dropped = @intCast(@min(findings.dropped, std.math.maxInt(u16))),
                .diagnostics_ok = frame.diagnostics.ok(),
                .missing_icons = frame.diagnostics.missing_icons,
            };
            for (findings.slice()) |finding| {
                if (examination.findings_kept == examination.finding_room.len) {
                    examination.findings_dropped += 1;
                    result.findings_dropped +|= 1;
                    continue;
                }
                examination.finding_room[examination.findings_kept] = examination.stored(finding, axes.state);
                examination.findings_kept += 1;
                result.finding_count += 1;
            }
            if (@TypeOf(painter) != void) painter.paint(index, frame);
        }

        fn stored(examination: *const Self, finding: zui_design.Finding, state: zui.WidgetState) StoredFinding {
            var result: StoredFinding = .{ .finding = finding };
            switch (finding.measured) {
                .text_contrast, .focus_ring_contrast => |measured| {
                    result.foreground_role = roleOf(&examination.tokens, state, measured.foreground);
                    result.background_role = roleOf(&examination.tokens, state, measured.background);
                },
                else => {},
            }
            return result;
        }

        /// The caller releases the frame.
        fn settledFrame(examination: *Self, index: usize) *const Ui.Frame {
            const params: zui.FrameParams = .{ .now = .zero, .viewport = catalog_file.stage_size, .scale = @splat(examination.scale) };
            for (0..clearing_frames) |_| {
                examination.ui.beginFrame(&.{ .params = params });
                examination.ui.release(examination.ui.endFrame());
            }
            var events: [zui_design.Axes.environment_change_count + pinned_environment.len]zui.Event = undefined;
            for (environmentOf(Reviewed.permutation(index).axes), &events) |change, *event| event.* = .{ .environment = change };
            var frame: *const Ui.Frame = undefined;
            for (0..settling_frames) |settling| {
                examination.ui.beginFrame(&.{ .params = params, .events = if (settling == 0) &events else &.{} });
                Reviewed.openStage(&examination.ui, &examination.tokens, index);
                Reviewed.declare(&examination.ui, &examination.tokens, index);
                examination.ui.close();
                frame = examination.ui.endFrame();
                if (settling + 1 < settling_frames) examination.ui.release(frame);
            }
            return frame;
        }
    };
}

pub fn roleOf(tokens: anytype, state: zui.WidgetState, color: zui.Color) ?zui.design.ColorRole {
    for ([_]zui.WidgetState{ state, .idle }) |looked_in| {
        const colors = tokens.colors.get(looked_in);
        for (std.enums.values(zui.design.ColorRole)) |role| {
            if (std.meta.eql(encoded(colors.get(role)), color)) return role;
        }
    }
    return null;
}

fn encoded(color: anytype) zui.Color {
    return if (@TypeOf(color) == zui.Color) color else color.toColor();
}
