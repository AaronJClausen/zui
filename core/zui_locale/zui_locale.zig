//! Localization on the public API: an application's messages in catalogs,
//! one per language, checked at comptime; their plurals, numbers and dates
//! as CLDR writes them, from the tables `zig build cldr` generates into
//! `cldr/`, of which only the declared locales' are analyzed; a fallback
//! chain from the most specific locale to the base language; and catalogs
//! loaded at run time into memory made at `init`.
//!
//! ```zig
//! const Messages = zui_locale.Catalog(.{
//!     .base = .en,
//!     .languages = .{
//!         .en = @import("locales/en.zon"),
//!         .fr = @import("locales/fr.zon"),
//!         .@"fr-CA" = @import("locales/fr-CA.zon"),
//!     },
//! });
//!
//! var messages = try Messages.init(gpa);
//! defer messages.deinit(gpa);
//!
//! messages.follow(ui.environment());
//! ui.open(.{ .layout = .{ .mirrored = messages.mirrored() } });
//! ui.text(messages.text(.window_title, .{}), title_style);
//! ui.text(messages.text(.unread_messages, .{ .count = inbox.unread }), body_style);
//!
//! var share: [Messages.number_capacity]u8 = undefined;
//! ui.text(messages.percent(storage.used, 1, &share), caption_style);
//! ```

const catalog = @import("catalog.zig");
const diagnostics = @import("diagnostics.zig");
const formatting = @import("formatting.zig");
const locale_data = @import("locale_data.zig");

pub const Catalog = catalog.Catalog;
pub const LoadError = catalog.LoadError;
pub const DateNames = catalog.DateNames;
pub const Diagnostics = diagnostics.Diagnostics;

pub const Date = formatting.Date;
pub const Time = formatting.Time;
pub const DateTime = formatting.DateTime;

pub const Category = locale_data.Category;
pub const Weekday = locale_data.Weekday;
pub const Length = locale_data.Length;
pub const LocaleData = locale_data.LocaleData;

test {
    _ = @import("tests.zig");
}
