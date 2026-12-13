//! zui's test card, which every backend draws for the checks that run it.
//! A target names its host, renderer and font system, and `run` runs it
//! through `zui_app`:
//!
//! ```zig
//! const App = zui_test_card.App(.{ .Host = zui_host.Host, .Renderer = zui_gpu_renderer.Default, .Text = zui_truetype.Text, .renderer_name = "gpu" });
//!
//! pub fn main(init: std.process.Init) !void {
//!     try zui_test_card.run(App, init, .{ .title = "zui test card (gpu)", .size = zui_test_card.window_size });
//! }
//! ```

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_glyphs = @import("zui_glyphs");
const card_file = @import("card.zig");
const text_file = @import("text.zig");

/// The script `--script` runs, and its run.
pub const script = @import("script.zig");

/// The review of the scenes that differ from their approved files, which
/// `--review` runs.
pub const review = @import("review.zig");

pub const size = card_file.size;
pub const Scene = card_file.Scene;
pub const Region = card_file.Region;
pub const ids = card_file.ids;
pub const preferences = card_file.preferences;
pub const Identity = card_file.Identity;
pub const Values = card_file.Values;
pub const Card = card_file.Card;
pub const swatchCode = card_file.swatchCode;
pub const Typeface = text_file.Typeface;
pub const Text = text_file.Text;

/// The window a target opens: the card's size.
pub const window_size: [2]u32 = .{ @intFromFloat(size[0]), @intFromFloat(size[1]) };

/// Frames a held scene takes to settle.
pub const settling_frames = card_file.settling_frames;

/// What a target names: the card's host, renderer and font system.
pub const Config = struct {
    Host: type,
    Renderer: type,
    /// A font system, such as `zui_truetype.Text`: it declares
    /// `addFont(bytes) !FontId`, `zuiMeasure` and `zuiFingerprint`.
    Text: type,
    /// The renderer as the `identity` region names it, such as "gpu".
    renderer_name: []const u8,
    /// The host as the `identity` region names it; its type's name when
    /// null.
    host_name: ?[]const u8 = null,
    /// What hands `--script`'s input to the host through its own event
    /// path: a type whose fields have defaults, declaring
    /// `pub fn deliver(self: *ScriptDriver, host: *Host, delivery: script.Delivery) void`,
    /// called once a frame while the script runs. `void` for a host that
    /// cannot run the script, which says so and ends the run.
    ScriptDriver: type = void,
};

/// How a run of the card behaves, as its flags say:
///
/// ```sh
/// --scene <name>       hold one scene; without it, the scenes in turn, a frame each, while --frames is given, and rest otherwise
/// --frames <count>     quit after this many frames, printing whether every frame was ok, and fail if one was not or anything overflowed
/// --hidden             for the target: keep the window hidden
/// --screenshot <path>  for the target: save the window once the scene settles, then quit
/// --script             run the script through the host's input, checking each step, then quit
/// ```
pub const Options = struct {
    scene: ?Scene = null,
    frame_limit: ?u64 = null,
    hidden: bool = false,
    screenshot_path: ?[:0]const u8 = null,
    script: bool = false,

    pub const usage = "--scene <name>, --frames <count>, --hidden, --screenshot <path> or --script";

    /// The options `arguments` give, the program's name first.
    pub fn parse(arguments: []const [:0]const u8) error{ UnknownArgument, UnknownScene, InvalidCharacter, Overflow }!Options {
        var options: Options = .{};
        var index: usize = 1;
        while (index < arguments.len) : (index += 1) {
            const argument = arguments[index];
            const has_value = index + 1 < arguments.len;
            if (std.mem.eql(u8, argument, "--scene") and has_value) {
                index += 1;
                options.scene = std.meta.stringToEnum(Scene, arguments[index]) orelse return error.UnknownScene;
            } else if (std.mem.eql(u8, argument, "--frames") and has_value) {
                index += 1;
                options.frame_limit = try std.fmt.parseInt(u64, arguments[index], 10);
            } else if (std.mem.eql(u8, argument, "--screenshot") and has_value) {
                index += 1;
                options.screenshot_path = arguments[index];
                options.hidden = true;
            } else if (std.mem.eql(u8, argument, "--hidden")) {
                options.hidden = true;
            } else if (std.mem.eql(u8, argument, "--script")) {
                options.script = true;
            } else {
                return error.UnknownArgument;
            }
        }
        return options;
    }

    /// The scene of frame `index`, counted from 0.
    pub fn sceneOf(options: Options, index: u64) Scene {
        if (options.scene) |held| return held;
        return if (options.frame_limit != null) .inTurn(index) else .rest;
    }
};

/// The card as `zui_app` runs an application on `config.Host`, drawn by
/// `config.Renderer` in `config.Text`'s fonts, laid out for the placement
/// the renderer draws. It counts the renderer's `layer_overflows` and
/// `glyphOverflows()` when the renderer counts them. Its `init` takes its
/// `Options` from the process's arguments; a target that does more holds
/// an `App` and calls `initWith`, with `startOf` its own `Start`.
pub fn App(comptime config: Config) type {
    return struct {
        const Self = @This();

        pub const Host = config.Host;
        pub const Renderer = config.Renderer;
        pub const Text = text_file.Text(config.Text, Renderer);
        pub const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = Self.Text }));
        pub const CardOnUi = Card(Ui);
        pub const ScriptRun = script.Run(Ui);
        const runs_script = config.ScriptDriver != void;

        const counts_layer_overflows = @hasField(Renderer, "layer_overflows");
        const counts_glyph_overflows = @hasDecl(Renderer, "glyphOverflows");

        card: CardOnUi,
        tokens: CardOnUi.Tokens,
        host: *Host,
        renderer: *Renderer,
        options: Options,
        frames_drawn: u64 = 0,
        diagnostics_ok: bool = true,
        layer_overflows: u32 = 0,
        glyph_overflows: u32 = 0,
        gpa: std.mem.Allocator,
        script_run: ?*ScriptRun = null,
        script_driver: config.ScriptDriver = if (runs_script) .{} else {},
        pending_delivery: ?script.Delivery = null,
        script_outcome: script.Outcome = .not_asked,

        pub fn init(app: *Self, start: zui_app.Start(Self)) !void {
            if (builtin.os.tag == .freestanding) return app.initWith(start, .{});
            const process = start.process orelse return app.initWith(start, .{});
            const options = Options.parse(try process.minimal.args.toSlice(process.arena.allocator())) catch |err| {
                std.log.err("{t}; the test card takes {s}", .{ err, Options.usage });
                return err;
            };
            try app.initWith(start, options);
        }

        pub fn initWith(app: *Self, start: zui_app.Start(Self), options: Options) !void {
            app.* = .{ .card = undefined, .tokens = .{}, .host = start.host, .renderer = start.renderer, .options = options, .gpa = start.gpa };
            CardOnUi.resolveTokens(&app.tokens, start.text.fonts);
            app.card.init(&app.tokens, .{
                .renderer_name = config.renderer_name,
                .host_name = config.host_name orelse @typeName(Host),
                .fonts_fingerprint = start.text.zuiFingerprint(),
                .placement = zui_glyphs.placementOf(Renderer),
            });
            const background = app.card.background();
            if (@hasField(Renderer, "clear_color")) start.renderer.clear_color = background;
            if (@hasField(Renderer, "background")) start.renderer.background = background;
            if (!options.script) return;
            if (!runs_script) {
                app.script_outcome = .unsupported;
                return app.closeHost();
            }
            app.script_run = try ScriptRun.create(start.gpa, start.io, start.text, &app.card);
        }

        /// `start`, a `zui_app.Start` of a target's application around
        /// this one, as this one's.
        pub fn startOf(start: anytype) zui_app.Start(Self) {
            return .{ .gpa = start.gpa, .io = start.io, .process = start.process, .host = start.host, .renderer = start.renderer, .text = start.text, .waker = start.waker, .windows = {} };
        }

        pub fn deinit(app: *Self) void {
            if (app.script_run) |script_run| {
                app.script_outcome = script_run.outcome;
                script_run.destroy(app.gpa);
                app.script_run = null;
            }
            if (app.options.frame_limit == null) return;
            if (counts_layer_overflows or counts_glyph_overflows) {
                std.log.info("drew {d} frames, {d} layer overflows, {d} glyph atlas overflows, diagnostics ok: {}", .{ app.frames_drawn, app.layer_overflows, app.glyph_overflows, app.diagnostics_ok });
            } else {
                std.log.info("drew {d} frames, diagnostics ok: {}", .{ app.frames_drawn, app.diagnostics_ok });
            }
        }

        pub fn zuiRecord(app: *Self, record: *zui.RecordBuilder) void {
            app.card.prepareRecord(app.options.sceneOf(app.frames_drawn), record);
        }

        /// How `--script` ended, once the run has.
        pub fn scriptOutcome(app: *const Self) script.Outcome {
            return app.script_outcome;
        }

        /// Whether a `--frames` run had every frame ok and no overflow the
        /// renderer counted; true without `--frames`.
        pub fn runWasClean(app: *const Self) bool {
            if (app.options.frame_limit == null) return true;
            return app.diagnostics_ok and app.layer_overflows == 0 and app.glyph_overflows == 0;
        }

        pub fn zuiDeclare(app: *Self, ui: *Ui) void {
            if (app.script_run != null) {
                ui.requestFrame();
                return app.card.declare(ui, .rest, false);
            }
            if (app.options.frame_limit != null or app.frames_drawn < settling_frames) ui.requestFrame();
            const scene = app.options.sceneOf(app.frames_drawn);
            app.card.declare(ui, scene, app.options.sceneOf(app.frames_drawn + 1) != scene);
        }

        pub fn zuiObserve(app: *Self, ui: *const Ui, frame: *const Ui.Frame) void {
            app.diagnostics_ok = app.diagnostics_ok and frame.diagnostics.ok();
            app.card.observe(ui, frame);
            const script_run = app.script_run orelse return;
            if (script_run.finished()) return;
            app.pending_delivery = script_run.afterFrame(&app.card, ui, frame);
            if (script_run.finished()) app.closeHost();
        }

        /// Hands the script's next input to the host, counts the frame and
        /// closes the host at the frame limit.
        pub fn zuiLoader(app: *Self, _: *const Ui, _: std.Io) void {
            if (runs_script) if (app.pending_delivery) |delivery| {
                app.script_driver.deliver(app.host, delivery);
                app.pending_delivery = null;
            };
            app.frames_drawn += 1;
            if (counts_layer_overflows) app.layer_overflows = app.renderer.layer_overflows;
            if (counts_glyph_overflows) app.glyph_overflows = app.renderer.glyphOverflows();
            if (app.options.frame_limit) |limit| if (app.frames_drawn == limit) app.closeHost();
        }

        /// Ends the run after this frame, on a host that can close its window.
        pub fn closeHost(app: *Self) void {
            if (@hasDecl(Host, "close")) app.host.close() else std.log.err("zui_test_card: {s} cannot close its window, so the run goes on", .{@typeName(Host)});
        }
    };
}

/// Runs `Target`, a target's application around a card's `App` or the
/// `App` itself, as `zui_app.run` does, then logs how its `--script`
/// ended, once the host has given back the terminal or closed its window.
/// Fails with `error.ScriptFailed` when a step failed or the run ended
/// first, and then with `error.TestCardRunNotClean` when a `--frames` run
/// had a frame that was not ok or an overflow. `Target` declares
/// `pub fn scriptOutcome(*const Target) script.Outcome` and
/// `pub fn runWasClean(*const Target) bool`.
///
/// ```zig
/// pub fn main(init: std.process.Init) !void {
///     try zui_test_card.run(App, init, .{ .title = "zui test card (gpu)", .size = zui_test_card.window_size });
/// }
/// ```
pub fn run(comptime Target: type, init: std.process.Init, options: zui_app.Options) !void {
    const session = try init.gpa.create(zui_app.Session(Target));
    defer init.gpa.destroy(session);
    try session.start(.{ .gpa = init.gpa, .io = init.io, .process = init }, options);
    {
        errdefer session.stop();
        while (try session.step()) |next| session.wait(next);
    }
    session.stop();
    const outcome = session.app.scriptOutcome();
    outcome.log();
    if (outcome.fails()) return error.ScriptFailed;
    if (!session.app.runWasClean()) return error.TestCardRunNotClean;
}
