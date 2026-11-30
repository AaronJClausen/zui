const std = @import("std");
const zui = @import("zui");
const formatting = @import("formatting.zig");
const locale_data = @import("locale_data.zig");
const template = @import("template.zig");
const problems = @import("problem.zig");
const zon_reader = @import("zon_reader.zig");
const pseudo = @import("pseudo.zig");
const Diagnostics = @import("diagnostics.zig").Diagnostics;

const Problem = problems.Problem;
const Context = problems.Context;
const Placeholder = template.Placeholder;
const Output = formatting.Output;
const Capacities = formatting.Capacities;
const LocaleData = locale_data.LocaleData;
const Category = locale_data.Category;
const Length = locale_data.Length;
const Date = formatting.Date;
const Time = formatting.Time;
const DateTime = formatting.DateTime;

pub const LoadError = error{ Malformed, Mismatch, NoRoom };

/// The names of a locale's months and weekdays, for a date picker.
pub const DateNames = struct {
    /// Stand-alone and wide, as a calendar's title shows them.
    months: [12][]const u8,
    months_abbreviated: [12][]const u8,
    /// From Monday.
    weekdays: [7][]const u8,
    /// Above a calendar's columns.
    weekdays_short: [7][]const u8,
    first_weekday: locale_data.Weekday,
};

const category_count = @typeInfo(Category).@"enum".fields.len;
const other_form = @intFromEnum(Category.other);
const max_keys = std.math.maxInt(u16);
const default_bytes_per_locale = 32 * 1024;
const default_length_factor = 2;

const Chooser = struct {
    rule: enum(u8) { none, cardinal, ordinal } = .none,
    placeholder: u8 = 0,
};

/// A message a count may choose the form of: every form, its `other` where
/// its catalog gives none.
const PluralEntry = struct {
    forms: [category_count][]const u8,
    chooser: Chooser,
};

fn fail(comptime context: Context, comptime problem: Problem) noreturn {
    comptime {
        var buffer: [1024]u8 = undefined;
        var out: Output = .{ .buffer = &buffer };
        problems.describe(&out, context, problem);
        const message = buffer[0..out.len].*;
        @compileError(&message);
    }
}

fn isOneOf(comptime name: []const u8, comptime names: []const []const u8) bool {
    for (names) |candidate| {
        if (std.mem.eql(u8, candidate, name)) return true;
    }
    return false;
}

fn fieldNames(comptime T: type) []const []const u8 {
    const fields = @typeInfo(T).@"struct".fields;
    var names: [fields.len][]const u8 = undefined;
    for (&names, fields) |*name, field| name.* = field.name;
    const final = names;
    return &final;
}

fn joined(comptime names: []const []const u8) []const u8 {
    if (names.len == 0) return "none";
    var text: []const u8 = names[0];
    for (names[1..]) |name| text = text ++ ", " ++ name;
    return text;
}

fn isString(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .pointer => |pointer| switch (pointer.size) {
            .slice => pointer.child == u8,
            .one => switch (@typeInfo(pointer.child)) {
                .array => |array| array.child == u8,
                else => false,
            },
            else => false,
        },
        else => false,
    };
}

/// Tags match without regard to case, and `_` reads as `-`.
fn tagsMatch(declared: []const u8, wanted: []const u8) bool {
    if (declared.len != wanted.len) return false;
    for (declared, wanted) |mine, theirs| {
        const normalized = if (theirs == '_') '-' else std.ascii.toLower(theirs);
        if (std.ascii.toLower(mine) != normalized) return false;
    }
    return true;
}

fn withoutLastSubtag(tag: []const u8) ?[]const u8 {
    const dash = std.mem.lastIndexOfAny(u8, tag, "-_") orelse return null;
    return tag[0..dash];
}

const Settings = struct {
    base: []const u8,
    languages: []const []const u8,
    runtime: []const []const u8,
    pseudo_tags: []const []const u8,
    bytes_per_locale: usize,
    length_factor: usize,
};

fn settingsOf(comptime config: anytype) Settings {
    const Config = @TypeOf(config);
    const fields = [_][]const u8{ "base", "languages", "pseudo", "runtime" };
    for (fieldNames(Config)) |name| {
        if (!isOneOf(name, &fields)) @compileError("zui_locale: the catalog's configuration has no field " ++ name ++ "; it takes base, languages, pseudo and runtime");
    }
    const languages = fieldNames(@TypeOf(config.languages));
    const base = @tagName(config.base);
    if (!isOneOf(base, languages)) @compileError("zui_locale: the base " ++ base ++ " is not one of the languages " ++ joined(languages));
    var settings: Settings = .{ .base = base, .languages = languages, .runtime = &.{}, .pseudo_tags = &.{}, .bytes_per_locale = default_bytes_per_locale, .length_factor = default_length_factor };
    if (@hasField(Config, "runtime")) {
        const Runtime = @TypeOf(config.runtime);
        for (fieldNames(Runtime)) |name| {
            if (!isOneOf(name, &.{ "locales", "bytes_per_locale", "length_factor" })) @compileError("zui_locale: runtime has no field " ++ name ++ "; it takes locales, bytes_per_locale and length_factor");
        }
        if (@hasField(Runtime, "locales")) {
            var runtime: []const []const u8 = &.{};
            for (fieldNames(@TypeOf(config.runtime.locales))) |index| runtime = runtime ++ .{@tagName(@field(config.runtime.locales, index))};
            settings.runtime = runtime;
        }
        if (@hasField(Runtime, "bytes_per_locale")) {
            const bytes = config.runtime.bytes_per_locale;
            if (bytes < 1024 or bytes > 16 * 1024 * 1024) @compileError(std.fmt.comptimePrint("zui_locale: runtime.bytes_per_locale must be from 1024 to 16777216, got {d}", .{bytes}));
            settings.bytes_per_locale = bytes;
        }
        if (@hasField(Runtime, "length_factor")) {
            const factor = config.runtime.length_factor;
            if (factor < 1 or factor > 8) @compileError(std.fmt.comptimePrint("zui_locale: runtime.length_factor must be from 1 to 8, got {d}", .{factor}));
            settings.length_factor = factor;
        }
    }
    if (@hasField(Config, "pseudo") and config.pseudo) {
        settings.pseudo_tags = &.{ pseudo.accented_tag, pseudo.mirrored_tag };
        for (settings.pseudo_tags) |tag| {
            for (settings.languages ++ settings.runtime) |declared| {
                if (tagsMatch(declared, tag)) @compileError("zui_locale: pseudo declares " ++ tag ++ ", which languages or runtime.locales declares too");
            }
        }
    }
    return settings;
}

/// What a pseudo-locale takes from the base: its plurals, numbers and dates,
/// and the reading direction its tag names.
fn pseudoData(comptime base: []const u8, comptime tag: []const u8) LocaleData {
    var data = locale_data.forTag(base);
    data.direction = if (std.mem.eql(u8, tag, pseudo.mirrored_tag)) .right_to_left else .left_to_right;
    return data;
}

/// A catalog's message before its placeholders are checked: its forms'
/// sources, by `Category`, a string's as `other`.
const Forms = struct {
    sources: [category_count]?[]const u8 = @splat(null),
    chooser: ?[]const u8 = null,
    rule: Problem.Rule = .cardinal,
};

fn formsOf(comptime context: Context, comptime value: anytype) Forms {
    const T = @TypeOf(value);
    var forms: Forms = .{};
    if (isString(T)) {
        forms.sources[other_form] = value;
        return forms;
    }
    if (@typeInfo(T) != .@"struct") fail(context, .{ .not_a_message = @typeName(T) });
    var choosers = 0;
    for (fieldNames(T)) |field| {
        const form = @field(value, field);
        if (!isString(@TypeOf(form))) fail(context, .{ .form_not_string = .{ .form = field, .type_name = @typeName(@TypeOf(form)) } });
        if (std.mem.eql(u8, field, "plural") or std.mem.eql(u8, field, "ordinal")) {
            forms.chooser = form;
            forms.rule = if (field[0] == 'p') .cardinal else .ordinal;
            choosers += 1;
        } else if (std.meta.stringToEnum(Category, field)) |category| {
            forms.sources[@intFromEnum(category)] = form;
        } else fail(context, .{ .unknown_form = field });
    }
    if (choosers != 1) fail(context, .not_one_chooser);
    return forms;
}

/// Fails on a form that `data`'s rules choose for an integer and `present`
/// lacks, or one they never choose but `other`, which every rule set has.
fn checkForms(present: [category_count]bool, rule: Problem.Rule, data: *const LocaleData, problem: *Problem) template.Rejected!void {
    const first_samples = if (rule == .cardinal) data.cardinal_first_samples else data.ordinal_first_samples;
    if (!present[other_form]) {
        if (first_samples[other_form]) |sample| return template.reject(problem, .{ .lacks_form = .{ .form = .other, .rule = rule, .sample = sample } });
    }
    for (present, first_samples, 0..) |given, first_sample, index| {
        const form: Category = @enumFromInt(index);
        if (first_sample) |sample| {
            if (!given) return template.reject(problem, .{ .lacks_form = .{ .form = form, .rule = rule, .sample = sample } });
        } else if (given and form != .other) return template.reject(problem, .{ .never_chosen_form = .{ .form = form, .rule = rule } });
    }
}

/// The form a count takes when its category has none of its own: `other`,
/// or, in a language whose rules never choose `other` for an integer, the
/// first given.
fn fallbackForm(forms: [category_count]?[]const u8) []const u8 {
    if (forms[other_form]) |other| return other;
    for (forms) |form| {
        if (form) |text| return text;
    }
    unreachable; // checkForms leaves a form that the rules choose.
}

fn checkFormsOf(comptime context: Context, comptime forms: Forms, comptime data: *const LocaleData) void {
    if (forms.chooser == null) return;
    var present: [category_count]bool = undefined;
    for (&present, forms.sources) |*given, source| given.* = source != null;
    var problem: Problem = undefined;
    checkForms(present, forms.rule, data, &problem) catch fail(context, problem);
}

fn checkUtf8(comptime context: Context, comptime forms: Forms) void {
    for (forms.sources) |source| {
        if (source) |text| if (!std.unicode.utf8ValidateSlice(text)) fail(context, .not_utf8);
    }
}

fn basePlaceholders(comptime context: Context, comptime forms: Forms) []const Placeholder {
    checkUtf8(context, forms);
    var list: template.PlaceholderList = .{};
    var problem: Problem = undefined;
    for (forms.sources) |source| {
        if (source) |text| list.collect(text, &problem) catch fail(context, problem);
    }
    const final = list.items[0..list.len].*;
    return &final;
}

const Encoded = struct { string: []const u8, plural: ?PluralEntry };

fn encodeMessage(comptime context: Context, comptime forms: Forms, comptime expected: []const Placeholder, comptime pluralizable: bool) Encoded {
    checkUtf8(context, forms);
    var seen: template.Seen = .initEmpty();
    var problem: Problem = undefined;
    var encoded: [category_count]?[]const u8 = @splat(null);
    for (forms.sources, &encoded) |source, *form| {
        const text = source orelse continue;
        var buffer: [text.len]u8 = undefined;
        var out: Output = .{ .buffer = &buffer };
        template.encode(text, expected, &seen, &out, &problem) catch fail(context, problem);
        const final = buffer[0..out.len].*;
        form.* = &final;
    }
    template.checkSeen(expected, &seen, &problem) catch fail(context, problem);
    var chooser: Chooser = .{};
    if (forms.chooser) |name| {
        const index = template.indexOf(expected, name) orelse fail(context, .{ .chooser_not_int = name });
        if (expected[index].kind != .int) fail(context, .{ .chooser_not_int = name });
        chooser = .{ .rule = if (forms.rule == .cardinal) .cardinal else .ordinal, .placeholder = index };
    }
    const fallback = fallbackForm(encoded);
    if (!pluralizable) return .{ .string = fallback, .plural = null };
    var entry: PluralEntry = .{ .forms = @splat(fallback), .chooser = chooser };
    for (encoded, &entry.forms) |form, *slot| {
        if (form) |text| slot.* = text;
    }
    return .{ .string = fallback, .plural = entry };
}

/// Whether a catalog between `language` and the base in its chain has
/// `key`, so that `language` may leave it out.
fn anIntermediateHas(comptime settings: Settings, comptime languages: anytype, comptime language: []const u8, comptime key: []const u8) bool {
    var prefix = withoutLastSubtag(language);
    while (prefix) |tag| : (prefix = withoutLastSubtag(tag)) {
        for (settings.languages) |candidate| {
            if (std.mem.eql(u8, candidate, settings.base) or !tagsMatch(candidate, tag)) continue;
            if (@hasField(@TypeOf(@field(languages, candidate)), key)) return true;
        }
    }
    return false;
}

/// How a compile error names what a placeholder takes: briefly, then in full.
fn argumentWords(comptime kind: template.Kind) struct { []const u8, []const u8 } {
    return switch (kind) {
        .text => .{ "a text", "a text, a []const u8" },
        .int => .{ "an int", "an int, an integer that fits in i64" },
        .number => .{ "a number", "a number, an integer or a float" },
        .percent => .{ "a percent", "a percent, an integer or a float" },
        .date => .{ "a date", "a date, a zui_locale.Date" },
        .time => .{ "a time", "a time, a zui_locale.Time" },
        .datetime => .{ "a datetime", "a datetime, a zui_locale.DateTime" },
    };
}

fn accepts(comptime kind: template.Kind, comptime T: type) bool {
    const info = @typeInfo(T);
    return switch (kind) {
        .text => isString(T),
        .int => switch (info) {
            .comptime_int => true,
            .int => |int| int.bits <= if (int.signedness == .signed) 64 else 63,
            else => false,
        },
        .number, .percent => switch (info) {
            .comptime_int, .comptime_float, .float => true,
            .int => |int| int.bits <= 128,
            else => false,
        },
        .date => T == Date,
        .time => T == Time,
        .datetime => T == DateTime,
    };
}

/// The longest prefix of `bytes`, at most `most` long, that ends on a
/// whole codepoint.
fn wholeCodepoints(bytes: []const u8, most: usize) usize {
    if (bytes.len <= most) return bytes.len;
    var end = most;
    while (end > 0 and bytes[end] & 0xC0 == 0x80) end -= 1;
    return end;
}

/// The type of an application's messages, made from its catalogs, each a
/// struct of messages named by its BCP 47 tag:
///
/// ```zig
/// const Messages = zui_locale.Catalog(.{
///     .base = .en,
///     .languages = .{
///         .en = @import("locales/en.zon"),
///         .fr = @import("locales/fr.zon"),
///         .@"fr-CA" = @import("locales/fr-CA.zon"),
///     },
///     .runtime = .{ .locales = .{ .de, .ja }, .bytes_per_locale = 32 * 1024 },
/// });
/// ```
///
/// The base's messages, in their order, are `Key`. Every other catalog
/// has the same keys and placeholders, but for those a catalog between it
/// and the base has; any other difference is a compile error.
///
/// With `.pseudo = true` it also declares `en-XA`, the base accented,
/// lengthened by 40% and bracketed, and `ar-XB`, the same text read right to
/// left, to show where a layout fails before a translation exists.
pub fn Catalog(comptime config: anytype) type {
    @setEvalBranchQuota(10_000_000);
    const settings = settingsOf(config);
    const languages = config.languages;
    const base_catalog = @field(languages, settings.base);
    const key_names = fieldNames(@TypeOf(base_catalog));
    if (key_names.len > max_keys) @compileError(std.fmt.comptimePrint("zui_locale: {s} has {d} messages; a catalog holds at most {d}", .{ settings.base, key_names.len, max_keys }));
    const key_count = key_names.len;

    var runtime_only: []const []const u8 = &.{};
    for (settings.runtime) |tag| {
        if (!isOneOf(tag, settings.languages)) runtime_only = runtime_only ++ .{tag};
    }
    const compiled_tags = settings.languages ++ settings.pseudo_tags;
    const declared = compiled_tags ++ runtime_only;
    const TagIndex = std.math.IntFittingRange(0, declared.len);
    const base_index: TagIndex = for (declared, 0..) |tag, index| {
        if (std.mem.eql(u8, tag, settings.base)) break index;
    } else unreachable;

    var language_of_tag: [declared.len]?usize = @splat(null);
    var slot_of_tag: [declared.len]?usize = @splat(null);
    var tag_of_slot: [settings.runtime.len]TagIndex = undefined;
    for (declared, 0..) |tag, index| {
        for (compiled_tags, 0..) |language, language_index| {
            if (std.mem.eql(u8, language, tag)) language_of_tag[index] = language_index;
        }
        for (settings.runtime, 0..) |runtime, slot| {
            if (std.mem.eql(u8, runtime, tag)) {
                slot_of_tag[index] = slot;
                tag_of_slot[slot] = index;
            }
        }
    }

    var data_of_tag: [declared.len]LocaleData = undefined;
    var capacities_of_tag: [declared.len]Capacities = undefined;
    for (declared, &data_of_tag, &capacities_of_tag) |tag, *data, *capacities| {
        data.* = if (isOneOf(tag, settings.pseudo_tags)) pseudoData(settings.base, tag) else locale_data.forTag(tag);
        capacities.* = .of(data);
    }
    var most_capacities = capacities_of_tag[0];
    for (capacities_of_tag[1..]) |capacities| most_capacities = most_capacities.atLeast(capacities);

    var placeholders_of_key: [key_count][]const Placeholder = undefined;
    var plural_slot_of_key: [key_count]?u16 = @splat(null);
    var plural_count: usize = 0;
    for (key_names, &placeholders_of_key, &plural_slot_of_key) |key, *placeholders, *plural_slot| {
        const context: Context = .{ .language = settings.base, .key = key, .base = settings.base };
        placeholders.* = basePlaceholders(context, formsOf(context, @field(base_catalog, key)));
        for (placeholders.*) |placeholder| {
            if (placeholder.kind == .int) {
                plural_slot.* = plural_count;
                plural_count += 1;
                break;
            }
        }
    }

    const compiled_plural_count = plural_count;
    const CompiledSource = struct {
        strings: [key_count]?[]const u8,
        plurals: [compiled_plural_count]?PluralEntry,
    };
    var compiled: [compiled_tags.len]CompiledSource = undefined;
    var compiled_capacity_of_key: [key_count]usize = @splat(0);
    for (settings.languages, compiled[0..settings.languages.len], 0..) |language, *source, language_index| {
        const catalog = @field(languages, language);
        const Messages = @TypeOf(catalog);
        for (fieldNames(Messages)) |name| {
            if (!isOneOf(name, key_names)) fail(.{ .language = language, .base = settings.base }, .{ .extra_key = name });
        }
        source.strings = @splat(null);
        source.plurals = @splat(null);
        for (key_names, 0..) |key, key_index| {
            const context: Context = .{ .language = language, .key = key, .base = settings.base };
            if (!@hasField(Messages, key)) {
                if (!anIntermediateHas(settings, languages, language, key)) fail(context, .missing_key);
                continue;
            }
            const forms = formsOf(context, @field(catalog, key));
            checkFormsOf(context, forms, &data_of_tag[language_index]);
            const encoded = encodeMessage(context, forms, placeholders_of_key[key_index], plural_slot_of_key[key_index] != null);
            source.strings[key_index] = encoded.string;
            var longest = template.resultCapacity(encoded.string, placeholders_of_key[key_index], &most_capacities);
            if (plural_slot_of_key[key_index]) |slot| {
                source.plurals[slot] = encoded.plural;
                for (encoded.plural.?.forms) |form| longest = @max(longest, template.resultCapacity(form, placeholders_of_key[key_index], &most_capacities));
            }
            compiled_capacity_of_key[key_index] = @max(compiled_capacity_of_key[key_index], longest);
        }
    }
    const base_source = compiled[language_of_tag[base_index].?];
    for (compiled[settings.languages.len..]) |*source| {
        source.strings = @splat(null);
        source.plurals = @splat(null);
        for (0..key_count) |key_index| {
            const placeholders = placeholders_of_key[key_index];
            const string = pseudo.message(base_source.strings[key_index].?);
            source.strings[key_index] = string;
            var longest = template.resultCapacity(string, placeholders, &most_capacities);
            if (plural_slot_of_key[key_index]) |slot| {
                var entry = base_source.plurals[slot].?;
                for (&entry.forms) |*form| {
                    form.* = pseudo.message(form.*);
                    longest = @max(longest, template.resultCapacity(form.*, placeholders, &most_capacities));
                }
                source.plurals[slot] = entry;
            }
            compiled_capacity_of_key[key_index] = @max(compiled_capacity_of_key[key_index], longest);
        }
    }

    const KeyInfo = struct {
        placeholders: []const Placeholder,
        plural_slot: ?u16,
        compiled_capacity: usize,
        capacity: usize,
        result_offset: usize,
    };
    var key_infos: [key_count]KeyInfo = undefined;
    var result_bytes: usize = 0;
    for (&key_infos, placeholders_of_key, plural_slot_of_key, compiled_capacity_of_key) |*info, placeholders, plural_slot, compiled_capacity| {
        const capacity = compiled_capacity * if (settings.runtime.len > 0) settings.length_factor else 1;
        info.* = .{ .placeholders = placeholders, .plural_slot = plural_slot, .compiled_capacity = compiled_capacity, .capacity = capacity, .result_offset = result_bytes };
        if (placeholders.len > 0) result_bytes += capacity;
    }

    var longest_number: usize = 0;
    var longest_date: usize = 0;
    for (capacities_of_tag) |capacities| {
        longest_number = @max(longest_number, capacities.number[formatting.max_fraction_digits], capacities.percent[formatting.max_fraction_digits]);
        for (0..2) |length| longest_date = @max(longest_date, capacities.date[length], capacities.time[length], capacities.date_time[length]);
    }

    const final_declared = declared[0..declared.len].*;
    const final_language_of_tag = language_of_tag;
    const final_slot_of_tag = slot_of_tag;
    const final_tag_of_slot = tag_of_slot;
    const final_data_of_tag = data_of_tag;
    const final_capacities_of_tag = capacities_of_tag;
    const final_compiled = compiled;
    const final_key_infos = key_infos;
    const final_key_names = key_names[0..key_count].*;
    const key_values: [key_count]u16 = std.simd.iota(u16, key_count);
    const final_result_bytes = result_bytes;
    const final_plural_count = plural_count;
    const final_number_capacity = longest_number;
    const final_date_capacity = longest_date;

    return struct {
        const Self = @This();

        /// The base's messages, in their order.
        pub const Key = @Enum(u16, .exhaustive, &final_key_names, &key_values);
        /// The longest result of `number` and `percent` in any declared locale.
        pub const number_capacity = final_number_capacity;
        /// The longest result of `date`, `time` and `dateTime` in any declared locale.
        pub const date_capacity = final_date_capacity;

        const runtime_count = settings.runtime.len;
        const tag_names = final_declared;
        const base_name = settings.base;
        const length_factor = settings.length_factor;

        /// The room of one catalog loaded at run time.
        const Loaded = struct {
            room: []u8,
            strings: []?[]const u8,
            plurals: []?PluralEntry,
            present: bool = false,

            const empty: Loaded = .{ .room = &.{}, .strings = &.{}, .plurals = &.{} };

            fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Loaded {
                const room = try gpa.alloc(u8, settings.bytes_per_locale);
                errdefer gpa.free(room);
                const strings = try gpa.alloc(?[]const u8, key_count);
                errdefer gpa.free(strings);
                const plurals = try gpa.alloc(?PluralEntry, final_plural_count);
                return .{ .room = room, .strings = strings, .plurals = plurals };
            }

            fn deinit(self: *Loaded, gpa: std.mem.Allocator) void {
                gpa.free(self.room);
                gpa.free(self.strings);
                gpa.free(self.plurals);
            }
        };

        strings: *[key_count][]const u8,
        plurals: *[final_plural_count]PluralEntry,
        results: []u8,
        diagnostics_state: *Diagnostics,
        loaded: []Loaded,
        spare: Loaded,
        chain: [tag_names.len]TagIndex = undefined,
        chain_len: usize = 0,
        shown: TagIndex = base_index,
        data: *const LocaleData = &final_data_of_tag[base_index],
        followed: zui.Locale = .default,

        /// Allocates, once, a result buffer for each key with placeholders,
        /// the room of the run-time catalogs and the table the chain
        /// resolves into, and selects the base. Nothing is allocated after it.
        pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Self {
            const strings = try gpa.create([key_count][]const u8);
            errdefer gpa.destroy(strings);
            const plurals = try gpa.create([final_plural_count]PluralEntry);
            errdefer gpa.destroy(plurals);
            const results = try gpa.alloc(u8, final_result_bytes);
            errdefer gpa.free(results);
            const diagnostics_state = try gpa.create(Diagnostics);
            errdefer gpa.destroy(diagnostics_state);
            diagnostics_state.* = .{};
            const loaded = try gpa.alloc(Loaded, runtime_count);
            errdefer gpa.free(loaded);
            var made: usize = 0;
            errdefer for (loaded[0..made]) |*catalog| catalog.deinit(gpa);
            for (loaded) |*catalog| {
                catalog.* = try .init(gpa);
                made += 1;
            }
            const spare: Loaded = if (runtime_count > 0) try .init(gpa) else .empty;
            var self: Self = .{
                .strings = strings,
                .plurals = plurals,
                .results = results,
                .diagnostics_state = diagnostics_state,
                .loaded = loaded,
                .spare = spare,
            };
            self.select("");
            return self;
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            for (self.loaded) |*catalog| catalog.deinit(gpa);
            gpa.free(self.loaded);
            if (runtime_count > 0) self.spare.deinit(gpa);
            gpa.destroy(self.diagnostics_state);
            gpa.free(self.results);
            gpa.destroy(self.plurals);
            gpa.destroy(self.strings);
            self.* = undefined;
        }

        /// The longest result `key` has in any declared language.
        pub fn capacity(comptime key: Key) usize {
            return final_key_infos[@intFromEnum(key)].capacity;
        }

        fn checkArguments(comptime key: Key, comptime Arguments: type) void {
            const info = final_key_infos[@intFromEnum(key)];
            const name = @tagName(key);
            if (@typeInfo(Arguments) != .@"struct") @compileError("zui_locale: " ++ name ++ " takes its arguments as a struct, got " ++ @typeName(Arguments));
            var placeholder_names: []const []const u8 = &.{};
            for (info.placeholders) |placeholder| placeholder_names = placeholder_names ++ .{placeholder.name};
            for (fieldNames(Arguments)) |field| {
                if (!isOneOf(field, placeholder_names)) @compileError("zui_locale: " ++ name ++ " has no placeholder " ++ field ++ "; it has " ++ joined(placeholder_names));
            }
            for (info.placeholders) |placeholder| {
                const described = argumentWords(placeholder.kind);
                if (!@hasField(Arguments, placeholder.name)) @compileError("zui_locale: " ++ name ++ " needs the argument " ++ placeholder.name ++ ", " ++ described[0]);
                const Argument = @FieldType(Arguments, placeholder.name);
                if (!accepts(placeholder.kind, Argument)) @compileError("zui_locale: " ++ name ++ " takes " ++ placeholder.name ++ " as " ++ described[1] ++ ", got " ++ @typeName(Argument));
            }
        }

        /// `key`'s message in the selected locale. One without placeholders
        /// is its catalog's bytes; one with them is written into the key's
        /// own buffer, valid until the next `text` of the same key, the next
        /// `load` of the catalog it came from, or `deinit`.
        ///
        /// ```zig
        /// ui.text(messages.text(.unread_messages, .{ .count = inbox.unread }), body_style);
        /// ```
        pub fn text(self: *Self, comptime key: Key, arguments: anytype) []const u8 {
            comptime checkArguments(key, @TypeOf(arguments));
            const info = comptime final_key_infos[@intFromEnum(key)];
            if (info.placeholders.len == 0) return self.strings[@intFromEnum(key)];
            return self.render(key, arguments, self.results[info.result_offset..][0..info.capacity]);
        }

        /// As `text`, into the caller's buffer, for two results of one key
        /// held at once.
        pub fn format(self: *const Self, comptime key: Key, arguments: anytype, buffer: *[capacity(key)]u8) []const u8 {
            comptime checkArguments(key, @TypeOf(arguments));
            if (comptime final_key_infos[@intFromEnum(key)].placeholders.len == 0) return self.strings[@intFromEnum(key)];
            return self.render(key, arguments, buffer);
        }

        fn render(self: *const Self, comptime key: Key, arguments: anytype, buffer: []u8) []const u8 {
            const info = comptime final_key_infos[@intFromEnum(key)];
            const message = if (info.plural_slot) |slot| message: {
                const entry = &self.plurals[slot];
                break :message entry.forms[@intFromEnum(self.categoryOf(entry.chooser, info.placeholders, arguments))];
            } else self.strings[@intFromEnum(key)];
            var out: Output = .{ .buffer = buffer };
            var index: usize = 0;
            while (std.mem.indexOfScalarPos(u8, message, index, template.marker)) |at| {
                out.write(message[index..at]);
                const placeholder_index = message[at + 1];
                const option = message[at + 2];
                inline for (info.placeholders, 0..) |placeholder, candidate| {
                    if (placeholder_index == candidate) self.writeArgument(&out, placeholder, @field(arguments, placeholder.name), option);
                }
                index = at + template.encoded_placeholder_bytes;
            }
            out.write(message[index..]);
            return out.written();
        }

        fn categoryOf(self: *const Self, chooser: Chooser, comptime placeholders: []const Placeholder, arguments: anytype) Category {
            if (chooser.rule == .none) return .other;
            var count: i64 = 0;
            inline for (placeholders, 0..) |placeholder, index| {
                if (placeholder.kind == .int and chooser.placeholder == index) count = @field(arguments, placeholder.name);
            }
            return if (chooser.rule == .cardinal) self.data.cardinal(@abs(count)) else self.data.ordinal(@abs(count));
        }

        fn writeArgument(self: *const Self, out: *Output, comptime placeholder: Placeholder, value: anytype, option: u8) void {
            const data = self.data;
            const length: usize = option & 1;
            switch (placeholder.kind) {
                .text => {
                    const bytes: []const u8 = value;
                    if (bytes.len > placeholder.option) self.diagnostics_state.cut_arguments +|= 1;
                    out.write(bytes[0..wholeCodepoints(bytes, placeholder.option)]);
                },
                .int => formatting.writeInt(out, data, value),
                .number, .percent => {
                    const fraction_digits: u3 = @intCast(@min(option, formatting.max_fraction_digits));
                    const written = formatting.decimalOf(value, fraction_digits, placeholder.kind == .percent);
                    if (written.out_of_range) self.diagnostics_state.out_of_range +|= 1;
                    if (placeholder.kind == .number) formatting.writeNumber(out, data, written.decimal, fraction_digits) else formatting.writePercent(out, data, written.decimal, fraction_digits);
                },
                .date => formatting.writeDatePattern(out, data, data.date_patterns[length], self.inRange(value), null),
                .time => formatting.writeDatePattern(out, data, data.time_patterns[length], null, self.inRangeTime(value)),
                .datetime => formatting.writeDateTimePattern(out, data, data.date_time_patterns[length], data.date_patterns[length], data.time_patterns[length], .{
                    .date = self.inRange(value.date),
                    .time = self.inRangeTime(value.time),
                }),
            }
        }

        fn inRange(self: *const Self, day: Date) Date {
            const clamped = formatting.clampDate(day);
            if (clamped.out_of_range) self.diagnostics_state.out_of_range +|= 1;
            return clamped.date;
        }

        fn inRangeTime(self: *const Self, clock: Time) Time {
            const clamped = formatting.clampTime(clock);
            if (clamped.out_of_range) self.diagnostics_state.out_of_range +|= 1;
            return clamped.time;
        }

        /// Selects `environment.locale` when it differs from the one it
        /// followed last; a host that reports none leaves the base.
        ///
        /// ```zig
        /// messages.follow(ui.environment());
        /// ui.open(.{ .layout = .{ .mirrored = messages.mirrored() } });
        /// ```
        pub fn follow(self: *Self, environment: *const zui.Environment) void {
            const locale = environment.locale;
            if (locale.len == self.followed.len and std.mem.eql(u8, &locale.bytes, &self.followed.bytes)) return;
            self.followed = locale;
            self.select(locale.tag());
        }

        /// Selects a tag known only at run time, falling back along its
        /// chain: `fr-CA`, `fr`, then the base.
        pub fn select(self: *Self, tag: []const u8) void {
            self.chain_len = 0;
            var candidate: ?[]const u8 = tag;
            while (candidate) |prefix| : (candidate = withoutLastSubtag(prefix)) {
                for (tag_names, 0..) |name, index| {
                    if (index != base_index and tagsMatch(name, prefix)) self.addToChain(@intCast(index));
                }
            }
            self.addToChain(base_index);
            self.data = &final_data_of_tag[self.chain[0]];
            self.resolve();
            self.diagnostics_state.unmatched_locale = tag.len > 0 and !tagsMatch(tag_names[self.shown], tag);
        }

        fn addToChain(self: *Self, tag: TagIndex) void {
            if (std.mem.indexOfScalar(TagIndex, self.chain[0..self.chain_len], tag) != null) return;
            self.chain[self.chain_len] = tag;
            self.chain_len += 1;
        }

        fn hasCatalog(self: *const Self, tag: TagIndex) bool {
            if (final_language_of_tag[tag] != null) return true;
            const slot = final_slot_of_tag[tag] orelse return false;
            return self.loaded[slot].present;
        }

        /// Writes each key's message from the most specific catalog of the
        /// chain that has it.
        fn resolve(self: *Self) void {
            self.shown = for (self.chain[0..self.chain_len]) |tag| {
                if (self.hasCatalog(tag)) break tag;
            } else base_index;
            var fallbacks: u32 = 0;
            for (0..key_count) |key| {
                const plural_slot = if (final_plural_count == 0) null else final_key_infos[key].plural_slot;
                var lacked_by_a_loaded_catalog = false;
                for (self.chain[0..self.chain_len]) |tag| {
                    if (final_slot_of_tag[tag]) |slot| {
                        const catalog = &self.loaded[slot];
                        if (catalog.present) {
                            if (catalog.strings[key]) |string| {
                                self.strings[key] = string;
                                if (plural_slot) |plural| self.plurals[plural] = catalog.plurals[plural].?;
                                break;
                            }
                            lacked_by_a_loaded_catalog = true;
                        }
                    }
                    if (final_language_of_tag[tag]) |language| {
                        if (final_compiled[language].strings[key]) |string| {
                            self.strings[key] = string;
                            if (plural_slot) |plural| self.plurals[plural] = final_compiled[language].plurals[plural].?;
                            break;
                        }
                    }
                }
                if (lacked_by_a_loaded_catalog) fallbacks += 1;
            }
            self.diagnostics_state.fallbacks = fallbacks;
        }

        fn checkDeclared(comptime action: []const u8, comptime tag: []const u8, comptime among: []const []const u8, comptime among_name: []const u8) void {
            if (!isOneOf(tag, among)) @compileError("zui_locale: " ++ action ++ " names " ++ tag ++ ", which " ++ among_name ++ " does not declare; it declares " ++ joined(among));
        }

        /// Selects a tag the catalog declares: `messages.choose(.@"fr-CA")`.
        pub fn choose(self: *Self, comptime tag: @TypeOf(.enum_literal)) void {
            comptime checkDeclared("choose", @tagName(tag), &tag_names, "the catalog");
            self.select(@tagName(tag));
        }

        /// The tag of the most specific catalog in effect.
        pub fn selected(self: *const Self) []const u8 {
            return tag_names[self.shown];
        }

        /// The reading direction of the language shown.
        pub fn direction(self: *const Self) zui.ReadingDirection {
            return final_data_of_tag[self.shown].direction;
        }

        /// The root's `mirrored`, from the language shown: `.yes` or `.no`.
        pub fn mirrored(self: *const Self) zui.Mirrored {
            return if (self.direction() == .right_to_left) .yes else .no;
        }

        pub fn diagnostics(self: *const Self) *const Diagnostics {
            return self.diagnostics_state;
        }

        /// Loads a catalog for one of `runtime.locales`, between frames,
        /// from bytes in the same ZON as a compiled catalog. One that fails
        /// the compile-time check is refused whole and the one it would have
        /// replaced kept; a key it lacks, or whose message is too long, falls
        /// back along the chain alone. Both are reported in `diagnostics`.
        pub fn load(self: *Self, comptime tag: @TypeOf(.enum_literal), bytes: []const u8) LoadError!void {
            comptime checkDeclared("load", @tagName(tag), settings.runtime, "runtime.locales");
            const slot = comptime for (settings.runtime, 0..) |runtime, index| {
                if (std.mem.eql(u8, runtime, @tagName(tag))) break index;
            } else unreachable;
            return self.loadSlot(slot, bytes);
        }

        const Parsed = struct {
            too_long: u32 = 0,
            first_too_long: ?struct { key: usize, problem: Problem } = null,
        };

        fn loadSlot(self: *Self, slot: usize, bytes: []const u8) LoadError!void {
            const tag = final_tag_of_slot[slot];
            var problem: Problem = undefined;
            var key: ?usize = null;
            const parsed = parseInto(&self.spare, &final_data_of_tag[tag], &final_capacities_of_tag[tag], bytes, &problem, &key) catch {
                self.diagnostics_state.refused_catalogs +|= 1;
                self.recordRefusal(tag, key, problem);
                return problem.loadError();
            };
            std.mem.swap(Loaded, &self.loaded[slot], &self.spare);
            self.loaded[slot].present = true;
            if (parsed.first_too_long) |too_long| {
                self.diagnostics_state.messages_too_long +|= parsed.too_long;
                self.recordRefusal(tag, too_long.key, too_long.problem);
            }
            if (std.mem.indexOfScalar(TagIndex, self.chain[0..self.chain_len], tag) != null) self.resolve();
        }

        fn recordRefusal(self: *Self, tag: TagIndex, key: ?usize, problem: Problem) void {
            if (self.diagnostics_state.first_refusal != null) return;
            var buffer: [512]u8 = undefined;
            var out: Output = .{ .buffer = &buffer };
            problems.describe(&out, .{ .language = tag_names[tag], .key = if (key) |index| final_key_names[index] else "", .base = base_name }, problem);
            var refusal: Diagnostics.Refusal = .{ .tag = zui.Locale.parse(tag_names[tag]) catch .default, .reason = undefined, .reason_len = 0 };
            const reason = out.written()[0..wholeCodepoints(out.written(), refusal.reason.len)];
            @memcpy(refusal.reason[0..reason.len], reason);
            refusal.reason_len = @intCast(reason.len);
            self.diagnostics_state.first_refusal = refusal;
        }

        fn keyIndex(name: []const u8) ?usize {
            const key = std.meta.stringToEnum(Key, name) orelse return null;
            return @intFromEnum(key);
        }

        fn malformedAt(problem: *Problem, reader: *const zon_reader.Reader) template.Rejected {
            return template.reject(problem, .{ .malformed_catalog = reader.index });
        }

        /// Checks `bytes` whole and writes them into `into`, which no
        /// selected chain reads.
        fn parseInto(into: *Loaded, data: *const LocaleData, capacities: *const Capacities, bytes: []const u8, problem: *Problem, key: *?usize) template.Rejected!Parsed {
            if (bytes.len > into.room.len) return template.reject(problem, .{ .catalog_too_large = .{ .bytes = bytes.len, .room = into.room.len } });
            if (!std.unicode.utf8ValidateSlice(bytes)) return template.reject(problem, .catalog_not_utf8);
            @memset(into.strings, null);
            @memset(into.plurals, null);
            var reader: zon_reader.Reader = .{ .bytes = bytes };
            reader.beginStruct() catch return malformedAt(problem, &reader);
            var cursor: usize = 0;
            var seen_keys: std.StaticBitSet(key_count) = .initEmpty();
            var parsed: Parsed = .{};
            var first = true;
            while (reader.nextField(first) catch return malformedAt(problem, &reader)) |name| : (first = false) {
                const index = keyIndex(name) orelse return template.reject(problem, .{ .extra_key = name });
                if (seen_keys.isSet(index)) return malformedAt(problem, &reader);
                seen_keys.set(index);
                key.* = index;
                const message = try parseMessage(&reader, index, into.room, &cursor, data, capacities, problem);
                const info = final_key_infos[index];
                const bound = length_factor * info.compiled_capacity;
                if (message.longest > bound) {
                    parsed.too_long += 1;
                    if (parsed.first_too_long == null) parsed.first_too_long = .{ .key = index, .problem = .{ .message_too_long = .{ .longest = message.longest, .factor = length_factor, .compiled = info.compiled_capacity } } };
                    continue;
                }
                into.strings[index] = message.string;
                if (info.plural_slot) |slot| into.plurals[slot] = message.plural;
            }
            key.* = null;
            if (!reader.atEnd()) return malformedAt(problem, &reader);
            return parsed;
        }

        const ParsedMessage = struct { string: []const u8, plural: ?PluralEntry, longest: usize };

        fn parseMessage(reader: *zon_reader.Reader, key: usize, room: []u8, cursor: *usize, data: *const LocaleData, capacities: *const Capacities, problem: *Problem) template.Rejected!ParsedMessage {
            const info = final_key_infos[key];
            const expected = info.placeholders;
            var seen: template.Seen = .initEmpty();
            if (reader.startsString()) {
                const form = try encodeForm(reader, expected, &seen, room, cursor, problem);
                try template.checkSeen(expected, &seen, problem);
                return .{
                    .string = form,
                    .plural = if (info.plural_slot != null) .{ .forms = @splat(form), .chooser = .{} } else null,
                    .longest = template.resultCapacity(form, expected, capacities),
                };
            }
            if (!reader.startsStruct()) return malformedAt(problem, reader);
            reader.beginStruct() catch unreachable;
            var forms: [category_count]?[]const u8 = @splat(null);
            var chooser_name: []const u8 = "";
            var rule: Problem.Rule = .cardinal;
            var choosers: usize = 0;
            var first = true;
            while (reader.nextField(first) catch return malformedAt(problem, reader)) |field| : (first = false) {
                if (!reader.startsString()) return malformedAt(problem, reader);
                if (std.mem.eql(u8, field, "plural") or std.mem.eql(u8, field, "ordinal")) {
                    const start = cursor.*;
                    const len = reader.string(room[start..]) catch return malformedAt(problem, reader);
                    cursor.* += len;
                    chooser_name = room[start..][0..len];
                    rule = if (field[0] == 'p') .cardinal else .ordinal;
                    choosers += 1;
                } else if (std.meta.stringToEnum(Category, field)) |category| {
                    if (forms[@intFromEnum(category)] != null) return malformedAt(problem, reader);
                    forms[@intFromEnum(category)] = try encodeForm(reader, expected, &seen, room, cursor, problem);
                } else return template.reject(problem, .{ .unknown_form = field });
            }
            if (choosers != 1) return template.reject(problem, .not_one_chooser);
            try template.checkSeen(expected, &seen, problem);
            const chooser = template.indexOf(expected, chooser_name) orelse return template.reject(problem, .{ .chooser_not_int = chooser_name });
            if (expected[chooser].kind != .int) return template.reject(problem, .{ .chooser_not_int = chooser_name });
            var present: [category_count]bool = undefined;
            for (&present, forms) |*given, form| given.* = form != null;
            try checkForms(present, rule, data, problem);
            const fallback = fallbackForm(forms);
            var entry: PluralEntry = .{ .forms = @splat(fallback), .chooser = .{ .rule = if (rule == .cardinal) .cardinal else .ordinal, .placeholder = @intCast(chooser) } };
            var longest: usize = 0;
            for (forms, &entry.forms) |form, *slot| {
                const text_of_form = form orelse continue;
                slot.* = text_of_form;
                longest = @max(longest, template.resultCapacity(text_of_form, expected, capacities));
            }
            return .{ .string = fallback, .plural = entry, .longest = longest };
        }

        /// Decodes a string into `room` at `cursor` and encodes it where it
        /// lies, which never writes past what it reads.
        fn encodeForm(reader: *zon_reader.Reader, expected: []const Placeholder, seen: *template.Seen, room: []u8, cursor: *usize, problem: *Problem) template.Rejected![]const u8 {
            const start = cursor.*;
            const len = reader.string(room[start..]) catch return malformedAt(problem, reader);
            const source = room[start..][0..len];
            if (!std.unicode.utf8ValidateSlice(source)) return template.reject(problem, .not_utf8);
            var out: Output = .{ .buffer = room[start..] };
            try template.encode(source, expected, seen, &out, problem);
            cursor.* = start + out.len;
            return room[start..cursor.*];
        }

        /// The plural category the selected locale's rules give `count`.
        pub fn cardinal(self: *const Self, count: i64) Category {
            return self.data.cardinal(@abs(count));
        }

        pub fn ordinal(self: *const Self, place: i64) Category {
            return self.data.ordinal(@abs(place));
        }

        /// `value`, an integer or a float, in the selected locale's digits
        /// and symbols, rounded half to even: for text outside a message,
        /// such as a table's cells.
        pub fn number(self: *const Self, value: anytype, comptime fraction_digits: u3, buffer: *[number_capacity]u8) []const u8 {
            return self.writeDecimal(value, fraction_digits, false, buffer);
        }

        /// `value` as a percentage, 1 meaning 100%.
        pub fn percent(self: *const Self, value: anytype, comptime fraction_digits: u3, buffer: *[number_capacity]u8) []const u8 {
            return self.writeDecimal(value, fraction_digits, true, buffer);
        }

        fn writeDecimal(self: *const Self, value: anytype, comptime fraction_digits: u3, per_hundred: bool, buffer: *[number_capacity]u8) []const u8 {
            if (fraction_digits > formatting.max_fraction_digits) @compileError("zui_locale: a number takes 0 to 6 fraction digits");
            const written = formatting.decimalOf(value, fraction_digits, per_hundred);
            if (written.out_of_range) self.diagnostics_state.out_of_range +|= 1;
            var out: Output = .{ .buffer = buffer };
            if (per_hundred) formatting.writePercent(&out, self.data, written.decimal, fraction_digits) else formatting.writeNumber(&out, self.data, written.decimal, fraction_digits);
            return out.written();
        }

        pub fn date(self: *const Self, value: Date, comptime length: Length, buffer: *[date_capacity]u8) []const u8 {
            var out: Output = .{ .buffer = buffer };
            formatting.writeDatePattern(&out, self.data, self.data.date_patterns[@intFromEnum(length)], self.inRange(value), null);
            return out.written();
        }

        pub fn time(self: *const Self, value: Time, comptime length: Length, buffer: *[date_capacity]u8) []const u8 {
            var out: Output = .{ .buffer = buffer };
            formatting.writeDatePattern(&out, self.data, self.data.time_patterns[@intFromEnum(length)], null, self.inRangeTime(value));
            return out.written();
        }

        pub fn dateTime(self: *const Self, value: DateTime, comptime length: Length, buffer: *[date_capacity]u8) []const u8 {
            const data = self.data;
            const index = @intFromEnum(length);
            var out: Output = .{ .buffer = buffer };
            formatting.writeDateTimePattern(&out, data, data.date_time_patterns[index], data.date_patterns[index], data.time_patterns[index], .{ .date = self.inRange(value.date), .time = self.inRangeTime(value.time) });
            return out.written();
        }

        /// The selected locale's month and weekday names, which outlive any
        /// change of locale.
        pub fn dateNames(self: *const Self) DateNames {
            return .{
                .months = self.data.months_wide,
                .months_abbreviated = self.data.months_abbreviated,
                .weekdays = self.data.weekdays_wide,
                .weekdays_short = self.data.weekdays_short,
                .first_weekday = self.data.first_weekday,
            };
        }
    };
}
