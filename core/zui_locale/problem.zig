const formatting = @import("formatting.zig");
const Category = @import("locale_data.zig").Category;
const Kind = @import("template.zig").Kind;
const Output = formatting.Output;

/// Why a catalog cannot be used: a compile error for a catalog compiled
/// in, a refusal for one loaded at run time, in the same words.
pub const Problem = union(enum) {
    missing_key,
    extra_key: []const u8,
    not_utf8,
    malformed_placeholder: []const u8,
    unclosed_brace: usize,
    unopened_brace: usize,
    option_out_of_range: struct { written: []const u8, kind: Kind },
    too_many_placeholders,
    extra_placeholder: []const u8,
    lacking_placeholder: []const u8,
    placeholder_differs: struct { written: []const u8, expected: []const u8 },
    chooser_not_int: []const u8,
    lacks_form: struct { form: Category, rule: Rule, sample: u32 },
    never_chosen_form: struct { form: Category, rule: Rule },
    unknown_form: []const u8,
    not_one_chooser,
    form_not_string: struct { form: []const u8, type_name: []const u8 },
    not_a_message: []const u8,
    catalog_not_utf8,
    malformed_catalog: usize,
    catalog_too_large: struct { bytes: usize, room: usize },
    message_too_long: struct { longest: usize, factor: usize, compiled: usize },

    pub const Rule = enum { cardinal, ordinal };

    pub fn loadError(self: Problem) error{ Malformed, Mismatch, NoRoom } {
        return switch (self) {
            .catalog_not_utf8, .malformed_catalog, .not_utf8 => error.Malformed,
            .catalog_too_large => error.NoRoom,
            else => error.Mismatch,
        };
    }
};

/// Where a problem is: `language`'s message `key`, checked against `base`'s.
pub const Context = struct {
    language: []const u8,
    key: []const u8 = "",
    base: []const u8,
};

fn optionRange(kind: Kind) []const u8 {
    return switch (kind) {
        .text => "a text takes 1 to 4096 bytes",
        .int => "an int takes no option",
        .number => "a number takes 0 to 6 fraction digits",
        .percent => "a percent takes 0 to 6 fraction digits",
        .date => "a date takes short or medium",
        .time => "a time takes short or medium",
        .datetime => "a datetime takes short or medium",
    };
}

pub fn describe(out: *Output, context: Context, problem: Problem) void {
    out.write("zui_locale: ");
    out.write(context.language);
    switch (problem) {
        .missing_key => {
            out.write(" has no message ");
            out.write(context.key);
            out.write(", which ");
            out.write(context.base);
            out.write(" has");
            return;
        },
        .extra_key => |key| {
            out.write(" has a message ");
            out.write(key);
            out.write(", which ");
            out.write(context.base);
            out.write(" does not");
            return;
        },
        .catalog_not_utf8 => return out.write("'s catalog is not UTF-8"),
        .malformed_catalog => |byte| {
            out.write("'s catalog cannot be read at byte ");
            return out.writeDecimal(byte);
        },
        .catalog_too_large => |size| {
            out.write("'s catalog is ");
            out.writeDecimal(size.bytes);
            out.write(" bytes, more than runtime.bytes_per_locale, ");
            return out.writeDecimal(size.room);
        },
        else => {},
    }
    out.write("'s ");
    out.write(context.key);
    switch (problem) {
        .missing_key, .extra_key, .catalog_not_utf8, .malformed_catalog, .catalog_too_large => unreachable,
        .not_utf8 => out.write(" is not UTF-8"),
        .malformed_placeholder => |written| {
            out.write(" has a malformed placeholder ");
            out.write(written);
            out.write("; a type is text, int, number, percent, date, time or datetime");
        },
        .unclosed_brace => |byte| {
            out.write(" has a { with no } at byte ");
            out.writeDecimal(byte);
            out.write("; write {{ for a brace");
        },
        .unopened_brace => |byte| {
            out.write(" has a } with no { at byte ");
            out.writeDecimal(byte);
            out.write("; write }} for a brace");
        },
        .option_out_of_range => |found| {
            out.write(" has ");
            out.write(found.written);
            out.write("; ");
            out.write(optionRange(found.kind));
        },
        .too_many_placeholders => out.write(" has more than 255 placeholders"),
        .extra_placeholder => |written| {
            out.write(" has the placeholder ");
            out.write(written);
            out.write(", which ");
            out.write(context.base);
            out.write("'s does not");
        },
        .lacking_placeholder => |written| {
            out.write(" lacks the placeholder ");
            out.write(written);
            out.write(", which ");
            out.write(context.base);
            out.write("'s has");
        },
        .placeholder_differs => |found| {
            out.write(" has ");
            out.write(found.written);
            out.write(", where ");
            out.write(context.base);
            out.write("'s has ");
            out.write(found.expected);
        },
        .chooser_not_int => |chooser| {
            out.write(" chooses its form by ");
            out.write(chooser);
            out.write(", which is not one of its int placeholders");
        },
        .lacks_form => |lack| {
            out.write(" lacks the form ");
            out.write(@tagName(lack.form));
            out.write(", which ");
            out.write(context.language);
            out.write("'s ");
            out.write(@tagName(lack.rule));
            out.write(" rules choose for ");
            out.writeDecimal(lack.sample);
        },
        .never_chosen_form => |extra| {
            out.write(" has the form ");
            out.write(@tagName(extra.form));
            out.write(", which ");
            out.write(context.language);
            out.write("'s ");
            out.write(@tagName(extra.rule));
            out.write(" rules never choose");
        },
        .unknown_form => |field| {
            out.write(" has the field ");
            out.write(field);
            out.write("; a plural message has plural or ordinal, and the forms zero, one, two, few, many and other");
        },
        .not_one_chooser => out.write(" must name one chooser, by plural or ordinal"),
        .form_not_string => |form| {
            out.write(" has the form ");
            out.write(form.form);
            out.write(", which must be a string, got ");
            out.write(form.type_name);
        },
        .not_a_message => |type_name| {
            out.write(" must be a string or a plural message, got ");
            out.write(type_name);
        },
        .message_too_long => |length| {
            out.write(" can be ");
            out.writeDecimal(length.longest);
            out.write(" bytes long, past ");
            out.writeDecimal(length.factor);
            out.write(" times its longest compiled result, ");
            out.writeDecimal(length.compiled);
        },
    }
}
