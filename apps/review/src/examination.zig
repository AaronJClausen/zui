const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_design = @import("zui_design");
const zui_glyphs = @import("zui_glyphs");
const text_file = @import("text.zig");
const catalog_file = @import("catalog.zig");

/// The renderer every permutation is examined for: one that draws every
/// optional command and corner shape on the pixel grid, so a permutation
/// hashes the same whichever renderer shows it.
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

/// What examining one permutation found: its command hash and where its
/// findings are kept.
pub const Result = struct {
    hash: u64 = 0,
    first_finding: u32 = 0,
    finding_count: u16 = 0,
    /// Found but past the room, in the permutation's own or in the
    /// examination's.
    findings_dropped: u16 = 0,
    diagnostics_ok: bool = true,

    /// True when the audit found anything, kept or not.
    pub fn failsAudit(result: Result) bool {
        return result.finding_count != 0 or result.findings_dropped != 0;
    }
};

/// The frames an examination declares before a permutation, empty, so
/// nothing a permutation before it left in the context's state reaches it.
pub const clearing_frames = 3;

/// The frames a permutation is declared for before its last is examined,
/// so what it places in one frame is where the next aims.
pub const settling_frames = 3;

/// The most findings one permutation keeps.
pub const findings_per_permutation = 32;

/// The environment every permutation's frames carry besides its own axes:
/// no motion, so every overlay lands in the frame it opens, and the
/// design's own accent.
pub const pinned_environment = [_]zui.EnvironmentChange{ .{ .reduced_motion = true }, .{ .accent = null } };

/// The changes that put a context in `axes`' environment.
pub fn environmentOf(axes: zui_design.Axes) [zui_design.Axes.environment_change_count + pinned_environment.len]zui.EnvironmentChange {
    return axes.environmentChanges() ++ pinned_environment;
}

/// `design` set in `fonts`, a review `Text`'s `fonts`.
pub fn designInFonts(design: zui.design.Design, fonts: anytype) zui.design.Design {
    var result = design;
    result.type.fonts = .{
        .regular = fontIndex(fonts.regular),
        .strong = fontIndex(fonts.bold),
        .monospace = fontIndex(fonts.mono),
    };
    return result;
}

fn fontIndex(font: anytype) u32 {
    return switch (@typeInfo(@TypeOf(font))) {
        .@"enum" => @intFromEnum(font),
        else => font,
    };
}

/// Every permutation of `Reviewed`, a `Catalog`, declared alone on the
/// stage in a context of its own, measured in `FontSystem`'s fonts: each
/// one's command hash and the audit's findings. It keeps pointers into
/// itself, so it is initialized where it stays, and allocates only at
/// `init`.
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
        pub const Ui = zui.Context(zui_app.contextConfig(ExaminedRenderer, .{ .Text = Text }));
        pub const Tokens = zui.design.Tokens(Ui, void);

        text: Text,
        ui: Ui,
        tokens: Tokens,
        results: [Reviewed.count]Result,
        finding_room: []StoredFinding,
        findings_kept: u32,
        /// Findings past `finding_room`, of every permutation.
        findings_dropped: u32,

        /// Adds the review's fonts and makes the context, keeping findings
        /// in `finding_room`, which outlives the examination.
        pub fn init(examination: *Self, gpa: std.mem.Allocator, io: std.Io, finding_room: []StoredFinding) !void {
            examination.* = .{ .text = .{}, .ui = undefined, .tokens = .{}, .results = @splat(.{}), .finding_room = finding_room, .findings_kept = 0, .findings_dropped = 0 };
            try examination.text.init();
            errdefer examination.text.deinit();
            examination.ui = try .init(gpa, io, &examination.text);
        }

        /// Frees the context and the fonts.
        pub fn deinit(examination: *Self, gpa: std.mem.Allocator) void {
            examination.ui.deinit(gpa);
            examination.text.deinit();
        }

        /// The application's design, set in the examination's fonts.
        pub fn designOf(examination: *const Self, design: zui.design.Design) zui.design.Design {
            return designInFonts(design, examination.text.fonts);
        }

        /// Examines every permutation under `design`, forgetting what an
        /// earlier examination found.
        pub fn examineAll(examination: *Self, design: zui.design.Design) void {
            examination.examineRange(design, 0, Reviewed.count, {});
        }

        /// Examines the permutations from `first` to before `end` under
        /// `design`, forgetting what an earlier examination found of every
        /// permutation, and hands each one's examined frame to
        /// `painter.paint(index, frame)` before it is released, unless
        /// `painter` is `{}`.
        pub fn examineRange(examination: *Self, design: zui.design.Design, first: usize, end: usize, painter: anytype) void {
            examination.findings_kept = 0;
            examination.findings_dropped = 0;
            for (examination.results[0..first]) |*result| result.* = .{};
            for (examination.results[end..]) |*result| result.* = .{};
            const fonted = examination.designOf(design);
            for (first..end) |index| examination.examine(fonted, index, painter);
        }

        /// The findings kept of permutation `index`.
        pub fn findingsOf(examination: *const Self, index: usize) []const StoredFinding {
            const result = examination.results[index];
            return examination.finding_room[result.first_finding..][0..result.finding_count];
        }

        /// True when no permutation's frame reported trouble in its
        /// `Diagnostics`.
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
                .hash = zui_design.hashCommands(frame.commands()),
                .first_finding = examination.findings_kept,
                .findings_dropped = @intCast(@min(findings.dropped, std.math.maxInt(u16))),
                .diagnostics_ok = frame.diagnostics.ok(),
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

        /// Declares `index`'s permutation for `settling_frames`, after
        /// `clearing_frames` with nothing in them; the caller releases the
        /// last.
        fn settledFrame(examination: *Self, index: usize) *const Ui.Frame {
            const params: zui.FrameParams = .{ .now = .zero, .viewport = catalog_file.stage_size };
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

/// The color role `tokens` draw `color` in, in `state` or at rest.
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
