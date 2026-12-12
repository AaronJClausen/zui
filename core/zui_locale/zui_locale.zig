//! Localized messages, plurals, numbers and dates, from catalogs checked at
//! comptime and CLDR tables.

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
