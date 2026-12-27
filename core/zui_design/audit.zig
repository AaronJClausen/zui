const std = @import("std");
const zui = @import("zui");
const contrast = @import("contrast.zig");
const color_adjustment = @import("color_adjustment.zig");
const over = contrast.over;
const contrastDialOf = @import("palette.zig").contrastDialOf;
const pins_file = @import("pins.zig");

const Rect = zui.Rect;
const WidgetState = zui.WidgetState;
const Unchecked = zui.design.Unchecked;

pub const Check = enum {
    /// A line of text against what is painted beneath its middle.
    text_contrast,
    /// A border in the focus ring's color against what is painted just
    /// outside and just inside it.
    focus_ring_contrast,
    /// An interactive element hit across less than the target floor on
    /// either axis.
    target_size,
    /// A line of text that runs past the side of the clip it is drawn in,
    /// where that clip does not scroll sideways.
    text_cut_short,
    /// Two interactive elements whose visible boxes overlap, in one
    /// floating layer, neither inside the other; hit regions grown past
    /// their boxes may overlap, since the nearer box takes the pointer.
    overlapping_controls,
    /// Two parts a component's `zuiDistinguish` pairs that are told apart
    /// in no color they draw under some simulated color vision.
    distinguish,
    /// A part that pads both axes whose larger padding is more than
    /// `widest_padding_ratio` times its smaller.
    padding_balance,
    /// Parts designed equal or aligned that are drawn a device pixel or more
    /// apart, which `auditAlignment` takes from a query of the drawn frame.
    misalignment,
};

/// What two parts, or the two sides of one, are designed to share and do
/// not, each as `zui_testing.MisplacementKind` has it.
pub const Misalignment = enum { inset, centering, floating_centering, gap, size, edge, ink, baseline, label_edge, row_middle, overflow };

/// How many times the larger of a part's horizontal and vertical padding
/// may exceed the smaller.
pub const widest_padding_ratio: f32 = 2;

/// The horizontal and vertical tiers of each part of zui_widgets that pads
/// both axes by tiers that differ, which a design's spacing table keeps
/// within `widest_padding_ratio` at every step.
pub const unequal_container_paddings = [_][2]zui.design.Space{
    .{ .s, .xs },
    .{ .m, .s },
    .{ .l, .m },
    .{ .xl, .xxl },
};

/// Whether `horizontal` and `vertical` are within `widest_padding_ratio`
/// of each other.
pub fn paddingIsBalanced(horizontal: f32, vertical: f32) bool {
    const ratio_tolerance = 1.0001;
    return @max(horizontal, vertical) <= @min(horizontal, vertical) * widest_padding_ratio * ratio_tolerance;
}

pub const every_check: std.EnumSet(Check) = .initFull();

pub const MeasuredContrast = struct {
    measured: contrast.Contrast,
    target: contrast.Target,
    /// As drawn, over the background when it is translucent.
    foreground: zui.Color,
    background: zui.Color,
};

pub const Measured = union(Check) {
    text_contrast: MeasuredContrast,
    focus_ring_contrast: MeasuredContrast,
    target_size: struct { size: [2]f32, floor: f32 },
    text_cut_short: struct {
        line: u32,
        line_width: f32,
        /// How much of the line lies inside its clip.
        shown_width: f32,
    },
    overlapping_controls: struct {
        other_element: u32,
        other_id: u64,
        overlap: Rect,
    },
    distinguish: struct {
        component: []const u8,
        first_part: []const u8,
        first_state: WidgetState,
        second_part: []const u8,
        second_state: WidgetState,
        deficiency: color_adjustment.Deficiency,
        lightness_difference: f32,
        least: f32,
    },
    padding_balance: struct {
        component: []const u8,
        part: []const u8,
        horizontal: f32,
        vertical: f32,
    },
    misalignment: struct {
        kind: Misalignment,
        axis: zui.Axis,
        /// The part it should agree with; null for the viewport.
        other_element: ?u32,
        other_id: u64,
        /// The two lengths or places that should be equal, in device pixels.
        drawn: [2]f32,
    },
};

pub const Finding = struct {
    /// The element's index in the frame, as `Frame.inspect` takes it; null
    /// for a `distinguish` or `padding_balance` finding, which is of a
    /// component's appearance.
    element: ?u32,
    /// The element's id hash, as its commands carry it.
    id: u64 = 0,
    measured: Measured,

    pub fn check(self: Finding) Check {
        return self.measured;
    }
};

pub const Findings = struct {
    room: []Finding,
    kept_count: u32 = 0,
    /// Found but not kept, past the room.
    dropped: u32 = 0,

    pub fn init(room: []Finding) Findings {
        return .{ .room = room };
    }

    pub fn record(self: *Findings, finding: Finding) void {
        if (self.kept_count == self.room.len) {
            self.dropped += 1;
            return;
        }
        self.room[self.kept_count] = finding;
        self.kept_count += 1;
    }

    pub fn slice(self: *const Findings) []const Finding {
        return self.room[0..self.kept_count];
    }

    pub fn isEmpty(self: *const Findings) bool {
        return self.kept_count == 0 and self.dropped == 0;
    }

    /// How many kept findings are of `check`.
    pub fn countOf(self: *const Findings, check: Check) usize {
        var count: usize = 0;
        for (self.slice()) |finding| count += @intFromBool(finding.check() == check);
        return count;
    }
};

/// A contrast the audit could not measure, because what lies beneath it is
/// an image, a stream, a material or a custom payload that declares no
/// color it stands for.
pub const Unmeasured = struct {
    /// The element's index in the frame, as `Frame.inspect` takes it.
    element: ?u32,
    /// The element's id hash, as its commands carry it.
    id: u64,
    /// `text_contrast` or `focus_ring_contrast`.
    check: Check,
};

/// The elements an audit could not measure, kept in its caller's room, and
/// a count of the rest.
pub const Unmeasureds = Listing(Unmeasured);

/// A text or focus ring drawn in, or over, a color marked `.unchecked`,
/// which fails nothing.
pub const UncheckedDrawing = struct {
    /// The element's index in the frame, as `Frame.inspect` takes it.
    element: u32,
    /// The element's id hash, as its commands carry it.
    id: u64,
    /// `text_contrast` or `focus_ring_contrast`.
    check: Check,
    mark: Mark,
    /// Null over something that declares no color it stands for.
    measured: ?MeasuredContrast,

    /// Where the color was marked, and why.
    pub const Mark = struct {
        /// The type name of the component whose part it is; null for a pin.
        component: ?[]const u8,
        /// The part, or the role pinned.
        name: []const u8,
        reason: []const u8,
    };
};

/// The unchecked drawings an audit kept in its caller's room, and a count
/// of the rest.
pub const UncheckedDrawings = Listing(UncheckedDrawing);

fn Listing(comptime Item: type) type {
    return struct {
        const Self = @This();

        room: []Item,
        kept_count: u32 = 0,
        /// Found but not kept, past the room.
        dropped: u32 = 0,

        pub fn init(room: []Item) Self {
            return .{ .room = room };
        }

        pub fn record(self: *Self, item: Item) void {
            if (self.kept_count == self.room.len) {
                self.dropped += 1;
                return;
            }
            self.room[self.kept_count] = item;
            self.kept_count += 1;
        }

        pub fn slice(self: *const Self) []const Item {
            return self.room[0..self.kept_count];
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.kept_count == 0 and self.dropped == 0;
        }
    };
}

/// The colors a component or a design marks `.unchecked`, and the element
/// they are drawn in. The same color outside that element still fails.
/// Inside it a frame does not tell a marked text from another in the same
/// color, so name the smallest element that holds the marked ones.
///
/// ```zig
/// options.unchecked = &.{
///     .ofComponent(BrandBadge, ids.badge),
///     .ofPins(app.design, .light, ids.page),
/// };
/// ```
pub const UncheckedScope = struct {
    within: zui.Id,
    colors: Colors,

    pub const Colors = union(enum) {
        component: struct { name: []const u8, parts: []const PartColor },
        pins: struct { design_pins: []const zui.design.Pin, theme: zui.Environment.Theme },
    };

    pub const PartColor = struct { part: []const u8, unchecked: Unchecked };

    /// The raw colors of `Component`'s `zuiAppearance`.
    pub fn ofComponent(comptime Component: type, within: zui.Id) UncheckedScope {
        return .{ .within = within, .colors = .{ .component = .{ .name = @typeName(Component), .parts = comptime partColorsOf(Component) } } };
    }

    /// The `.unchecked` pins of `resolved_design` in the theme it was
    /// resolved in.
    pub fn ofPins(resolved_design: zui.design.Design, theme: zui.Environment.Theme, within: zui.Id) UncheckedScope {
        return .{ .within = within, .colors = .{ .pins = .{ .design_pins = resolved_design.pins, .theme = theme } } };
    }

    fn partColorsOf(comptime Component: type) []const PartColor {
        var colors: []const PartColor = &.{};
        for (Component.zuiAppearance.unchecked_colors) |marked| {
            colors = colors ++ .{PartColor{ .part = @tagName(marked.part), .unchecked = marked.unchecked }};
        }
        return colors;
    }

    fn markOf(self: UncheckedScope, color: zui.Color) ?UncheckedDrawing.Mark {
        switch (self.colors) {
            .component => |component| for (component.parts) |marked| {
                if (marked.unchecked.color.eql(color)) return .{ .component = component.name, .name = marked.part, .reason = marked.unchecked.reason };
            },
            .pins => |pins| {
                var unchecked: pins_file.UncheckedPins = .{ .pins = pins.design_pins };
                while (unchecked.next()) |pin| {
                    if (pin.theme == pins.theme and pin.unchecked.color.eql(color)) return .{ .component = null, .name = pin.role, .reason = pin.unchecked.reason };
                }
            },
        }
        return null;
    }
};

/// What `auditListing` and `auditListingUnmeasured` return.
pub const AuditResult = struct {
    findings: Findings,
    unmeasured: Unmeasureds,
    unchecked: UncheckedDrawings,
};

/// Where `auditListing` keeps what it lists. A list given no room is only
/// counted, as dropped.
pub const Rooms = struct {
    findings: []Finding,
    unmeasured: []Unmeasured = &.{},
    unchecked: []UncheckedDrawing = &.{},
};

pub const Options = struct {
    checks: std.EnumSet(Check) = every_check,
    /// What is beneath every command: the color the renderer clears to.
    page_background: zui.Color,
    /// In place of `page_background`, what the system's material may come to
    /// where the window lets it through, black to white for any desktop.
    page_stands_for: ?zui.ColorRange = null,
    /// The contrast dial the targets are taken at, from 0, normal
    /// contrast's, to 1, high contrast's.
    contrast: f32 = 0,
    /// Text this size and larger is held to the large text's target.
    large_text_size: f32 = 18,
    /// The least width and height of an interactive element.
    target_floor: f32 = 24,
    /// A border drawn in this color is a focus ring; null checks none.
    focus_ring_color: ?zui.Color = null,
    /// Text and focus rings in or over these colors are listed by
    /// `auditListing` and fail nothing.
    unchecked: []const UncheckedScope = &.{},

    /// The page, the focus ring, the floor and the large text's size of
    /// `tokens`, a `*const zui.design.Tokens(Ui, ExtraRoles)`, at one end
    /// of the contrast dial.
    ///
    /// ```zig
    /// const findings = zui_design.audit(frame, .fromTokens(&tokens, permutation.axes.contrast), &room);
    /// ```
    pub fn fromTokens(tokens: anytype, contrast_end: zui.Environment.Contrast) Options {
        return .fromTokensAt(tokens, contrastDialOf(contrast_end));
    }

    /// As `fromTokens`, at any position of the contrast dial.
    ///
    /// ```zig
    /// var room: [64]zui_design.Finding = undefined;
    /// const findings = zui_design.audit(frame, .fromTokensAt(&app.tokens, preferences.contrast), &room);
    /// ```
    pub fn fromTokensAt(tokens: anytype, contrast_dial: f32) Options {
        return .{
            .page_background = encodedColor(tokens.colors.get(.idle).get(.background)),
            .contrast = contrast_dial,
            .large_text_size = tokens.text_styles.get(.title).size,
            .target_floor = tokens.target_floors.get(.pointer),
            .focus_ring_color = encodedColor(tokens.colors.get(.focused).get(.focus)),
        };
    }
};

pub fn audit(frame: anytype, options: Options, room: []Finding) Findings {
    return auditListing(frame, options, .{ .findings = room }).findings;
}

/// As `audit`, and lists in `unmeasured_room` each text and focus ring over
/// something that declares no color it stands for, so that no findings is
/// not mistaken for everything measured.
///
/// ```zig
/// var room: [64]zui_design.Finding = undefined;
/// var unmeasured_room: [16]zui_design.Unmeasured = undefined;
/// const result = zui_design.auditListingUnmeasured(frame, options, &room, &unmeasured_room);
/// ```
pub fn auditListingUnmeasured(frame: anytype, options: Options, room: []Finding, unmeasured_room: []Unmeasured) AuditResult {
    return auditListing(frame, options, .{ .findings = room, .unmeasured = unmeasured_room });
}

/// As `auditListingUnmeasured`, and lists each text and focus ring in or
/// over a color of `options.unchecked`, with the reason it was marked.
///
/// ```zig
/// var room: [64]zui_design.Finding = undefined;
/// var unchecked_room: [16]zui_design.UncheckedDrawing = undefined;
/// options.unchecked = &.{.ofComponent(BrandBadge, ids.badge)};
/// const result = zui_design.auditListing(frame, options, .{ .findings = &room, .unchecked = &unchecked_room });
/// for (result.unchecked.slice()) |drawing| log.info("{s} is drawn as given: {s}", .{ drawing.mark.name, drawing.mark.reason });
/// ```
pub fn auditListing(frame: anytype, options: Options, rooms: Rooms) AuditResult {
    var result: AuditResult = .{ .findings = .init(rooms.findings), .unmeasured = .init(rooms.unmeasured), .unchecked = .init(rooms.unchecked) };
    const commands = frame.commands();
    if (options.checks.contains(.text_contrast) or options.checks.contains(.focus_ring_contrast)) checkContrasts(frame, commands, options, &result);
    if (options.checks.contains(.target_size)) checkTargetSizes(frame, options, &result.findings);
    if (options.checks.contains(.text_cut_short)) checkTextCutShort(frame, commands, &result.findings);
    if (options.checks.contains(.overlapping_controls)) checkOverlaps(frame, &result.findings);
    return result;
}

fn encodedColor(color: anytype) zui.Color {
    return if (@TypeOf(color) == zui.Color) color else color.toColor();
}

fn tagIs(comptime tag: anytype, comptime name: []const u8) bool {
    return comptime std.mem.eql(u8, @tagName(tag), name);
}

/// The mark on `foreground`, or else on `background`, that holds at `element`.
fn markAt(frame: anytype, options: Options, element: ?u32, foreground: zui.Color, background: ?zui.Color) ?UncheckedDrawing.Mark {
    const drawn_at = element orelse return null;
    for ([_]?zui.Color{ foreground, background }) |given| {
        const color = given orelse continue;
        for (options.unchecked) |scope| {
            const mark = scope.markOf(color) orelse continue;
            if (isWithin(frame, drawn_at, scope.within)) return mark;
        }
    }
    return null;
}

fn isWithin(frame: anytype, element: u32, ancestor_id: zui.Id) bool {
    const ancestor = frame.lookup(ancestor_id.hash) orelse return false;
    return element >= ancestor and element < frame.inspect(ancestor).subtree_end;
}

fn checkContrasts(frame: anytype, commands: anytype, options: Options, result: *AuditResult) void {
    var transform_depth: u32 = 0;
    var last_text_reported: ?u64 = null;
    var last_text_unmeasured: ?u64 = null;
    var last_text_unchecked: ?u64 = null;
    var cursor: u32 = 0;
    for (commands, 0..) |command, index| switch (command.payload) {
        inline else => |payload, tag| {
            if (comptime tagIs(tag, "transform_begin")) transform_depth += 1;
            if (comptime tagIs(tag, "transform_end")) transform_depth -|= 1;
            if (comptime tagIs(tag, "text")) {
                const element = elementOf(frame, command.id, &cursor);
                const disabled = if (element) |found| isDisabledAt(frame, found) else false;
                if (options.checks.contains(.text_contrast) and transform_depth == 0 and last_text_reported != command.id and !disabled) {
                    const large = payload.style.size >= options.large_text_size;
                    const tier: contrast.Tier = if (large) .large_text else .text;
                    const text_color = encodedColor(payload.style.color);
                    const against_beneath = measuredAgainstBeneath(frame, commands, index, middleOf(command.bounds), text_color, tier.target(options.contrast), pageOf(options));
                    if (markAt(frame, options, element, text_color, if (against_beneath) |measured| measured.background else null)) |mark| {
                        if (last_text_unchecked != command.id) {
                            result.unchecked.record(.{ .element = element.?, .id = command.id, .check = .text_contrast, .mark = mark, .measured = against_beneath });
                            last_text_unchecked = command.id;
                        }
                    } else if (against_beneath) |measured| {
                        if (!measured.measured.meets(measured.target)) {
                            result.findings.record(.{ .element = element, .id = command.id, .measured = .{ .text_contrast = measured } });
                            last_text_reported = command.id;
                        }
                    } else if (last_text_unmeasured != command.id) {
                        result.unmeasured.record(.{ .element = element, .id = command.id, .check = .text_contrast });
                        last_text_unmeasured = command.id;
                    }
                }
            }
            if (comptime tagIs(tag, "border")) {
                if (options.focus_ring_color) |ring_color| {
                    if (options.checks.contains(.focus_ring_contrast) and transform_depth == 0 and encodedColor(payload.color).eql(ring_color)) {
                        checkFocusRing(frame, commands, index, elementOf(frame, command.id, &cursor), command.id, command.bounds, payload.widths, ring_color, options, result);
                    }
                }
            }
        },
    };
}

fn checkFocusRing(frame: anytype, commands: anytype, index: usize, element: ?u32, id: u64, bounds: Rect, widths: zui.Edges, ring_color: zui.Color, options: Options, result: *AuditResult) void {
    const middle_y = bounds.y + bounds.height / 2;
    const just_outside: [2]f32 = .{ bounds.x - 1, middle_y };
    const just_inside: [2]f32 = .{ bounds.x + widths.left + 1, middle_y };
    const target = contrast.Tier.non_text.target(options.contrast);
    var weakest: ?MeasuredContrast = null;
    var any_unmeasured = false;
    var unchecked: ?UncheckedDrawing = null;
    for ([_][2]f32{ just_outside, just_inside }) |point| {
        const against_beneath = measuredAgainstBeneath(frame, commands, index, point, ring_color, target, pageOf(options));
        if (markAt(frame, options, element, ring_color, if (against_beneath) |measured| measured.background else null)) |mark| {
            if (unchecked == null) unchecked = .{ .element = element.?, .id = id, .check = .focus_ring_contrast, .mark = mark, .measured = against_beneath };
            continue;
        }
        const measured = against_beneath orelse {
            any_unmeasured = true;
            continue;
        };
        if (weakest == null or @abs(measured.measured.lightness_contrast) < @abs(weakest.?.measured.lightness_contrast)) weakest = measured;
    }
    if (unchecked) |drawing| result.unchecked.record(drawing);
    if (any_unmeasured) result.unmeasured.record(.{ .element = element, .id = id, .check = .focus_ring_contrast });
    const found = weakest orelse return;
    if (!found.measured.meets(found.target)) result.findings.record(.{ .element = element, .id = id, .measured = .{ .focus_ring_contrast = found } });
}

fn pageOf(options: Options) Beneath {
    const range = options.page_stands_for orelse return .only(options.page_background);
    return .{ .darkest = range.darkest, .lightest = range.lightest };
}

fn middleOf(bounds: Rect) [2]f32 {
    return .{ bounds.x + bounds.width / 2, bounds.y + bounds.height / 2 };
}

fn measuredAgainstBeneath(frame: anytype, commands: anytype, before: usize, point: [2]f32, foreground: zui.Color, target: contrast.Target, page: Beneath) ?MeasuredContrast {
    const beneath = paintedBeneath(frame, commands, before, point, page) orelse return null;
    const against_darkest = measuredOver(foreground, beneath.darkest, target);
    const against_lightest = measuredOver(foreground, beneath.lightest, target);
    if (!against_darkest.measured.meets(target) and !against_lightest.measured.meets(target)) {
        return if (@abs(against_lightest.measured.lightness_contrast) < @abs(against_darkest.measured.lightness_contrast)) against_lightest else against_darkest;
    }
    return if (against_darkest.measured.meets(target)) against_lightest else against_darkest;
}

fn measuredOver(foreground: zui.Color, background: zui.Color, target: contrast.Target) MeasuredContrast {
    const drawn = over(foreground, background);
    return .{ .measured = .of(drawn, background), .target = target, .foreground = drawn, .background = background };
}

/// What lies beneath a point: one color, or the darkest and the lightest of
/// what something there stands for.
const Beneath = struct {
    darkest: zui.Color,
    lightest: zui.Color,

    fn only(color: zui.Color) Beneath {
        return .{ .darkest = color, .lightest = color };
    }
};

const Paint = union(enum) {
    nothing,
    color: zui.Color,
    stands_for: Beneath,
    unknown,
};

/// More translucent layers than this over one point are blended as if
/// the deepest were opaque.
const max_translucent_layers = 8;
/// Clips deeper than this are taken to hide what they hold.
const max_clip_depth = 64;

fn paintedBeneath(frame: anytype, commands: anytype, before: usize, point: [2]f32, page: Beneath) ?Beneath {
    var layers: [max_translucent_layers]zui.Color = undefined;
    var layer_count: usize = 0;
    var clips: [max_clip_depth]Rect = undefined;
    var clip_depth: usize = 0;
    var clips_past_depth: usize = 0;
    var transforms_entered: u32 = 0;
    var base: Beneath = page;
    var index = before;
    walk: while (index > 0) {
        index -= 1;
        const command = commands[index];
        switch (command.payload) {
            inline else => |payload, tag| {
                if (comptime tagIs(tag, "clip_end")) {
                    if (clip_depth < max_clip_depth) {
                        clips[clip_depth] = command.bounds;
                        clip_depth += 1;
                    } else clips_past_depth += 1;
                    continue :walk;
                }
                if (comptime tagIs(tag, "clip_begin")) {
                    if (clips_past_depth > 0) {
                        clips_past_depth -= 1;
                    } else if (clip_depth > 0) clip_depth -= 1;
                    continue :walk;
                }
                if (comptime tagIs(tag, "transform_end")) transforms_entered += 1;
                if (comptime tagIs(tag, "transform_begin")) transforms_entered -|= 1;
                const hidden = transforms_entered > 0 or clips_past_depth > 0 or
                    (clip_depth > 0 and !clips[clip_depth - 1].contains(point));
                if (hidden) continue :walk;
                switch (paintOf(tag, payload, frame, command.id, command.bounds, point)) {
                    .nothing => {},
                    .unknown => return null,
                    .stands_for => |range| {
                        base = range;
                        break :walk;
                    },
                    .color => |color| {
                        if (color.a == 255 or layer_count == max_translucent_layers) {
                            base = .only(color);
                            base.darkest.a = 255;
                            base.lightest.a = 255;
                            break :walk;
                        }
                        layers[layer_count] = color;
                        layer_count += 1;
                    },
                }
            },
        }
    }
    var blended = base;
    while (layer_count > 0) {
        layer_count -= 1;
        blended.darkest = over(layers[layer_count], blended.darkest);
        blended.lightest = over(layers[layer_count], blended.lightest);
    }
    return blended;
}

fn paintOf(comptime tag: anytype, payload: anytype, frame: anytype, id: u64, bounds: Rect, point: [2]f32) Paint {
    if (!bounds.contains(point)) return .nothing;
    if (comptime tagIs(tag, "rectangle")) return .{ .color = encodedColor(payload.color) };
    if (comptime tagIs(tag, "border")) {
        const widths = payload.widths;
        const inner: Rect = .{
            .x = bounds.x + widths.left,
            .y = bounds.y + widths.top,
            .width = bounds.width - widths.left - widths.right,
            .height = bounds.height - widths.top - widths.bottom,
        };
        return if (inner.contains(point)) .nothing else .{ .color = encodedColor(payload.color) };
    }
    if (comptime tagIs(tag, "gradient")) return .{ .color = encodedColor(payload.colorAt(bounds, point)) };
    if (comptime tagIs(tag, "backdrop_blur")) return .{ .color = encodedColor(payload.tint) };
    if (comptime tagIs(tag, "image") or tagIs(tag, "stream") or tagIs(tag, "material")) {
        const range = standsForOf(tag, frame, id) orelse return .unknown;
        return .{ .stands_for = .{ .darkest = range.darkest, .lightest = range.lightest } };
    }
    if (comptime tagIs(tag, "custom")) return .unknown;
    return .nothing;
}

/// The colors the element of `id` declares it stands for, if any, from its
/// image, stream or decoration.
fn standsForOf(comptime tag: anytype, frame: anytype, id: u64) ?zui.ColorRange {
    var cursor: u32 = 0;
    const element = elementOf(frame, id, &cursor) orelse return null;
    if (comptime tagIs(tag, "image")) {
        if (frame.kindOf(@intCast(element)) != .image) return null;
        return rangeOf(frame.imageOf(@intCast(element)).stands_for);
    }
    if (comptime tagIs(tag, "stream")) {
        if (frame.kindOf(@intCast(element)) != .stream) return null;
        return rangeOf(frame.streamOf(@intCast(element)).stands_for);
    }
    const decoration = frame.decorationOf(@intCast(element)) orelse return null;
    return rangeOf(decoration.material_stands_for);
}

fn rangeOf(declared: anytype) ?zui.ColorRange {
    const range = declared orelse return null;
    return .{ .darkest = encodedColor(range.darkest), .lightest = encodedColor(range.lightest) };
}

/// Commands come in nearly declaration order, so a search by id starts at
/// `cursor`, where the last was found.
fn elementOf(frame: anytype, id: u64, cursor: *u32) ?u32 {
    if (frame.lookup(id)) |index| return index;
    const element_count: u32 = frame.elementCount();
    var index = cursor.*;
    for (0..element_count) |_| {
        if (index >= element_count) index = 0;
        if (frame.inspect(@intCast(index)).id == id) {
            cursor.* = index;
            return index;
        }
        index += 1;
    }
    return null;
}

fn isDisabledAt(frame: anytype, element: anytype) bool {
    var current: @TypeOf(frame.elementCount()) = @intCast(element);
    while (true) {
        const view = frame.inspect(current);
        if (view.flags.disabled) return true;
        current = view.parent orelse return false;
    }
}

fn checkTargetSizes(frame: anytype, options: Options, findings: *Findings) void {
    const element_count = frame.elementCount();
    for (0..element_count) |element_index| {
        const element: @TypeOf(element_count) = @intCast(element_index);
        const view = frame.inspect(element);
        if (!view.flags.interactive or isDisabledAt(frame, element)) continue;
        if (visibleRectOf(frame, element).isEmpty()) continue;
        const size: [2]f32 = .{ view.hit_rect.width, view.hit_rect.height };
        if (size[0] + size_tolerance >= options.target_floor and size[1] + size_tolerance >= options.target_floor) continue;
        findings.record(.{ .element = element, .id = view.id, .measured = .{ .target_size = .{ .size = size, .floor = options.target_floor } } });
    }
}

/// Pixel snapping moves an edge by under one.
const size_tolerance = 0.5;

fn visibleRectOf(frame: anytype, element: anytype) Rect {
    var visible = frame.inspect(element).rect;
    var current = element;
    while (true) {
        const view = frame.inspect(current);
        if (view.flags.floating and !view.flags.clips_to_target) return visible;
        const parent = view.parent orelse return visible;
        const parent_view = frame.inspect(parent);
        if (parent_view.flags.clip_x) visible = clippedOnAxis(visible, parent_view.rect, .x);
        if (parent_view.flags.clip_y) visible = clippedOnAxis(visible, parent_view.rect, .y);
        current = parent;
    }
}

fn clippedOnAxis(rect: Rect, clip: Rect, axis: enum { x, y }) Rect {
    var clipped = rect;
    switch (axis) {
        .x => {
            const left = @max(rect.x, clip.x);
            const right = @min(rect.x + rect.width, clip.x + clip.width);
            clipped.x = left;
            clipped.width = @max(0, right - left);
        },
        .y => {
            const top = @max(rect.y, clip.y);
            const bottom = @min(rect.y + rect.height, clip.y + clip.height);
            clipped.y = top;
            clipped.height = @max(0, bottom - top);
        },
    }
    return clipped;
}

fn floatingLayerOf(frame: anytype, element: anytype) ?@TypeOf(element) {
    var current = element;
    while (true) {
        const view = frame.inspect(current);
        if (view.flags.floating) return current;
        current = view.parent orelse return null;
    }
}

fn checkOverlaps(frame: anytype, findings: *Findings) void {
    const element_count = frame.elementCount();
    for (0..element_count) |first_index| {
        const first: @TypeOf(element_count) = @intCast(first_index);
        const first_view = frame.inspect(first);
        if (!first_view.flags.interactive or isDisabledAt(frame, first)) continue;
        const first_visible = visibleRectOf(frame, first);
        if (first_visible.isEmpty()) continue;
        const first_layer = floatingLayerOf(frame, first);
        var second = first_view.subtree_end;
        while (second < element_count) : (second += 1) {
            const second_view = frame.inspect(second);
            if (!second_view.flags.interactive or !overlapsEnough(first_visible, second_view.rect)) continue;
            if (isDisabledAt(frame, second) or floatingLayerOf(frame, second) != first_layer) continue;
            const overlap = first_visible.intersect(visibleRectOf(frame, second));
            if (!overlapsEnough(first_visible, overlap)) continue;
            findings.record(.{ .element = first, .id = first_view.id, .measured = .{ .overlapping_controls = .{ .other_element = second, .other_id = second_view.id, .overlap = overlap } } });
        }
    }
}

fn checkTextCutShort(frame: anytype, commands: anytype, findings: *Findings) void {
    var clips: [max_clip_depth]Rect = undefined;
    var clips_scrolling_sideways: u64 = 0;
    var clip_depth: usize = 0;
    var clips_past_depth: usize = 0;
    var last_reported: ?u64 = null;
    var cursor: u32 = 0;
    var clip_cursor: u32 = 0;
    for (commands) |command| switch (command.payload) {
        inline else => |payload, tag| {
            if (comptime tagIs(tag, "clip_begin")) {
                if (clip_depth < max_clip_depth) {
                    clips[clip_depth] = payload;
                    const bit = @as(u64, 1) << @intCast(clip_depth);
                    clips_scrolling_sideways = if (scrollsSideways(frame, command.id, &clip_cursor)) clips_scrolling_sideways | bit else clips_scrolling_sideways & ~bit;
                    clip_depth += 1;
                } else clips_past_depth += 1;
            }
            if (comptime tagIs(tag, "clip_end")) {
                if (clips_past_depth > 0) {
                    clips_past_depth -= 1;
                } else clip_depth -|= 1;
            }
            if (comptime tagIs(tag, "text")) {
                const inside_sideways_scroll = clip_depth > 0 and clips_scrolling_sideways & lowBits(clip_depth) != 0;
                if (clip_depth > 0 and clips_past_depth == 0 and !inside_sideways_scroll and last_reported != command.id) {
                    const clip = clips[clip_depth - 1];
                    const line = command.bounds;
                    const runs_past = line.x < clip.x - size_tolerance or line.x + line.width > clip.x + clip.width + size_tolerance;
                    if (runs_past) {
                        const shown = line.intersect(clip);
                        findings.record(.{ .element = elementOf(frame, command.id, &cursor), .id = command.id, .measured = .{ .text_cut_short = .{ .line = payload.line, .line_width = line.width, .shown_width = shown.width } } });
                        last_reported = command.id;
                    }
                }
            }
        },
    };
}

fn lowBits(count: usize) u64 {
    return if (count >= 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(count)) - 1;
}

fn scrollsSideways(frame: anytype, id: u64, cursor: *u32) bool {
    const element = elementOf(frame, id, cursor) orelse return false;
    return frame.inspect(@intCast(element)).flags.scroll_x;
}

pub fn auditDistinguished(tokens: anytype, comptime components: anytype, findings: *Findings) void {
    inline for (components) |Component| {
        if (comptime !@hasDecl(Component, "zuiDistinguish")) continue;
        inline for (Component.zuiDistinguish) |entry| {
            const first_part: Component.Part = entry[0];
            const second_part: Component.Part = if (entry.len == 2) entry[1] else entry[0];
            const first_state: WidgetState = if (entry.len == 2) .idle else entry[1];
            const second_state: WidgetState = if (entry.len == 2) .idle else entry[2];
            const Appearance = Component.zuiAppearance;
            const cued = comptime hasCue(Appearance.of(first_part)) or hasCue(Appearance.of(second_part));
            if (!cued) {
                const first = drawnOf(tokens, Component, first_part, first_state);
                const second = drawnOf(tokens, Component, second_part, second_state);
                if (collapseOf(first, second)) |collapse| findings.record(.{ .element = null, .measured = .{ .distinguish = .{
                    .component = @typeName(Component),
                    .first_part = @tagName(first_part),
                    .first_state = first_state,
                    .second_part = @tagName(second_part),
                    .second_state = second_state,
                    .deficiency = collapse.deficiency,
                    .lightness_difference = collapse.lightness_difference,
                    .least = color_adjustment.least_lightness_difference,
                } } });
            }
        }
    }
}

pub fn auditPaddingBalance(tokens: anytype, comptime components: anytype, findings: *Findings) void {
    inline for (components) |Component| {
        inline for (comptime std.enums.values(Component.Part)) |part| {
            const declared = comptime Component.zuiAppearance.of(part);
            if (comptime declared.padding.x == .none or declared.padding.y == .none) continue;
            const padding = tokens.look(Component, part, .idle).padding;
            if (!paddingIsBalanced(padding.left, padding.top)) findings.record(.{ .element = null, .measured = .{ .padding_balance = .{
                .component = @typeName(Component),
                .part = @tagName(part),
                .horizontal = padding.left,
                .vertical = padding.top,
            } } });
        }
    }
}

pub fn auditAlignment(misplacements: anytype, findings: *Findings) void {
    for (misplacements) |misplacement| findings.record(.{
        .element = misplacement.element,
        .id = misplacement.id,
        .measured = .{ .misalignment = .{
            .kind = switch (misplacement.kind) {
                inline else => |kind| @field(Misalignment, @tagName(kind)),
            },
            .axis = misplacement.axis,
            .other_element = if (misplacement.against) |other| other else null,
            .other_id = misplacement.against_id,
            .drawn = misplacement.drawn,
        } },
    });
}

fn hasCue(comptime part: anytype) bool {
    const cue = part.cue orelse return false;
    return cue.len > 0;
}

const Drawn = struct {
    surface: ?zui.Color,
    foreground: ?zui.Color,
    outline: ?zui.Color,
};

fn drawnOf(tokens: anytype, comptime Component: type, comptime part: Component.Part, comptime state: WidgetState) Drawn {
    const declared = comptime Component.zuiAppearance.of(part);
    const colors = comptime declared.colorsIn(state);
    const look = tokens.look(Component, part, state);
    const own_surface = surfaceColorOf(look);
    const surface = own_surface orelse if (declared.on) |on| beneath: {
        const beneath_look = tokens.look(Component, @field(Component.Part, @tagName(on)), state);
        break :beneath surfaceColorOf(beneath_look);
    } else null;
    const draws_foreground = comptime colors.text != null or colors.icon != null;
    return .{
        .surface = surface,
        .foreground = if (draws_foreground) encodedColor(look.text.color) else null,
        .outline = if (look.decoration.border) |border| encodedColor(border.color) else surface,
    };
}

fn surfaceColorOf(look: anytype) ?zui.Color {
    if (look.backdrop_blur) |blur| return encodedColor(blur.tint);
    return if (look.decoration.background) |background| encodedColor(background) else null;
}

const Collapse = struct {
    deficiency: color_adjustment.Deficiency,
    lightness_difference: f32,
};

fn collapseOf(first: Drawn, second: Drawn) ?Collapse {
    var farthest: std.EnumArray(color_adjustment.Deficiency, f32) = .initFill(0);
    inline for (.{ "surface", "foreground", "outline" }) |channel| {
        if (@field(first, channel)) |first_color| if (@field(second, channel)) |second_color| {
            const differences = color_adjustment.lightnessDifferencesOfColors(first_color, second_color);
            for (std.enums.values(color_adjustment.Deficiency)) |deficiency| farthest.set(deficiency, @max(farthest.get(deficiency), differences.get(deficiency)));
        };
    }
    for (std.enums.values(color_adjustment.Deficiency)) |deficiency| {
        if (farthest.get(deficiency) < color_adjustment.least_lightness_difference) return .{ .deficiency = deficiency, .lightness_difference = farthest.get(deficiency) };
    }
    return null;
}

fn overlapsEnough(first: Rect, second: Rect) bool {
    const overlap = first.intersect(second);
    return overlap.width > size_tolerance and overlap.height > size_tolerance;
}
