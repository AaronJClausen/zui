const std = @import("std");
const options = @import("zui_options");
const style = @import("style.zig");
const id_module = @import("id.zig");
const text_layout = @import("text.zig");
const command_types = @import("commands.zig");
const layout = @import("layout.zig");
const emission = @import("emission.zig");
const interaction = @import("interaction.zig");
const input = @import("input.zig");
const record_types = @import("record.zig");
const state_table = @import("state.zig");
const parallel_measure = @import("parallel_measure.zig");
const contracts = @import("contracts.zig");
const trace = @import("trace.zig");
const sources_module = @import("sources.zig");
const semantics_module = @import("semantics.zig");
const chrome_module = @import("chrome.zig");
const exit_module = @import("exit.zig");
const sweeps = @import("sweeps.zig");
const paths_module = @import("paths.zig");
const services_module = @import("services.zig");
const streams_module = @import("streams.zig");

const Id = id_module.Id;
const Instant = record_types.Instant;
const NextFrame = record_types.NextFrame;
const HostRequests = record_types.HostRequests;
const Cursor = record_types.Cursor;
const Environment = input.Environment;

pub const Config = struct {
    limits: Limits = .{},

    /// The text contract, a type with `zuiMeasure`; `void` removes `text`.
    Text: type = void,
    /// A struct of sources, swapped in field order at each `beginFrame`;
    /// `void` removes `sources` and `source`.
    Sources: type = void,
    /// The optional commands the renderer draws, its `zui_commands`; only
    /// these are payload variants.
    commands: command_types.CommandSet = .initEmpty(),

    /// The renderer's image type, e.g. a texture id; `void` removes `image`.
    ImageHandle: type = void,
    /// What a self-drawn element carries, e.g. a camera; `void` removes `custom`.
    CustomData: type = void,
    /// The renderer's shader or material, for the `material` command.
    MaterialHandle: type = void,
    /// The renderer's font identifier, passed back in `MeasureKey`. An
    /// integer or enum type.
    FontId: type = u16,
    /// The colors the application declares: `zui.Color`, or
    /// `zui.ExtendedColor` for HDR and wide gamut.
    Color: type = style.Color,
    /// The renderer draws `ExtendedColor` (its `zui_extended_color`);
    /// otherwise emission clamps colors to `Color`.
    extended_color: bool = false,
    /// The corner shapes the renderer draws, its `zui_corner_shapes`; the
    /// rest draw `round`. With more than `round`, commands carry each shape.
    corner_shapes: style.CornerShapeSet = .initOne(.round),
    /// How the renderer shows a content stream, its `zui_stream_paths`;
    /// empty removes `stream`.
    stream_paths: streams_module.StreamPaths = .initEmpty(),

    features: Features = .{},
    /// Frames alive at once: one being declared plus those a renderer holds.
    frames_in_flight: u8 = 2,
};

/// Optional features. One that is off costs no code or memory, and calling
/// its API is a compile error.
pub const Features = struct {
    /// The accessibility tree, `Frame.semantics()`.
    semantics: bool = false,
    /// Pointer arbitration among nested elements by `Element.gestures`, and
    /// `manipulation`.
    gestures: bool = true,
    /// Moving a row's children that overflow it onto new lines.
    flex_wrap: bool = false,
    /// `Frame.chromeRegions()`, for a window opened with `title_bar = .custom`.
    chrome_regions: bool = false,
    /// `Frame.sweep()` at the end of every `endFrame`, in any build,
    /// panicking on the first invariant the frame breaks.
    safety_sweeps: bool = std.debug.runtime_safety,
    /// `Decoration.nested_corners`: corners concentric with the nearest
    /// decorated ancestor's or around the children, resolved at emission.
    nested_corners: bool = false,
    /// `Stroke.widths` and `Stroke.colors`: a width and a color at each
    /// point of a path.
    trails: bool = false,
    /// The tracer contract, a type with `zuiBegin` and `zuiEnd`; `void`
    /// compiles tracing out.
    Tracer: type = void,
};

pub const Limits = struct {
    /// Declared per frame, including zui's root.
    max_elements: u32 = 4096,
    /// Nesting of `open` inside `open`, including zui's root.
    max_depth: u16 = 64,
    /// UTF-8 bytes of all `text` content per frame, and of semantic labels
    /// and values, the text around a caret and service calls.
    max_text_bytes: u32 = 64 * 1024,
    /// Per frame. Each wrapped line of text is one.
    max_render_commands: u32 = 8192,
    /// Elements with effects, per frame. Past it, an element is declared
    /// and drawn without its effects.
    max_effects: u32 = 256,
    /// Persistent `(id, type)` entries. A power of two.
    state_slots: u32 = 1024,
    /// Counted from the last frame its element was declared.
    state_frames_until_eviction: u8 = 2,
    /// The segment cache. A power of two.
    measure_cache_entries: u32 = 4096,
    /// The whole-string cache. A power of two.
    string_cache_entries: u32 = 1024,
    /// Fingers, pens and mice touching or hovering at once.
    max_input_contacts: u8 = 10,
    /// Input events kept from one record.
    max_events_per_frame: u16 = 256,
    /// Typed text kept from one record.
    max_text_input_bytes: u16 = 256,
    /// Paths of dropped files kept from one record, each with a 0 byte
    /// after it. 0 keeps no drops.
    max_dropped_path_bytes: u32 = 4096,
    /// Text-contract calls in one frame before its remaining misses are
    /// measured in parallel.
    parallel_measure_threshold: u32 = 256,
    /// Distinct misses one cold frame can batch; the rest are measured inline.
    parallel_measure_capacity: u32 = 4096,
    /// Commands kept for exit animations, with up to `max_text_bytes` of
    /// their text. 0 compiles exit animations out.
    exit_ghost_commands: u32 = 0,
    /// Points of all paths per frame, with as many verbs and weights. 0
    /// compiles paths out: `path` and `beginPath` are then compile errors.
    max_path_points: u32 = 0,
    /// Paths per frame; ignored while `max_path_points` is 0.
    max_paths: u32 = 256,
    /// Service calls per frame, what they point to counted in
    /// `max_text_bytes`. 0 compiles `call` out.
    max_service_calls: u16 = 0,
    /// Content streams shown per frame. Past it, an element showing another
    /// is laid out and draws nothing. Ignored without
    /// `Config.stream_paths`.
    max_streams: u8 = 8,
};

/// One field of `Limits`.
pub const Limit = std.meta.FieldEnum(Limits);

const DebugCount = if (options.debug) u8 else void;
const debug_count_zero: DebugCount = if (options.debug) 0 else {};

pub const Diagnostics = struct {
    exceeded: std.EnumSet(Limit) = .initEmpty(),
    /// What the frame asked for per limit, dropped included; with a
    /// `Tracer`, also state and cache occupancy.
    needed: std.EnumArray(Limit, u32) = .initFill(0),
    /// The first element dropped because a limit was reached.
    first_dropped_id: u64 = 0,
    // u16: one more byte in Diagnostics made declaration up to 3.4% slower.
    /// Saturates at 65535.
    duplicate_ids: u16 = 0,
    unbalanced: bool = false,
    /// Publishes refused by full sources since their previous swap, summed;
    /// a refused item stays its producer's.
    refused_publishes: u32 = 0,
    // A pointer, not a slice, keeps Diagnostics eight bytes smaller.
    /// The `Sources` field that refused first, e.g. "quotes"; empty when
    /// none did.
    first_refusing_source: [*:0]const u8 = "",
    /// Optional commands the renderer does not draw, which emission
    /// replaced: a gradient by its mean color, a shadow by nothing. `ok`
    /// ignores it.
    lowered: command_types.CommandSet = .initEmpty(),
    /// Corner shapes the renderer does not draw, which emission drew round.
    /// Not a failure.
    lowered_corner_shapes: style.CornerShapeSet = .initEmpty(),
    /// A declared `ExtendedColor` lay outside SDR or sRGB's gamut, and the
    /// renderer draws only `Color`, so emission clamped it. Not a failure.
    clamped_colors: bool = false,
    /// Too many floating elements for emission's `z` tracking, so it sorted
    /// the whole frame by `z`, which paints the same. Not a failure.
    sorted_whole_frame: bool = false,
    /// Stacking contexts inside others ordered more floating elements than
    /// emission keeps track of, or the commands left no room to move them,
    /// so some painted in declaration order instead of by `z`.
    unordered_contexts: bool = false,
    /// Icons widgets were asked to draw while the design names no icon
    /// font, so each drew none. Saturates at 255. Not a failure.
    missing_icons: u8 = 0,
    /// With `-Dzui-debug`: the ids the frame asked an input query about
    /// (`clicked`, `pressed`, `click`, `contextRequested`, `doubleTapped`,
    /// `manipulation`) whose elements declare nothing that gives them a hit
    /// region, so the query answers false forever. Saturates at 255. Not a
    /// failure; `Frame.silentInputQueryIds` names them. `void` without it.
    silent_input_queries: DebugCount = debug_count_zero,
    /// With `-Dzui-debug`: queries about ids that did not fit the record of
    /// asked ids, which went unchecked. Saturates at 255. Not a failure.
    unchecked_input_queries: DebugCount = debug_count_zero,

    pub fn ok(self: Diagnostics) bool {
        return self.exceeded.count() == 0 and self.duplicate_ids == 0 and !self.unbalanced and self.refused_publishes == 0 and !self.unordered_contexts;
    }

    /// For applications that would rather stop than draw what fit. Fails
    /// exactly when `ok` is false: `error.CapacityExceeded` for a limit, a
    /// refused publish or unordered contexts, then `error.UnbalancedTree`,
    /// then `error.DuplicateId`.
    ///
    /// ```zig
    /// const frame = ui.endFrame();
    /// try frame.diagnostics.check();
    /// ```
    pub fn check(self: Diagnostics) error{ CapacityExceeded, UnbalancedTree, DuplicateId }!void {
        if (self.exceeded.count() != 0 or self.refused_publishes != 0 or self.unordered_contexts) return error.CapacityExceeded;
        if (self.unbalanced) return error.UnbalancedTree;
        if (self.duplicate_ids != 0) return error.DuplicateId;
    }

    fn addRefusals(self: *Diagnostics, source_name: [*:0]const u8, refused: u32) void {
        if (self.refused_publishes == 0) self.first_refusing_source = source_name;
        self.refused_publishes +|= refused;
    }
};

/// `zui.Element` with a context's own decoration, as `Ui.Element`:
///
/// ```zig
/// fn card(ui: *Ui, id: zui.Id) Ui.Element {
///     return .{ .id = id, .decoration = .{ .background = .rgb(0x202830), .material = .frosted_glass } };
/// }
/// ```
pub fn ElementWith(comptime ContextDecoration: type) type {
    return struct {
        /// Needed for queries, state, scrolling and focus.
        id: Id = .none,
        /// Made at comptime with `zui.static` and referenced, not copied.
        /// `layout` and `decoration` set here replace the style's.
        style: ?style.Static(style.StyleWith(ContextDecoration)) = null,
        layout: ?style.Layout = null,
        decoration: ?ContextDecoration = null,
        /// Gradients, shadows, backdrop blur and a transform; copied at
        /// declaration, so it may point at a local.
        effects: ?*const style.EffectsWith(ColorOf(ContextDecoration)) = null,
        /// The axes on which descendants are cut off.
        clip: style.Axes = .none,
        scroll: ?style.Scroll = null,
        floating: ?style.Floating = null,
        /// Starts a stacking context: floating descendants paint by `z` among
        /// this element's commands.
        isolate: ?bool = null,
        // This and the next three are ?bool, null meaning false: a bool default
        // was stored and reloaded on every open; an optional's folds away.
        /// Takes hover, press and click, and blocks them below it.
        interactive: ?bool = null,
        /// Reachable with Tab; implies `interactive`.
        focusable: ?bool = null,
        /// Tab cycles inside this subtree, as in a dialog.
        focus_scope: ?bool = null,
        /// Still hit-tested, so it blocks what is beneath it, but never pressed,
        /// clicked or focused, and its widget state is `.disabled`.
        disabled: ?bool = null,
        /// The pointer's shape while hovering this element; only interactive
        /// elements set it.
        cursor: ?Cursor = null,
        /// The least width and height the pointer hits it across: its hit
        /// region grows evenly about its box to this, cut by its clip,
        /// without moving or resizing what it draws or how it is laid out.
        hit_size: ?[2]f32 = null,
        /// What this element is to the window manager in a custom title bar;
        /// its own interaction is unchanged. Ignored without
        /// `features.chrome_regions`.
        chrome: ?chrome_module.ChromeKind = null,
        /// What it accepts from pointers; declaring any makes it interactive.
        /// Ignored without `features.gestures`.
        gestures: interaction.Gestures = .{},
        /// What it is to an assistive technology, listed by `Frame.semantics()`.
        semantics: ?semantics_module.Semantics = null,
        /// Keeps its last commands drawing, fading, once it is no longer
        /// declared. Needs an id; ignored while `limits.exit_ghost_commands`
        /// is 0.
        exit: ?exit_module.Exit = null,
    };
}

fn ColorOf(comptime ContextDecoration: type) type {
    return @typeInfo(@FieldType(ContextDecoration, "background")).optional.child;
}

fn checkColor(comptime Color: type) void {
    if (Color != style.Color and Color != style.ExtendedColor) @compileError("zui: Color must be zui.Color or zui.ExtendedColor, got " ++ @typeName(Color));
}

const ContentKind = enum(u8) { none, text, image, custom, stream };

pub const FrameTraits = packed struct(u8) {
    /// A right-to-left environment or a `mirrored` or `right_to_left`
    /// parent; only then does layout resolve mirroring.
    may_mirror: bool = false,
    decorates_text: bool = false,
    /// An element called `shareWidth`.
    shares_widths: bool = false,
    /// The scale is not 1, the viewport is not whole, or the last frame had
    /// fractions.
    expects_fractions: bool = false,
    /// An element called `wrapChildren`.
    wraps_children: bool = false,
    /// The layout rounded the parts of a length that is not whole device
    /// steps itself, so boxes on them do not show that it is not.
    hid_a_fraction: bool = false,
    /// An element called `padWhenOverflowing` or `keepAsWideAs`.
    follows_sizes: bool = false,
    unused: u1 = 0,
};

pub const ElementFlags = packed struct(u32) {
    explicit_id: bool = false,
    interactive: bool = false,
    focusable: bool = false,
    focus_scope: bool = false,
    disabled: bool = false,
    clip_x: bool = false,
    clip_y: bool = false,
    scroll_x: bool = false,
    scroll_y: bool = false,
    top_to_bottom: bool = false,
    floating: bool = false,
    /// A floating element that takes the pointer from what it covers.
    captures_pointer: bool = false,
    /// A floating element cut off by its target's clip.
    clips_to_target: bool = false,
    /// Laid out right to left; set by the layout, only in a frame that may
    /// mirror.
    mirrored: bool = false,
    /// Places its children from the right: `mirrored` or `right_to_left`,
    /// not both.
    reversed: bool = false,
    /// A wrapping row, set by `wrapChildren`.
    wraps: bool = false,
    /// Starts a stacking context without floating.
    isolate: bool = false,
    /// A text with a decoration in the frame's list.
    decorated_text: bool = false,
    /// Declares a hit size, kept in `Frame.hit_sizes`.
    grows_hit: bool = false,
    /// Centered with an odd device step after it, so half a step before the
    /// middle; set by the layout.
    half_a_step_early_x: bool = false,
    half_a_step_early_y: bool = false,
    /// Draws a line over the first row of cells its children could take, and
    /// none over the last; set by the layout.
    has_line_above: bool = false,
    /// A text whose own layout pads its lines.
    padded_text: bool = false,
    unused: u9 = 0,

    pub fn clips(self: ElementFlags) bool {
        return self.clip_x or self.clip_y;
    }

    pub fn clipsOrClipsToTarget(self: ElementFlags) bool {
        return self.clip_x or self.clip_y or self.clips_to_target;
    }

    /// Any flag but direction, mirroring and wrapping: emission records the
    /// element.
    pub fn emits(self: ElementFlags) bool {
        var without_flow = self;
        without_flow.grows_hit = false;
        without_flow.top_to_bottom = false;
        without_flow.mirrored = false;
        without_flow.reversed = false;
        without_flow.wraps = false;
        without_flow.half_a_step_early_x = false;
        without_flow.half_a_step_early_y = false;
        without_flow.has_line_above = false;
        return @as(u32, @bitCast(without_flow)) != 0;
    }

    pub fn scrolls(self: ElementFlags, axis: style.Axis) bool {
        return if (axis == .x) self.scroll_x else self.scroll_y;
    }
};

fn nextPowerOfTwo(value: u32) u32 {
    return std.math.ceilPowerOfTwoAssert(u32, @max(value, 2));
}

pub fn Context(comptime config: Config) type {
    comptime validateConfig(config);
    if (config.Text != void) comptime contracts.checkText(config.Text, config.FontId);
    if (config.features.Tracer != void) comptime contracts.checkTracer(config.features.Tracer);
    if (config.Sources != void) comptime contracts.checkSources(config.Sources);

    return struct {
        const Self = @This();

        pub const limits = config.limits;
        pub const features = config.features;
        /// Frames alive at once; a render thread can hold all but one.
        pub const frames_in_flight = config.frames_in_flight;
        /// The text contract, or `void`.
        pub const Text = config.Text;
        pub const has_sources = config.Sources != void;
        pub const Sources = config.Sources;
        /// A `Sources` field, e.g. `.quotes`.
        pub const SourceField = if (has_sources) std.meta.FieldEnum(Sources) else enum {};
        const source_count = @typeInfo(SourceField).@"enum".fields.len;
        /// What each source received at one `beginFrame`, for replay.
        pub const Deliveries = if (has_sources) sources_module.Deliveries(Sources) else void;
        /// `beginFrame`'s record, with `deliveries` when there are sources.
        pub const FrameRecord = if (has_sources) record_types.FrameRecordWith(Deliveries) else record_types.FrameRecord;
        /// A listener for `relayTo`.
        pub const Relay = record_types.Relay(FrameRecord);

        /// The read-only handle `source(field)` returns.
        pub fn SourceView(comptime field: SourceField) type {
            return @FieldType(Sources, @tagName(field)).View;
        }
        pub const Tracing = trace.Tracing(config.features.Tracer);
        pub const has_text = config.Text != void;
        pub const FontId = config.FontId;
        pub const Color = config.Color;
        /// What the commands carry: `Color`, unless it is `ExtendedColor`
        /// and the renderer does not draw it.
        pub const CommandColor = if (config.extended_color) Color else style.Color;
        pub const clamps_colors = Color != CommandColor;
        pub const TextStyle = style.TextStyleWith(config.FontId, Color);
        pub const UndecoratedTextStyle = style.UndecoratedTextStyleWith(config.FontId, Color);
        pub const MeasureKey = style.MeasureKey(config.FontId);
        /// A renderer's exhaustive `switch` over `payload` covers exactly the
        /// commands it draws.
        pub const RenderCommand = command_types.RenderCommand(.{
            .TextStyle = style.UndecoratedTextStyleWith(config.FontId, CommandColor),
            .TextDecorationIndex = if (max_text_decorations < std.math.maxInt(u16)) u16 else u32,
            .Color = CommandColor,
            .ImageHandle = config.ImageHandle,
            .CustomData = config.CustomData,
            .MaterialHandle = config.MaterialHandle,
            .commands = config.commands,
            .corner_shapes = config.corner_shapes,
            .paths = has_paths,
            .streams = has_streams,
        });
        /// The most decorated texts a frame draws, its exit ghosts' included.
        pub const max_text_decorations = limits.max_elements + limits.exit_ghost_commands;
        /// The focused element's border, kept until its stacking context ends.
        pub const KeptRing = emission.KeptRing(RenderCommand, max_spaces);
        pub const has_streams = config.stream_paths.count() != 0;
        pub const has_image = config.ImageHandle != void;
        /// What `image` declares.
        pub const Image = struct {
            handle: config.ImageHandle,
            /// In layout units. A `fit` image takes this size, and keeps its
            /// proportions when only its width has a rule. Padding goes around it.
            natural_size: ?[2]f32 = null,
            /// Multiplied into the image's pixels; white leaves them unchanged.
            tint: Color = .white,
            /// Clamped to half the shorter side.
            corner_radius: style.CornerRadius = .zero,
            corner_shape: style.CornerShape = .round,
            /// What the audit measures text over the image against; without
            /// it, that text is listed as unmeasured.
            stands_for: ?style.ColorRangeWith(Color) = null,
        };
        // 8, 16 or 32 bits: a u13 is stored in 16 anyway, and every load of it is masked.
        /// An element's index in its frame.
        pub const Index = std.meta.Int(.unsigned, std.math.ceilPowerOfTwoAssert(u16, @max(8, @bitSizeOf(std.math.IntFittingRange(0, limits.max_elements)))));
        pub const none_index: Index = limits.max_elements;
        pub const root_index: Index = 0;
        // Adjacent, so one store zeroes both and one addition counts a flow child.
        pub const ChildCounts = extern struct {
            all: Index align(@sizeOf(BothCounts)),
            /// Children that take part in the flow: `all` minus floating ones.
            in_flow: Index,

            const BothCounts = std.meta.Int(.unsigned, 2 * @bitSizeOf(Index));
            const none: ChildCounts = .{ .all = 0, .in_flow = 0 };

            inline fn count(self: *ChildCounts, comptime floating: bool) void {
                if (floating) {
                    self.all += 1;
                } else {
                    const both: *BothCounts = @ptrCast(self);
                    both.* += 1 << @bitSizeOf(Index) | 1;
                }
            }
        };
        pub const root_id: Id = .of("zui.root");
        pub const max_elements = limits.max_elements;
        pub const max_depth = limits.max_depth;
        const id_table_slots = nextPowerOfTwo(limits.max_elements * 2);

        const TextContract = if (has_text) config.Text else void;
        pub const Cache = if (has_text) text_layout.MeasureCache(config.FontId, limits.measure_cache_entries, limits.string_cache_entries, TextContract, reports_occupancy) else void;
        const reports_occupancy = config.features.Tracer != void;
        pub const measures_in_parallel = has_text and @hasDecl(TextContract, "zui_thread_safe") and TextContract.zui_thread_safe;
        /// Whether the text contract reports break opportunities (`zuiSegment`).
        pub const segments_text = has_text and text_layout.reportsBreaks(TextContract);
        pub const Segmenter = text_layout.Segmenter(TextContract);
        const MeasureBatch = if (measures_in_parallel) parallel_measure.MeasureBatch(MeasureKey, TextContract, limits.parallel_measure_capacity) else void;
        const run_width_capacity = if (has_text) text_layout.maxRuns(limits.max_text_bytes, limits.max_elements) else 0;
        pub const States = state_table.StateTable(limits.state_slots);
        /// Whether the renderer draws transforms.
        pub const draws_transforms = config.commands.contains(.transform) and limits.max_effects != 0;
        pub const max_spaces = if (draws_transforms) limits.max_effects else 0;
        pub const Results = interaction.Results(limits.max_elements, id_table_slots, limits.max_render_commands, features.gestures, max_spaces, limits.max_path_points, if (has_paths) limits.max_paths else 0);
        const InputState = interaction.State(limits.max_input_contacts, limits.max_depth + 1, limits.max_events_per_frame, limits.max_text_input_bytes, limits.max_dropped_path_bytes, features.gestures, features.semantics);
        const takes_service_calls = limits.max_service_calls != 0;
        const keeps_text_bytes = has_text or features.semantics or takes_service_calls;
        pub const keeps_exit_ghosts = limits.exit_ghost_commands != 0;
        pub const nests_corners = features.nested_corners;
        /// Exit snapshots and ghosts kept between frames.
        pub const ExitGhosts = if (keeps_exit_ghosts) exit_module.Ghosts(RenderCommand, limits.exit_ghost_commands, if (has_text) limits.max_text_bytes else 0) else struct {};

        pub const Decoration = style.DecorationWith(Color, config.MaterialHandle, features.nested_corners);
        pub const Border = style.BorderWith(Color);
        pub const Gradient = style.GradientWith(Color);
        pub const Shadow = style.ShadowWith(Color);
        pub const BackdropBlur = style.BackdropBlurWith(Color);
        pub const Effects = style.EffectsWith(Color);
        pub const Style = style.StyleWith(Decoration);
        pub const Element = ElementWith(Decoration);
        const default_layout: style.Layout = .{};

        /// Whether `path` and `beginPath` exist.
        pub const has_paths = limits.max_path_points != 0;
        pub const PathVerb = paths_module.PathVerb;
        pub const PathFill = paths_module.PathFillWith(Color);
        pub const Stroke = paths_module.StrokeWith(Color, features.trails);
        pub const PathStyle = paths_module.PathStyleWith(Color, features.trails);
        /// What `Frame.paths()` returns, in the commands' colors.
        pub const PathData = RenderCommand.PathData;
        pub const PathPaint = paths_module.PathPaintWith(CommandColor);
        pub const no_path: u32 = std.math.maxInt(u32);
        pub const no_paint: u32 = std.math.maxInt(u32);

        pub const PathRecord = struct {
            element: Index,
            first_point: u32,
            point_count: u32,
            first_verb: u32,
            verb_count: u32,
            first_weight: u32,
            fill_paint: u32,
            stroke_paint: u32,
            hit: paths_module.PathHit,
            next: u32,
        };

        const PathCounts = struct {
            points: u32 = 0,
            verbs: u32 = 0,
            weights: u32 = 0,
            paths: u32 = 0,
        };

        const LineIndex = if (limits.max_render_commands <= std.math.maxInt(u16)) u16 else u32;

        pub const TextRecord = struct {
            element: Index,
            bytes_start: u32,
            bytes_len: u32,
            style: UndecoratedTextStyle,
            metrics: text_layout.Metrics,
            string_index: if (has_text) Cache.StringIndex else void,
            first_line: LineIndex,
            line_count: LineIndex,
        };

        /// One element as `Frame.inspect` reports it, valid until the
        /// frame is released.
        pub const ElementView = struct {
            id: u64,
            /// The name its `Id` was made from, kept only in a debug build;
            /// empty for an id made with `dynamic` or none.
            name: id_module.DebugName,
            /// Null for the root.
            parent: ?Index,
            /// One past the last element of its subtree, which is also its
            /// next sibling, if it has one.
            subtree_end: Index,
            /// As laid out, untransformed.
            rect: style.Rect,
            /// `rect` grown about its middle to its hit size, unclipped.
            hit_rect: style.Rect,
            min_size: [2]f32,
            /// The extent of its children plus padding, which it scrolls over.
            content_size: [2]f32,
            flags: ElementFlags,
            layout: *const style.Layout,
            /// Null for an element that draws no background or border.
            decoration: ?*const Decoration,
            effects: ?*const Effects,
            floating: ?style.Floating,
            content: ElementContent,
        };

        pub const ElementContent = union(enum) {
            none,
            text: struct { bytes: []const u8, style: TextStyle },
            image: Image,
            custom: config.CustomData,
            stream: if (has_streams) streams_module.Stream else void,
        };

        /// One frame's memory; only its methods, `diagnostics` and `number`
        /// are API.
        pub const Frame = struct {
            /// Frames since `init`, from 0.
            number: u64,
            /// The record's parameters, for drawing at the right size and scale.
            params: record_types.FrameParams,
            diagnostics: Diagnostics,
            host_requests: HostRequests,

            element_count: u32,
            element_id: [max_elements]u64,
            element_name: [max_elements]id_module.DebugName,
            parent: [max_elements]Index,
            child_counts: [max_elements]ChildCounts,
            /// The element's layout: the default, one copied into `layouts`, or
            /// a static style's.
            layout: [max_elements]*const style.Layout,
            decoration: [max_elements]?*const Decoration,
            content_kind: [max_elements]ContentKind,
            /// Index into the record of the element's `content_kind`; not
            /// written for `.none`.
            content_index: [max_elements]Index,
            size: [max_elements][2]f32,
            min_size: [max_elements][2]f32,
            position: [max_elements][2]f32,
            flags: [max_elements]ElementFlags,
            /// One past the last element of this element's subtree, which is
            /// also its next sibling, if it has one. A container's is only
            /// written when it closes, so it is not valid while it is open.
            subtree_end: [max_elements]Index,
            /// Index into `floatings`. Only written for floating elements;
            /// for any other element it holds whatever an earlier frame left.
            floating_index: [max_elements]Index,
            /// Children's extent plus padding, for scrolling.
            content_size: [max_elements][2]f32,
            /// True for the first child of each line of a wrapping row, set by
            /// the layout. Written only for a wrapping row's children in the
            /// flow.
            starts_line: [if (features.flex_wrap) max_elements else 0]bool,
            /// Between the lines of a wrapping row: its `child_gap`, which
            /// the layout rounds on the vertical axis here. Written only for
            /// an element whose flags say `wraps`.
            line_gaps: [if (features.flex_wrap) max_elements else 0]f32,
            /// Written only for an element whose flags say `grows_hit`.
            hit_sizes: [max_elements][2]f32,
            /// What the element accepts from pointers. Written only for an
            /// element that is interactive or scrolls.
            gestures: [if (features.gestures) max_elements else 0]interaction.Gestures,
            /// The corners emission drew each decorated element with, which
            /// nested corners follow and enclose.
            drawn_corner_radii: [if (features.nested_corners) max_elements else 0]style.CornerRadius,

            /// The configs an element set itself, copied in declaration.
            layouts: [max_elements]style.Layout,
            next_layout: [*]style.Layout,
            decorations: [max_elements]Decoration,
            next_decoration: [*]Decoration,
            /// In declaration order, so sorted; `effects` holds each one's
            /// effects at the same index.
            effect_elements: [limits.max_effects]Index,
            effects: [limits.max_effects]Effects,
            effect_count: u32,
            texts: [if (has_text) max_elements else 0]TextRecord,
            text_count: u32,
            padded_text_count: u32,
            images: [if (has_image) max_elements else 0]Image,
            image_count: u32,
            customs: [max_elements]config.CustomData,
            custom_count: u32,
            floatings: [max_elements]style.Floating,
            floating_count: u32,

            text_bytes: [if (keeps_text_bytes) limits.max_text_bytes else 0]u8,
            text_bytes_used: u32,
            lines: [if (has_text) limits.max_render_commands else 0]text_layout.Line,
            line_count: u32,
            render_commands: [limits.max_render_commands]RenderCommand,
            command_count: u32,

            id_table: [id_table_slots]Index,
            traits: FrameTraits,
            pixels_per_unit: [2]f32,
            held: std.atomic.Value(bool),

            pub fn commands(self: *const Frame) []const RenderCommand {
                return self.render_commands[0..self.command_count];
            }

            /// The elements that declare `semantics`, in tree order, for a
            /// host to bridge to the platform's accessibility API.
            pub fn semantics(self: *const Frame) []const semantics_module.SemanticNode {
                comptime requireFeature(.semantics, "semantics()");
                const list = &self.frameSlot().semantic_list;
                return list.nodes[0..list.count];
            }

            /// The elements that declare `chrome`, in tree order; each
            /// `.title_bar` is followed by a `.client` for each interactive,
            /// disabled or scrolling descendant without chrome. Later regions
            /// are on top. Valid until the frame is released.
            pub fn chromeRegions(self: *const Frame) []const chrome_module.ChromeRegion {
                comptime requireFeature(.chrome_regions, "chromeRegions()");
                const list = &self.frameSlot().chrome_list;
                return list.regions[0..list.region_count];
            }

            /// The decorations `text` commands index, valid until the frame
            /// is released.
            pub fn textDecorations(self: *const Frame) []const RenderCommand.TextDecoration {
                if (!has_text or !self.traits.decorates_text) return &.{};
                const list = &self.frameSlot().text_decoration_list;
                return list.decorations[0..list.count];
            }

            /// The columns every `path` command of the frame indexes, valid
            /// until the frame is released; empty in a context without
            /// paths.
            pub fn paths(self: *const Frame) PathData {
                if (!has_paths) return .empty;
                const list = &self.frameSlot().path_list;
                const trail_points = if (features.trails) list.used.points else 0;
                return .{
                    .points = list.points[0..list.used.points],
                    .verbs = list.verbs[0..list.used.verbs],
                    .weights = list.weights[0..list.used.weights],
                    .widths = list.widths[0..trail_points],
                    .colors = list.colors[0..trail_points],
                    .paints = list.paints[0..list.paint_count],
                };
            }

            /// The first invariant the frame breaks, or null:
            ///
            /// ```zig
            /// try std.testing.expectEqual(null, frame.sweep());
            /// ```
            pub fn sweep(self: *const Frame) ?sweeps.SweepFailure {
                return sweeps.run(Self, self);
            }

            /// With `-Dzui-debug`: the first ids of `diagnostics.silent_input_queries`,
            /// for naming; none without it.
            pub fn silentInputQueryIds(self: *const Frame) []const u64 {
                if (comptime !options.debug) return &.{};
                const named = &self.frameSlot().silent_input_queries;
                return named.ids[0..named.count];
            }

            fn frameSlot(self: *const Frame) *const FrameSlot {
                return @fieldParentPtr("frame", self);
            }

            fn mutableFrameSlot(self: *Frame) *FrameSlot {
                return @fieldParentPtr("frame", self);
            }

            /// What the host should apply with this frame: the cursor and
            /// where text input goes, and the service calls it makes.
            pub fn requests(self: *const Frame) HostRequests {
                return self.host_requests;
            }

            pub fn elementCount(self: *const Frame) Index {
                return @intCast(self.element_count);
            }

            /// Everything the frame keeps of the element at `index`, in
            /// declaration order from the root at 0, for an inspector:
            ///
            /// ```zig
            /// for (0..frame.elementCount()) |index| {
            ///     const element = frame.inspect(@intCast(index));
            ///     if (element.rect.contains(pointer)) hovered = @intCast(index);
            /// }
            /// ```
            pub fn inspect(self: *const Frame, index: Index) ElementView {
                std.debug.assert(index < self.element_count);
                const flags = self.flags[index];
                return .{
                    .id = self.element_id[index],
                    .name = self.element_name[index],
                    .parent = if (index == root_index) null else self.parent[index],
                    .subtree_end = self.subtree_end[index],
                    .rect = self.laidOutRect(index),
                    .hit_rect = self.hitRectOf(index),
                    .min_size = self.min_size[index],
                    .content_size = self.content_size[index],
                    .flags = flags,
                    .layout = self.layout[index],
                    .decoration = self.decoration[index],
                    .effects = self.effectsOf(index),
                    .floating = if (flags.floating) self.floatingOf(index) else null,
                    .content = self.contentOf(index),
                };
            }

            fn laidOutRect(self: *const Frame, index: Index) style.Rect {
                return .{ .x = self.position[index][0], .y = self.position[index][1], .width = self.size[index][0], .height = self.size[index][1] };
            }

            fn hitRectOf(self: *const Frame, index: Index) style.Rect {
                const rect = self.laidOutRect(index);
                return if (self.flags[index].grows_hit) rect.grownTo(self.hit_sizes[index]) else rect;
            }

            fn effectsOf(self: *const Frame, index: Index) ?*const Effects {
                const found = std.sort.binarySearch(Index, self.effect_elements[0..self.effect_count], index, struct {
                    fn order(wanted: Index, element: Index) std.math.Order {
                        return std.math.order(wanted, element);
                    }
                }.order) orelse return null;
                return &self.effects[found];
            }

            fn contentOf(self: *const Frame, index: Index) ElementContent {
                const record_index = self.content_index[index];
                return switch (self.content_kind[index]) {
                    .none => .none,
                    .text => if (has_text) text: {
                        const record = &self.texts[record_index];
                        break :text .{ .text = .{ .bytes = self.text_bytes[record.bytes_start..][0..record.bytes_len], .style = record.style.withDecoration(self.declaredTextDecoration(index)) } };
                    } else unreachable,
                    .image => if (has_image) .{ .image = self.images[record_index] } else unreachable,
                    .custom => .{ .custom = self.customs[record_index] },
                    .stream => if (has_streams) .{ .stream = self.streamOf(index) } else unreachable,
                };
            }

            fn declaredTextDecoration(self: *const Frame, index: Index) style.TextDecorationWith(Color) {
                if (!self.flags[index].decorated_text) return .none;
                const kept = self.textDecorations()[textDecorationIndexOf(self, index)];
                return .{
                    .line = kept.line,
                    .color = if (kept.color) |color| (if (clamps_colors) .fromColor(color) else color) else null,
                    .thickness = kept.thickness,
                    .skips_ink = kept.skips_ink,
                };
            }

            /// The laid-out rectangle of the element with `element_id`, if it was declared.
            pub fn rectOf(self: *const Frame, element_id: Id) ?style.Rect {
                const index = self.lookup(element_id.hash) orelse return null;
                return .{
                    .x = self.position[index][0],
                    .y = self.position[index][1],
                    .width = self.size[index][0],
                    .height = self.size[index][1],
                };
            }

            pub fn children(self: *const Frame, parent: Index) Children {
                return .{ .frame = self, .next_child = parent + 1, .end = self.subtree_end[parent] };
            }

            pub const Children = struct {
                frame: *const Frame,
                next_child: Index,
                end: Index,

                pub fn next(self: *Children) ?Index {
                    if (self.next_child >= self.end) return null;
                    const child = self.next_child;
                    self.next_child = self.frame.subtree_end[child];
                    return child;
                }
            };

            pub fn lookup(self: *const Frame, hash: u64) ?Index {
                var slot: usize = @as(usize, @truncate(hash)) & (id_table_slots - 1);
                while (true) : (slot = (slot + 1) & (id_table_slots - 1)) {
                    const index = self.id_table[slot];
                    if (index == none_index) return null;
                    if (self.element_id[index] == hash) return index;
                }
            }

            pub fn layoutOf(self: *const Frame, index: Index) *const style.Layout {
                return self.layout[index];
            }

            pub fn decorationOf(self: *const Frame, index: Index) ?*const Decoration {
                return self.decoration[index];
            }

            /// The radius the element's corners were drawn with: as nested
            /// corners resolved them, or its declared radius fitted to its
            /// box by `CornerShape.radiusIn`; zero for an element without a
            /// decoration.
            pub fn drawnCornerRadius(self: *const Frame, index: Index) style.CornerRadius {
                const decoration = self.decoration[index] orelse return .zero;
                if (comptime features.nested_corners) return self.drawn_corner_radii[index];
                return decoration.corner_shape.radiusIn(decoration.corner_radius, .{ .width = self.size[index][0], .height = self.size[index][1] });
            }

            /// Text elements use the default layout, so they are `.fit`.
            pub fn sizingOf(self: *const Frame, index: Index, comptime axis: style.Axis) style.Sizing {
                const sizing = &self.layoutOf(index).sizing;
                return if (axis == .x) sizing.width else sizing.height;
            }

            pub fn imageOf(self: *const Frame, index: Index) Image {
                return self.images[self.content_index[index]];
            }

            pub fn streamOf(self: *const Frame, index: Index) streams_module.Stream {
                return self.frameSlot().stream_list.declared[self.content_index[index]];
            }

            pub fn kindOf(self: *const Frame, index: Index) ContentKind {
                return self.content_kind[index];
            }

            pub fn isFloating(self: *const Frame, index: Index) bool {
                return self.flags[index].floating;
            }

            pub fn floatingOf(self: *const Frame, index: Index) style.Floating {
                return self.floatings[self.floating_index[index]];
            }

            fn reset(self: *Frame, number: u64, params: record_types.FrameParams) void {
                self.number = number;
                self.params = params;
                self.element_count = 0;
                self.next_layout = &self.layouts;
                self.next_decoration = &self.decorations;
                self.effect_count = 0;
                self.text_count = 0;
                self.padded_text_count = 0;
                self.image_count = 0;
                self.custom_count = 0;
                self.floating_count = 0;
                self.text_bytes_used = 0;
                self.line_count = 0;
                self.command_count = 0;
                if (features.semantics) self.mutableFrameSlot().semantic_list.count = 0;
                if (features.chrome_regions) {
                    const chrome_list = &self.mutableFrameSlot().chrome_list;
                    chrome_list.declared_count = 0;
                    chrome_list.region_count = 0;
                }
                if (keeps_exit_ghosts) self.mutableFrameSlot().exit_list.count = 0;
                if (has_paths) {
                    const list = &self.mutableFrameSlot().path_list;
                    list.used = .{};
                    list.asked = .{};
                    list.paint_count = 0;
                }
                if (has_streams) {
                    const list = &self.mutableFrameSlot().stream_list;
                    list.declared_count = 0;
                    list.shown_count = 0;
                }
                if (options.debug) self.mutableFrameSlot().silent_input_queries.count = 0;
                self.traits = .{};
                self.diagnostics = .{};
                self.host_requests = .{};
                self.pixels_per_unit = .{ params.scale[0] * params.zoom, params.scale[1] * params.zoom };
                @memset(&self.id_table, none_index);
            }
        };

        /// Lists beside the frame, not in it: any field added to `Frame`, even
        /// zero-sized, reorders its arrays and changes the code of frames
        /// without them.
        const FrameSlot = struct {
            frame: Frame,
            semantic_list: SemanticList,
            chrome_list: ChromeList,
            exit_list: ExitList,
            path_list: PathList,
            service_calls: [limits.max_service_calls]services_module.RecordedServiceCall,
            stream_list: StreamList,
            silent_input_queries: SilentInputQueryList,
            text_decoration_list: TextDecorationList,
        };

        const TextDecorationList = if (has_text) struct {
            /// The declared texts', then the exit ghosts'.
            decorations: [max_text_decorations]RenderCommand.TextDecoration,
            /// Written only in a frame that decorates text.
            count: u32,
            /// Written only for an element whose flags say `decorated_text`.
            index_of_element: [max_elements]RenderCommand.TextDecorationIndex,
        } else struct {};

        pub fn appendTextDecoration(frame: *Frame, decoration: RenderCommand.TextDecoration) RenderCommand.TextDecorationIndex {
            const list = &frame.mutableFrameSlot().text_decoration_list;
            const index = if (frame.traits.decorates_text) list.count else 0;
            list.decorations[index] = decoration;
            list.count = index + 1;
            frame.traits.decorates_text = true;
            return @intCast(index);
        }

        pub fn textDecorationIndexOf(frame: *const Frame, element: Index) RenderCommand.TextDecorationIndex {
            return frame.frameSlot().text_decoration_list.index_of_element[element];
        }

        const StreamList = if (has_streams) struct {
            declared: [max_elements]streams_module.Stream,
            declared_count: u32,
            /// Each stream drawn, once.
            shown: [limits.max_streams]streams_module.StreamId,
            shown_count: u32,
        } else struct {};

        pub fn streamListOf(frame: *Frame) *StreamList {
            return &frame.mutableFrameSlot().stream_list;
        }

        /// Each element's paths are chained in declaration order from
        /// `first_path_of`, which is never cleared: an entry counts only
        /// where the path it names was declared this frame for that element.
        const PathList = if (has_paths) struct {
            points: [limits.max_path_points][2]f32,
            verbs: [limits.max_path_points]PathVerb,
            weights: [limits.max_path_points]f32,
            widths: [if (features.trails) limits.max_path_points else 0]f32,
            colors: [if (features.trails) limits.max_path_points else 0]CommandColor,
            paints: [2 * limits.max_paths]PathPaint,
            records: [limits.max_paths]PathRecord,
            first_path_of: [max_elements]u32,
            last_path_of: [max_elements]u32,
            used: PathCounts,
            /// What the frame's paths asked of each column and of
            /// `max_paths`, those left out included.
            asked: PathCounts,
            paint_count: u32,

            fn firstPathOf(self: *const @This(), element: Index) ?u32 {
                const first = self.first_path_of[element];
                if (first < self.used.paths and self.records[first].element == element) return first;
                return null;
            }
        } else struct {};

        pub fn pathListOf(frame: *const Frame) *const PathList {
            return &frame.frameSlot().path_list;
        }

        /// The first path of `element`; `PathRecord.next` leads to the rest.
        pub inline fn firstPathOf(frame: *const Frame, element: Index) ?u32 {
            if (!has_paths) return null;
            return frame.frameSlot().path_list.firstPathOf(element);
        }

        const ExitList = if (keeps_exit_ghosts) struct {
            elements: [max_elements]Index,
            exits: [max_elements]exit_module.Exit,
            count: u32,
        } else struct {};

        pub fn exitListOf(frame: *const Frame) *const ExitList {
            return &frame.frameSlot().exit_list;
        }

        /// Each element adds at most one region, as itself or as a
        /// `.client` inside a title bar, so the list never overflows.
        const ChromeList = if (features.chrome_regions) struct {
            declared_elements: [max_elements]Index,
            declared_kinds: [max_elements]chrome_module.ChromeKind,
            declared_count: u32,
            regions: [max_elements]chrome_module.ChromeRegion,
            region_count: u32,
        } else struct {};

        const SemanticList = if (features.semantics) struct {
            nodes: [max_elements]semantics_module.SemanticNode,
            /// The element each node describes.
            elements: [max_elements]Index,
            count: u32,
        } else struct {};

        pub const Tracks = layout.WidthTracks(Index, max_elements);
        pub const SizeFollowers = layout.SizeFollowers(Index, max_elements);

        const Memory = struct {
            frames: [config.frames_in_flight]FrameSlot,
            cache: Cache,
            measure_batch: MeasureBatch,
            /// Scratch shared by every frame: the width of each word or
            /// paragraph measured in the current `endFrame`.
            run_widths: [run_width_capacity]f32,
            /// One paragraph's break opportunities, from `zuiSegment`.
            breaks: [if (segments_text) limits.max_text_bytes else 0]u32,
            states: States,
            results: Results,
            input: InputState,
            /// What each source delivered, filled from `zuiDelivery` for a
            /// relay listener.
            relayed_deliveries: Deliveries,
            exit_ghosts: ExitGhosts,
            stream_input: StreamInputMemory,
            input_queries: AskedInputQueries,
            /// Written only in a frame that shares widths.
            width_tracks: Tracks,
            /// Written only in a frame in which an element follows a size.
            size_followers: SizeFollowers,
            rounding: RoundingMemory,
            // Scratch for the emission pass. In `Context`, its kilobytes put
            // the fields every declaration reads a page away from the stack
            // that declaration writes, and the loads waited on those writes.
            emit_levels: [max_depth + 1]emission.EmitLevel(Index, draws_transforms, keeps_exit_ghosts),
            emit_contexts: [max_depth + 1]emission.OpenContext(draws_transforms),
        };

        const RoundingMemory = struct {
            /// Such a frame is seldom alone, so the next looks for fractions
            /// before it lays out rather than after.
            last_frame_had_fractions: bool = false,
            /// What texts cut with an ellipsis added this frame, to take back
            /// when it is laid out again.
            cut_text_bytes: u32 = 0,
            cut_text_bytes_needed: u32 = 0,
        };

        /// The distinct ids an input query asked about this frame, bar those
        /// the previous frame showed with a hit region.
        const AskedInputQueries = if (options.debug) struct {
            ids: [asked_input_query_capacity]u64,
            count: u32,
            unrecorded: u32,
        } else struct {};

        /// The asked ids found without a hit region, kept for naming.
        const SilentInputQueryList = if (options.debug) struct {
            ids: [silent_input_ids_kept]u64,
            count: u32,
        } else struct {};

        const asked_input_query_capacity = 256;
        /// How many ids of `Diagnostics.silent_input_queries` the frame names.
        pub const silent_input_ids_kept = 16;

        /// The frame's events and the elements each was for, kept only
        /// while the last frame declared a stream.
        const StreamInputMemory = if (has_streams) struct {
            events: [limits.max_events_per_frame]streams_module.DeliveredEvent,
            event_count: u32,
            last_frame_declared_one: bool,
        } else struct {};

        /// The bytes `initBuffer` needs; `init` makes one allocation of this size.
        pub const required_bytes: usize = @sizeOf(Memory);
        pub const buffer_alignment = std.atomic.cache_line;

        comptime {
            if (@alignOf(Memory) > buffer_alignment) @compileError("zui: Config payload types need alignment above a cache line, which initBuffer cannot provide");
        }

        memory: *Memory,
        owns_memory: bool,
        text_contract: *TextContract,
        io: std.Io,

        current: ?*Frame = null,
        relay_listener: ?Relay = null,
        next_frame_slot: u8 = 0,
        frames_begun: u64 = 0,
        open_stack: [max_depth]Index = undefined,
        // Not u16: LLVM widens the reload to 32 bits, which cannot forward from a 16-bit store; open stalled, and the box tree declared 39% slower.
        depth: u32 = 0,
        dropped_depth: u32 = 0,

        /// The effects whose transform made each space, so a floating
        /// element its context moves can begin its ancestors' transforms
        /// again where it lands.
        emit_space_effects: [max_spaces]u32 = undefined,
        emit_kept_ring: KeptRing = .{},
        open_path: if (has_paths) OpenPath else void = if (has_paths) .{} else {},

        frame_released: std.Io.Event = .unset,
        now_instant: Instant = .zero,
        on_screen_instant: Instant = .zero,
        previous_on_screen_instant: ?Instant = null,
        frame_requested: bool = false,
        requested_deadline: ?Instant = null,
        current_environment: Environment = .{},
        /// The hover-chain position of the element whose cursor the frame
        /// requests; an element nearer the pointer replaces it.
        cursor_chain_position: usize = no_cursor,
        /// The focused editable's request this frame, its caret's id hash
        /// beside it until the layout gives the caret's rectangle.
        text_input: ?struct { caret: u64, session: record_types.TextInputSession } = null,

        /// Held from `beginFrame` to `endFrame` only: between frames the
        /// sources are the application's alone.
        sources_in_frame: if (has_sources) ?*Sources else void = if (has_sources) null else {},
        /// `frames_begun` when each source was last read; 0 for one never read.
        frames_begun_at_last_read: [source_count]u64 = @splat(0),
        service_calls_made: u32 = 0,

        const no_cursor = std.math.maxInt(usize);

        /// `init(gpa, io, text)`, or `init(gpa, io)` when `Text` is `void`.
        pub const init = if (has_text) initWithText else initWithoutText;
        /// `initBuffer(buffer, io, text)`, or `initBuffer(buffer, io)` when `Text` is `void`.
        pub const initBuffer = if (has_text) initBufferWithText else initBufferWithoutText;

        fn initWithText(gpa: std.mem.Allocator, io: std.Io, text_contract: *TextContract) std.mem.Allocator.Error!Self {
            return initAllocated(gpa, io, text_contract);
        }

        fn initWithoutText(gpa: std.mem.Allocator, io: std.Io) std.mem.Allocator.Error!Self {
            return initAllocated(gpa, io, undefined);
        }

        fn initBufferWithText(buffer: []align(buffer_alignment) u8, io: std.Io, text_contract: *TextContract) error{BufferTooSmall}!Self {
            return initInBuffer(buffer, io, text_contract);
        }

        fn initBufferWithoutText(buffer: []align(buffer_alignment) u8, io: std.Io) error{BufferTooSmall}!Self {
            return initInBuffer(buffer, io, undefined);
        }

        fn initAllocated(gpa: std.mem.Allocator, io: std.Io, text_contract: *TextContract) std.mem.Allocator.Error!Self {
            const memory = try gpa.create(Memory);
            var self: Self = .{ .memory = memory, .owns_memory = true, .text_contract = text_contract, .io = io };
            self.prepareMemory();
            return self;
        }

        fn initInBuffer(buffer: []align(buffer_alignment) u8, io: std.Io, text_contract: *TextContract) error{BufferTooSmall}!Self {
            if (buffer.len < required_bytes) return error.BufferTooSmall;
            var self: Self = .{ .memory = @ptrCast(@alignCast(buffer.ptr)), .owns_memory = false, .text_contract = text_contract, .io = io };
            self.prepareMemory();
            return self;
        }

        fn prepareMemory(self: *Self) void {
            if (has_text) self.memory.cache.reset();
            if (measures_in_parallel) self.memory.measure_batch.clearAll();
            self.memory.states.reset();
            self.memory.results.reset();
            self.memory.input.reset();
            self.memory.rounding = .{};
            self.memory.size_followers.count = 0;
            if (keeps_exit_ghosts) self.memory.exit_ghosts.reset();
            if (has_streams) {
                self.memory.stream_input.event_count = 0;
                self.memory.stream_input.last_frame_declared_one = false;
            }
            if (options.debug) self.forgetAskedInputQueries();
            for (&self.memory.frames) |*frame_slot| {
                const frame = &frame_slot.frame;
                frame.held = .init(false);
                frame.element_count = 0;
                if (options.debug) frame_slot.silent_input_queries.count = 0;
            }
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            if (self.owns_memory) gpa.destroy(self.memory);
            self.* = undefined;
        }

        /// `beginFrame(record, sources)`, or `beginFrame(record)` without
        /// sources. Applies the record, then swaps each source in field order
        /// or injects `record.deliveries`. Waits while a renderer holds every
        /// frame.
        pub const beginFrame = if (has_sources) beginFrameWithSources else beginFrameWithoutSources;
        /// `beginFrame` for hosts that cannot block.
        pub const tryBeginFrame = if (has_sources) tryBeginFrameWithSources else tryBeginFrameWithoutSources;

        /// Whether `beginFrame` would not wait. Only the thread that begins
        /// frames takes one, so the answer holds until it does.
        pub fn hasFreeFrame(self: *const Self) bool {
            for (&self.memory.frames) |*slot| {
                if (!slot.frame.held.load(.acquire)) return true;
            }
            return false;
        }

        fn beginFrameWithSources(self: *Self, record: *const FrameRecord, sources: *Sources) void {
            self.beginWaiting(record, sources);
        }

        fn beginFrameWithoutSources(self: *Self, record: *const FrameRecord) void {
            self.beginWaiting(record, {});
        }

        fn tryBeginFrameWithSources(self: *Self, record: *const FrameRecord, sources: *Sources) error{NoFreeFrame}!void {
            return self.tryBegin(record, sources);
        }

        fn tryBeginFrameWithoutSources(self: *Self, record: *const FrameRecord) error{NoFreeFrame}!void {
            return self.tryBegin(record, {});
        }

        const SourcesPointer = if (has_sources) *Sources else void;

        fn beginWaiting(self: *Self, record: *const FrameRecord, sources: SourcesPointer) void {
            if (self.current != null) @panic("zui: beginFrame() called again before endFrame()");
            const zone = Tracing.begin(.begin_frame);
            defer zone.end();
            const waiting = Tracing.begin(.wait_for_frame);
            const frame = self.waitForFreeFrame();
            waiting.end();
            self.begin(frame, record, sources);
        }

        fn tryBegin(self: *Self, record: *const FrameRecord, sources: SourcesPointer) error{NoFreeFrame}!void {
            if (self.current != null) @panic("zui: beginFrame() called again before endFrame()");
            const zone = Tracing.begin(.begin_frame);
            defer zone.end();
            const waiting = Tracing.begin(.wait_for_frame);
            const free_frame = self.takeFreeFrame();
            waiting.end();
            self.begin(free_frame orelse return error.NoFreeFrame, record, sources);
        }

        fn begin(self: *Self, frame: *Frame, record: *const FrameRecord, sources: SourcesPointer) void {
            frame.reset(self.frames_begun, record.params);
            if (options.debug) self.forgetAskedInputQueries();
            self.frames_begun += 1;
            self.previous_on_screen_instant = if (self.frames_begun > 1) self.on_screen_instant else null;
            self.now_instant = record.params.now;
            self.on_screen_instant = record.params.expectedOnScreen();
            self.frame_requested = false;
            self.requested_deadline = null;
            self.cursor_chain_position = no_cursor;
            self.text_input = null;
            if (has_text) self.memory.cache.generation +%= 1;
            const evicting = Tracing.begin(.evict_state);
            self.memory.states.evict(self.stateGeneration(), limits.state_frames_until_eviction);
            evicting.end();
            const applying = Tracing.begin(.apply_events);
            self.applyEvents(frame, record.events, record.origin_starts);
            applying.end();
            if (has_sources) self.swapSources(frame, record, sources);
            if (self.relay_listener) |listener| self.relay(listener, record, sources);
            self.current = frame;
            self.dropped_depth = 0;
            self.depth = 0;
            frame.traits.may_mirror = self.current_environment.direction == .right_to_left;
            frame.traits.expects_fractions = self.memory.rounding.last_frame_had_fractions or !layout.hasUnitScaleAndWholeViewport(frame);
            self.memory.rounding.cut_text_bytes = 0;
            self.memory.rounding.cut_text_bytes_needed = 0;

            const root_layout: style.Layout = .{
                .direction = .top_to_bottom,
                .sizing = .{ .width = .fixed(record.params.viewport[0]), .height = .fixed(record.params.viewport[1]) },
            };
            const root = self.appendElement(frame, true, root_id, .{ .layout = root_layout }, .none, 0) orelse unreachable;
            self.open_stack[0] = root;
            self.depth = 1;
            frame.diagnostics.needed.set(.max_depth, 1);
        }

        /// Blocks until a renderer releases a frame. Resetting the event
        /// before the second check closes the race with a `release` that
        /// lands between the check and the wait.
        fn waitForFreeFrame(self: *Self) *Frame {
            while (true) {
                if (self.takeFreeFrame()) |frame| return frame;
                self.frame_released.reset();
                if (self.takeFreeFrame()) |frame| return frame;
                self.frame_released.waitUncancelable(self.io);
            }
        }

        fn takeFreeFrame(self: *Self) ?*Frame {
            for (0..config.frames_in_flight) |offset| {
                const slot = (self.next_frame_slot + offset) % config.frames_in_flight;
                const frame = &self.memory.frames[slot].frame;
                if (!frame.held.load(.acquire)) {
                    self.next_frame_slot = @intCast((slot + 1) % config.frames_in_flight);
                    return frame;
                }
            }
            return null;
        }

        fn swapSources(self: *Self, frame: *Frame, record: *const FrameRecord, sources: *Sources) void {
            self.sources_in_frame = sources;
            if (source_count == 0) return;
            const swapping = Tracing.begin(.swap_sources);
            defer swapping.end();
            if (record.deliveries) |deliveries| {
                inline for (@typeInfo(Sources).@"struct".fields) |field| {
                    @field(sources, field.name).zuiInject(&@field(deliveries, field.name));
                }
                return;
            }
            inline for (@typeInfo(Sources).@"struct".fields) |field| {
                const source_value = &@field(sources, field.name);
                source_value.zuiSwap();
                if (@hasDecl(field.type, "zuiRefusedCount")) {
                    const refused = source_value.zuiRefusedCount();
                    if (refused != 0) frame.diagnostics.addRefusals(field.name, refused);
                }
            }
        }

        /// Hands `listener` the record as applied: the events kept, and the
        /// deliveries a replay injected or each source reports it received.
        fn relay(self: *Self, listener: Relay, record: *const FrameRecord, sources: SourcesPointer) void {
            const relaying = Tracing.begin(.relay);
            defer relaying.end();
            var applied: FrameRecord = .{
                .params = record.params,
                .events = record.events[0..@min(record.events.len, limits.max_events_per_frame)],
                .origin_starts = record.origin_starts,
            };
            if (has_sources) applied.deliveries = record.deliveries orelse delivered: {
                const delivered = &self.memory.relayed_deliveries;
                inline for (@typeInfo(Sources).@"struct".fields) |field| {
                    @field(sources, field.name).zuiDelivery(&@field(delivered, field.name));
                }
                break :delivered delivered;
            };
            listener.relay(&applied);
        }

        /// Lets each source settle its own demand, such as the keys this
        /// frame asked it for.
        fn settleSources(self: *Self, frame: *const Frame) void {
            const sources = self.sources_in_frame.?;
            self.sources_in_frame = null;
            const info: sources_module.EndFrameInfo = .{ .frame_number = frame.number, .frames_in_flight = config.frames_in_flight };
            inline for (@typeInfo(Sources).@"struct".fields) |field| {
                if (@hasDecl(field.type, "zuiEndFrame")) @field(sources, field.name).zuiEndFrame(info);
            }
        }

        /// Always returns a frame to draw. If a limit was exceeded, the
        /// part that fit was laid out, and `frame.diagnostics` says which
        /// limit to raise.
        pub fn endFrame(self: *Self) *const Frame {
            const frame = self.current orelse @panic("zui: endFrame() called without beginFrame()");
            const zone = Tracing.begin(.end_frame);
            defer zone.end();
            if (has_paths and self.open_path.active) self.endPathLeftOpen(frame);
            if (self.depth != 1 or self.dropped_depth != 0) self.reportUnbalanced(frame);
            frame.subtree_end[root_index] = @intCast(frame.element_count);
            const needed = &frame.diagnostics.needed;
            needed.set(.max_elements, needed.get(.max_elements) + frame.element_count);
            needed.set(.max_text_bytes, needed.get(.max_text_bytes) + frame.text_bytes_used);
            needed.set(.max_effects, needed.get(.max_effects) + frame.effect_count);
            if (has_paths) {
                const asked = &frame.frameSlot().path_list.asked;
                needed.set(.max_path_points, @max(asked.points, asked.verbs, asked.weights));
                needed.set(.max_paths, asked.paths);
            }

            layout.run(Self, self, frame);
            @call(.never_inline, emission.run, .{ Self, self, frame });
            if (reports_occupancy) self.reportOccupancy(frame);
            if (features.semantics) self.finishSemantics(frame);
            if (features.chrome_regions) if (frame.frameSlot().chrome_list.declared_count != 0) finishChrome(frame);
            if (features.safety_sweeps) if (frame.sweep()) |failure| panicOnSweepFailure(frame, failure);
            if (self.text_input != null) @call(.never_inline, finishTextInput, .{ self, frame });
            if (self.memory.input.cursor_may_be_held) @call(.never_inline, requestHeldCursor, .{ self, frame });

            const results = &self.memory.results;
            results.has_frame = true;
            if (options.debug) self.reportSilentInputQueries(frame);
            const focus = &self.memory.input.focus;
            if (focus.* != 0 and !results.isFocusable(focus.*)) focus.* = 0;
            if (has_sources) self.settleSources(frame);
            if (has_streams) self.memory.stream_input.last_frame_declared_one = frame.frameSlot().stream_list.declared_count != 0;

            frame.held.store(true, .release);
            self.current = null;
            return frame;
        }

        fn forgetAskedInputQueries(self: *Self) void {
            self.memory.input_queries.count = 0;
            self.memory.input_queries.unrecorded = 0;
        }

        /// Names the asked ids whose elements this frame declared without a
        /// hit region.
        fn reportSilentInputQueries(self: *Self, frame: *Frame) void {
            const asked = &self.memory.input_queries;
            const named = &frame.mutableFrameSlot().silent_input_queries;
            frame.diagnostics.unchecked_input_queries = std.math.lossyCast(u8, asked.unrecorded);
            for (asked.ids[0..asked.count]) |hash| {
                const entry = self.memory.results.find(hash) orelse continue;
                if (entry.region != Results.no_region) continue;
                frame.diagnostics.silent_input_queries +|= 1;
                if (named.count < named.ids.len) {
                    named.ids[named.count] = hash;
                    named.count += 1;
                }
            }
        }

        fn panicOnSweepFailure(frame: *const Frame, failure: sweeps.SweepFailure) noreturn {
            @branchHint(.cold);
            switch (failure.at) {
                .element => |element| std.debug.panic("zui: frame {d} broke the invariant {t} at element {f}", .{
                    frame.number, failure.invariant, nameOf(frame, @intCast(element)),
                }),
                .command => |command| std.debug.panic("zui: frame {d} broke the invariant {t} at command {d}", .{
                    frame.number, failure.invariant, command,
                }),
            }
        }

        fn reportUnbalanced(self: *Self, frame: *Frame) void {
            if (std.debug.runtime_safety and self.depth > 1) {
                const innermost = self.open_stack[self.depth - 1];
                std.debug.panic("zui: endFrame() with {d} element(s) still open; the innermost is {f}", .{
                    self.depth - 1, nameOf(frame, innermost),
                });
            }
            frame.diagnostics.unbalanced = true;
            for (self.open_stack[1..self.depth]) |still_open| frame.subtree_end[still_open] = @intCast(frame.element_count);
            self.depth = 1;
            self.dropped_depth = 0;
        }

        /// From the next `beginFrame`, hands `listener` each record as
        /// applied, with each source's deliveries; `null` detaches it.
        pub fn relayTo(self: *Self, listener: ?Relay) void {
            self.relay_listener = listener;
        }

        /// Returns the frame's memory. Safe to call from any thread.
        pub fn release(self: *Self, frame: *const Frame) void {
            const mutable: *Frame = @constCast(frame);
            mutable.held.store(false, .release);
            self.frame_released.set(self.io);
        }

        /// When the host should run the next frame: at once if a source has
        /// something unswapped, at the next display frame if requested, at the
        /// earliest `requestFrameAt`, else on input. `nextFrame(sources)`, or
        /// `nextFrame()` without sources; call it after the loader.
        pub const nextFrame = if (has_sources) nextFrameWithSources else nextFrameWithoutSources;

        fn nextFrameWithSources(self: *const Self, sources: *const Sources) NextFrame {
            inline for (@typeInfo(Sources).@"struct".fields) |field| {
                if (@hasDecl(field.type, "zuiPending") and @field(sources, field.name).zuiPending()) return .immediately;
            }
            return self.nextFrameWithoutSources();
        }

        fn nextFrameWithoutSources(self: *const Self) NextFrame {
            if (self.frame_requested) return .next_display_frame;
            if (self.requested_deadline) |deadline| return .{ .at = deadline };
            return .on_event;
        }

        /// Asks for one more frame, when the surface next takes one: a
        /// running animation asks each frame.
        pub fn requestFrame(self: *Self) void {
            self.frame_requested = true;
        }

        /// Counts an icon this frame was asked to draw but had no font for
        /// in `Diagnostics.missing_icons`, for a widget that drew none.
        pub fn countMissingIcon(self: *Self) void {
            const frame = self.declaring();
            frame.diagnostics.missing_icons +|= 1;
        }

        /// Asks for a frame at `instant`, e.g. the caret's next blink.
        pub fn requestFrameAt(self: *Self, instant: Instant) void {
            if (self.requested_deadline) |deadline| if (!instant.isBefore(deadline)) return;
            self.requested_deadline = instant;
        }

        pub fn stateGeneration(self: *const Self) u32 {
            return @truncate(self.frames_begun);
        }

        pub fn measureKeyOf(text_style: UndecoratedTextStyle, zoom: f32) MeasureKey {
            return .{ .font = text_style.font, .size = text_style.size * zoom, .letter_spacing = text_style.letter_spacing * zoom };
        }

        pub fn measurer(self: *Self, text_style: UndecoratedTextStyle, zoom: f32) text_layout.Measurer(Cache, TextContract) {
            return .{ .cache = &self.memory.cache, .text_contract = self.text_contract, .key = measureKeyOf(text_style, zoom), .inverse_zoom = 1 / zoom, .segmenter = self.segmenter() };
        }

        /// How the layout passes split a text that wraps at words.
        pub fn segmenter(self: *Self) Segmenter {
            return if (segments_text) .{ .text_contract = self.text_contract, .breaks = &self.memory.breaks } else .{};
        }

        /// The size of `content` in layout units, through the measurement cache.
        pub fn measureText(self: *Self, content: []const u8, text_style: TextStyle) [2]f32 {
            if (!has_text) @compileError("zui: measureText() needs Config.Text set to a text contract");
            const frame = self.current orelse @panic("zui: measureText() is only available between beginFrame() and endFrame()");
            return self.measurer(text_style.withoutDecoration(), frame.params.zoom).measure(content);
        }

        /// The current frame's viewport, from its record.
        pub fn viewport(self: *const Self) [2]f32 {
            const frame = self.current orelse @panic("zui: viewport() is only known between beginFrame() and endFrame()");
            return frame.params.viewport;
        }

        /// The current frame's device steps (pixels or cells) per layout unit
        /// on each axis: scale times zoom. Round an inset to whole steps:
        ///
        /// ```zig
        /// const steps_per_unit = ui.pixelsPerUnit();
        /// const inset_x = @round(2 * steps_per_unit[0]) / steps_per_unit[0];
        /// ```
        pub fn pixelsPerUnit(self: *const Self) [2]f32 {
            const frame = self.current orelse @panic("zui: pixelsPerUnit() is only known between beginFrame() and endFrame()");
            return frame.pixels_per_unit;
        }

        /// As the host last reported it through `environment` events.
        pub fn environment(self: *const Self) *const Environment {
            return &self.current_environment;
        }

        /// Whether the element open now lays out right to left, as layout
        /// will resolve it: the innermost `mirrored` that is not
        /// `.inherit` among it and its ancestors, or else the environment's
        /// `direction`. A widget that places or steers by arithmetic of its
        /// own reads this, so it mirrors exactly where its layout does:
        ///
        /// ```zig
        /// const toward_end: f32 = if (ui.mirrored()) -1 else 1;
        /// ```
        pub fn mirrored(self: *const Self) bool {
            const frame = self.current orelse @panic("zui: mirrored() is only known between beginFrame() and endFrame()");
            var depth = self.depth;
            while (depth > 0) {
                depth -= 1;
                switch (frame.layoutOf(self.open_stack[depth]).mirrored) {
                    .inherit => {},
                    .yes => return true,
                    .no => return false,
                }
            }
            return self.current_environment.direction == .right_to_left;
        }

        /// The read-only view of one source, as this frame's swap left it:
        /// `ui.source(.quotes).items()`. Reading it is the frame's demand
        /// for it, which `framesSinceRead` reports to the loader.
        pub const source = if (has_sources) sourceOf else sourceWithoutSources;

        fn sourceOf(self: *Self, comptime field: SourceField) SourceView(field) {
            const sources = self.sources_in_frame orelse @panic("zui: source() is only available between beginFrame() and endFrame()");
            self.frames_begun_at_last_read[@intFromEnum(field)] = self.frames_begun;
            return @field(sources, @tagName(field)).zuiView();
        }

        fn sourceWithoutSources(_: *Self, comptime _: @EnumLiteral()) void {
            @compileError("zui: source() needs Config.Sources set to a struct of sources");
        }

        /// 0 when the last ended frame (or the current one) read the source, 1
        /// for the frame before, `maxInt(u64)` when none has. Counts frames,
        /// not time.
        pub const framesSinceRead = if (has_sources) framesSinceReadOf else framesSinceReadWithoutSources;

        fn framesSinceReadOf(self: *const Self, comptime field: SourceField) u64 {
            const frames_begun_at_read = self.frames_begun_at_last_read[@intFromEnum(field)];
            if (frames_begun_at_read == 0) return std.math.maxInt(u64);
            const frames_ended = self.frames_begun - @intFromBool(self.current != null);
            return frames_ended -| frames_begun_at_read;
        }

        fn finishTextInput(self: *Self, frame: *Frame) void {
            const requested = self.text_input.?;
            const caret_rect = frame.rectOf(.{ .hash = requested.caret }) orelse return;
            var session = requested.session;
            session.caret = caret_rect;
            session.bounds = frame.rectOf(.{ .hash = session.field }) orelse caret_rect;
            frame.host_requests.text_input = session;
        }

        fn framesSinceReadWithoutSources(_: *const Self, comptime _: @EnumLiteral()) u64 {
            @compileError("zui: framesSinceRead() needs Config.Sources set to a struct of sources");
        }

        /// Opens the text-input session for `request.editable` if it is
        /// focused, copying its surrounding text against `max_text_bytes`.
        /// Call it each frame, then apply `typedText()`, `textEdits()` and
        /// `composition()`:
        ///
        /// ```zig
        /// ui.requestTextInput(.{ .editable = id, .caret = id.child("caret"), .text = text, .selection = .{ caret, caret }, .revision = revision });
        /// ```
        pub fn requestTextInput(self: *Self, request: input.TextInputRequest) void {
            const frame = self.declaring();
            if (!self.focused(request.editable)) return;
            var hints = request.hints;
            hints.concealed = hints.concealed or request.purpose == .password or request.purpose == .pin;
            const range: [2]u32 = if (hints.concealed) .{ 0, 0 } else record_types.TextInputSession.surroundingRange(request.text, request.selection);
            const surrounding = if (keeps_text_bytes) self.keepFrameText(frame, request.editable.hash, request.text[range[0]..range[1]]) else "";
            self.text_input = .{ .caret = request.caret.hash, .session = .{
                .field = request.editable.hash,
                .caret = .{},
                .surrounding = surrounding,
                .surrounding_start = range[0],
                .selection = request.selection,
                .composing = request.composing,
                .revision = request.revision,
                .purpose = request.purpose,
                .hints = hints,
                .enter = request.enter,
            } };
        }

        /// Asks for a host service, carried out by `zui_app` after the frame
        /// ends; a replay carries out nothing. A call that does not fit
        /// `max_text_bytes` or `max_service_calls` is dropped and never
        /// answered. The answer, or a failure, is published into source
        /// `answer`, a source of `zui.ServiceReply(n)`, under the returned
        /// request; null drops it.
        ///
        /// ```zig
        /// if (widgets.button(ui, .of("copy"), "Copy link", .{})) _ = ui.call(.{ .write_clipboard = link }, null);
        /// if (widgets.button(ui, .of("open"), "Open", .{})) app.opening = ui.call(.{ .show_file_dialog = .{} }, .replies);
        /// var replies = ui.source(.replies).items();
        /// while (replies.next()) |reply| if (reply.request == app.opening) app.open(reply);
        /// ```
        pub fn call(self: *Self, service_call: services_module.ServiceCall, comptime answer: ?SourceField) services_module.ServiceRequest {
            if (!takes_service_calls) @compileError("zui: call() needs Config.limits.max_service_calls above 0");
            const answer_source: ?u16 = comptime if (answer) |field| answerSourceIndex(field) else null;
            const frame = self.declaring();
            // Counted from 1, where a name's hash seldom falls.
            self.service_calls_made +%= 1;
            const request: services_module.ServiceRequest = @enumFromInt(self.service_calls_made);

            const needed = &frame.diagnostics.needed;
            needed.set(.max_service_calls, needed.get(.max_service_calls) + 1);
            const recorded = &frame.mutableFrameSlot().service_calls;
            const count = frame.host_requests.services.len;
            if (count == recorded.len) {
                self.recordOverflow(frame, .max_service_calls, 0);
                return request;
            }
            var frame_copy: services_module.DeepCopy = .{ .bytes = &frame.text_bytes, .used = frame.text_bytes_used };
            const kept_call = frame_copy.copy(services_module.ServiceCall, service_call);
            if (!frame_copy.fits()) {
                self.countDroppedTextBytes(frame, frame_copy.used - frame.text_bytes_used);
                self.recordOverflow(frame, .max_text_bytes, 0);
                return request;
            }
            frame.text_bytes_used = @intCast(frame_copy.used);
            recorded[count] = .{ .request = request, .answer_source = answer_source, .call = kept_call };
            frame.host_requests.services = recorded[0 .. count + 1];
            return request;
        }

        fn answerSourceIndex(comptime field: SourceField) u16 {
            const Source = @FieldType(Sources, @tagName(field));
            if (!services_module.takesServiceReplies(Source)) @compileError("zui: call() answers into a source whose publish takes a zui.ServiceReply(n), but `" ++ @tagName(field) ++ "` is " ++ @typeName(Source));
            return @intFromEnum(field);
        }

        /// The current record's `now`: when it was polled, which timers,
        /// gestures and deadlines measure from.
        pub fn now(self: *const Self) Instant {
            return self.now_instant;
        }

        /// When this frame is expected on screen: the record's predicted
        /// instant, or its `now`. Animation reads it. Ask for a deadline in
        /// this timeline at the same distance from `now`:
        ///
        /// ```zig
        /// ui.requestFrameAt(ui.now().addNanoseconds(starts_at.nanoseconds -| ui.expectedOnScreen().nanoseconds));
        /// ```
        pub fn expectedOnScreen(self: *const Self) Instant {
            return self.on_screen_instant;
        }

        /// Seconds between this record's `expectedOnScreen()` and the
        /// previous one's; 0 on the first frame, and when a record expects
        /// its frame no later than the previous one's.
        pub fn dt(self: *const Self) f32 {
            const previous = self.previous_on_screen_instant orelse return 0;
            return self.on_screen_instant.secondsSince(previous);
        }

        /// How many times the cache has called the text contract.
        pub fn measureCalls(self: *const Self) u64 {
            if (!has_text) return 0;
            return self.memory.cache.measure_calls;
        }

        pub inline fn open(self: *Self, element: Element) void {
            const frame = self.declaring();
            if (self.dropped_depth > 0) {
                self.dropped_depth += 1;
                self.countDropped(frame, .max_elements);
                return;
            }
            const attempted_depth: u32 = self.depth + 1;
            if (attempted_depth > frame.diagnostics.needed.get(.max_depth)) frame.diagnostics.needed.set(.max_depth, attempted_depth);
            if (self.depth >= max_depth) {
                self.recordOverflow(frame, .max_depth, element.id.hash);
                self.dropped_depth = 1;
                return;
            }
            const index = self.appendElement(frame, false, element.id, element, .none, 0) orelse {
                self.dropped_depth = 1;
                return;
            };
            self.open_stack[self.depth] = index;
            self.depth += 1;
        }

        pub fn close(self: *Self) void {
            const frame = self.declaring();
            if (self.dropped_depth > 0) {
                self.dropped_depth -= 1;
                return;
            }
            if (self.depth <= 1) {
                if (std.debug.runtime_safety) @panic("zui: close() without a matching open()");
                frame.diagnostics.unbalanced = true;
                return;
            }
            if (has_paths and self.open_path.active and self.open_path.element == self.open_stack[self.depth - 1]) self.endPathLeftOpen(frame);
            self.depth -= 1;
            frame.subtree_end[self.open_stack[self.depth]] = @intCast(frame.element_count);
        }

        /// Makes the row just opened wrap children that overflow onto new
        /// lines, each as tall as its tallest child and `child_gap` apart;
        /// `child_alignment` places children and lines. A column does not
        /// wrap.
        ///
        /// ```zig
        /// ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8 } });
        /// ui.wrapChildren();
        /// for (app.tags) |tag| widgets.chip(ui, tag);
        /// ui.close();
        /// ```
        pub fn wrapChildren(self: *Self) void {
            comptime requireFeature(.flex_wrap, "wrapChildren()");
            const frame = self.declaring();
            if (self.dropped_depth > 0) return;
            const row = self.open_stack[self.depth - 1];
            if (frame.flags[row].top_to_bottom) return;
            frame.flags[row].wraps = true;
            frame.traits.wraps_children = true;
            frame.line_gaps[row] = frame.layoutOf(row).child_gap;
        }

        /// Puts the element just opened in the width track `track`: every
        /// member, wherever it is, is as wide as the widest, in this frame.
        /// One still narrows when its own row lacks the room.
        ///
        /// ```zig
        /// for (app.fields) |field| {
        ///     ui.open(.{ .layout = .{ .child_gap = 8 } });
        ///     defer ui.close();
        ///     ui.open(.{});
        ///     ui.shareWidth(.of("form.labels"), .shared);
        ///     ui.text(field.name, .{});
        ///     ui.close();
        ///     fieldEditor(ui, field);
        /// }
        /// ```
        pub fn shareWidth(self: *Self, track: Id, width: style.TrackWidth) void {
            const frame = self.declaring();
            if (self.dropped_depth > 0) return;
            const tracks = &self.memory.width_tracks;
            if (!frame.traits.shares_widths) {
                frame.traits.shares_widths = true;
                tracks.clear();
            }
            tracks.join(self.open_stack[self.depth - 1], track.hash, width);
        }

        /// Pads the element just opened by `padding` more while the content of
        /// `view` is longer along `axis` than `view` is: at its end for `.y`
        /// and at its bottom for `.x`, where that axis's scrollbar lies. The
        /// layout decides it in this frame.
        ///
        /// ```zig
        /// ui.open(.{ .id = lines_id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
        /// ui.padWhenOverflowing(log_id, .y, widgets.scrollbarRoom(ui));
        /// ```
        pub fn padWhenOverflowing(self: *Self, view: Id, axis: style.Axis, padding: f32) void {
            self.followSize(view, switch (axis) {
                .x => .bottom_padding,
                .y => .end_padding,
            }, padding);
        }

        /// Makes the element just opened, whose width is `.fit` or grows, at
        /// least as wide as `target` is in this frame, within its own `max`,
        /// wherever outside it `target` is declared.
        ///
        /// ```zig
        /// ui.open(.{ .id = list_id, .floating = .{ .attach_to = .{ .element = field_id }, .beside = .{ .gap = 4 } }, .layout = .{ .direction = .top_to_bottom } });
        /// ui.keepAsWideAs(field_id);
        /// ```
        pub fn keepAsWideAs(self: *Self, target: Id) void {
            self.followSize(target, .least_width, 0);
        }

        fn followSize(self: *Self, followed: Id, taken: SizeFollowers.Taken, padding: f32) void {
            const frame = self.declaring();
            if (self.dropped_depth > 0) return;
            const followers = &self.memory.size_followers;
            if (!frame.traits.follows_sizes) {
                frame.traits.follows_sizes = true;
                followers.startFrame();
            }
            const element = self.open_stack[self.depth - 1];
            if (!followers.add(Self, frame, element, followed.hash, taken, padding)) self.recordOverflow(frame, .max_elements, followed.hash);
        }

        /// A leaf element: `open` and `close` in one call.
        pub inline fn box(self: *Self, element: Element) void {
            _ = self.leaf(element, .none, 0);
        }

        /// A leaf showing `content`. The bytes are copied, so the caller's
        /// buffer may be reused immediately.
        pub inline fn text(self: *Self, content: []const u8, text_style: TextStyle) void {
            if (!has_text) @compileError("zui: text() needs Config.Text set to a text contract");
            if (text_style.decoration.line == .none) {
                self.undecoratedText(content, text_style.withoutDecoration());
            } else self.decoratedText(content, text_style);
        }

        noinline fn decoratedText(self: *Self, content: []const u8, text_style: TextStyle) void {
            const frame = self.declaring();
            const text_count = frame.text_count;
            self.undecoratedText(content, text_style.withoutDecoration());
            if (frame.text_count == text_count) return;
            const element = frame.texts[text_count].element;
            const decoration = text_style.decoration;
            frame.flags[element].decorated_text = true;
            frame.mutableFrameSlot().text_decoration_list.index_of_element[element] = appendTextDecoration(frame, .{
                .line = decoration.line,
                .color = if (decoration.color) |color| commandColorOf(frame, color) else null,
                .thickness = decoration.thickness,
                .skips_ink = decoration.skips_ink,
            });
        }

        /// As `text`, with `padding` between the lines and the edges of the
        /// element, and no element around it to hold them apart.
        ///
        /// ```zig
        /// ui.paddedText(photo.file_name, caption_style, .{ .left = 8, .right = 8, .bottom = 2 });
        /// ```
        pub noinline fn paddedText(self: *Self, content: []const u8, text_style: TextStyle, padding: style.Edges) void {
            const frame = self.declaring();
            const text_count = frame.text_count;
            self.text(content, text_style);
            if (frame.text_count == text_count or std.meta.eql(padding, .zero)) return;
            const element = frame.texts[text_count].element;
            frame.next_layout[0] = .{ .padding = padding };
            frame.layout[element] = &frame.next_layout[0];
            frame.next_layout += 1;
            frame.padded_text_count += 1;
            frame.flags[element].padded_text = true;
        }

        fn undecoratedText(self: *Self, content: []const u8, text_style: UndecoratedTextStyle) void {
            const frame = self.declaring();
            if (self.dropped_depth > 0) {
                self.countDropped(frame, .max_elements);
                return;
            }
            if (frame.text_bytes_used + content.len > limits.max_text_bytes) {
                self.countDroppedTextBytes(frame, content.len);
                self.recordOverflow(frame, .max_text_bytes, 0);
                return;
            }
            const record_index = frame.text_count;
            const element_index = self.appendElement(frame, false, .none, .{}, .text, record_index) orelse {
                self.countDroppedTextBytes(frame, content.len);
                return;
            };
            frame.subtree_end[element_index] = element_index + 1;
            const start = frame.text_bytes_used;
            @memcpy(frame.text_bytes[start..][0..content.len], content);
            frame.text_bytes_used += @intCast(content.len);
            frame.texts[record_index] = .{
                .element = element_index,
                .bytes_start = start,
                .bytes_len = @intCast(content.len),
                .style = text_style,
                .metrics = undefined,
                .string_index = undefined,
                .first_line = 0,
                .line_count = 0,
            };
            frame.text_count += 1;
        }

        pub fn image(self: *Self, picture: Image, element: Element) void {
            if (config.ImageHandle == void) @compileError("zui: image() needs Config.ImageHandle set to your image type");
            const frame = self.declaring();
            const record_index = frame.image_count;
            if (self.leaf(element, .image, record_index)) {
                frame.images[record_index] = picture;
                frame.image_count += 1;
            }
        }

        pub fn custom(self: *Self, data: config.CustomData, element: Element) void {
            if (config.CustomData == void) @compileError("zui: custom() needs Config.CustomData set to your payload type");
            const frame = self.declaring();
            const record_index = frame.custom_count;
            if (self.leaf(element, .custom, record_index)) {
                frame.customs[record_index] = data;
                frame.custom_count += 1;
            }
        }

        /// A leaf showing a content stream: the newest frame its producer
        /// finished, whatever the producer is doing now. Until it finishes
        /// its first, what is beneath the element shows. A second element
        /// showing the same stream draws the same frame.
        ///
        /// ```zig
        /// ui.stream(.{ .handle = minimap, .natural_size = .{ 192, 192 } }, .{ .id = .of("minimap"), .interactive = true });
        /// ```
        pub fn stream(self: *Self, shown: streams_module.Stream, element: Element) void {
            if (!has_streams) @compileError("zui: stream() needs Config.stream_paths set to the paths your renderer shows a stream by");
            const frame = self.declaring();
            const list = streamListOf(frame);
            const record_index = list.declared_count;
            if (self.leaf(element, .stream, record_index)) {
                list.declared[record_index] = shown;
                list.declared_count += 1;
            }
        }

        /// Draws `points` in the open element's content box, in its units
        /// from the box's top left: a polyline, or with `closed` a polygon,
        /// copied into the frame at once. It paints after the element's
        /// background and before its children, and never sizes the element.
        ///
        /// ```zig
        /// ui.open(.{ .id = .of("p95"), .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(32) } } });
        /// ui.path(history_points, .{ .stroke = .{ .width = 1.5, .color = line } });
        /// ui.close();
        /// ```
        pub fn path(self: *Self, points: []const [2]f32, path_style: PathStyle) void {
            if (!has_paths) @compileError("zui: path() needs Config.limits.max_path_points above 0");
            const frame = self.declaring();
            const element = self.pathElement(frame, "path()") orelse return;
            const list = &frame.mutableFrameSlot().path_list;
            const closes = path_style.closed and points.len != 0;
            const point_count: u32 = @intCast(points.len);
            const verb_count: u32 = point_count + @intFromBool(closes);
            list.asked.points += point_count;
            list.asked.verbs += verb_count;
            list.asked.paths += 1;
            if (list.used.paths >= limits.max_paths) return self.recordOverflow(frame, .max_paths, frame.element_id[element]);
            if (columnsLack(list, point_count, verb_count, 0)) return self.recordOverflow(frame, .max_path_points, frame.element_id[element]);
            const first_point = list.used.points;
            const first_verb = list.used.verbs;
            @memcpy(list.points[first_point..][0..point_count], points);
            const verbs = list.verbs[first_verb..][0..verb_count];
            if (point_count != 0) {
                verbs[0] = .move;
                @memset(verbs[1..point_count], .line);
            }
            if (closes) verbs[point_count] = .close;
            list.used.points += point_count;
            list.used.verbs += verb_count;
            finishPath(frame, list, element, path_style, first_point, first_verb, list.used.weights);
        }

        /// Starts a path of curves, arcs or several subpaths in the open
        /// element; `end` it before the element closes or another path begins.
        ///
        /// ```zig
        /// var edge = ui.beginPath(.{ .stroke = .{ .width = 2, .color = wire, .cap = .round } });
        /// edge.moveTo(output);
        /// edge.cubicTo(.{ output[0] + reach, output[1] }, .{ input[0] - reach, input[1] }, input);
        /// edge.end();
        /// ```
        pub fn beginPath(self: *Self, path_style: PathStyle) PathBuilder {
            if (!has_paths) @compileError("zui: beginPath() needs Config.limits.max_path_points above 0");
            const frame = self.declaring();
            const element = self.pathElement(frame, "beginPath()");
            const serial = self.open_path.serial +% 1;
            self.open_path.serial = serial;
            const builder: PathBuilder = .{ .context = self, .serial = serial };
            const drawn_in = element orelse return builder;
            const list = &frame.mutableFrameSlot().path_list;
            list.asked.paths += 1;
            self.open_path = .{
                .serial = serial,
                .active = true,
                .element = drawn_in,
                .style = path_style,
                .first_point = list.used.points,
                .first_verb = list.used.verbs,
                .first_weight = list.used.weights,
                .exceeded = if (list.used.paths >= limits.max_paths) .max_paths else null,
            };
            return builder;
        }

        /// Writes one path's verbs into the frame's columns, from
        /// `beginPath` to `end`. Points are in the element's units from
        /// its content box's top left. A verb other than `moveTo` with no
        /// subpath open starts one at that origin. Once the path has ended,
        /// its builder writes nothing.
        pub const PathBuilder = struct {
            context: *Self,
            serial: u32,

            pub fn moveTo(self: *PathBuilder, point: [2]f32) void {
                self.context.appendVerb(self.serial, .move, &.{point}, &.{});
            }

            pub fn lineTo(self: *PathBuilder, point: [2]f32) void {
                self.context.appendVerb(self.serial, .line, &.{point}, &.{});
            }

            pub fn quadraticTo(self: *PathBuilder, control: [2]f32, point: [2]f32) void {
                self.context.appendVerb(self.serial, .quadratic, &.{ control, point }, &.{});
            }

            pub fn cubicTo(self: *PathBuilder, first: [2]f32, second: [2]f32, point: [2]f32) void {
                self.context.appendVerb(self.serial, .cubic, &.{ first, second, point }, &.{});
            }

            /// A rational quadratic whose control weighs `weight` and its
            /// ends 1: an arc of a circle, an ellipse or a hyperbola.
            pub fn conicTo(self: *PathBuilder, control: [2]f32, point: [2]f32, weight: f32) void {
                self.context.appendVerb(self.serial, .conic, &.{ control, point }, &.{weight});
            }

            /// A rational cubic whose inner controls weigh `weights` and its
            /// ends 1.
            pub fn rationalCubicTo(self: *PathBuilder, first: [2]f32, second: [2]f32, point: [2]f32, weights: [2]f32) void {
                self.context.appendVerb(self.serial, .rational_cubic, &.{ first, second, point }, &weights);
            }

            /// The elliptical arc about `centre` with `radii`, from the
            /// angle `start`, in radians clockwise from the positive x axis,
            /// through `sweep`, clamped to a whole turn: a line from the
            /// current point to its start, or a move with no subpath open,
            /// then a conic for each quarter turn or less.
            pub fn arc(self: *PathBuilder, centre: [2]f32, radii: [2]f32, start: f32, sweep: f32) void {
                const context = self.context;
                const conics: paths_module.Arc = .of(centre, radii, start, sweep);
                context.appendVerb(self.serial, if (context.open_path.subpath_open) .line else .move, &.{conics.startPoint()}, &.{});
                for (0..conics.conic_count) |index| {
                    const conic = conics.conic(@intCast(index));
                    context.appendVerb(self.serial, .conic, &.{ conic.control, conic.end }, &.{conic.weight});
                }
            }

            /// Joins the subpath's last point to its first.
            pub fn close(self: *PathBuilder) void {
                self.context.appendVerb(self.serial, .close, &.{}, &.{});
            }

            /// Finishes the path, or leaves it out whole if it did not fit.
            pub fn end(self: *PathBuilder) void {
                const context = self.context;
                if (!context.open_path.active or context.open_path.serial != self.serial) return;
                context.endPath(context.current.?);
            }
        };

        const OpenPath = struct {
            /// Which builder may write: each `beginPath` makes a new one.
            serial: u32 = 0,
            active: bool = false,
            element: Index = root_index,
            style: PathStyle = .{},
            first_point: u32 = 0,
            first_verb: u32 = 0,
            first_weight: u32 = 0,
            subpath_open: bool = false,
            /// The limit the path stopped fitting, which leaves it out
            /// whole when it ends.
            exceeded: ?Limit = null,
        };

        /// The innermost open element, or null when there is none.
        fn pathElement(self: *Self, frame: *Frame, comptime api: []const u8) ?Index {
            if (self.open_path.active) {
                if (std.debug.runtime_safety) std.debug.panic("zui: " ++ api ++ " while a path of {f} is still open; end() it first", .{nameOf(frame, self.open_path.element)});
                frame.diagnostics.unbalanced = true;
                self.endPath(frame);
            }
            if (self.dropped_depth > 0) return null;
            if (self.depth <= 1) {
                if (std.debug.runtime_safety) @panic("zui: " ++ api ++ " needs an element open to draw in");
                frame.diagnostics.unbalanced = true;
                return null;
            }
            return self.open_stack[self.depth - 1];
        }

        fn columnsLack(list: *const PathList, point_count: u32, verb_count: u32, weight_count: u32) bool {
            const room = limits.max_path_points;
            return point_count > room - list.used.points or verb_count > room - list.used.verbs or weight_count > room - list.used.weights;
        }

        fn appendVerb(self: *Self, serial: u32, verb: PathVerb, points: []const [2]f32, weights: []const f32) void {
            const open_path = &self.open_path;
            if (!open_path.active or open_path.serial != serial) return;
            const list = &self.current.?.mutableFrameSlot().path_list;
            const point_count: u32 = @intCast(points.len);
            const weight_count: u32 = @intCast(weights.len);
            list.asked.points += point_count;
            list.asked.verbs += 1;
            list.asked.weights += weight_count;
            open_path.subpath_open = verb != .close;
            if (open_path.exceeded != null) return;
            if (columnsLack(list, point_count, 1, weight_count)) {
                open_path.exceeded = .max_path_points;
                return;
            }
            @memcpy(list.points[list.used.points..][0..point_count], points);
            @memcpy(list.weights[list.used.weights..][0..weight_count], weights);
            list.verbs[list.used.verbs] = verb;
            list.used.points += point_count;
            list.used.weights += weight_count;
            list.used.verbs += 1;
        }

        fn endPath(self: *Self, frame: *Frame) void {
            const open_path = &self.open_path;
            open_path.active = false;
            const list = &frame.mutableFrameSlot().path_list;
            if (open_path.exceeded) |limit| {
                list.used.points = open_path.first_point;
                list.used.verbs = open_path.first_verb;
                list.used.weights = open_path.first_weight;
                self.recordOverflow(frame, limit, frame.element_id[open_path.element]);
                return;
            }
            finishPath(frame, list, open_path.element, open_path.style, open_path.first_point, open_path.first_verb, open_path.first_weight);
        }

        fn endPathLeftOpen(self: *Self, frame: *Frame) void {
            if (std.debug.runtime_safety) std.debug.panic("zui: a path of {f} is still open as its element closes; end() it first", .{nameOf(frame, self.open_path.element)});
            frame.diagnostics.unbalanced = true;
            self.endPath(frame);
        }

        fn finishPath(frame: *Frame, list: *PathList, element: Index, path_style: PathStyle, first_point: u32, first_verb: u32, first_weight: u32) void {
            const point_count = list.used.points - first_point;
            var fill_paint = no_paint;
            if (path_style.fill) |fill| {
                fill_paint = list.paint_count;
                list.paints[fill_paint] = .{ .fill = .{ .color = commandColorOf(frame, fill.color), .rule = fill.rule } };
                list.paint_count += 1;
            }
            var stroke_paint = no_paint;
            if (path_style.stroke) |stroke| {
                stroke_paint = list.paint_count;
                list.paints[stroke_paint] = .{ .stroke = .{
                    .width = stroke.width,
                    .color = commandColorOf(frame, stroke.color),
                    .join = stroke.join,
                    .mitre_limit = stroke.mitre_limit,
                    .cap = stroke.cap,
                    .dashes = stroke.dashes,
                    .dash_offset = stroke.dash_offset,
                    .trail = keepTrail(frame, list, element, stroke, first_point, point_count),
                } };
                list.paint_count += 1;
            }
            const path_index = list.used.paths;
            list.records[path_index] = .{
                .element = element,
                .first_point = first_point,
                .point_count = point_count,
                .first_verb = first_verb,
                .verb_count = list.used.verbs - first_verb,
                .first_weight = first_weight,
                .fill_paint = fill_paint,
                .stroke_paint = stroke_paint,
                .hit = path_style.hit,
                .next = no_path,
            };
            if (list.firstPathOf(element) == null) {
                list.first_path_of[element] = path_index;
            } else {
                list.records[list.last_path_of[element]].next = path_index;
            }
            list.last_path_of[element] = path_index;
            list.used.paths += 1;
        }

        fn keepTrail(frame: *Frame, list: *PathList, element: Index, stroke: Stroke, first_point: u32, point_count: u32) PathPaint.Trail {
            if (!features.trails) return .none;
            const keeps_widths = trailFits(frame, element, "widths", stroke.widths.len, point_count);
            const keeps_colors = trailFits(frame, element, "colors", stroke.colors.len, point_count);
            if (keeps_widths) @memcpy(list.widths[first_point..][0..point_count], stroke.widths);
            if (keeps_colors) for (stroke.colors, list.colors[first_point..][0..point_count]) |declared, *kept| {
                kept.* = commandColorOf(frame, declared);
            };
            if (keeps_widths and keeps_colors) return .widths_and_colors;
            if (keeps_widths) return .widths;
            if (keeps_colors) return .colors;
            return .none;
        }

        fn trailFits(frame: *Frame, element: Index, comptime field: []const u8, count: usize, point_count: u32) bool {
            if (count == 0) return false;
            if (count == point_count) return true;
            if (std.debug.runtime_safety) std.debug.panic("zui: a trail of {f} has {d} " ++ field ++ " for {d} points", .{ nameOf(frame, element), count, point_count });
            return false;
        }

        fn commandColorOf(frame: *Frame, color: Color) CommandColor {
            if (comptime !clamps_colors) return color;
            if (!color.isStandard()) frame.diagnostics.clamped_colors = true;
            return color.toColor();
        }

        inline fn leaf(self: *Self, element: Element, kind: ContentKind, record_index: u32) bool {
            const frame = self.declaring();
            if (self.dropped_depth > 0) {
                self.countDropped(frame, .max_elements);
                return false;
            }
            const index = self.appendElement(frame, false, element.id, element, kind, record_index) orelse return false;
            frame.subtree_end[index] = index + 1;
            return true;
        }

        fn declaring(self: *Self) *Frame {
            return self.current orelse @panic("zui: elements can only be declared between beginFrame() and endFrame()");
        }

        /// `inline` so each call site specializes on its element literal and
        /// never copies `Element`; out of line, declaration was about 35% slower.
        inline fn appendElement(self: *Self, frame: *Frame, comptime is_root: bool, element_id: Id, element: Element, kind: ContentKind, record_index: u32) ?Index {
            if (frame.element_count >= max_elements) {
                self.countDropped(frame, .max_elements);
                self.recordOverflow(frame, .max_elements, element_id.hash);
                return null;
            }
            const index: Index = @intCast(frame.element_count);
            const parent: Index = if (is_root) none_index else self.open_stack[self.depth - 1];

            const hash = if (is_root or !element_id.isNone())
                element_id.hash
            else
                id_module.internal(frame.element_id[parent], frame.child_counts[parent].all);

            frame.element_count += 1;
            frame.element_id[index] = hash;
            frame.element_name[index] = element_id.debug_name;
            frame.parent[index] = parent;
            frame.child_counts[index] = .none;
            frame.size[index] = .{ 0, 0 };
            frame.min_size[index] = .{ 0, 0 };
            frame.content_kind[index] = kind;
            if (kind != .none) frame.content_index[index] = @intCast(record_index);
            frame.flags[index] = flagsFor(element_id, element);
            if (features.gestures) {
                const flags = frame.flags[index];
                if (flags.interactive or flags.scroll_x or flags.scroll_y) frame.gestures[index] = element.gestures;
            }

            if (element.cursor) |cursor| if (frame.flags[index].interactive) self.offerCursor(frame, hash, cursor);

            if (element.hit_size) |hit_size| {
                frame.flags[index].grows_hit = true;
                frame.hit_sizes[index] = hit_size;
            }

            if (element.floating) |floating| {
                frame.floating_index[index] = @intCast(frame.floating_count);
                frame.floatings[frame.floating_count] = floating;
                frame.floating_count += 1;
            }

            if (element.layout) |element_layout| {
                const copied_layout = frame.next_layout;
                frame.next_layout = copied_layout + 1;
                copied_layout[0] = element_layout;
                frame.layout[index] = &copied_layout[0];
            } else frame.layout[index] = if (element.style) |static_style| &static_style.value.layout else &default_layout;

            const declares_effects = element.effects != null;
            if (element.decoration) |decoration| {
                if (keepsDecoration(&decoration, declares_effects)) {
                    const copied_decoration = frame.next_decoration;
                    frame.next_decoration = copied_decoration + 1;
                    copied_decoration[0] = decoration;
                    frame.decoration[index] = &copied_decoration[0];
                } else frame.decoration[index] = null;
            } else frame.decoration[index] = if (element.style) |static_style| keptStaticDecoration(&static_style.value.decoration, declares_effects) else null;

            if (element.effects) |effects| {
                if (frame.effect_count < limits.max_effects) {
                    frame.effect_elements[frame.effect_count] = index;
                    frame.effects[frame.effect_count] = effects.*;
                    frame.effect_count += 1;
                } else {
                    self.recordOverflow(frame, .max_effects, hash);
                    self.countDropped(frame, .max_effects);
                }
            }

            if (!is_root) {
                if (element.floating == null) frame.child_counts[parent].count(false) else frame.child_counts[parent].count(true);
            }

            if (!element_id.isNone() and !registerId(frame, index)) {
                frame.flags[index].interactive = false;
                frame.flags[index].focusable = false;
                frame.flags[index].scroll_x = false;
                frame.flags[index].scroll_y = false;
            }
            if (features.semantics) if (element.semantics) |*declared| self.describe(frame, index, declared, element.gestures);
            if (features.chrome_regions) if (element.chrome) |chrome_kind| declareChrome(frame, index, chrome_kind);
            if (keeps_exit_ghosts) if (element.exit) |exit| declareExit(frame, index, element_id, exit);
            return index;
        }

        fn declareExit(frame: *Frame, index: Index, element_id: Id, exit: exit_module.Exit) void {
            if (element_id.isNone()) {
                if (std.debug.runtime_safety) @panic("zui: an element with an exit animation needs an id, because its ghost is found by id");
                return;
            }
            if (!(exit.seconds > 0)) return;
            const list = &frame.mutableFrameSlot().exit_list;
            list.elements[list.count] = index;
            list.exits[list.count] = exit;
            list.count += 1;
        }

        fn declareChrome(frame: *Frame, index: Index, kind: chrome_module.ChromeKind) void {
            const list = &frame.mutableFrameSlot().chrome_list;
            list.declared_elements[list.declared_count] = index;
            list.declared_kinds[list.declared_count] = kind;
            list.declared_count += 1;
        }

        /// Lists the declared chrome in tree order, adding a `.client` region
        /// for each element inside a title bar that the pointer must still reach.
        fn finishChrome(frame: *Frame) void {
            const list = &frame.mutableFrameSlot().chrome_list;
            var next_declared: u32 = 0;
            var title_bars_end: Index = 0;
            var element = list.declared_elements[0];
            while (element < frame.element_count) {
                const declared_here = next_declared < list.declared_count and list.declared_elements[next_declared] == element;
                if (declared_here) {
                    const kind = list.declared_kinds[next_declared];
                    next_declared += 1;
                    appendChromeRegion(frame, list, element, kind);
                    if (kind == .title_bar) title_bars_end = @max(title_bars_end, frame.subtree_end[element]);
                } else if (element < title_bars_end) {
                    const flags = frame.flags[element];
                    if (flags.interactive or flags.disabled or flags.scroll_x or flags.scroll_y) appendChromeRegion(frame, list, element, .client);
                }
                if (element + 1 < title_bars_end) {
                    element += 1;
                } else if (next_declared < list.declared_count) {
                    element = @max(element + 1, list.declared_elements[next_declared]);
                } else break;
            }
        }

        fn appendChromeRegion(frame: *const Frame, list: *ChromeList, element: Index, kind: chrome_module.ChromeKind) void {
            list.regions[list.region_count] = .{
                .id = frame.element_id[element],
                .bounds = .{ .x = frame.position[element][0], .y = frame.position[element][1], .width = frame.size[element][0], .height = frame.size[element][1] },
                .kind = kind,
            };
            list.region_count += 1;
        }

        fn describe(self: *Self, frame: *Frame, index: Index, declared: *const semantics_module.Semantics, gestures: interaction.Gestures) void {
            const hash = frame.element_id[index];
            const flags = frame.flags[index];
            var node_state = declared.state;
            node_state.disabled = node_state.disabled or flags.disabled;
            node_state.focused = hash == self.memory.input.focus;
            var actions = declared.actions;
            if (flags.interactive) actions.insert(.invoke);
            if (flags.focusable) actions.insert(.focus);
            if (flags.scroll_x or flags.scroll_y or (features.gestures and gestures.pan != .none)) actions.insert(.scroll);
            if (features.gestures and gestures.long_press) actions.insert(.show_menu);
            if (node_state.disabled) actions = .initEmpty();
            const value: semantics_module.Value = switch (declared.value) {
                .text => |content| .{ .text = self.keepFrameText(frame, hash, content) },
                else => declared.value,
            };
            const list = &frame.mutableFrameSlot().semantic_list;
            list.elements[list.count] = index;
            list.nodes[list.count] = .{
                .id = hash,
                .parent = .none,
                .role = declared.role,
                .label = self.keepFrameText(frame, hash, declared.label),
                .value = value,
                .bounds = undefined,
                .state = node_state,
                .actions = actions,
                .level = declared.level,
            };
            list.count += 1;
        }

        fn keepFrameText(self: *Self, frame: *Frame, hash: u64, content: []const u8) []const u8 {
            const kept = characterBoundaryLen(content, limits.max_text_bytes - frame.text_bytes_used);
            if (kept < content.len) {
                self.countDroppedTextBytes(frame, content.len - kept);
                self.recordOverflow(frame, .max_text_bytes, hash);
            }
            const copy = frame.text_bytes[frame.text_bytes_used..][0..kept];
            @memcpy(copy, content[0..kept]);
            frame.text_bytes_used += @intCast(kept);
            return copy;
        }

        /// The longest prefix of at most `max_len` bytes that does not end inside a UTF-8 sequence.
        fn characterBoundaryLen(bytes: []const u8, max_len: usize) usize {
            if (bytes.len <= max_len) return bytes.len;
            var len = max_len;
            while (len > 0 and bytes[len] & 0b1100_0000 == 0b1000_0000) len -= 1;
            return len;
        }

        /// Sets each node's bounds, parent and scroll view from the layout.
        fn finishSemantics(self: *Self, frame: *Frame) void {
            var enclosing: [max_depth]u32 = undefined;
            var depth: usize = 0;
            const list = &frame.mutableFrameSlot().semantic_list;
            for (list.nodes[0..list.count], list.elements[0..list.count], 0..) |*node, index, node_index| {
                while (depth > 0 and index >= frame.subtree_end[list.elements[enclosing[depth - 1]]]) depth -= 1;
                node.parent = if (depth == 0) .none else .at(enclosing[depth - 1]);
                node.bounds = frame.hitRectOf(index);
                const flags = frame.flags[index];
                if (flags.scroll_x or flags.scroll_y) node.scroll = .{
                    .offset = if (self.memory.states.get(frame.element_id[index], interaction.ScrollState, self.stateGeneration(), .existing_only)) |scroll| scroll.offset else .{ 0, 0 },
                    .content = frame.content_size[index],
                    .viewport = frame.size[index],
                    .axes = .{ flags.scroll_x, flags.scroll_y },
                };
                enclosing[depth] = @intCast(node_index);
                depth += 1;
            }
        }

        fn requestHeldCursor(self: *Self, frame: *Frame) void {
            const input_state = &self.memory.input;
            input_state.cursor_may_be_held = for (&input_state.contacts) |*slot| {
                if (slot.*) |*contact| if (contact.hovers() and contact.buttons.count() != 0) break true;
            } else false;
            const contact = input_state.hoveringContact() orelse return;
            if (contact.heldCursor()) |cursor| frame.host_requests.cursor = cursor;
        }

        fn offerCursor(self: *Self, frame: *Frame, hash: u64, cursor: Cursor) void {
            const contact = self.memory.input.hoveringContact() orelse return;
            if (contact.buttons.count() != 0) contact.grip.keepCursor(hash, cursor);
            const chain_position = std.mem.indexOfScalar(u64, contact.hover_chain[0..contact.hover_count], hash) orelse return;
            if (chain_position >= self.cursor_chain_position) return;
            self.cursor_chain_position = chain_position;
            frame.host_requests.cursor = cursor;
        }

        inline fn directionOf(element: Element) style.Direction {
            if (element.layout) |element_layout| return element_layout.direction;
            if (element.style) |static_style| return static_style.value.layout.direction;
            return default_layout.direction;
        }

        /// Effects need the element's corners, so a decoration that draws
        /// nothing is kept for them.
        inline fn keepsDecoration(decoration: *const Decoration, declares_effects: bool) bool {
            return decoration.background != null or decoration.border != null or decoration.materialOf() != null or declares_effects;
        }

        inline fn keptStaticDecoration(decoration: *const Decoration, declares_effects: bool) ?*const Decoration {
            return if (keepsDecoration(decoration, declares_effects)) decoration else null;
        }

        inline fn flagsFor(element_id: Id, element: Element) ElementFlags {
            var flags: ElementFlags = .{
                .explicit_id = !element_id.isNone(),
                .interactive = (element.interactive orelse false) or (element.focusable orelse false) or (features.gestures and element.gestures.any()),
                .focusable = element.focusable orelse false,
                .focus_scope = element.focus_scope orelse false,
                .disabled = element.disabled orelse false,
                .clip_x = element.clip.includes(.x),
                .clip_y = element.clip.includes(.y),
                .top_to_bottom = directionOf(element) == .top_to_bottom,
                .floating = element.floating != null,
                .captures_pointer = if (element.floating) |floating| floating.capture else false,
                .isolate = element.isolate orelse false,
                .clips_to_target = if (element.floating) |floating| floating.clip == .target else false,
            };
            if (element.scroll) |scroll| {
                if (element_id.isNone()) {
                    if (std.debug.runtime_safety) @panic("zui: a scroll container needs an id, because its offset is stored by id");
                } else {
                    flags.scroll_x = scroll.horizontal;
                    flags.scroll_y = scroll.vertical;
                }
                flags.clip_x = flags.clip_x or scroll.horizontal;
                flags.clip_y = flags.clip_y or scroll.vertical;
            }
            return flags;
        }

        fn registerId(frame: *Frame, index: Index) bool {
            const hash = frame.element_id[index];
            var slot: usize = @as(usize, @truncate(hash)) & (id_table_slots - 1);
            while (true) : (slot = (slot + 1) & (id_table_slots - 1)) {
                const existing = frame.id_table[slot];
                if (existing == none_index) {
                    frame.id_table[slot] = index;
                    return true;
                }
                if (frame.element_id[existing] == hash) {
                    if (std.debug.runtime_safety) {
                        std.debug.panic("zui: duplicate id {f} in one frame", .{nameOf(frame, index)});
                    }
                    frame.diagnostics.duplicate_ids +|= 1;
                    return false;
                }
            }
        }

        fn recordOverflow(self: *Self, frame: *Frame, limit: Limit, hash: u64) void {
            _ = self;
            frame.diagnostics.exceeded.insert(limit);
            if (frame.diagnostics.first_dropped_id == 0) frame.diagnostics.first_dropped_id = hash;
        }

        fn countDroppedTextBytes(self: *Self, frame: *Frame, byte_count: usize) void {
            _ = self;
            frame.diagnostics.needed.set(.max_text_bytes, frame.diagnostics.needed.get(.max_text_bytes) + @as(u32, @intCast(byte_count)));
        }

        fn reportOccupancy(self: *Self, frame: *Frame) void {
            const needed = &frame.diagnostics.needed;
            needed.set(.state_slots, @max(needed.get(.state_slots), self.memory.states.used));
            if (has_text) {
                const cached = self.memory.cache.entriesUsed();
                needed.set(.measure_cache_entries, cached.segments);
                needed.set(.string_cache_entries, cached.strings);
            }
        }

        fn countDropped(self: *Self, frame: *Frame, limit: Limit) void {
            _ = self;
            frame.diagnostics.needed.set(limit, frame.diagnostics.needed.get(limit) + 1);
        }

        fn applyEvents(self: *Self, frame: *Frame, events: []const input.Event, origin_starts: record_types.OriginStarts) void {
            const input_state = &self.memory.input;
            const results = &self.memory.results;
            input_state.clearFrameEvents();
            if (has_streams) self.memory.stream_input.event_count = 0;
            // The layout may have moved under a still pointer, so every
            // hovering pointer is hit-tested again.
            for (&input_state.contacts) |*slot| {
                if (slot.*) |*contact| contact.hover_stale = contact.hovers();
            }
            if (input_state.pending_focus) |requested| {
                // Also checked at endFrame, so Enter cannot activate a disabled element first.
                if (requested == Id.none.hash or results.isFocusable(requested)) input_state.focus = requested;
                input_state.pending_focus = null;
            }

            if (features.gestures and input_state.coasting_count != 0) self.coast();
            // Inlined, its loops cost every frame's declare 3%.
            if (features.gestures and input_state.decisions_pending) @call(.never_inline, applyRecognitions, .{self});
            if (features.gestures and input_state.drags_active) self.keepDragPayloads();

            const kept = @min(events.len, limits.max_events_per_frame);
            if (events.len > kept) {
                frame.diagnostics.exceeded.insert(.max_events_per_frame);
                frame.diagnostics.needed.set(.max_events_per_frame, @intCast(@min(events.len, std.math.maxInt(u32))));
            }
            for (events[0..kept], 0..) |event, event_index| {
                input_state.applying_origin = origin_starts.originOf(event_index);
                if (has_streams and self.memory.stream_input.last_frame_declared_one) {
                    self.applyEventForStreams(frame, event);
                } else {
                    self.applyEvent(frame, event);
                }
            }
            if (input_state.composition) |composing| if (composing.field != input_state.focus) {
                input_state.composition = null;
            };

            if (features.gestures and input_state.timers_armed) self.runGestureTimers();
            if (features.gestures and input_state.coasting_count != 0) self.requestFrameAt(self.now_instant.addSeconds(interaction.Gestures.momentum_frame_seconds));

            for (&input_state.contacts) |*slot| {
                if (slot.*) |*contact| if (contact.hover_stale) {
                    _ = self.refreshHover(contact);
                };
            }
        }

        /// Applies `event` and keeps it for `streamInput`. The pressed element
        /// is read before the event, for a release, and after it, for a press.
        fn applyEventForStreams(self: *Self, frame: *Frame, event: input.Event) void {
            const input_state = &self.memory.input;
            const pointer_id: ?input.PointerId = switch (event) {
                .pointer_down, .pointer_up => |change| change.pointer.id,
                .pointer_move => |move| move.pointer.id,
                .pointer_cancel, .pointer_leave => |id| id,
                else => null,
            };
            const contact_before = if (pointer_id) |id| input_state.find(id) else null;
            const position: ?[2]f32 = switch (event) {
                .pointer_down, .pointer_up => |change| change.pointer.position,
                .pointer_move => |move| move.pointer.position,
                .pointer_cancel, .pointer_leave => if (contact_before) |contact| contact.pointer.position else null,
                .wheel => |wheel| wheel.position,
                .os_gesture => |gesture| gesture.position,
                else => null,
            };
            const region_under = if (position) |point| self.topmostAt(point) else null;
            var delivered: streams_module.DeliveredEvent = .{
                .event = event,
                .over = if (region_under) |region| self.memory.results.regions[region].hash else 0,
                .held_by = switch (event) {
                    .key_down, .key_up, .text => input_state.focus,
                    else => if (contact_before) |contact| contact.pressedElement() else 0,
                },
            };
            const typed_before = input_state.text_len;
            self.applyEvent(frame, event);
            if (event == .text) delivered.event.text = input_state.text[typed_before..input_state.text_len];
            if (delivered.held_by == 0) if (pointer_id) |id| if (input_state.find(id)) |contact| {
                delivered.held_by = contact.pressedElement();
            };
            if (delivered.over == 0 and delivered.held_by == 0) return;
            const kept = &self.memory.stream_input;
            kept.events[kept.event_count] = delivered;
            kept.event_count += 1;
        }

        fn applyEvent(self: *Self, frame: *Frame, event: input.Event) void {
            const input_state = &self.memory.input;
            const results = &self.memory.results;
            switch (event) {
                .pointer_move => |move| {
                    // A touch exists only while it is down; a hovering pen or
                    // mouse is added by its first move.
                    const found = if (move.pointer.kind == .touch) input_state.find(move.pointer.id) else self.contactFor(frame, move.pointer);
                    const contact = found orelse return;
                    contact.pointer = move.pointer;
                    contact.hover_stale = contact.hovers();
                    if (features.gestures and contact.buttons.contains(.primary)) {
                        contact.gesture.sample(move.pointer);
                        if (contact.gesture.held()) input_state.recognize(contact.gesture.recognizer, event);
                        self.pan(contact);
                    }
                },
                .pointer_down => |down| {
                    const contact = self.contactFor(frame, down.pointer) orelse return;
                    contact.pointer = down.pointer;
                    const pressed_region = self.topmostAt(down.pointer.position);
                    const hot = self.refreshHoverFrom(contact, pressed_region);
                    contact.buttons.insert(down.button);
                    input_state.last_press_device = .ofPointer(down.pointer.kind);
                    if (down.button == .primary) {
                        contact.press_modifiers = down.pointer.modifiers;
                        self.press(contact, hot);
                        if (features.gestures) {
                            contact.gesture = .pressedAt(down.pointer);
                            contact.gesture.long_press_owner = self.longPressOwner(down.pointer.position, pressed_region);
                            contact.gesture.recognizer = self.recognizerAt(down.pointer.position, pressed_region);
                            if (contact.gesture.recognizer != 0) input_state.recognize(contact.gesture.recognizer, event);
                            if (contact.gesture.long_press_owner != 0) input_state.timers_armed = true;
                            self.stopCoastingAt(down.pointer.position);
                            self.startZoom(contact, pressed_region);
                        }
                    }
                    const holds_from_here = down.button == .primary or contact.buttons.count() == 1;
                    if (contact.hovers() and holds_from_here) self.takeGrip(contact, pressed_region, hot);
                    if (down.button != .primary) {
                        const target = if (hot) |region| if (results.regions[region].flags.disabled) 0 else results.regions[region].hash else 0;
                        if (down.button == .secondary) contact.secondary_target = target;
                        contact.auxiliary_target = target;
                        contact.auxiliary_button = down.button;
                        contact.auxiliary_modifiers = down.pointer.modifiers;
                    }
                },
                .pointer_up => |up| {
                    const contact = input_state.find(up.pointer.id) orelse return;
                    contact.pointer = up.pointer;
                    const hot = self.refreshHover(contact);
                    contact.buttons.remove(up.button);
                    if (up.button == .primary) {
                        if (!contact.press_cancelled) input_state.focus_visible = false;
                        contact.press_cancelled = false;
                        if (features.gestures and contact.gesture.held()) input_state.recognize(contact.gesture.recognizer, event);
                        if (features.gestures and !contact.gesture.held() and contact.gesture.long_press_owner != 0 and !up.pointer.at.isBefore(contact.gesture.longPressDue(self.current_environment.long_press_seconds))) self.longPress(contact);
                        const claimed = features.gestures and contact.gesture.claimed();
                        if (contact.press_target != 0 and !claimed) if (hot) |region| if (results.regions[region].hash == contact.press_target) self.tap(region, contact, up.pointer);
                        contact.press_target = 0;
                        if (features.gestures) {
                            contact.gesture.long_press_owner = 0;
                            if (contact.gesture.drag_source != 0) self.releaseDrag(contact);
                            if (contact.gesture.pan_owner != 0 and !contact.gesture.zooming) {
                                contact.gesture.sample(up.pointer);
                                self.fling(frame, contact);
                            }
                            self.endZoom(contact);
                        }
                    }
                    if (up.button == .secondary) {
                        if (contact.secondary_target != 0) if (hot) |region| if (results.regions[region].hash == contact.secondary_target) input_state.addContextRequest(contact.secondary_target);
                        contact.secondary_target = 0;
                    }
                    if (up.button != .primary and up.button == contact.auxiliary_button) {
                        if (contact.auxiliary_target != 0) if (hot) |region| if (results.regions[region].hash == contact.auxiliary_target) self.pointerClick(contact.auxiliary_target, .{ .button = up.button, .modifiers = contact.auxiliary_modifiers, .kind = up.pointer.kind, .origin = input_state.applying_origin }, up.pointer);
                        contact.auxiliary_target = 0;
                    }
                    if (!contact.hovers() and contact.buttons.count() == 0) contact.lifted = true;
                },
                .pointer_cancel => |pointer_id| if (input_state.find(pointer_id)) |contact| {
                    if (features.gestures and contact.gesture.held()) input_state.recognize(contact.gesture.recognizer, event);
                    if (features.gestures) self.endZoom(contact);
                    input_state.remove(contact);
                },
                .pointer_leave => |pointer_id| if (input_state.find(pointer_id)) |contact| {
                    if (contact.buttons.count() == 0) input_state.remove(contact) else contact.hover_count = 0;
                },
                .wheel => |wheel| if (!(features.gestures and wheel.modifiers.control and self.zoomByWheel(wheel))) self.applyWheel(wheel),
                .key_down => |key_event| self.applyKeyDown(key_event),
                .key_up => {},
                .environment => |change| self.current_environment.apply(change),
                .lifecycle => |change| input_state.lifecycle.insert(change),
                .data_dropped => |drop| keepDataDrop(frame, input_state, drop),
                .os_gesture => |gesture| {
                    input_state.os_gestures[input_state.os_gesture_count] = gesture;
                    input_state.os_gesture_count += 1;
                    if (features.gestures) self.applyOsGesture(gesture);
                },
                .gamepad => |pad_event| self.applyGamepad(pad_event),
                .composition => |composed| keepComposition(frame, input_state, composed),
                .text_edit => |edit| keepTextEdit(frame, input_state, edit),
                .drag_over, .popup_placed, .popup_closed => {},
                .action => |request| if (features.semantics) self.applyAction(request),
                .redraw => {},
                .text => |typed| {
                    input_state.actOn(input_state.focus, input_state.applying_origin);
                    input_state.composition = null;
                    const room = limits.max_text_input_bytes - input_state.text_len - input_state.edit_text_len;
                    const copied: u16 = @intCast(@min(typed.len, room));
                    @memcpy(input_state.text[input_state.text_len..][0..copied], typed[0..copied]);
                    input_state.text_len += copied;
                    const needed = &frame.diagnostics.needed;
                    needed.set(.max_text_input_bytes, needed.get(.max_text_input_bytes) +| @as(u32, @intCast(@min(typed.len, std.math.maxInt(u32)))));
                    if (copied < typed.len) frame.diagnostics.exceeded.insert(.max_text_input_bytes);
                },
            }
        }

        fn applyKeyDown(self: *Self, key_event: input.KeyEvent) void {
            const input_state = &self.memory.input;
            defer input_state.actOn(input_state.focus, input_state.applying_origin);
            input_state.key_events[input_state.key_event_count] = key_event;
            input_state.key_event_count += 1;
            input_state.last_press_device = .keyboard;
            if (showsFocus(key_event)) input_state.focus_visible = true;
            switch (key_event.key) {
                .tab => input_state.focus = self.memory.results.nextFocus(input_state.focus, !key_event.modifiers.shift),
                .enter, .numpad_enter, .space => if (input_state.focus != 0) input_state.addClick(input_state.focus, .{ .modifiers = key_event.modifiers, .origin = input_state.applying_origin }),
                .menu => if (input_state.focus != 0) input_state.addContextRequest(input_state.focus),
                .escape => cancelPresses(input_state),
                else => {},
            }
        }

        fn keepComposition(frame: *Frame, input_state: *InputState, preedit: input.Composition) void {
            if (preedit.text.len == 0) {
                input_state.composition = null;
                return;
            }
            const kept = characterBoundaryLen(preedit.text, limits.max_text_input_bytes);
            if (kept < preedit.text.len) frame.diagnostics.exceeded.insert(.max_text_input_bytes);
            const needed = &frame.diagnostics.needed;
            needed.set(.max_text_input_bytes, @max(needed.get(.max_text_input_bytes), std.math.lossyCast(u32, preedit.text.len)));
            @memcpy(input_state.composition_text[0..kept], preedit.text[0..kept]);
            var copy = preedit;
            copy.text = input_state.composition_text[0..kept];
            copy.caret = @min(preedit.caret, @as(u32, @intCast(kept)));
            for (&copy.target) |*offset| offset.* = @min(offset.*, @as(u32, @intCast(kept)));
            input_state.composition = copy;
        }

        /// Keeps the edit whole, its text stored from the end of the typed-text
        /// buffer, or drops it. Text typed earlier this frame changed the field
        /// it was made against.
        fn keepTextEdit(frame: *Frame, input_state: *InputState, edit: input.TextEdit) void {
            if (edit.field != input_state.focus or edit.field == 0 or input_state.text_len != 0) return;
            const needed = &frame.diagnostics.needed;
            needed.set(.max_text_input_bytes, needed.get(.max_text_input_bytes) +| std.math.lossyCast(u32, edit.text.len));
            const room = limits.max_text_input_bytes - input_state.text_len - input_state.edit_text_len;
            if (edit.text.len > room) {
                frame.diagnostics.exceeded.insert(.max_text_input_bytes);
                return;
            }
            input_state.actOn(edit.field, input_state.applying_origin);
            input_state.edit_text_len += @intCast(edit.text.len);
            const copy = input_state.text[limits.max_text_input_bytes - input_state.edit_text_len ..][0..edit.text.len];
            @memcpy(copy, edit.text);
            var kept = edit;
            kept.text = copy;
            input_state.text_edits[input_state.text_edit_count] = kept;
            input_state.text_edit_count += 1;
        }

        /// So the widgets work from a sofa.
        fn applyGamepad(self: *Self, pad_event: input.GamepadEvent) void {
            const input_state = &self.memory.input;
            input_state.gamepad_events[input_state.gamepad_event_count] = pad_event;
            input_state.gamepad_event_count += 1;
            const pad = @intFromEnum(pad_event.pad);
            switch (pad_event.change) {
                .connected => |info| {
                    input_state.standard_pads.setValue(pad, info.standard);
                    input_state.pad_keys_held[pad] = .initEmpty();
                },
                .disconnected => {
                    input_state.standard_pads.unset(pad);
                    input_state.pad_keys_held[pad] = .initEmpty();
                },
                .button => |changed| {
                    if (!input_state.standard_pads.isSet(pad)) return;
                    const key: input.Key = switch (changed.button) {
                        .dpad_up => .up,
                        .dpad_down => .down,
                        .dpad_left => .left,
                        .dpad_right => .right,
                        .south => .enter,
                        .east => .escape,
                        else => return,
                    };
                    const navigation_key = std.meta.stringToEnum(InputState.PadKey, @tagName(key)).?;
                    const held = &input_state.pad_keys_held[pad];
                    const down = changed.value >= 0.5;
                    if (down and !held.contains(navigation_key)) self.applyKeyDown(.{ .key = key, .at = pad_event.at });
                    held.setPresent(navigation_key, down);
                },
                .axis => {},
            }
        }

        /// Keeps the items that fit whole, and the drop if any did.
        fn keepDataDrop(frame: *Frame, input_state: *InputState, drop: input.DataDropped) void {
            const needed = &frame.diagnostics.needed;
            needed.set(.max_dropped_path_bytes, needed.get(.max_dropped_path_bytes) +| std.math.lossyCast(u32, drop.items.len));
            if (input_state.dropped_path_len + drop.items.len > limits.max_dropped_path_bytes) frame.diagnostics.exceeded.insert(.max_dropped_path_bytes);
            if (comptime limits.max_dropped_path_bytes == 0) return;
            const start = input_state.dropped_path_len;
            var items = drop.iterator();
            while (items.next()) |item| {
                const item_len = item.bytes.len + 2;
                if (item_len > limits.max_dropped_path_bytes - input_state.dropped_path_len) continue;
                const kept_item = input_state.dropped_paths[input_state.dropped_path_len..][0..item_len];
                kept_item[0] = @intFromEnum(item.kind);
                @memcpy(kept_item[1..][0..item.bytes.len], item.bytes);
                kept_item[item_len - 1] = 0;
                input_state.dropped_path_len += @intCast(item_len);
            }
            if (input_state.dropped_path_len == start) return;
            var kept = drop;
            kept.items = input_state.dropped_paths[start..input_state.dropped_path_len];
            input_state.data_drops[input_state.data_drop_count] = kept;
            input_state.data_drop_count += 1;
        }

        /// Space on a clicked button shows its ring; a shortcut does not.
        fn showsFocus(key_event: input.KeyEvent) bool {
            switch (key_event.key) {
                .tab => return true,
                .shift, .control, .alt, .super, .caps_lock, .num_lock, .scroll_lock => return false,
                else => {},
            }
            const held = key_event.modifiers;
            return !(held.control or held.alt or held.super);
        }

        fn cancelPresses(input_state: *InputState) void {
            for (&input_state.contacts) |*slot| {
                if (slot.*) |*contact| if (contact.buttons.contains(.primary)) {
                    contact.press_target = 0;
                    contact.press_cancelled = true;
                };
            }
        }

        fn contactFor(self: *Self, frame: *Frame, pointer: input.Pointer) ?*InputState.Slot {
            if (self.memory.input.findOrAdd(pointer)) |contact| return contact;
            frame.diagnostics.exceeded.insert(.max_input_contacts);
            frame.diagnostics.needed.set(.max_input_contacts, limits.max_input_contacts + 1);
            return null;
        }

        /// Returns the topmost interactive region under the contact.
        fn refreshHover(self: *Self, contact: *InputState.Slot) ?u32 {
            return self.refreshHoverFrom(contact, self.topmostAt(contact.pointer.position));
        }

        fn topmostAt(self: *const Self, position: [2]f32) ?u32 {
            const results = &self.memory.results;
            if (!results.has_frame) return null;
            return results.topmostAt(position);
        }

        fn refreshHoverFrom(self: *Self, contact: *InputState.Slot, topmost: ?u32) ?u32 {
            const results = &self.memory.results;
            contact.hover_stale = false;
            contact.hover_count = 0;
            const point = contact.pointer.position;
            var region_index = topmost orelse return null;
            var hot: ?u32 = null;
            while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                const region = results.regions[region_index];
                if (!region.flags.interactive or !results.hits(&region, point)) continue;
                if (hot == null) hot = region_index;
                if (contact.hovers() and contact.hover_count < contact.hover_chain.len) {
                    contact.hover_chain[contact.hover_count] = region.hash;
                    contact.hover_count += 1;
                }
            }
            return hot;
        }

        fn takeGrip(self: *Self, contact: *InputState.Slot, topmost: ?u32, hot: ?u32) void {
            const results = &self.memory.results;
            contact.grip = .{};
            self.memory.input.cursor_may_be_held = true;
            if (hot) |region_index| {
                const region = &results.regions[region_index];
                if (!region.flags.disabled) contact.grip.pressed = region.hash;
            }
            var region_index = topmost orelse return;
            while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                const region = &results.regions[region_index];
                if (results.hits(region, contact.pointer.position)) contact.grip.append(region.hash);
            }
        }

        fn press(self: *Self, contact: *InputState.Slot, hot: ?u32) void {
            const input_state = &self.memory.input;
            const results = &self.memory.results;
            input_state.presses_begun += 1;
            contact.press_order = input_state.presses_begun;
            contact.press_target = 0;
            contact.press_cancelled = false;
            input_state.focus = 0;
            const region = results.regions[hot orelse return];
            if (region.flags.disabled) return;
            contact.press_target = region.hash;
            input_state.actOn(region.hash, input_state.applying_origin);
            if (region.flags.focusable) input_state.focus = region.hash;
        }

        fn applyAction(self: *Self, request: semantics_module.ActionEvent) void {
            const input_state = &self.memory.input;
            const results = &self.memory.results;
            const target = request.target;
            const flags = results.regionFlags(target);
            if (target == 0 or flags.disabled) return;
            input_state.actOn(target, input_state.applying_origin);
            switch (request.action) {
                .invoke => if (flags.interactive) input_state.addClick(target, .{ .origin = input_state.applying_origin }),
                .focus => if (results.isFocusable(target)) {
                    input_state.focus = target;
                    input_state.focus_visible = true;
                },
                .show_menu => if (flags.interactive) input_state.addContextRequest(target),
                .scroll => |delta| self.scrollByAction(target, delta),
                .adjust, .dismiss => input_state.keepAction(request),
            }
        }

        /// `delta` moves the view, so the content moves against it.
        fn scrollByAction(self: *Self, target: u64, delta: [2]f32) void {
            const results = &self.memory.results;
            const entry = results.find(target) orelse return;
            if (entry.region == Results.no_region) return;
            const region = &results.regions[entry.region];
            const motion: [2]f32 = .{ -delta[0], -delta[1] };
            const scrolls = region.flags.scroll_x or region.flags.scroll_y;
            if (features.gestures) {
                if (scrolls or region.gestures.pan != .none) self.panElement(target, motion);
                return;
            }
            if (!scrolls) return;
            const scroll = self.memory.states.get(target, interaction.ScrollState, self.stateGeneration(), .create) orelse return;
            for (0..2) |axis| {
                if (!region.flags.scrolls(axis)) continue;
                scroll.offset[axis] = std.math.clamp(scroll.offset[axis] + offsetChange(region.flags, axis, motion[axis]), 0, results.max_scrolls[entry.region][axis]);
            }
        }

        /// Each axis goes to the innermost container that can still scroll on
        /// it, or to an element inside it that pans on that axis.
        fn applyWheel(self: *Self, wheel: input.Wheel) void {
            const results = &self.memory.results;
            if (!results.has_frame) return;
            const innermost = results.topmostAt(wheel.position) orelse return;
            for (0..2) |axis| {
                if (wheel.delta[axis] == 0) continue;
                var region_index = innermost;
                while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                    const region = results.regions[region_index];
                    if (!results.hits(&region, wheel.position)) continue;
                    if (features.gestures and !region.flags.scrolls(axis) and region.pans(axis, .mouse)) {
                        self.memory.input.manipulate(region.hash).translation[axis] -= self.wheelDeltaInLayoutUnits(wheel, axis, region.bounds);
                        break;
                    }
                    if (!region.flags.scrolls(axis)) continue;
                    const offset = self.memory.states.get(region.hash, interaction.ScrollState, self.stateGeneration(), .create) orelse break;
                    const units = self.wheelDeltaInLayoutUnits(wheel, axis, region.bounds);
                    const delta = if (axis == 0 and region.flags.scroll_x_reversed) -units else units;
                    const moved = std.math.clamp(offset.offset[axis] + delta, 0, results.max_scrolls[region_index][axis]);
                    if (moved != offset.offset[axis]) {
                        offset.offset[axis] = moved;
                        if (features.gestures) self.memory.input.manipulate(region.hash).translation[axis] -= units;
                        break;
                    }
                }
            }
        }

        fn wheelDeltaInLayoutUnits(self: *const Self, wheel: input.Wheel, axis: usize, page_bounds: style.Rect) f32 {
            const page = if (axis == 0) page_bounds.width else page_bounds.height;
            const delta = wheel.delta[axis];
            const line = self.current_environment.ui_font.lineHeight();
            return switch (wheel.unit) {
                .units => delta,
                .lines => delta * line,
                .pages => delta * page,
                .steps => switch (self.current_environment.wheel_scroll) {
                    .lines => |lines| delta * lines * line,
                    .page => delta * page,
                },
            };
        }

        /// False, so the wheel scrolls, when nothing under it zooms or the
        /// wheel is coasting.
        noinline fn zoomByWheel(self: *Self, wheel: input.Wheel) bool {
            if (wheel.delta[1] == 0 or wheel.phase == .momentum or wheel.phase == .momentum_ended) return false;
            const owner = self.zoomOwner(self.topmostAt(wheel.position), wheel.position, wheel.position) orelse return false;
            self.zoomAbout(owner.hash, wheel.position, wheel.zoomScale());
            return true;
        }

        /// Ignores the event that ends a pinch: a platform may not repeat its scale.
        noinline fn applyOsGesture(self: *Self, gesture: input.OsGesture) void {
            const input_state = &self.memory.input;
            if (gesture.kind == .swipe) return;
            if (gesture.phase == .began) self.stopCoastingAt(gesture.position);
            if (gesture.kind != .pinch) return;
            switch (gesture.phase) {
                .began => input_state.os_pinch = if (self.zoomOwner(self.topmostAt(gesture.position), gesture.position, gesture.position)) |owner| .{ .owner = owner.hash } else null,
                .changed => {},
                .ended, .cancelled => input_state.os_pinch = null,
            }
            const pinch = if (input_state.os_pinch) |*active| active else return;
            self.zoomAbout(pinch.owner, gesture.position, gesture.scale / pinch.scale);
            const manipulated = input_state.manipulate(pinch.owner);
            manipulated.translation[0] += gesture.translation[0];
            manipulated.translation[1] += gesture.translation[1];
            manipulated.rotation += gesture.rotation - pinch.rotation;
            pinch.rotation = gesture.rotation;
            if (isZoom(gesture.scale)) pinch.scale = gesture.scale;
        }

        fn zoomAbout(self: *Self, owner_hash: u64, pivot: [2]f32, scale: f32) void {
            const manipulated = self.memory.input.manipulate(owner_hash);
            manipulated.pivot = pivot;
            if (isZoom(scale)) manipulated.scale *= scale;
        }

        fn isZoom(scale: f32) bool {
            return scale > 0 and std.math.isNormal(scale);
        }

        /// Past the drag threshold, the press locks to its main axis and goes to
        /// the innermost element that pans and can still move that way, so an
        /// inner list at its end scrolls the outer one.
        fn pan(self: *Self, contact: *InputState.Slot) void {
            const gesture = &contact.gesture;
            const position = contact.pointer.position;
            if (gesture.drag_source != 0) return;
            if (gesture.zooming) if (self.zoomPartner(contact)) |partner| return self.applyZoom(contact, partner);
            if (gesture.held()) return;
            if (!gesture.past_drag_threshold) {
                const moved: [2]f32 = .{ position[0] - gesture.press_position[0], position[1] - gesture.press_position[1] };
                const distance_squared = moved[0] * moved[0] + moved[1] * moved[1];
                const threshold = self.current_environment.drag_threshold;
                if (distance_squared == 0 or distance_squared < threshold * threshold) return;
                gesture.past_drag_threshold = true;
                gesture.long_press_owner = 0;
                const axis: usize = if (@abs(moved[0]) >= @abs(moved[1])) 0 else 1;
                const owner = self.panOwner(gesture.press_position, axis, moved[axis], contact.pointer.kind) orelse return;
                if (!owner.pans(axis, contact.pointer.kind)) return self.startDragging(contact, owner.hash);
                gesture.pan_owner = owner.hash;
                contact.grip.include(owner.hash);
                gesture.pan_axes = if (owner.pans(1 - axis, contact.pointer.kind)) .both else if (axis == 0) .horizontal else .vertical;
                if (contact.press_target != owner.hash) contact.press_target = 0;
            }
            if (gesture.pan_owner == 0 or gesture.pan_axes == .none) return;
            var delta: [2]f32 = undefined;
            for (0..2) |axis| delta[axis] = if (gesture.pan_axes.includes(axis)) position[axis] - gesture.panned_to[axis] else 0;
            gesture.panned_to = position;
            self.panElement(gesture.pan_owner, delta);
        }

        fn fling(self: *Self, frame: *Frame, contact: *const InputState.Slot) void {
            const gesture = &contact.gesture;
            var velocity = gesture.velocity();
            for (0..2) |axis| {
                if (!gesture.pan_axes.includes(axis)) velocity[axis] = 0;
            }
            const fling_speed = interaction.Gestures.fling_speed;
            if (velocity[0] * velocity[0] + velocity[1] * velocity[1] < fling_speed * fling_speed) return;
            const input_state = &self.memory.input;
            const owner = gesture.pan_owner;
            const already_coasting = std.mem.indexOfScalar(u64, input_state.coasting[0..input_state.coasting_count], owner) != null;
            if (!already_coasting) {
                if (input_state.coasting_count == InputState.max_coasting) {
                    frame.diagnostics.exceeded.insert(.max_input_contacts);
                    frame.diagnostics.needed.set(.max_input_contacts, limits.max_input_contacts + 1);
                    return;
                }
                input_state.coasting[input_state.coasting_count] = owner;
                input_state.coasting_count += 1;
            }
            self.state(.{ .hash = owner }, interaction.Momentum).* = .{ .velocity = velocity, .last_moved = gesture.recent[gesture.recent_count - 1].at };
        }

        fn coast(self: *Self) void {
            const input_state = &self.memory.input;
            var index: usize = 0;
            while (index < input_state.coasting_count) {
                if (self.coastOnce(input_state.coasting[index])) {
                    index += 1;
                } else {
                    input_state.coasting_count -= 1;
                    input_state.coasting[index] = input_state.coasting[input_state.coasting_count];
                }
            }
        }

        fn coastOnce(self: *Self, hash: u64) bool {
            const results = &self.memory.results;
            const entry = results.find(hash) orelse return false;
            if (entry.region == Results.no_region) return false;
            const momentum = self.memory.states.get(hash, interaction.Momentum, self.stateGeneration(), .existing_only) orelse return false;
            if (!momentum.last_moved.isBefore(self.now_instant)) return true;
            const moved = momentum.advance(self.now_instant);
            const region = &results.regions[entry.region];
            const scrolls = region.flags.scroll_x or region.flags.scroll_y;
            const offset_before = if (scrolls) self.scrollOffset(.{ .hash = hash }) else [2]f32{ 0, 0 };
            self.panElement(hash, moved);
            if (scrolls) {
                const offset_after = self.scrollOffset(.{ .hash = hash });
                if (offset_after[0] == offset_before[0] and offset_after[1] == offset_before[1]) return false;
            }
            return !momentum.stopped();
        }

        fn stopCoastingAt(self: *Self, position: [2]f32) void {
            const input_state = &self.memory.input;
            const results = &self.memory.results;
            var index: usize = 0;
            while (index < input_state.coasting_count) {
                const entry = results.find(input_state.coasting[index]);
                const under = if (entry) |found| found.region != Results.no_region and results.hits(&results.regions[found.region], position) else false;
                if (under) {
                    input_state.coasting_count -= 1;
                    input_state.coasting[index] = input_state.coasting[input_state.coasting_count];
                } else index += 1;
            }
        }

        fn recognizerAt(self: *Self, position: [2]f32, topmost: ?u32) u64 {
            const results = &self.memory.results;
            var region_index = topmost orelse return 0;
            while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                const region = &results.regions[region_index];
                if (region.gestures.custom and !region.flags.disabled and results.hits(region, position)) return region.hash;
            }
            return 0;
        }

        /// Applies every decision before any declined pointer moves, so two
        /// pointers declined together can find each other for a zoom.
        fn applyRecognitions(self: *Self) void {
            const contacts = &self.memory.input.contacts;
            self.memory.input.decisions_pending = false;
            var declined: std.StaticBitSet(limits.max_input_contacts) = .initEmpty();
            for (contacts, 0..) |*slot, index| {
                const contact = &(slot.* orelse continue);
                const gesture = &contact.gesture;
                if (gesture.decided == .undecided) continue;
                gesture.recognition = gesture.decided;
                gesture.decided = .undecided;
                switch (gesture.recognition) {
                    .claimed => {
                        if (contact.press_target != gesture.recognizer) contact.press_target = 0;
                        gesture.long_press_owner = 0;
                    },
                    .declined => declined.set(index),
                    .undecided => unreachable,
                }
            }
            var declined_indices = declined.iterator(.{});
            while (declined_indices.next()) |index| {
                const contact = &(contacts[index].?);
                if (!contact.buttons.contains(.primary)) continue;
                self.startZoomOnceDeclined(contact);
                self.pan(contact);
            }
        }

        fn tap(self: *Self, region_index: u32, contact: *const InputState.Slot, released: input.Pointer) void {
            const region = &self.memory.results.regions[region_index];
            const tapped: input.Click = .{ .modifiers = contact.press_modifiers, .kind = released.kind, .origin = self.memory.input.applying_origin };
            if (features.gestures and region.gestures.double_tap) self.memory.input.tapDelayed(region.hash, released.at, tapped, self.current_environment.double_click_seconds) else self.pointerClick(region.hash, tapped, released);
        }

        fn pointerClick(self: *Self, hash: u64, released_click: input.Click, released: input.Pointer) void {
            const settings = &self.current_environment;
            const input_state = &self.memory.input;
            input_state.addClick(hash, input_state.countClick(hash, released_click, released, settings.double_click_seconds, settings.double_click_distance));
        }

        fn longPressOwner(self: *Self, position: [2]f32, topmost: ?u32) u64 {
            const results = &self.memory.results;
            var region_index = topmost orelse return 0;
            while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                const region = &results.regions[region_index];
                if (region.gestures.long_press and !region.flags.disabled and results.hits(region, position)) return region.hash;
            }
            return 0;
        }

        fn longPress(self: *Self, contact: *InputState.Slot) void {
            self.memory.input.addContextRequest(contact.gesture.long_press_owner);
            contact.gesture.long_press_owner = 0;
            contact.gesture.long_pressed = true;
            contact.press_target = 0;
        }

        fn runGestureTimers(self: *Self) void {
            const input_state = &self.memory.input;
            const settings = &self.current_environment;
            input_state.timers_armed = false;
            for (&input_state.contacts) |*slot| {
                const contact = &(slot.* orelse continue);
                if (contact.gesture.long_press_owner == 0) continue;
                const due = contact.gesture.longPressDue(settings.long_press_seconds);
                if (contact.gesture.held()) {
                    input_state.timers_armed = true;
                } else if (self.now_instant.isBefore(due)) {
                    self.requestFrameAt(due);
                    input_state.timers_armed = true;
                } else self.longPress(contact);
            }
            for (&input_state.pending_taps) |*slot| {
                const pending = slot.* orelse continue;
                const due = pending.due(settings.double_click_seconds);
                if (self.now_instant.isBefore(due)) {
                    self.requestFrameAt(due);
                    input_state.timers_armed = true;
                } else {
                    input_state.addClick(pending.hash, pending.click);
                    slot.* = null;
                }
            }
        }

        fn startZoom(self: *Self, contact: *InputState.Slot, topmost: ?u32) void {
            if (contact.gesture.held()) return;
            const partner = self.freePartner(contact) orelse return;
            const owner = self.zoomOwner(topmost, contact.pointer.position, partner.pointer.position) orelse return;
            zoomTogether(contact, partner, owner.hash);
        }

        fn startZoomOnceDeclined(self: *Self, contact: *InputState.Slot) void {
            if (contact.gesture.zooming) return;
            const partner = self.freePartner(contact) orelse return;
            const contact_from = contact.gesture.panned_to;
            const partner_from = partner.gesture.panned_to;
            const owner = self.zoomOwner(self.topmostAt(contact.gesture.press_position), contact_from, partner_from) orelse return;
            zoomTogether(contact, partner, owner.hash);
            self.zoomBy(owner.hash, contact_from, contact.pointer.position, partner_from);
            self.zoomBy(owner.hash, partner_from, partner.pointer.position, contact.pointer.position);
        }

        /// Inline: out of line, the zoom helpers moved the input loop's
        /// registers and cost declare 3%.
        inline fn freePartner(self: *Self, contact: *const InputState.Slot) ?*InputState.Slot {
            for (&self.memory.input.contacts) |*slot| {
                if (slot.*) |*other| if (other != contact and other.buttons.contains(.primary) and !other.gesture.zooming and !other.gesture.held() and other.gesture.drag_source == 0) return other;
            }
            return null;
        }

        inline fn zoomOwner(self: *Self, topmost: ?u32, position: [2]f32, partner_position: [2]f32) ?*const Results.Region {
            const results = &self.memory.results;
            var region_index = topmost orelse return null;
            while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                const region = &results.regions[region_index];
                if (region.zooms() and results.hits(region, position) and results.hits(region, partner_position)) return region;
            }
            return null;
        }

        inline fn zoomTogether(contact: *InputState.Slot, partner: *InputState.Slot, owner_hash: u64) void {
            for ([_]*InputState.Slot{ contact, partner }) |zooming| {
                zooming.gesture.pan_owner = owner_hash;
                zooming.gesture.zooming = true;
                zooming.gesture.past_drag_threshold = true;
                zooming.gesture.long_press_owner = 0;
                zooming.gesture.panned_to = zooming.pointer.position;
                if (zooming.press_target != owner_hash) zooming.press_target = 0;
            }
        }

        fn zoomPartner(self: *Self, contact: *const InputState.Slot) ?*InputState.Slot {
            for (&self.memory.input.contacts) |*slot| {
                if (slot.*) |*other| if (other != contact and other.gesture.zooming and other.gesture.pan_owner == contact.gesture.pan_owner) return other;
            }
            return null;
        }

        fn endZoom(self: *Self, contact: *InputState.Slot) void {
            if (!contact.gesture.zooming) return;
            contact.gesture.zooming = false;
            const partner = self.zoomPartner(contact) orelse return;
            partner.gesture.zooming = false;
            partner.gesture.panned_to = partner.pointer.position;
            const results = &self.memory.results;
            const entry = results.find(partner.gesture.pan_owner) orelse return;
            partner.gesture.pan_axes = if (entry.region == Results.no_region) .none else results.regions[entry.region].panAxes(partner.pointer.kind);
        }

        fn applyZoom(self: *Self, contact: *InputState.Slot, partner: *const InputState.Slot) void {
            const before = contact.gesture.panned_to;
            contact.gesture.panned_to = contact.pointer.position;
            self.zoomBy(contact.gesture.pan_owner, before, contact.pointer.position, partner.pointer.position);
        }

        inline fn zoomBy(self: *Self, owner_hash: u64, before: [2]f32, after: [2]f32, other: [2]f32) void {
            const centroid_before: [2]f32 = .{ (before[0] + other[0]) / 2, (before[1] + other[1]) / 2 };
            const centroid_after: [2]f32 = .{ (after[0] + other[0]) / 2, (after[1] + other[1]) / 2 };
            const span_before: [2]f32 = .{ before[0] - other[0], before[1] - other[1] };
            const span_after: [2]f32 = .{ after[0] - other[0], after[1] - other[1] };
            const distance_before = @sqrt(span_before[0] * span_before[0] + span_before[1] * span_before[1]);
            const distance_after = @sqrt(span_after[0] * span_after[0] + span_after[1] * span_after[1]);

            const manipulated = self.memory.input.manipulate(owner_hash);
            manipulated.translation[0] += centroid_after[0] - centroid_before[0];
            manipulated.translation[1] += centroid_after[1] - centroid_before[1];
            manipulated.pivot = centroid_after;
            if (distance_before == 0 or distance_after == 0) return;
            manipulated.scale *= distance_after / distance_before;
            var turn = std.math.atan2(span_after[1], span_after[0]) - std.math.atan2(span_before[1], span_before[0]);
            if (turn > std.math.pi) turn -= 2 * std.math.pi;
            if (turn < -std.math.pi) turn += 2 * std.math.pi;
            manipulated.rotation += turn;
        }

        fn panOwner(self: *Self, press_position: [2]f32, axis: usize, motion: f32, kind: input.PointerKind) ?*const Results.Region {
            const results = &self.memory.results;
            if (!results.has_frame) return null;
            var region_index = results.topmostAt(press_position) orelse return null;
            while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                const region = &results.regions[region_index];
                if (!results.hits(region, press_position)) continue;
                if (region.pans(axis, kind) and self.canFollow(region_index, axis, motion)) return region;
                if (region.drags() and !region.pans(axis, kind) and !self.enclosingRegionPans(region, axis, kind)) return region;
            }
            return null;
        }

        fn enclosingRegionPans(self: *Self, region: *const Results.Region, axis: usize, kind: input.PointerKind) bool {
            const regions = &self.memory.results.regions;
            var enclosing = region.parent;
            while (enclosing != Results.no_region) : (enclosing = regions[enclosing].parent) {
                if (regions[enclosing].pans(axis, kind)) return true;
            }
            return false;
        }

        fn startDragging(self: *Self, contact: *InputState.Slot, source_hash: u64) void {
            const gesture = &contact.gesture;
            self.endZoom(contact);
            gesture.drag_source = source_hash;
            contact.grip.include(source_hash);
            gesture.past_drag_threshold = true;
            gesture.pan_owner = 0;
            gesture.pan_axes = .none;
            gesture.long_press_owner = 0;
            gesture.recognizer = 0;
            if (contact.press_target != source_hash) contact.press_target = 0;
            self.memory.input.drags_active = true;
        }

        fn releaseDrag(self: *Self, contact: *InputState.Slot) void {
            const input_state = &self.memory.input;
            const gesture = &contact.gesture;
            if (gesture.drag_payload != 0) {
                input_state.dropped_drags[input_state.dropped_drag_count] = .{ .source = gesture.drag_source, .payload = gesture.drag_payload, .position = contact.pointer.position };
                input_state.dropped_drag_count += 1;
            }
            gesture.drag_source = 0;
            gesture.drag_payload = 0;
        }

        /// Touches each payload so it outlives a source that goes undeclared.
        fn keepDragPayloads(self: *Self) void {
            const input_state = &self.memory.input;
            input_state.drags_active = false;
            for (&input_state.contacts) |*slot| {
                const contact = &(slot.* orelse continue);
                if (contact.gesture.drag_source == 0) continue;
                input_state.drags_active = true;
                if (contact.gesture.drag_payload != 0) self.memory.states.touch(contact.gesture.drag_source, contact.gesture.drag_payload, self.stateGeneration());
            }
        }

        fn hitPassesThrough(self: *const Self, position: [2]f32, hash: u64) bool {
            const results = &self.memory.results;
            if (!results.has_frame) return false;
            var region_index = results.topmostAt(position) orelse return false;
            while (region_index != Results.no_region) : (region_index = results.regions[region_index].parent) {
                const region = &results.regions[region_index];
                if (region.hash == hash and results.hits(region, position)) return true;
            }
            return false;
        }

        fn findOrStartDragContact(self: *Self, source_hash: u64) ?*InputState.Slot {
            for (&self.memory.input.contacts) |*slot| {
                if (slot.*) |*contact| if (contact.gesture.drag_source == source_hash) return contact;
            }
            for (&self.memory.input.contacts) |*slot| {
                const contact = &(slot.* orelse continue);
                if (!contact.buttons.contains(.primary) or contact.gesture.drag_source != 0) continue;
                if (!self.hitPassesThrough(contact.gesture.press_position, source_hash)) continue;
                self.startDragging(contact, source_hash);
                return contact;
            }
            return null;
        }

        fn canFollow(self: *Self, region_index: u32, axis: usize, motion: f32) bool {
            const results = &self.memory.results;
            const region = &results.regions[region_index];
            if (!region.flags.scrolls(axis)) return true;
            const offset = if (self.memory.states.get(region.hash, interaction.ScrollState, self.stateGeneration(), .existing_only)) |scroll| scroll.offset[axis] else 0;
            return if (offsetChange(region.flags, axis, motion) < 0) offset > 0 else offset < results.max_scrolls[region_index][axis];
        }

        fn offsetChange(flags: interaction.RegionFlags, axis: usize, motion: f32) f32 {
            return if (axis == 0 and flags.scroll_x_reversed) motion else -motion;
        }

        fn panElement(self: *Self, hash: u64, delta: [2]f32) void {
            const manipulation_so_far = self.memory.input.manipulate(hash);
            manipulation_so_far.translation[0] += delta[0];
            manipulation_so_far.translation[1] += delta[1];
            const results = &self.memory.results;
            const entry = results.find(hash) orelse return;
            if (entry.region == Results.no_region) return;
            const region = &results.regions[entry.region];
            if (!region.flags.scroll_x and !region.flags.scroll_y) return;
            const scroll = self.memory.states.get(hash, interaction.ScrollState, self.stateGeneration(), .create) orelse return;
            for (0..2) |axis| {
                if (delta[axis] == 0 or !region.flags.scrolls(axis)) continue;
                scroll.offset[axis] = std.math.clamp(scroll.offset[axis] + offsetChange(region.flags, axis, delta[axis]), 0, results.max_scrolls[entry.region][axis]);
            }
        }

        /// True while a mouse or pen is over this interactive element or an
        /// interactive one inside it.
        pub fn hovered(self: *const Self, element_id: Id) bool {
            return self.memory.input.isHovered(element_id.hash);
        }

        /// What pointers, a pinch and the wheel did to `element_id` this frame,
        /// summed, or null; a scroll container reports its own scrolling too.
        ///
        /// ```zig
        /// if (ui.manipulation(.of("map"))) |moved| {
        ///     app.map_center[0] -= moved.translation[0] / app.map_zoom;
        ///     app.map_center[1] -= moved.translation[1] / app.map_zoom;
        /// }
        /// ```
        pub fn manipulation(self: *const Self, element_id: Id) ?input.Manipulation {
            comptime requireFeature(.gestures, "manipulation()");
            self.noteInputQuery(element_id);
            if (element_id.isNone()) return null;
            return self.memory.input.manipulationOf(element_id.hash);
        }

        /// A second tap on `element_id` this frame, for an element that declares
        /// `.gestures.double_tap`, whose single taps are clicked late.
        pub fn doubleTapped(self: *const Self, element_id: Id) bool {
            comptime requireFeature(.gestures, "doubleTapped()");
            self.noteInputQuery(element_id);
            return !element_id.isNone() and self.memory.input.isDoubleTapped(element_id.hash);
        }

        /// This frame's events, in order, of the pointers a `.gestures.custom`
        /// element holds until it declines them.
        pub fn pointerEvents(self: *const Self, element_id: Id) input.PointerEvents {
            comptime requireFeature(.gestures, "pointerEvents()");
            const input_state = &self.memory.input;
            const count = if (element_id.isNone()) 0 else input_state.recognized_count;
            return .{ .events = input_state.recognized[0..count], .recognizers = input_state.recognized_by[0..count], .recognizer = element_id.hash };
        }

        /// The recognizer that holds `pointer` takes it from the next
        /// frame on: nothing else pans, zooms, presses or taps with it.
        pub fn claim(self: *Self, pointer: input.PointerId) void {
            comptime requireFeature(.gestures, "claim()");
            self.decide(pointer, .claimed);
        }

        /// From the next frame, `pointer` pans, zooms and taps as if never
        /// held, with all its motion since the press.
        pub fn decline(self: *Self, pointer: input.PointerId) void {
            comptime requireFeature(.gestures, "decline()");
            self.decide(pointer, .declined);
        }

        fn decide(self: *Self, pointer: input.PointerId, recognition: interaction.Recognition) void {
            const contact = self.memory.input.find(pointer) orelse return;
            const gesture = &contact.gesture;
            if (gesture.recognizer == 0 or gesture.recognition != .undecided) return;
            gesture.decided = recognition;
            self.memory.input.decisions_pending = true;
        }

        /// The drag of `source_id` while a pointer drags it: past the drag
        /// threshold on an element that declares `.gestures.drag`, or since
        /// `startDrag`. Null once the pointer lifts.
        pub fn dragging(self: *const Self, source_id: Id) ?input.Drag {
            comptime requireFeature(.gestures, "dragging()");
            if (source_id.isNone()) return null;
            for (&self.memory.input.contacts) |*slot| {
                const contact = &(slot.* orelse continue);
                if (contact.gesture.drag_source != source_id.hash) continue;
                const position = contact.pointer.position;
                const pressed_at = contact.gesture.press_position;
                return .{ .pointer = contact.pointer.id, .position = position, .translation = .{ position[0] - pressed_at[0], position[1] - pressed_at[1] } };
            }
            return null;
        }

        /// Gives the drag of `source_id` its payload; a press still down on it
        /// starts the drag now. A drag released before any payload was given
        /// drops nothing.
        ///
        /// ```zig
        /// ui.box(.{ .id = card, .gestures = .{ .drag = true } });
        /// if (ui.dragging(card) != null) ui.startDrag(card, CardRef{ .column = column, .index = index });
        /// ```
        pub fn startDrag(self: *Self, source_id: Id, payload: anytype) void {
            comptime requireFeature(.gestures, "startDrag()");
            const Payload = interaction.DragPayload(@TypeOf(payload));
            comptime state_table.checkStateType(@TypeOf(payload));
            if (source_id.isNone()) return;
            const contact = self.findOrStartDragContact(source_id.hash) orelse return;
            self.state(source_id, Payload).* = .{ .value = payload };
            contact.gesture.drag_payload = state_table.typeHash(Payload);
        }

        /// The payload of a drag of type `Payload` released on `target` this
        /// frame; every hit region the release passes through receives it.
        ///
        /// ```zig
        /// if (ui.dropped(column, CardRef)) |moved| app.moveCard(moved, column_index);
        /// ```
        pub fn dropped(self: *Self, target: Id, comptime Payload: type) ?Payload {
            comptime requireFeature(.gestures, "dropped()");
            if (target.isNone()) return null;
            const input_state = &self.memory.input;
            const payload = state_table.typeHash(interaction.DragPayload(Payload));
            for (input_state.dropped_drags[0..input_state.dropped_drag_count]) |released| {
                if (released.payload != payload or !self.hitPassesThrough(released.position, target.hash)) continue;
                const kept = self.memory.states.get(released.source, interaction.DragPayload(Payload), self.stateGeneration(), .existing_only) orelse continue;
                return kept.value;
            }
            return null;
        }

        /// The payload of type `Payload` of a drag over `target` now, for
        /// showing that it would be accepted.
        pub fn draggedOver(self: *Self, target: Id, comptime Payload: type) ?Payload {
            comptime requireFeature(.gestures, "draggedOver()");
            if (target.isNone()) return null;
            const payload = state_table.typeHash(interaction.DragPayload(Payload));
            for (&self.memory.input.contacts) |*slot| {
                const contact = &(slot.* orelse continue);
                const gesture = &contact.gesture;
                if (gesture.drag_source == 0 or gesture.drag_payload != payload or !self.hitPassesThrough(contact.pointer.position, target.hash)) continue;
                const kept = self.memory.states.get(gesture.drag_source, interaction.DragPayload(Payload), self.stateGeneration(), .existing_only) orelse continue;
                return kept.value;
            }
            return null;
        }

        /// Remembers an asked id for the end of the frame, unless the previous
        /// frame showed its element with a hit region.
        inline fn noteInputQuery(self: *const Self, element_id: Id) void {
            if (comptime options.debug) {
                if (element_id.isNone()) return;
                if (self.memory.results.find(element_id.hash)) |entry| if (entry.region != Results.no_region) return;
                const asked = &self.memory.input_queries;
                if (std.mem.indexOfScalar(u64, asked.ids[0..asked.count], element_id.hash) != null) return;
                if (asked.count == asked.ids.len) {
                    asked.unrecorded +|= 1;
                    return;
                }
                asked.ids[asked.count] = element_id.hash;
                asked.count += 1;
            }
        }

        /// The user asked for the element's context menu this frame: a
        /// right click on it, the menu key while it is focused, or, if it
        /// declares `.gestures.long_press`, a press held still on it.
        pub fn contextRequested(self: *const Self, element_id: Id) bool {
            self.noteInputQuery(element_id);
            return !element_id.isNone() and self.memory.input.isContextRequested(element_id.hash);
        }

        /// Escape was pressed this frame while `element_id`, or an element
        /// in its focus scope, was focused, or a `dismiss` action named one
        /// of them: a dialog or menu should close.
        pub fn dismissed(self: *const Self, element_id: Id) bool {
            if (element_id.isNone()) return false;
            if (features.semantics) for (self.memory.input.actions()) |request| {
                if (request.action == .dismiss and self.isWithinScope(request.target, element_id.hash)) return true;
            };
            if (!self.keyPressed(.escape)) return false;
            return self.isWithinScope(self.memory.input.focus, element_id.hash);
        }

        fn isWithinScope(self: *const Self, hash: u64, scope: u64) bool {
            return hash != 0 and (hash == scope or self.memory.results.focusScopeOf(hash) == scope);
        }

        /// The steps the arrow keys moved the focused element this frame,
        /// plus those `adjust` actions named it with: right and up add one,
        /// left and down take one away. Null when neither moved it.
        pub fn adjusted(self: *const Self, element_id: Id) ?i32 {
            var steps: i32 = 0;
            var any = false;
            if (features.semantics and !element_id.isNone()) for (self.memory.input.actions()) |request| switch (request.action) {
                .adjust => |requested| if (request.target == element_id.hash) {
                    steps +|= requested;
                    any = true;
                },
                else => {},
            };
            if (!self.focused(element_id)) return if (any) steps else null;
            for (self.keyEvents()) |key_event| switch (key_event.key) {
                .right, .up => {
                    steps +|= 1;
                    any = true;
                },
                .left, .down => {
                    steps -|= 1;
                    any = true;
                },
                else => {},
            };
            return if (any) steps else null;
        }

        /// The last arrow pressed this frame while `element_id` was
        /// focused, for moving through a grid or a list.
        pub fn navigated(self: *const Self, element_id: Id) ?input.NavigationDirection {
            if (!self.focused(element_id)) return null;
            var direction: ?input.NavigationDirection = null;
            for (self.keyEvents()) |key_event| switch (key_event.key) {
                .left => direction = .left,
                .right => direction = .right,
                .up => direction = .up,
                .down => direction = .down,
                else => {},
            };
            return direction;
        }

        fn requireFeature(comptime feature: std.meta.FieldEnum(Features), comptime api: []const u8) void {
            if (!@field(features, @tagName(feature))) @compileError("zui: " ++ api ++ " needs Config.features." ++ @tagName(feature) ++ " = true");
        }

        /// A primary press that began on this element is still down.
        pub fn pressed(self: *const Self, element_id: Id) bool {
            self.noteInputQuery(element_id);
            return !element_id.isNone() and self.memory.input.isPressed(element_id.hash);
        }

        /// A primary click on this element this frame: by a pointer, Enter or
        /// Space while focused, or an `invoke` action.
        pub fn clicked(self: *const Self, element_id: Id) bool {
            self.noteInputQuery(element_id);
            return !element_id.isNone() and self.memory.input.isClicked(element_id.hash);
        }

        /// This frame's latest click of any button on the element; a secondary
        /// click is also `contextRequested`.
        ///
        /// ```zig
        /// if (ui.click(row)) |click| {
        ///     if (click.modifiers.control) toggle(index) else if (click.count == 2) open(index) else selectOnly(index);
        /// }
        /// ```
        pub fn click(self: *const Self, element_id: Id) ?input.Click {
            self.noteInputQuery(element_id);
            if (element_id.isNone()) return null;
            return self.memory.input.clickOf(element_id.hash);
        }

        /// Whose events pressed, clicked, focused, typed into or acted on
        /// the element this frame: the host's, the application's or an
        /// agent's (`RecordBuilder.handTo`).
        ///
        /// ```zig
        /// if (ui.clicked(send) and !ui.inputOrigins(send).contains(.agent)) app.send();
        /// ```
        pub fn inputOrigins(self: *const Self, element_id: Id) input.EventOrigins {
            if (element_id.isNone()) return .initEmpty();
            return self.memory.input.originsActingOn(element_id.hash);
        }

        /// This frame's input for a content stream's element: pointer events
        /// over or pressed on it, from its top-left, and key and text events
        /// while it is focused. Empty for an element without an id, or one that
        /// is not interactive or is disabled.
        ///
        /// ```zig
        /// var events = ui.streamInput(.of("minimap"));
        /// while (events.next()) |event| game.minimap_input.push(event);
        /// ```
        pub fn streamInput(self: *const Self, element_id: Id) streams_module.StreamInput {
            if (!has_streams) @compileError("zui: streamInput() needs Config.stream_paths set to the paths your renderer shows a stream by");
            if (element_id.isNone()) return .{};
            const results = &self.memory.results;
            const entry = results.find(element_id.hash) orelse return .{};
            if (entry.region == Results.no_region or !entry.region_flags.interactive or entry.region_flags.disabled) return .{};
            const kept = &self.memory.stream_input;
            const pixels_per_unit = self.pixelsPerUnit();
            var events: streams_module.StreamInput = .{
                .events = kept.events[0..kept.event_count],
                .element = element_id.hash,
                .origin = .{ entry.rect.x, entry.rect.y },
                .pixels_per_unit = @max(pixels_per_unit[0], pixels_per_unit[1]),
            };
            if (draws_transforms) {
                const space_index = results.regions[entry.region].space;
                if (space_index != Results.no_space) {
                    const space = &results.spaces[space_index];
                    events.from_window = space.from_window;
                    events.pixels_per_unit *= space.stretch();
                }
            }
            return events;
        }

        pub fn focused(self: *const Self, element_id: Id) bool {
            return !element_id.isNone() and self.memory.input.focus == element_id.hash;
        }

        /// The element with keyboard focus, or `.none`.
        ///
        /// ```zig
        /// if (opening) dialog_state.opener = ui.focusedId();
        /// if (closing) ui.requestFocus(dialog_state.opener);
        /// ```
        pub fn focusedId(self: *const Self) Id {
            return .{ .hash = self.memory.input.focus };
        }

        /// Focus moves to `element_id` at the next `beginFrame`, which this
        /// requests; `.none` leaves no element focused.
        pub fn requestFocus(self: *Self, element_id: Id) void {
            self.memory.input.pending_focus = element_id.hash;
            self.requestFrame();
        }

        /// `.focused` only while the focus is shown (`focusVisible`): a
        /// control a click focused is `.idle` once the pointer leaves it.
        pub fn widgetState(self: *const Self, element_id: Id) interaction.WidgetState {
            if (self.memory.results.regionFlags(element_id.hash).disabled) return .disabled;
            if (self.pressed(element_id)) return .pressed;
            if (self.hovered(element_id)) return .hovered;
            if (self.focused(element_id) and self.focusVisible()) return .focused;
            return .idle;
        }

        /// Whether the focused element shows its ring, as browsers decide
        /// `:focus-visible`: on at Tab, an arrow, or a key without Ctrl, Alt or
        /// the system key, and at an accessibility focus action; off at a
        /// pointer's release unless Escape cancelled its press.
        ///
        /// ```zig
        /// .border = if (ui.focused(id) and ui.focusVisible()) focus_ring else null,
        /// ```
        pub fn focusVisible(self: *const Self) bool {
            return self.memory.input.focus_visible;
        }

        /// What made the last press of a button or key, kept until the next
        /// one; null before any.
        ///
        /// ```zig
        /// const by_touch = ui.lastPressDevice() == .touch;
        /// ```
        pub fn lastPressDevice(self: *const Self) ?input.PressDevice {
            return self.memory.input.last_press_device;
        }

        /// The element's rectangle in the previous frame.
        pub fn rectOf(self: *const Self, element_id: Id) ?style.Rect {
            const entry = self.memory.results.find(element_id.hash) orelse return null;
            return entry.rect;
        }

        /// The primary pointer relative to the element's top-left corner in
        /// the previous frame.
        pub fn pointerLocal(self: *const Self, element_id: Id) ?[2]f32 {
            const pointer = self.primaryPointer() orelse return null;
            const rect = self.rectOf(element_id) orelse return null;
            return .{ pointer.position[0] - rect.x, pointer.position[1] - rect.y };
        }

        /// The mouse or a pen, or else the first touch still down.
        pub fn primaryPointer(self: *const Self) ?input.Pointer {
            return self.memory.input.primaryPointer();
        }

        pub fn keyPressed(self: *const Self, key: input.Key) bool {
            return self.memory.input.keyPressed(key);
        }

        pub fn chordPressed(self: *const Self, chord: input.Chord) bool {
            return self.memory.input.chordPressed(chord);
        }

        /// A key pressed this frame at this position, whatever the layout
        /// made of it.
        pub fn physicalKeyPressed(self: *const Self, key: input.PhysicalKey) bool {
            return self.memory.input.physicalKeyPressed(key);
        }

        /// This frame's key presses in order (Home then Right is not Right then Home).
        pub fn keyEvents(self: *const Self) []const input.KeyEvent {
            const input_state = &self.memory.input;
            return input_state.key_events[0..input_state.key_event_count];
        }

        /// Text committed this frame.
        pub fn typedText(self: *const Self) []const u8 {
            const input_state = &self.memory.input;
            return input_state.text[0..input_state.text_len];
        }

        /// The focused field's composition, kept across frames until the input
        /// method ends or commits it; a field draws it at the caret without
        /// changing its text.
        pub fn composition(self: *const Self) ?input.Composition {
            const input_state = &self.memory.input;
            const composing = input_state.composition orelse return null;
            return if (composing.field == input_state.focus) composing else null;
        }

        /// The host's edits of the focused field this frame, in order; an edit
        /// after typed text is left out.
        ///
        /// ```zig
        /// for (ui.textEdits()) |edit| if (edit.revision == draft.revision) draft.replace(edit.replace, edit.text, edit.selection);
        /// ```
        pub fn textEdits(self: *const Self) []const input.TextEdit {
            const input_state = &self.memory.input;
            return input_state.text_edits[0..input_state.text_edit_count];
        }

        /// Data dropped onto the surface this frame, in order. Hit-test a
        /// drop's position with `rectOf` to find the element it landed on.
        pub fn dataDropped(self: *const Self) []const input.DataDropped {
            const input_state = &self.memory.input;
            return input_state.data_drops[0..input_state.data_drop_count];
        }

        /// This frame's gamepad events, in order; the core keeps no pad state.
        ///
        /// ```zig
        /// for (ui.gamepadEvents()) |pad_event| switch (pad_event.change) {
        ///     .axis => |moved| if (moved.axis == .left_x) ship.steer = moved.value,
        ///     else => {},
        /// };
        /// ```
        pub fn gamepadEvents(self: *const Self) []const input.GamepadEvent {
            const input_state = &self.memory.input;
            return input_state.gamepad_events[0..input_state.gamepad_event_count];
        }

        /// This frame's touchpad gestures that the OS recognized, in order,
        /// such as a three-finger swipe.
        pub fn osGestures(self: *const Self) []const input.OsGesture {
            const input_state = &self.memory.input;
            return input_state.os_gestures[0..input_state.os_gesture_count];
        }

        /// What the OS reported about the application's life this frame.
        ///
        /// ```zig
        /// if (ui.lifecycle().contains(.terminate_requested)) app.saveDraft();
        /// ```
        pub fn lifecycle(self: *const Self) input.LifecycleSet {
            return self.memory.input.lifecycle;
        }

        /// State for `element_id` that survives across frames while the id
        /// keeps being used. Created zeroed. If the table is full, returns
        /// zeroed scratch memory and reports `.state_slots`.
        pub fn state(self: *Self, element_id: Id, comptime T: type) *T {
            if (self.memory.states.get(element_id.hash, T, self.stateGeneration(), .create)) |slot| return slot;
            if (self.current) |frame| {
                frame.diagnostics.exceeded.insert(.state_slots);
                frame.diagnostics.needed.set(.state_slots, limits.state_slots + 1);
            }
            return self.memory.states.scratch(T);
        }

        pub fn stateIfPresent(self: *Self, element_id: Id, comptime T: type) ?*T {
            return self.memory.states.get(element_id.hash, T, self.stateGeneration(), .existing_only);
        }

        pub fn scrollOffset(self: *Self, element_id: Id) [2]f32 {
            const offset = self.stateIfPresent(element_id, interaction.ScrollState) orelse return .{ 0, 0 };
            return offset.offset;
        }

        /// Clamped to the content at the next layout.
        pub fn setScrollOffset(self: *Self, element_id: Id, offset: [2]f32) void {
            self.state(element_id, interaction.ScrollState).offset = offset;
        }

        const ElementName = struct {
            frame: *const Frame,
            index: Index,

            pub fn format(self: ElementName, writer: *std.Io.Writer) std.Io.Writer.Error!void {
                const hash = self.frame.element_id[self.index];
                if (options.debug) {
                    const name = self.frame.element_name[self.index];
                    if (name.len != 0) return writer.print("\"{s}\" (0x{x:0>16})", .{ name, hash });
                }
                try writer.print("0x{x:0>16}", .{hash});
            }
        };

        fn nameOf(frame: *const Frame, index: Index) ElementName {
            return .{ .frame = frame, .index = index };
        }
    };
}

fn validateConfig(comptime config: Config) void {
    const limits = config.limits;
    for ([_]Limit{ .state_slots, .measure_cache_entries, .string_cache_entries }) |limit| {
        const value = @field(limits, @tagName(limit));
        if (!std.math.isPowerOfTwo(value)) @compileError(std.fmt.comptimePrint("zui: limits.{t} must be a power of two, got {d}", .{ limit, value }));
    }
    if (config.frames_in_flight < 1) @compileError("zui: frames_in_flight must be at least 1");
    if (limits.max_elements < 2) @compileError("zui: limits.max_elements must be at least 2 (zui's root plus one element)");
    if (limits.max_depth < 2) @compileError("zui: limits.max_depth must be at least 2 (zui's root plus one level)");
    if (limits.max_render_commands < 1) @compileError("zui: limits.max_render_commands must be at least 1");
    checkColor(config.Color);
    switch (@typeInfo(config.FontId)) {
        .int, .@"enum" => {},
        else => @compileError("zui: FontId must be an integer or enum type, got " ++ @typeName(config.FontId)),
    }
    if (config.commands.contains(.material) and config.MaterialHandle == void) @compileError("zui: commands includes .material but MaterialHandle is void");
    if (!config.corner_shapes.contains(.round)) @compileError("zui: corner_shapes does not include .round, which every other shape is drawn as");
    if (streams_module.streamPathsMistake(config.stream_paths)) |mistake| @compileError("zui: stream_paths " ++ mistake);
}
