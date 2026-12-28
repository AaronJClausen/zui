const std = @import("std");
const style = @import("style.zig");
const interaction = @import("interaction.zig");
const contracts = @import("contracts.zig");
const motion = @import("motion.zig");

const WidgetState = interaction.WidgetState;

/// What a color is for. Each `on_*` role is the text and icons drawn on
/// its partner.
pub const ColorRole = enum {
    background,
    surface,
    surface_raised,
    surface_sunken,
    surface_overlay,
    surface_inverse,
    /// A window's title bar, rail, toolbar and status bar, one step from
    /// content on `surface`.
    surface_chrome,
    /// A list's or a table's alternate rows, half a step from `surface`
    /// toward its text.
    surface_alternate,
    on_surface,
    on_surface_muted,
    on_surface_inverse,
    on_surface_accent,
    accent,
    on_accent,
    accent_container,
    on_accent_container,
    secondary_container,
    on_secondary_container,
    danger,
    on_danger,
    danger_container,
    on_danger_container,
    warning,
    on_warning,
    warning_container,
    on_warning_container,
    success,
    on_success,
    success_container,
    on_success_container,
    selection,
    on_selection,
    outline,
    outline_muted,
    focus,
    scrim,
    shadow,
    rim,
};

/// A spacing tier, from no space to the widest.
pub const Space = enum { none, hair, xs, s, m, l, xl, xxl };

/// The only way a design names a text style: each is a step of the type
/// scale, or body text in another font.
pub const TypeRole = enum { display, headline, title, body, body_strong, label, label_strong, caption, code, numeric };

/// What a part's corners are for, which a design gives a `CornerSize`.
pub const ShapeRole = enum {
    control,
    container,
    popup,
    chip,
    image,
    indicator,

    /// Whether a part of this role lays children out inside its padding,
    /// so its corners enclose them where the context nests corners.
    pub fn padsChildren(role: ShapeRole) bool {
        return role == .container or role == .popup;
    }
};

/// How round a shape role's corners are, from `square`, no radius, to
/// `bubble`, half the shorter side: a pill.
pub const CornerSize = enum { square, sharp, smooth, soft, bubble };

/// The smallest a part is so a pointer or a finger can hit it; `none` for
/// a part that takes no input.
pub const Target = enum { none, pointer, touch };

/// A name for a spacing step and a text size together; resolving ignores it.
pub const Density = enum { compact, comfortable, roomy };

/// How large a control is drawn, which each spacing step gives a height
/// and an icon size.
pub const ControlSize = enum { small, medium, large };

/// How tightly parts are spaced. `compact`, `comfortable` and `roomy` are
/// the `Density` names.
pub const Spacing = enum { compact, snug, comfortable, airy, roomy };

/// Every text role's size, a step of 1.125 either side of the design's
/// body size at `regular`.
pub const TextSize = enum {
    smallest,
    smaller,
    regular,
    larger,
    largest,

    /// What every type role's size is multiplied by.
    pub fn factor(self: TextSize) f32 {
        const steps_from_regular = @as(f32, @floatFromInt(@intFromEnum(self))) - @as(f32, @floatFromInt(@intFromEnum(TextSize.regular)));
        return std.math.pow(f32, 1.125, steps_from_regular);
    }
};

/// The face text is set in. The application gives its fonts in `Typefaces`.
pub const Face = enum {
    /// The application's own text face, in its regular, bold and italics.
    application,
    /// The application's monospace face, in every text role and weight.
    monospace,
    /// Comic Neue, bundled without an italic.
    comic_neue,
};

/// How wide an outline, a divider and a rim are drawn: 0, 1, 1.5 and 2.
/// An outline that shows a state is never narrower than 1.
pub const BorderWidth = enum { none, thin, medium, thick };

/// A part a pointer hits is drawn at least this wide and tall, whatever the
/// spacing; `Tokens.target_floors` is how far it is hit, which a coarse
/// pointer raises.
pub const pointer_floor: f32 = 24;
/// A part a finger hits, or a pointer under `.coarse`, is hit across at
/// least this width and height.
pub const touch_floor: f32 = 44;

/// How precisely the user points: `coarse`, a finger, raises every target
/// floor and control height to 44.
pub const Pointer = enum { fine, coarse };

/// The fonts of one `Face` and their metrics.
pub const Typeface = struct {
    fonts: Design.Fonts = .{},
    faces: Design.Faces = .{},
};

/// Each face's typeface, null for a face the application does not offer,
/// which is set in `application`'s.
///
/// ```zig
/// const typefaces: zui.design.Typefaces = .init(.{
///     .application = .{ .fonts = .{ .regular = @intFromEnum(FontId.atkinson_regular), .strong = @intFromEnum(FontId.atkinson_bold), .monospace = @intFromEnum(FontId.liberation_mono) } },
///     .monospace = .{ .fonts = .{ .regular = @intFromEnum(FontId.liberation_mono), .strong = @intFromEnum(FontId.liberation_mono), .monospace = @intFromEnum(FontId.liberation_mono) } },
///     .comic_neue = null,
/// });
/// app_design.type.typefaces = &typefaces;
/// ```
pub const Typefaces = std.EnumArray(Face, ?Typeface);

/// The look, a factor at a time: a design's presets, or a user's choices in
/// their place.
pub const Factors = struct {
    spacing: Spacing = .comfortable,
    text_size: TextSize = .regular,
    face: Face = .application,
    corner_shape: style.CornerShape = .round,
    /// The `control` shape role's size; every other role keeps its
    /// distance from it.
    corner_radius: CornerSize = .sharp,
    border_width: BorderWidth = .thin,
    /// Null for the system's accent, else the design's seed.
    accent: ?style.Color = null,
    motion_style: MotionStyle = .smooth,
    motion_target: MotionTarget = .regular,

    /// Equal in every factor; the accent compares by bytes.
    pub fn eql(self: Factors, other: Factors) bool {
        inline for (std.meta.fields(Factors)) |field| {
            const own = @field(self, field.name);
            const others = @field(other, field.name);
            const same = if (field.type == ?style.Color)
                (own == null and others == null) or (own != null and others != null and std.mem.eql(u8, std.mem.asBytes(&own.?), std.mem.asBytes(&others.?)))
            else
                own == others;
            if (!same) return false;
        }
        return true;
    }
};

/// What one spacing step gives: a length per tier, and a control's height
/// and its icon's side at each size.
pub const Lengths = struct {
    space: std.EnumArray(Space, f32),
    control_heights: std.EnumArray(ControlSize, f32),
    icon_sizes: std.EnumArray(ControlSize, f32),

    /// Each value the mean of `first`'s and `second`'s, rounded down to a
    /// whole unit.
    pub fn between(first: Lengths, second: Lengths) Lengths {
        var result = first;
        for (&result.space.values, first.space.values, second.space.values) |*value, low, high| value.* = @floor((low + high) / 2);
        for (&result.control_heights.values, first.control_heights.values, second.control_heights.values) |*value, low, high| value.* = @floor((low + high) / 2);
        for (&result.icon_sizes.values, first.icon_sizes.values, second.icon_sizes.values) |*value, low, high| value.* = @floor((low + high) / 2);
        return result;
    }
};

/// A design's `Lengths` at each spacing step.
pub const SpacingTable = struct {
    steps: std.EnumArray(Spacing, Lengths),

    /// `snug` and `airy` each the mean of the steps either side, rounded
    /// down to a whole unit.
    pub fn fromNamed(compact: Lengths, comfortable: Lengths, roomy: Lengths) SpacingTable {
        return .{ .steps = .init(.{
            .compact = compact,
            .snug = .between(compact, comfortable),
            .comfortable = comfortable,
            .airy = .between(comfortable, roomy),
            .roomy = roomy,
        }) };
    }

    /// As `fromNamed`, with the default table's control heights and icon
    /// sizes.
    ///
    /// ```zig
    /// .spacing = .fromSpaces(
    ///     .init(.{ .none = 0, .hair = 1, .xs = 1, .s = 3, .m = 4, .l = 5, .xl = 7, .xxl = 12 }),
    ///     .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 6, .l = 8, .xl = 10, .xxl = 18 }),
    ///     .init(.{ .none = 0, .hair = 2, .xs = 3, .s = 5, .m = 8, .l = 11, .xl = 13, .xxl = 24 }),
    /// ),
    /// ```
    pub fn fromSpaces(compact: std.EnumArray(Space, f32), comfortable: std.EnumArray(Space, f32), roomy: std.EnumArray(Space, f32)) SpacingTable {
        const defaults = Design.default_spacing.steps;
        return fromNamed(
            .{ .space = compact, .control_heights = defaults.get(.compact).control_heights, .icon_sizes = defaults.get(.compact).icon_sizes },
            .{ .space = comfortable, .control_heights = defaults.get(.comfortable).control_heights, .icon_sizes = defaults.get(.comfortable).icon_sizes },
            .{ .space = roomy, .control_heights = defaults.get(.roomy).control_heights, .icon_sizes = defaults.get(.roomy).icon_sizes },
        );
    }

    pub fn get(self: SpacingTable, step: Spacing) Lengths {
        return self.steps.get(step);
    }
};

/// An icon a component draws. A design gives each a codepoint in its icon
/// font (`IconSet`).
pub const Icon = enum {
    chevron_down,
    chevron_right,
    chevron_left,
    check,
    close,
    search,
    alert,
    info,
    success,
    warning,
    danger,
    arrow_up,
    arrow_down,
    broken_image,
    spinner,
    plus,
    minus,
    calendar,
    clock,
    sun,
    moon,
    sunrise,
    sunset,
};

/// Each `Icon`'s codepoint in the font a design names in
/// `Design.Fonts.icons`.
///
/// ```zig
/// var app_design = zui_design.default;
/// app_design.icons = zui_icons.tabler;
/// app_design.type.fonts.icons = @intFromEnum(FontId.tabler_icons);
/// ```
pub const IconSet = struct {
    codepoints: std.EnumArray(Icon, u21),
};

/// One icon as a component draws it: text of `utf8()` in font `font`, the
/// integer of the application's `FontId`.
///
/// ```zig
/// if (tokens.icon(.check)) |check| {
///     ui.text(check.utf8(), .{ .font = @enumFromInt(check.font), .size = tokens.icon_sizes.get(.medium) });
/// }
/// ```
pub const IconGlyph = struct {
    font: u32,
    codepoint: u21,
    encoded: [4]u8,
    encoded_len: u3,

    /// Null for a codepoint UTF-8 cannot encode, a surrogate or past
    /// U+10FFFF.
    pub fn of(font: u32, codepoint: u21) ?IconGlyph {
        var encoded: [4]u8 = @splat(0);
        const encoded_len = std.unicode.utf8Encode(codepoint, &encoded) catch return null;
        return .{ .font = font, .codepoint = codepoint, .encoded = encoded, .encoded_len = encoded_len };
    }

    pub fn utf8(self: *const IconGlyph) []const u8 {
        return self.encoded[0..self.encoded_len];
    }
};

/// How far a part stands above the page, each level one shadow and a rim:
/// `raised` for a card, `floating` for a menu, a popover or a tooltip,
/// `modal` for a dialog or a toast, `topmost` for a command palette or a
/// row being dragged.
pub const Elevation = enum { raised, floating, modal, topmost };

/// A hue of the categorical palette, for what is told apart by more than
/// color, such as a chart's series. Each has a fill and a container, and
/// the text on each.
pub const Category = enum {
    blue,
    violet,
    rose,
    coral,
    amber,
    green,
    teal,
    graphite,

    /// The category a name always takes, wherever and whenever it is
    /// drawn: FNV-1a of its bytes, among the eight.
    ///
    /// ```zig
    /// const colors = tokens.categories.get(.of("Ana Ribeiro"));
    /// ```
    pub fn of(name: []const u8) Category {
        const count = @typeInfo(Category).@"enum".fields.len;
        return @enumFromInt(std.hash.Fnv1a_32.hash(name) % count);
    }
};

/// What a surface is for: a neutral depth, or a tint at a strength.
/// `Tokens.kind` gives its colors.
///
/// ```zig
/// const panel = tokens.kind(.{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } });
/// var label = tokens.text_styles.get(.label);
/// label.color = panel.text.get(.muted);
/// ui.open(.{ .decoration = .{ .background = panel.surface } });
/// ui.text("Moored", label);
/// ```
pub const SurfaceKind = union(enum) {
    depth: Depth,
    tinted: Tinted,

    /// How many kinds there are: each depth, and each tint at each strength.
    pub const count = depth_count + Tint.count * strength_count;
    const depth_count = @typeInfo(Depth).@"enum".fields.len;
    const strength_count = @typeInfo(Strength).@"enum".fields.len;

    /// Every kind, the depths first, in the order `index` numbers them.
    pub const all: [count]SurfaceKind = all: {
        var kinds: [count]SurfaceKind = undefined;
        for (&kinds, 0..) |*kind, kind_index| kind.* = ofIndex(kind_index);
        break :all kinds;
    };

    /// Its place among the `count` kinds, from 0.
    pub fn index(self: SurfaceKind) usize {
        return switch (self) {
            .depth => |depth| @intFromEnum(depth),
            .tinted => |tinted| depth_count + tinted.tint.index() * strength_count + @intFromEnum(tinted.strength),
        };
    }

    fn ofIndex(kind_index: usize) SurfaceKind {
        if (kind_index < depth_count) return .{ .depth = @enumFromInt(kind_index) };
        const tinted_index = kind_index - depth_count;
        return .{ .tinted = .{ .tint = .ofIndex(tinted_index / strength_count), .strength = @enumFromInt(tinted_index % strength_count) } };
    }
};

/// How far a neutral surface stands from the page: `sunken` a step away
/// from the viewer, `surface`, `raised` and `overlay` one, two and three
/// steps toward them. A step that would pass white stops there, and the
/// rim tells the depths apart.
pub const Depth = enum { sunken, page, surface, raised, overlay };

/// A tint at a strength, lying on the surface around it.
pub const Tinted = struct { tint: Tint, strength: Strength };

/// The hue a tinted surface takes: the page's neutral, the accent, a
/// status, or a category.
pub const Tint = union(enum) {
    neutral,
    accent,
    danger,
    warning,
    success,
    category: Category,

    /// How many tints there are, each category one.
    pub const count = 5 + @typeInfo(Category).@"enum".fields.len;

    /// Its place among the `count` tints, from 0.
    pub fn index(self: Tint) usize {
        return switch (self) {
            .category => |category| 5 + @as(usize, @intFromEnum(category)),
            else => @intFromEnum(std.meta.activeTag(self)),
        };
    }

    fn ofIndex(tint_index: usize) Tint {
        return switch (tint_index) {
            0 => .neutral,
            1 => .accent,
            2 => .danger,
            3 => .warning,
            4 => .success,
            else => .{ .category = @enumFromInt(tint_index - 5) },
        };
    }
};

/// How strongly a tint shows: `faint` half a step of the depths toward its
/// text, `subtle` a container's tone, `strong` a selection's, and `solid`
/// a fill on its ramp with text drawn on it.
pub const Strength = enum { faint, subtle, strong, solid };

/// Text, an icon or an outline on a kind: `regular`, `muted` or `accent`,
/// each meeting its target on the kind.
pub const Emphasis = enum { regular, muted, accent };

/// What a surface lets through: nothing, what lies beneath it under its
/// color at an `alpha`, or that blurred, by a `radius` as
/// `zui.BackdropBlur` takes it. The alpha is the least a resolver draws, at
/// a transparency of 1 and a contrast of 0.
pub const Material = union(enum) {
    @"opaque",
    translucent: struct { alpha: f32 },
    blurred: struct { alpha: f32, radius: f32 },
};

/// A face's vertical metrics in font units.
pub const FaceMetrics = struct {
    ascent: f32,
    /// Below the baseline, so negative.
    descent: f32,
    x_height: f32,
    cap_height: f32,

    /// From any value with these four fields, such as a
    /// `zui_glyphs.FontMetrics`.
    pub fn of(metrics: anytype) FaceMetrics {
        return .{ .ascent = metrics.ascent, .descent = metrics.descent, .x_height = metrics.x_height, .cap_height = metrics.cap_height };
    }

    /// The x-height of text of size 1; zero for metrics that measure no
    /// height.
    pub fn xHeightPerSize(self: FaceMetrics) f32 {
        const span = self.ascent - self.descent;
        return if (span > 0 and self.x_height > 0) self.x_height / span else 0;
    }
};

/// A color in OKLCH: `lightness` from 0 to 1, `chroma` from 0, and `hue`
/// in degrees.
pub const Oklch = struct {
    lightness: f32,
    chroma: f32,
    hue: f32,
};

/// What an application or a theme pack declares; a resolver makes `Tokens`
/// from it and the user's preferences.
///
/// ```zig
/// pub const harbor: zui.design.Design = .{
///     .name = "themes.harbor",
///     .factors = .{ .corner_shape = .continuous },
///     .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 }, .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 } },
///     .type = .{ .ratio = 1.25, .fonts = .{ .regular = fonts.inter, .strong = fonts.inter_bold, .monospace = fonts.mono } },
/// };
/// ```
pub const Design = struct {
    /// How a resolver's messages name the design, such as `demo.design`.
    name: []const u8 = "the design",
    /// Its presets of the look, which a user's factors replace; its
    /// `corner_radius` is `shapes`' control's.
    factors: Factors = .{},
    seeds: Seeds,
    type: TypeScale = .{},
    /// Each role's size at the presets.
    shapes: std.EnumArray(ShapeRole, CornerSize) = default_shapes,
    /// What each spacing step gives, in layout units.
    spacing: SpacingTable = default_spacing,
    /// The pages every color is placed from.
    bases: Bases = .{},
    /// What its chrome and its overlays may let through, as far as the
    /// user's transparency and contrast allow.
    materials: Materials = .{},
    /// Roles given colors of their own, each role at most once.
    pins: []const Pin = &.{},
    motion: Motion = .{},
    /// Where `type.fonts.icons` draws each `Icon`; the two are given
    /// together or not at all.
    icons: ?IconSet = null,
    /// Each category's hue and chroma, its lightness unused, as the
    /// accent's seed gives the accent's.
    categories: std.EnumArray(Category, Oklch) = default_categories,

    /// The eight accent presets of zui's default design.
    pub const default_categories: std.EnumArray(Category, Oklch) = .init(.{
        .blue = .{ .lightness = 0.55, .chroma = 0.17, .hue = 258 },
        .violet = .{ .lightness = 0.55, .chroma = 0.16, .hue = 295 },
        .rose = .{ .lightness = 0.55, .chroma = 0.15, .hue = 355 },
        .coral = .{ .lightness = 0.55, .chroma = 0.16, .hue = 32 },
        .amber = .{ .lightness = 0.55, .chroma = 0.14, .hue = 70 },
        .green = .{ .lightness = 0.55, .chroma = 0.14, .hue = 150 },
        .teal = .{ .lightness = 0.55, .chroma = 0.11, .hue = 195 },
        .graphite = .{ .lightness = 0.55, .chroma = 0.02, .hue = 258 },
    });

    /// The page in light and in dark, read whole; every neutral color is
    /// placed from it. Null is L 0.979 in light and 0.185 in dark, on the
    /// neutral seed. A light page has L 0.70 or above, a dark one below.
    ///
    /// ```zig
    /// .bases = .{
    ///     .light_page = .{ .lightness = 0.975, .chroma = 0.025, .hue = 88 }, // warm paper
    ///     .dark_page = .{ .lightness = 0.30, .chroma = 0.01, .hue = 250 }, // dim
    /// },
    /// ```
    pub const Bases = struct {
        light_page: ?Oklch = null,
        dark_page: ?Oklch = null,
    };

    /// The materials of `surface_chrome` and `surface_overlay`; every other
    /// surface is opaque.
    ///
    /// ```zig
    /// .materials = .{ .chrome = .{ .translucent = .{ .alpha = 0.9 } }, .overlay = .{ .blurred = .{ .alpha = 0.85, .radius = 24 } } },
    /// ```
    pub const Materials = struct {
        chrome: Material = .@"opaque",
        overlay: Material = .@"opaque",
    };

    /// Each becomes a tonal ramp, and every role is taken from a ramp. An
    /// accent alone gives a whole design:
    ///
    /// ```zig
    /// .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 } },
    /// ```
    pub const Seeds = struct {
        accent: Oklch,
        /// Null is the accent's hue at a twentieth of its chroma.
        neutral: ?Oklch = null,
        /// The hue of each status role, in degrees; null takes the
        /// resolver's own.
        danger_hue: ?f32 = null,
        warning_hue: ?f32 = null,
        success_hue: ?f32 = null,
    };

    /// Each `TypeRole` is a step of a modular scale from the body size.
    pub const TypeScale = struct {
        ratio: f32 = 1.2,
        /// Body text's size in a font whose face `faces` does not give.
        body_size: f32 = 15,
        /// Body text's x-height in layout units, which each font whose
        /// face `faces` gives is sized to, so two faces at one role look
        /// one size. Atkinson Hyperlegible's at 15 is 6.
        x_height: f32 = 6,
        fonts: Fonts = .{},
        faces: Faces = .{},
        /// The application's fonts of each face; given, every text style
        /// is set in `factors.face`'s, and `fonts` is read only for its
        /// icons.
        typefaces: ?*const Typefaces = null,
    };

    /// Each font's face, as the application's font system measures it.
    ///
    /// ```zig
    /// var app_design = harbor;
    /// app_design.type.faces.regular = .of(text.fontMetrics(fonts.inter).?);
    /// ```
    pub const Faces = struct {
        regular: ?FaceMetrics = null,
        strong: ?FaceMetrics = null,
        monospace: ?FaceMetrics = null,
        /// Null takes `regular`'s, as an italic is cut on its upright's
        /// metrics.
        italic: ?FaceMetrics = null,
        /// Null takes `strong`'s.
        strong_italic: ?FaceMetrics = null,
    };

    /// Each the integer value of the application's `FontId`, so a design
    /// names its fonts without knowing that type.
    ///
    /// ```zig
    /// app_design.type.fonts = .{
    ///     .regular = @intFromEnum(FontId.atkinson_regular),
    ///     .strong = @intFromEnum(FontId.atkinson_bold),
    ///     .monospace = @intFromEnum(FontId.liberation_mono),
    ///     .italic = @intFromEnum(FontId.atkinson_italic),
    ///     .strong_italic = @intFromEnum(FontId.atkinson_bold_italic),
    /// };
    /// ```
    pub const Fonts = struct {
        regular: u32 = 0,
        strong: u32 = 0,
        monospace: u32 = 0,
        /// The slanted `regular`; null sets emphasis in `regular` itself.
        italic: ?u32 = null,
        /// The slanted `strong`; null sets emphasis in `strong` itself.
        strong_italic: ?u32 = null,
        /// The font `Design.icons` draws in; null for a design without
        /// icons.
        icons: ?u32 = null,
    };

    /// zui's own lengths at each spacing step, which a design that
    /// gives no table of its own spaces by.
    pub const default_spacing: SpacingTable = .fromNamed(.{
        .space = .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 8, .l = 12, .xl = 16, .xxl = 24 }),
        .control_heights = .init(.{ .small = 24, .medium = 28, .large = 36 }),
        .icon_sizes = .init(.{ .small = 12, .medium = 16, .large = 20 }),
    }, .{
        .space = .init(.{ .none = 0, .hair = 1, .xs = 4, .s = 8, .m = 12, .l = 16, .xl = 24, .xxl = 32 }),
        .control_heights = .init(.{ .small = 28, .medium = 36, .large = 44 }),
        .icon_sizes = .init(.{ .small = 16, .medium = 20, .large = 24 }),
    }, .{
        .space = .init(.{ .none = 0, .hair = 2, .xs = 6, .s = 10, .m = 16, .l = 24, .xl = 32, .xxl = 48 }),
        .control_heights = .init(.{ .small = 32, .medium = 44, .large = 52 }),
        .icon_sizes = .init(.{ .small = 16, .medium = 24, .large = 28 }),
    });

    pub const default_shapes: std.EnumArray(ShapeRole, CornerSize) = .init(.{
        .control = .sharp,
        .container = .smooth,
        .popup = .smooth,
        .chip = .bubble,
        .image = .smooth,
        .indicator = .bubble,
    });
};

/// How motion moves, a family of curves and springs: `none` lands every
/// motion at once, `smooth` eases as the design says and never passes a
/// target, and `bouncy` passes it and settles back.
pub const MotionStyle = enum(u8) { none, smooth, bouncy };

/// How long a `standard` motion takes, the user's duration target; every
/// other pace follows from it, between `floorSeconds` and
/// `ceilingSeconds`.
pub const MotionTarget = enum(u8) {
    fastest,
    faster,
    regular,
    slower,
    slowest,

    pub fn seconds(self: MotionTarget) f32 {
        return switch (self) {
            .fastest => 0.1,
            .faster => 0.14,
            .regular => 0.2,
            .slower => 0.28,
            .slowest => 0.4,
        };
    }

    /// The least time a motion that is not `instant` takes.
    pub fn floorSeconds(self: MotionTarget) f32 {
        return self.seconds() / 2;
    }

    /// The most time any motion takes.
    pub fn ceilingSeconds(self: MotionTarget) f32 {
        return self.seconds() * 2;
    }

    /// The time of a motion of `pace` that is neither stretched nor
    /// shortened by its style.
    pub fn secondsOf(self: MotionTarget, pace: motion.Pace) f32 {
        return self.seconds() * @as(f32, switch (pace) {
            .instant => 0,
            .quick => 0.6,
            .standard => 1,
            .slow => 1.5,
        });
    }
};

/// How each kind of change moves, each naming its pace. A design gives each
/// kind's pace and curve; `zui_design.resolve` writes its time, and its
/// spring's damping, from the factors' `motion_target` and
/// `motion_style`. A motion lands at once when the environment's reduced
/// motion drops its pace, so no token is zeroed for it.
///
/// ```zig
/// const knob_x = zui.motion.spring(ui, knob_id, f32, if (on) track_width else 0, tokens.motion.toggle);
/// const scale = zui.motion.tween(ui, button_id, f32, if (ui.pressed(button_id)) tokens.motion.press_scale else 1, tokens.motion.press);
/// ```
pub const Motion = struct {
    /// A hover, focus or selection changing a part's colors, which never
    /// overshoot.
    state: motion.TweenOptions = .{ .pace = .quick },
    /// A control shrinking under the pointer to `press_scale`.
    press: motion.TweenOptions = .{ .pace = .quick },
    /// A switch's knob.
    toggle: motion.SpringOptions = .{ .pace = .standard },
    /// A checkbox's mark or a radio's dot.
    check: motion.TweenOptions = .{ .pace = .quick },
    popover_enter: motion.TweenOptions = .{ .pace = .standard },
    popover_exit: motion.TweenOptions = .{ .pace = .quick, .easing = .ease_in },
    dialog_enter: motion.TweenOptions = .{ .pace = .standard },
    dialog_exit: motion.TweenOptions = .{ .pace = .quick, .easing = .ease_in },
    toast_enter: motion.SpringOptions = .{ .pace = .slow },
    toast_exit: motion.TweenOptions = .{ .pace = .quick, .easing = .ease_in },
    /// A drawer or sheet sliding in or out.
    drawer: motion.SpringOptions = .{ .pace = .slow },
    /// An item of a list moving to its new place.
    reorder: motion.SpringOptions = .{ .pace = .standard },
    /// A disclosure or accordion opening or closing.
    disclosure: motion.TweenOptions = .{ .pace = .standard, .easing = .ease_in_out },
    /// The scale a pressed control draws at; 1 draws it unscaled.
    press_scale: f32 = 1,
};

/// A raw color a part draws as it is, outside every contrast check; the
/// audit lists it with its reason.
pub const Unchecked = struct {
    color: style.Color,
    reason: []const u8,
};

/// A design's own color for one role, in light, dark or both, the role
/// named by its tag. The role's partner and its state layers are solved
/// from it.
///
/// ```zig
/// .pins = &.{
///     .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a2f3a) } },
///     .{ .role = "brand", .light = .{ .unchecked = .{ .color = .rgb(0xff00ff), .reason = "the brand's logo" } } },
/// },
/// ```
pub const Pin = struct {
    role: []const u8,
    light: ?PinnedColor = null,
    dark: ?PinnedColor = null,

    /// The color pinned for `dark` or light, or null.
    pub fn colorIn(self: Pin, dark: bool) ?PinnedColor {
        return if (dark) self.dark else self.light;
    }
};

/// A pinned color: `.checked`, held to its pair's contrast target with its
/// partner solved against it, or `.unchecked`, drawn as given in every
/// state, outside every check, and listed by the audit with its reason.
pub const PinnedColor = union(enum) {
    checked: style.Color,
    unchecked: Unchecked,

    pub fn color(self: PinnedColor) style.Color {
        return switch (self) {
            .checked => |checked| checked,
            .unchecked => |unchecked| unchecked.color,
        };
    }
};

/// The color a part names: a `ColorRole` by its tag, one of the
/// application's `ExtraRoles` through `.extra`, or a raw color through
/// `.unchecked`.
///
/// ```zig
/// .surface = .accent_container,
/// .surface = .extra(.brand),
/// .icon = .unchecked(.rgb(0xff00ff), "the brand's logo"),
/// ```
pub fn ColorChoice(comptime ExtraRoles: type) type {
    return union(enum) {
        const Choice = @This();

        background,
        surface,
        surface_raised,
        surface_sunken,
        surface_overlay,
        surface_inverse,
        surface_chrome,
        surface_alternate,
        on_surface,
        on_surface_muted,
        on_surface_inverse,
        on_surface_accent,
        accent,
        on_accent,
        accent_container,
        on_accent_container,
        secondary_container,
        on_secondary_container,
        danger,
        on_danger,
        danger_container,
        on_danger_container,
        warning,
        on_warning,
        warning_container,
        on_warning_container,
        success,
        on_success,
        success_container,
        on_success_container,
        selection,
        on_selection,
        outline,
        outline_muted,
        focus,
        scrim,
        shadow,
        rim,
        extra_role: if (ExtraRoles == void) enum {} else ExtraRoles,
        unchecked_color: Unchecked,

        pub fn extra(role: if (ExtraRoles == void) enum {} else ExtraRoles) Choice {
            return .{ .extra_role = role };
        }

        /// `reason` says why the color is exempt, and must not be empty.
        pub fn unchecked(color: style.Color, reason: []const u8) Choice {
            return .{ .unchecked_color = .{ .color = color, .reason = reason } };
        }

        /// The `ColorRole` it names, or null for an extra role or a raw color.
        pub fn colorRole(comptime choice: Choice) ?ColorRole {
            return switch (choice) {
                .extra_role, .unchecked_color => null,
                else => @field(ColorRole, @tagName(choice)),
            };
        }
    };
}

/// How one part of a component looks, in roles and tiers, never values.
/// `.on` names the part its text, icon or outline is drawn on, so every
/// pair the component can draw is known before it is drawn.
pub fn PartAppearance(comptime ExtraRoles: type) type {
    return struct {
        surface: ?Choice = null,
        text: ?Choice = null,
        icon: ?Choice = null,
        /// Drawn while the part is not focused, `outline_width` wide in
        /// `outline_muted` or `rim` and `state_outline_width` in any other.
        outline: ?Choice = null,
        /// A part of the same component, as an enum literal. A part that
        /// draws text or an icon names one; an outline without one is drawn
        /// on the part's own surface.
        on: ?@EnumLiteral() = null,
        shape: ?ShapeRole = null,
        padding: Padding = .{},
        gap: Space = .none,
        type: ?TypeRole = null,
        /// A part with a target takes input, so while focused it draws the
        /// `focus` role as a ring `focus_ring_offset` outside its edge, in
        /// place of its outline, unless `states.focused` gives an outline.
        target: Target = .none,
        /// Each state's colors default to the part's own, in that state's
        /// layer; one given here replaces them in that state.
        states: States = .{},
        /// What tells this part from those `zuiDistinguish` pairs it with,
        /// without color, such as "its check mark". A pair with a cue need
        /// not differ in lightness.
        cue: ?[]const u8 = null,

        pub const Choice = ColorChoice(ExtraRoles);

        pub const Padding = struct {
            x: Space = .none,
            y: Space = .none,
        };

        /// What a state may give a part in place of its own colors.
        pub const Colors = struct {
            surface: ?Choice = null,
            text: ?Choice = null,
            icon: ?Choice = null,
            outline: ?Choice = null,
        };

        pub const States = struct {
            hovered: ?Colors = null,
            pressed: ?Colors = null,
            focused: ?Colors = null,
            disabled: ?Colors = null,
        };

        /// The part's colors in `state`, an override replacing its own.
        pub fn colorsIn(comptime self: @This(), comptime state: WidgetState) Colors {
            const own: Colors = .{ .surface = self.surface, .text = self.text, .icon = self.icon, .outline = self.outline };
            const override: ?Colors = switch (state) {
                .idle => null,
                .hovered => self.states.hovered,
                .pressed => self.states.pressed,
                .focused => self.states.focused,
                .disabled => self.states.disabled,
            };
            const replacing = override orelse return own;
            return .{
                .surface = replacing.surface orelse own.surface,
                .text = replacing.text orelse own.text,
                .icon = replacing.icon orelse own.icon,
                .outline = replacing.outline orelse own.outline,
            };
        }
    };
}

/// The struct `Appearance` takes: a field for each tag of `Part`.
pub fn Parts(comptime Part: type, comptime ExtraRoles: type) type {
    if (@typeInfo(Part) != .@"enum") @compileError("zui: an appearance's Part must be an enum, got " ++ @typeName(Part));
    const tags = @typeInfo(Part).@"enum".fields;
    const Declared = ?PartAppearance(ExtraRoles);
    const undeclared: Declared = null;
    var names: [tags.len][]const u8 = undefined;
    for (tags, &names) |tag, *name| name.* = tag.name;
    return @Struct(.auto, null, &names, &@splat(Declared), &@splat(.{ .default_value_ptr = &undeclared }));
}

/// A component's look, as its `zuiAppearance`, in the built-in roles.
/// `Tokens.look` checks it at compile time.
///
/// ```zig
/// const Chip = struct {
///     pub const Part = enum { container, container_selected, label, close };
///
///     pub const zuiAppearance = zui.design.Appearance(Part, .{
///         .container = .{ .surface = .secondary_container, .shape = .chip, .padding = .{ .x = .s, .y = .xs }, .gap = .xs },
///         .container_selected = .{ .surface = .accent_container, .shape = .chip, .padding = .{ .x = .s, .y = .xs }, .gap = .xs, .cue = "a check mark before its label" },
///         .label = .{ .text = .on_secondary_container, .type = .label, .on = .container },
///         .close = .{ .icon = .on_secondary_container, .on = .container, .target = .touch, .cue = "the pointer over it" },
///     });
///
///     pub const zuiDistinguish = .{
///         .{ .container, .container_selected },
///         .{ .close, .idle, .hovered },
///     };
/// };
/// ```
pub fn Appearance(comptime Part: type, comptime parts: Parts(Part, void)) type {
    return AppearanceWith(Part, void, parts);
}

/// `Appearance` whose parts may also name the application's `ExtraRoles`,
/// through `.extra(role)`; it is read only by `Tokens` of those roles.
pub fn AppearanceWith(comptime PartType: type, comptime ExtraRolesType: type, comptime declared: Parts(PartType, ExtraRolesType)) type {
    return struct {
        pub const Part = PartType;
        pub const ExtraRoles = ExtraRolesType;
        pub const parts = declared;

        /// Every raw color the component draws, for the audit to list.
        pub const unchecked_colors: []const UncheckedColor(Part) = uncheckedColorsOf(Part, ExtraRoles, declared);

        pub fn of(comptime part: Part) PartAppearance(ExtraRoles) {
            return @field(parts, @tagName(part)).?;
        }
    };
}

/// A raw color in an appearance: the part, the state it is given in (null
/// for the part's own), and the color with its reason.
pub fn UncheckedColor(comptime Part: type) type {
    return struct {
        part: Part,
        state: ?WidgetState,
        unchecked: Unchecked,
    };
}

fn uncheckedColorsOf(comptime Part: type, comptime ExtraRoles: type, comptime declared: Parts(Part, ExtraRoles)) []const UncheckedColor(Part) {
    var found: []const UncheckedColor(Part) = &.{};
    for (std.enums.values(Part)) |part| {
        const appearance = @field(declared, @tagName(part)) orelse continue;
        const own: PartAppearance(ExtraRoles).Colors = .{ .surface = appearance.surface, .text = appearance.text, .icon = appearance.icon, .outline = appearance.outline };
        found = found ++ uncheckedIn(Part, part, null, own);
        for (std.meta.fields(@TypeOf(appearance.states))) |state| {
            const colors = @field(appearance.states, state.name) orelse continue;
            found = found ++ uncheckedIn(Part, part, @field(WidgetState, state.name), colors);
        }
    }
    return found;
}

fn uncheckedIn(comptime Part: type, comptime part: Part, comptime state: ?WidgetState, comptime colors: anytype) []const UncheckedColor(Part) {
    var found: []const UncheckedColor(Part) = &.{};
    for (std.meta.fields(@TypeOf(colors))) |field| {
        const choice = @field(colors, field.name) orelse continue;
        if (choice == .unchecked_color) found = found ++ .{UncheckedColor(Part){ .part = part, .state = state, .unchecked = choice.unchecked_color }};
    }
    return found;
}

/// The resolved values a frame reads. A resolver writes them; they are
/// empty until then.
///
/// `ExtraRoles` is `void`, or an enum of the application's roles. Each
/// role has a pair in `zuiPairs` or a `SurfaceKind` in `zuiKinds`; a role
/// paired with a kind's role is its text.
///
/// ```zig
/// const Roles = enum {
///     brand,
///     on_brand,
///     chart_line,
///     panel,
///     on_panel,
///
///     pub const zuiPairs = .{ .brand = .on_brand, .on_brand = .brand, .chart_line = .surface, .on_panel = .panel };
///     pub const zuiKinds = .{ .panel = zui.design.SurfaceKind{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } } };
/// };
///
/// var tokens: zui.design.Tokens(Ui, Roles) = .{};
/// const look = tokens.look(Chip, .container, ui.widgetState(id));
/// ui.open(.{ .id = id, .decoration = look.decoration, .layout = .{ .padding = look.padding, .child_gap = look.gap } });
/// ```
pub fn Tokens(comptime Ui: type, comptime ExtraRoles: type) type {
    comptime contracts.checkExtraRoles(ExtraRoles);
    return struct {
        const Self = @This();

        pub const has_extra_roles = ExtraRoles != void;
        const encloses_children = @hasDecl(Ui, "nests_corners") and Ui.nests_corners;
        pub const ColorsByRole = std.EnumArray(WidgetState, std.EnumArray(ColorRole, Ui.Color));
        pub const ExtraColorsByRole = if (has_extra_roles) std.EnumArray(WidgetState, std.EnumArray(ExtraRoles, Ui.Color)) else void;

        /// Each role's color in each state's layer.
        colors: ColorsByRole = .initFill(.initFill(.transparent)),
        extra_colors: ExtraColorsByRole = if (has_extra_roles) .initFill(.initFill(.transparent)) else {},
        spacing: std.EnumArray(Space, f32) = .initFill(0),
        /// What a part that draws text multiplies its padding by, so large
        /// text has room.
        text_padding_scale: f32 = 1,
        text_styles: std.EnumArray(TypeRole, Ui.TextStyle) = .initFill(.{}),
        /// Each type role's style for emphasis: its own in the italic of
        /// its font, sized by that italic's face. `code` and `numeric`
        /// keep the monospace font, which has no italic.
        italic_text_styles: std.EnumArray(TypeRole, Ui.TextStyle) = .initFill(.{}),
        corner_radii: std.EnumArray(ShapeRole, style.CornerRadius) = .initFill(.zero),
        corner_shapes: std.EnumArray(ShapeRole, style.CornerShape) = .initFill(.round),
        /// The least width and height the pointer hits a part with each
        /// target across, which a part declares as its hit size.
        target_floors: std.EnumArray(Target, f32) = .initFill(0),
        /// A control's height at each size, at the spacing step, with room
        /// for its line of text at the text scale.
        control_heights: std.EnumArray(ControlSize, f32) = .initFill(0),
        /// How much of each of `control_heights` the text scale and a coarse
        /// pointer added, for a mark in a control, such as a check box, that
        /// keeps its size.
        control_height_growth: std.EnumArray(ControlSize, f32) = .initFill(0),
        /// The side of the icon a control of each size draws.
        icon_sizes: std.EnumArray(ControlSize, f32) = .initFill(0),
        /// The border width factor's: an `outline_muted` edge, a rim and a
        /// divider are drawn this wide, and not at all at 0.
        outline_width: f32 = 0,
        /// Every other outline shows a state, and is drawn this wide:
        /// `outline_width`, but never below 1.
        state_outline_width: f32 = 0,
        /// Wider than `state_outline_width`, so the ring never reads as a
        /// border.
        focus_ring_width: f32 = 0,
        /// The gap between a part's edge and its focus ring.
        focus_ring_offset: f32 = 0,
        elevations: std.EnumArray(Elevation, Lift) = .initFill(.{}),
        /// How far `surface_chrome` and `surface_overlay` blur what lies
        /// beneath them; 0 where they do not.
        chrome_blur_radius: f32 = 0,
        overlay_blur_radius: f32 = 0,
        /// The width of a column of body text, in layout units.
        measure: f32 = 0,
        motion: Motion = .{},
        /// The font each `Icon` is drawn in, null when the design has no
        /// icons, and each icon's codepoint in it.
        icon_font: ?u32 = null,
        icon_codepoints: std.EnumArray(Icon, u21) = .initFill(0),
        /// Each category's colors at rest, each pair meeting its text's
        /// contrast target.
        categories: std.EnumArray(Category, CategoryColors) = .initFill(.{}),
        /// Each `SurfaceKind`'s colors, by `index`; read through `kind`.
        kinds: [SurfaceKind.count]KindColors = @splat(.{}),

        /// A kind's surface at rest and the text of each emphasis on it,
        /// each meeting its target.
        pub const KindColors = struct {
            surface: Ui.Color = .transparent,
            text: std.EnumArray(Emphasis, Ui.Color) = .initFill(.transparent),
        };

        /// The colors of `surface_kind`, for a part of an application's
        /// that no role names.
        pub fn kind(self: *const Self, surface_kind: SurfaceKind) KindColors {
            return self.kinds[surface_kind.index()];
        }

        /// A category's fill and container, as the accent's are, and the
        /// text on each.
        pub const CategoryColors = struct {
            fill: Ui.Color = .transparent,
            on_fill: Ui.Color = .transparent,
            container: Ui.Color = .transparent,
            on_container: Ui.Color = .transparent,
        };

        /// What a part at one `Elevation` draws beneath and around itself.
        pub const Lift = struct {
            /// The role its surface takes, drawn in its part's state.
            surface: ColorRole = .surface_raised,
            shadow: Ui.Shadow = .{ .color = .transparent },
            /// Drawn `outline_width` wide round its edge; null for none.
            rim: ?Ui.Color = null,
        };

        /// A part in one state, in the context's own types.
        pub const Look = struct {
            decoration: Ui.Decoration = .{},
            /// For the element's effects, where the part's surface is
            /// blurred: its tint is the surface's color, so the decoration
            /// has no background.
            backdrop_blur: ?Ui.BackdropBlur = null,
            padding: style.Edges = .zero,
            gap: f32 = 0,
            /// The part's type role's style, colored by its text or icon role.
            text: Ui.TextStyle = .{},
            /// The least width and height the part is hit across, its
            /// target's floor; it does not size the part.
            hit_size: [2]f32 = .{ 0, 0 },
        };

        pub fn space(self: *const Self, tier: Space) f32 {
            return self.spacing.get(tier);
        }

        /// How far `role` blurs what lies beneath it; 0 for a role whose
        /// material is not blurred.
        pub fn blurRadiusOf(self: *const Self, role: ColorRole) f32 {
            return switch (role) {
                .surface_chrome => self.chrome_blur_radius,
                .surface_overlay => self.overlay_blur_radius,
                else => 0,
            };
        }

        /// `name` in the design's icon font, or null when the design has
        /// none, so the component draws no icon.
        pub fn icon(self: *const Self, name: Icon) ?IconGlyph {
            const font = self.icon_font orelse return null;
            return .of(font, self.icon_codepoints.get(name));
        }

        /// `part` of `Component` in `state`, from the roles its
        /// `zuiAppearance` names. Checks the component's appearance
        /// contract the first time it is read.
        pub fn look(self: *const Self, comptime Component: type, part: PartOf(Component), state: WidgetState) Look {
            return switch (part) {
                inline else => |known_part| switch (state) {
                    inline else => |known_state| self.lookIn(comptime Component.zuiAppearance.of(known_part), known_state),
                },
            };
        }

        fn PartOf(comptime Component: type) type {
            contracts.checkAppearance(Component, ExtraRoles);
            return Component.Part;
        }

        fn lookIn(self: *const Self, comptime declared: anytype, comptime state: WidgetState) Look {
            const colors = comptime declared.colorsIn(state);
            var result: Look = .{
                .gap = self.space(declared.gap),
                .hit_size = @splat(self.target_floors.get(declared.target)),
            };
            const padding_scale = if (colors.text != null) self.text_padding_scale else 1;
            result.padding = .symmetric(self.space(declared.padding.x) * padding_scale, self.space(declared.padding.y) * padding_scale);
            if (declared.type) |type_role| result.text = self.text_styles.get(type_role);
            const foreground = comptime if (colors.text != null) colors.text else colors.icon;
            if (foreground) |drawn| result.text.color = self.colorOf(drawn, state);
            if (colors.surface) |surface| {
                const color = self.colorOf(surface, state);
                const blur_radius = if (comptime materialRoleOf(surface)) |role| self.blurRadiusOf(role) else 0;
                if (blur_radius > 0) {
                    result.backdrop_blur = .{ .radius = blur_radius, .tint = color };
                } else result.decoration.background = color;
            }
            if (declared.shape) |shape| {
                result.decoration.corner_radius = self.corner_radii.get(shape);
                result.decoration.corner_shape = self.corner_shapes.get(shape);
                const encloses = comptime shape.padsChildren() and (declared.padding.x != .none or declared.padding.y != .none);
                if (comptime encloses_children) {
                    const has_background_at_rest = comptime if (declared.surface) |surface| materialRoleOf(surface) == null else false;
                    if (encloses or !has_background_at_rest) {
                        result.decoration.nested_corners = .{ .lead = if (encloses) .children else .itself, .painted_at_rest = self.paintsAtRest(declared) };
                    }
                } else if (encloses) {
                    const least_padding = @min(@min(result.padding.left, result.padding.right), @min(result.padding.top, result.padding.bottom));
                    const most = result.decoration.corner_shape.radiusClearing(least_padding, least_padding);
                    const radius = result.decoration.corner_radius;
                    result.decoration.corner_radius = .{ .top_left = @min(radius.top_left, most), .top_right = @min(radius.top_right, most), .bottom_left = @min(radius.bottom_left, most), .bottom_right = @min(radius.bottom_right, most) };
                }
            }
            const draws_focus_ring = state == .focused and declared.target != .none and
                (declared.states.focused == null or declared.states.focused.?.outline == null);
            if (draws_focus_ring) {
                result.decoration.border = .{ .color = self.colors.get(state).get(.focus), .widths = .all(self.focus_ring_width), .offset = self.focus_ring_offset };
            } else if (colors.outline) |outline| {
                const width = self.outlineWidthOf(outline);
                if (width > 0) result.decoration.border = .{ .color = self.colorOf(outline, state), .widths = .all(width) };
            }
            return result;
        }

        fn paintsAtRest(self: *const Self, comptime declared: anytype) bool {
            if (declared.surface != null) return true;
            return if (declared.outline) |outline| self.outlineWidthOf(outline) > 0 else false;
        }

        fn outlineWidthOf(self: *const Self, comptime outline: anytype) f32 {
            return if (comptime drawsAtStateOutlineWidth(outline)) self.state_outline_width else self.outline_width;
        }

        fn materialRoleOf(comptime choice: anytype) ?ColorRole {
            if (choice.colorRole()) |role| return if (role == .surface_chrome or role == .surface_overlay) role else null;
            if (choice != .extra_role or !@hasDecl(ExtraRoles, "zuiKinds")) return null;
            const name = @tagName(choice.extra_role);
            if (!@hasField(@TypeOf(ExtraRoles.zuiKinds), name)) return null;
            const declared_kind: SurfaceKind = @field(ExtraRoles.zuiKinds, name);
            return if (declared_kind.index() == (SurfaceKind{ .depth = .overlay }).index()) .surface_overlay else null;
        }

        /// `accent` and the like mark a selection, which would vanish at
        /// border width none.
        fn drawsAtStateOutlineWidth(comptime choice: anytype) bool {
            const role = choice.colorRole() orelse return true;
            return role != .outline_muted and role != .rim;
        }

        fn colorOf(self: *const Self, comptime choice: anytype, comptime state: WidgetState) Ui.Color {
            if (comptime choice.colorRole()) |role| return self.colors.get(state).get(role);
            return switch (choice) {
                .extra_role => |role| self.extra_colors.get(state).get(role),
                .unchecked_color => |unchecked| if (Ui.Color == style.Color) unchecked.color else .fromColor(unchecked.color),
                else => unreachable,
            };
        }
    };
}
