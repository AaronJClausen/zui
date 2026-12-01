//! zui's tour in this terminal, in TrueType fonts laid out one glyph per
//! cell. Screens whose commands a terminal does not draw are left out.
//!
//! ```sh
//! zig build tour                                 # in this terminal; Ctrl+C or Ctrl+Q quits
//! zig build tour -- --screen incidents           # start on one screen
//! zig build tour -- --watch                      # open the watch above the status bar
//! zig build tour -- --visit-every-screen 30      # show every offered screen for 30 frames, then quit, failing if a frame was not clean
//! zig build tour -- --dump --screen schedule      # print a screen's glyphs, with no terminal
//! zig build tour -- --dump --screen schedule --design breeze  # in one of zui_themes' designs
//! zig build tour -- --dump --screen schedule --locale en-XA   # in one of the tour's languages: en, en-XA or ar-XB
//! zig build tour -- --dump --every-screen        # print every offered screen's in every design, failing on text cut short
//! zig build tour -- --dump --every-screen --locale ar-XB      # the same in one language
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_terminal = @import("zui_terminal");
const zui_truetype = @import("zui_truetype");
const zui_tour = @import("zui_tour");
const dump = @import("dump.zig");

const App = zui_tour.App(.{ .Host = dump.Host, .Renderer = zui_terminal.Renderer, .Text = zui_truetype.Text, .renderer_name = "terminal" });

pub const panic = zui_terminal.panic;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const arguments = try init.minimal.args.toSlice(arena);
    if (try dump.dumpArguments(arena, arguments)) |others| {
        const locale_and_others = try dump.withoutOption(arena, others, "--locale");
        const locale = if (locale_and_others) |found| found.value else "en";
        if (!zui_tour.messages.isOffered(locale)) {
            std.log.err("the tour does not speak {s}; --locale takes en, en-XA or ar-XB", .{locale});
            return error.UnknownLocale;
        }
        const others_but_locale = if (locale_and_others) |found| found.others else others;
        if (try dump.withoutFlag(arena, others_but_locale, "--every-screen")) |program_and_others| {
            if (program_and_others.len > 1) {
                std.log.err("--dump --every-screen takes no other argument but --locale <tag>", .{});
                return error.UnknownArgument;
            }
            return dumpEveryScreen(init, locale);
        }
        const options = zui_tour.Options.parse(others_but_locale) catch |err| {
            std.log.err("{t}; --dump takes --screen <name>, --design <name>, --locale <tag> or --every-screen", .{err});
            return err;
        };
        const screen = options.screen orelse .dashboard;
        if (std.mem.indexOfScalar(zui_tour.Screen, App.kit.offered_screens, screen) == null) {
            std.log.err("a terminal does not draw everything {t} needs, so the tour does not offer it", .{screen});
            return error.ScreenNotOffered;
        }
        const design = options.design orelse 0;
        const lines_cut_short = try dumpScreen(init, screen, design, locale);
        if (lines_cut_short > 0) {
            logCutShort(screen, design, locale, lines_cut_short);
            return error.TextCutShort;
        }
        return;
    }
    try zui_tour.run(App, init, .{ .title = "zui tour (terminal)", .notify = dump.noticeAfterStarting });
}

/// Frames drawn before the glyphs are printed, so the screen has settled.
const settling_frames = 10;

fn dumpEveryScreen(init: std.process.Init, locale: []const u8) !void {
    var any_cut_short = false;
    for (0..zui_tour.designs.all.len) |design| {
        for (App.kit.offered_screens) |screen| {
            std.log.info("{t} in {s}, {s}:", .{ screen, zui_tour.designs.all[design].name, locale });
            const lines_cut_short = try dumpScreen(init, screen, design, locale);
            if (lines_cut_short > 0) {
                logCutShort(screen, design, locale, lines_cut_short);
                any_cut_short = true;
            }
        }
    }
    if (any_cut_short) return error.TextCutShort;
}

fn logCutShort(screen: zui_tour.Screen, design: usize, locale: []const u8, lines_cut_short: usize) void {
    std.log.err("{t} in {s}, {s}, cuts {d} line(s) of text short at the side of its clip", .{ screen, zui_tour.designs.all[design].name, locale, lines_cut_short });
}

/// Prints `screen` in the design at `design` in `zui_tour.designs.all` and
/// the language `locale` names, at 180×56 cells, the default window's size
/// in layout units, and returns how many of its last frame's text lines
/// were cut short.
fn dumpScreen(init: std.process.Init, screen: zui_tour.Screen, design: usize, locale: []const u8) !usize {
    const gpa = init.gpa;
    const text = try gpa.create(App.Text);
    defer gpa.destroy(text);
    try text.init();
    defer text.deinit();
    var ui: App.Ui = try .init(gpa, init.io, text);
    defer ui.deinit(gpa);
    const tour = try gpa.create(zui_tour.Tour(App.kit));
    defer gpa.destroy(tour);
    tour.init(init.io, .zero, text.fonts);
    defer tour.deinit();
    tour.show(screen);
    tour.preference_choices.design = design;
    tour.chooseLanguage(locale);
    var cells: dump.Cells = try .init(gpa, .{ 180, 56 });
    defer cells.deinit(gpa);

    var lines_cut_short: usize = 0;
    for (0..settling_frames) |frame_index| {
        var events: [tour.environment_changes.changes.len]zui.Event = undefined;
        const changes = tour.environment_changes.drain();
        for (changes, events[0..changes.len]) |change, *event| event.* = .{ .environment = change };
        ui.beginFrame(&.{
            .params = .{ .now = .fromNanoseconds(frame_index * std.time.ns_per_s / 60), .viewport = cells.viewport(), .scale = zui_terminal.scale },
            .events = events[0..changes.len],
        }, &tour.sources);
        tour.declare(&ui);
        const frame = ui.endFrame();
        defer ui.release(frame);
        tour.observe(&ui, frame);
        tour.afterFrame(&ui);
        cells.draw(tour.background(), frame);
        lines_cut_short = cells.countTextLinesCutShort(frame);
    }
    try cells.print(init.io);
    return lines_cut_short;
}
