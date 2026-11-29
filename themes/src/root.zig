//! Designs an application resolves with `zui_design` in place of
//! `zui_design.default`, each a `zui.design.Design` made from seeds, type,
//! shapes, density and motion alone: the design languages of the desktops
//! zui runs on, Windows' Fluent, GNOME's libadwaita and KDE's Breeze; and
//! fifteen for kinds of software: professional, tooling, colourful, for
//! children, nerdy, social, angular, boring and hobby for applications,
//! fun, maximalist and niche for websites, and futuristic, dystopian and
//! alien for games. Each keeps the default's tones, so every
//! one meets the same contrast targets in light, dark and high contrast,
//! and follows the system's accent through `zui_design.Preferences`.
//!
//! A design is data and bundles no font. Beside each, `profiles` gives
//! its `Profile`: the `Kind` of software it is for, and the `Face` it
//! sets its text in, which the application maps to a font it has, such as
//! `zui_fonts.comic_neue_regular` for `.comic_neue`.
//!
//! ```zig
//! const app_design = design: {
//!     var language = switch (builtin.os.tag) {
//!         .windows => zui_themes.fluent,
//!         else => zui_themes.libadwaita,
//!     };
//!     language.type.fonts = .{
//!         .regular = @intFromEnum(FontId.atkinson_regular),
//!         .strong = @intFromEnum(FontId.atkinson_bold),
//!         .monospace = @intFromEnum(FontId.liberation_mono),
//!     };
//!     break :design language;
//! };
//!
//! // Each frame, before declaring the UI:
//! const preferences: zui_design.Preferences = .from(ui.environment(), app.choices);
//! if (!std.meta.eql(preferences, app.preferences)) {
//!     app.preferences = preferences;
//!     _ = zui_design.resolve(app_design, preferences, &app.tokens);
//! }
//! ```

const profile = @import("profile.zig");

pub const Kind = profile.Kind;
pub const Face = profile.Face;
pub const Profile = profile.Profile;

/// Windows 11's Fluent 2, as WinUI 3 draws it.
pub const fluent = @import("fluent.zig").fluent;
/// GNOME's design language, as libadwaita draws it.
pub const libadwaita = @import("libadwaita.zig").libadwaita;
/// KDE Plasma's Breeze.
pub const breeze = @import("breeze.zig").breeze;
/// Compact and neutral, with a restrained accent, for professional software.
pub const professional = @import("professional.zig").professional;
/// Compact, square and dense, with data in monospace, for tools.
pub const tooling = @import("tooling.zig").tooling;
/// High chroma, with accents across the roles, for bright software.
pub const colourful = @import("colourful.zig").colourful;
/// Roomy and round, with large text and a friendly face, for children.
pub const for_children = @import("for_children.zig").for_children;
/// Monospace throughout, in a phosphor terminal's tones.
pub const nerdy = @import("nerdy.zig").nerdy;
/// Round avatars and chips with a bright accent, for social software.
pub const social = @import("social.zig").social;
/// Every corner a 45 degree cut, in a hot orange on grey.
pub const angular = @import("angular.zig").angular;
/// Grey on grey with a flat type scale and no animation, for plain software.
pub const boring = @import("boring.zig").boring;
/// Walnut and linen with earth-toned categories, for a hobbyist's software.
pub const hobby = @import("hobby.zig").hobby;
/// A sunny orange on a pale sky, with big headings and squashing controls.
pub const fun = @import("fun.zig").fun;
/// The most saturated accent, tinted surfaces and towering headings, for exuberant pages.
pub const maximalist = @import("maximalist.zig").maximalist;
/// Chartreuse on mauve with status hues off the traffic light, for a subculture's pages.
pub const niche = @import("niche.zig").niche;
/// Electric cyan on a cold white with squircle corners and crisp motion, for a game set in a bright future.
pub const futuristic = @import("futuristic.zig").futuristic;
/// Sulfur on concrete in typewriter monospace, with heavy motion, for a game under a regime.
pub const dystopian = @import("dystopian.zig").dystopian;
/// Acid green on violet with organic corners and swaying motion, for a game on another world.
pub const alien = @import("alien.zig").alien;

/// Each design's `Profile`, under its design's name.
///
/// ```zig
/// const face = @field(zui_themes.profiles, "for_children").face; // .comic_neue
/// ```
pub const profiles = struct {
    pub const fluent: Profile = @import("fluent.zig").profile;
    pub const libadwaita: Profile = @import("libadwaita.zig").profile;
    pub const breeze: Profile = @import("breeze.zig").profile;
    pub const professional: Profile = @import("professional.zig").profile;
    pub const tooling: Profile = @import("tooling.zig").profile;
    pub const colourful: Profile = @import("colourful.zig").profile;
    pub const for_children: Profile = @import("for_children.zig").profile;
    pub const nerdy: Profile = @import("nerdy.zig").profile;
    pub const social: Profile = @import("social.zig").profile;
    pub const angular: Profile = @import("angular.zig").profile;
    pub const boring: Profile = @import("boring.zig").profile;
    pub const hobby: Profile = @import("hobby.zig").profile;
    pub const fun: Profile = @import("fun.zig").profile;
    pub const maximalist: Profile = @import("maximalist.zig").profile;
    pub const niche: Profile = @import("niche.zig").profile;
    pub const futuristic: Profile = @import("futuristic.zig").profile;
    pub const dystopian: Profile = @import("dystopian.zig").profile;
    pub const alien: Profile = @import("alien.zig").profile;
};

test "every design has a profile" {
    inline for (@typeInfo(@This()).@"struct".decls) |declaration| {
        if (@TypeOf(@field(@This(), declaration.name)) != @import("zui").design.Design) continue;
        _ = @as(Profile, @field(profiles, declaration.name));
    }
}
