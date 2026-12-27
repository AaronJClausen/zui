const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");

const testing = std.testing;
const design = zui.design;

const HalfEmText = struct {
    pub fn zuiMeasure(_: *HalfEmText, text: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(text.len)) * (key.size / 2 + key.letter_spacing), key.size };
    }
};

const Ui = zui.Context(.{
    .limits = .{ .max_elements = 64, .max_text_bytes = 1024, .max_render_commands = 128 },
    .Text = HalfEmText,
    .features = .{ .safety_sweeps = true },
});

const white: zui.Color = .rgb(0xffffff);
const black: zui.Color = .rgb(0x000000);
const ring_color: zui.Color = .rgb(0x1a56db);

const options: zui_design.AuditOptions = .{ .page_background = white, .focus_ring_color = ring_color };

const Faults = struct {
    faint_text: bool = false,
    ring_on_its_own_color: bool = false,
    small_target: bool = false,
    cut_short: bool = false,
    overlap: bool = false,
};

const ids = struct {
    const faint = zui.Id.of("faint");
    const ring = zui.Id.of("ring");
    const small = zui.Id.of("small");
    const clipped = zui.Id.of("clipped");
    const first_button = zui.Id.of("first button");
    const second_button = zui.Id.of("second button");
};

fn fixed(width: f32, height: f32) zui.Layout {
    return .{ .sizing = .{ .width = .fixed(width), .height = .fixed(height) } };
}

fn declareScene(ui: *Ui, faults: Faults) void {
    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 12, .padding = .all(16), .sizing = .grow_both } });
    {
        ui.open(.{ .id = ids.faint, .layout = .{ .padding = .all(4) } });
        ui.text("Harbor", .{ .color = if (faults.faint_text) .rgb(0xcccccc) else black, .wrap = .none });
        ui.close();

        const inside_ring: zui.Color = if (faults.ring_on_its_own_color) .rgb(0x2a5fe0) else white;
        ui.box(.{ .id = ids.ring, .layout = fixed(60, 30), .decoration = .{ .background = inside_ring, .border = .{ .color = ring_color, .widths = .all(2) } } });

        const button_side: f32 = if (faults.small_target) 12 else 32;
        ui.box(.{ .id = ids.small, .interactive = true, .layout = fixed(button_side, button_side), .decoration = .{ .background = .rgb(0xdddddd) } });

        ui.open(.{ .id = ids.clipped, .clip = .horizontal, .layout = fixed(if (faults.cut_short) 40 else 200, 20) });
        ui.text("A line too long", .{ .color = black, .wrap = .none });
        ui.close();

        ui.open(.{ .layout = .{ .child_gap = if (faults.overlap) -16 else 8 } });
        ui.box(.{ .id = ids.first_button, .interactive = true, .layout = fixed(40, 40) });
        ui.box(.{ .id = ids.second_button, .interactive = true, .layout = fixed(40, 40) });
        ui.close();
    }
    ui.close();
}

const Scene = struct {
    text: HalfEmText = .{},
    ui: Ui = undefined,

    fn init(scene: *Scene) !void {
        scene.ui = try .init(testing.allocator, testing.io, &scene.text);
    }

    fn deinit(scene: *Scene) void {
        scene.ui.deinit(testing.allocator);
    }

    fn frame(scene: *Scene, faults: Faults) *const Ui.Frame {
        scene.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 400, 400 } } });
        declareScene(&scene.ui, faults);
        return scene.ui.endFrame();
    }
};

const every_fault: Faults = .{ .faint_text = true, .ring_on_its_own_color = true, .small_target = true, .cut_short = true, .overlap = true };

fn findingOf(findings: *const zui_design.Findings, check: zui_design.AuditCheck) !zui_design.Finding {
    try testing.expectEqual(1, findings.countOf(check));
    for (findings.slice()) |finding| if (finding.check() == check) return finding;
    unreachable;
}

fn expectNames(frame: *const Ui.Frame, finding: zui_design.Finding, id: zui.Id) !void {
    try testing.expectEqual(id.hash, finding.id);
    try testing.expectEqual(@as(?u32, frame.lookup(id.hash).?), finding.element);
}

fn expectInside(frame: *const Ui.Frame, finding: zui_design.Finding, id: zui.Id) !void {
    const text_element = frame.inspect(@intCast(finding.element.?));
    try testing.expectEqual(text_element.id, finding.id);
    try testing.expectEqual(frame.lookup(id.hash).?, text_element.parent.?);
}

test "a clean scene audits clean" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = scene.frame(.{});
    defer scene.ui.release(frame);
    var room: [8]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    for (findings.slice()) |finding| std.debug.print("unexpected: {any}\n", .{finding});
    try testing.expect(findings.isEmpty());
}

test "a scene with one fault of each kind reports exactly those, each naming its element and value" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = scene.frame(every_fault);
    defer scene.ui.release(frame);
    var room: [8]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    try testing.expectEqual(5, findings.slice().len);
    try testing.expectEqual(0, findings.dropped);

    const faint = try findingOf(&findings, .text_contrast);
    try expectInside(frame, faint, ids.faint);
    try testing.expectEqual(zui.Color.rgb(0xcccccc), faint.measured.text_contrast.foreground);
    try testing.expectEqual(white, faint.measured.text_contrast.background);
    try testing.expect(@abs(faint.measured.text_contrast.measured.lightness_contrast) < 75);
    try testing.expectEqual(75, faint.measured.text_contrast.target.lightness_contrast);

    const ring = try findingOf(&findings, .focus_ring_contrast);
    try expectNames(frame, ring, ids.ring);
    try testing.expect(ring.measured.focus_ring_contrast.measured.ratio < 3);
    try testing.expectEqual(zui.Color.rgb(0x2a5fe0), ring.measured.focus_ring_contrast.background);

    const small = try findingOf(&findings, .target_size);
    try expectNames(frame, small, ids.small);
    try testing.expectEqual([2]f32{ 12, 12 }, small.measured.target_size.size);
    try testing.expectEqual(24, small.measured.target_size.floor);

    const cut = try findingOf(&findings, .text_cut_short);
    try expectInside(frame, cut, ids.clipped);
    try testing.expectEqual(15 * 8, cut.measured.text_cut_short.line_width);
    try testing.expectEqual(40, cut.measured.text_cut_short.shown_width);

    const overlap = try findingOf(&findings, .overlapping_controls);
    try expectNames(frame, overlap, ids.first_button);
    try testing.expectEqual(ids.second_button.hash, overlap.measured.overlapping_controls.other_id);
    try testing.expectEqual(16, overlap.measured.overlapping_controls.overlap.width);
    try testing.expectEqual(40, overlap.measured.overlapping_controls.overlap.height);
}

test "room for fewer findings than faults keeps the first and counts the rest" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = scene.frame(every_fault);
    defer scene.ui.release(frame);
    var all_room: [8]zui_design.Finding = undefined;
    const all = zui_design.audit(frame, options, &all_room);
    var room: [2]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    try testing.expectEqual(2, findings.slice().len);
    try testing.expectEqual(3, findings.dropped);
    try testing.expect(!findings.isEmpty());
    try testing.expectEqualDeep(all.slice()[0..2], findings.slice());
}

test "the target check reads hit regions, and grown regions that overlap are not overlapping controls" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    for ([_]?[2]f32{ null, @splat(24) }) |hit_size| {
        scene.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 200 } } });
        scene.ui.open(.{ .layout = .{ .padding = .all(16), .child_gap = 6 } });
        for ([_]zui.Id{ ids.first_button, ids.second_button }) |id| {
            scene.ui.box(.{ .id = id, .interactive = true, .hit_size = hit_size, .layout = fixed(16, 16), .decoration = .{ .background = .rgb(0xdddddd) } });
        }
        scene.ui.close();
        const frame = scene.ui.endFrame();
        defer scene.ui.release(frame);
        var room: [8]zui_design.Finding = undefined;
        var targets_and_overlaps = options;
        targets_and_overlaps.checks = .initMany(&.{ .target_size, .overlapping_controls });
        const findings = zui_design.audit(frame, targets_and_overlaps, &room);
        try testing.expectEqual(@as(usize, if (hit_size == null) 2 else 0), findings.slice().len);
        for (findings.slice()) |finding| try testing.expectEqual(.target_size, finding.check());
    }
}

test "the checks an audit is not asked for find nothing" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = scene.frame(every_fault);
    defer scene.ui.release(frame);
    var room: [8]zui_design.Finding = undefined;
    var only_targets = options;
    only_targets.checks = .initOne(.target_size);
    const findings = zui_design.audit(frame, only_targets, &room);
    try testing.expectEqual(1, findings.slice().len);
    try testing.expectEqual(.target_size, findings.slice()[0].check());
}

test "text is measured against translucent fills blended over what is beneath, and a disabled control's text is not measured" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    scene.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 200 } } });
    scene.ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .all(8), .child_gap = 8 } });
    scene.ui.open(.{ .id = .of("veiled"), .decoration = .{ .background = .rgba(0x00000080) } });
    scene.ui.text("Veiled", .{ .color = .rgb(0x777777), .wrap = .none });
    scene.ui.close();
    scene.ui.open(.{ .id = .of("off"), .interactive = true, .disabled = true, .layout = fixed(80, 30) });
    scene.ui.text("Off", .{ .color = .rgb(0xeeeeee), .wrap = .none });
    scene.ui.close();
    scene.ui.close();
    const frame = scene.ui.endFrame();
    defer scene.ui.release(frame);
    var room: [4]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    const veiled = try findingOf(&findings, .text_contrast);
    try testing.expectEqual(zui.Color.rgb(0x7f7f7f), veiled.measured.text_contrast.background);
    try testing.expectEqual(1, findings.slice().len);
}

test "text on a page that stands for a range is measured against both its ends" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    scene.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 200 } } });
    scene.ui.open(.{ .id = .of("page"), .layout = .{ .padding = .all(8) } });
    scene.ui.text("Harbor", .{ .color = black, .wrap = .none });
    scene.ui.close();
    const frame = scene.ui.endFrame();
    defer scene.ui.release(frame);
    var room: [4]zui_design.Finding = undefined;
    var over_a_range = options;
    over_a_range.page_stands_for = .{ .darkest = .rgb(0xdddddd), .lightest = white };
    try testing.expectEqual(0, zui_design.audit(frame, over_a_range, &room).slice().len);
    over_a_range.page_stands_for = .{ .darkest = .rgb(0x333333), .lightest = white };
    const findings = zui_design.audit(frame, over_a_range, &room);
    const short = try findingOf(&findings, .text_contrast);
    try testing.expectEqual(zui.Color.rgb(0x333333), short.measured.text_contrast.background);
}

test "large text is held to the large text's target" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    scene.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 400, 200 } } });
    scene.ui.open(.{ .layout = .{ .direction = .top_to_bottom } });
    scene.ui.text("Title", .{ .size = 24, .color = .rgb(0x808080), .wrap = .none });
    scene.ui.text("Body", .{ .size = 15, .color = .rgb(0x808080), .wrap = .none });
    scene.ui.close();
    const frame = scene.ui.endFrame();
    defer scene.ui.release(frame);
    var room: [4]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    const body = try findingOf(&findings, .text_contrast);
    try testing.expectEqualStrings("Body", frame.inspect(@intCast(body.element.?)).content.text.bytes);
}

const OverUi = zui.Context(.{
    .limits = .{ .max_elements = 32, .max_text_bytes = 256, .max_render_commands = 64, .max_streams = 2 },
    .Text = HalfEmText,
    .ImageHandle = u32,
    .MaterialHandle = u32,
    .commands = .initOne(.material),
    .stream_paths = .initOne(.pixels_copied),
});

const Over = enum { stream, image, material };

const night: zui.Color = .rgb(0x101820);
const day: zui.Color = .rgb(0xd0d8e0);
const over_id = zui.Id.of("over");
const label_id = zui.Id.of("label");

fn declareOver(ui: *OverUi, over: Over, declared: ?zui.ColorRange, text_color: zui.Color) void {
    const box = fixed(160, 40);
    switch (over) {
        .stream => {
            ui.open(.{ .layout = box });
            ui.stream(.{ .handle = .{ .id = @enumFromInt(1), .layer = .none }, .natural_size = .{ 160, 40 }, .stands_for = declared }, .{ .id = over_id });
        },
        .image => {
            ui.open(.{ .layout = box });
            ui.image(.{ .handle = 1, .natural_size = .{ 160, 40 }, .stands_for = declared }, .{ .id = over_id });
        },
        .material => ui.open(.{ .id = over_id, .layout = box, .decoration = .{ .background = .rgb(0x808080), .material = 1, .material_stands_for = declared } }),
    }
    ui.open(.{ .id = label_id, .floating = .{ .attach_to = .parent, .anchor = .center, .attach_point = .center, .capture = false } });
    ui.text("Label", .{ .color = text_color, .wrap = .none });
    ui.close();
    ui.close();
}

const OverResult = struct {
    findings: [4]zui_design.Finding = undefined,
    unmeasured: [4]zui_design.Unmeasured = undefined,
    result: zui_design.AuditResult = undefined,
};

fn auditOver(over: Over, declared: ?zui.ColorRange, text_color: zui.Color, out: *OverResult) !void {
    var text: HalfEmText = .{};
    var ui: OverUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 100 } } });
    declareOver(&ui, over, declared, text_color);
    const frame = ui.endFrame();
    defer ui.release(frame);
    out.result = zui_design.auditListingUnmeasured(frame, options, &out.findings, &out.unmeasured);
}

test "text over a stream, an image or a material declared dark and light is measured against both, and fails where either fails" {
    const range: zui.ColorRange = .{ .darkest = night, .lightest = day };
    for ([_]Over{ .stream, .image, .material }) |over| {
        var out: OverResult = .{};
        try auditOver(over, range, black, &out);
        try testing.expect(out.result.unmeasured.isEmpty());
        try testing.expectEqual(1, out.result.findings.slice().len);
        try testing.expectEqual(night, out.result.findings.slice()[0].measured.text_contrast.background);

        out = .{};
        try auditOver(over, range, white, &out);
        try testing.expectEqual(1, out.result.findings.slice().len);
        try testing.expectEqual(day, out.result.findings.slice()[0].measured.text_contrast.background);

        out = .{};
        try auditOver(over, range, .rgb(0x777777), &out);
        try testing.expectEqual(1, out.result.findings.slice().len);
    }
}

test "text over a stream declared as one color is measured against it alone" {
    for ([_]Over{ .stream, .image, .material }) |over| {
        var out: OverResult = .{};
        try auditOver(over, .only(night), white, &out);
        try testing.expect(out.result.findings.isEmpty());
        try testing.expect(out.result.unmeasured.isEmpty());

        out = .{};
        try auditOver(over, .only(night), black, &out);
        try testing.expectEqual(1, out.result.findings.slice().len);
    }
}

test "text over a stream, an image or a material that declares no color is listed as unmeasured, not found" {
    for ([_]Over{ .stream, .image, .material }) |over| {
        var out: OverResult = .{};
        try auditOver(over, null, .rgb(0x777777), &out);
        try testing.expect(out.result.findings.isEmpty());
        try testing.expectEqual(1, out.result.unmeasured.slice().len);
        const unmeasured = out.result.unmeasured.slice()[0];
        try testing.expect(unmeasured.element != null);
        try testing.expectEqual(.text_contrast, unmeasured.check);
        try testing.expectEqual(0, out.result.unmeasured.dropped);
    }
}

test "an audit that is not asked to list the unmeasured still finds what it measured" {
    var text: HalfEmText = .{};
    var ui: OverUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 200, 100 } } });
    declareOver(&ui, .stream, .{ .darkest = night, .lightest = day }, black);
    const frame = ui.endFrame();
    defer ui.release(frame);
    var room: [4]zui_design.Finding = undefined;
    const findings = zui_design.audit(frame, options, &room);
    try testing.expectEqual(1, findings.countOf(.text_contrast));
}

const harbor: design.Design = .{
    .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 }, .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 } },
};

const LookalikeTabs = struct {
    pub const Part = enum { tab, tab_selected, label, status_failed, status_passed };

    pub const zuiAppearance = design.Appearance(Part, .{
        .tab = .{ .surface = .secondary_container, .shape = .control },
        .tab_selected = .{ .surface = .secondary_container, .shape = .control },
        .label = .{ .text = .on_secondary_container, .type = .label, .on = .tab },
        .status_failed = .{ .surface = .danger, .shape = .chip, .cue = "a cross before its label" },
        .status_passed = .{ .surface = .success, .shape = .chip },
    });

    pub const zuiDistinguish = .{
        .{ .tab, .tab_selected },
        .{ .status_failed, .status_passed },
    };
};

const ApartTabs = struct {
    pub const Part = enum { tab, tab_selected };

    pub const zuiAppearance = design.Appearance(Part, .{
        .tab = .{ .surface = .surface, .shape = .control },
        .tab_selected = .{ .surface = .surface_inverse, .shape = .control },
    });

    pub const zuiDistinguish = .{
        .{ .tab, .tab_selected },
    };
};

test "a zuiDistinguish pair drawn alike in the tokens is found, and one with a cue or apart is not" {
    var tokens: design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(harbor, .{}, &tokens);
    var room: [4]zui_design.Finding = undefined;
    var findings: zui_design.Findings = .init(&room);
    zui_design.auditDistinguished(&tokens, .{ LookalikeTabs, ApartTabs }, &findings);
    try testing.expectEqual(1, findings.slice().len);
    const alike = findings.slice()[0].measured.distinguish;
    try testing.expectEqual(null, findings.slice()[0].element);
    try testing.expectEqualStrings("tab", alike.first_part);
    try testing.expectEqualStrings("tab_selected", alike.second_part);
    try testing.expect(std.mem.endsWith(u8, alike.component, "LookalikeTabs"));
    try testing.expectEqual(0, alike.lightness_difference);
    try testing.expectEqual(zui_design.least_lightness_difference, alike.least);
}

const Panels = struct {
    pub const Part = enum { balanced, lopsided, tall, wide_control };

    pub const zuiAppearance = design.Appearance(Part, .{
        .balanced = .{ .surface = .surface_raised, .padding = .{ .x = .l, .y = .m } },
        .lopsided = .{ .surface = .surface_raised, .padding = .{ .x = .m, .y = .xs } },
        .tall = .{ .surface = .surface_raised, .padding = .{ .x = .xs, .y = .m } },
        .wide_control = .{ .surface = .surface_raised, .padding = .{ .x = .xl } },
    });
};

test "a part whose larger padding is over twice its smaller is found, and one on a single axis is not" {
    var tokens: design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(harbor, .{}, &tokens);
    var room: [4]zui_design.Finding = undefined;
    var findings: zui_design.Findings = .init(&room);
    zui_design.auditPaddingBalance(&tokens, .{Panels}, &findings);
    try testing.expectEqual(2, findings.slice().len);
    const lopsided = findings.slice()[0].measured.padding_balance;
    try testing.expectEqual(null, findings.slice()[0].element);
    try testing.expectEqualStrings("lopsided", lopsided.part);
    try testing.expect(std.mem.endsWith(u8, lopsided.component, "Panels"));
    try testing.expectEqual(tokens.space(.m), lopsided.horizontal);
    try testing.expectEqual(tokens.space(.xs), lopsided.vertical);
    try testing.expectEqualStrings("tall", findings.slice()[1].measured.padding_balance.part);
}

test "a query's misplacements become findings, each with its kind, its element and the part it should match" {
    const Kind = enum { ink, baseline };
    const Misplacement = struct { kind: Kind, axis: zui.Axis, element: u16, id: u64, against: ?u16, against_id: u64, drawn: [2]f32 };
    var room: [4]zui_design.Finding = undefined;
    var findings: zui_design.Findings = .init(&room);
    zui_design.auditAlignment(&[_]Misplacement{
        .{ .kind = .ink, .axis = .x, .element = 3, .id = 30, .against = null, .against_id = 0, .drawn = .{ 5, 8 } },
        .{ .kind = .baseline, .axis = .y, .element = 5, .id = 50, .against = 4, .against_id = 40, .drawn = .{ 20, 21 } },
    }, &findings);
    try testing.expectEqual(2, findings.countOf(.misalignment));
    try testing.expectEqualDeep(&[_]zui_design.Finding{
        .{ .element = 3, .id = 30, .measured = .{ .misalignment = .{ .kind = .ink, .axis = .x, .other_element = null, .other_id = 0, .drawn = .{ 5, 8 } } } },
        .{ .element = 5, .id = 50, .measured = .{ .misalignment = .{ .kind = .baseline, .axis = .y, .other_element = 4, .other_id = 40, .drawn = .{ 20, 21 } } } },
    }, findings.slice());
}

test "paddings are balanced up to twice, whichever axis is larger" {
    try testing.expect(zui_design.paddingIsBalanced(16, 8));
    try testing.expect(zui_design.paddingIsBalanced(8, 16));
    try testing.expect(zui_design.paddingIsBalanced(12, 12));
    try testing.expect(!zui_design.paddingIsBalanced(12, 4));
    try testing.expect(!zui_design.paddingIsBalanced(4, 12));
}

test "options from tokens take their page, focus ring, floor and title size" {
    var tokens: design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(harbor, .{ .theme = .dark, .pointer = .coarse }, &tokens);
    const from_tokens: zui_design.AuditOptions = .fromTokens(&tokens, .high);
    try testing.expectEqual(tokens.colors.get(.idle).get(.background), from_tokens.page_background);
    try testing.expectEqual(tokens.colors.get(.focused).get(.focus), from_tokens.focus_ring_color.?);
    try testing.expectEqual(44, from_tokens.target_floor);
    try testing.expectEqual(tokens.text_styles.get(.title).size, from_tokens.large_text_size);
    try testing.expectEqual(1, from_tokens.contrast);
}

const brand_grey: zui.Color = .rgb(0xa1a1aa);
const brand_yellow: zui.Color = .rgb(0xffee00);

const BrandBadge = struct {
    pub const Part = enum { container, label };

    pub const zuiAppearance = design.Appearance(Part, .{
        .container = .{ .surface = .unchecked(brand_yellow, "the brand's yellow"), .shape = .chip },
        .label = .{ .text = .unchecked(brand_grey, "the brand's wordmark"), .type = .label, .on = .container },
    });
};

const marked_id = zui.Id.of("marked");
const unmarked_id = zui.Id.of("unmarked");

const ListedAudit = struct {
    findings_room: [4]zui_design.Finding = undefined,
    unmeasured_room: [4]zui_design.Unmeasured = undefined,
    unchecked_room: [4]zui_design.UncheckedDrawing = undefined,
    result: zui_design.AuditResult = undefined,

    fn run(self: *ListedAudit, frame: *const Ui.Frame, audit_options: zui_design.AuditOptions) void {
        self.result = zui_design.auditListing(frame, audit_options, .{ .findings = &self.findings_room, .unmeasured = &self.unmeasured_room, .unchecked = &self.unchecked_room });
    }
};

fn frameOfMarkedAndUnmarked(scene: *Scene, text_color: zui.Color, surface: ?zui.Color) *const Ui.Frame {
    scene.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 400, 200 } } });
    scene.ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 8 } });
    for ([_]zui.Id{ marked_id, unmarked_id }) |id| {
        scene.ui.open(.{ .id = id, .decoration = .{ .background = surface } });
        scene.ui.text("Harbor", .{ .color = text_color, .wrap = .none });
        scene.ui.close();
    }
    scene.ui.close();
    return scene.ui.endFrame();
}

fn expectOnlyTheUnmarkedFails(frame: *const Ui.Frame, audit_options: zui_design.AuditOptions, mark: zui_design.UncheckedDrawing.Mark) !void {
    var listed: ListedAudit = .{};
    listed.run(frame, audit_options);
    try testing.expectEqual(1, listed.result.unchecked.slice().len);
    const drawing = listed.result.unchecked.slice()[0];
    try testing.expectEqual(frame.lookup(marked_id.hash).?, frame.inspect(@intCast(drawing.element)).parent.?);
    try testing.expectEqual(.text_contrast, drawing.check);
    try testing.expectEqualDeep(mark, drawing.mark);
    try testing.expect(!drawing.measured.?.measured.meets(drawing.measured.?.target));

    try testing.expectEqual(1, listed.result.findings.slice().len);
    try expectInside(frame, listed.result.findings.slice()[0], unmarked_id);

    var room: [4]zui_design.Finding = undefined;
    try testing.expectEqualDeep(listed.result.findings.slice(), zui_design.audit(frame, audit_options, &room).slice());
}

test "text in a part's unchecked color is listed with its reason, and the same color unmarked still fails" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = frameOfMarkedAndUnmarked(&scene, brand_grey, null);
    defer scene.ui.release(frame);
    var with_marks = options;
    with_marks.unchecked = &.{.ofComponent(BrandBadge, marked_id)};
    try expectOnlyTheUnmarkedFails(frame, with_marks, .{ .component = @typeName(BrandBadge), .name = "label", .reason = "the brand's wordmark" });
}

test "text over a part's unchecked surface is listed with its reason, and over the same color unmarked still fails" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = frameOfMarkedAndUnmarked(&scene, white, brand_yellow);
    defer scene.ui.release(frame);
    var with_marks = options;
    with_marks.unchecked = &.{.ofComponent(BrandBadge, marked_id)};
    try expectOnlyTheUnmarkedFails(frame, with_marks, .{ .component = @typeName(BrandBadge), .name = "container", .reason = "the brand's yellow" });
}

test "text in a role pinned unchecked is listed with its reason in the pin's theme, and the same color unmarked still fails" {
    var branded = harbor;
    branded.pins = &.{.{ .role = "on_surface_muted", .light = .{ .unchecked = .{ .color = brand_grey, .reason = "the brand's grey" } } }};
    var tokens: design.Tokens(Ui, void) = .{};
    _ = zui_design.resolve(branded, .{}, &tokens);
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = frameOfMarkedAndUnmarked(&scene, tokens.colors.get(.idle).get(.on_surface_muted), null);
    defer scene.ui.release(frame);
    var with_marks: zui_design.AuditOptions = .fromTokens(&tokens, .normal);
    with_marks.unchecked = &.{.ofPins(branded, .light, marked_id)};
    try expectOnlyTheUnmarkedFails(frame, with_marks, .{ .component = null, .name = "on_surface_muted", .reason = "the brand's grey" });

    with_marks.unchecked = &.{.ofPins(branded, .dark, marked_id)};
    var listed: ListedAudit = .{};
    listed.run(frame, with_marks);
    try testing.expect(listed.result.unchecked.isEmpty());
    try testing.expectEqual(2, listed.result.findings.countOf(.text_contrast));
}

test "a focus ring in a focus color pinned unchecked is listed once and fails nothing, and one beside an unchecked surface is still measured on its other side" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = scene.frame(.{ .ring_on_its_own_color = true });
    defer scene.ui.release(frame);
    var branded = harbor;
    branded.pins = &.{.{ .role = "focus", .light = .{ .unchecked = .{ .color = ring_color, .reason = "the brand's blue" } } }};
    var with_marks = options;
    with_marks.unchecked = &.{.ofPins(branded, .light, ids.ring)};
    var listed: ListedAudit = .{};
    listed.run(frame, with_marks);
    try testing.expect(listed.result.findings.isEmpty());
    try testing.expectEqual(1, listed.result.unchecked.slice().len);
    try testing.expectEqual(.focus_ring_contrast, listed.result.unchecked.slice()[0].check);
    try testing.expectEqualStrings("focus", listed.result.unchecked.slice()[0].mark.name);

    branded.pins = &.{.{ .role = "surface", .light = .{ .unchecked = .{ .color = white, .reason = "the brand's white" } } }};
    with_marks.unchecked = &.{.ofPins(branded, .light, ids.ring)};
    listed.run(frame, with_marks);
    try testing.expectEqual(1, listed.result.unchecked.slice().len);
    try testing.expectEqual(1, listed.result.findings.countOf(.focus_ring_contrast));
}

test "unchecked text past the room given is counted, and a scope whose element is not in the frame excuses nothing" {
    var scene: Scene = .{};
    try scene.init();
    defer scene.deinit();
    const frame = frameOfMarkedAndUnmarked(&scene, brand_grey, null);
    defer scene.ui.release(frame);
    var with_marks = options;
    with_marks.unchecked = &.{ .ofComponent(BrandBadge, marked_id), .ofComponent(BrandBadge, unmarked_id) };
    var room: [4]zui_design.Finding = undefined;
    const uncounted = zui_design.auditListing(frame, with_marks, .{ .findings = &room });
    try testing.expect(uncounted.findings.isEmpty());
    try testing.expectEqual(2, uncounted.unchecked.dropped);

    with_marks.unchecked = &.{.ofComponent(BrandBadge, .of("absent"))};
    try testing.expectEqual(2, zui_design.audit(frame, with_marks, &room).countOf(.text_contrast));
}
